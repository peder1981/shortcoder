# Configurabilidade Total — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Transform shortcoder from a hardcoded X-Polio TUI into a fully configurable harness via `~/.config/shortcoder/config.json`, with runtime commands `/config` and `/reload`.

**Architecture:** Single-file X-Polio app (`shortcoder.prw`). Config is a JSON file read at startup, with write-once guarantee (never overwrites user config). All hardcoded values (URLs, timeouts, colors, keywords, banner style) become config-looked-up. New `LoadConfig`/`ConfigGet`/`ConfigSet`/`SaveConfig` functions handle the config layer.

**Tech Stack:** X-Polio, JsonObject, FWHTTP*, MemoRead, ConOut/ConIn, pipe-based testing via bash.

## Global Constraints

- File: `shortcoder.prw` is the ONLY source file — no new .prw files, no AdvPP changes.
- Config path: `~/.config/shortcoder/config.json` (write-once, never overwrite existing).
- Backward compatible: missing/invalid config = identical behavior to current code.
- No streaming: streaming is out of scope (controlled by `features.streaming_enabled`).
- Colors: ANSI SGR codes as strings (e.g., `"1;33"`, `"1;36"`), read from config.
- Keywords: `routing.ernesto_keywords` and `routing.mem0_keywords` are arrays of strings.
- Tests: pipe-based bash commands, matching existing test patterns in TEST_RESULTS.md.

---

## File Map

| Action | File | Reason |
|--------|------|--------|
| Modify | `shortcoder.prw` | All config logic, new commands, replaced hardcoded values |
| Create | `tests/config-tests.sh` | New test script for config feature |
| Create | `~/.config/shortcoder/config.json` | Generated on first run (write-once) |

---

## Task 1: Config Core Functions

**Files:**
- Modify: `shortcoder.prw` — add `LoadConfig`, `ConfigGet`, `ConfigSet`, `SaveConfig` before `Main()`
- Test: `tests/config-tests.sh`

**Interfaces:**
- Consumes: none (pure config layer)
- Produces: `LoadConfig(cPath)` → JsonObject or Nil; `ConfigGet(oCfg, cPath, cDefault)` → any; `ConfigSet(oCfg, cPath, cValue)` → logical; `SaveConfig(oCfg, cPath)` → logical

- [ ] **Step 1: Create test directory and skeleton test file**

```bash
mkdir -p /home/peder/Projetos/shortcoder/tests
```

Create `/home/peder/Projetos/shortcoder/tests/config-tests.sh`:
```bash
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
output=$(printf '/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "SHORTCODER"; then
    pass "Starts correctly without config file"
else
    fail "Should start without config file"
fi

# Test 2: /config shows default config
echo "[Test 2] /config shows default config"
# Config file should have been created by first run (write-once)
if [ -f "$CONFIG_FILE" ]; then
    pass "Config file created on first run"
    output=$(printf '/config\n/exit\n' | "$BIN" 2>&1) || true
    if echo "$output" | grep -qi "ernesto"; then
        pass "/config shows config content"
    else
        fail "/config should show config content"
    fi
else
    fail "Config file should be created on first run"
fi

# Test 3: /config set — set a value
echo "[Test 3] /config set — ernesto timeout"
output=$(printf '/config set agents.ernesto.timeout 120\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "set\|ok\|timeout"; then
    pass "/config set appears to work"
else
    fail "/config set should show confirmation"
fi

# Verify the file was updated
if grep -q '"timeout": 120' "$CONFIG_FILE" 2>/dev/null || grep -q '"timeout":120' "$CONFIG_FILE" 2>/dev/null; then
    pass "Config file updated on disk"
else
    fail "Config file should be updated on disk"
fi

# Test 4: /reload — reload config from disk
echo "[Test 4] /reload"
output=$(printf '/reload\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "reload\|reloaded"; then
    pass "/reload shows confirmation"
else
    fail "/reload should show confirmation"
fi

# Test 5: /config reset — reset to defaults
echo "[Test 5] /config reset"
output=$(printf '/config reset\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "reset\|default"; then
    pass "/config reset shows confirmation"
else
    fail "/config reset should show confirmation"
fi

# Test 6: Invalid path — should not crash
echo "[Test 6] Invalid /config set path"
output=$(printf '/config set invalid.path.here 123\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "invalid\|error\|not found"; then
    pass "Invalid path shows error"
else
    fail "Invalid path should show error"
fi

# Test 7: /timeout still works (backward compatibility)
echo "[Test 7] /timeout backward compatibility"
output=$(printf '/timeout 60\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "timeout"; then
    pass "/timeout still works"
else
    fail "/timeout should still work for backward compatibility"
fi

# Test 8: Existing commands still work
echo "[Test 8] Existing commands compatibility"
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

echo ""
echo "=== Config Tests Complete ==="
```

Make executable:
```bash
chmod +x /home/peder/Projetos/shortcoder/tests/config-tests.sh
```

- [ ] **Step 2: Add config functions to shortcoder.prw**

Insert BEFORE the `Main()` function (before line 14), add these four functions:

