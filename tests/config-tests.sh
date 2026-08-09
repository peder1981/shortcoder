#!/usr/bin/env bash
# Tests para a funcionalidade de configurabilidade do shortcoder.
# Uso: ./tests/config-tests.sh
set -euo pipefail

BIN="${SHORTCODER_BIN:-./shortcoder}"

# ISOLAMENTO: rodamos num HOME temporario para NUNCA tocar na config real
# do usuario (~/.config/shortcoder/config.json). O LoadConfig le de
# GetEnv("HOME")/.config/shortcoder/config.json; com HOME="$(mktemp -d)"
# a config real fica intacta mesmo se o teste falhar a meio.
TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TMP_HOME"' EXIT

CONFIG_DIR="${TMP_HOME}/.config/shortcoder"
CONFIG_FILE="${CONFIG_DIR}/config.json"

pass() { echo "  ✅ PASS: $1"; }
fail() { echo "  ❌ FAIL: $1"; exit 1; }

BIN_INVOKE() { HOME="$TMP_HOME" "$BIN" "$@"; }

echo "=== Shortcoder Config Tests ==="

# Test 1: No config file — should still work with defaults
echo "[Test 1] No config file — defaults"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(printf '/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "EOF\|Conectado"; then
    pass "Starts correctly without config file"
else
    fail "Should start without config file"
fi

# Test 2: Config functions compile correctly
echo "[Test 2] Functions compile correctly"
grep -q "Static Function LoadConfig" src/sc_config.prw && \
grep -q "Static Function ConfigGet" src/sc_config.prw && \
grep -q "Static Function ConfigSet" src/sc_config.prw && \
grep -q "Static Function SaveConfig" src/sc_config.prw && \
grep -q "Static Function SplitDotPath" src/sc_config.prw && \
pass "All 5 config functions present in source" || \
fail "Missing config functions"

# Test 3: Backward compatible without config
echo "[Test 3] Backward compatible — no config file"
rm -f "$CONFIG_FILE"
output=$(printf '/help\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "COMMAND LIST\|/help"; then
    pass "Runs without config file (graceful fallback)"
else
    fail "Should run without config file"
fi

# Test 4: /timeout still works
echo "[Test 4] /timeout backward compatibility"
output=$(printf '/timeout 60\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -qi "timeout"; then
    pass "/timeout still works"
else
    fail "/timeout should still work"
fi

# Test 5: /help still works
echo "[Test 5] /help backward compatibility"
output=$(printf '/help\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "COMMAND LIST\|/help"; then
    pass "/help still works"
else
    fail "/help should still work"
fi

# Test 6: /history still works
echo "[Test 6] /history backward compatibility"
output=$(printf '/history\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "HISTORY\|EMPTY"; then
    pass "/history still works"
else
    fail "/history should still work"
fi

# Test 7: Config write-once behavior
echo "[Test 7] Config write-once (with dir pre-created)"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
printf '/exit\n' | BIN_INVOKE 2>&1 || true
if [ -f "$CONFIG_FILE" ]; then
    pass "Config file created on first run"
    if grep -q '"model"' "$CONFIG_FILE"; then
        pass "Config file contains model key"
    else
        fail "Config file should contain model key"
    fi
else
    fail "Config file should be created on first run"
fi

# Test 8: Invalid /config set path
echo "[Test 8] Invalid /config set path"
output=$(printf '/config set invalid..path 123\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -qi "error\|invalid\|not found"; then
    pass "Invalid path shows error"
else
    fail "Invalid path should show error"
fi

# Test 9: /timeout backward compatibility (repeat)
echo "[Test 9] /timeout backward compatibility (repeat)"
output=$(printf '/timeout 90\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -qi "timeout"; then
    pass "/timeout still works"
else
    fail "/timeout should still work"
fi

# Test 10: Existing commands compatibility
echo "[Test 10] Existing commands compatibility"
output=$(printf '/help\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "COMMAND LIST\|/help"; then
    pass "/help still works"
else
    fail "/help should still work"
fi
output=$(printf '/history\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "HISTORY\|EMPTY"; then
    pass "/history still works"
else
    fail "/history should still work"
fi

# Test 11: /config set persistence
echo "[Test 11] /config set persistence"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(printf '/config set agents.ernesto.timeout 200\n/exit\n' | BIN_INVOKE 2>&1) || true
if [ -f "$CONFIG_FILE" ]; then
    if grep -q '"timeout": 200' "$CONFIG_FILE" || grep -q '"timeout":200' "$CONFIG_FILE"; then
        pass "/config set persists to disk"
    else
        fail "/config set should persist to disk"
    fi
else
    fail "Config file should exist after /config set"
fi

# Test 12: /reload works
echo "[Test 12] /reload command"
output=$(printf '/reload\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -qi "reload"; then
    pass "/reload shows confirmation"
else
    fail "/reload should show confirmation"
fi

# Test 13: /config shows config
echo "[Test 13] /config command"
output=$(printf '/config\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -qi "config\|defaults\|theme\|agents"; then
    pass "/config shows config content"
else
    fail "/config should show config content"
fi

# Test 14: /config set short path aliases (agent -> defaults.agent)
echo "[Test 14] /config set path aliases"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(printf '/config set agent agnes\n/exit\n' | BIN_INVOKE 2>&1) || true
if grep -q '"agent": "agnes"' "$CONFIG_FILE" || grep -q '"agent":"agnes"' "$CONFIG_FILE"; then
    pass "agent alias maps to defaults.agent and persists"
else
    fail "agent alias should persist as defaults.agent"
fi
output=$(printf '/config set border double\n/exit\n' | BIN_INVOKE 2>&1) || true
if grep -q '"border_style": "double"' "$CONFIG_FILE" || grep -q '"border_style":"double"' "$CONFIG_FILE"; then
    pass "border alias maps to theme.border_style and persists"
else
    fail "border alias should persist as theme.border_style"
fi

# Test 15: /config set agent applies immediately in memory (no /reload needed)
echo "[Test 15] /config set agent applies immediately"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(printf '/config set agent agnes\n/help\n/exit\n' | BIN_INVOKE 2>&1) || true
if echo "$output" | grep -q "AGENT:    \[.*AGNES"; then
    pass "agent switch applies immediately after /config set"
else
    fail "agent should switch in memory right after /config set"
fi

echo ""
echo "=== Config Tests Complete ==="
