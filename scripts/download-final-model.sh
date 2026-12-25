#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODEL_DIR="${MODEL_DIR:-$ROOT_DIR/models/final}"
MODEL_FILE="$MODEL_DIR/model.gguf"
PARTIAL_FILE="$MODEL_FILE.part"
MODEL_URL="https://huggingface.co/Qwen/Qwen3-14B-GGUF/resolve/main/Qwen3-14B-Q4_K_M.gguf"
MODEL_SHA256="500a8806e85ee9c83f3ae08420295592451379b4f8cf2d0f41c15dffeb6b81f0"

mkdir -p "$MODEL_DIR"

if [[ -f "$MODEL_FILE" ]] && printf '%s  %s\n' "$MODEL_SHA256" "$MODEL_FILE" | sha256sum --check --status; then
    printf 'Modèle final déjà présent et vérifié : %s\n' "$MODEL_FILE"
    exit 0
fi

printf 'Téléchargement de Qwen3 14B Q4_K_M (environ 9 Go).\n'
curl --fail --location --continue-at - \
    --output "$PARTIAL_FILE" \
    "$MODEL_URL"
printf '%s  %s\n' "$MODEL_SHA256" "$PARTIAL_FILE" | sha256sum --check
mv "$PARTIAL_FILE" "$MODEL_FILE"
printf 'Modèle final prêt : %s\n' "$MODEL_FILE"
