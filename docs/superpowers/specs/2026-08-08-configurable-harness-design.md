# Shortcoder Configurável — Config File + /config + /reload

Data: 2026-08-08
Status: aprovado para implementação

## Contexto

O shortcoder atual tem ~1600 linhas em um único arquivo `shortcoder.prw`. Todos os
valores críticos estão hardcoded: URLs dos agentes, timeouts, cores do tema,
palavras-chave de roteamento, modelo padrão, limites de history.

O objetivo é tornar **tudo configurável via arquivo JSON** (`~/.config/shortcoder/config.json`),
sem modificar o AdvPP, mantendo compatibilidade total (arquivo ausente = defaults atuais).

## Fora de escopo

- Streaming de respostas (decidido como feature separada).
- Novo agente como plugin .prw (arquitetura extensível — futuro).
- Migração de dados de configuração existente (não há config anterior).
- Schema validation com JSON Schema (overkill para este escopo).
- Hot-reload automático de config (o comando `/reload` atende).

## Arquitetura

### Arquivo de Config

```
~/.config/shortcoder/config.json
```

Criado automaticamente na primeira execução se não existir (write-once, nunca sobrescreve).

### Estrutura do JSON

```json
{
  "defaults": {
    "model": "lfm25-1b-uncensored:latest",
    "agent": "ollama",
    "mem0_user": "default"
  },
  "agents": {
    "ollama": {
      "enabled": true,
      "url": "http://127.0.0.1:11434/v1/chat/completions",
      "timeout": 30,
      "max_tokens": 500
    },
    "mem0": {
      "enabled": true,
      "base_url": "http://127.0.0.1:9081",
      "timeout": 30
    },
    "ernesto": {
      "enabled": true,
      "url": "http://127.0.0.1:9081/v1/chat/completions",
      "timeout": 90,
      "max_tokens": 500
    },
    "agnes": {
      "enabled": true,
      "url": "https://apihub.agnes-ai.com/v1/chat/completions",
      "timeout": 30,
      "max_tokens": 500,
      "api_key_env": "AGNES_API_KEY"
    },
    "orchestrator": {
      "enabled": true,
      "agnes_url": "https://apihub.agnes-ai.com/v1/chat/completions",
      "ollama_url": "http://127.0.0.1:11434/v1/chat/completions",
      "timeout": 30,
      "max_tokens": 500,
      "max_model_size_mb": 3072
    }
  },
  "routing": {
    "ernesto_keywords": [
      "campo", "tabela", "sx2", "sx3", "six", "formulario", "rotina",
      "como funciona", "onde esta", "o que e", "query", "sql", "trigger",
      "indice", "protheus", "advpl", "tlpp", "totvs", "mata", "finan",
      "se1", "sa1", "sb1", "sc1", "sd1", "sf1", "sg1", "sh1",
      "d_e_l_e_t_", "xfilial", "fwexecstatement", "tcquery", "dbquery",
      "entrada", "rotina m", "user function", "usf_", "paramixb"
    ],
    "mem0_keywords": [
      "/mem0", "memoria", "lembrar", "store", "记忆"
    ]
  },
  "theme": {
    "colors": {
      "primary": "1;33",
      "secondary": "1;36",
      "agent_ollama": "1;36",
      "agent_mem0": "1;32",
      "agent_ernesto": "1;35",
      "agent_agnes": "1;33",
      "agent_orchestrator": "1;31"
    },
    "border_style": "box",
    "banner_style": "ascii"
  },
  "features": {
    "history_max_entries": 100,
    "mem0_enabled": true,
    "streaming_enabled": false
  }
}
```

### Novo Comando: `/config`

| Uso | Comportamento |
|-----|--------------|
| `/config` | Mostra config atual formatada em caixa BBS |
| `/config set <path> <value>` | Define valor via path JSON (dot-notation), persiste no disco |
| `/config reset` | Reseta tudo para defaults hardcoded, sobrescreve arquivo |

**Path syntax** (dot-notation, igual jq):
- `defaults.model` → modelo padrão
- `agents.ernesto.timeout` → timeout do ernesto
- `theme.colors.agent_ollama` → cor do agente ollama
- `routing.ernesto_keywords` → keyword é array, usar `reset` para limpar, `set` só aceita valores scalar

**Validação**:
- Path inválido → mensagem de erro sem crashing
- Tipo errado (ex: string onde espera int) → mensagem de erro, valor não aplicado
- Value vazio → remove a key do objeto (para arrays: reseta para vazio)

### Novo Comando: `/reload`

Recarrega `~/.config/shortcoder/config.json` em memória. Útil após editar o arquivo
externamente (editor de texto) sem precisar sair do shortcoder.

```
╭─ SYSTEM ─────────────────────────────────────────────╮
│  Config reloaded from ~/.config/shortcoder/config.json │
╰───────────────────────────────────────────────────────╯
```

### Funções Novas no Código

#### `LoadConfig(cPath)` → object
- Lê o JSON do caminho especificado
- Aplica defaults em cascade: se uma key não existe, usa o valor hardcoded atual
- Retorna objeto JsonObject com a config completa
- Se arquivo não existe ou é inválido, retorna Nil (Main trata como "usar defaults")
- Na primeira execução (arquivo não existe), cria o arquivo com todos os defaults
- **Write-once guarantee**: nunca sobrescreve config existente do usuário

