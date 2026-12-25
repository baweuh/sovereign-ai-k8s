#!/usr/bin/env bash
set -euo pipefail

PROXY_PORT="${SMOKE_PROXY_PORT:-19080}"
EDGE_PORT="${SMOKE_EDGE_PORT:-19081}"
BASE_URL="http://127.0.0.1:$PROXY_PORT/v1"
RESPONSE_FILE="$(mktemp)"
SESSION_FILE="$(mktemp)"
MESSAGE_FILE="$(mktemp)"
PROXY_LOG="$(mktemp)"
EDGE_LOG="$(mktemp)"
PROXY_PID=""
EDGE_PID=""

cleanup() {
    [[ -z "$PROXY_PID" ]] || kill "$PROXY_PID" >/dev/null 2>&1 || true
    [[ -z "$EDGE_PID" ]] || kill "$EDGE_PID" >/dev/null 2>&1 || true
    wait >/dev/null 2>&1 || true
    rm -f "$RESPONSE_FILE" "$SESSION_FILE" "$MESSAGE_FILE" "$PROXY_LOG" "$EDGE_LOG"
}
trap cleanup EXIT

if command -v python3 >/dev/null 2>&1 && python3 -c 'pass' >/dev/null 2>&1; then
    PYTHON=python3
else
    PYTHON=python
fi

kubectl -n ai-harness port-forward service/llm-proxy-svc "$PROXY_PORT:8080" >"$PROXY_LOG" 2>&1 &
PROXY_PID=$!
kubectl -n edge-vpn port-forward service/edge-gateway-svc "$EDGE_PORT:8080" >"$EDGE_LOG" 2>&1 &
EDGE_PID=$!

ENDPOINT_READY=false
for _ in {1..30}; do
    if curl --fail --silent "http://127.0.0.1:$EDGE_PORT/healthz" >/dev/null \
        && curl --fail --silent "http://127.0.0.1:$EDGE_PORT/" >/dev/null \
        && curl --fail --silent "${BASE_URL%/v1}/health/ready" >/dev/null; then
        ENDPOINT_READY=true
        break
    fi
    sleep 2
done
if [[ "$ENDPOINT_READY" != "true" ]]; then
    printf 'La passerelle ou OpenCode ne répond pas.\n' >&2
    exit 1
fi

curl --fail-with-body --silent --show-error --request POST \
    --header 'Content-Type: application/json' \
    --data '{"title":"Smoke test OpenCode","model":{"providerID":"local","id":"local-coder"}}' \
    "http://127.0.0.1:$EDGE_PORT/session?directory=/workspace" >"$SESSION_FILE"
SESSION_ID="$($PYTHON -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$SESSION_FILE")"
curl --fail-with-body --silent --show-error --max-time 90 --request POST \
    --header 'Content-Type: application/json' \
    --data '{"model":{"providerID":"local","modelID":"local-coder"},"system":"You are a concise assistant. Answer directly without using tools.","tools":{"bash":false,"edit":false,"write":false,"read":false,"grep":false,"glob":false,"list":false,"patch":false,"todowrite":false,"todoread":false,"task":false,"webfetch":false,"websearch":false,"skill":false,"lsp":false,"question":false},"parts":[{"type":"text","text":"Reponds exactement OPENCODE_K8S_OK et rien d autre."}]}' \
    "http://127.0.0.1:$EDGE_PORT/session/$SESSION_ID/message?directory=/workspace" >"$MESSAGE_FILE"
$PYTHON -c 'import json,sys; d=json.load(open(sys.argv[1])); texts=[p.get("text","") for p in d["parts"] if p.get("type")=="text"]; assert d["info"]["role"] == "assistant"; assert any(text.strip() for text in texts); print("Session OpenCode via edge-gateway validée.")' "$MESSAGE_FILE"
curl --fail --silent --show-error --request DELETE \
    "http://127.0.0.1:$EDGE_PORT/session/$SESSION_ID?directory=/workspace" >/dev/null

STATUS="$(curl --silent --output /dev/null --write-out '%{http_code}' \
    --header 'Content-Type: application/json' \
    --data '{"model":"unauthorized-model","messages":[],"max_tokens":1}' \
    "$BASE_URL/chat/completions")"
if [[ "$STATUS" != "404" ]]; then
    printf 'Échec du contrôle du modèle imposé : HTTP %s au lieu de 404.\n' "$STATUS" >&2
    exit 1
fi

curl --fail-with-body --silent --show-error \
    --header 'Content-Type: application/json' \
    --data '{
      "model": "local-coder",
      "messages": [{"role": "user", "content": "Reply with exactly: Kubernetes OK"}],
      "max_tokens": 32,
      "stream": false
    }' \
    "$BASE_URL/chat/completions" >"$RESPONSE_FILE"

$PYTHON -c 'import json, sys; data=json.load(open(sys.argv[1])); assert data["model"] == "local-coder"; assert data["choices"][0]["message"]["content"]; print(data["choices"][0]["message"]["content"])' "$RESPONSE_FILE"

curl --fail-with-body --silent --show-error \
    --header 'Content-Type: application/json' \
    --data '{
      "model": "local-coder",
      "messages": [{"role": "user", "content": "Say hello in one word."}],
      "max_tokens": 16,
      "stream": true
    }' \
    "$BASE_URL/chat/completions" >/dev/null

AUDIT_ROWS=0
for _ in {1..15}; do
    AUDIT_ROWS="$(kubectl -n data-store exec statefulset/audit-db -- psql -U audit_user -d audit -tAc 'SELECT count(*) FROM llm_calls' | tr -d '[:space:]')"
    (( AUDIT_ROWS >= 2 )) && break
    sleep 1
done
if (( AUDIT_ROWS < 2 )); then
    printf 'Les appels ne sont pas journalisés dans llm_calls.\n' >&2
    exit 1
fi

printf 'Interface OpenCode, modèle imposé, réponse JSON, streaming et audit SQL validés.\n'
