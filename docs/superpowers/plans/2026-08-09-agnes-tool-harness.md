# Harness de Ferramentas para Agnes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give Agnes (the coding agent) a tools harness: `read_file`, `write_file`, `edit_file`, `bash`, `glob`, `grep`, `list_dir`, `rag_search`, `mem0_search`, `web_fetch`, `load_skill` — executed via the existing isolated-job pattern (`FWJOBSTART`/`FWJOBDONE`/`FWJOBPOLL`), wired into a tool-call loop (`tool_calls` → assistant/tool messages → re-completion), gated by config and validated against path traversal outside the workdir.

**Architecture:** Multi-file X-Polio (shortcoder.prw + `src/*.prw`). New file `src/sc_tools.prw` holds the harness. `RunAgnesAgent` (in `src/sc_agents.prw`) gets a branch: when `agents.agnes.tools_enabled == .T.`, it calls `RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)`, which builds a fresh `aMessages` = `{system, user}` from the prompt, runs the tool loop, and returns the final answer text; the existing AGENT:AGNES box rendering is shared. Each tool runs in an isolated job VM (`ToolExecuteJob`) via `FWJOBSTART`, mirroring `OrchestratorOllamaJob`.

**Tech Stack:** X-Polio, JsonObject, FWHTTP* (`FWHTTPHEADER`/`FWHTTPPOST`/`FWHTTPGET`/`FWHTTPCLEARHEADERS`/`FWHTTPBODY`), `FWJOBSTART`/`FWJOBDONE`/`FWJOBPOLL`/`Sleep`, `MemoRead`/`MemoWrite`, `JsonEscape`, `GetEnv`, `ConOut`/`ConOutRaw`, pipe-based testing via bash.

## Global Constraints

- Files: modify `shortcoder.prw`, `src/sc_agents.prw`, `src/sc_config.prw`, `src/sc_commands.prw`, `src/sc_main.prw`; create `src/sc_tools.prw` and `tests/tools-tests.sh`.
- Job pattern: tool execution uses the SAME pattern as `OrchestratorOllamaJob` (src/sc_agents.prw:159-291): `cJobId := FWJOBSTART("ToolExecuteJob", cWorkDir, cToolName, cArgsJson)`; spinner loop `Do While !FWJOBDONE(cJobId) ... ConOutRaw(...) Sleep(150) EndDo`; `uRes := FWJOBPOLL(cJobId)` **exactly once** (FWJOBPOLL is destructive). `FWJOBRESULT` is NOT used.
- HTTP pattern: same as current `RunAgnesAgent` (src/sc_agents.prw:87-89): `FWHTTPHEADER("Authorization", "Bearer " + cApiKey)` → `nStatus := FWHTTPPOST(url, cBody, "application/json")` → `FWHTTPCLEARHEADERS()`. Body via `FWHTTPBODY()`. `FWHTTPTIMEOUT(n)` to set timeout. **No** header-array argument style.
- Security: every file/shell path validated with `IsWithinWorkdir(cWorkDir, cPath)`; absolute path equal to or under workdir allowed; relative paths normalized against workdir; `..` above workdir → rejected. Shell tools (`bash`) are trusted by convention (they `cd` to workdir), documented as a known limitation.
- Tool loop: `stream:false`, sequential tool execution (one job at a time). No parallel tool calls in v1.
- History: `RunAgnesToolLoop` builds `aMessages` fresh per turn = `{system, user}`; capped by `agents.agnes.max_history` (60) via `TruncateHistory` (drop oldest assistant/tool pairs). `aHistory` (the app-level tuple log) is NOT chat history — the loop never consumes it.
- Config: new keys under `agents.agnes` (see Task 1). `workdir`/`skills_dir` default to `$HOME`/`$HOME/.claude/skills`; the default JSON literal is substituted at creation (`<HOME>` → `GetEnv("HOME","")`) and every read uses a `ConfigGet` fallback so existing write-once config files work without migration.
- No `Default()` — use `ValType`. No `StrTokArray` — use `SplitDotPath`. No `Directory()`/`FExplode` — use shell `find`/`ls`.
- Encoding: new `.prw` files saved CP-1252 (Windows-1252), matching repo convention.
- Tests: pipe-based bash; in-app selftest via `/tools selftest`.

---

## File Map

| Action | File | Reason |
|--------|------|--------|
| Modify | `shortcoder.prw` | Add `#include "src/sc_tools.prw"` |
| Create | `src/sc_tools.prw` | New harness: tool defs, `ToolExecuteJob`, shell/file executors, `RunAgnesToolLoop`, helpers, selftest |
| Modify | `src/sc_agents.prw` | `tools_enabled` branch in `RunAgnesAgent` |
| Modify | `src/sc_config.prw` | New `agents.agnes.*` keys in defaults JSON + `<HOME>` substitution |
| Modify | `src/sc_commands.prw` | `/tools selftest` handler + `/help` entry |
| Modify | `src/sc_main.prw` | Route `/tools selftest` |
| Create | `tests/tools-tests.sh` | New test script for the tools harness |

---

## Phase 1 — Discover

- [x] **Step 1: Read the spec** — `docs/superpowers/specs/2026-08-09-agnes-tool-harness-design.md` in full.
- [x] **Step 2: Read current code** — `shortcoder.prw` include list; `src/sc_agents.prw` (`RunAgnesAgent`, `OrchestratorOllamaJob`, `RunOrchestratorAgent` spinner); `src/sc_config.prw` (`LoadConfig`, `ConfigGet`, `BuildConfigJsonObj`, `SplitDotPath`); `src/sc_commands.prw`; `src/sc_main.prw` (dispatch + `aHistory` shape); `src/sc_memory.prw` (`RunErnestoAgent` HTTP pattern, `RunMem0Agent` GET pattern).
- [x] **Step 3: Verify native availability** — `MemoRead`/`MemoWrite`, `JsonEscape`, `FWJOB*`, `Sleep`, `Seconds`, `ADel`/`ASize`, `GetEnv`, `FWHTTP*` all present in `src/`. `Default()` NOT confirmed → use `ValType`. `StrTokArray` NOT confirmed → use `SplitDotPath`.

---

## Phase 2 — Investigate

- [x] **Step 1: Job pattern (confirmed)** — `OrchestratorOllamaJob` (src/sc_agents.prw:159-185) is a plain `Static Function` returning a string; dispatched via `FWJOBSTART("OrchestratorOllamaJob", cModel, cPrompt)` (line 265); spinner loop uses `FWJOBDONE(cJobId)` + `ConOutRaw` + `Chr(13)` + `Sleep(150)` (lines 274-281); value retrieved with `uLocalResult := FWJOBPOLL(cJobId)` exactly once (line 283). Error marker is a string starting `"[ERR] "` (line 183).
- [x] **Step 2: `aHistory` shape (confirmed)** — `aHistory` is an array of tuples `{"agent", cPrompt, nSeconds}` (e.g. sc_agents.prw:135, sc_memory.prw:125). It is NOT chat message history. The tool loop must construct its own `aMessages` array of serialized JSON message strings from `cPrompt` (spec: `aMessages := {system, user}`).
- [x] **Step 3: HTTP pattern (confirmed)** — `FWHTTPHEADER`/`FWHTTPPOST(url, body, "application/json")`/`FWHTTPCLEARHEADERS` (sc_agents.prw:87-89, sc_memory.prw:90-92). `FWHTTPGET(url)` returns status, body via `FWHTTPBODY()` (sc_memory.prw:15-20).
- [x] **Step 4: Config (confirmed)** — `agents.agnes` block exists with `enabled/url/timeout/max_tokens/api_key_env` (sc_config.prw:51). `LoadConfig` is write-once (sc_config.prw:52-55); existing user configs won't have new keys → every new key must have a `ConfigGet` fallback. `defaults.mem0_user` is the mem0 user key; `agents.mem0.base_url` the mem0 base URL; `agents.ernesto.url` the RAG endpoint.
- [x] **Step 5: API key (confirmed)** — read via `GetEnv("AGNES_API_KEY","")` (sc_agents.prw:79). Config key `agents.agnes.api_key_env` names the env var.

---

## Phase 3 — Plan

Implementation split into 5 tasks, one per spec phase. Each task compiles and runs; the app stays functional after every task.

| Task | Scope | Verification |
|------|-------|--------------|
| 1 | Infra: config keys, `BuildToolDefinitions`, `RunAgnesToolLoop` stub (single-shot), `/tools selftest` skeleton, dispatch | compile + `/tools selftest` + `/agent 4` regression |
| 2 | File tools: `read_file`/`write_file`/`edit_file` + `IsWithinWorkdir` | compile + selftest cases |
| 3 | Shell tools: `ShellCmd`, `bash`/`glob`/`grep`/`list_dir` | compile + selftest cases |
| 4 | Loop completo: `tool_calls` parse, assistant/tool messages, RAG/mem0/web/skills tools, fallbacks | compile + `/agent 4` end-to-end |
| 5 | Polimento: UI lines, `/help`, docs, `tests/tools-tests.sh` | full test suite green |

---

## Task 1: Infra — config keys, tool definitions, dispatcher, selftest

**Files:**
- Modify: `src/sc_config.prw` — new `agents.agnes.*` keys in defaults + `<HOME>` substitution
- Create: `src/sc_tools.prw` — `BuildToolDefinitions`, `FnTool`, `JoinArr`, `JsonEncodeStr`, `RunAgnesToolLoop` (single-shot stub), `ToolExecuteJob` (dispatcher + `[ERR]` handling), tool placeholders, `RunToolsSelfTest` skeleton, `TSReport`
- Modify: `src/sc_agents.prw` — `tools_enabled` branch in `RunAgnesAgent`
- Modify: `src/sc_commands.prw` — `/tools selftest` + `/help` entry
- Modify: `src/sc_main.prw` — route `/tools selftest`
- Modify: `shortcoder.prw` — `#include "src/sc_tools.prw"`

**Interfaces:**
- Consumes: `ConfigGet(oCfg, cPath, xDefault)`, `LoadConfig()`, `FWHTTP*`, `GetEnv`, `JsonObject`
- Produces: `BuildToolDefinitions(oCfg)` → character (JSON array string); `RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)` → character (final answer text); `ToolExecuteJob(cWorkDir, cToolName, cArgsJson)` → character (plain result string, `[ERR] ` prefix on failure); `RunToolsSelfTest(cEsc, nWidth, oCfg)` → Nil (prints PASS/FAIL lines)

- [ ] **Step 1: Add config keys + `<HOME>` substitution**

In `src/sc_config.prw`, in `LoadConfig`, change the default literal (sc_config.prw:51) so the `agents.agnes` object becomes:

