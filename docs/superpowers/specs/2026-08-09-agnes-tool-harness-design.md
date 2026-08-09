# Harness Agêntico Nativo no Shortcoder — Agnes com Tool Calling (Caminho A)

Data: 2026-08-09
Status: aprovado para implementação

## Contexto

O shortcoder é uma TUI BBS em X-Polio compilada com AdvPP. Hoje o agente `agnes`
(`RunAgnesAgent`, src/sc_agents.prw:73) é um chat simples: 1 prompt → 1 resposta,
via API OpenAI-compatível `https://apihub.agnes-ai.com/v1/chat/completions`
(modelo `agnes-2.5-flash`). A Agnes 2.5 Flash suporta **tool calling**
(`tools` + `tool_choice`, formato OpenAI) e contexto de 512K.

O objetivo é dar ao agente `agnes` as mesmas capacidades de um agente do Opencode
(bash, arquivos, glob/grep, web, RAG, memória, skills) **nativamente em X-Polio**,
sem delegar a outro harness e sem modificar o AdvPP. O loop agêntico (ferramenta →
resultado → próximo passo) é implementado em X-Polio usando natives que o AdvPP já
expõe: `PROCRUN`/`WAITRUN` (subprocesso), file IO (`MemoRead`/`MemoWrite`/F*),
`FWHTTP*`, `FWJOBSTART`/`FWJOBPOLL` (goroutines assíncronas), `JsonObject` (parser
real), `UiStreamBox`/`UiMarkdown`.

## Decisões de escopo (validadas com o usuário)

1. **Paridade v1 = core completo**: bash/terminal, read/write/edit de arquivos,
   glob/grep, RAG (ernesto), mem0, skills e web.
2. **Identidade**: upgrade do agente `agnes` atual (não um agente novo), atrás do
   toggle `agents.agnes.tools_enabled` (default `.T.`). Pergunta simples sem
   `tool_calls` termina em 1 iteração e se comporta exatamente como hoje.
3. **Aprovação**: auto-aprovação restrita ao `agents.agnes.workdir`. Sem prompt
   interativo. O `bash` roda com `cd <workdir> &&`, mas **não é sandbox** — é
   convenção de diretório de trabalho, aceite consciente do usuário.

## Fora de escopo

- Streaming de respostas (`stream:false` em todas as chamadas, como hoje).
- Subagentes (despacho recursivo de sub-tarefas) — evolução futura.
- MCP *client* (o AdvPP só tem classe `MCPServer`). Ferramentas RAG/mem0/web
  cobrem o caso de uso.
- Plugin system / arquitetura extensível de tools via .prw externo.
- Sandbox real de bash (chroot/container) — só convenção de workdir.
- Prompt de confirmação interativo para mutações (decisão: auto-aprovar).

## Arquitetura

### Fluxo do loop agêntico

`RunAgnesAgent` ganha um ramo quando `agents.agnes.tools_enabled == .T.`:

```
RunAgnesAgent(cEsc, cPrompt, nWidth, aHistory, oCfg)
  ├─ lTools := ConfigGet(oCfg, "agents.agnes.tools_enabled", .T.)
  ├─ If !lTools → fluxo atual (1 chamada, sem tools) e Return
  ├─ aMessages := {system, user}           // array de strings JSON
  ├─ cToolsJson := BuildToolDefinitions(oCfg)
  ├─ cWorkDir := ConfigGet(oCfg, "agents.agnes.workdir", GetEnv("HOME","."))
  ├─ For i := 1 To ConfigGet(oCfg, "agents.agnes.max_tool_iterations", 12)
  │    cResp := CallAgnesTools(aMessages, cToolsJson, nMaxTokens)   // stream:false
  │    parse: content / tool_calls[] / finish_reason / reasoning_content
  │    ├─ finish_reason == "stop" → cFinal := content; Break
  │    ├─ tool_calls[] não-vazio → para cada call:
  │    │     ConOut dim: [TOOL] <nome> <args truncados>
  │    │     cResult := ExecToolViaJob(cWorkDir, cNome, cArgsJson)
  │    │               // = FWJOBSTART("ToolExecuteJob", ...) + spinner + FWJOBPOLL
  │    │     aAdd assistant msg (tool_calls re-serializados) a aMessages
  │    │     aAdd tool msg ({"role":"tool","tool_call_id":...,"content":...})
  │    │     TruncateHistory(aMessages)  // max_history
  │    └─ sem content e sem tool_calls → fallback reasoning_content; Break
  └─ renderiza cFinal (ou msg de limite atingido) na caixa AGENT:AGNES (1;33)
```

Chamadas HTTP usam o mesmo padrão do `RunAgnesAgent` atual: `FWHTTPHEADER`
(Authorization Bearer) + `FWHTTPPOST` + `FWHTTPCLEARHEADERS`. Nenhuma mudança no
AdvPP é necessária.

### Estado de mensagens

