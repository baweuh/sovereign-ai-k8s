#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="${K3D_CLUSTER_NAME:-sovereign-ai-laptop}"
K3D_BIN="${K3D_BIN:-$ROOT_DIR/.tmp/bin/k3d.exe}"
if ! command -v "$K3D_BIN" >/dev/null 2>&1; then
    K3D_BIN="k3d"
fi
OPENCODE_VERSION="${OPENCODE_VERSION:-1.19.6}"

PROXY_IMAGE="registry.local/llm-proxy:v1"
OPENCODE_IMAGE="registry.local/opencode-harness:v1"

docker build --tag "$PROXY_IMAGE" "$ROOT_DIR/gateway"
docker build \
    --build-arg "OPENCODE_VERSION=$OPENCODE_VERSION" \
    --tag "$OPENCODE_IMAGE" \
    "$ROOT_DIR/opencode"

"$K3D_BIN" image import "$PROXY_IMAGE" "$OPENCODE_IMAGE" --cluster "$CLUSTER_NAME"
