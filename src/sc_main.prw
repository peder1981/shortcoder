/*/{Protheus.doc} Main
    shortcoder — TUI estilo BBS classico com estetica retrô.
    Interface 100% legivel com caixas delimitadas e texto quebrado corretamente.
    ORQUESTRACAO ENTRE AGENTES:
      - Detecta dominio da pergunta (Mem0, geral)
      - Roteia automaticamente para o agente mais adequado
      - Suporta multi-agente (agente primario + sec undario)
@type function
@author Peder Munksgaard
@since 02/08/2026
/*/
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

    oCfg := LoadConfig()
    Private cSCBorderStyle := GetBorderStyle(oCfg)

    cDefModel   := ConfigGet(oCfg, "defaults.model",  "lfm25-1b-uncensored:latest")
    cAgent      := ConfigGet(oCfg, "defaults.agent",  "ollama")
    cMemUser    := ConfigGet(oCfg, "defaults.mem0_user", "default")
    nErnestoTimeout := ConfigGet(oCfg, "agents.ernesto.timeout", 90)
    nHistoryMax  := ConfigGet(oCfg, "features.history_max_entries", 100)

    // A escolha salva por /model (defaults.model) vale mais que o "default"
    // do models.json, que so entra quando a config nao define modelo.
    cModel := cDefModel
    LoadModels(cModelsJs, @aModels, @cDefModel)
    If Empty(cModel)
        cModel := cDefModel
    EndIf

    ShowBBSHeader(cEsc, nWidth, oCfg)
    ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)

    ConOut(cEsc + "[2m  Carregando " + cModel + " em memoria..." + cEsc + "[0m")
    OllamaPreload(cModel, oCfg)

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
            ShowBBSHeader(cEsc, nWidth, oCfg)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            Loop
        ElseIf Lower(cInput) == "/model"
            Local cOldModel := cModel
            cModel := PickModel(cEsc, aModels, cModel, nWidth)
            If cModel != cOldModel
                ConOut(cEsc + "[2m  Descarregando " + cOldModel + " e carregando " + cModel + "..." + cEsc + "[0m")
                OllamaUnload(cOldModel)
                OllamaPreload(cModel, oCfg)
                ConfigSet(oCfg, "defaults.model", cModel)
                SaveConfig(oCfg, cConfigPath)
            EndIf
            Loop
        ElseIf Lower(cInput) == "/agent"
            Local cOldAgent := cAgent
            cAgent := PickAgent(cEsc, cAgent, nWidth, oCfg)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            If cAgent != cOldAgent
                ConfigSet(oCfg, "defaults.agent", cAgent)
                SaveConfig(oCfg, cConfigPath)
            EndIf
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
            ShowHistory(cEsc, aHistory, nWidth, oCfg)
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
            RefreshBorderStyle(oCfg)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            ConOut(cEsc + "[2m  [RELOAD] Config reloaded from " + cConfigPath + cEsc + "[0m")
            Loop
        ElseIf Lower(Left(cInput, 7)) == "/config"
            RunConfigCmd(cEsc, oCfg, cConfigPath, cInput, nWidth, @aHistory)
            cModel    := ConfigGet(oCfg, "defaults.model", cModel)
            cAgent    := ConfigGet(oCfg, "defaults.agent", cAgent)
            cMemUser  := ConfigGet(oCfg, "defaults.mem0_user", cMemUser)
            nErnestoTimeout := ConfigGet(oCfg, "agents.ernesto.timeout", nErnestoTimeout)
            nHistoryMax  := ConfigGet(oCfg, "features.history_max_entries", nHistoryMax)
            RefreshBorderStyle(oCfg)
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            Loop
        ElseIf Left(Lower(cInput), 6) == "/tools"
            RunToolsCmd(cEsc, nWidth, oCfg, SubStr(cInput, 8))
            Loop
        Else
            ShowUserMessage(cEsc, cInput, nWidth)

            cSelectedAgent := DetectAgent(cInput, cAgent, oCfg)

            If cSelectedAgent == "mem0"
                RunMem0Agent(cEsc, cMemUser, nWidth, @aHistory, oCfg)
            ElseIf cSelectedAgent == "ernesto"
                RunErnestoAgent(cEsc, cInput, cModel, nWidth, @aHistory, nErnestoTimeout, oCfg)
            ElseIf cSelectedAgent == "agnes"
                If ConfigGet(oCfg, "agents.couple_enabled", .T.)
                    RunCoupleAgent(cEsc, cInput, cModel, nWidth, @aHistory, oCfg, "agnes")
                Else
                    RunAgnesAgent(cEsc, cInput, nWidth, @aHistory, oCfg)
                EndIf
            ElseIf cSelectedAgent == "orchestrator"
                RunOrchestratorAgent(cEsc, cInput, aModels, cModel, nWidth, @aHistory, oCfg)
            Else
                If ConfigGet(oCfg, "agents.couple_enabled", .T.)
                    RunCoupleAgent(cEsc, cInput, cModel, nWidth, @aHistory, oCfg, "ollama")
                Else
                    RunOllamaAgent(cEsc, cInput, cModel, nWidth, @aHistory, oCfg)
                EndIf
            EndIf
        EndIf
    End

    OllamaUnload(cModel)
    ConOut(cEsc + "[2m[EOF] Conectado por " + cSession + cEsc + "[0m")
Return

/*/{Protheus.doc} NewSessionId
@type function
/*/
