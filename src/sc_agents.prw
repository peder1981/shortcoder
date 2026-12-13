/*/{Protheus.doc} OllamaSetKeepAlive
    Dispara um /api/generate sem "prompt" — o Ollama interpreta isso como
    pedido de load/unload puro (nao gera texto, so ajusta o keep_alive do
    modelo em memoria). cKeepAliveJson vai cru no body: '"30m"' pra manter
    carregado, "0" pra descarregar imediatamente. Melhor esforco: erro de
    rede (Ollama fora do ar) e silenciosamente ignorado, nunca interrompe
    o fluxo do harness por causa de um preload/unload.
@type function
/*/
Static Function OllamaSetKeepAlive(cModel, cKeepAliveJson)
    Local cBody := '{"model":"' + cModel + '","keep_alive":' + cKeepAliveJson + '}'
    FWHTTPTIMEOUT(60)
    FWHTTPPOST("http://127.0.0.1:11434/api/generate", cBody, "application/json")
Return Nil

/*/{Protheus.doc} OllamaPreload
    Carrega cModel na memoria do Ollama antes da primeira mensagem real,
    usando o mesmo agents.ollama.keep_alive da config (default 30m) —
    assim o modelo ja fica quente pelo tempo normal de sessao, sem exigir
    configuracao separada so pro preload.
@type function
/*/
Static Function OllamaPreload(cModel, oCfg)
    OllamaSetKeepAlive(cModel, '"' + ConfigGet(oCfg, "agents.ollama.keep_alive", "30m") + '"')
Return Nil

/*/{Protheus.doc} OllamaUnload
    Forca o descarregamento imediato de cModel da memoria do Ollama
    (keep_alive:0). Usado ao trocar de modelo via /model (descarrega o
    antigo antes de carregar o novo) e ao sair do harness (nao deixa o
    processo do Ollama com um modelo pesado ocupando RAM/VRAM a toa).
@type function
/*/
Static Function OllamaUnload(cModel)
    OllamaSetKeepAlive(cModel, "0")
Return Nil

/*/{Protheus.doc} OllamaCoreCall
    Chamada HTTP pura ao Ollama local, sem nenhum ConOut/Box. Devolve
    {lOk, cContent, cKind, cDetail}: lOk indica sucesso; cContent traz o
    texto de resposta (bruto, sem formatacao) quando lOk; cKind classifica
    a falha ("TIMEOUT","HTTPERR","NOCONTENT","NORESPONSE","PARSEERR")
    quando !lOk, com cDetail carregando o texto extra (status HTTP +
    mensagem) so no caso HTTPERR. Usada tanto pela chamada direta
    (RunOllamaAgent) quanto pelo fallback do RunCoupleAgent, para as duas
    nunca divergirem na logica de chamada/parse.
@type function
/*/
Static Function OllamaCoreCall(cPrompt, cModel, oCfg)
    Local nStatus, cBody, oJ, oChoice, cErr
    Local cContent, cReasoning

    cBody := '{"model":"' + cModel + '","messages":[{"role":"user","content":"' + JsonEscape(cPrompt) + '"}],"stream":false,"max_tokens":500,"keep_alive":"' + ConfigGet(oCfg, "agents.ollama.keep_alive", "30m") + '"}'

    FWHTTPTIMEOUT(ConfigGet(oCfg, "agents.ollama.timeout", 30))
    nStatus := FWHTTPPOST("http://127.0.0.1:11434/v1/chat/completions", cBody, "application/json")

    If nStatus != 200
        cErr := FWHTTPERROR()
        If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
            Return {.F., "", "TIMEOUT", ""}
        EndIf
        Return {.F., "", "HTTPERR", AllTrim(Str(nStatus)) + " — " + Left(cErr, 40)}
    EndIf

    cBody := FWHTTPBODY()
    oJ := JsonObject():New()
    If ValType(oJ:FromJson(cBody)) == "C"
        Return {.F., "", "PARSEERR", ""}
    EndIf

    oChoice := oJ["choices"][1]
    If !(ValType(oChoice) $ "JO")
        Return {.F., "", "NORESPONSE", ""}
    EndIf

    cContent := AllTrim(oChoice["message"]["content"])
    cReasoning := AllTrim(oChoice["message"]["reasoning"])
    If !Empty(cContent)
        Return {.T., cContent, "OK", ""}
    ElseIf !Empty(cReasoning)
        Return {.T., cReasoning, "OK", ""}
    EndIf
Return {.F., "", "NOCONTENT", ""}