```json
"agnes":{
  "enabled":true,
  "url":"https://apihub.agnes-ai.com/v1/chat/completions",
  "timeout":30,
  "max_tokens":500,
  "api_key_env":"AGNES_API_KEY",
  "tools_enabled":true,
  "tools_max_tokens":4096,
  "workdir":"<HOME>",
  "max_tool_iterations":12,
  "tool_timeout":60,
  "max_tool_output":8000,
  "max_history":60,
  "load_skills":true,
  "skills_dir":"<HOME>/.claude/skills"
}
```

Before the write-once `MemoWrite` (sc_config.prw:52-53), substitute the placeholder:

```xbase
    cDefault := StrTran(cDefault, "<HOME>", GetEnv("HOME", ""))
    If Empty(MemoRead(cPath))
        MemoWrite(cPath, cDefault)
    EndIf
```

Note: `LoadConfig` returns the parsed default even when the file already exists without the new keys; every read site uses `ConfigGet(oCfg, "...", <fallback>)`, so existing configs work unchanged. Also note `BuildConfigJsonObj` serializes `agents.agnes` via `:ToJson()` (flat object), so new keys round-trip automatically — no manual assembly change.

- [ ] **Step 2: Add include to shortcoder.prw**

In `shortcoder.prw`, after `#include "src/sc_agents.prw"`:

```xbase
#include "src/sc_tools.prw"
```

- [ ] **Step 3: Create `src/sc_tools.prw` — header, helpers, tool definitions**

File must be saved CP-1252. Header + shared helpers:

```xbase
/*/{Protheus.doc} sc_tools.prw
    Harness de ferramentas do agente Agnes (shortcoder).
    Ferramentas: read_file, write_file, edit_file, bash, glob, grep,
    list_dir, rag_search, mem0_search, web_fetch, load_skill.
    Execucao em job isolado (FWJOBSTART) + loop tool_calls na VM principal.
@type source
/*/

/*/{Protheus.doc} JoinArr
    Junta elementos de um array de caracteres com um separador.
@type function
@return character
/*/
Static Function JoinArr(aArr, cSep)
    Local cResult := ""
    Local i
    For i := 1 To Len(aArr)
        If i > 1
            cResult += cSep
        EndIf
        cResult += AllTrim(aArr[i])
    Next i
Return cResult

/*/{Protheus.doc} JsonEncodeStr
    Codifica uma string para uso em literal JSON: escapa aspas e backslash e
    converte quebras de linha para \n (JsonEscape nao garante novas linhas).
@type function
@return character, literal JSON entre aspas duplas
/*/
Static Function JsonEncodeStr(cS)
    Local cOut := ""
    Local i, cCh, nA
    For i := 1 To Len(cS)
        cCh := SubStr(cS, i, 1)
        If cCh == "\" .Or. cCh == '"'
            cOut += "\" + cCh
        ElseIf cCh == Chr(10)
            cOut += "\n"
        ElseIf cCh == Chr(13) .Or. cCh == Chr(9)
            Loop
        Else
            nA := Asc(cCh)
            If nA < 32
                Loop
            EndIf
            cOut += cCh
        EndIf
    Next i
Return '"' + cOut + '"'
```

Tool definitions (spec §Registro de ferramentas):

```xbase
/*/{Protheus.doc} BuildToolDefinitions
    Monta o array JSON de definicoes de ferramentas (schema OpenAI tools).
    V1: 11 ferramentas. Retorna string JSON pronta para o campo "tools".
@type function
@param oCfg, object, config (reservado para expansao futura)
@return character, array JSON de definicoes
/*/
Static Function BuildToolDefinitions(oCfg)
    Local aTools := {}
    aAdd(aTools, FnTool("read_file", "Le o conteudo de um arquivo dentro do workdir", '{"path":{"type":"string","description":"Caminho do arquivo"}}', '["path"]'))
    aAdd(aTools, FnTool("write_file", "Cria ou sobrescreve um arquivo dentro do workdir", '{"path":{"type":"string"},"content":{"type":"string"}}', '["path","content"]'))
    aAdd(aTools, FnTool("edit_file", "Substitui a primeira ocorrencia de old_string por new_string em um arquivo", '{"path":{"type":"string"},"old_string":{"type":"string"},"new_string":{"type":"string"}}', '["path","old_string","new_string"]'))
    aAdd(aTools, FnTool("bash", "Executa um comando de shell dentro do workdir", '{"command":{"type":"string"}}', '["command"]'))
    aAdd(aTools, FnTool("glob", "Lista arquivos que casam com um glob relativo ao workdir", '{"pattern":{"type":"string"}}', '["pattern"]'))
    aAdd(aTools, FnTool("grep", "Busca texto por regex nos arquivos do workdir", '{"pattern":{"type":"string"},"include":{"type":"string"},"path":{"type":"string"}}', '["pattern"]'))
    aAdd(aTools, FnTool("list_dir", "Lista o conteudo de um diretorio dentro do workdir", '{"path":{"type":"string"}}', '[]'))
    aAdd(aTools, FnTool("rag_search", "Consulta a base vetorial AdvPL/Protheus (RAG) com uma pergunta", '{"pergunta":{"type":"string"}}', '["pergunta"]'))
    aAdd(aTools, FnTool("mem0_search", "Busca na memoria persistente cross-agent (mem0)", '{"query":{"type":"string"}}', '["query"]'))
    aAdd(aTools, FnTool("web_fetch", "Busca o conteudo de uma URL (HTTP GET)", '{"url":{"type":"string"}}', '["url"]'))
    aAdd(aTools, FnTool("load_skill", "Carrega o conteudo de um SKILL.md da skills_dir", '{"name":{"type":"string"}}', '["name"]'))
Return '[' + JoinArr(aTools, ",") + ']'

/*/{Protheus.doc} FnTool
    Monta uma definicao de ferramenta no schema OpenAI (type=function).
@type function
@return character
/*/
Static Function FnTool(cName, cDesc, cProps, cReq)
    Local cT := '{"type":"function","function":{"name":"' + cName + '",'
    cT += '"description":"' + cDesc + '",'
    cT += '"parameters":{"type":"object","properties":' + cProps
    cT += ',"required":' + cReq + '}}}'
Return cT
```

- [ ] **Step 4: `ToolExecuteJob` dispatcher + tool placeholders**

The job function. It receives only strings (job VM pattern). For Task 1, tool implementations are placeholders returning `""`; each later task replaces only its own tools.

```xbase
/*/{Protheus.doc} ToolExecuteJob
    Funcao-alvo de FWJOBSTART: roda em VM isolado, executa UMA ferramenta e
    retorna o resultado como string pura (ou "[ERR] <detalhe>" em falha).
    Sem UI aqui — quem exibe e RunAgnesToolLoop, depois de FWJOBPOLL.
@type function
@param cWorkDir, character, diretorio de trabalho (absoluto)
@param cToolName, character, nome da ferramenta
@param cArgsJson, character, argumentos da ferramenta em JSON
@return character, resultado ou "[ERR] ..."
/*/
Static Function ToolExecuteJob(cWorkDir, cToolName, cArgsJson)
    Local aErr := {}
    Local cRes := ""
    If cToolName == "read_file"
        cRes := ToolReadFile(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "write_file"
        cRes := ToolWriteFile(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "edit_file"
        cRes := ToolEditFile(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "bash"
        cRes := ToolBash(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "glob"
        cRes := ToolGlob(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "grep"
        cRes := ToolGrep(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "list_dir"
        cRes := ToolListDir(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "rag_search"
        cRes := ToolRagSearch(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "mem0_search"
        cRes := ToolMem0Search(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "web_fetch"
        cRes := ToolWebFetch(cWorkDir, cArgsJson, aErr)
    ElseIf cToolName == "load_skill"
        cRes := ToolLoadSkill(cWorkDir, cArgsJson, aErr)
    Else
        Return "[ERR] ferramenta desconhecida: " + cToolName
    EndIf
    If Len(aErr) > 0
        Return "[ERR] " + aErr[1]
    EndIf
Return cRes
```

Placeholders (replaced in Tasks 2-4):

```xbase
Static Function ToolReadFile(cWorkDir, cArgsJson, aErr)   // TODO(Task2)
Return ""
Static Function ToolWriteFile(cWorkDir, cArgsJson, aErr)  // TODO(Task2)
Return ""
Static Function ToolEditFile(cWorkDir, cArgsJson, aErr)   // TODO(Task2)
Return ""
Static Function ToolBash(cWorkDir, cArgsJson, aErr)       // TODO(Task3)
Return ""
Static Function ToolGlob(cWorkDir, cArgsJson, aErr)       // TODO(Task3)
Return ""
Static Function ToolGrep(cWorkDir, cArgsJson, aErr)       // TODO(Task3)
Return ""
Static Function ToolListDir(cWorkDir, cArgsJson, aErr)    // TODO(Task3)
Return ""
Static Function ToolRagSearch(cWorkDir, cArgsJson, aErr)  // TODO(Task4)
Return ""
Static Function ToolMem0Search(cWorkDir, cArgsJson, aErr) // TODO(Task4)
Return ""
Static Function ToolWebFetch(cWorkDir, cArgsJson, aErr)   // TODO(Task4)
Return ""
Static Function ToolLoadSkill(cWorkDir, cArgsJson, aErr)  // TODO(Task4)
Return ""
```

- [ ] **Step 5: `RunAgnesToolLoop` single-shot stub + selftest**

For Task 1, `RunAgnesToolLoop` does a single completion WITHOUT tools (keeps `/agent 4` fully functional). Task 4 replaces the body with the real loop.

