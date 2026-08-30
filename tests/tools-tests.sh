#!/usr/bin/env bash
# Tests para o harness de ferramentas do Agnes (shortcoder).
# Uso: ./tests/tools-tests.sh
set -euo pipefail

BIN="${SHORTCODER_BIN:-./shortcoder}"

pass() { echo "  ✅ PASS: $1"; }
fail() { echo "  ❌ FAIL: $1"; exit 1; }

echo "=== Shortcoder Tools Harness Tests ==="

# ISOLAMENTO: rodamos num HOME temporario para NUNCA tocar na config real
# do usuario (~/.config/shortcoder/config.json). O LoadConfig le de
# GetEnv("HOME")/.config/shortcoder/config.json; com HOME="$(mktemp -d)"
# a config real fica intacta mesmo se o teste falhar a meio.
TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TMP_HOME"' EXIT

CONFIG_DIR="${TMP_HOME}/.config/shortcoder"
CONFIG_FILE="${CONFIG_DIR}/config.json"

# Selecao de agente em modo pipe e feita por defaults.agent na config
# (o dispatcher do /agent so aceita o comando exato "/agent" + picker
# interativo; "/agent 4" nao e comando). Escrevemos uma config
# deterministica com agente padrao agnes e tools_enabled=$1.
agnes_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_FILE" <<EOF
{"defaults":{"agent":"agnes"},"agents":{"agnes":{"tools_enabled":$1,"url":"https://apihub.agnes-ai.com/v1/chat/completions"}}}
EOF
}

echo "[Test 1] /tools selftest — todas as linhas PASS"
output=$(printf '/tools selftest\n/exit\n' | HOME="$TMP_HOME" "$BIN" 2>&1) || true
if echo "$output" | grep -q "\[TOOLS SELFTEST\] OK"; then
    pass "selftest overall OK"
else
    fail "selftest overall should be OK"
fi
if echo "$output" | grep -q "FAIL"; then
    fail "selftest should not print any FAIL"
fi

echo "[Test 2] Regression — /agent 4 sem AGNES_API_KEY mostra erro controlado"
agnes_config true
output=$(printf '/agent 4\nola\n/exit\n' | env -u AGNES_API_KEY HOME="$TMP_HOME" "$BIN" 2>&1) || true
if echo "$output" | grep -qi "AGNES_API_KEY nao configurada"; then
    pass "agnes agent error box still works"
else
    fail "agnes agent should show the missing-key error"
fi

echo "[Test 3] Config gating — tools_enabled=false nao altera /agent 4"
agnes_config false
output=$(printf '/agent 4\nteste\n/exit\n' | env -u AGNES_API_KEY HOME="$TMP_HOME" "$BIN" 2>&1) || true
if echo "$output" | grep -qi "AGNES_API_KEY nao configurada"; then
    pass "tools_enabled=false keeps legacy path"
else
    fail "should still show missing-key error with tools disabled"
fi

echo "[Test 4] Couple — ambos os agentes indisponiveis mostra erro do primario, sem travar"
mkdir -p "$CONFIG_DIR"
cat > "$CONFIG_FILE" <<EOF
{"defaults":{"agent":"ollama","model":"totally-fake-model-does-not-exist"}}
EOF
output=$(printf 'ola\n/exit\n' | env -u AGNES_API_KEY HOME="$TMP_HOME" timeout 30 "$BIN" 2>&1) || true
if echo "$output" | grep -q "AGENT:OLLAMA" && echo "$output" | grep -qi "\[ERROR\]"; then
    pass "couple falls back to agnes (unconfigured), then shows ollama's own error, fast"
else
    fail "couple should degrade gracefully to ollama's own error when both agents fail"
fi

echo "[Test 5] /model persiste a escolha e sobrevive a reinicio"
MODELS_DIR="${TMP_HOME}/.config/little-coder"
mkdir -p "$MODELS_DIR"
cat > "${MODELS_DIR}/models.json" <<'EOF'
{"default":"ollama/model-a","providers":{"ollama":{"models":[{"id":"model-a","name":"Model A"},{"id":"model-b","name":"Model B"}]}}}
EOF
rm -f "$CONFIG_FILE"
output=$(printf '/model\n2\n/exit\n' | env -u AGNES_API_KEY HOME="$TMP_HOME" timeout 15 "$BIN" 2>&1) || true
if grep -q '"model": "model-b"' "$CONFIG_FILE" || grep -q '"model":"model-b"' "$CONFIG_FILE"; then
    pass "escolha de /model persiste em defaults.model"
else
    fail "defaults.model deveria ter sido salvo como model-b apos /model 2"
fi
output=$(printf '/exit\n' | env -u AGNES_API_KEY HOME="$TMP_HOME" timeout 15 "$BIN" 2>&1) || true
if echo "$output" | grep -q "MODEL:.*model-b"; then
    pass "reinicio traz o modelo persistido da sessao anterior, sem precisar re-selecionar"
else
    fail "reinicio deveria carregar model-b (persistido) sem precisar de /model de novo"
fi
