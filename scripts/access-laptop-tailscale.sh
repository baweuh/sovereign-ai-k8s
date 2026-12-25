#!/usr/bin/env bash
set -euo pipefail

PORT="${LAPTOP_ACCESS_PORT:-18080}"
NAMESPACE="edge-vpn"

if command -v tailscale >/dev/null 2>&1; then
    TAILSCALE_BIN="tailscale"
elif [[ -x '/c/Program Files/Tailscale/tailscale.exe' ]]; then
    TAILSCALE_BIN='/c/Program Files/Tailscale/tailscale.exe'
else
    printf 'Tailscale est introuvable. Installe-le ou ajoute-le au PATH.\n' >&2
    exit 1
fi

TAILSCALE_IP="$("$TAILSCALE_BIN" ip -4 | head -n 1)"
if [[ -z "$TAILSCALE_IP" ]]; then
    printf 'Aucune adresse IPv4 Tailscale disponible.\n' >&2
    exit 1
fi

kubectl -n "$NAMESPACE" get service edge-gateway-svc >/dev/null

printf 'OpenCode local : http://127.0.0.1:%s\n' "$PORT"
printf 'OpenCode tailnet : http://%s:%s\n' "$TAILSCALE_IP" "$PORT"
printf 'Garde ce terminal ouvert. Ctrl+C arrete les deux acces.\n'

exec kubectl -n "$NAMESPACE" port-forward \
    --address "127.0.0.1,$TAILSCALE_IP" \
    service/edge-gateway-svc "$PORT:8080"
