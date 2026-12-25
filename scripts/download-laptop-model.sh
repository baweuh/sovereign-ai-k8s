#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODEL_DIR="$ROOT_DIR/models"
MODEL_FILE="$MODEL_DIR/model.gguf"
PARTIAL_FILE="$MODEL_FILE.part"
MODEL_URL="https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf"
MODEL_SHA256="74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db"

mkdir -p "$MODEL_DIR"

if [[ -f "$MODEL_FILE" ]] && printf '%s  %s\n' "$MODEL_SHA256" "$MODEL_FILE" | sha256sum --check --status; then
    printf 'Modèle de développement déjà présent et vérifié.\n'
    exit 0
fi

curl --fail --location --continue-at - \
    --output "$PARTIAL_FILE" \
    "$MODEL_URL"
printf '%s  %s\n' "$MODEL_SHA256" "$PARTIAL_FILE" | sha256sum --check
mv "$PARTIAL_FILE" "$MODEL_FILE"
