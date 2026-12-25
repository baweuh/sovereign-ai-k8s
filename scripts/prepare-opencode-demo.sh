#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${KUBECONFIG:-}" && -f /etc/rancher/k3s/k3s.yaml ]]; then
    export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
fi

kubectl -n ai-harness exec -i deployment/opencode -- sh -s <<'EOF'
set -eu
DEMO_DIR=/workspace/soutenance-demo
mkdir -p "$DEMO_DIR"
cat >"$DEMO_DIR/calculator.js" <<'JS'
function add(a, b) {
  return a - b;
}

function divide(a, b) {
  return a / 0;
}

module.exports = { add, divide };
JS
cat >"$DEMO_DIR/calculator.test.js" <<'JS'
const test = require("node:test");
const assert = require("node:assert/strict");
const { add, divide } = require("./calculator");

test("addition", () => {
  assert.equal(add(2, 3), 5);
});

test("division", () => {
  assert.equal(divide(8, 2), 4);
});
JS
cd "$DEMO_DIR"
if [ ! -d .git ]; then
  git init -b main
  git config user.name "Soutenance locale"
  git config user.email "demo@local"
  git add calculator.js calculator.test.js
  git commit -m "Etat initial"
fi
printf 'Projet de démonstration prêt dans %s\n' "$DEMO_DIR"
printf 'Tâche à donner à Build : corrige calculator.js et exécute node --test.\n'
EOF
