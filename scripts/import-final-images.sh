#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE_DIR="${IMAGE_DIR:-$ROOT_DIR/.tmp/final-images}"

if (( EUID != 0 )); then
    printf 'Exécutez ce script en root sur le Mini PC.\n' >&2
    exit 1
fi

for archive in llm-proxy-v1.tar opencode-harness-v1.tar; do
    if [[ ! -f "$IMAGE_DIR/$archive" ]]; then
        printf 'Archive absente : %s\n' "$IMAGE_DIR/$archive" >&2
        exit 1
    fi
done

(
    cd "$IMAGE_DIR"
    sha256sum --check SHA256SUMS
)

for archive in llm-proxy-v1.tar opencode-harness-v1.tar; do
    k3s ctr images import "$IMAGE_DIR/$archive"
done

k3s ctr images list | grep 'registry.local/'
printf 'Images finales importées dans containerd.\n'