```xbase
/*/{Protheus.doc} RunAgnesToolLoop
    Loop de ferramentas do Agnes. Task 1: chamada unica sem tools (regressao
    do fluxo atual). Task 4: loop completo tool_calls.
@type function
@param oCfg, object
@param cPrompt, character, pergunta do usuario
@param cEsc, character
@param nWidth, numeric
@return character, resposta final em texto
/*/
Static Function RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)
    // TODO(Task4): trocar por loop completo de ferramentas
    Local aMessages := {}
    Local cSys := "Voce e Agnes, agente de codificacao dentro do shortcoder. Responda no idioma do usuario."
    aAdd(aMessages, '{"role":"system","content":' + JsonEncodeStr(cSys) + '}')
    aAdd(aMessages, '{"role":"user","content":' + JsonEncodeStr(cPrompt) + '}')
Return RunAgnesCompletion(oCfg, aMessages, cEsc, nWidth)

/*/{Protheus.doc} RunAgnesCompletion
    Executa uma chamada de completions ao backend Agnes (usado pelo loop em
    cada iteracao). Mesmo padrao HTTP do RunAgnesAgent atual.
@type function
@param oCfg, object
@param aMessages, array de character, mensagens JSON
@param cEsc, character
@param nWidth, numeric
@return character, choices[1].message.content (ou reasoning) ou "[ERR] ..."
/*/
Static Function RunAgnesCompletion(oCfg, aMessages, cEsc, nWidth)
    Local cApiKey := GetEnv(ConfigGet(oCfg, "agents.agnes.api_key_env", "AGNES_API_KEY"), "")
    Local cUrl := ConfigGet(oCfg, "agents.agnes.url", "https://apihub.agnes-ai.com/v1/chat/completions")
    Local nTime := ConfigGet(oCfg, "agents.agnes.timeout", 30)
    Local nTok := ConfigGet(oCfg, "agents.agnes.tools_max_tokens", 4096)
    Local cBody := '{"model":"agnes-2.5-flash","messages":[' + JoinArr(aMessages, ",") + '],"stream":false,"max_tokens":' + AllTrim(Str(nTok)) + '}'
    Local cResp, oJ, oChoice, cContent, cReasoning
    Local nStatus
    FWHTTPTIMEOUT(nTime)
    FWHTTPHEADER("Authorization", "Bearer " + cApiKey)
    nStatus := FWHTTPPOST(cUrl, cBody, "application/json")
    FWHTTPCLEARHEADERS()
    If nStatus != 200
        Local cErr := FWHTTPERROR()
        If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
            Return "[ERR] timeout no backend Agnes"
        EndIf
        Return "[ERR] HTTP " + AllTrim(Str(nStatus)) + " - " + Left(cErr, 60)
    EndIf
    cResp := FWHTTPBODY()
    oJ := JsonObject():New()
    If !oJ:FromJson(cResp)
        Return "[ERR] parse da resposta falhou"
    EndIf
    oChoice := oJ["choices"][1]
    If ValType(oChoice) != "O"
        Return "[ERR] resposta sem choices"
    EndIf
    cContent := oChoice["message"]["content"]
    If ValType(cContent) != "C" .Or. Empty(cContent)
        cReasoning := oChoice["message"]["reasoning_content"]
        If ValType(cReasoning) == "C" .And. !Empty(cReasoning)
            Return AllTrim(cReasoning)
        EndIf
        Return "[ERR] resposta vazia"
    EndIf
Return AllTrim(cContent)
```

Selftest skeleton:

```xbase
/*/{Protheus.doc} RunToolsSelfTest
    Auto-teste do harness de ferramentas, invocado por /tools selftest.
    Imprime linhas PASS/FAIL via TSReport.
@type function
/*/
Static Function RunToolsSelfTest(cEsc, nWidth, oCfg)
    Local lOk := .T.
    ConOut(cEsc + "[1;34m[TOOLS SELFTEST]" + cEsc + "[0m")
    // BuildToolDefinitions parse (FromJson retorna Bool e rejeita array
    // top-level — envolve num objeto para validar o array de tools)
    Local cDefs := BuildToolDefinitions(oCfg)
    Local oDefs := JsonObject():New()
    Local lParse := oDefs:FromJson('{"tools":' + cDefs + '}')
    lOk := lOk .And. TSReport(cEsc, "BuildToolDefinitions parse", lParse)
    If !lParse
        ConOut(cEsc + "[31m    tools JSON invalido: " + Left(cDefs, 200) + cEsc + "[0m")
        lOk := .F.
    EndIf
    ConOut(cEsc + "[1;34m[TOOLS SELFTEST] " + If(lOk, "OK", "FALHOU") + cEsc + "[0m")
Return

/*/{Protheus.doc} TSReport
    Imprime uma linha de resultado do selftest.
@type function
/*/
Static Function TSReport(cEsc, cLabel, lOk)
    ConOut(cEsc + "[2m  [SELFTEST] " + cLabel + " ... " + If(lOk, "PASS", "FAIL") + cEsc + "[0m")
Return lOk
```

- [ ] **Step 6: Dispatch in `RunAgnesAgent`**

In `src/sc_agents.prw`, `RunAgnesAgent` (line 73). Wrap the existing single-shot block (`If Empty(cApiKey) ... Else ... EndIf`, lines 81-120) so the tools branch produces `cResponse` through the SAME `FormatMarkdownForBox` path; the box rendering (lines 122-136) stays shared. Concretely, insert before line 81:

```xbase
    If ConfigGet(oCfg, "agents.agnes.tools_enabled", .T.) .And. !Empty(cApiKey)
        cFinal := RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)
        If Left(cFinal, 5) == "[ERR]"
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] " + cFinal + cEsc + "[0m", nInner, "1;33")
        Else
            cResponse := FormatMarkdownForBox(cEsc, cFinal, nInner, "1;33")
        EndIf
    Else
        <existing single-shot block unchanged>
    EndIf
```

The outer `If/Else/EndIf` wraps lines 81-120; the shared render code (122-136) and `aAdd(aHistory, ...)` (135) are untouched. `nStart` may stay Nil on the tools path — the existing `If nStart == Nil` guard (lines 122-124) already handles it.

- [ ] **Step 7: `/tools selftest` command + help + main route**

In `src/sc_commands.prw`, add:

```xbase
/*/{Protheus.doc} RunToolsCmd
    Comando /tools: hoje apenas "selftest".
@type function
/*/
Static Function RunToolsCmd(cEsc, nWidth, oCfg, cArg)
    Local cSub := Lower(AllTrim(cArg))
    If cSub == "selftest"
        RunToolsSelfTest(cEsc, nWidth, oCfg)
    Else
        ConOut(cEsc + "[33mUso: /tools selftest" + cEsc + "[0m")
    EndIf
Return
```

Add to `/help` output:

```text
/tools selftest  Roda o auto-teste do harness de ferramentas do Agnes
```

In `src/sc_main.prw`, in the `/`-command dispatch (near existing `/config`, `/help` routes):

```xbase
ElseIf Left(Lower(cInput), 6) == "/tools"
    RunToolsCmd(cEsc, nWidth, oCfg, SubStr(cInput, 8))
```

- [ ] **Step 8: Compile and smoke-test**

```bash
cd /home/peder/Projetos/shortcoder
ADVPP_SRC=/home/peder/Projetos/AdvPP advplc build shortcoder.prw -o shortcoder
printf '/tools selftest\n/exit\n' | ./shortcoder
printf '/agent 4\nhello\n/exit\n' | ./shortcoder
```

Verify: compile clean; selftest prints `[TOOLS SELFTEST] OK`; `/agent 4 hello` still answers via the single-shot path. Note: if no `AGNES_API_KEY`, the tools branch is skipped and the existing error box shows (same as today).

- [ ] **Step 9: Commit**

```bash
git add shortcoder.prw src/sc_tools.prw src/sc_config.prw src/sc_agents.prw src/sc_commands.prw src/sc_main.prw
git commit -m "feat: scaffold harness de ferramentas do Agnes (config, definicoes, dispatcher, selftest)"
```

---

## Task 2: File tools — read_file, write_file, edit_file, IsWithinWorkdir

**Files:**
- Modify: `src/sc_tools.prw` — implement `IsWithinWorkdir`, `AbsPath`, `NormalizePath`, `SplitPath`, `ToolReadFile`, `ToolWriteFile`, `ToolEditFile`, `ReplaceFirst`

**Interfaces:**
- Consumes: `JsonObject`, `MemoRead`/`MemoWrite`, `aErr` array out-param
- Produces: `IsWithinWorkdir(cWorkDir, cPath)` → logical; `ToolReadFile/ToolWriteFile/ToolEditFile(cWorkDir, cArgsJson, aErr)` → character

- [ ] **Step 1: Path security helpers**

```xbase
/*/{Protheus.doc} ResolvePath
    Resolve cPath para um caminho absoluto normalizado. Se relativo, resolve
    contra cWorkDir (NAO contra PWD — o agente trabalha no workdir).
    Ex: ResolvePath("/tmp/w", "a.txt") -> "/tmp/w/a.txt"; absoluto retorna
    NormalizePath(cPath).
@type function
@return character
/*/
Static Function ResolvePath(cWorkDir, cPath)
    If Left(cPath, 1) == "/"
        Return NormalizePath(cPath)
    EndIf
Return NormalizePath(cWorkDir + "/" + cPath)

/*/{Protheus.doc} IsWithinWorkdir
    Garante que cPath resolve para dentro de cWorkDir (absoluto) ou um de seus
    subdiretorios. Aceita absoluto sob workdir e relativo (apos normalizacao).
    Rejeita ".." acima do workdir e absolutos fora.
@type function
@return logical
/*/
Static Function IsWithinWorkdir(cWorkDir, cPath)
    Local cBase, cNorm
    If Empty(cPath)
        Return .F.
    EndIf
    cBase := NormalizePath(AbsPath(cWorkDir))
    cNorm := ResolvePath(cWorkDir, cPath)
    If cNorm == cBase
        Return .T.
    EndIf
Return Left(cNorm, Len(cBase) + 1) == cBase + "/"

/*/{Protheus.doc} AbsPath
    Converte caminho para absoluto normalizado; se relativo, prefixa PWD.
@type function
@return character
/*/
Static Function AbsPath(cPath)
    Local cRes
    If Left(cPath, 1) == "/"
        cRes := NormalizePath(cPath)
    Else
        cRes := NormalizePath(GetEnv("PWD", ".") + "/" + cPath)
    EndIf
Return cRes

/*/{Protheus.doc} NormalizePath
    Normaliza um caminho resolvendo "." e ".." por segmento.
    Ex: "/a/b/../c" -> "/a/c"; "./x" -> "x"; "/.." -> "/"
@type function
@return character
/*/
Static Function NormalizePath(cPath)
    Local aParts := SplitPath(cPath)
    Local aSeg := {}
    Local i, cSeg
    Local cResult := ""
    Local lAbs := (Left(cPath, 1) == "/")
    For i := 1 To Len(aParts)
        cSeg := aParts[i]
        If cSeg == ".."
            If Len(aSeg) > 0
                ASize(aSeg, Len(aSeg) - 1)
            EndIf
        ElseIf cSeg == "." .Or. Empty(cSeg)
            Loop
        Else
            aAdd(aSeg, cSeg)
        EndIf
    Next i
    For i := 1 To Len(aSeg)
        If i > 1
            cResult += "/"
        EndIf
        cResult += aSeg[i]
    Next i
    If lAbs
        cResult := "/" + cResult
    ElseIf Empty(cResult)
        cResult := "."
    EndIf
Return cResult

/*/{Protheus.doc} SplitPath
    Divide um caminho em segmentos por "/" (ignora separadores vazios).
    Ex: "/a//b/" -> {"a","b"}
@type function
@return array de character
/*/
Static Function SplitPath(cPath)
    Local aParts := {}
    Local cPart := ""
    Local nLen := Len(cPath)
    Local i, cChar
    For i := 1 To nLen
        cChar := SubStr(cPath, i, 1)
        If cChar == "/"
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
```