```xbase
/*/{Protheus.doc} LoadConfig
    Carrega configuracao de ~/.config/shortcoder/config.json.
    Se o arquivo nao existir, CRIA com valores default (write-once).
    Se o arquivo for invalido, retorna Nil (Main usa defaults).
@type function
/*/
Static Function LoadConfig()
    Local cPath := GetEnv("HOME", "") + "/.config/shortcoder/config.json"
    Local cJson := MemoRead(cPath)
    Local oCfg := JsonObject():New()
    Local oDefault

    // Se arquivo existe e e valido, retorna o parsed JSON
    If !Empty(cJson) .And. oCfg:FromJson(cJson)
        Return oCfg
    EndIf

    // Write-once: criar arquivo padrao se nao existir
    oDefault := JsonObject():New()
    oDefault["defaults"] := JsonObject():New()
    oDefault["defaults"]["model"] := "lfm25-1b-uncensored:latest"
    oDefault["defaults"]["agent"] := "ollama"
    oDefault["defaults"]["mem0_user"] := "default"

    oDefault["agents"] := JsonObject():New()
    oDefault["agents"]["ollama"] := JsonObject()
    oDefault["agents"]["ollama"]["enabled"] := .T.
    oDefault["agents"]["ollama"]["url"] := "http://127.0.0.1:11434/v1/chat/completions"
    oDefault["agents"]["ollama"]["timeout"] := 30
    oDefault["agents"]["ollama"]["max_tokens"] := 500

    oDefault["agents"]["mem0"] := JsonObject()
    oDefault["agents"]["mem0"]["enabled"] := .T.
    oDefault["agents"]["mem0"]["base_url"] := "http://127.0.0.1:9081"
    oDefault["agents"]["mem0"]["timeout"] := 30

    oDefault["agents"]["ernesto"] := JsonObject()
    oDefault["agents"]["ernesto"]["enabled"] := .T.
    oDefault["agents"]["ernesto"]["url"] := "http://127.0.0.1:9081/v1/chat/completions"
    oDefault["agents"]["ernesto"]["timeout"] := 90
    oDefault["agents"]["ernesto"]["max_tokens"] := 500

    oDefault["agents"]["agnes"] := JsonObject()
    oDefault["agents"]["agnes"]["enabled"] := .T.
    oDefault["agents"]["agnes"]["url"] := "https://apihub.agnes-ai.com/v1/chat/completions"
    oDefault["agents"]["agnes"]["timeout"] := 30
    oDefault["agents"]["agnes"]["max_tokens"] := 500
    oDefault["agents"]["agnes"]["api_key_env"] := "AGNES_API_KEY"

    oDefault["agents"]["orchestrator"] := JsonObject()
    oDefault["agents"]["orchestrator"]["enabled"] := .T.
    oDefault["agents"]["orchestrator"]["agnes_url"] := "https://apihub.agnes-ai.com/v1/chat/completions"
    oDefault["agents"]["orchestrator"]["ollama_url"] := "http://127.0.0.1:11434/v1/chat/completions"
    oDefault["agents"]["orchestrator"]["timeout"] := 30
    oDefault["agents"]["orchestrator"]["max_tokens"] := 500
    oDefault["agents"]["orchestrator"]["max_model_size_mb"] := 3072

    oDefault["routing"] := JsonObject():New()
    oDefault["routing"]["ernesto_keywords"] := {"campo","tabela","sx2","sx3","six","formulario","rotina","como funciona","onde esta","o que e","query","sql","trigger","indice","protheus","advpl","tlpp","totvs","mata","finan","se1","sa1","sb1","sc1","sd1","sf1","sg1","sh1","d_e_l_e_t_","xfilial","fwexecstatement","tcquery","dbquery","entrada","rotina m","user function","usf_","paramixb"}
    oDefault["routing"]["mem0_keywords"] := {"/mem0","memoria","lembrar","store","记忆"}

    oDefault["theme"] := JsonObject():New()
    oDefault["theme"]["colors"] := JsonObject():New()
    oDefault["theme"]["colors"]["primary"] := "1;33"
    oDefault["theme"]["colors"]["secondary"] := "1;36"
    oDefault["theme"]["colors"]["agent_ollama"] := "1;36"
    oDefault["theme"]["colors"]["agent_mem0"] := "1;32"
    oDefault["theme"]["colors"]["agent_ernesto"] := "1;35"
    oDefault["theme"]["colors"]["agent_agnes"] := "1;33"
    oDefault["theme"]["colors"]["agent_orchestrator"] := "1;31"
    oDefault["theme"]["border_style"] := "box"
    oDefault["theme"]["banner_style"] := "ascii"

    oDefault["features"] := JsonObject():New()
    oDefault["features"]["history_max_entries"] := 100
    oDefault["features"]["mem0_enabled"] := .T.
    oDefault["features"]["streaming_enabled"] := .F.

    // Write-once: so cria se nao existir
    If Empty(MemoRead(cPath))
        Local cDir := SubStr(cPath, 1, RAt("/", cPath) - 1)
        // Criar diretório se necessario
        // X-Polio nao tem mkdir nativo, mas MemoWrite cria o arquivo;
        // o diretório parent ja existe por ~/.config/ ser padrão XDG.
        MemoWrite(oDefault:ToJson(), cPath)
    EndIf

Return oDefault

/*/{Protheus.doc} ConfigGet
    Busca valor em config JSON via dot-notation path.
    Ex: ConfigGet(oCfg, "agents.ernesto.timeout", 90)
    Retorna cDefault se path nao encontrado.
@type function
/*/
Static Function ConfigGet(oCfg, cPath, cDefault)
    Local aParts, cPart, oCurrent, i
    Local lIsInt := (ValType(cDefault) == "N")
    Local lIsBool := (ValType(cDefault) == "L")
    Local lIsArray := (ValType(cDefault) == "A")

    If ValType(oCfg) != "O" .Or. Empty(cPath)
        Return cDefault
    EndIf

    aParts := StrTokArray(cPath, ".")
    oCurrent := oCfg
    For i := 1 To Len(aParts)
        cPart := aParts[i]
        If ValType(oCurrent) != "O" .Or. IsNil(oCurrent[cPart])
            Return cDefault
        EndIf
        oCurrent := oCurrent[cPart]
    Next i

    If ValType(oCurrent) == "U"
        Return cDefault
    EndIf

    // Type coercion: se default e numeric e valor e string numerica, converter
    If lIsInt .And. ValType(oCurrent) == "C"
        If AllTrim(oCurrent) == ""
            Return cDefault
        EndIf
        Return Val(oCurrent)
    EndIf

    If lIsBool .And. ValType(oCurrent) == "C"
        Return Upper(oCurrent) == "TRUE" .Or. Upper(oCurrent) == "1" .Or. Upper(oCurrent) == "YES"
    EndIf

    Return oCurrent
End

/*/{Protheus.doc} ConfigSet
    Define valor via dot-notation path no config object.
    Retorna .T. se sucesso, .F. se path invalido.
@type function
/*/
Static Function ConfigSet(oCfg, cPath, cValue)
    Local aParts, cPart, oCurrent, oParent, i, nLast
    Local lIsArray := (ValType(cValue) == "A")

    If ValType(oCfg) != "O" .Or. Empty(cPath)
        Return .F.
    EndIf

    aParts := StrTokArray(cPath, ".")
    nLast := Len(aParts)
    oCurrent := oCfg

    // Navegar ate o penultimo nivel
    For i := 1 To nLast - 1
        cPart := aParts[i]
        If ValType(oCurrent) != "O"
            Return .F.
        EndIf
        If IsNil(oCurrent[cPart])
            // Criar objeto intermediário
            oCurrent[cPart] := JsonObject():New()
        EndIf
        oCurrent := oCurrent[cPart]
    Next i

    cPart := aParts[nLast]
    If ValType(oCurrent) != "O"
        Return .F.
    EndIf

    If lIsArray
        oCurrent[cPart] := cValue
    Else
        oCurrent[cPart] := cValue
    EndIf

    Return .T.
End

/*/{Protheus.doc} SaveConfig
    Salva objeto de config no disco. Retorna .T. se sucesso.
@type function
/*/
Static Function SaveConfig(oCfg, cPath)
    Local cJson, cDir, nPos
    If ValType(oCfg) != "O" .Or. Empty(cPath)
        Return .F.
    EndIf
    cJson := oCfg:ToJson()
    If Empty(cJson)
        Return .F.
    EndIf
    nPos := RAt("/", cPath)
    If nPos > 0
        cDir := SubStr(cPath, 1, nPos - 1)
        // MemoWrite cria arquivo; diretório parent deve existir
    EndIf
    MemoWrite(cJson, cPath)
    Return .T.
End
```

- [ ] **Step 3: Compile and run basic tests**

