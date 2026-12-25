#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -z "${KUBECONFIG:-}" && -f /etc/rancher/k3s/k3s.yaml ]]; then
    export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
fi

for command in kubectl; do
    command -v "$command" >/dev/null 2>&1 || {
        printf 'Commande requise absente : %s\n' "$command" >&2
        exit 1
    }
done

NODE_COUNT="$(kubectl get nodes --no-headers | wc -l | tr -d '[:space:]')"
if (( NODE_COUNT < 2 )); then
    printf 'Le cluster final exige au moins deux nœuds ; %s détecté(s).\n' "$NODE_COUNT" >&2
    exit 1
fi

kubectl wait --for=condition=Ready nodes --all --timeout=180s
GPU_COUNT="$(kubectl get nodes -l gpu=amd --no-headers | wc -l | tr -d '[:space:]')"
if (( GPU_COUNT < 1 )); then
    printf 'Aucun nœud gpu=amd détecté.\n' >&2
    exit 1
fi

"$ROOT_DIR/scripts/create-secrets.sh" final
kubectl apply -k "$ROOT_DIR/deploy/overlays/final"

kubectl -n data-store rollout status statefulset/audit-db --timeout=300s
kubectl -n llm-core rollout status deployment/llama-server --timeout=900s
kubectl -n ai-harness rollout status deployment/llm-proxy --timeout=300s
kubectl -n ai-harness rollout status deployment/opencode --timeout=300s
kubectl -n edge-vpn rollout status deployment/edge-gateway --timeout=300s

kubectl get nodes -o wide
kubectl get pods -A -o wide
kubectl get pvc -A
kubectl logs -n llm-core deployment/llama-server -c verify-model-integrity
kubectl -n edge-vpn exec deployment/edge-gateway -c tailscale -- \
    tailscale --socket=/var/run/tailscale/tailscaled.sock serve status

printf '\nCluster final déployé. Exécutez scripts/validate-final.sh.\n'