/*/{Protheus.doc} OllamaFormatResult
    Formata o {lOk,...} de OllamaCoreCall no texto pronto para dentro da
    box (mesmas mensagens que RunOllamaAgent sempre mostrou), sem repetir
    a logica de classificacao de erro em cada lugar que precisa exibi-la.
@type function
/*/
Static Function OllamaFormatResult(cEsc, aResult, nInner, oCfg)
    Local cKind := aResult[3]
    Local cDetail := aResult[4]
    Local cResponse

    If aResult[1]
        Return FormatMarkdownForBox(cEsc, aResult[2], nInner, "1;36")
    EndIf

    If cKind == "TIMEOUT"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[TIMEOUT] Model too slow (load >" + AllTrim(Str(ConfigGet(oCfg, "agents.ollama.timeout", 30))) + "s) — try /agent 1 for fast LLM or raise agents.ollama.timeout" + cEsc + "[0m", nInner, "1;36")
    ElseIf cKind == "HTTPERR"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] HTTP " + cDetail + cEsc + "[0m", nInner, "1;36")
    ElseIf cKind == "NOCONTENT"
        cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO CONTENT]" + cEsc + "[0m", nInner, "1;36")
    ElseIf cKind == "NORESPONSE"
        cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO RESPONSE]" + cEsc + "[0m", nInner, "1;36")
    Else
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[PARSE ERR]" + cEsc + "[0m", nInner, "1;36")
    EndIf
Return cResponse

/*/{Protheus.doc} RunOllamaAgent
@type function
/*/
Static Function RunOllamaAgent(cEsc, cPrompt, cModel, nWidth, aHistory, oCfg)
    Local nStart := Seconds()
    Local nInner := nWidth - 2
    Local aResult := OllamaCoreCall(cPrompt, cModel, oCfg)
    Local cResponse := OllamaFormatResult(cEsc, aResult, nInner, oCfg)

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;36"))
    ConOut(BoxAgentTitle(cEsc, "AGENT:OLLAMA", cModel, nInner, "1;36"))
    ConOut(BoxDiv(cEsc, nInner, "1;36"))
    ConOut(cResponse)
    ConOut(BoxBottom(cEsc, nInner, "1;36"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s response time" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {"ollama", cPrompt, Seconds() - nStart})
Return Nil

/*/{Protheus.doc} AgnesCoreCall
    Chamada ao agente remoto Agnes 2.5 Flash, sem ConOut/Box. Devolve
    {lOk, cContent, cKind, cDetail} no mesmo formato de OllamaCoreCall,
    com cKind adicional "NOTCONFIGURED" quando AGNES_API_KEY nao esta
    definida — esse caso e uma falha permanente de configuracao, nao uma
    "queda" transiente, entao RunCoupleAgent nunca tenta failover por
    causa dele (evita mascarar silenciosamente uma chave esquecida atras
    do Ornith, e mantem o /agent 4 sem chave respondendo o erro de sempre).
@type function
/*/
Static Function AgnesCoreCall(cPrompt, oCfg, cEsc, nWidth)
    Local cApiKey := GetEnv("AGNES_API_KEY", "")
    Local cFinal, nStatus, cBody, oJ, oChoice, cErr
    Local cContent, cReasoning

    If Empty(cApiKey)
        Return {.F., "", "NOTCONFIGURED", ""}
    EndIf

    If ConfigGet(oCfg, "agents.agnes.tools_enabled", .T.)
        cFinal := RunAgnesToolLoop(oCfg, cPrompt, cEsc, nWidth)
        If Left(cFinal, 5) == "[ERR]"
            Return {.F., "", "TOOLERR", cFinal}
        EndIf
        Return {.T., cFinal, "OK", ""}
    EndIf

    cBody := '{"model":"agnes-2.5-flash","messages":[{"role":"user","content":"' + JsonEscape(cPrompt) + '"}],"stream":false,"max_tokens":500}'

    FWHTTPHEADER("Authorization", "Bearer " + cApiKey)
    nStatus := FWHTTPPOST("https://apihub.agnes-ai.com/v1/chat/completions", cBody, "application/json")
    FWHTTPCLEARHEADERS()

    If nStatus != 200
        cErr := FWHTTPERROR()
        If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
            Return {.F., "", "TIMEOUT", ""}
        EndIf
        Return {.F., "", "HTTPERR", AllTrim(Str(nStatus)) + " — " + Left(cErr, 40)}
    EndIf

    cBody := FWHTTPBODY()
    oJ := JsonObject():New()
    If ValType(oJ:FromJson(cBody)) == "C"
        Return {.F., "", "PARSEERR", ""}
    EndIf

    oChoice := oJ["choices"][1]
    If !(ValType(oChoice) $ "JO")
        Return {.F., "", "NORESPONSE", ""}
    EndIf

    cContent := AllTrim(oChoice["message"]["content"])
    cReasoning := AllTrim(oChoice["message"]["reasoning_content"])
    If !Empty(cContent)
        Return {.T., cContent, "OK", ""}
    ElseIf !Empty(cReasoning)
        Return {.T., cReasoning, "OK", ""}
    EndIf
Return {.F., "", "NOCONTENT", ""}

/*/{Protheus.doc} AgnesFormatResult
    Formata o {lOk,...} de AgnesCoreCall no texto pronto para dentro da
    box (mesmas mensagens que RunAgnesAgent sempre mostrou).
@type function
/*/
Static Function AgnesFormatResult(cEsc, aResult, nInner)
    Local cKind := aResult[3]
    Local cDetail := aResult[4]
    Local cResponse

    If aResult[1]
        Return FormatMarkdownForBox(cEsc, aResult[2], nInner, "1;33")
    EndIf

    If cKind == "NOTCONFIGURED"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] AGNES_API_KEY nao configurada" + cEsc + "[0m", nInner, "1;33")
    ElseIf cKind == "TOOLERR"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] " + cDetail + cEsc + "[0m", nInner, "1;33")
    ElseIf cKind == "TIMEOUT"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[TIMEOUT] Agnes API too slow" + cEsc + "[0m", nInner, "1;33")
    ElseIf cKind == "HTTPERR"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] HTTP " + cDetail + cEsc + "[0m", nInner, "1;33")
    ElseIf cKind == "NOCONTENT" .Or. cKind == "NORESPONSE"
        cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO CONTENT]" + cEsc + "[0m", nInner, "1;33")
    Else
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[PARSE ERR]" + cEsc + "[0m", nInner, "1;33")
    EndIf
Return cResponse

/*/{Protheus.doc} RunAgnesAgent
    Agente remoto Agnes 2.5 Flash (https://wiki.agnes-ai.com/en/docs/agnes-25-flash),
    API compativel com OpenAI chat completions. Chave via env var AGNES_API_KEY,
    enviada como header "Authorization: Bearer <key>" (FWHTTPHEADER, limpo logo
    apos a chamada pra nao vazar pras requisicoes locais de ollama/mem0/ernesto).
@type function
/*/
Static Function RunAgnesAgent(cEsc, cPrompt, nWidth, aHistory, oCfg)
    Local nStart := Seconds()
    Local nInner := nWidth - 2
    Local aResult := AgnesCoreCall(cPrompt, oCfg, cEsc, nWidth)
    Local cResponse := AgnesFormatResult(cEsc, aResult, nInner)

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;33"))
    ConOut(BoxAgentTitle(cEsc, "AGENT:AGNES", "agnes-2.5-flash", nInner, "1;33"))
    ConOut(BoxDiv(cEsc, nInner, "1;33"))
    ConOut(cResponse)
    ConOut(BoxBottom(cEsc, nInner, "1;33"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s response time" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {"agnes", cPrompt, Seconds() - nStart})
Return Nil

/*/{Protheus.doc} RunCoupleAgent
    "O casal": Ornith (ollama local) e Agnes (remoto) se cobrem. Tenta o
    agente preferido (cPrimary "ollama" ou "agnes") primeiro; se a
    chamada falhar por um motivo transiente (timeout, HTTP erro, parse,
    sem conteudo — nao "NOTCONFIGURED", que e falha permanente de setup
    e nunca aciona failover), tenta o outro antes de desistir. Quando o
    fallback responde, uma nota [COUPLE] deixa claro pro usuario que o
    agente que apareceu na caixa nao foi o selecionado originalmente —
    a experiencia nunca fica sem resposta, mas tambem nunca finge que
    nada aconteceu. Controlado por agents.couple_enabled (default .T.).
@type function
/*/
Static Function RunCoupleAgent(cEsc, cInput, cModel, nWidth, aHistory, oCfg, cPrimary)
    Local nStart := Seconds()
    Local nInner := nWidth - 2
    Local aResult, aFallback, cResponse, cTitle, cModelLabel, cColor, cAgentLog

    If cPrimary == "agnes"
        aResult := AgnesCoreCall(cInput, oCfg, cEsc, nWidth)
        If aResult[1] .Or. aResult[3] == "NOTCONFIGURED"
            cResponse := AgnesFormatResult(cEsc, aResult, nInner)
            cTitle := "AGENT:AGNES" ; cModelLabel := "agnes-2.5-flash" ; cColor := "1;33" ; cAgentLog := "agnes"
        Else
            aFallback := OllamaCoreCall(cInput, cModel, oCfg)
            If aFallback[1]
                cResponse := BoxLineAuto(cEsc, cEsc + "[2m[COUPLE] Agnes indisponivel — respondido por Ornith" + cEsc + "[0m", nInner, "1;36") + Chr(10) + FormatMarkdownForBox(cEsc, aFallback[2], nInner, "1;36")
                cTitle := "AGENT:OLLAMA" ; cModelLabel := cModel ; cColor := "1;36" ; cAgentLog := "ollama(couple)"
            Else
                cResponse := AgnesFormatResult(cEsc, aResult, nInner)
                cTitle := "AGENT:AGNES" ; cModelLabel := "agnes-2.5-flash" ; cColor := "1;33" ; cAgentLog := "agnes"
            EndIf
        EndIf
    Else
        aResult := OllamaCoreCall(cInput, cModel, oCfg)
        If aResult[1]
            cResponse := FormatMarkdownForBox(cEsc, aResult[2], nInner, "1;36")
            cTitle := "AGENT:OLLAMA" ; cModelLabel := cModel ; cColor := "1;36" ; cAgentLog := "ollama"
        Else
            aFallback := AgnesCoreCall(cInput, oCfg, cEsc, nWidth)
            If aFallback[1]
                cResponse := BoxLineAuto(cEsc, cEsc + "[2m[COUPLE] Ornith indisponivel — respondido por Agnes" + cEsc + "[0m", nInner, "1;33") + Chr(10) + FormatMarkdownForBox(cEsc, aFallback[2], nInner, "1;33")
                cTitle := "AGENT:AGNES" ; cModelLabel := "agnes-2.5-flash" ; cColor := "1;33" ; cAgentLog := "agnes(couple)"
            Else
                cResponse := OllamaFormatResult(cEsc, aResult, nInner, oCfg)
                cTitle := "AGENT:OLLAMA" ; cModelLabel := cModel ; cColor := "1;36" ; cAgentLog := "ollama"
            EndIf
        EndIf
    EndIf

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, cColor))
    ConOut(BoxAgentTitle(cEsc, cTitle, cModelLabel, nInner, cColor))
    ConOut(BoxDiv(cEsc, nInner, cColor))
    ConOut(cResponse)
    ConOut(BoxBottom(cEsc, nInner, cColor))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s response time" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {cAgentLog, cInput, Seconds() - nStart})
Return Nil

/*/{Protheus.doc} FilterFastModels
    Remove da lista oferecida ao DECIDE da Agnes os modelos Ollama pesados
    (>3GB, cold-load lento demais para dispatch interativo no hardware
    atual) e os modelos que nao sao de chat de proposito geral (embed,
    vision, speech, guardian). Se a consulta ao Ollama falhar ou o modelo
    nao aparecer em /api/tags, ele e mantido na lista (fail-open — nunca
    excluir por falta de dado).
@type function
/*/

/*/{Protheus.doc} OrchestratorOllamaJob
    Funcao-alvo de FWJOBSTART: roda isolada num VM proprio (sem acesso a
    variaveis do VM principal), faz a chamada HTTP ao Ollama local e
    retorna a string da resposta. Sem UI (ConOut/Box) aqui — quem exibe
    e RunOrchestratorAgent, depois de FWJOBPOLL trazer o resultado.
    Retorna um marcador "[ERR] ..." com detalhe do HTTP status/erro em
    qualquer falha (status != 200, parse falho, sem conteudo), para que
    RunOrchestratorAgent consiga exibir uma mensagem especifica em vez de
    um generico "nao respondeu".
@type function
/*/
Static Function OrchestratorOllamaJob(cModel, cPrompt)
    Local nStatus
    Local cBody, oJ, oChoice
    Local cContent := ""

    cBody := '{"model":"' + cModel + '","messages":[{"role":"user","content":"' + JsonEscape(cPrompt) + '"}],"stream":false,"max_tokens":500}'
    FWHTTPTIMEOUT(90)
    nStatus := FWHTTPPOST("http://127.0.0.1:11434/v1/chat/completions", cBody, "application/json")

    If nStatus == 200
        cBody := FWHTTPBODY()
        oJ := JsonObject():New()
        If ValType(oJ:FromJson(cBody)) != "C"
            oChoice := oJ["choices"][1]
            If ValType(oChoice) $ "JO"
                cContent := AllTrim(oChoice["message"]["content"])
                If Empty(cContent)
                    cContent := AllTrim(oChoice["message"]["reasoning"])
                EndIf
            EndIf
        EndIf
    EndIf

    If Empty(cContent)
        Return "[ERR] HTTP " + AllTrim(Str(nStatus)) + " - " + Left(FWHTTPERROR(), 40)
    EndIf
Return cContent

/*/{Protheus.doc} RunOrchestratorAgent
    Agente orchestrator: Agnes decide qual modelo Ollama local responder
    (DECIDE), despacha essa chamada numa goroutine assincrona via
    FWJOBSTART (DESPACHA), anima um spinner enquanto FWJOBPOLL nao traz
    resultado (ESPERA), e manda a resposta local de volta pra Agnes
    revisar antes de exibir (REFINA). Se a Agnes estiver lenta/fora do
    ar no passo DECIDE, cai pro modelo atualmente selecionado (cModel)
    sem abortar — nesse caso pula o REFINA e mostra a resposta local
    crua (a propria Agnes ja falhou, nao adianta chama-la de novo).
@type function
/*/

/*/{Protheus.doc} RunOrchestratorAgent
    Agente orchestrator: Agnes decide qual modelo Ollama local responder
    (DECIDE), despacha essa chamada numa goroutine assincrona via
    FWJOBSTART (DESPACHA), anima um spinner enquanto FWJOBPOLL nao traz
    resultado (ESPERA), e manda a resposta local de volta pra Agnes
    revisar antes de exibir (REFINA). Se a Agnes estiver lenta/fora do
    ar no passo DECIDE, cai pro modelo atualmente selecionado (cModel)
    sem abortar — nesse caso pula o REFINA e mostra a resposta local
    crua (a propria Agnes ja falhou, nao adianta chama-la de novo).
@type function
/*/
Static Function RunOrchestratorAgent(cEsc, cPrompt, aModels, cModel, nWidth, aHistory, oCfg)
    Local nInner := nWidth - 2
    Local cApiKey := GetEnv("AGNES_API_KEY", "")
    Local nStart := Seconds()
    Local cResponse
    Local cModeloEscolhido
    Local cJobId
    Local uLocalResult
    Local cLocalAnswer
    Local nStatus
    Local cBody, oJ, oChoice
    Local cErr
    Local aSpin := {"|", "/", "-", "\"}
    Local nSpin := 1
    Local lFallbackLocal := .F.

    If Empty(cApiKey)
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] AGNES_API_KEY nao configurada" + cEsc + "[0m", nInner, "1;31")
        ShowOrchestratorBox(cEsc, "-", cResponse, nInner, Seconds() - nStart)
        aAdd(aHistory, {"orchestrator", cPrompt, Seconds() - nStart})
        Return Nil
    EndIf

    If Len(aModels) == 0
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] nenhum modelo local disponivel" + cEsc + "[0m", nInner, "1;31")
        ShowOrchestratorBox(cEsc, "-", cResponse, nInner, Seconds() - nStart)
        aAdd(aHistory, {"orchestrator", cPrompt, Seconds() - nStart})
        Return Nil
    EndIf

    // ---- 0) Restringe a lista oferecida a Agnes aos modelos leves/rapidos ----
    Local aFastModels := FilterFastModels(aModels)
    If Len(aFastModels) == 0
        aFastModels := aModels
    EndIf

    // ---- 1) DECIDE: Agnes escolhe o modelo local ----
    // DecideOrchestratorModel retorna "" especificamente quando a chamada
    // HTTP a Agnes falhou (status != 200). Se a chamada teve sucesso mas
    // Agnes respondeu um id que nao bate com nenhum aFastModels[i][1], a
    // funcao ja faz fallback silencioso internamente e devolve um id
    // valido (nunca "").
    cModeloEscolhido := DecideOrchestratorModel(cApiKey, aFastModels, cPrompt)
    If Empty(cModeloEscolhido)
        cErr := FWHTTPERROR()
        If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
            ConOut(cEsc + "[2m  [AGNES LENTA] timeout no DECIDE — usando " + cModel + " (fallback local, sem Agnes)" + cEsc + "[0m")
        Else
            ConOut(cEsc + "[2m  [AGNES INDISPONIVEL] " + Left(cErr, 40) + " — usando " + cModel + " (fallback local, sem Agnes)" + cEsc + "[0m")
        EndIf
        cModeloEscolhido := cModel
        lFallbackLocal := .T.
    EndIf

    // ---- 2) DESPACHA: chamada assincrona ao Ollama local ----
    cJobId := FWJOBSTART("OrchestratorOllamaJob", cModeloEscolhido, cPrompt)

    // ---- 3) ESPERA com spinner ----
    // FWJOBDONE nao consome a entrada do job (ao contrario de FWJOBPOLL, que
    // e destrutivo) — usamos ele so pra decidir quando parar de esperar, e
    // chamamos FWJOBPOLL uma unica vez no final pra pegar o valor. Isso evita
    // a colisao Nil/pendente: um job que legitimamente retornasse Nil faria
    // o polling antigo (baseado em ValType(uLocalResult) == "U") travar pra
    // sempre.
    Do While !FWJOBDONE(cJobId)
        ConOutRaw(cEsc + "[2m  aguardando " + cModeloEscolhido + "... " + aSpin[nSpin] + cEsc + "[0m" + cEsc + "[K" + Chr(13))
        nSpin++
        If nSpin > Len(aSpin)
            nSpin := 1
        EndIf
        Sleep(150)
    EndDo
    ConOutRaw(cEsc + "[K" + Chr(13))
    uLocalResult := FWJOBPOLL(cJobId)
    cLocalAnswer := uLocalResult

    If Left(cLocalAnswer, 5) == "[ERR]"
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] " + cModeloEscolhido + " " + cLocalAnswer + cEsc + "[0m", nInner, "1;31")
        ShowOrchestratorBox(cEsc, cModeloEscolhido, cResponse, nInner, Seconds() - nStart)
        aAdd(aHistory, {"orchestrator", cPrompt, Seconds() - nStart})
        Return Nil
    EndIf

    // ---- 4) REFINA: Agnes revisa a resposta local ----
    // Pulado se ja caimos no fallback local no passo 1 (a propria Agnes
    // falhou no DECIDE — chama-la de novo aqui so repetiria a falha).
    If lFallbackLocal
        cResponse := FormatMarkdownForBox(cEsc, cLocalAnswer, nInner, "1;31")
    Else
        FWHTTPHEADER("Authorization", "Bearer " + cApiKey)
        cBody := '{"model":"agnes-2.5-flash","messages":[{"role":"user","content":"' + ;
            JsonEscape("Pergunta original: " + cPrompt + Chr(10) + ;
            "Resposta do modelo local (" + cModeloEscolhido + "): " + cLocalAnswer + Chr(10) + ;
            "Revise essa resposta mantendo o mesmo idioma e conteudo, melhorando clareza e correcao. Responda apenas com a versao final.") + ;
            '"}],"stream":false,"max_tokens":500}'
        nStatus := FWHTTPPOST("https://apihub.agnes-ai.com/v1/chat/completions", cBody, "application/json")
        FWHTTPCLEARHEADERS()

        If nStatus != 200
            cResponse := FormatMarkdownForBox(cEsc, cLocalAnswer, nInner, "1;31")
            ConOut(cEsc + "[2m  [AGNES REFINE FALHOU - exibindo resposta local]" + cEsc + "[0m")
        Else
            cBody := FWHTTPBODY()
            oJ := JsonObject():New()
            If ValType(oJ:FromJson(cBody)) != "C"
                oChoice := oJ["choices"][1]
                If ValType(oChoice) $ "JO"
                    Local cRefine := AllTrim(oChoice["message"]["content"])
                    If Empty(cRefine)
                        cRefine := AllTrim(oChoice["message"]["reasoning_content"])
                    EndIf
                    If !Empty(cRefine)
                        cResponse := FormatMarkdownForBox(cEsc, cRefine, nInner, "1;31")
                    Else
                        cResponse := FormatMarkdownForBox(cEsc, cLocalAnswer, nInner, "1;31")
                        ConOut(cEsc + "[2m  [AGNES SEM CONTEUDO - exibindo resposta local]" + cEsc + "[0m")
                    EndIf
                Else
                    cResponse := FormatMarkdownForBox(cEsc, cLocalAnswer, nInner, "1;31")
                    ConOut(cEsc + "[2m  [AGNES SEM CONTEUDO - exibindo resposta local]" + cEsc + "[0m")
                EndIf
            Else
                cResponse := FormatMarkdownForBox(cEsc, cLocalAnswer, nInner, "1;31")
                ConOut(cEsc + "[2m  [AGNES PARSE ERR - exibindo resposta local]" + cEsc + "[0m")
            EndIf
        EndIf
    EndIf

    ShowOrchestratorBox(cEsc, cModeloEscolhido, cResponse, nInner, Seconds() - nStart)
    aAdd(aHistory, {"orchestrator", cPrompt, Seconds() - nStart})
Return Nil

/*/{Protheus.doc} DecideOrchestratorModel
    Chama Agnes pedindo APENAS o id do modelo Ollama local mais adequado
    pra pergunta. Retorna "" especificamente quando a chamada HTTP falhou
    (status != 200) — sinal para o chamador abortar (RunOrchestratorAgent
    le FWHTTPERROR() logo em seguida, ainda valido pois nenhuma outra
    chamada HTTP acontece entre esta funcao e a leitura do erro).
    Se a chamada teve sucesso mas a resposta nao bate com nenhum
    aModels[i][1] conhecido (texto livre, modelo inventado), cai no
    fallback silencioso aModels[1][1] — este caso NUNCA retorna "".
@type function
/*/

/*/{Protheus.doc} DecideOrchestratorModel
    Chama Agnes pedindo APENAS o id do modelo Ollama local mais adequado
    pra pergunta. Retorna "" especificamente quando a chamada HTTP falhou
    (status != 200) — sinal para o chamador abortar (RunOrchestratorAgent
    le FWHTTPERROR() logo em seguida, ainda valido pois nenhuma outra
    chamada HTTP acontece entre esta funcao e a leitura do erro).
    Se a chamada teve sucesso mas a resposta nao bate com nenhum
    aModels[i][1] conhecido (texto livre, modelo inventado), cai no
    fallback silencioso aModels[1][1] — este caso NUNCA retorna "".
@type function
/*/
Static Function DecideOrchestratorModel(cApiKey, aModels, cPrompt)
    Local cModelsList := ""
    Local i
    Local cBody, oJ, oChoice, cEscolhido
    Local nStatus

    For i := 1 To Len(aModels)
        If i > 1
            cModelsList += ", "
        EndIf
        cModelsList += aModels[i][1]
    Next i

    FWHTTPHEADER("Authorization", "Bearer " + cApiKey)
    cBody := '{"model":"agnes-2.5-flash","messages":[{"role":"user","content":"' + ;
        JsonEscape("Voce e um roteador. Escolha o modelo mais adequado da lista abaixo para responder a pergunta do usuario. Responda APENAS com o id exato do modelo, sem explicacoes." + Chr(10) + ;
        "Modelos disponiveis: " + cModelsList + Chr(10) + ;
        "Pergunta: " + cPrompt) + ;
        '"}],"stream":false,"max_tokens":50}'
    nStatus := FWHTTPPOST("https://apihub.agnes-ai.com/v1/chat/completions", cBody, "application/json")
    FWHTTPCLEARHEADERS()

    If nStatus != 200
        Return ""
    EndIf

    oJ := JsonObject():New()
    If ValType(oJ:FromJson(FWHTTPBODY())) != "C"
        oChoice := oJ["choices"][1]
        If ValType(oChoice) $ "JO"
            cEscolhido := AllTrim(oChoice["message"]["content"])
            For i := 1 To Len(aModels)
                If Lower(aModels[i][1]) == Lower(cEscolhido) .Or. Lower(aModels[i][1]) $ Lower(cEscolhido)
                    Return aModels[i][1]
                EndIf
            Next i
        EndIf
    EndIf

Return aModels[1][1]

/*/{Protheus.doc} ShowOrchestratorBox
    Caixa de exibicao padrao do agente orchestrator (mesmo padrao visual
    dos outros agentes), mostrando qual modelo local foi escolhido no
    subtitulo.
@type function
/*/

/*/{Protheus.doc} ShowOrchestratorBox
    Caixa de exibicao padrao do agente orchestrator (mesmo padrao visual
    dos outros agentes), mostrando qual modelo local foi escolhido no
    subtitulo.
@type function
/*/
Static Function ShowOrchestratorBox(cEsc, cModeloEscolhido, cResponse, nInner, nElapsed)
    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;31"))
    ConOut(BoxAgentTitle(cEsc, "AGENT:ORCHESTRATOR", cModeloEscolhido, nInner, "1;31"))
    ConOut(BoxDiv(cEsc, nInner, "1;31"))
    ConOut(cResponse)
    ConOut(BoxBottom(cEsc, nInner, "1;31"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(nElapsed, 10, 1)) + "s response time" + cEsc + "[0m")
    ConOut("")
Return Nil

/*/{Protheus.doc} BoxAgentTitle
    Linha de titulo das caixas de resposta de agente: " AGENT:X  subtitulo".
@type function
/*/

/*/{Protheus.doc} BoxAgentTitle
    Linha de titulo das caixas de resposta de agente: " AGENT:X  subtitulo".
@type function
/*/
Static Function BoxAgentTitle(cEsc, cLabel, cSub, nInner, cColor)
    Local cPlain   := " " + cLabel + " " + cSub
    Local cContent := " " + cEsc + "[1;33m" + cLabel + cEsc + "[0m" + " " + cEsc + "[2m" + cSub + cEsc + "[0m"
Return BoxLine(cEsc, cContent, Len(cPlain), nInner, cColor)

/*/{Protheus.doc} FormatMarkdownForBox
    Formata Markdown (respostas de LLM) em linhas com borda │...│,
    tratando cada elemento pelo seu tipo em vez de derramar tudo como
    texto corrido:
      - blocos ```codigo``` — sem wordwrap, sem negrito/inline-code,
        cor propria, separador dim onde estavam as cercas
      - #/##/### cabecalho — negrito, sem marcador
      - -/* item / N. item — marcador preservado + indentacao pendurada
        (linhas de continuacao alinham sob o texto, nao sob o marcador)
      - linha em branco — paragrafo (BoxLine vazia)
      - paragrafo comum — marcadores de negrito e codigo inline viram
        ANSI, depois WordWrapAnsi (ANSI-aware, preserva alinhamento)
@type function
/*/

/*/{Protheus.doc} FormatMarkdownForBox
    Formata Markdown (respostas de LLM) em linhas com borda │...│,
    tratando cada elemento pelo seu tipo em vez de derramar tudo como
    texto corrido:
      - blocos ```codigo``` — sem wordwrap, sem negrito/inline-code,
        cor propria, separador dim onde estavam as cercas
      - #/##/### cabecalho — negrito, sem marcador
      - -/* item / N. item — marcador preservado + indentacao pendurada
        (linhas de continuacao alinham sob o texto, nao sob o marcador)
      - linha em branco — paragrafo (BoxLine vazia)
      - paragrafo comum — marcadores de negrito e codigo inline viram
        ANSI, depois WordWrapAnsi (ANSI-aware, preserva alinhamento)
@type function
/*/
Static Function FormatMarkdownForBox(cEsc, cText, nInner, cColor)
    Local aSrc := SplitLines(cText)
    Local cResult := ""
    Local nMaxLen := Max(1, nInner - 2)
    Local lInCode := .F.
    Local cLine, cTrim, cRest, cMarker, cAnsi
    Local aWrapped
    Local i, j, nDigits, nHang

    For i := 1 To Len(aSrc)
        cLine := aSrc[i]
        cTrim := AllTrim(cLine)

        If Left(cTrim, 3) == "```"
            lInCode := !lInCode
            cResult += BoxLineAuto(cEsc, cEsc + "[2m" + Replicate("─", Min(nMaxLen, 16)) + cEsc + "[0m", nInner, cColor) + Chr(10)
            Loop
        EndIf

        If lInCode
            If Utf8Len(cLine) > nMaxLen
                cLine := Left(cLine, nMaxLen)  // ponytail: corte bruto se a linha de codigo nao couber; sem hifenizacao
            EndIf
            cResult += BoxLineAuto(cEsc, " " + cEsc + "[0;33m" + cLine + cEsc + "[0m", nInner, cColor) + Chr(10)
            Loop
        EndIf

        If Empty(cTrim)
            cResult += BoxLine(cEsc, "", 0, nInner, cColor) + Chr(10)
            Loop
        EndIf

        If Left(cTrim, 1) == "#"
            j := 1
            While SubStr(cTrim, j, 1) == "#"
                j++
            End
            cRest := AllTrim(SubStr(cTrim, j))
            aWrapped := WordWrapAnsi(cEsc, cEsc + "[1m" + cRest + cEsc + "[22m", nMaxLen)
            For j := 1 To Len(aWrapped)
                cResult += BoxLineAuto(cEsc, " " + aWrapped[j], nInner, cColor) + Chr(10)
            Next j
            Loop
        EndIf

        cMarker := ""
        If Left(cTrim, 2) == "- " .Or. Left(cTrim, 2) == "* "
            cMarker := "• "
            cRest   := SubStr(cTrim, 3)
        Else
            nDigits := 0
            j := 1
            While SubStr(cTrim, j, 1) $ "0123456789"
                nDigits++
                j++
            End
            If nDigits > 0 .And. SubStr(cTrim, j, 2) == ". "
                cMarker := Left(cTrim, j + 1) + " "
                cRest   := SubStr(cTrim, j + 2)
            EndIf
        EndIf

        If !Empty(cMarker)
            nHang := Utf8Len(cMarker)
            cAnsi := MdInlineToAnsi(cEsc, cRest)
            aWrapped := WordWrapAnsi(cEsc, cAnsi, Max(1, nMaxLen - nHang))
            For j := 1 To Len(aWrapped)
                If j == 1
                    cResult += BoxLineAuto(cEsc, " " + cEsc + "[1m" + cMarker + cEsc + "[22m" + aWrapped[j], nInner, cColor) + Chr(10)
                Else
                    cResult += BoxLineAuto(cEsc, " " + Replicate(" ", nHang) + aWrapped[j], nInner, cColor) + Chr(10)
                EndIf
            Next j
            Loop
        EndIf

        cAnsi := MdInlineToAnsi(cEsc, cTrim)
        aWrapped := WordWrapAnsi(cEsc, cAnsi, nMaxLen)
        For j := 1 To Len(aWrapped)
            cResult += BoxLineAuto(cEsc, " " + aWrapped[j], nInner, cColor) + Chr(10)
        Next j
    Next i

Return cResult

/*/{Protheus.doc} RunMem0Agent
@type function
/*/