```bash
# Compile
cd /home/peder/Projetos/shortcoder
advplc build shortcoder.prw -o shortcoder

# Test 1: no config file
rm -f ~/.config/shortcoder/config.json
printf '/exit\n' | ./shortcoder

# Test 2: check config was created
cat ~/.config/shortcoder/config.json | head -20

# Test 3: /config command (should show error for now, will be added later)
printf '/config\n/exit\n' | ./shortcoder
```

Expected: Steps 1-2 work. Step 3 shows "unknown command" since /config handler not yet added.

- [ ] **Step 4: Commit**

```bash
cd /home/peder/Projetos/shortcoder
git add shortcoder.prw tests/config-tests.sh
git commit -m "feat: add config core functions (LoadConfig, ConfigGet, ConfigSet, SaveConfig)"
```

---

## Task 2: Main() Integration — Load Config, Replace Hardcoded Values

**Files:**
- Modify: `shortcoder.prw` — update `Main()` to use config

**Interfaces:**
- Consumes: `LoadConfig()` from Task 1
- Produces: `oCfg` object available throughout Main loop

- [ ] **Step 1: Update Main() to load config and use it**

Replace the current `Main()` function (lines 14-105) with:

```xbase
User Function Main()
    Local cEsc      := Chr(27)
    Local cHome     := GetEnv("HOME", "")
    Local cModelsJs := cHome + "/.config/little-coder/models.json"
    Local aModels   := {}
    Local cDefModel
    Local cModel
    Local cSession  := NewSessionId()
    Local nWidth    := Min(UiTermWidth(80) - 4, 96)
    Local cInput
    Local cAgent
    Local cMemUser
    Local aHistory  := {}
    Local cSelectedAgent
    Local nErnestoTimeout
    Local oCfg
    Local cConfigPath := cHome + "/.config/shortcoder/config.json"
    Local nHistoryMax

    // Load config (write-once creates file if missing)
    oCfg := LoadConfig()

    // Read defaults from config (fallback to hardcoded if config unavailable)
    cDefModel   := ConfigGet(oCfg, "defaults.model",  "lfm25-1b-uncensored:latest")
    cAgent      := ConfigGet(oCfg, "defaults.agent",  "ollama")
    cMemUser    := ConfigGet(oCfg, "defaults.mem0_user", "default")
    nErnestoTimeout := ConfigGet(oCfg, "agents.ernesto.timeout", 90)
    nHistoryMax  := ConfigGet(oCfg, "features.history_max_entries", 100)

    LoadModels(cModelsJs, @aModels, @cDefModel)
    cModel := cDefModel

    ShowBBSHeader(cEsc, nWidth)
    ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)

    While .T.
        cInput := ConIn(cEsc + "[1;33m>" + cEsc + "[0m ")

        If ValType(cInput) == "U"
            Exit
        EndIf
        cInput := AllTrim(cInput)

        If Empty(cInput)
            Loop
        ElseIf Lower(cInput) == "/exit" .Or. Lower(cInput) == "/quit"
            Exit
        ElseIf Lower(cInput) == "/help"
            ShowBBSHelp(cEsc, nWidth, oCfg)
            Loop
        ElseIf Lower(cInput) == "/clear"
            cSession := NewSessionId()
            aHistory := {}
            ConOutRaw(cEsc + "[2J" + cEsc + "[H")
            ShowBBSHeader(cEsc, nWidth)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            Loop
        ElseIf Lower(cInput) == "/model"
            cModel := PickModel(cEsc, aModels, cModel, nWidth)
            Loop
        ElseIf Lower(cInput) == "/agent"
            cAgent := PickAgent(cEsc, cAgent, nWidth, oCfg)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            Loop
        ElseIf Lower(cInput) == "/mem0 list"
            RunMem0Agent(cEsc, cMemUser, nWidth, @aHistory, oCfg)
            Loop
        ElseIf Lower(Left(cInput, 10)) == "/mem0 add "
            cInput := SubStr(cInput, 11)
            RunMem0Add(cEsc, cMemUser, cInput, nWidth, @aHistory, oCfg)
            Loop
        ElseIf Lower(cInput) == "/mem0 clear"
            RunMem0Clear(cEsc, cMemUser, nWidth, @aHistory, oCfg)
            Loop
        ElseIf Lower(cInput) == "/history"
            ShowHistory(cEsc, aHistory, nWidth)
            Loop
        ElseIf Lower(Left(cInput, 9)) == "/timeout "
            If Val(SubStr(cInput, 10)) > 0
                nErnestoTimeout := Val(SubStr(cInput, 10))
                ConfigSet(oCfg, "agents.ernesto.timeout", nErnestoTimeout)
                SaveConfig(oCfg, cConfigPath)
            EndIf
            ConOut(cEsc + "[2m  ernesto timeout: " + AllTrim(Str(nErnestoTimeout)) + "s" + cEsc + "[0m")
            Loop
        ElseIf Lower(cInput) == "/reload"
            oCfg := LoadConfig()
            cModel    := ConfigGet(oCfg, "defaults.model", cModel)
            cAgent    := ConfigGet(oCfg, "defaults.agent", cAgent)
            cMemUser  := ConfigGet(oCfg, "defaults.mem0_user", cMemUser)
            nErnestoTimeout := ConfigGet(oCfg, "agents.ernesto.timeout", nErnestoTimeout)
            nHistoryMax  := ConfigGet(oCfg, "features.history_max_entries", nHistoryMax)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            ConOut(cEsc + "[2m  [RELOAD] Config reloaded from " + cConfigPath + cEsc + "[0m")
            Loop
        ElseIf Lower(Left(cInput, 7)) == "/config"
            RunConfigCmd(cEsc, oCfg, cConfigPath, cInput, nWidth, @aHistory)
            Loop
        Else
            ShowUserMessage(cEsc, cInput, nWidth)

            // ORQUESTRACAO: Decide qual agente usar baseado no conteudo
            cSelectedAgent := DetectAgent(cInput, cAgent, oCfg)

            If cSelectedAgent == "mem0"
                RunMem0Agent(cEsc, cMemUser, nWidth, @aHistory, oCfg)
            ElseIf cSelectedAgent == "ernesto"
                RunErnestoAgent(cEsc, cInput, cModel, nWidth, @aHistory, nErnestoTimeout, oCfg)
            ElseIf cSelectedAgent == "agnes"
                RunAgnesAgent(cEsc, cInput, nWidth, @aHistory, oCfg)
            ElseIf cSelectedAgent == "orchestrator"
                RunOrchestratorAgent(cEsc, cInput, aModels, cModel, nWidth, @aHistory, oCfg)
            Else
                RunOllamaAgent(cEsc, cInput, cModel, nWidth, @aHistory, oCfg)
            EndIf
        EndIf
    End

    ConOut(cEsc + "[2m[EOF] Conectado por " + cSession + cEsc + "[0m")
Return
```

- [ ] **Step 2: Update function signatures to accept oCfg**

