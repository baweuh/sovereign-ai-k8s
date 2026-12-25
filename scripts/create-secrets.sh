#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OVERLAY="${1:-laptop}"

if [[ "$OVERLAY" != "laptop" && "$OVERLAY" != "final" ]]; then
    printf 'Environnement invalide : %s (laptop ou final attendu).\n' "$OVERLAY" >&2
    exit 1
fi

kubectl apply -f "$ROOT_DIR/deploy/base/00-namespaces.yaml"

if command -v python3 >/dev/null 2>&1 && python3 -c 'pass' >/dev/null 2>&1; then
    PYTHON=python3
elif command -v python >/dev/null 2>&1 && python -c 'pass' >/dev/null 2>&1; then
    PYTHON=python
else
    printf 'Python est requis pour générer les secrets.\n' >&2
    exit 1
fi

if kubectl -n data-store get secret audit-db-secret >/dev/null 2>&1; then
    POSTGRES_PASSWORD="$(kubectl -n data-store get secret audit-db-secret -o jsonpath='{.data.password}' | base64 --decode)"
    printf 'Secret PostgreSQL existant conservé.\n'
else
    POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-$($PYTHON -c 'import secrets; print(secrets.token_urlsafe(32))')}"
fi

for namespace in data-store ai-harness; do
    if ! kubectl -n "$namespace" get secret audit-db-secret >/dev/null 2>&1; then
        kubectl create secret generic audit-db-secret \
            --namespace "$namespace" \
            --from-literal=password="$POSTGRES_PASSWORD" \
            --dry-run=client -o yaml | kubectl apply -f -
    fi
done

if kubectl -n edge-vpn get secret tailscale-auth >/dev/null 2>&1; then
    printf 'Secret Tailscale existant conservé.\n'
elif [[ -n "${TS_AUTHKEY:-}" ]]; then
    kubectl create secret generic tailscale-auth \
        --namespace edge-vpn \
        --from-literal=auth-key="$TS_AUTHKEY" \
        --dry-run=client -o yaml | kubectl apply -f -
elif [[ "$OVERLAY" == "final" ]]; then
    printf 'TS_AUTHKEY est requis pour le premier déploiement Tailscale final.\n' >&2
    exit 1
fi

printf 'Secrets Kubernetes présents ; aucune valeur affichée.\n'
