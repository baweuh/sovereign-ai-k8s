#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT_DIR/.tmp/final-images}"
OPENCODE_VERSION="${OPENCODE_VERSION:-1.19.6}"
PROXY_IMAGE="registry.local/llm-proxy:v1"
OPENCODE_IMAGE="registry.local/opencode-harness:v1"

mkdir -p "$OUTPUT_DIR"

docker build --platform linux/amd64 --tag "$PROXY_IMAGE" "$ROOT_DIR/gateway"
docker build --platform linux/amd64 \
    --build-arg "OPENCODE_VERSION=$OPENCODE_VERSION" \
    --tag "$OPENCODE_IMAGE" \
    "$ROOT_DIR/opencode"

docker save --output "$OUTPUT_DIR/llm-proxy-v1.tar" "$PROXY_IMAGE"
docker save --output "$OUTPUT_DIR/opencode-harness-v1.tar" "$OPENCODE_IMAGE"

(
    cd "$OUTPUT_DIR"
    sha256sum llm-proxy-v1.tar opencode-harness-v1.tar >SHA256SUMS
)

printf 'Archives AMD64 prêtes dans %s\n' "$OUTPUT_DIR"
printf 'Copiez ce dossier sur le Mini PC puis exécutez scripts/import-final-images.sh en root.\n'