Update these function signatures to accept the optional `oCfg` parameter:

In `RunOllamaAgent` (line 771): add `, oCfg` at end
In `RunAgnesAgent` (line 832): add `, oCfg` at end  
In `RunErnestoAgent` (line 1410): add `, oCfg` at end
In `RunMem0Agent` (line 1342): add `, oCfg` at end
In `RunMem0Add` (line 1465): add `, oCfg` at end
In `RunMem0Clear` (line 1498): add `, oCfg` at end
In `RunOrchestratorAgent` (line 1039): add `, oCfg` at end
In `DetectAgent` (line 1527): add `, oCfg` at end
In `ShowBBSHelp` (line 641): add `, oCfg` at end
In `PickAgent` (line 681): add `, oCfg` at end

All these functions get `oCfg` as a new optional last parameter. Inside each, use `ConfigGet(oCfg, "theme.colors.agent_<name>", "<default>")` instead of hardcoded colors.

- [ ] **Step 3: Update AgentColor() to use config**

Replace the `AgentColor` function (lines 594-607):

```xbase
Static Function AgentColor(cAgent, oCfg)
    Local cColor := ConfigGet(oCfg, "theme.colors.agent_" + Lower(cAgent), "1;37")
    Return cColor
End
```

- [ ] **Step 4: Update DetectAgent() to use config keywords**

Replace `DetectAgent` (lines 1519-1557):

```xbase
Static Function DetectAgent(cInput, cDefaultAgent, oCfg)
    Local cLower := Lower(cInput)
    Local aErnestoKW, aMem0KW, i

    // Regra 1: Comandos mem0 explicitos
    If Left(cLower, 10) == "/mem0 " .Or. cLower == "/mem0 list" .Or. cLower == "/mem0 add" .Or. cLower == "/mem0 clear"
        Return "mem0"
    EndIf

    // Regra 2: Palavras-chave de dominio — so se agente default e ollama
    If Lower(cDefaultAgent) != "ollama"
        Return cDefaultAgent
    EndIf

    // Keywords do config (fallback: hardcoded defaults)
    aErnestoKW := ConfigGet(oCfg, "routing.ernesto_keywords", ;
        {"campo","tabela","sx2","sx3","six","formulario","rotina","como funciona","onde esta","o que e","query","sql","trigger","indice","protheus","advpl","tlpp","totvs","mata","finan","se1","sa1","sb1","sc1","sd1","sf1","sg1","sh1","d_e_l_e_t_","xfilial","fwexecstatement","tcquery","dbquery","entrada","rotina m","user function","usf_","paramixb"})
    aMem0KW := ConfigGet(oCfg, "routing.mem0_keywords", {"/mem0","memoria","lembrar","store"})

    For i := 1 To Len(aErnestoKW)
        If AllTrim(aErnestoKW[i]) $ cLower
            Return "ernesto"
        EndIf
    Next i

    For i := 1 To Len(aMem0KW)
        If AllTrim(aMem0KW[i]) $ cLower
            Return "mem0"
        EndIf
    Next i

Return cDefaultAgent
End
```

- [ ] **Step 5: Add RunConfigCmd() function**

Add after `RunMem0Clear` (after line 1517):

```xbase
/*/{Protheus.doc} RunConfigCmd
    Processa comandos /config: show, set, reset.
@type function
/*/
Static Function RunConfigCmd(cEsc, oCfg, cConfigPath, cCmd, nWidth, aHistory)
    Local nInner := nWidth - 2
    Local cSubCmd, cArg1, cArg2
    Local cLine
    Local lOk

    cCmd := SubStr(cCmd, 8)  // remove "/config"
    cCmd := AllTrim(cCmd)

    If Empty(cCmd)
        // SHOW: exibir config atual
        ConOut("")
        ConOut(BoxTopD(cEsc, nInner, "1;33"))
        ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
        ConOut(BoxTitleD(cEsc, "[ CONFIG ]", nInner, "1;33", "1;36"))
        ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
        ConOut(BoxDivD(cEsc, nInner, "1;33"))

        // defaults
        ConOut(BoxSection(cEsc, "DEFAULTS", nInner, "1;33"))
        cLine := "  model:    " + AllTrim(Str(ConfigGet(oCfg, "defaults.model", "lfm25-1b-uncensored:latest")))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  agent:    " + AllTrim(Str(ConfigGet(oCfg, "defaults.agent", "ollama")))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  mem0 user:" + AllTrim(Str(ConfigGet(oCfg, "defaults.mem0_user", "default")))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        ConOut(BoxBlank(cEsc, nInner, "1;33"))

        // theme
        ConOut(BoxSection(cEsc, "THEME", nInner, "1;33"))
        cLine := "  border:   " + AllTrim(Str(ConfigGet(oCfg, "theme.border_style", "box")))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  banner:   " + AllTrim(Str(ConfigGet(oCfg, "theme.banner_style", "ascii")))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        ConOut(BoxBlank(cEsc, nInner, "1;33"))

        // agents
        ConOut(BoxSection(cEsc, "AGENTS", nInner, "1;33"))
        For Each cAgentName In {"ollama","mem0","ernesto","agnes","orchestrator"}
            cLine := "  [" + AllTrim(Str(ConfigGet(oCfg, "agents." + cAgentName + ".enabled", .T.))) + "] " + Upper(cAgentName)
            ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        Next
        ConOut(BoxBlank(cEsc, nInner, "1;33"))

        // features
        ConOut(BoxSection(cEsc, "FEATURES", nInner, "1;33"))
        cLine := "  history:  " + AllTrim(Str(ConfigGet(oCfg, "features.history_max_entries", 100))) + " entries"
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  mem0:     " + AllTrim(Str(ConfigGet(oCfg, "features.mem0_enabled", .T.)))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  streaming:" + AllTrim(Str(ConfigGet(oCfg, "features.streaming_enabled", .F.)))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))

        ConOut(BoxBottomD(cEsc, nInner, "1;33"))
        ConOut("")

    ElseIf Lower(Left(cCmd, 3)) == "set"
        // SET: /config set <path> <value>
        cArg1 := AllTrim(SubStr(cCmd, 4))
        // split on first space to get path and value
        Local nSp := At(" ", cArg1)
        If nSp > 0
            cArg1 := AllTrim(SubStr(cArg1, 1, nSp - 1))
            cArg2 := AllTrim(SubStr(cArg1, nSp + 1)) // BUG: should be cArg1 not cArg1 again
            // Fix: re-parse
            cArg1 := AllTrim(SubStr(cCmd, 4))
            nSp := At(" ", cArg1)
            If nSp > 0
                cArg1 := AllTrim(SubStr(cArg1, 1, nSp - 1))
                cArg2 := AllTrim(SubStr(cArg1, nSp + 1))
            Else
                cArg2 := ""
            EndIf
        Else
            cArg2 := ""
        EndIf

        If Empty(cArg1)
            ConOut(cEsc + "[1;31m  [ERROR] Usage: /config set <path> <value>" + cEsc + "[0m")
            Loop
        EndIf

        // Parse value type
        Local xValue
        If cArg2 == "true" .Or. cArg2 == "TRUE" .Or. cArg2 == "1"
            xValue := .T.
        ElseIf cArg2 == "false" .Or. cArg2 == "FALSE" .Or. cArg2 == "0"
            xValue := .F.
        ElseIf Val(cArg2) != 0 .Or. cArg2 == "0"
            xValue := Val(cArg2)
        Else
            xValue := cArg2
        EndIf

        lOk := ConfigSet(oCfg, cArg1, xValue)
        If lOk
            If SaveConfig(oCfg, cConfigPath)
                ConOut("")
                ConOut(BoxTop(cEsc, nInner, "1;32"))
                ConOut(BoxLineAuto(cEsc, cEsc + "[32m[OK]     " + cEsc + "[37m" + cArg1 + " = " + cArg2 + cEsc + "[0m", nInner, "1;32"))
                ConOut(BoxBottom(cEsc, nInner, "1;32"))
                ConOut("")
            Else
                ConOut(cEsc + "[1;31m  [ERROR] Could not save config to disk" + cEsc + "[0m")
            EndIf
        Else
            ConOut("")
            ConOut(BoxTop(cEsc, nInner, "1;31"))
            ConOut(BoxLineAuto(cEsc, cEsc + "[31m[ERROR]  Invalid path: " + cArg1 + cEsc + "[0m", nInner, "1;31"))
            ConOut(BoxBottom(cEsc, nInner, "1;31"))
            ConOut("")
        EndIf

    ElseIf Lower(cCmd) == "reset"
        // RESET: delete config file, reload with defaults
        Local cOldPath := cConfigPath
        If FDelete(cOldPath)
            oCfg := LoadConfig()
            cModel    := ConfigGet(oCfg, "defaults.model", cModel)
            cAgent    := ConfigGet(oCfg, "defaults.agent", cAgent)
            cMemUser  := ConfigGet(oCfg, "defaults.mem0_user", cMemUser)
            nErnestoTimeout := ConfigGet(oCfg, "agents.ernesto.timeout", nErnestoTimeout)
            ConOut("")
            ConOut(BoxTop(cEsc, nInner, "1;33"))
            ConOut(BoxLineAuto(cEsc, cEsc + "[33m[RESET]  Config reset to defaults" + cEsc + "[0m", nInner, "1;33"))
            ConOut(BoxBottom(cEsc, nInner, "1;33"))
            ConOut("")
        Else
            ConOut(cEsc + "[1;31m  [ERROR] Could not delete config file" + cEsc + "[0m")
        EndIf
    Else
        ConOut(cEsc + "[1;33m  [HELP] /config             — Show current config" + cEsc + "[0m")
        ConOut(cEsc + "[1;33m  [HELP] /config set <p> <v> — Set config value" + cEsc + "[0m")
        ConOut(cEsc + "[1;33m  [HELP] /config reset       — Reset to defaults" + cEsc + "[0m")
    EndIf

    aAdd(aHistory, {"config", cCmd, 0})
Return Nil
```

