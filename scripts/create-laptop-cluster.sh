#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="${K3D_CLUSTER_NAME:-sovereign-ai-laptop}"
K3D_BIN="${K3D_BIN:-$ROOT_DIR/.tmp/bin/k3d.exe}"
if ! command -v "$K3D_BIN" >/dev/null 2>&1; then
    K3D_BIN="k3d"
fi
K3S_IMAGE="${K3S_IMAGE:-rancher/k3s:v1.31.5-k3s1}"

for command in "$K3D_BIN" kubectl docker; do
    command -v "$command" >/dev/null 2>&1 || {
        printf 'Commande requise absente : %s\n' "$command" >&2
        exit 1
    }
done

if [[ ! -f "$ROOT_DIR/models/model.gguf" ]]; then
    printf 'Modèle absent. Exécutez scripts/download-laptop-model.sh.\n' >&2
    exit 1
fi

if ! kubectl config get-contexts -o name | grep -qx "k3d-$CLUSTER_NAME"; then
    MODEL_DIR_HOST="$(cd "$ROOT_DIR/models" && (pwd -W 2>/dev/null || pwd))"

    "$K3D_BIN" cluster create "$CLUSTER_NAME" \
        --servers 1 \
        --agents 0 \
        --image "$K3S_IMAGE" \
        --k3s-arg "--disable=traefik@server:0" \
        --k3s-arg "--flannel-backend=wireguard-native@server:0" \
        --k3s-node-label "gpu=amd@server:0" \
        --volume "$MODEL_DIR_HOST:/models@server:0" \
        --wait
else
    kubectl config use-context "k3d-$CLUSTER_NAME"
fi

kubectl wait --for=condition=Ready nodes --all --timeout=180s
kubectl label node "k3d-$CLUSTER_NAME-server-0" gpu=amd --overwrite
kubectl get nodes -o wide