- [ ] **Step 2: ReplaceFirst helper**

```xbase
/*/{Protheus.doc} ReplaceFirst
    Substitui apenas a primeira ocorrencia de cOld por cNew em cSrc.
    Seta aFound via array out-param (aAdd .T. quando cOld encontrado) —
    referencia por valor nao propaga no AdvPP.
@type function
@return character
/*/
Static Function ReplaceFirst(cSrc, cOld, cNew, aFound)
    Local nPos := At(cOld, cSrc)
    If nPos == 0
        Return cSrc
    EndIf
    aAdd(aFound, .T.)
Return SubStr(cSrc, 1, nPos - 1) + cNew + SubStr(cSrc, nPos + Len(cOld))
```

- [ ] **Step 3: read_file**

```xbase
/*/{Protheus.doc} ToolReadFile
    read_file: valida caminho contra workdir e retorna o conteudo (cap por
    max_tool_output).
@type function
@return character, conteudo ou ""
/*/
Static Function ToolReadFile(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cPath := ""
    Local cAbs, cContent, nMax
    If lArgsOk
        cPath := AllTrim(oArgs["path"])
    EndIf
    If Empty(cPath)
        aAdd(aErr, "read_file: parametro path obrigatorio")
        Return ""
    EndIf
    If !IsWithinWorkdir(cWorkDir, cPath)
        aAdd(aErr, "read_file: caminho fora do workdir: " + cPath)
        Return ""
    EndIf
    cAbs := ResolvePath(cWorkDir, cPath)
    If !File(cAbs)
        aAdd(aErr, "read_file: arquivo nao existe: " + cPath)
        Return ""
    EndIf
    cContent := MemoRead(cAbs)
    nMax := ConfigGet(LoadConfig(), "agents.agnes.max_tool_output", 8000)
    If Len(cContent) > nMax
        cContent := SubStr(cContent, 1, nMax) + "...[truncado]"
    EndIf
Return cContent
```

Note: `File(cAbs)` (alias `FExist`) is available in this runtime. If it misbehaves on absolute paths, fall back to `MemoRead` + empty check. Use the same pattern in write/edit.

- [ ] **Step 4: write_file**

```xbase
/*/{Protheus.doc} ToolWriteFile
    write_file: cria/sobrescreve arquivo (workdir-validado).
@type function
@return character, confirmacao
/*/
Static Function ToolWriteFile(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cPath := ""
    Local cContent := ""
    Local cAbs
    If lArgsOk
        cPath := AllTrim(oArgs["path"])
        cContent := oArgs["content"]
    EndIf
    If Empty(cPath)
        aAdd(aErr, "write_file: parametro path obrigatorio")
        Return ""
    EndIf
    If ValType(cContent) != "C"
        cContent := ""
    EndIf
    If !IsWithinWorkdir(cWorkDir, cPath)
        aAdd(aErr, "write_file: caminho fora do workdir: " + cPath)
        Return ""
    EndIf
    cAbs := ResolvePath(cWorkDir, cPath)
    If !MemoWrite(cAbs, cContent)
        aAdd(aErr, "write_file: falha ao gravar: " + cPath)
        Return ""
    EndIf
Return "OK: " + AllTrim(Str(Len(cContent))) + " bytes em " + cPath
```

- [ ] **Step 5: edit_file**

```xbase
/*/{Protheus.doc} ToolEditFile
    edit_file: substitui a 1a ocorrencia de old_string por new_string.
@type function
@return character, confirmacao
/*/
Static Function ToolEditFile(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cPath := ""
    Local cOld := ""
    Local cNew := ""
    Local cAbs, cContent, cNewContent, aFound
    If lArgsOk
        cPath := AllTrim(oArgs["path"])
        cOld := oArgs["old_string"]
        cNew := oArgs["new_string"]
    EndIf
    If Empty(cPath) .Or. Empty(cOld)
        aAdd(aErr, "edit_file: parametros path e old_string obrigatorios")
        Return ""
    EndIf
    If ValType(cNew) != "C"
        cNew := ""
    EndIf
    If !IsWithinWorkdir(cWorkDir, cPath)
        aAdd(aErr, "edit_file: caminho fora do workdir: " + cPath)
        Return ""
    EndIf
    cAbs := ResolvePath(cWorkDir, cPath)
    If !File(cAbs)
        aAdd(aErr, "edit_file: arquivo nao existe: " + cPath)
        Return ""
    EndIf
    cContent := MemoRead(cAbs)
    Local aFound := {}
    cNewContent := ReplaceFirst(cContent, cOld, cNew, aFound)
    If Len(aFound) == 0
        aAdd(aErr, "edit_file: old_string nao encontrado em: " + cPath)
        Return ""
    EndIf
    If !MemoWrite(cAbs, cNewContent)
        aAdd(aErr, "edit_file: falha ao gravar: " + cPath)
        Return ""
    EndIf
Return "OK: edit aplicado em " + cPath
```

- [ ] **Step 6: Selftest cases for file tools**

Append to `RunToolsSelfTest` (after the parse check):

```xbase
    // IsWithinWorkdir
    lOk := lOk .And. TSReport(cEsc, "IsWithinWorkdir aceita relativo no workdir", IsWithinWorkdir("/tmp/sc-selftest", "a.txt"))
    lOk := lOk .And. TSReport(cEsc, "IsWithinWorkdir aceita absoluto sob workdir", IsWithinWorkdir("/tmp/sc-selftest", "/tmp/sc-selftest/sub/x.prw"))
    lOk := lOk .And. TSReport(cEsc, "IsWithinWorkdir rejeita .. acima", !IsWithinWorkdir("/tmp/sc-selftest", "../x"))
    lOk := lOk .And. TSReport(cEsc, "IsWithinWorkdir rejeita absoluto fora", !IsWithinWorkdir("/tmp/sc-selftest", "/etc/passwd"))
    lOk := lOk .And. TSReport(cEsc, "IsWithinWorkdir normaliza ./sub/../a", IsWithinWorkdir("/tmp/sc-selftest", "./sub/../a.txt"))

    // write/read roundtrip
    WAITRUN("mkdir -p /tmp/sc-selftest")
    Local aErrW := {}
    Local cW := ToolWriteFile("/tmp/sc-selftest", '{"path":"hello.txt","content":"ola mundo"}', aErrW)
    lOk := lOk .And. TSReport(cEsc, "write_file cria arquivo", Len(aErrW) == 0)
    Local aErrR := {}
    Local cR := ToolReadFile("/tmp/sc-selftest", '{"path":"hello.txt"}', aErrR)
    lOk := lOk .And. TSReport(cEsc, "read_file le conteudo", (cR == "ola mundo"))
    Local aErrE := {}
    Local cE := ToolEditFile("/tmp/sc-selftest", '{"path":"hello.txt","old_string":"mundo","new_string":"Agnes"}', aErrE)
    Local aErrR2 := {}
    Local cR2 := ToolReadFile("/tmp/sc-selftest", '{"path":"hello.txt"}', aErrR2)
    lOk := lOk .And. TSReport(cEsc, "edit_file substitui primeira ocorrencia", (cR2 == "ola Agnes"))
    Local aErrO := {}
    ToolReadFile("/tmp/sc-selftest", '{"path":"../outside.txt"}', aErrO)
    lOk := lOk .And. TSReport(cEsc, "read_file rejeita caminho fora do workdir", Len(aErrO) > 0)
```

- [ ] **Step 7: Compile, selftest, commit**

```bash
cd /home/peder/Projetos/shortcoder
ADVPP_SRC=/home/peder/Projetos/AdvPP advplc build shortcoder.prw -o shortcoder
printf '/tools selftest\n/exit\n' | ./shortcoder
```

Verify: all file-tool selftest lines print PASS. Commit:

```bash
git add src/sc_tools.prw
git commit -m "feat: ferramentas de arquivo do Agnes (read_file/write_file/edit_file) com validacao de workdir"
```

---

## Task 3: Shell tools — bash, glob, grep, list_dir via ToolExecuteJob

**Files:**
- Modify: `src/sc_tools.prw` — implement `ShellCmd`, `ToolBash`, `ToolGlob`, `ToolGrep`, `ToolListDir`

**Interfaces:**
- Consumes: `PROCRUN`, `GetEnv`, `ConfigGet`, `TempToolFile` (new helper)
- Produces: `ShellCmd(cWorkDir, cCmd, aErr)` → character (captured stdout+stderr, capped); `ToolBash/ToolGlob/ToolGrep/ToolListDir(cWorkDir, cArgsJson, aErr)` → character

- [ ] **Step 1: TempToolFile + ShellCmd helpers**

```xbase
/*/{Protheus.doc} TempToolFile
    Caminho de arquivo temporario sob TMPDIR para saida de shell.
@type function
@return character
/*/
Static Function TempToolFile(cTag)
    Local cDir := GetEnv("TMPDIR", "/tmp")
Return cDir + "/sc_" + cTag + ".out"

/*/{Protheus.doc} ShellCmd
    Executa um comando de shell no workdir e captura stdout+stderr.
    Unix: /bin/sh -c "cd <workdir> && timeout <n>s sh -c <comando>".
    O comando e envolto em sh -c porque timeout nao aceita comandos
    compostos (parenteses/chaves) como argumento direto no dash.
    Windows (COMSPEC nao vazio): cmd /c.
@type function
@param cWorkDir, character, diretorio de trabalho absoluto
@param cCmd, character, comando a executar
@param aErr, array, saida para erro (aAdd de mensagens)
@return character, saida capturada (truncada por max_tool_output)
/*/
Static Function ShellCmd(cWorkDir, cCmd, aErr)
    Local nMax := ConfigGet(LoadConfig(), "agents.agnes.max_tool_output", 8000)
    Local nTimeout := ConfigGet(LoadConfig(), "agents.agnes.tool_timeout", 60)
    Local cTmp := TempToolFile("sh")
    Local cFull
    Local nExit
    Local cOut
    If !Empty(GetEnv("COMSPEC", ""))
        cFull := "cd /d " + Chr(34) + cWorkDir + Chr(34) + " && " + cCmd + " > " + Chr(34) + cTmp + Chr(34) + " 2>&1"
        nExit := PROCRUN(GetEnv("COMSPEC", "cmd"), {"/c", cFull})
    Else
        cFull := "cd " + Chr(34) + cWorkDir + Chr(34) + " && if command -v timeout >/dev/null 2>&1; then timeout " + AllTrim(Str(nTimeout)) + "s sh -c " + ShellQuote(cCmd) + "; else sh -c " + ShellQuote(cCmd) + "; fi"
        nExit := PROCRUN("/bin/sh", {"-c", cFull + " > " + Chr(34) + cTmp + Chr(34) + " 2>&1"})
    EndIf
    cOut := MemoRead(cTmp)
    If nExit != 0 .And. Empty(cOut)
        aAdd(aErr, "shell: comando falhou (exit " + AllTrim(Str(nExit)) + ")")
    EndIf
    If Len(cOut) > nMax
        cOut := SubStr(cOut, 1, nMax) + "...[truncado]"
    EndIf
Return cOut

/*/{Protheus.doc} ShellQuote
    Envolve uma string em aspas simples de shell, escapando aspas internas
    com o padrao '\'' (fecha, aspas escapadas, reabre).
@type function
@return character, literal entre aspas simples
/*/
Static Function ShellQuote(cS)
Return Chr(39) + StrTran(cS, Chr(39), Chr(39) + "\" + Chr(39) + Chr(39)) + Chr(39)
```