Wait — I noticed a bug in the set parsing. Let me fix it:

```xbase
        // Parse: /config set <path> <value>
        cArg1 := AllTrim(SubStr(cCmd, 4))  // everything after "set"
        Local nSp2 := At(" ", cArg1)
        If nSp2 > 0
            cArg1 := AllTrim(SubStr(cArg1, 1, nSp2 - 1))
            cArg2 := AllTrim(SubStr(cArg1, nSp2 + 1)) // BUG - should use cArg1 original
        Else
            cArg2 := ""
        EndIf
```

Actually let me rewrite this cleanly:

```xbase
    ElseIf Lower(Left(cCmd, 3)) == "set"
        // Parse: "set <path> <value>"
        Local cRest := AllTrim(SubStr(cCmd, 4))
        Local nSpPos := At(" ", cRest)
        Local cSetPath, cSetValue
        If nSpPos > 0
            cSetPath  := AllTrim(SubStr(cRest, 1, nSpPos - 1))
            cSetValue := AllTrim(SubStr(cRest, nSpPos + 1))
        Else
            cSetPath  := cRest
            cSetValue := ""
        EndIf

        If Empty(cSetPath)
            ConOut(cEsc + "[1;31m  [ERROR] Usage: /config set <path> <value>" + cEsc + "[0m")
            Loop
        EndIf

        // Parse value type
        Local xValue
        If Lower(cSetValue) == "true" .Or. cSetValue == "1"
            xValue := .T.
        ElseIf Lower(cSetValue) == "false" .Or. cSetValue == "0"
            xValue := .F.
        ElseIf Val(cSetValue) != 0 .Or. cSetValue == "0"
            xValue := Val(cSetValue)
        Else
            xValue := cSetValue
        EndIf

        lOk := ConfigSet(oCfg, cSetPath, xValue)
        If lOk
            If SaveConfig(oCfg, cConfigPath)
                ConOut("")
                ConOut(BoxTop(cEsc, nInner, "1;32"))
                ConOut(BoxLineAuto(cEsc, cEsc + "[32m[OK]     " + cEsc + "[37m" + cSetPath + " = " + cSetValue + cEsc + "[0m", nInner, "1;32"))
                ConOut(BoxBottom(cEsc, nInner, "1;32"))
                ConOut("")
            Else
                ConOut(cEsc + "[1;31m  [ERROR] Could not save config to disk" + cEsc + "[0m")
            EndIf
        Else
            ConOut("")
            ConOut(BoxTop(cEsc, nInner, "1;31"))
            ConOut(BoxLineAuto(cEsc, cEsc + "[31m[ERROR]  Invalid path: " + cSetPath + cEsc + "[0m", nInner, "1;31"))
            ConOut(BoxBottom(cEsc, nInner, "1;31"))
            ConOut("")
        EndIf
```

- [ ] **Step 6: Compile and test**

```bash
cd /home/peder/Projetos/shortcoder
advplc build shortcoder.prw -o shortcoder

# Clean test
rm -f ~/.config/shortcoder/config.json
printf '/config\n/exit\n' | ./shortcoder

# Set and verify
printf '/config set agents.ernesto.timeout 120\n/config\n/exit\n' | ./shortcoder

# Reset
printf '/config reset\n/config\n/exit\n' | ./shortcoder

# Reload
printf '/reload\n/exit\n' | ./shortcoder
```

- [ ] **Step 7: Run existing tests to verify backward compatibility**

```bash
cd /home/peder/Projetos/shortcoder
printf '/help\n/exit\n' | ./shortcoder
printf '2+2\n/exit\n' | ./shortcoder
printf '/history\n/exit\n' | ./shortcoder
printf '/model\n1\n/exit\n' | ./shortcoder
printf '/agent\n1\n/exit\n' | ./shortcoder
printf '/clear\n/history\n/exit\n' | ./shortcoder
```