- `aMessages` é um array de **strings JSON já serializadas** (cada elemento é um
  message object). Isso evita re-serialização de objetos (`GetNames()` pode
  corromper JsonObject nesta runtime — ver sc_config.prw:291).
- Mensagens montadas por concatenação com `JsonEscape`:
  - `{"role":"system","content":"<sysprompt>"}`
  - `{"role":"user","content":"<prompt>"}`
  - assistant com tool_calls (re-serializada a partir do parse):
    `{"role":"assistant","content":null,"tool_calls":[{"id":"...","type":"function","function":{"name":"...","arguments":"..."}}]}`
  - tool: `{"role":"tool","tool_call_id":"<id>","content":"<resultado escapado>"}`
- Body da requisição: concatenação de `{"model":"agnes-2.5-flash","messages":[<...>],"tools":<cToolsJson>,"max_tokens":<n>}`.
- `TruncateHistory(aMessages)`: mantém no máximo `max_history` (60) mensagens,
  descartando os pares assistant/tool mais antigos.

### Registro de ferramentas (v1)

`BuildToolDefinitions(oCfg)` retorna a string JSON do array `tools` (formato
OpenAI function calling). Onze ferramentas:

| Ferramenta | Implementação (AdvPP) | Workdir? |
|---|---|---|
| `read_file(path, [offset], [limit])` | `MemoRead` + recorte de linhas | sim |
| `write_file(path, content)` | `MemoWrite` (sobrescreve) | sim |
| `edit_file(path, old, new)` | `MemoRead` → `StrTran` (1ª ocorrência; erro se `old` ausente) → `MemoWrite` | sim |
| `glob(pattern)` | shell `find <workdir> -name '<pattern>' -not -path '*/.git/*'` via `ShellCmd` | sim |
| `grep(pattern, [path])` | shell `rg -n --no-heading` (fallback `grep -rn`), cap 200 linhas | sim |
| `list_dir(path)` | shell `ls -la` (conveniência) | sim |
| `bash(command)` | shell `cd <workdir> && timeout <tool_timeout>s <command>`, stdout+stderr, cap `max_tool_output` | convenção (cd) |
| `rag_search(pergunta)` | `FWHTTPPOST` p/ `agents.ernesto.url`; devolve `choices[1].message.content` | não |
| `mem0_search(query)` | HTTP p/ servidor mem0 local (`agents.mem0.base_url`); endpoint de search a confirmar na implementação (fallback: listar memórias do usuário) | não |
| `web_fetch(url)` | `FWHTTPGET` + body truncado | não |
| `load_skill(name)` | `MemoRead` de `<skills_dir>/<name>/SKILL.md` | não |

### Execução de ferramentas (jobs + shell)

- Cada ferramenta roda num job assíncrono: `cJobId := FWJOBSTART("ToolExecuteJob", cWorkDir, cToolName, cArgsJson)`; loop de spinner (`FWJOBDONE` + `FWJOBPOLL`), mesmo padrão do `OrchestratorOllamaJob` (src/sc_agents.prw:159-291).
- `ToolExecuteJob` (Static Function nova em src/sc_tools.prw, VM isolado, **sem UI**):
  - Parse de `cArgsJson` via `JsonObject:FromJson`; extrai campos por ferramenta.
  - File tools: `MemoRead`/`MemoWrite` inline (rápidas).
  - Shell tools: acumula stdout de `PROCRUN` num `Local` via codeblock
    `bOnStdoutLine`; cap de saída `max_tool_output` (trunca com `...[truncated]`).
  - Falha → retorna `"[ERR] <detalhe>"` (mesmo marcador do orchestrator).
  - Retorna string com o resultado.
- `ShellCmd(cWorkDir, cCommand)`: monta comando de shell cross-platform.
  - Unix: `/bin/sh -c "cd <workdir> && <comando>"`.
  - Windows (detectado via `GetEnv("COMSPEC","")` não-vazio): `cmd /c`; para a
    tool `bash`, exige Git Bash no PATH. Linux é o alvo primário.
- Anti-hang: wrapper `timeout <tool_timeout>s` no unix (o `FWJOBPOLL` não cancela
  job; o timeout do shell é a mitigação).

### System prompt + skills

- System prompt fixo em pt-BR (idioma do usuário): papel do agente, workdir
  vigente, regra de usar ferramentas para tarefas, limite de saída por tool.
- `agents.agnes.load_skills == .T.` (default): injeta no system prompt um **índice**
  das skills disponíveis (nomes + linha `description:` dos `SKILL.md`, descobertos
  via `find <skills_dir> -name SKILL.md`). Conteúdo completo fica sob demanda via
  tool `load_skill(name)`, evitando inflar o contexto no v1.
- Falha ao ler skills não aborta o loop (fail-open, como `FilterFastModels`).

### Config (src/sc_config.prw)

Novas chaves no objeto `agents.agnes` do default JSON (o `BuildConfigJsonObj`
serializa o objeto plano via `ToJson()`; **não** mexe no assembly manual do
top-level):