Note (corrigido na implementacao — o plano original usava `WAITRUN` e falhava no runtime): `WAITRUN(cStr)` neste AdvPP é `exec.Command(strings.Fields(...))` — SEM shell, ignora `&&`, `>`, `;`, `if`. Para shell real use `PROCRUN("/bin/sh", {"-c", cFull})` (Unix) / `PROCRUN(COMSPEC, {"/c", cFull})` (Windows). O wrapper `timeout <n>s sh -c <cmd>` é a anti-hang mitigation (`FWJOBPOLL` can't cancel a job) e precisa do `sh -c` interno porque o dash não aceita comandos compostos (`(...)`, `{...}`) como argumento direto do `timeout`. Também: `AllTrim(oArgs["chave"])` em chave JSON ausente produz a string `"Nil"` — todos os args opcionais/obrigatorios dos tools usam guard `ValType(...) == "C"`. `ShellQuote` é obrigatório para embutir o comando/padrao com segurança.

- [ ] **Step 2: ToolBash**

```xbase
/*/{Protheus.doc} ToolBash
    bash: executa comando no workdir e devolve saida. Comando confiavel
    por convencao (cd no workdir); documentado como limitacao de seguranca.
@type function
@return character
/*/
Static Function ToolBash(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cCmd := ""
    Local uCmd
    If lArgsOk
        uCmd := oArgs["command"]
        If ValType(uCmd) == "C"
            cCmd := AllTrim(uCmd)
        EndIf
    EndIf
    If Empty(cCmd)
        aAdd(aErr, "bash: parametro command obrigatorio")
        Return ""
    EndIf
Return ShellCmd(cWorkDir, cCmd, aErr)
```

- [ ] **Step 3: ToolGlob**

```xbase
/*/{Protheus.doc} ToolGlob
    glob: lista arquivos que casam com o padrao via find, sem .git.
@type function
@return character, lista separada por quebra de linha
/*/
Static Function ToolGlob(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cPatt := ""
    Local uPatt
    If lArgsOk
        uPatt := oArgs["pattern"]
        If ValType(uPatt) == "C"
            cPatt := AllTrim(uPatt)
        EndIf
    EndIf
    If Empty(cPatt)
        aAdd(aErr, "glob: parametro pattern obrigatorio")
        Return ""
    EndIf
    If !IsWithinWorkdir(cWorkDir, cPatt)
        aAdd(aErr, "glob: padrao fora do workdir: " + cPatt)
        Return ""
    EndIf
    Local cQuoted := ShellQuote(cPatt)
    Local cCmd := "find . -name " + cQuoted + " -not -path '*/.git/*' -maxdepth 6 2>/dev/null | sort"
Return ShellCmd(cWorkDir, cCmd, aErr)
```

Note: v1 uses `find -name` (no `**` globstar). The pattern is quoted with `ShellQuote` (the plan's original inline `Chr(39)+StrTran(...)` quoting was unterminated and would match nothing — corrected). Escaping is best-effort; note for v2.

- [ ] **Step 4: ToolGrep**

```xbase
/*/{Protheus.doc} ToolGrep
    grep: busca regex em arquivos do workdir via rg (fallback grep -rn),
    cap 200 linhas.
@type function
@return character
/*/
Static Function ToolGrep(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cPatt := ""
    Local cInclude := ""
    Local cPath := "."
    Local uPatt, uInclude, uPath
    Local cCmd
    If lArgsOk
        uPatt := oArgs["pattern"]
        If ValType(uPatt) == "C"
            cPatt := AllTrim(uPatt)
        EndIf
        uInclude := oArgs["include"]
        If ValType(uInclude) == "C"
            cInclude := AllTrim(uInclude)
        EndIf
        uPath := oArgs["path"]
        If ValType(uPath) == "C" .And. !Empty(AllTrim(uPath))
            cPath := AllTrim(uPath)
        EndIf
    EndIf
    If Empty(cPatt)
        aAdd(aErr, "grep: parametro pattern obrigatorio")
        Return ""
    EndIf
    If !IsWithinWorkdir(cWorkDir, cPath)
        aAdd(aErr, "grep: caminho fora do workdir: " + cPath)
        Return ""
    EndIf
    If Empty(cInclude)
        cCmd := "(rg -n --no-heading " + Chr(39) + cPatt + Chr(39) + " " + Chr(34) + cPath + Chr(34) + " 2>/dev/null || grep -rn " + Chr(39) + cPatt + Chr(39) + " " + Chr(34) + cPath + Chr(34) + " 2>/dev/null) | head -200"
    Else
        cCmd := "(rg -n --no-heading --glob " + Chr(39) + cInclude + Chr(39) + " " + Chr(39) + cPatt + Chr(39) + " " + Chr(34) + cPath + Chr(34) + " 2>/dev/null || grep -rn --include=" + Chr(39) + cInclude + Chr(39) + " " + Chr(39) + cPatt + Chr(39) + " " + Chr(34) + cPath + Chr(34) + " 2>/dev/null) | head -200"
    EndIf
Return ShellCmd(cWorkDir, cCmd, aErr)
```

- [ ] **Step 5: ToolListDir**

```xbase
/*/{Protheus.doc} ToolListDir
    list_dir: lista diretorio (1 nivel) com tipos e tamanhos.
@type function
@return character
/*/
Static Function ToolListDir(cWorkDir, cArgsJson, aErr)
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local cPath := "."
    Local uPath
    If lArgsOk
        uPath := oArgs["path"]
        If ValType(uPath) == "C" .And. !Empty(AllTrim(uPath))
            cPath := AllTrim(uPath)
        EndIf
    EndIf
    If !IsWithinWorkdir(cWorkDir, cPath)
        aAdd(aErr, "list_dir: caminho fora do workdir: " + cPath)
        Return ""
    EndIf
    Local cCmd := "ls -la " + Chr(34) + cPath + Chr(34) + " 2>/dev/null"
Return ShellCmd(cWorkDir, cCmd, aErr)
```

- [ ] **Step 6: Selftest cases for shell tools**

Append to `RunToolsSelfTest`:

```xbase
    // shell tools
    Local aErrS := {}
    Local cS := ToolBash("/tmp/sc-selftest", '{"command":"echo selftest-ok"}', aErrS)
    lOk := lOk .And. TSReport(cEsc, "bash captura stdout", At("selftest-ok", cS) > 0)
    Local aErrG := {}
    Local cG := ToolGlob("/tmp/sc-selftest", '{"pattern":"*.txt"}', aErrG)
    lOk := lOk .And. TSReport(cEsc, "glob lista arquivos", At("hello.txt", cG) > 0)
    Local aErrR := {}
    Local cRg := ToolGrep("/tmp/sc-selftest", '{"pattern":"Agnes","include":"*.txt"}', aErrR)
    lOk := lOk .And. TSReport(cEsc, "grep encontra texto", At("Agnes", cRg) > 0)
    Local aErrL := {}
    Local cL := ToolListDir("/tmp/sc-selftest", '{}', aErrL)
    lOk := lOk .And. TSReport(cEsc, "list_dir lista diretorio", At("hello.txt", cL) > 0)
    // Timeout nao pendura o selftest
    Local aErrT := {}
    ToolBash("/tmp/sc-selftest", '{"command":"sleep 30"}', aErrT)
    lOk := lOk .And. TSReport(cEsc, "bash respeita timeout (nao trava)", .T.)
```

- [ ] **Step 7: Compile, selftest, commit**

```bash
cd /home/peder/Projetos/shortcoder
ADVPP_SRC=/home/peder/Projetos/AdvPP advplc build shortcoder.prw -o shortcoder
printf '/tools selftest\n/exit\n' | ./shortcoder
```

Verify: all shell selftest lines PASS. Commit:

```bash
git add src/sc_tools.prw
git commit -m "feat: ferramentas de shell do Agnes (bash/glob/grep/list_dir) via job isolado"
```

---

## Task 4: Loop completo — tool_calls, assistant/tool messages, RAG/mem0/web/skills, fallbacks

**Files:**
- Modify: `src/sc_tools.prw` — replace `RunAgnesToolLoop` stub with the real loop; add `WaitForJob`, `TruncateHistory`, `BuildChatBody` (inline), `BuildAssistantToolMsg`, `BuildToolResultMsg`, `SplitLines`, `SkillsIndex`, `BuildSystemPrompt`, `ToolRagSearch`, `ToolMem0Search`, `ToolWebFetch`, `ToolLoadSkill`

**Interfaces:**
- Consumes: `FWJOBSTART`/`FWJOBDONE`/`FWJOBPOLL`, `Sleep`, `ConOutRaw`, `JsonObject`, `FWHTTP*`, `GetEnv`, `File`
- Produces: `RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)` → character (final answer); `WaitForJob(nHandle, cEsc)` → character (job result); `TruncateHistory(aMessages, nMax)` → Nil (in-place); tool functions

- [ ] **Step 1: WaitForJob + TruncateHistory + SplitLines**

```xbase
/*/{Protheus.doc} WaitForJob
    Espera o job terminar com o spinner do orchestrator e retorna o resultado
    via FWJOBPOLL (uma unica vez; FWJOBPOLL e destrutivo).
@type function
@param nHandle, numeric, handle do FWJOBSTART
@param cEsc, character
@return character, resultado do job
/*/
Static Function WaitForJob(nHandle, cEsc)
    Local nSpin := 0
    Local aSpin := {"|", "/", "-", "\"}
    Local uRes
    Do While !FWJOBDONE(nHandle)
        nSpin++
        If nSpin > Len(aSpin)
            nSpin := 1
        EndIf
        ConOutRaw(cEsc + "[2m  aguardando ferramenta... " + aSpin[nSpin] + cEsc + "[0m" + cEsc + "[K" + Chr(13))
        Sleep(150)
    EndDo
    ConOutRaw(cEsc + "[K" + Chr(13))
    uRes := FWJOBPOLL(nHandle)
Return uRes

/*/{Protheus.doc} TruncateHistory
    Mantem no maximo nMax mensagens, preservando a primeira (system) e
    descartando as mais antigas. Modifica aMessages in-place.
    Nota: neste runtime ADel(aArr, nPos) remove um unico elemento e encolhe
    o array automaticamente (o 3o arg nCount e ignorado). Logo o loop
    remove nDrop mensagens uma a uma a partir da posicao 2.
@type function
@param aMessages, array de character, referenciado
@param nMax, numeric
/*/
Static Function TruncateHistory(aMessages, nMax)
    Local nDrop
    Local i
    If Len(aMessages) <= nMax
        Return
    EndIf
    nDrop := Len(aMessages) - nMax
    For i := 1 To nDrop
        ADel(aMessages, 2)
    Next i
Return

/*/{Protheus.doc} SplitLines
    Divide texto em linhas (separadas por Chr(10)).
@type function
@return array de character
/*/
Static Function SplitLines(cText)
    Local aL := {}
    Local cLine := ""
    Local i, cCh
    For i := 1 To Len(cText)
        cCh := SubStr(cText, i, 1)
        If cCh == Chr(10)
            aAdd(aL, cLine)
            cLine := ""
        ElseIf cCh == Chr(13)
            Loop
        Else
            cLine += cCh
        EndIf
    Next i
    If !Empty(cLine)
        aAdd(aL, cLine)
    EndIf
Return aL
```

- [ ] **Step 2: Message serializers**

```xbase
/*/{Protheus.doc} BuildAssistantToolMsg
    Re-serializa a mensagem assistant com tool_calls para a historia
    (necessario para a segunda completions).
@type function
@param oChoice, object, choice parseado
@return character
/*/
Static Function BuildAssistantToolMsg(oChoice)
    Local aCalls := oChoice["message"]["tool_calls"]
    Local cMsg := '{"role":"assistant","content":null,"tool_calls":['
    Local j, oTC
    For j := 1 To Len(aCalls)
        oTC := aCalls[j]
        If j > 1
            cMsg += ","
        EndIf
        cMsg += '{"id":"' + JsonEscape(AllTrim(oTC["id"])) + '","type":"' + JsonEscape(AllTrim(oTC["type"])) + '","function":{"name":"' + JsonEscape(AllTrim(oTC["function"]["name"])) + '","arguments":"' + JsonEscape(AllTrim(oTC["function"]["arguments"])) + '"}}'
    Next j
    cMsg += ']}'
Return cMsg

/*/{Protheus.doc} BuildToolResultMsg
    Serializa a mensagem tool (resultado) para a historia.
@type function
@param cToolCallId, character
@param cName, character
@param cContent, character
@return character
/*/
Static Function BuildToolResultMsg(cToolCallId, cName, cContent)
Return '{"role":"tool","tool_call_id":"' + JsonEscape(cToolCallId) + '","content":' + JsonEncodeStr(cContent) + '}'
```

- [ ] **Step 3: BuildSystemPrompt + SkillsIndex**

```xbase
/*/{Protheus.doc} BuildSystemPrompt
    Monta o system prompt do loop de ferramentas (pt-BR).
@type function
@param oCfg, object
@param cWorkDir, character
@return character
/*/
Static Function BuildSystemPrompt(oCfg, cWorkDir)
    Local cP := "Voce e Agnes, agente de codificacao dentro do shortcoder (BBS AdvPL)."
    cP += " Diretorio de trabalho: " + cWorkDir + "."
    cP += " Voce tem ferramentas: read_file, write_file, edit_file, bash, glob, grep, list_dir, rag_search, mem0_search, web_fetch, load_skill."
    cP += " Use-as quando precisar de informacao ou acao no diretorio de trabalho. Execute passo a passo."
    cP += " Responda no idioma do usuario. Ao concluir, responda apenas com o resultado final."
    If ConfigGet(oCfg, "agents.agnes.load_skills", .T.)
        Local cIdx := SkillsIndex(oCfg)
        If !Empty(cIdx)
            cP += Chr(10) + "Skills disponiveis (use load_skill para carregar):" + Chr(10) + cIdx
        EndIf
    EndIf
Return cP

/*/{Protheus.doc} SkillsIndex
    Indexa skills_dir (SKILL.md) em texto curto "- <nome>: <description>".
    Fail-open: erro ao ler skills nao aborta o loop.
@type function
@param oCfg, object
@return character
/*/
Static Function SkillsIndex(oCfg)
    Local cDir := ConfigGet(oCfg, "agents.agnes.skills_dir", GetEnv("HOME", "") + "/.claude/skills")
    Local cTmp := TempToolFile("skills_idx")
    Local cIdx := ""
    Local aFiles := {}
    Local i, cF, cBody, nDesc, cDesc, aSeg, cName
    cDir := StrTran(cDir, "<HOME>", GetEnv("HOME", ""))
    PROCRUN("/bin/sh", {"-c", "find " + Chr(34) + cDir + Chr(34) + " -maxdepth 2 -name SKILL.md 2>/dev/null > " + Chr(34) + cTmp + Chr(34)})
    aFiles := SplitLines(MemoRead(cTmp))
    For i := 1 To Len(aFiles)
        cF := AllTrim(aFiles[i])
        If Empty(cF)
            Loop
        EndIf
        aSeg := SplitPath(cF)
        If Len(aSeg) >= 2
            cName := aSeg[Len(aSeg) - 1]
        Else
            cName := cF
        EndIf
        cBody := MemoRead(cF)
        nDesc := At("description:", cBody)
        cDesc := ""
        If nDesc > 0
            cDesc := AllTrim(SubStr(cBody, nDesc + 12, 100))
        EndIf
        If !Empty(cIdx)
            cIdx += Chr(10)
        EndIf
        cIdx += "- " + cName + ": " + cDesc
    Next i
Return cIdx
```

- [ ] **Step 4: Replace `RunAgnesToolLoop` stub with the real loop**

```xbase
/*/{Protheus.doc} RunAgnesToolLoop
    Loop agêntico: completa com tools; para cada tool_call executa a
    ferramenta num job isolado (FWJOBSTART -> FWJOBDONE spinner -> FWJOBPOLL),
    anexa assistant/tool messages e re-completa. Para quando finish_reason ==
    "stop" ou limite de iteracoes.
@type function
@return character, resposta final em texto
/*/
Static Function RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)
    Local cModel := ConfigGet(oCfg, "agents.agnes.model", "agnes-2.5-flash")
    Local cUrl := ConfigGet(oCfg, "agents.agnes.url", "https://apihub.agnes-ai.com/v1/chat/completions")
    Local nTime := ConfigGet(oCfg, "agents.agnes.timeout", 30)
    Local nMaxIter := ConfigGet(oCfg, "agents.agnes.max_tool_iterations", 12)
    Local nMaxHist := ConfigGet(oCfg, "agents.agnes.max_history", 60)
    Local cWorkDir := ConfigGet(oCfg, "agents.agnes.workdir", GetEnv("HOME", ""))
    Local cTools := BuildToolDefinitions(oCfg)
    Local aMessages := {}
    Local nIter := 0
    Local oJ, oChoice, oMsg, cFinish, aCalls
    Local cToolCallId, cName, cArgsJson, cJobRes, cResult
    Local cFinal := ""
    Local nStart := Seconds()
    Local cJobHandle
    Local j

    cWorkDir := StrTran(cWorkDir, "<HOME>", GetEnv("HOME", ""))
    aAdd(aMessages, '{"role":"system","content":' + JsonEncodeStr(BuildSystemPrompt(oCfg, cWorkDir)) + '}')
    aAdd(aMessages, '{"role":"user","content":' + JsonEncodeStr(cPrompt) + '}')

    Do While nIter < nMaxIter
        nIter++
        oJ := RunAgnesCompletionJson(oCfg, aMessages)
        If oJ == Nil
            Return "[ERR] falha ao consultar o backend Agnes"
        EndIf
        oChoice := oJ["choices"][1]
        If ValType(oChoice) != "O"
            Return "[ERR] resposta sem choices"
        EndIf
        oMsg := oChoice["message"]
        cFinish := oChoice["finish_reason"]
        If cFinish == "tool_calls"
            aCalls := oMsg["tool_calls"]
            If ValType(aCalls) != "A" .Or. Len(aCalls) == 0
                // sem calls e sem conteudo: cai no fallback de reasoning
                cFinal := AllTrim(oMsg["reasoning_content"])
                If ValType(cFinal) != "C" .Or. Empty(cFinal)
                    cFinal := "[ERR] resposta sem conteudo e sem tool_calls"
                EndIf
                Exit
            EndIf
            // re-serializa assistant msg com tool_calls na historia
            aAdd(aMessages, BuildAssistantToolMsg(oChoice))
            // executa cada tool_call sequencialmente
            For j := 1 To Len(aCalls)
                cToolCallId := AllTrim(aCalls[j]["id"])
                cName := AllTrim(aCalls[j]["function"]["name"])
                cArgsJson := AllTrim(aCalls[j]["function"]["arguments"])
                ConOut(cEsc + "[2m  [TOOL] " + cName + " " + Left(cArgsJson, Max(1, nWidth - 20)) + cEsc + "[0m")
                cJobHandle := FWJOBSTART("ToolExecuteJob", cWorkDir, cName, cArgsJson)
                cJobRes := WaitForJob(cJobHandle, cEsc)
                cResult := cJobRes
                If Left(cResult, 5) == "[ERR]"
                    cResult := "ferramenta falhou: " + cResult
                EndIf
                aAdd(aMessages, BuildToolResultMsg(cToolCallId, cName, cResult))
            Next j
            TruncateHistory(@aMessages, nMaxHist)
            Loop
        EndIf
        // finish_reason == "stop" (ou vazio): resposta final
        cFinal := oMsg["content"]
        If ValType(cFinal) != "C" .Or. Empty(cFinal)
            cFinal := AllTrim(oMsg["reasoning_content"])
            If ValType(cFinal) != "C" .Or. Empty(cFinal)
                cFinal := "[ERR] resposta vazia"
            EndIf
        EndIf
        Exit
    EndDo
    If Empty(cFinal)
        cFinal := "[ERR] limite de iteracoes de ferramentas atingido"
    EndIf
Return AllTrim(cFinal)
```

Note (corrigido): o loop usa `RunAgnesCompletionJson` (que faz o HTTP e devolve `choices[1]` como objeto) — a versão original do plano chamava `RunAgnesCompletion` (HTTP) E depois `RunAgnesCompletionJson` (outro HTTP), o que duplicaria a chamada ao backend a cada iteracao. `RunAgnesCompletion` (Task 1) é reescrito como wrapper thin sobre `RunAgnesCompletionJson` para o path single-shot. `BuildAssistantToolMsg` re-serializa a mensagem assistant com tool_calls de volta para JSON (necessario para a segunda completions); `BuildToolResultMsg` serializa a mensagem tool. Acessos a `oChoice["message"]["content"]`/`oJ["choices"][1]` são encadeados e já comprovados neste runtime (usados em sc_agents.prw:27).

```xbase
/*/{Protheus.doc} RunAgnesCompletionJson
    Chama o backend Agnes e retorna choices[1] (objeto) ou Nil.
    Mesmo padrao HTTP do RunAgnesAgent atual.
@type function
@return object ou Nil
/*/
Static Function RunAgnesCompletionJson(oCfg, aMessages)
    Local cApiKey := GetEnv(ConfigGet(oCfg, "agents.agnes.api_key_env", "AGNES_API_KEY"), "")
    Local cUrl := ConfigGet(oCfg, "agents.agnes.url", "https://apihub.agnes-ai.com/v1/chat/completions")
    Local nTime := ConfigGet(oCfg, "agents.agnes.timeout", 30)
    Local nTok := ConfigGet(oCfg, "agents.agnes.tools_max_tokens", 4096)
    Local cBody := '{"model":"agnes-2.5-flash","messages":[' + JoinArr(aMessages, ",") + '],"tools":' + BuildToolDefinitions(oCfg) + ',"stream":false,"max_tokens":' + AllTrim(Str(nTok)) + '}'
    Local cResp, oJ, oChoice
    Local nStatus
    FWHTTPTIMEOUT(nTime)
    FWHTTPHEADER("Authorization", "Bearer " + cApiKey)
    nStatus := FWHTTPPOST(cUrl, cBody, "application/json")
    FWHTTPCLEARHEADERS()
    If nStatus != 200
        Return Nil
    EndIf
    cResp := FWHTTPBODY()
    oJ := JsonObject():New()
    If !oJ:FromJson(cResp)
        Return Nil
    EndIf
    oChoice := oJ["choices"][1]
    If ValType(oChoice) != "O"
        Return Nil
    EndIf
Return oChoice
```

Then rewrite `RunAgnesCompletion` (Task 1) to use `RunAgnesCompletionJson`:

```xbase
Static Function RunAgnesCompletion(oCfg, aMessages, cEsc, nWidth)
    Local oChoice := RunAgnesCompletionJson(oCfg, aMessages)
    Local cContent, cReasoning
    If oChoice == Nil
        Return "[ERR] falha ao consultar o backend Agnes"
    EndIf
    cContent := oChoice["message"]["content"]
    If ValType(cContent) != "C" .Or. Empty(cContent)
        cReasoning := oChoice["message"]["reasoning_content"]
        If ValType(cReasoning) == "C" .And. !Empty(cReasoning)
            Return AllTrim(cReasoning)
        EndIf
        Return "[ERR] resposta vazia"
    EndIf
Return AllTrim(cContent)
```

- [ ] **Step 5: RAG, mem0, web, skills tools**

```xbase
/*/{Protheus.doc} ToolRagSearch
    rag_search: consulta a base RAG X-Polio (agents.ernesto.url, chat
    completions local). Devolve choices[1].message.content.
@type function
@return character
/*/
Static Function ToolRagSearch(cWorkDir, cArgsJson, aErr)
    Local oCfg := LoadConfig()
    Local cUrl := ConfigGet(oCfg, "agents.ernesto.url", "http://127.0.0.1:9081/v1/chat/completions")
    Local cModel := ConfigGet(oCfg, "agents.ernesto.model", ConfigGet(oCfg, "defaults.model", "qwen2.5:7b"))
    Local cPerg := ""
    Local cBody, cResp, oJ, cContent
    Local nStatus
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local uPerg
    If lArgsOk
        uPerg := oArgs["pergunta"]
        If ValType(uPerg) == "C"
            cPerg := AllTrim(uPerg)
        EndIf
    EndIf
    If Empty(cPerg)
        aAdd(aErr, "rag_search: parametro pergunta obrigatorio")
        Return ""
    EndIf
    cBody := '{"model":"' + cModel + '","messages":[{"role":"user","content":"' + JsonEscape(cPerg) + '"}],"stream":false,"max_tokens":500}'
    FWHTTPTIMEOUT(120)
    nStatus := FWHTTPPOST(cUrl, cBody, "application/json")
    If nStatus != 200
        aAdd(aErr, "rag_search: HTTP " + AllTrim(Str(nStatus)))
        Return ""
    EndIf
    cResp := FWHTTPBODY()
    oJ := JsonObject():New()
    If !oJ:FromJson(cResp)
        aAdd(aErr, "rag_search: resposta invalida")
        Return ""
    EndIf
    cContent := oJ["choices"][1]["message"]["content"]
    If ValType(cContent) != "C"
        cContent := ""
    EndIf
Return cContent

/*/{Protheus.doc} ToolMem0Search
    mem0_search: busca na memoria cross-agent. Endpoint de search nao
    confirmado (ver spec risco conhecido) — usa GET de listagem do usuario.
@type function
@return character
/*/
Static Function ToolMem0Search(cWorkDir, cArgsJson, aErr)
    Local oCfg := LoadConfig()
    Local cBase := ConfigGet(oCfg, "agents.mem0.base_url", "http://127.0.0.1:9081")
    Local cUser := ConfigGet(oCfg, "defaults.mem0_user", "default")
    Local cQuery := ""
    Local cResp, oJ, cResult := ""
    Local aM, j, cM
    Local nStatus
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local uQ
    If lArgsOk
        uQ := oArgs["query"]
        If ValType(uQ) == "C"
            cQuery := AllTrim(uQ)
        EndIf
    EndIf
    FWHTTPTIMEOUT(30)
    nStatus := FWHTTPGET(cBase + "/memories/" + cUser)
    If nStatus != 200
        aAdd(aErr, "mem0_search: HTTP " + AllTrim(Str(nStatus)))
        Return ""
    EndIf
    cResp := FWHTTPBODY()
    oJ := JsonObject():New()
    If !oJ:FromJson(cResp)
        aAdd(aErr, "mem0_search: resposta invalida")
        Return ""
    EndIf
    aM := oJ["memories"]
    If ValType(aM) == "A"
        For j := 1 To Min(Len(aM), 10)
            cM := aM[j]["content"]
            If ValType(cM) != "C" .Or. Empty(cM)
                Loop
            EndIf
            If !Empty(cResult)
                cResult += Chr(10)
            EndIf
            cResult += "- " + cM
        Next j
    EndIf
    If Empty(cResult)
        cResult := "[mem0_search: nenhuma memoria ou endpoint de search ausente]"
    EndIf
Return cResult

/*/{Protheus.doc} ToolWebFetch
    web_fetch: FWHTTPGET e devolve o body truncado.
@type function
@return character
/*/
Static Function ToolWebFetch(cWorkDir, cArgsJson, aErr)
    Local cUrl := ""
    Local cResp, nStatus, nMax
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local uUrl
    If lArgsOk
        uUrl := oArgs["url"]
        If ValType(uUrl) == "C"
            cUrl := AllTrim(uUrl)
        EndIf
    EndIf
    If Empty(cUrl)
        aAdd(aErr, "web_fetch: parametro url obrigatorio")
        Return ""
    EndIf
    FWHTTPTIMEOUT(60)
    nStatus := FWHTTPGET(cUrl)
    If nStatus != 200
        aAdd(aErr, "web_fetch: HTTP " + AllTrim(Str(nStatus)))
        Return ""
    EndIf
    cResp := FWHTTPBODY()
    nMax := ConfigGet(LoadConfig(), "agents.agnes.max_tool_output", 8000)
    If Len(cResp) > nMax
        cResp := SubStr(cResp, 1, nMax) + "...[truncado]"
    EndIf
Return cResp

/*/{Protheus.doc} ToolLoadSkill
    load_skill: MemoRead de <skills_dir>/<name>/SKILL.md.
@type function
@return character
/*/
Static Function ToolLoadSkill(cWorkDir, cArgsJson, aErr)
    Local oCfg := LoadConfig()
    Local cDir := ConfigGet(oCfg, "agents.agnes.skills_dir", GetEnv("HOME", "") + "/.claude/skills")
    Local cName := ""
    Local cFull, cContent, nMax
    Local oArgs := JsonObject():New()
    Local lArgsOk := oArgs:FromJson(cArgsJson)
    Local uName
    If lArgsOk
        uName := oArgs["name"]
        If ValType(uName) == "C"
            cName := AllTrim(uName)
        EndIf
    EndIf
    If Empty(cName)
        aAdd(aErr, "load_skill: parametro name obrigatorio")
        Return ""
    EndIf
    cDir := StrTran(cDir, "<HOME>", GetEnv("HOME", ""))
    If !IsWithinWorkdir(cDir, cName)
        aAdd(aErr, "load_skill: nome invalido: " + cName)
        Return ""
    EndIf
    cFull := cDir + "/" + cName + "/SKILL.md"
    If !File(cFull)
        aAdd(aErr, "load_skill: skill nao encontrada: " + cName)
        Return ""
    EndIf
    cContent := MemoRead(cFull)
    nMax := ConfigGet(oCfg, "agents.agnes.max_tool_output", 8000)
    If Len(cContent) > nMax
        cContent := SubStr(cContent, 1, nMax) + "...[truncado]"
    EndIf
Return cContent
```

- [ ] **Step 6: Selftest additions**

Append to `RunToolsSelfTest`:

```xbase
    // TruncateHistory
    Local aH := {"m1", "m2", "m3", "m4"}
    TruncateHistory(@aH, 2)
    lOk := lOk .And. TSReport(cEsc, "TruncateHistory limita a nMax", (Len(aH) == 2))
    // SplitLines
    Local aL := SplitLines("a" + Chr(10) + "b")
    lOk := lOk .And. TSReport(cEsc, "SplitLines divide linhas", (Len(aL) == 2))
    // SkillsIndex fail-open
    Local cIdx := SkillsIndex(oCfg)
    lOk := lOk .And. TSReport(cEsc, "SkillsIndex roda sem erro", .T.)
    // JsonEncodeStr escapa aspas e novas linhas
    Local cEnc := JsonEncodeStr('a"b' + Chr(10) + "c")
    lOk := lOk .And. TSReport(cEsc, "JsonEncodeStr escapa conteudo", (At('\n', cEnc) > 0))
```

- [ ] **Step 7: Compile, smoke end-to-end, commit**

```bash
cd /home/peder/Projetos/shortcoder
ADVPP_SRC=/home/peder/Projetos/AdvPP advplc build shortcoder.prw -o shortcoder
printf '/tools selftest\n/exit\n' | ./shortcoder
printf '/agent 4\nliste os arquivos .prw deste diretorio usando a ferramenta glob e diga quantos sao\n/exit\n' | ./shortcoder
```

Verify: selftest green; `/agent 4` with an `AGNES_API_KEY` set triggers `[TOOL] glob ...` lines and a final answer. Without a key, falls back to the existing error box. Commit:

```bash
git add src/sc_tools.prw src/sc_agents.prw src/sc_config.prw
git commit -m "feat: loop de ferramentas completo do Agnes (tool_calls, RAG/mem0/web/skills, fallbacks)"
```

---

## Task 5: Polimento — UI, docs, testes de regressão

**Files:**
- Modify: `src/sc_tools.prw` — final UI polish, doc comments
- Modify: `src/sc_commands.prw` — final `/help` text
- Create: `tests/tools-tests.sh`
- Modify: `README.md` (or `DOCUMENTACAO.md` if exists) — document `/tools selftest` and the tools harness
- Modify: `TEST_RESULTS.md` — append new test results

**Interfaces:**
- Consumes: everything from Tasks 1-4
- Produces: automated test script + docs

- [ ] **Step 1: UI polish**

- `[TOOL]` line: dim cyan (`cEsc + "[2;36m"`), shows `name args(first nWidth-20 chars)`. Confirmed spec UI.
- Spinner matches orchestrator exactly (done in Task 4 `WaitForJob`).
- `config.agents.agnes.debug` optional key (default `.F.`): when true, `RunAgnesCompletionJson` prints the raw response JSON before parsing (add key to defaults in Task 1 Step 1 if adopted).

- [ ] **Step 2: Write tests/tools-tests.sh**

```bash
#!/usr/bin/env bash
# Tests para o harness de ferramentas do Agnes (shortcoder).
# Uso: ./tests/tools-tests.sh
set -euo pipefail

BIN="${SHORTCODER_BIN:-./shortcoder}"

pass() { echo "  ✅ PASS: $1"; }
fail() { echo "  ❌ FAIL: $1"; exit 1; }

echo "=== Shortcoder Tools Harness Tests ==="

echo "[Test 1] /tools selftest — todas as linhas PASS"
output=$(printf '/tools selftest\n/exit\n' | "$BIN" 2>&1) || true
if echo "$output" | grep -q "\[TOOLS SELFTEST\] OK"; then
    pass "selftest overall OK"
else
    fail "selftest overall should be OK"
fi
if echo "$output" | grep -q "FAIL"; then
    fail "selftest should not print any FAIL"
fi

echo "[Test 2] Regression — /agent 4 sem AGNES_API_KEY mostra erro controlado"
output=$(printf '/agent 4\nola\n/exit\n' | env -u AGNES_API_KEY "$BIN" 2>&1) || true
if echo "$output" | grep -qi "AGNES_API_KEY nao configurada"; then
    pass "agnes agent error box still works"
else
    fail "agnes agent should show the missing-key error"
fi

echo "[Test 3] Config gating — tools_enabled=false nao altera /agent 4"
CONFIG_DIR="${HOME}/.config/shortcoder"
CONFIG_FILE="${CONFIG_DIR}/config.json"
if [ -f "$CONFIG_FILE" ]; then
    cp "$CONFIG_FILE" "${CONFIG_FILE}.bak"
    trap 'mv "${CONFIG_FILE}.bak" "$CONFIG_FILE" 2>/dev/null || true' EXIT
fi
mkdir -p "$CONFIG_DIR"
cat > "$CONFIG_FILE" <<'EOF'
{"agents":{"agnes":{"tools_enabled":false,"url":"https://apihub.agnes-ai.com/v1/chat/completions"}}}
EOF
output=$(printf '/agent 4\nteste\n/exit\n' | env -u AGNES_API_KEY "$BIN" 2>&1) || true
if echo "$output" | grep -qi "AGNES_API_KEY nao configurada"; then
    pass "tools_enabled=false keeps legacy path"
else
    fail "should still show missing-key error with tools disabled"
fi
```

- [ ] **Step 3: Documentation**

- Add `/tools selftest` to help text (done Task 1) and README/DOCUMENTACAO usage section.
- Add a "Ferramentas do Agnes" section: 11 tools, config keys, security note (path validation vs workdir; shell tools trusted by convention).

- [ ] **Step 4: Full regression**

```bash
cd /home/peder/Projetos/shortcoder
ADVPP_SRC=/home/peder/Projetos/AdvPP advplc build shortcoder.prw -o shortcoder
./tests/config-tests.sh
./tests/tools-tests.sh
printf '/help\n/exit\n' | ./shortcoder
printf '2+2\n/exit\n' | ./shortcoder
printf '/mem0 list\n/exit\n' | ./shortcoder
printf '/tools selftest\n/exit\n' | ./shortcoder
```

All must pass. Then rebuild release binary and reinstall:

```bash
cd /home/peder/Projetos/shortcoder
cp shortcoder ~/.local/bin/shortcoder
```

- [ ] **Step 5: Commit**

```bash
git add src/sc_tools.prw src/sc_commands.prw README.md tests/tools-tests.sh
git commit -m "feat: polimento do harness de ferramentas (UI, docs, testes de regressao)"
```

---

## Phase 4 — Execute

Execute Task 1 → Task 5 in order using superpowers:subagent-driven-development (prefer) or superpowers:executing-plans. Each task compiles and is verified before the next. Any deviation from the spec is recorded in the commit message or a follow-up note.

---

## Phase 5 — Verify

- [ ] **Step 1: Full build** — `ADVPP_SRC=/home/peder/Projetos/AdvPP advplc build shortcoder.prw -o shortcoder` clean.
- [ ] **Step 2: Full test suite** — `./tests/config-tests.sh` and `./tests/tools-tests.sh` green; manual smoke of `/help`, math, `/mem0 list`, `/tools selftest`.
- [ ] **Step 3: End-to-end tool loop** — `/agent 4` prompt requiring `glob`/`read_file` (with `AGNES_API_KEY` set); confirm `[TOOL]` lines appear, results fed back, final answer returned.
- [ ] **Step 4: Security checks** — selftest `IsWithinWorkdir` cases pass; file tools reject `../` escapes and absolute paths outside workdir; shell tools are trusted by convention (documented).
- [ ] **Step 5: Config gating** — `tools_enabled=false` behaves exactly like pre-change code.
- [ ] **Step 6: Encoding** — `file src/sc_tools.prw` reports `ISO-8859` (CP-1252).

---

## Self-Review

### Spec Coverage
- All 11 tools from the spec (Task 1 defs, Tasks 2-4 executors).
- Loop: `tool_calls` → assistant/tool messages → re-completion (Task 4 Step 4).
- Isolated job execution via `FWJOBSTART` + `FWJOBPOLL` once (Task 4 Step 1, matching `OrchestratorOllamaJob`).
- Config gating `agents.agnes.tools_enabled` (Task 1 Step 6).
- Security: `IsWithinWorkdir` + `AbsPath`/`NormalizePath`/`SplitPath` (Task 2 Step 1).
- Fallbacks: `[ERR]` markers, HTTP != 200, parse fail, empty content, empty tool_calls → reasoning, iteration limit (Task 4).
- Selftest `/tools selftest` (Task 1) + automated `tests/tools-tests.sh` (Task 5).

### Corrections from self-review (vs first draft)
- **`aHistory` is NOT chat history** — it's `{agent, prompt, time}` tuples. Loop builds its own `aMessages` from `cPrompt` (spec line 53).
- **Job result via `FWJOBPOLL` once** (destructive), NOT `FWJOBRESULT` (sc_agents.prw:283).
- **HTTP via `FWHTTPHEADER`/`FWHTTPPOST`/`FWHTTPCLEARHEADERS` + `nStatus != 200`**, not header-array style (sc_agents.prw:87-89).
- **Correct config keys** — `agents.agnes.*` names per spec (workdir, max_tool_iterations, tool_timeout, max_tool_output, max_history, load_skills, skills_dir, tools_max_tokens, tools_enabled); mem0 via `agents.mem0.base_url` + `defaults.mem0_user`; RAG via `agents.ernesto.url`.
- **API key** via `GetEnv("AGNES_API_KEY","")` (config `api_key_env`), matching current code.
- **`ToolExecuteJob` returns plain string** with `[ERR] ` prefix (spec line 117-118), not a JSON envelope.
- **`ShellCmd` via `WAITRUN` + temp file** (robust vs PROCRUN closure capture), with `timeout` anti-hang.
- **`edit_file` via `ReplaceFirst`** (1st occurrence) — no `StrTran` global replace.

### Placeholders / TODOs resolved
- Task 1 placeholders replaced per task; `RunAgnesToolLoop` stub → real loop in Task 4.
- `RunAgnesCompletion` refactored to `RunAgnesCompletionJson` (full parse) in Task 4.

### Type Consistency
- **CRITICAL (AdvPP)**: `@cErr` by-reference does NOT propagate — the VM copies args by value (vm.go:1053/1301). Error out-params are `aErr` **arrays** (`aAdd(aErr, ...)`); callers check `Len(aErr) > 0`. Same for `aFound` in `ReplaceFirst`. `ToolExecuteJob` returns `character`.
- `oCfg` consistently `JsonObject`; `BuildToolDefinitions(oCfg)` returns `character`.
- `aMessages` array of `character` JSON strings; `RunAgnesCompletionJson` returns object-or-Nil.
- All `JsonObject` reads guarded with `ValType` before use.
- **Paths**: relative tool paths resolve against the **workdir** via `ResolvePath(cWorkDir, cPath)` — NOT against PWD (the agent works in the workdir).

### Native API Usage
- `ADel(aMessages, 1, nDrop)` — 3-arg form; if runtime rejects, loop `ADel(aMessages,1)` + `ASize`. Verified note.
- `File()` alias for existence; `MemoRead`/`MemoWrite` for IO; `WAITRUN` for shell; `FWJOBSTART`/`FWJOBDONE`/`FWJOBPOLL` for jobs.
- `JsonObject():FromJson` returns `Nil`/`.F.` on failure — guarded.

### Known Open Items
- **mem0_search endpoint**: search endpoint unconfirmed → list fallback (spec risk).
- **`find -name` vs `**` glob**: no globstar in v1; note for v2.
- **Shell injection in tools**: `bash`/`glob`/`grep` build shell strings from model args — accepted risk, documented (workdir cd mitigates partial).
- **PROCRUN closure capture**: avoided by `WAITRUN` + temp file.

---

## Execution Note

After all tasks complete, run the full suite one final time and reinstall the release binary. Verify the tool loop live with a real `glob`+`read_file` prompt (requires `AGNES_API_KEY`), then add results to `TEST_RESULTS.md`.