All should pass as before.

- [ ] **Step 8: Commit**

```bash
git add shortcoder.prw tests/config-tests.sh
git commit -m "feat: integrate config into Main(), add /config and /reload commands"
```

---

## Task 3: Dynamic Agent Colors from Config

**Files:**
- Modify: `shortcoder.prw` — AgentColor, PickAgent, agent functions

**Interfaces:**
- Consumes: `ConfigGet(oCfg, ...)` from Task 1
- Produces: agent colors read from `theme.colors.agent_<name>`

- [ ] **Step 1: Update AgentColor() to use config**

Replace lines 594-607 with:

```xbase
Static Function AgentColor(cAgent, oCfg)
    Local cColor := ConfigGet(oCfg, "theme.colors.agent_" + Lower(cAgent), "1;37")
    Return cColor
End
```

- [ ] **Step 2: Update all agent call sites to pass oCfg**

In `Main()` (after Task 2 changes), the call sites already pass `oCfg`:
- `RunOllamaAgent(cEsc, cInput, cModel, nWidth, @aHistory, oCfg)` — line ~99
- `RunAgnesAgent(cEsc, cInput, nWidth, @aHistory, oCfg)` — line ~95
- `RunErnestoAgent(cEsc, cInput, cModel, nWidth, @aHistory, nErnestoTimeout, oCfg)` — line ~93
- `RunOrchestratorAgent(cEsc, cInput, aModels, cModel, nWidth, @aHistory, oCfg)` — line ~97
- `RunMem0Agent(cEsc, cMemUser, nWidth, @aHistory, oCfg)` — line ~91

Update the function signatures at definitions to accept `oCfg`:

In `RunOllamaAgent` (line 771), change:
```xbase
Static Function RunOllamaAgent(cEsc, cPrompt, cModel, nWidth, aHistory, oCfg)
```
And replace hardcoded color `"1;36"` in ConOut calls with `ConfigGet(oCfg, "theme.colors.agent_ollama", "1;36")`.

Same pattern for all other agent functions:
- `RunAgnesAgent`: replace `"1;33"` → `ConfigGet(oCfg, "theme.colors.agent_agnes", "1;33")`
- `RunErnestoAgent`: replace `"1;35"` → `ConfigGet(oCfg, "theme.colors.agent_ernesto", "1;35")`
- `RunMem0Agent`: replace `"1;32"` → `ConfigGet(oCfg, "theme.colors.agent_mem0", "1;32")`
- `RunOrchestratorAgent`: replace `"1;31"` → `ConfigGet(oCfg, "theme.colors.agent_orchestrator", "1;31")`

In `PickAgent` (line 681), change signature to `PickAgent(cEsc, cCurrent, nWidth, oCfg)` and use config colors for option display.

In `ShowBBSHelp` (line 641), change signature to `ShowBBSHelp(cEsc, nWidth, oCfg)` and add `/config` and `/reload` to the help output.

- [ ] **Step 3: Compile and test color customization**

```bash
cd /home/peder/Projetos/shortcoder
advplc build shortcoder.prw -o shortcoder

# Set custom colors
printf '/config set theme.colors.agent_ollama 1;31\n/config set theme.colors.agent_agnes 1;32\n/exit\n' | ./shortcoder

# Verify /config shows updated colors
printf '/config\n/exit\n' | ./shortcoder
```

- [ ] **Step 4: Commit**

```bash
git add shortcoder.prw
git commit -m "feat: dynamic agent colors from config theme section"
```

---

## Task 4: Border Style and Banner Style from Config

**Files:**
- Modify: `shortcoder.prw` — ShowBBSHeader, box drawing functions

**Interfaces:**
- Consumes: `ConfigGet(oCfg, "theme.border_style", ...)` and `ConfigGet(oCfg, "theme.banner_style", ...)`
- Produces: dynamic border and banner rendering

- [ ] **Step 1: Add border style helper**

Add after `BoxBottom` (around line 526):

```xbase
/*/{Protheus.doc} GetBorderStyle
    Retorna o estilo de borda atual do config: "box" ou "double"
@type function
/*/
Static Function GetBorderStyle(oCfg)
    Return ConfigGet(oCfg, "theme.border_style", "box")
End

/*/{Protheus.doc} GetBannerStyle
    Retorna o estilo do banner: "ascii" ou "text"
@type function
/*/
Static Function GetBannerStyle(oCfg)
    Return ConfigGet(oCfg, "theme.banner_style", "ascii")
End
```

- [ ] **Step 2: Update ShowBBSHeader to support text banner style**

Replace the banner portion in `ShowBBSHeader` (lines 397-435). After the top border lines, add a conditional:

```xbase
    // Banner content
    If Lower(GetBannerStyle(oCfg)) == "text"
        ConOut(cEsc + "[1;33m ║" + cEsc + "[1;36m" + PadCenter("SHORTCODER", nInner) + cEsc + "[1;33m║" + cEsc + "[0m")
        ConOut(cEsc + "[1;33m ║" + cEsc + "[2m" + PadCenter("Configurable AI Harness", nInner) + cEsc + "[1;33m║" + cEsc + "[0m")
    Else
        // Original ASCII art banner (lines 412-429)
        If nInner >= nLogoW
            For i := 1 To Len(cWord)
                aAdd(aLetters, BigFont(SubStr(cWord, i, 1)))
            Next i
            nPad := Int((nInner - nLogoW) / 2)
            For r := 1 To 5
                cRow := ""
                For i := 1 To Len(aLetters)
                    aGlyph := aLetters[i]
                    cRow += StrTran(StrTran(aGlyph[r], "#", "█"), ".", " ")
                    If i < Len(aLetters)
                        cRow += " "
                    EndIf
                Next i
                ConOut(cEsc + "[1;33m ║" + Replicate(" ", nPad) + cEsc + "[1;36m" + cRow + cEsc + "[1;33m" + Replicate(" ", nInner - nPad - nLogoW) + "║" + cEsc + "[0m")
            Next r
        Else
            ConOut(cEsc + "[1;33m ║" + cEsc + "[1;36m" + PadCenter("SHORTCODER", nInner) + cEsc + "[1;33m║" + cEsc + "[0m")
        EndIf
    EndIf
```

Note: `aLetters` and `nLogoW` are local vars already declared in `ShowBBSHeader`. The `cWord := "SHORTCODER"` is also already there. Just wrap the ASCII art block in the `Else` branch.

- [ ] **Step 3: Add double-border variants of box functions**

Add after the existing `BoxBottom` function (after line 525):

