#!/usr/bin/env bash
set -euo pipefail

TEST_POD="network-policy-test"

cleanup() {
    kubectl -n llm-core delete pod "$TEST_POD" --ignore-not-found >/dev/null 2>&1 || true
    kubectl -n data-store delete pod "$TEST_POD" --ignore-not-found >/dev/null 2>&1 || true
}
trap cleanup EXIT
cleanup

kubectl -n ai-harness exec deploy/llm-proxy -- python -c \
    'import socket; socket.create_connection(("llama-svc.llm-core.svc.cluster.local", 8000), 3).close(); socket.create_connection(("audit-db-svc.data-store.svc.cluster.local", 5432), 3).close()'
printf 'Flux llm-proxy vers llama-server et PostgreSQL autorisés.\n'

kubectl -n ai-harness exec deploy/opencode -- node -e '
const allowed = "http://llm-proxy-svc.ai-harness.svc.cluster.local:8080/health/live";
const blocked = [
  "http://llama-svc.llm-core.svc.cluster.local:8000/health",
  "https://example.com"
];
(async () => {
  const response = await fetch(allowed, {signal: AbortSignal.timeout(3000)});
  if (!response.ok) process.exit(1);
  for (const target of blocked) {
    try {
      await fetch(target, {signal: AbortSignal.timeout(3000)});
      throw new Error(`Flux interdit autorisé: ${target}`);
    } catch (error) {
      if (error.message.startsWith("Flux interdit")) throw error;
      console.log(`BLOQUE: ${target}`);
    }
  }
})().catch(error => { console.error(error); process.exit(1); });
'

for namespace in llm-core data-store; do
    kubectl -n "$namespace" run "$TEST_POD" \
        --image=alpine:3.21.3 \
        --restart=Never \
        --overrides '{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000,"runAsGroup":1000,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"network-policy-test","image":"alpine:3.21.3","command":["sleep","300"],"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}' >/dev/null
    kubectl -n "$namespace" wait --for=condition=Ready "pod/$TEST_POD" --timeout=120s
    sleep 5
    if kubectl -n "$namespace" exec "$TEST_POD" -- nc -z -w 3 1.1.1.1 443 >/dev/null 2>&1; then
        printf 'Egress Internet autorisé par erreur dans %s.\n' "$namespace" >&2
        exit 1
    fi
    printf 'Egress bloqué dans %s.\n' "$namespace"
done

printf 'NetworkPolicies et impossibilité de contourner llm-proxy validées.\n'