#### `ConfigGet(oCfg, cAgent, cKey, cDefault)` → value
- Helper para acessar valores aninhados com fallback
- Ex: `ConfigGet(oCfg, "ernesto", "timeout", 90)` → retorna `oCfg["agents"]["ernesto"]["timeout"]` ou 90
- Suporta paths aninhados: `ConfigGet(oCfg, "theme.colors", "agent_ollama", "1;36")`
- Na verdade, melhor: `ConfigGet(oCfg, cPath, cDefault)` onde cPath é dot-notation

#### `ConfigSet(oCfg, cPath, cValue)` → logical
- Define valor via dot-notation, retorna .T. se sucesso, .F. se path inválido
- Ex: `ConfigSet(oCfg, "agents.ernesto.timeout", 120)`
- Para arrays: só aceita replace completo, não append

#### `SaveConfig(oCfg, cPath)` → logical
- Serializa objeto de volta para JSON com indentação legível
- Cria diretório se não existir
- Retorna .T. se sucesso

#### `ReloadConfig()` → logical
- Chama `LoadConfig` + `SaveConfig` (para normalizar)
- Atualiza variaveis globais/locales de Main (cAgent, cModel, etc.)
- Exibe confirmação visual

### Variaveis que Viram Dinâmicas

| Antes (hardcoded) | Depois (config) |
|-------------------|-----------------|
| `cDefModel := "lfm25-1b-uncensored:latest"` | `ConfigGet(oCfg, "defaults.model", "lfm25-1b-uncensored:latest")` |
| `nErnestoTimeout := Val(GetEnv(...))` | `ConfigGet(oCfg, "agents.ernesto.timeout", 90)` |
| `AgentColor()` hardcoded | `ConfigGet(oCfg, "theme.colors.agent_" + cAgent, "1;37")` |
| `aProtheusKeywords` hardcoded | `ConfigGet(oCfg, "routing.ernesto_keywords", aDefaultKeywords)` |
| Border style (box vs double) | `ConfigGet(oCfg, "theme.border_style", "box")` |
| Banner style | `ConfigGet(oCfg, "theme.banner_style", "ascii")` |

### Mudanças em Funções Existentes

#### `Main()`
- Adicionar `oCfg := LoadConfig(cConfigPath)`
- Todas as variaveis locais que hoje têm valor hardcoded passam a usar `ConfigGet`
- Adicionar handlers para `/config` e `/reload` no loop principal

#### `DetectAgent()`
- Keywords de roteamento vêm do config, não mais de array hardcoded

#### `AgentColor()`
- Cor vem do config via `ConfigGet(oCfg, "theme.colors.agent_" + Lower(cAgent), "1;37")`

#### `ShowBBSHeader()`
- Se `banner_style == "ascii"` → BigFont (comportamento atual)
- Se `banner_style == "text"` → apenas texto centralizado (versao mais simples)

#### `ShowStatus()`
- Agora mostra também informações do config (ex: "config: loaded" ou "config: default")

#### `ShowBBSHelp()`
- Adicionar seção "CONFIGURACAO:" com `/config` e `/reload`

### Backward Compatibility

- Se `~/.config/shortcoder/config.json` não existe → comportamento idêntico ao atual
- Se o JSON existir mas estiver mal formado → log de erro dim + usar defaults
- Se uma key do config estiver ausente → usar default hardcoded
- Arquivo models.json continua funcionando como antes (não é substituído pelo config)

### Testes

1. **Config ausente** → programa roda com defaults, arquivo é criado na primeira saida
2. **Config parcial** → só keys presentes são usadas, resto usa defaults
3. **Config set** → `/config set agents.ernesto.timeout 120` persiste no disco, efeito imediato
4. **Config set invalido** → mensagem de erro, valor não aplicado, arquivo não corrompido
5. **Config reset** → reseta para defaults, sobrescreve arquivo
6. **Reload** → `/reload` recarrega arquivo do disco
7. **Theme swap** → mudar cor de agente via config e confirmar na UI
8. **Routing edit** → adicionar keyword personalizada e testar roteamento automatico
9. **Edge case**: config com valores extremos (timeout 0, timeout -1, max_tokens 0) → validacao basica
10. **Edge case**: config com keys extras não reconhecidas → ignorado silenciosamente (fail-open)

## Implantação

### Fase 1 — Core config
- [ ] `LoadConfig()`, `ConfigGet()`, `ConfigSet()`, `SaveConfig()`
- [ ] Criar config padrão na primeira execucao (write-once)
- [ ] Migrar `cDefModel`, `nErnestoTimeout`, `cAgent` para config

### Fase 2 — Tema e visual
- [ ] `theme.colors.*` → substituir `AgentColor()` hardcoded
- [ ] `theme.border_style` → alternar entre "box" e "double"
- [ ] `theme.banner_style` → alternar entre "ascii" e "text"

### Fase 3 — Roteamento e agentes
- [ ] `routing.ernesto_keywords` → substituir array hardcoded em `DetectAgent()`
- [ ] `routing.mem0_keywords` → nova regra de roteamento
- [ ] `agents.*.enabled` → pular agente desabilitado de `/agent` menu
- [ ] `agents.*.timeout` → timeout dinamico por agente
- [ ] `agents.*.url` → URL dinamica por agente

### Fase 4 — Comandos /config e /reload
- [ ] `/config` (visualizacao)
- [ ] `/config set <path> <value>`
- [ ] `/config reset`
- [ ] `/reload`
- [ ] Atualizar `/help`

### Fase 5 — Features e testes
- [ ] `features.history_max_entries` → limitar historico
- [ ] `features.mem0_enabled` → desabilitar mem0 se desejado
- [ ] Testes automatizados (pipe tests como os existentes)
- [ ] Atualizar README.md