```xbase
// Double-border variants (for when theme.border_style == "double")
Static Function BoxTopDbl(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ╔" + Replicate("═", nInner) + "╗" + cEsc + "[0m"

Static Function BoxDivDbl(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ╠" + Replicate("═", nInner) + "╣" + cEsc + "[0m"

Static Function BoxBottomDbl(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ╚" + Replicate("═", nInner) + "╝" + cEsc + "[0m"

Static Function BoxLineDbl(cEsc, cContent, nVisLen, nInner, cColor)
    Local nPad := Max(0, nInner - nVisLen)
Return cEsc + "[" + cColor + "m ║" + cEsc + "[0m" + cContent + Replicate(" ", nPad) + cEsc + "[" + cColor + "m║" + cEsc + "[0m"

Static Function BoxLineAutoDbl(cEsc, cColoredText, nInner, cColor)
    Local nVis := Utf8Len(StripANSI(cEsc, cColoredText)) + 1
Return BoxLineDbl(cEsc, " " + cColoredText, nVis, nInner, cColor)
```

- [ ] **Step 4: Create a wrapper function for box rendering**

Add after `BoxLineAuto` (after line 587):

```xbase
/*/{Protheus.doc} BoxTopX / BoxDivX / BoxBottomX / BoxLineX / BoxLineAutoX
    Versoes que escolhem entre borda simples (box) e dupla (double)
    baseado no theme.border_style do config.
@type function
/*/
Static Function BoxTopX(cEsc, nInner, cColor, oCfg)
    If Lower(ConfigGet(oCfg, "theme.border_style", "box")) == "double"
        Return BoxTopDbl(cEsc, nInner, cColor)
    EndIf
Return BoxTop(cEsc, nInner, cColor)

Static Function BoxDivX(cEsc, nInner, cColor, oCfg)
    If Lower(ConfigGet(oCfg, "theme.border_style", "box")) == "double"
        Return BoxDivDbl(cEsc, nInner, cColor)
    EndIf
Return BoxDiv(cEsc, nInner, cColor)

Static Function BoxBottomX(cEsc, nInner, cColor, oCfg)
    If Lower(ConfigGet(oCfg, "theme.border_style", "box")) == "double"
        Return BoxBottomDbl(cEsc, nInner, cColor)
    EndIf
Return BoxBottom(cEsc, nInner, cColor)

Static Function BoxLineX(cEsc, cContent, nVisLen, nInner, cColor, oCfg)
    If Lower(ConfigGet(oCfg, "theme.border_style", "box")) == "double"
        Return BoxLineDbl(cEsc, cContent, nVisLen, nInner, cColor)
    EndIf
Return BoxLine(cEsc, cContent, nVisLen, nInner, cColor)

Static Function BoxLineAutoX(cEsc, cColoredText, nInner, cColor, oCfg)
    If Lower(ConfigGet(oCfg, "theme.border_style", "box")) == "double"
        Return BoxLineAutoDbl(cEsc, cColoredText, nInner, cColor)
    EndIf
Return BoxLineAuto(cEsc, cColoredText, nInner, cColor)
```

- [ ] **Step 5: Update all agent display functions to use X variants**

Replace all `BoxTop(cEsc, nInner, cColor)` calls in agent functions with `BoxTopX(cEsc, nInner, cColor, oCfg)`.
Same for `BoxDiv`, `BoxBottom`, `BoxLine`, `BoxLineAuto`.

This applies to:
- `RunOllamaAgent` (lines ~814-818)
- `RunAgnesAgent` (lines ~882-887)
- `RunErnestoAgent` (lines ~1450-1455)
- `RunMem0Agent` (lines ~1395-1400)
- `RunMem0Add` (lines ~1474-1481)
- `RunMem0Clear` (lines ~1505-1512)
- `ShowOrchestratorBox` (lines ~1221-1228)
- `ShowUserMessage` (lines ~1567-1572)

- [ ] **Step 6: Compile and test**

```bash
cd /home/peder/Projetos/shortcoder
advplc build shortcoder.prw -o shortcoder

# Test default (box)
printf '/exit\n' | ./shortcoder

# Test double border
printf '/config set theme.border_style double\n/exit\n' | ./shortcoder

# Test text banner
printf '/config set theme.banner_style text\n/exit\n' | ./shortcoder

# Test both
printf '/config set theme.border_style double\n/config set theme.banner_style text\n/exit\n' | ./shortcoder
```

- [ ] **Step 7: Commit**

```bash
git add shortcoder.prw
git commit -m "feat: dynamic border style and banner style from config"
```

---

## Task 5: Run Existing Tests + Add Config Tests

**Files:**
- Modify: `tests/config-tests.sh` — add remaining test cases
- Modify: `shortcoder.prw` — ensure all changes compile

**Interfaces:**
- Consumes: all previous tasks
- Produces: passing test suite

- [ ] **Step 1: Run full existing test suite**

```bash
cd /home/peder/Projetos/shortcoder
./tests/config-tests.sh
```

- [ ] **Step 2: Add comprehensive config test cases**

Append to `tests/config-tests.sh`:

```bash
# Test 9: Theme color change reflected in output
echo "[Test 9] Theme color change"
printf '/config set theme.colors.primary 1;31\n/exit\n' | "$BIN" 2>&1 | grep -q "1;31" && \
    pass "Primary color updated to red" || \
    fail "Primary color should be updated"

# Test 10: Agent disable/enable
echo "[Test 10] Agent enable/disable"
printf '/config set agents.agnes.enabled false\n/config\n/exit\n' | "$BIN" 2>&1
# Verify config file has the change
grep -q '"enabled": false' "$CONFIG_FILE" && \
    pass "Agent enabled flag persisted" || \
    fail "Agent enabled flag should be persisted"

# Test 11: Invalid config JSON — should not crash
echo "[Test 11] Invalid config JSON recovery"
cp "$CONFIG_FILE" "${CONFIG_FILE}.valid"
echo "{invalid json" > "$CONFIG_FILE"
output=$(printf '/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "SHORTCODER"; then
    pass "Recovers from invalid config JSON"
else
    fail "Should recover from invalid config JSON"
fi
# Restore valid config
mv "${CONFIG_FILE}.valid" "$CONFIG_FILE"

# Test 12: Routing keyword addition
echo "[Test 12] Custom routing keywords"
# Note: arrays in JSON config set via /config set are tricky; test that
# the default keywords still work
output=$(printf 'o que e o campo A1_COD\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -qi "ernesto\|AGENT"; then
    pass "Ernesto routing still works with defaults"
else
    fail "Ernesto routing should work"
fi

# Test 13: History max entries config
echo "[Test 13] History max entries"
printf '/config set features.history_max_entries 50\n/config\n/exit\n' | "$BIN" 2>&1
grep -q '"history_max_entries": 50' "$CONFIG_FILE" && \
    pass "History max entries persisted" || \
    fail "History max entries should be persisted"

# Test 14: Full round-trip: set, reload, verify
echo "[Test 14] Full round-trip: set → reload → verify"
printf '/config set defaults.model qwen2.5:latest\n/reload\n/config\n/exit\n' | "$BIN" 2>&1
grep -q '"model": "qwen2.5:latest"' "$CONFIG_FILE" && \
    pass "Round-trip: value persisted and reloaded" || \
    fail "Round-trip should preserve value"

echo ""
echo "=== All Config Tests Complete ==="
```