```json
"agnes": {
  "enabled": true,
  "url": "https://apihub.agnes-ai.com/v1/chat/completions",
  "timeout": 30,
  "max_tokens": 500,
  "api_key_env": "AGNES_API_KEY",
  "tools_enabled": true,
  "tools_max_tokens": 4096,
  "workdir": "<HOME>",
  "max_tool_iterations": 12,
  "tool_timeout": 60,
  "max_tool_output": 8000,
  "max_history": 60,
  "load_skills": true,
  "skills_dir": "<HOME>/.claude/skills"
}
```

`workdir` e `skills_dir` são preenchidos com `GetEnv("HOME","")` no momento da
criação do default (write-once), mantendo o resto do comportamento atual.

### UI

- Resposta final: caixa `AGENT:AGNES` existente (cor `1;33`, `FormatMarkdownForBox`).
- Durante o loop: linha dim `[TOOL] <nome> <args truncados>` + spinner
  (reuso do padrão do orchestrator), contador de iteração e elapsed total.
- Respeita `cSCBorderStyle` e `AgentColor("agnes")`.

### Erros / fallbacks

- Sem `AGNES_API_KEY` → erro atual (`[ERROR] AGNES_API_KEY nao configurada`).
- HTTP falha no meio do loop → exibe último texto do assistant (se houver) + linha
  de erro; Break.
- Ferramenta falha → devolve `[ERR] ...` como tool result (Agnes se adapta e
  continua).
- `finish_reason == "tool_calls"` com `tool_calls` vazio → trata como erro, Break.
- Sem content e sem tool_calls → fallback para `reasoning_content` (padrão atual,
  src/sc_agents.prw:105).
- Atingiu `max_tool_iterations` → mensagem final "limite de ferramentas atingido".

### Segurança (workdir) — nota honesta

- Auto-aprovação. Ferramentas de arquivo validam o caminho resolvido dentro do
  workdir via `IsWithinWorkdir(cWorkDir, cPath)` — normaliza `.`/`..` manualmente
  (não há native de filesystem/path no AdvPP; é best-effort) e rejeita escape.
- `bash` roda com `cd <workdir> &&`, mas **não há sandbox**: o processo pode
  navegar fora do workdir. É uma convenção de diretório de trabalho, aceite
  consciente do usuário (decisão de escopo nº 3). Documentar em README/DOCUMENTACAO.

### Testes

Novo `tests/tools-tests.sh` no estilo do `tests/config-tests.sh` (pipe de comandos
+ grep), usando um comando oculto `/tools selftest` (ou env `SHORTCODER_TOOLS_TEST=1`):

1. `BuildToolDefinitions` → JSON parseável por `JsonObject:FromJson`.
2. `IsWithinWorkdir` rejeita escape (`../`, `/abs/fora`); aceita dentro.
3. Roundtrip `write_file` → `read_file` em diretório temp (deve retornar conteúdo).
4. `ShellCmd` executa comando simples (`echo`); retorna saída esperada.
5. Montagem do body de mensagens (system+user+assistant+tool) parseável.
6. Regressão: `/agent 4` + pergunta simples **sem** `AGNES_API_KEY` → mantém o erro
   atual (garante que `tools_enabled` default não quebra o fluxo legado).

### Arquivos afetados

| Arquivo | Mudança |
|---|---|
| `shortcoder.prw` | `#include "src/sc_tools.prw"` |
| `src/sc_tools.prw` | **novo** — `ToolExecuteJob`, `ShellCmd`, `IsWithinWorkdir`, `BuildToolDefinitions`, `CallAgnesTools`, `TruncateHistory`, helpers de parse/UI de tool |
| `src/sc_agents.prw` | ramo `tools_enabled` em `RunAgnesAgent` |
| `src/sc_config.prw` | novas chaves no default JSON de `agents.agnes` |
| `src/sc_commands.prw` | `/tools selftest` + entrada no `/help` |
| `src/sc_main.prw` | rota do `/tools selftest` |
| `tests/tools-tests.sh` | **novo** |

### Fases de implementação

1. **Infra**: config `agents.agnes.*`, `BuildToolDefinitions`, `CallAgnesTools` com
   tools vazio (regressão do fluxo atual), `/tools selftest`.
2. **File tools**: `read_file`/`write_file`/`edit_file` + `IsWithinWorkdir`.
3. **Shell tools**: `ShellCmd`, `bash`/`glob`/`grep`/`list_dir` via `ToolExecuteJob`.
4. **Loop completo**: parse de `tool_calls`, mensagens assistant/tool,
   `TruncateHistory`, RAG/mem0/web/skills, fallbacks.
5. **Polimento**: UI do loop (linhas `[TOOL]`/spinner), docs, testes de regressão.

## Risco conhecido

- `mem0_search` depende de endpoint de search no servidor mem0 local (`127.0.0.1:9081`)
  que ainda não foi confirmado; a implementação precisa verificar e, se ausente,
  cair para listagem de memórias do usuário.
