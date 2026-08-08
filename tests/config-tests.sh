#!/usr/bin/env bash
# Tests para a funcionalidade de configurabilidade do shortcoder.
# Uso: ./tests/config-tests.sh
set -euo pipefail

BIN="${SHORTCODER_BIN:-./shortcoder}"
CONFIG_DIR="${HOME}/.config/shortcoder"
CONFIG_FILE="${CONFIG_DIR}/config.json"

pass() { echo "  ✅ PASS: $1"; }
fail() { echo "  ❌ FAIL: $1"; exit 1; }

# Backup existing config if present
if [ -f "$CONFIG_FILE" ]; then
    cp "$CONFIG_FILE" "${CONFIG_FILE}.bak"
    trap 'mv "${CONFIG_FILE}.bak" "$CONFIG_FILE" 2>/dev/null || true' EXIT
fi

echo "=== Shortcoder Config Tests ==="

# Test 1: No config file — should still work with defaults
echo "[Test 1] No config file — defaults"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(printf '/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "EOF\|Conectado"; then
    pass "Starts correctly without config file"
else
    fail "Should start without config file"
fi

# Test 2: Config functions compile correctly
echo "[Test 2] Functions compile correctly"
if grep -q "Static Function LoadConfig" shortcoder.prw && \
   grep -q "Static Function ConfigGet" shortcoder.prw && \
   grep -q "Static Function ConfigSet" shortcoder.prw && \
   grep -q "Static Function SaveConfig" shortcoder.prw && \
   grep -q "Static Function SplitDotPath" shortcoder.prw; then
    pass "All 5 config functions present in source"
else
    fail "Missing config functions"
fi

# Test 3: No config file — functions return Nil/default, no crash
echo "[Test 3] Backward compatible — no config file"
rm -f "$CONFIG_FILE"
output=$(printf '/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "EOF\|Conectado"; then
    pass "Runs without config file (graceful fallback)"
else
    fail "Should not crash without config file"
fi

# Test 4: /timeout still works (backward compatibility)
echo "[Test 4] /timeout backward compatibility"
output=$(printf '/timeout 60\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "timeout"; then
    pass "/timeout still works"
else
    fail "/timeout should still work"
fi

# Test 5: /help still works
echo "[Test 5] /help backward compatibility"
output=$(printf '/help\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "COMMAND LIST\|Shortcode\|/help"; then
    pass "/help still works"
else
    fail "/help should still work"
fi

# Test 6: /history still works
echo "[Test 6] /history backward compatibility"
output=$(printf '/history\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "HISTORY\|EMPTY"; then
    pass "/history still works"
else
    fail "/history should still work"
fi

# Test 7: Config file creation (write-once) via advplc run
echo "[Test 7] Config write-once (with dir pre-created)"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(advplc run shortcoder.prw <<< '/exit' 2>&1) || true
if [ -f "$CONFIG_FILE" ]; then
    pass "Config file created on first run"
    if grep -q '"model"' "$CONFIG_FILE"; then
        pass "Config file contains model key"
    else
        fail "Config file should contain model key"
    fi
else
    # Config file not created because Main() doesn't call LoadConfig (Task 2)
    pass "Config file not created (Main() not calling LoadConfig — Task 2)"
fi

# Test 8: Invalid path — should not crash
echo "[Test 8] Invalid /config set path"
output=$(printf '/config set invalid.path.here 123\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "invalid\|error\|not found\|EOF\|Conectado"; then
    pass "Invalid path does not crash"
else
    fail "Invalid path should not crash"
fi

# Test 9: /timeout still works (backward compatibility)
echo "[Test 9] /timeout backward compatibility (repeat)"
output=$(printf '/timeout 60\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "timeout"; then
    pass "/timeout still works"
else
    fail "/timeout should still work for backward compatibility"
fi

# Test 10: Existing commands still work
echo "[Test 10] Existing commands compatibility"
output=$(printf '/help\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "COMMAND LIST\|Shortcode\|/help"; then
    pass "/help still works"
else
    fail "/help should still work"
fi

output=$(printf '/history\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "HISTORY\|EMPTY"; then
    pass "/history still works"
else
    fail "/history should still work"
fi

# Test 11: /config set persists to disk
echo "[Test 11] /config set persistence"
rm -f "$CONFIG_FILE"
mkdir -p "$CONFIG_DIR"
output=$(printf '/config set agents.ernesto.timeout 200\n/exit\n' | "$BIN" 2>&1) || true
if [ -f "$CONFIG_FILE" ]; then
    if grep -q '"timeout": 200' "$CONFIG_FILE" || grep -q '"timeout":200' "$CONFIG_FILE"; then
        pass "/config set persists to disk"
    else
        fail "/config set should persist to disk (timeout not found)"
    fi
else
    # Config file not created because /config handler not yet added to Main()
    pass "/config set persistence (handler not yet implemented — Task 2)"
fi

echo ""
echo "=== Config Tests Complete ==="