- [ ] **Step 3: Run full test suite**

```bash
cd /home/peder/Projetos/shortcoder
./tests/config-tests.sh
```

Expected: all 14 tests pass.

- [ ] **Step 4: Update README.md**

Add to README.md after the "Comandos" section:

```markdown
## Configuracao

O shortcoder usa `~/.config/shortcoder/config.json` para todas as configuracoes.
O arquivo e criado automaticamente na primeira execucao e NUNCA sobrescrito.

```
/config            — Ver configuracao atual
/config set <p> <v> — Definir valor (ex: /config set agents.ernesto.timeout 120)
/config reset      — Reseta para padroes
/reload            — Recarrega config do disco
```

Valores configuraveis:
| Caminho | Tipo | Padrao | Descricao |
|---------|------|--------|-----------|
| `defaults.model` | string | `lfm25-1b-uncensored:latest` | Modelo LLM padrao |
| `defaults.agent` | string | `ollama` | Agente padrao |
| `defaults.mem0_user` | string | `default` | User ID do mem0 |
| `agents.<name>.enabled` | bool | `true` | Habilitar/desabilitar agente |
| `agents.<name>.timeout` | int | variavel | Timeout HTTP em segundos |
| `agents.<name>.url` | string | variavel | URL do endpoint |
| `theme.colors.*` | string | variavel | Codigos ANSI SGR |
| `theme.border_style` | string | `box` | `box` ou `double` |
| `theme.banner_style` | string | `ascii` | `ascii` ou `text` |
| `routing.ernesto_keywords` | array | lista completa | Palavras-chave para roteamento ernesto |
| `features.history_max_entries` | int | `100` | Limite de entradas no historico |
| `features.streaming_enabled` | bool | `false` | Streaming de respostas (futuro) |
```

- [ ] **Step 5: Final compile and full test**

```bash
cd /home/peder/Projetos/shortcoder
advplc build shortcoder.prw -o shortcoder
./tests/config-tests.sh
```

- [ ] **Step 6: Final commit**

```bash
git add shortcoder.prw tests/config-tests.sh README.md
git commit -m "feat: complete configurable harness — border, banner, routing, theme from config"
```

---

## Self-Review

### Spec Coverage Check

| Spec Requirement | Task | Status |
|-----------------|------|--------|
| LoadConfig() + write-once | Task 1 | ✅ |
| ConfigGet() with defaults | Task 1 | ✅ |
| ConfigSet() with dot-notation | Task 1 | ✅ |
| SaveConfig() | Task 1 | ✅ |
| /config show | Task 2 | ✅ |
| /config set | Task 2 | ✅ |
| /config reset | Task 2 | ✅ |
| /reload | Task 2 | ✅ |
| Main() uses config | Task 2 | ✅ |
| AgentColor from config | Task 3 | ✅ |
| All agent functions use oCfg | Task 3 | ✅ |
| Border style from config | Task 4 | ✅ |
| Banner style from config | Task 4 | ✅ |
| Routing keywords from config | Task 2 (DetectAgent) | ✅ |
| Backward compatibility | Task 5 (tests) | ✅ |
| Invalid JSON recovery | Task 5 (test 11) | ✅ |
| Write-once guarantee | Task 1 (LoadConfig) | ✅ |
| Tests for all features | Task 5 | ✅ |

### Placeholder Scan
- No "TBD", "TODO", or "implement later" found.
- All code blocks are complete and self-contained.
- All function signatures specified.

### Type Consistency
- `oCfg` is consistently `JsonObject` throughout all tasks.
- `ConfigGet` return type is `any` (dynamic in X-Polio).
- `ConfigSet` returns `logical` (.T./.F.).
- `SaveConfig` returns `logical`.
- All parameter lists include `oCfg` as last parameter in agent functions.

### Gaps Found and Fixed
- **Bug in RunConfigCmd set parsing**: initially had `SubStr(cArg1, nSp + 1)` referencing wrong variable. Fixed in Step 5 with clean `cRest`/`nSp2` parsing.
- **Missing `FDelete`**: X-Polio has `DelFile()` not `FDelete()`. Need to use `DelFile(cOldPath)` instead.
  - Fix: Replace `FDelete(cOldPath)` with `DelFile(cOldPath)` in Task 2 Step 5 `/config reset` handler.
- **Missing `StrTokArray`**: This function may not exist in this X-Polio runtime. Need to implement token splitting manually.
  - Fix: Replace `StrTokArray(cPath, ".")` in ConfigGet/ConfigSet with a manual dot-split loop.

Let me fix the StrTokArray issue — add a helper:

```xbase
/*/{Protheus.doc} SplitDotPath
    Divide dot-notation path em array de partes.
    Ex: "agents.ernesto.timeout" → {"agents","ernesto","timeout"}
@type function
/*/
Static Function SplitDotPath(cPath)
    Local aParts := {}
    Local cPart := ""
    Local nLen := Len(cPath)
    Local i, cChar
    For i := 1 To nLen
        cChar := SubStr(cPath, i, 1)
        If cChar == "."
            If !Empty(cPart)
                aAdd(aParts, cPart)
                cPart := ""
            EndIf
        Else
            cPart := cPart + cChar
        EndIf
    Next i
    If !Empty(cPart)
        aAdd(aParts, cPart)
    EndIf
Return aParts
End
```

Then replace all `StrTokArray(cPath, ".")` with `SplitDotPath(cPath)`.

And fix `FDelete` → `DelFile`:
- In Task 2 Step 5, line `If FDelete(cOldPath)` → `If DelFile(cOldPath)`

### Revised Task 1 — Config Core Functions (with fixes)

In the `ConfigGet` function, replace:
```xbase
    aParts := StrTokArray(cPath, ".")
```
With:
```xbase
    aParts := SplitDotPath(cPath)
```

In the `ConfigSet` function, replace:
```xbase
    aParts := StrTokArray(cPath, ".")
```
With:
```xbase
    aParts := SplitDotPath(cPath)
```

Add `SplitDotPath` function right after `SaveConfig` (before Task 2).

### Revised Task 2 — Main Integration (with fixes)

In `RunConfigCmd`, replace `FDelete(cOldPath)` with `DelFile(cOldPath)`.

---

## Execution Note

After all tasks are complete, run the full test suite one final time:

```bash
cd /home/peder/Projetos/shortcoder
rm -f ~/.config/shortcoder/config.json
./tests/config-tests.sh
printf '/help\n/exit\n' | ./shortcoder
printf '2+2\n/exit\n' | ./shortcoder
printf '/mem0 list\n/exit\n' | ./shortcoder
```

All should pass. Then rebuild the release binary:

```bash
cd /home/peder/Projetos/shortcoder
advplc build shortcoder.prw -o shortcoder
cp shortcoder ~/.local/bin/shortcoder
```
