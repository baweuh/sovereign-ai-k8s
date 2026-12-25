#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -z "${KUBECONFIG:-}" && -f /etc/rancher/k3s/k3s.yaml ]]; then
    export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
fi

"$ROOT_DIR/scripts/smoke-test.sh"
"$ROOT_DIR/scripts/test-network-policies.sh"
"$ROOT_DIR/scripts/test-persistence.sh"

kubectl logs -n llm-core deployment/llama-server -c verify-model-integrity
kubectl -n edge-vpn exec deployment/edge-gateway -c tailscale -- \
    tailscale --socket=/var/run/tailscale/tailscaled.sock status
kubectl -n edge-vpn exec deployment/edge-gateway -c tailscale -- \
    tailscale --socket=/var/run/tailscale/tailscaled.sock serve status

kubectl -n data-store exec statefulset/audit-db -- \
    psql -U audit_user -d audit -c \
    'SELECT id, model, latency_ms, status_code, prompt_tokens, completion_tokens FROM llm_calls ORDER BY id DESC LIMIT 5;'

printf '\nValidations automatiques finales réussies.\n'
printf 'Préparez ensuite la tâche Build avec scripts/prepare-opencode-demo.sh.\n'
