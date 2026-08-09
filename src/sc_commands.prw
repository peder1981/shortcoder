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
        cLine := "  model:    " + CfgValToStr(ConfigGet(oCfg, "defaults.model", "lfm25-1b-uncensored:latest"))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  agent:    " + CfgValToStr(ConfigGet(oCfg, "defaults.agent", "ollama"))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  mem0 user:" + CfgValToStr(ConfigGet(oCfg, "defaults.mem0_user", "default"))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        ConOut(BoxBlank(cEsc, nInner, "1;33"))

        // theme
        ConOut(BoxSection(cEsc, "THEME", nInner, "1;33"))
        cLine := "  border:   " + CfgValToStr(ConfigGet(oCfg, "theme.border_style", "box"))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  banner:   " + CfgValToStr(ConfigGet(oCfg, "theme.banner_style", "ascii"))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        ConOut(BoxBlank(cEsc, nInner, "1;33"))

        // agents
        ConOut(BoxSection(cEsc, "AGENTS", nInner, "1;33"))
        {
            Local aAgentNames := {"ollama","mem0","ernesto","agnes","orchestrator"}
            Local nAgentIdx
            For nAgentIdx := 1 To Len(aAgentNames)
                cLine := "  [" + CfgValToStr(ConfigGet(oCfg, "agents." + aAgentNames[nAgentIdx] + ".enabled", .T.)) + "] " + Upper(aAgentNames[nAgentIdx])
                ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
            Next nAgentIdx
        }
        ConOut(BoxBlank(cEsc, nInner, "1;33"))

        // features
        ConOut(BoxSection(cEsc, "FEATURES", nInner, "1;33"))
        cLine := "  history:  " + CfgValToStr(ConfigGet(oCfg, "features.history_max_entries", 100)) + " entries"
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  mem0:     " + CfgValToStr(ConfigGet(oCfg, "features.mem0_enabled", .T.))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))
        cLine := "  streaming:" + CfgValToStr(ConfigGet(oCfg, "features.streaming_enabled", .F.))
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m" + cLine + cEsc + "[0m", nInner, "1;33"))

        ConOut(BoxBottomD(cEsc, nInner, "1;33"))
        ConOut("")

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
            Return Nil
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

        // Resolver aliases de path curtos para o schema completo
        Local cAlias := Lower(cSetPath)
        If cAlias == "agent" .Or. cAlias == "model" .Or. cAlias == "mem0_user" .Or. cAlias == "mem0user"
            cSetPath := "defaults." + cSetPath
        ElseIf cAlias == "border" .Or. cAlias == "border_style"
            cSetPath := "theme.border_style"
        ElseIf cAlias == "banner" .Or. cAlias == "banner_style"
            cSetPath := "theme.banner_style"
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

    ElseIf Lower(cCmd) == "reset"
        // RESET: delete config file, reload with defaults
        Local cOldPath := cConfigPath
        // Reset: write empty config to force reload with defaults
        MemoWrite(cOldPath, "")
        oCfg := LoadConfig()
        ConOut("")
        ConOut(BoxTop(cEsc, nInner, "1;33"))
        ConOut(BoxLineAuto(cEsc, cEsc + "[33m[RESET]  Config reset to defaults" + cEsc + "[0m", nInner, "1;33"))
        ConOut(BoxBottom(cEsc, nInner, "1;33"))
        ConOut("")
    Else
        ConOut(cEsc + "[1;33m  [HELP] /config             — Show current config" + cEsc + "[0m")
        ConOut(cEsc + "[1;33m  [HELP] /config set <p> <v> — Set config value" + cEsc + "[0m")
        ConOut(cEsc + "[1;33m  [HELP] /config reset       — Reset to defaults" + cEsc + "[0m")
    EndIf

    aAdd(aHistory, {"config", cCmd, 0})
Return Nil

/*/{Protheus.doc} DetectAgent
    ORQUESTRACAO: Detecta qual agente usar baseado no conteudo da mensagem.
    Regras de classificacao:
      - Palavras-chave de memoria → mem0
      - Palavras-chave de dominio → ernesto (RAG)
      - Padrão → ollama (LLM geral)
@type function
/*/

/*/{Protheus.doc} DetectAgent
    ORQUESTRACAO: Detecta qual agente usar baseado no conteudo da mensagem.
    Regras de classificacao:
      - Palavras-chave de memoria → mem0
      - Palavras-chave de dominio → ernesto (RAG)
      - Padrão → ollama (LLM geral)
@type function
/*/
Static Function DetectAgent(cInput, cDefaultAgent, oCfg)
    Local cLower := Lower(cInput)
    
    // Regra 1: Comandos mem0 explicitos
    If Left(cLower, 10) == "/mem0 " .Or. cLower == "/mem0 list" .Or. cLower == "/mem0 add" .Or. cLower == "/mem0 clear"
        Return "mem0"
    EndIf
    
    // Regra 2: Palavras-chave de dominio X-Polio — só se aplica quando o
    // usuario nao escolheu um agente explicitamente (evita sobrepor /agent).
    If Lower(cDefaultAgent) != "ollama"
        Return cDefaultAgent
    EndIf

    Local aErnestoKW := ConfigGet(oCfg, "routing.ernesto_keywords", { ;
        "campo", "tabela", "sx2", "sx3", "six", "formulario", "rotina", ;
        "como funciona", "onde esta", "o que e", "query", "sql", "trigger", ;
        "indice", "protheus", "advpl", "tlpp", "totvs", "mata", "finan", ;
        "se1", "sa1", "sb1", "sc1", "sd1", "sf1", "sg1", "sh1", ;
        "d_e_l_e_t_", "xfilial", "fwexecstatement", "tcquery", "dbquery", ;
        "entrada", "rotina m", "user function", "usf_", "paramixb" ;
    })
    Local aMem0KW := ConfigGet(oCfg, "routing.mem0_keywords", {"/mem0","memoria","lembrar","store"})
    Local i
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
    
    // Regra 3: Padrão usa agente selecionado
Return cDefaultAgent

/*/{Protheus.doc} ShowUserMessage
@type function
/*/

/*/{Protheus.doc} ShowHistory
@type function
/*/
Static Function ShowHistory(cEsc, aHistory, nWidth, oCfg)
    Local nInner := nWidth - 2
    Local i, cPlain, cContent, cAgent, cSecs, cMsg

    ConOut("")
    ConOut(BoxTopD(cEsc, nInner, "1;33"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxTitleD(cEsc, "[ HISTORY ]", nInner, "1;33", "1;36"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxDivD(cEsc, nInner, "1;33"))

    If Len(aHistory) == 0
        ConOut(BoxLineAutoD(cEsc, cEsc + "[2m[EMPTY] No conversation history" + cEsc + "[0m", nInner, "1;33"))
    Else
        For i := 1 To Len(aHistory)
            cAgent   := aHistory[i][1]
            cSecs    := "(" + AllTrim(Str(aHistory[i][3], 5, 1)) + "s)"
            cMsg     := Left(aHistory[i][2], Max(0, nInner - 12 - Len(cAgent) - Len(cSecs)))
            cPlain   := "  [" + StrZero(i, 3) + "] " + cAgent + " " + cSecs + " " + cMsg
            cContent := "  " + cEsc + "[2m[" + StrZero(i, 3) + "]" + cEsc + "[0m " + cEsc + "[" + AgentColor(cAgent, oCfg) + "m" + cAgent + cEsc + "[0m " + cEsc + "[2m" + cSecs + cEsc + "[0m " + cMsg
            ConOut(BoxLineD(cEsc, cContent, Utf8Len(cPlain), nInner, "1;33"))
        Next i
    EndIf

    ConOut(BoxBottomD(cEsc, nInner, "1;33"))
    ConOut("")
Return Nil

/*/{Protheus.doc} JsonEscape
    Escapa uma string para uso segura dentro de um valor JSON
@type function
/*/
