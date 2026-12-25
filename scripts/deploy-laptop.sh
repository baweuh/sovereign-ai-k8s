#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT_DIR/scripts/download-laptop-model.sh"
"$ROOT_DIR/scripts/create-laptop-cluster.sh"
"$ROOT_DIR/scripts/build-laptop-images.sh"
"$ROOT_DIR/scripts/create-secrets.sh" laptop

kubectl apply -k "$ROOT_DIR/deploy/overlays/laptop"
kubectl -n ai-harness rollout restart deployment/llm-proxy deployment/opencode
kubectl -n data-store rollout status statefulset/audit-db --timeout=300s
kubectl -n llm-core rollout status deployment/llama-server --timeout=600s
kubectl -n ai-harness rollout status deployment/llm-proxy --timeout=300s
kubectl -n ai-harness rollout status deployment/opencode --timeout=300s
kubectl -n edge-vpn rollout status deployment/edge-gateway --timeout=300s

for namespace in edge-vpn ai-harness data-store llm-core; do
    kubectl -n "$namespace" get pods,services,pvc -o wide
done

printf '\nPlateforme prête. Interface locale :\n'
printf 'kubectl port-forward -n edge-vpn service/edge-gateway-svc 8080:8080\n'
printf 'Puis ouvrir http://localhost:8080.\n'
