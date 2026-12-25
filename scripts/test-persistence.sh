#!/usr/bin/env bash
set -euo pipefail

QUERY='psql -U audit_user -d audit -tAc "SELECT count(*) FROM llm_calls"'

BEFORE="$(kubectl -n data-store exec statefulset/audit-db -- sh -c "$QUERY" | tr -d '[:space:]')"
if [[ ! "$BEFORE" =~ ^[0-9]+$ ]] || (( BEFORE < 1 )); then
    printf 'Aucune trace à vérifier. Exécutez scripts/smoke-test.sh.\n' >&2
    exit 1
fi

kubectl -n data-store delete pod audit-db-0 --wait=true --timeout=120s
kubectl -n data-store rollout status statefulset/audit-db --timeout=300s
AFTER="$(kubectl -n data-store exec statefulset/audit-db -- sh -c "$QUERY" | tr -d '[:space:]')"

if [[ "$BEFORE" != "$AFTER" ]]; then
    printf 'Comptes différents après recréation : avant=%s après=%s.\n' "$BEFORE" "$AFTER" >&2
    exit 1
fi

printf 'Persistance validée : %s traces conservées après recréation de PostgreSQL.\n' "$AFTER"
