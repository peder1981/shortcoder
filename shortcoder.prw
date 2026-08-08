#include "protheus.ch"


/*/{Protheus.doc} SplitDotPath
     Divide um caminho dot-notation (ex: "agents.ernesto.timeout") em array
     de partes. Alternativa manual a StrTokArray, que nao existe nesta runtime.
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

    // Se arquivo existe e e valido, retorna o parsed JSON
    If !Empty(cJson) .And. oCfg:FromJson(cJson)
        Return oCfg
    EndIf

    // Write-once: criar arquivo padrao se nao existir
    Local cDefault := '{"defaults":{"model":"lfm25-1b-uncensored:latest","agent":"ollama","mem0_user":"default"},"agents":{"ollama":{"enabled":true,"url":"http://127.0.0.1:11434/v1/chat/completions","timeout":30,"max_tokens":500},"mem0":{"enabled":true,"base_url":"http://127.0.0.1:9081","timeout":30},"ernesto":{"enabled":true,"url":"http://127.0.0.1:9081/v1/chat/completions","timeout":90,"max_tokens":500},"agnes":{"enabled":true,"url":"https://apihub.agnes-ai.com/v1/chat/completions","timeout":30,"max_tokens":500,"api_key_env":"AGNES_API_KEY"},"orchestrator":{"enabled":true,"agnes_url":"https://apihub.agnes-ai.com/v1/chat/completions","ollama_url":"http://127.0.0.1:11434/v1/chat/completions","timeout":30,"max_tokens":500,"max_model_size_mb":3072}},"routing":{"ernesto_keywords":["campo","tabela","sx2","sx3","six","formulario","rotina","como funciona","onde esta","o que e","query","sql","trigger","indice","protheus","advpl","tlpp","totvs","mata","finan","se1","sa1","sb1","sc1","sd1","sf1","sg1","sh1","d_e_l_e_t_","xfilial","fwexecstatement","tcquery","dbquery","entrada","rotina m","user function","usf_","paramixb"],"mem0_keywords":["/mem0","memoria","lembrar","store"]},"theme":{"colors":{"primary":"1;33","secondary":"1;36","agent_ollama":"1;36","agent_mem0":"1;32","agent_ernesto":"1;35","agent_agnes":"1;33","agent_orchestrator":"1;31"},"border_style":"box","banner_style":"ascii"},"features":{"history_max_entries":100,"mem0_enabled":true,"streaming_enabled":false}}'
    If Empty(MemoRead(cPath))
        MemoWrite(cPath, cDefault)
    EndIf
    oCfg:FromJson(cDefault)

Return oCfg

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

    If ValType(oCfg) != "O" .Or. Empty(cPath)
        Return cDefault
    EndIf

    aParts := SplitDotPath(cPath)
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

/*/{Protheus.doc} ConfigSet
     Define valor via dot-notation path no config object.
     Retorna .T. se sucesso, .F. se path invalido.
@type function
/*/
Static Function ConfigSet(oCfg, cPath, cValue)
    Local aParts, cPart, oCurrent, i, nLast
    Local lIsArray := (ValType(cValue) == "A")

    If ValType(oCfg) != "O" .Or. Empty(cPath)
        Return .F.
    EndIf

    aParts := SplitDotPath(cPath)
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

    oCurrent[cPart] := cValue

Return .T.

/*/{Protheus.doc} BuildConfigJson
     Serializa recursivamente um JsonObject (ou array) em string JSON valida.
     Contorna o bug de ToJson() que retorna "Object:JsonObject" para objetos
     aninhados e arrays como "{a, b}" nesta runtime X-Polio.
@type function
/*/
Static Function BuildConfigJson(oObj)
    Local cResult := ""
    Local cType := ValType(oObj)

    If cType == "O"
        cResult := BuildConfigJsonObj(oObj)
    ElseIf cType == "A"
        cResult := BuildConfigJsonArr(oObj)
    ElseIf cType == "C"
        cResult := '"' + JsonEscape(oObj) + '"'
    ElseIf cType == "N"
        cResult := AllTrim(Str(oObj))
    ElseIf cType == "L"
        If oObj
            cResult := "true"
        Else
            cResult := "false"
        EndIf
    ElseIf cType == "U" .Or. IsNil(oObj)
        cResult := "null"
    EndIf

Return cResult

/*/{Protheus.doc} BuildConfigJsonObj
     Serializa um JsonObject para JSON.
     Usa ToJson() para objetos planos. Para objetos complexos,
     monta manualmente usando referencias diretas (evita o bug
     de GetNames() que corrompe o JsonObject nesta runtime).
@type function
/*/
Static Function BuildConfigJsonObj(oObj)
    Local cToJson := oObj:ToJson()
    // ToJson() funciona para objetos planos. Quebra para aninhados.
    If "Object:JsonObject" $ cToJson .Or. "{1, 2}" $ cToJson
        // Objeto complexo: montar manualmente com referencias diretas.
        Local cResult := "{"
        Local lFirst := .T.
        Local cDefaultsJson, cAgentsJson, cRoutingJson, cThemeJson, cFeaturesJson
        Local cInner, cKey, cVal, cVType, lNil, i

        // Verificar se e o objeto top-level da config do shortcoder
        cVal := oObj["defaults"]
        cVType := ValType(cVal)
        lNil := IsNil(cVal)
        If cVType != "U" .And. !lNil .And. ;
           !Empty(oObj["agents"]) .And. !Empty(oObj["routing"]) .And. ;
           !Empty(oObj["theme"]) .And. !Empty(oObj["features"])
            // Objeto top-level: usar assembly manual
            cDefaultsJson := oObj["defaults"]:ToJson()
            cFeaturesJson := oObj["features"]:ToJson()

            // Agents: cada agente e um objeto plano
            cAgentsJson := "{"
            cInner := oObj["agents"]["ollama"]:ToJson()
            If !Empty(cInner)
                cAgentsJson += '"ollama":' + cInner
                lFirst := .T.
            EndIf
            cInner := oObj["agents"]["mem0"]:ToJson()
            If !Empty(cInner)
                If lFirst
                    cAgentsJson += ","
                EndIf
                cAgentsJson += '"mem0":' + cInner
                lFirst := .F.
            EndIf
            cInner := oObj["agents"]["ernesto"]:ToJson()
            If !Empty(cInner)
                If !lFirst
                    cAgentsJson += ","
                EndIf
                cAgentsJson += '"ernesto":' + cInner
                lFirst := .F.
            EndIf
            cInner := oObj["agents"]["agnes"]:ToJson()
            If !Empty(cInner)
                If !lFirst
                    cAgentsJson += ","
                EndIf
                cAgentsJson += '"agnes":' + cInner
                lFirst := .F.
            EndIf
            cInner := oObj["agents"]["orchestrator"]:ToJson()
            If !Empty(cInner)
                If !lFirst
                    cAgentsJson += ","
                EndIf
                cAgentsJson += '"orchestrator":' + cInner
            EndIf
            cAgentsJson += "}"

            // Routing: arrays
            cRoutingJson := "{"
            cInner := BuildConfigJsonArr(oObj["routing"]["ernesto_keywords"])
            cRoutingJson += '"ernesto_keywords":' + cInner
            cRoutingJson += ',"mem0_keywords":' + BuildConfigJsonArr(oObj["routing"]["mem0_keywords"])
            cRoutingJson += "}"

            // Theme: colors e objeto plano, border_style/banner_style sao strings
            cThemeJson := "{"
            cInner := oObj["theme"]["colors"]:ToJson()
            If !Empty(cInner)
                cThemeJson += '"colors":' + cInner
            EndIf
            cThemeJson += ',"border_style":"' + oObj["theme"]["border_style"] + '","banner_style":"' + oObj["theme"]["banner_style"] + '"}'

            cResult += '"defaults":' + cDefaultsJson
            cResult += ',"agents":' + cAgentsJson
            cResult += ',"routing":' + cRoutingJson
            cResult += ',"theme":' + cThemeJson
            cResult += ',"features":' + cFeaturesJson
            cResult += "}"
            Return cResult
        EndIf

        // Objeto intermediario: iterar sobre chaves via GetNames().
        Local aIntKeys := oObj:GetNames()
        For i := 1 To Len(aIntKeys)
            cKey := aIntKeys[i]
            cVal := oObj[cKey]
            cVType := ValType(cVal)
            lNil := IsNil(cVal)
            If cVType != "U" .And. !lNil
                cInner := BuildConfigJson(cVal)
                If !lFirst
                    cResult += ","
                EndIf
                cResult += '"' + JsonEscape(cKey) + '":' + cInner
                lFirst := .F.
            EndIf
        Next i
        cResult += "}"
        Return cResult
    EndIf
Return cToJson

/*/{Protheus.doc} BuildConfigJsonArr
     Serializa um array X-Polio para JSON.
@type function
/*/
Static Function BuildConfigJsonArr(aArr)
    Local cResult := "["
    Local lFirst := .T.
    Local i, cItem
    For i := 1 To Len(aArr)
        cItem := BuildConfigJson(aArr[i])
        If !lFirst
            cResult += ","
        EndIf
        cResult += cItem
        lFirst := .F.
    Next i
    cResult += "]"
Return cResult

/*/{Protheus.doc} SaveConfig
      Salva objeto de config no disco. Retorna .T. se sucesso.
@type function
/*/
Static Function SaveConfig(oCfg, cPath)
    Local cJson
    If ValType(oCfg) != "O" .Or. Empty(cPath)
        Return .F.
    EndIf
    cJson := BuildConfigJson(oCfg)
    If Empty(cJson)
        Return .F.
    EndIf
    MemoWrite(cPath, cJson)
Return .T.

/*/{Protheus.doc} CfgValToStr
    Converte valor de config para string de exibicao.
    Numericos usam Str(), logicos usam true/false, outros usam AllTrim.
@type function
/*/
Static Function CfgValToStr(xVal)
    Local cResult
    If ValType(xVal) == "N"
        cResult := AllTrim(Str(xVal))
    ElseIf ValType(xVal) == "L"
        If xVal
            cResult := "true"
        Else
            cResult := "false"
        EndIf
    Else
        cResult := AllTrim(xVal)
    EndIf
Return cResult

/*/{Protheus.doc} Main
    shortcoder — TUI estilo BBS classico com estetica retrô.
    Interface 100% legivel com caixas delimitadas e texto quebrado corretamente.
    ORQUESTRACAO ENTRE AGENTES:
      - Detecta dominio da pergunta ( Mem0, geral)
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
            ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
            ConOut(cEsc + "[2m  [RELOAD] Config reloaded from " + cConfigPath + cEsc + "[0m")
            Loop
        ElseIf Lower(Left(cInput, 7)) == "/config"
            RunConfigCmd(cEsc, oCfg, cConfigPath, cInput, nWidth, @aHistory)
            Loop
        Else
            ShowUserMessage(cEsc, cInput, nWidth)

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

/*/{Protheus.doc} NewSessionId
@type function
/*/
Static Function NewSessionId()
Return "user-" + DToS(Date()) + "-" + StrTran(Str(Seconds(), 12, 3), ".", "")

/*/{Protheus.doc} LoadModels
@type function
/*/
Static Function LoadModels(cPath, aModels, cDefModel)
    Local cJson := MemoRead(cPath)
    Local oRoot := JsonObject():New()
    Local aProvNames, cProv, oProv, aProvModels, oModel
    Local i, j, nIdx, cId, lFound

    If Empty(cJson) .Or. !oRoot:FromJson(cJson)
        Return Nil
    EndIf

    If ValType(oRoot["default"]) == "C" .And. !Empty(oRoot["default"])
        cDefModel := oRoot["default"]
        nIdx := At("/", cDefModel)
        If nIdx > 0
            cDefModel := SubStr(cDefModel, nIdx + 1)
        EndIf
    EndIf

    If ValType(oRoot["providers"]) != "O"
        Return Nil
    EndIf

    aProvNames := oRoot["providers"]:GetNames()
    For i := 1 To Len(aProvNames)
        cProv := aProvNames[i]
        oProv := oRoot["providers"][cProv]
        If ValType(oProv["models"]) != "A"
            Loop
        EndIf
        aProvModels := oProv["models"]
        For j := 1 To Len(aProvModels)
            oModel := aProvModels[j]
            If ValType(oModel["id"]) == "C"
                cId := oModel["id"]
                lFound := .F.
                For nIdx := 1 To Len(aModels)
                    If aModels[nIdx][1] == cId
                        lFound := .T.
                        Exit
                    EndIf
                Next nIdx
                If !lFound
                    If ValType(oModel["name"]) == "C"
                        aAdd(aModels, {cId, oModel["name"]})
                    Else
                        aAdd(aModels, {cId, cId})
                    EndIf
                EndIf
            EndIf
        Next j
    Next i

    ASort(aModels, , , {|x, y| x[1] < y[1]})
Return Nil

/*/{Protheus.doc} StripANSI
    Remove sequencias ANSI de uma string e devolve o texto puro
@type function
/*/
Static Function StripANSI(cEsc, cText)
    Local cResult := ""
    Local nLen := Len(cText)
    Local i := 1
    Local nRel

    While i <= nLen
        If SubStr(cText, i, 1) == cEsc .And. SubStr(cText, i + 1, 1) == "["
            // Sequencia so tem digitos/';' antes do 'm' terminador, entao o
            // primeiro 'm' a partir DAQUI (nao da string toda) e sempre o dela.
            // Bug anterior buscava o 'm' na string toda ja processada e podia
            // cortar em um 'm' de texto plano (ex.: "Memory"), quebrando a conta.
            nRel := At("m", SubStr(cText, i))
            If nRel > 0
                i := i + nRel
            Else
                i := i + 2
            EndIf
        Else
            cResult := cResult + SubStr(cText, i, 1)
            i++
        EndIf
    End

Return cResult

/*/{Protheus.doc} Utf8Len
    Numero de colunas visiveis de uma string UTF-8. Len()/SubStr() nesta
    runtime operam sobre bytes (confirmado no fonte do compilador), entao
    qualquer acento (á, ç, ã...) inflava a contagem e furava o padding das
    caixas. Conta 1 por sequencia UTF-8 (byte que nao e continuation byte
    10xxxxxx), o que cobre letras latinas acentuadas.
    ponytail: emoji/CJK largos contam como 1 coluna aqui (ceiling); tratar
    largura dupla se a UI passar a exibir esse tipo de conteudo.
@type function
/*/
Static Function Utf8Len(cText)
    Local nBytes := Len(cText)
    Local nChars := 0
    Local i := 1
    Local nByte

    While i <= nBytes
        nByte := Asc(SubStr(cText, i, 1))
        If nByte >= 240
            i += 4
        ElseIf nByte >= 224
            i += 3
        ElseIf nByte >= 192
            i += 2
        Else
            i += 1
        EndIf
        nChars++
    End
Return nChars

/*/{Protheus.doc} SplitLines
    Quebra texto em array de linhas por Chr(10) (StrTokArray nao existe
    nesta runtime). Preserva linhas vazias (paragrafos/listas dependem
    delas para saber onde um bloco termina).
@type function
/*/
Static Function SplitLines(cText)
    Local aLines := {}
    Local cLine  := ""
    Local nLen, i, cChar

    cText := StrTran(cText, Chr(13), "")
    nLen  := Len(cText)

    For i := 1 To nLen
        cChar := SubStr(cText, i, 1)
        If cChar == Chr(10)
            aAdd(aLines, cLine)
            cLine := ""
        Else
            cLine := cLine + cChar
        EndIf
    Next i
    aAdd(aLines, cLine)
Return aLines

/*/{Protheus.doc} MdInlineToAnsi
    Converte marcadores inline de Markdown (**negrito**, `codigo`) em
    codigos ANSI SGR (negrito 1/22, sublinhado 4/24 para inline-code —
    eixos independentes, nunca reaproveita a cor base, entao nao ha
    risco de "vazar" a cor da caixa). Assume marcadores balanceados
    dentro da MESMA linha logica (paragrafo antes do wrap); e assim que
    o JSON de resposta do LLM chega, normalmente sem \n no meio de um
    span de negrito.
@type function
/*/
Static Function MdInlineToAnsi(cEsc, cText)
    Local cResult := ""
    Local nLen := Len(cText)
    Local i := 1
    Local lBold := .F.
    Local lCode := .F.
    Local cChar, cNext

    While i <= nLen
        cChar := SubStr(cText, i, 1)
        cNext := SubStr(cText, i + 1, 1)
        If cChar == "*" .And. cNext == "*"
            If lBold
                cResult += cEsc + "[22m"
            Else
                cResult += cEsc + "[1m"
            EndIf
            lBold := !lBold
            i += 2
        ElseIf cChar == "`"
            If lCode
                cResult += cEsc + "[24m"
            Else
                cResult += cEsc + "[4m"
            EndIf
            lCode := !lCode
            i++
        Else
            cResult += cChar
            i++
        EndIf
    End
Return cResult

/*/{Protheus.doc} WordWrapAnsi
    WordWrap ANSI-aware: trata sequencias ESC[...m como largura zero
    (nunca conta pro limite, nunca quebra no meio de uma), mede palavras
    por Utf8Len(StripANSI(...)) — mesma dupla ja usada em BoxLineAuto,
    entao o alinhamento de borda continua garantido mesmo com negrito/
    sublinhado inline. Ao quebrar de linha visual NO MEIO de um span de
    negrito/inline-code, reabre o(s) estilo(s) ativo(s) no inicio da
    proxima linha — a caixa (BoxLine) sempre emite um reset antes do
    conteudo, entao o estado visual se perderia sem isso.
@type function
/*/
Static Function WordWrapAnsi(cEsc, cAnsiText, nMaxLen)
    Local aLines := {}
    Local aWords := {}
    Local aCarry := {}
    Local cWord := ""
    Local cLine := ""
    Local cActiveBold := ""
    Local cActiveULine := ""
    Local cChar, cSeq
    Local nLen, i, nRel, nCandLen

    nLen := Len(cAnsiText)
    i := 1
    While i <= nLen
        cChar := SubStr(cAnsiText, i, 1)
        If cChar == cEsc .And. SubStr(cAnsiText, i + 1, 1) == "["
            nRel := At("m", SubStr(cAnsiText, i))
            If nRel > 0
                cSeq  := SubStr(cAnsiText, i, nRel)
                cWord += cSeq
                If cSeq == cEsc + "[1m"
                    cActiveBold := cSeq
                ElseIf cSeq == cEsc + "[22m"
                    cActiveBold := ""
                ElseIf cSeq == cEsc + "[4m"
                    cActiveULine := cSeq
                ElseIf cSeq == cEsc + "[24m"
                    cActiveULine := ""
                EndIf
                i += nRel
            Else
                cWord += cChar
                i++
            EndIf
        ElseIf cChar == " "
            If !Empty(cWord)
                aAdd(aWords, cWord)
                aAdd(aCarry, cActiveBold + cActiveULine)
                cWord := ""
            EndIf
            i++
        Else
            cWord += cChar
            i++
        EndIf
    End
    If !Empty(cWord)
        aAdd(aWords, cWord)
        aAdd(aCarry, cActiveBold + cActiveULine)
    EndIf

    For i := 1 To Len(aWords)
        cWord := aWords[i]

        If Empty(cLine)
            nCandLen := Utf8Len(StripANSI(cEsc, cWord))
        Else
            nCandLen := Utf8Len(StripANSI(cEsc, cLine)) + 1 + Utf8Len(StripANSI(cEsc, cWord))
        EndIf

        If nCandLen <= nMaxLen .Or. Empty(cLine)
            If !Empty(cLine)
                cLine := cLine + " "
            EndIf
            cLine := cLine + cWord
        Else
            aAdd(aLines, cLine)
            If i > 1 .And. !Empty(aCarry[i - 1])
                cLine := aCarry[i - 1] + cWord
            Else
                cLine := cWord
            EndIf
        EndIf
    Next i

    If !Empty(cLine)
        aAdd(aLines, cLine)
    EndIf

Return aLines

/*/{Protheus.doc} ShowBBSHeader
@type function
/*/
Static Function ShowBBSHeader(cEsc, nWidth)
    Local nInner   := nWidth - 2
    Local cWord    := "SHORTCODER"
    Local nLogoW   := Len(cWord) * 6 - 1
    Local nPad     := 0
    Local aLetters := {}
    Local aGlyph
    Local cRow
    Local i, r

    ConOut(cEsc + "[1;33m ╔" + Replicate("═", nInner) + "╗" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ║" + cEsc + "[0;34m" + Replicate("░", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ║" + cEsc + "[1;34m" + Replicate("▒", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")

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
        ConOut(cEsc + "[1;33m ║" + cEsc + "[1;36m" + PadCenter("SHORTCODER", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")
    EndIf

    ConOut(cEsc + "[1;33m ║" + cEsc + "[1;34m" + Replicate("▒", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ║" + cEsc + "[0;34m" + Replicate("░", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ║" + PadCenter("[AI Coding Agent v1.0]", nInner) + "║" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ╚" + Replicate("═", nInner) + "╝" + cEsc + "[0m")
Return Nil

/*/{Protheus.doc} BigFont
    Retorna a matriz 5x5 (linhas de '#'/'.') do glifo em bloco de uma letra,
    no estilo logo ANSI-art classico (TheDraw / figlet block font).
@type function
/*/
Static Function BigFont(cChar)
    Local aRows := {}

    Do Case
    Case cChar == "S"
        aRows := {"#####", "#....", "#####", "....#", "#####"}
    Case cChar == "H"
        aRows := {"#...#", "#...#", "#####", "#...#", "#...#"}
    Case cChar == "O"
        aRows := {"#####", "#...#", "#...#", "#...#", "#####"}
    Case cChar == "R"
        aRows := {"#####", "#...#", "#####", "#..#.", "#...#"}
    Case cChar == "T"
        aRows := {"#####", "..#..", "..#..", "..#..", "..#.."}
    Case cChar == "C"
        aRows := {"#####", "#....", "#....", "#....", "#####"}
    Case cChar == "D"
        aRows := {"####.", "#...#", "#...#", "#...#", "####."}
    Case cChar == "E"
        aRows := {"#####", "#....", "#####", "#....", "#####"}
    OtherWise
        aRows := {".....", ".....", ".....", ".....", "....."}
    EndCase
Return aRows

/*/{Protheus.doc} PadCenter
    Centraliza texto em espaco dado
@type function
/*/
Static Function PadCenter(cText, nWidth)
    Local nTextLen := Len(cText)
    Local nPad := nWidth - nTextLen
    Local nLeft := Int(nPad / 2)
    
    If nPad <= 0
        Return Left(cText, nWidth)
    EndIf
    
Return Replicate(" ", nLeft) + cText + Replicate(" ", nPad - nLeft)

/*/{Protheus.doc} ShowStatus
@type function
/*/
Static Function ShowStatus(cEsc, cModel, cSession, cAgent, cMemUser, nWidth)
    Local nInner := nWidth - 2
    Local cLine1 := StatusLine(cEsc, "MODEL",   cModel,        nInner, "1;33")
    Local cLine2 := StatusLine(cEsc, "SESSION", cSession,      nInner, "1;32")
    Local cLine3 := StatusLine(cEsc, "AGENT",   Upper(cAgent), nInner, "1;35")
    Local cLine4 := StatusLine(cEsc, "MEM0",    cMemUser,      nInner, "1;33")

    ConOut(cEsc + "[2;36m" + ;
        " ┌" + Replicate("─", nInner) + "┐" + Chr(10) + ;
        cLine1 + Chr(10) + ;
        cLine2 + Chr(10) + ;
        cLine3 + Chr(10) + ;
        cLine4 + Chr(10) + ;
        " └" + Replicate("─", nInner) + "┘" + cEsc + "[0m")
Return Nil

/*/{Protheus.doc} StatusLine
    Monta uma linha do painel de status com largura fixa em nInner,
    para a borda direita alinhar independente do tamanho do valor.
@type function
/*/
Static Function StatusLine(cEsc, cLabel, cValue, nInner, cColor)
    Local cHead  := " " + PadR(cLabel + ":", 9) + " ["
    Local nAvail := Max(0, nInner - Len(cHead) - 1)
    Local cVal   := Left(cValue, nAvail)
    Local nPad   := nAvail - Len(cVal)

Return " │" + cHead + cEsc + "[" + cColor + "m" + cVal + cEsc + "[36m" + "]" + Replicate(" ", nPad) + "│"

/*/{Protheus.doc} BoxTop / BoxDiv / BoxBottom
    Bordas de caixa em box-drawing Unicode (estilo ANSI art classico),
    substituindo o antigo "+---+" ASCII usado nas telas legadas.
@type function
/*/
Static Function BoxTop(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ┌" + Replicate("─", nInner) + "┐" + cEsc + "[0m"

Static Function BoxDiv(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ├" + Replicate("─", nInner) + "┤" + cEsc + "[0m"

Static Function BoxBottom(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m └" + Replicate("─", nInner) + "┘" + cEsc + "[0m"

/*/{Protheus.doc} BoxTopD / BoxDivD / BoxBottomD / BoxShadeD
    Variante de moldura dupla (╔═╗║╚═╝), a mesma usada no header do
    SHORTCODER — reservada para telas de menu/painel (Help, selecao de
    agente/modelo, historico), que ganham tambem uma faixa de shading
    (▒/░) como nas dele, em vez da caixa simples usada nas respostas
    dinamicas dos agentes.
@type function
/*/
Static Function BoxTopD(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ╔" + Replicate("═", nInner) + "╗" + cEsc + "[0m"

Static Function BoxDivD(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ╠" + Replicate("═", nInner) + "╣" + cEsc + "[0m"

Static Function BoxBottomD(cEsc, nInner, cColor)
Return cEsc + "[" + cColor + "m ╚" + Replicate("═", nInner) + "╝" + cEsc + "[0m"

Static Function BoxShadeD(cEsc, nInner, cBorderColor, cShadeColor, cChar)
Return cEsc + "[" + cBorderColor + "m ║" + cEsc + "[" + cShadeColor + "m" + Replicate(cChar, nInner) + cEsc + "[" + cBorderColor + "m║" + cEsc + "[0m"

/*/{Protheus.doc} BoxLineD
    Como BoxLine, mas com borda vertical dupla (║) para casar com
    BoxTopD/BoxBottomD.
@type function
/*/
Static Function BoxLineD(cEsc, cContent, nVisLen, nInner, cColor)
    Local nPad := Max(0, nInner - nVisLen)
Return cEsc + "[" + cColor + "m ║" + cEsc + "[0m" + cContent + Replicate(" ", nPad) + cEsc + "[" + cColor + "m║" + cEsc + "[0m"

/*/{Protheus.doc} BoxTitleD
    Titulo centralizado dentro de moldura dupla.
@type function
/*/
Static Function BoxTitleD(cEsc, cText, nInner, cBorderColor, cTextColor)
Return cEsc + "[" + cBorderColor + "m ║" + cEsc + "[" + cTextColor + "m" + PadCenter(cText, nInner) + cEsc + "[" + cBorderColor + "m║" + cEsc + "[0m"

/*/{Protheus.doc} BoxLine
    Monta uma linha de conteudo com largura fixa em nInner, calculada a
    partir do comprimento VISIVEL (nVisLen), para a borda direita alinhar
    sempre, independente de quanto texto/cor o chamador colocou dentro.
@type function
/*/
Static Function BoxLine(cEsc, cContent, nVisLen, nInner, cColor)
    Local nPad := Max(0, nInner - nVisLen)
Return cEsc + "[" + cColor + "m │" + cEsc + "[0m" + cContent + Replicate(" ", nPad) + cEsc + "[" + cColor + "m│" + cEsc + "[0m"

/*/{Protheus.doc} BoxLineAuto
    Como BoxLine, mas calcula o comprimento visivel automaticamente via
    StripANSI. Uso restrito a mensagens curtas de status/erro, cujo
    tamanho o chamador ja garante caber em nInner (nao ha truncagem segura
    de texto colorido).
@type function
/*/
Static Function BoxLineAuto(cEsc, cColoredText, nInner, cColor)
    Local nVis := Utf8Len(StripANSI(cEsc, cColoredText)) + 1
Return BoxLine(cEsc, " " + cColoredText, nVis, nInner, cColor)

Static Function BoxLineAutoD(cEsc, cColoredText, nInner, cColor)
    Local nVis := Utf8Len(StripANSI(cEsc, cColoredText)) + 1
Return BoxLineD(cEsc, " " + cColoredText, nVis, nInner, cColor)

/*/{Protheus.doc} AgentColor
    Cor associada a cada agente (mesma paleta usada em PickAgent), para
    manter a identidade visual consistente onde o nome do agente aparece.
@type function
/*/
Static Function AgentColor(cAgent, oCfg)
    Local cColor := ConfigGet(oCfg, "theme.colors.agent_" + Lower(cAgent), "1;37")
    Return cColor
End

/*/{Protheus.doc} BoxTitle
    Linha de titulo centralizada dentro da caixa.
@type function
/*/
Static Function BoxTitle(cEsc, cText, nInner, cBorderColor, cTextColor)
Return cEsc + "[" + cBorderColor + "m │" + cEsc + "[" + cTextColor + "m" + PadCenter(cText, nInner) + cEsc + "[" + cBorderColor + "m│" + cEsc + "[0m"

/*/{Protheus.doc} BoxBlank
    Linha em branco dentro da caixa (preenche com espacos ate a borda).
@type function
/*/
Static Function BoxBlank(cEsc, nInner, cColor)
Return BoxLineD(cEsc, "", 0, nInner, cColor)

/*/{Protheus.doc} BoxSection
    Linha de cabecalho de secao (texto em negrito) dentro da caixa.
@type function
/*/
Static Function BoxSection(cEsc, cText, nInner, cColor)
    Local cPlain := " " + cText
Return BoxLineD(cEsc, " " + cEsc + "[1m" + cText + cEsc + "[0m", Len(cPlain), nInner, cColor)

/*/{Protheus.doc} BoxCmdLine
    Linha "  /comando   - descricao" dentro da caixa, com o comando
    alinhado em coluna fixa (PadR) independente do tamanho da descricao.
@type function
/*/
Static Function BoxCmdLine(cEsc, cCmd, cDesc, nInner, cColor)
    Local cPlain   := "   " + PadR(cCmd, 16) + "- " + cDesc
    Local cContent := "   " + cEsc + "[1;36m" + PadR(cCmd, 16) + cEsc + "[0m" + cEsc + "[2;37m" + "- " + cDesc + cEsc + "[0m"
Return BoxLineD(cEsc, cContent, Len(cPlain), nInner, cColor)

Static Function ShowBBSHelp(cEsc, nWidth, oCfg)
    Local nInner := nWidth - 2

    ConOut("")
    ConOut(BoxTopD(cEsc, nInner, "1;33"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxTitleD(cEsc, "[ COMMAND LIST ]", nInner, "1;33", "1;36"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxDivD(cEsc, nInner, "1;33"))
    ConOut(BoxSection(cEsc, "AGENTES:", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/agent", "Switch agent (ollama/mem0/ernesto/agnes/orchestrator)", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/model", "List & select model", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/timeout <n>", "Set ernesto HTTP timeout (seconds)", nInner, "1;33"))
    ConOut(BoxBlank(cEsc, nInner, "1;33"))
    ConOut(BoxSection(cEsc, "MEMORIA PERSISTENTE:", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/mem0 list", "View saved memories", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/mem0 add <txt>", "Save a memory", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/mem0 clear", "Remove all memories", nInner, "1;33"))
    ConOut(BoxBlank(cEsc, nInner, "1;33"))
    ConOut(BoxSection(cEsc, "ATALHOS DE TECLADO:", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "up / down", "Navega historico dos ultimos 20 comandos", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "left / right", "Move o cursor na linha", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "Ctrl+A / Ctrl+E", "Vai para inicio / fim da linha", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "Ctrl+U / Ctrl+K", "Apaga ate o inicio / fim da linha", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "Ctrl+L", "Limpa a tela (mantem a linha)", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "Ctrl+C", "Cancela a linha atual", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "Ctrl+D", "Sai (em linha vazia)", nInner, "1;33"))
    ConOut(BoxBlank(cEsc, nInner, "1;33"))
    ConOut(BoxSection(cEsc, "OUTROS:", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/history", "View conversation history", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/config", "Show current config", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/config set <p> <v>", "Set config value", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/config reset", "Reset to defaults", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/reload", "Reload config from disk", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/clear", "New session (clear history)", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/help", "This help screen", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/exit", "Disconnect", nInner, "1;33"))
    ConOut(BoxBottomD(cEsc, nInner, "1;33"))
    ConOut("")
Return Nil

/*/{Protheus.doc} PickAgent
@type function
/*/
Static Function PickAgent(cEsc, cCurrent, nWidth, oCfg)
    Local nInner := Min(nWidth - 2, 58)
    Local cChoice

    ConOut("")
    ConOut(BoxTopD(cEsc, nInner, "1;33"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxTitleD(cEsc, "[ SELECT AGENT ]", nInner, "1;33", "1;36"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxDivD(cEsc, nInner, "1;33"))
    ConOut(BoxOptionLine(cEsc, "1", "1;36", "ollama",  "Fast LLM (lfm25, ~1s response)",  nInner, "1;33"))
    ConOut(BoxOptionLine(cEsc, "2", "1;32", "mem0",    "Persistent memory queries",       nInner, "1;33"))
    ConOut(BoxOptionLine(cEsc, "3", "1;35", "ernesto", "RAG + Memory (slow, >30s)",       nInner, "1;33"))
    ConOut(BoxOptionLine(cEsc, "4", "1;33", "agnes",   "Agnes 2.5 Flash (remote, cloud)", nInner, "1;33"))
    ConOut(BoxOptionLine(cEsc, "5", "1;31", "orchestrator", "Agnes roteia + Ollama local (async)", nInner, "1;33"))
    ConOut(BoxBottomD(cEsc, nInner, "1;33"))
    ConOut("")

    cChoice := AllTrim(ConIn("Select agent [1-5] (Enter=" + cCurrent + "): "))
    ConOut("")

    If cChoice == "1"
        Return "ollama"
    ElseIf cChoice == "2"
        Return "mem0"
    ElseIf cChoice == "3"
        Return "ernesto"
    ElseIf cChoice == "4"
        Return "agnes"
    ElseIf cChoice == "5"
        Return "orchestrator"
    EndIf
Return cCurrent

/*/{Protheus.doc} BoxOptionLine
    Linha "  [n] nome  - descricao" usada nos menus de selecao (agente,
    modelo), com o nome colorido e alinhado em coluna fixa.
@type function
/*/
Static Function BoxOptionLine(cEsc, cNum, cNameColor, cName, cDesc, nInner, cBorderColor)
    Local cPlain   := "  [" + cNum + "] " + PadR(cName, 9) + "- " + cDesc
    Local cContent := "  " + cEsc + "[2m[" + cNum + "]" + cEsc + "[0m " + cEsc + "[" + cNameColor + "m" + PadR(cName, 9) + cEsc + "[0m" + cEsc + "[2m- " + cDesc + cEsc + "[0m"
Return BoxLineD(cEsc, cContent, Len(cPlain), nInner, cBorderColor)

/*/{Protheus.doc} PickModel
@type function
/*/
Static Function PickModel(cEsc, aModels, cCurrent, nWidth)
    Local i, cChoice, nIdx
    Local nInner := Min(nWidth - 2, 70)
    Local cName, cPlain, cContent

    If Len(aModels) == 0
        ConOut(cEsc + "[33m[WARN] No models found — keeping " + cCurrent + cEsc + "[0m")
        Return cCurrent
    EndIf

    ConOut("")
    ConOut(BoxTopD(cEsc, nInner, "1;33"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxTitleD(cEsc, "[ MODEL SELECT ]", nInner, "1;33", "1;36"))
    ConOut(BoxShadeD(cEsc, nInner, "1;33", "0;33", "░"))
    ConOut(BoxDivD(cEsc, nInner, "1;33"))

    For i := 1 To Len(aModels)
        cName    := Left(aModels[i][1], Max(0, nInner - 8))
        cPlain   := "  [" + StrZero(i, 2) + "] " + cName
        cContent := "  " + cEsc + "[2m[" + StrZero(i, 2) + "]" + cEsc + "[0m " + cEsc + "[1;36m" + cName + cEsc + "[0m"
        ConOut(BoxLineD(cEsc, cContent, Utf8Len(cPlain), nInner, "1;33"))
    Next i

    ConOut(BoxBottomD(cEsc, nInner, "1;33"))
    ConOut("")
    
    cChoice := AllTrim(ConIn("Select model [1-" + Str(Len(aModels)) + "] or type name: "))
    ConOut("")
    
    If Empty(cChoice)
        Return cCurrent
    EndIf
    
    nIdx := Val(cChoice)
    If nIdx >= 1 .And. nIdx <= Len(aModels)
        Return aModels[nIdx][1]
    EndIf
Return cChoice

/*/{Protheus.doc} RunOllamaAgent
@type function
/*/
Static Function RunOllamaAgent(cEsc, cPrompt, cModel, nWidth, aHistory, oCfg)
    Local cResponse
    Local nStart
    Local nStatus
    Local cBody, oJ, oChoice
    Local nInner := nWidth - 2

    nStart := Seconds()
    cBody := '{"model":"' + cModel + '","messages":[{"role":"user","content":"' + JsonEscape(cPrompt) + '"}],"stream":false,"max_tokens":500}'

    nStatus := FWHTTPPOST("http://127.0.0.1:11434/v1/chat/completions", cBody, "application/json")

    If nStatus != 200
        Local cErr := FWHTTPERROR()
        If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[TIMEOUT] Model too slow (load >30s) — try /agent 1 for fast LLM" + cEsc + "[0m", nInner, "1;36")
        Else
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] HTTP " + AllTrim(Str(nStatus)) + " — " + Left(cErr, 40) + cEsc + "[0m", nInner, "1;36")
        EndIf
    Else
        cBody := FWHTTPBODY()
        oJ := JsonObject():New()
        If oJ:FromJson(cBody)
            oChoice := oJ["choices"][1]
            If ValType(oChoice) == "O"
                Local cContent := AllTrim(oChoice["message"]["content"])
                Local cReasoning := AllTrim(oChoice["message"]["reasoning"])
                If !Empty(cContent)
                    cResponse := FormatMarkdownForBox(cEsc, cContent, nInner, "1;36")
                ElseIf !Empty(cReasoning)
                    cResponse := FormatMarkdownForBox(cEsc, cReasoning, nInner, "1;36")
                Else
                    cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO CONTENT]" + cEsc + "[0m", nInner, "1;36")
                EndIf
            Else
                cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO RESPONSE]" + cEsc + "[0m", nInner, "1;36")
            EndIf
        Else
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[PARSE ERR]" + cEsc + "[0m", nInner, "1;36")
        EndIf
    EndIf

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

/*/{Protheus.doc} RunAgnesAgent
    Agente remoto Agnes 2.5 Flash (https://wiki.agnes-ai.com/en/docs/agnes-25-flash),
    API compativel com OpenAI chat completions. Chave via env var AGNES_API_KEY,
    enviada como header "Authorization: Bearer <key>" (FWHTTPHEADER, limpo logo
    apos a chamada pra nao vazar pras requisicoes locais de ollama/mem0/ernesto).
@type function
/*/
Static Function RunAgnesAgent(cEsc, cPrompt, nWidth, aHistory, oCfg)
    Local cResponse
    Local nStart
    Local nStatus
    Local cBody, oJ, oChoice
    Local nInner := nWidth - 2
    Local cApiKey := GetEnv("AGNES_API_KEY", "")

    If Empty(cApiKey)
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] AGNES_API_KEY nao configurada" + cEsc + "[0m", nInner, "1;33")
    Else
        nStart := Seconds()
        cBody := '{"model":"agnes-2.5-flash","messages":[{"role":"user","content":"' + JsonEscape(cPrompt) + '"}],"stream":false,"max_tokens":500}'

        FWHTTPHEADER("Authorization", "Bearer " + cApiKey)
        nStatus := FWHTTPPOST("https://apihub.agnes-ai.com/v1/chat/completions", cBody, "application/json")
        FWHTTPCLEARHEADERS()

        If nStatus != 200
            Local cErr := FWHTTPERROR()
            If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
                cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[TIMEOUT] Agnes API too slow" + cEsc + "[0m", nInner, "1;33")
            Else
                cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] HTTP " + AllTrim(Str(nStatus)) + " — " + Left(cErr, 40) + cEsc + "[0m", nInner, "1;33")
            EndIf
        Else
            cBody := FWHTTPBODY()
            oJ := JsonObject():New()
            If oJ:FromJson(cBody)
                oChoice := oJ["choices"][1]
                If ValType(oChoice) == "O"
                    Local cContent := AllTrim(oChoice["message"]["content"])
                    If !Empty(cContent)
                        cResponse := FormatMarkdownForBox(cEsc, cContent, nInner, "1;33")
                    Else
                        cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO CONTENT]" + cEsc + "[0m", nInner, "1;33")
                    EndIf
                Else
                    cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO RESPONSE]" + cEsc + "[0m", nInner, "1;33")
                EndIf
            Else
                cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[PARSE ERR]" + cEsc + "[0m", nInner, "1;33")
            EndIf
        EndIf
    EndIf

    If nStart == Nil
        nStart := Seconds()
    EndIf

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
/*/{Protheus.doc} FilterFastModels
    Remove da lista oferecida ao DECIDE da Agnes os modelos Ollama pesados
    (>3GB, cold-load lento demais para dispatch interativo no hardware
    atual) e os modelos que nao sao de chat de proposito geral (embed,
    vision, speech, guardian). Se a consulta ao Ollama falhar ou o modelo
    nao aparecer em /api/tags, ele e mantido na lista (fail-open — nunca
    excluir por falta de dado).
@type function
/*/
Static Function FilterFastModels(aModels)
    Local aSizes := GetOllamaModelSizes()
    Local lKnownSizes := Len(aSizes) > 0
    Local aOut := {}
    Local aExcludeKeywords := {"embed", "vision", "speech", "guardian"}
    Local nMaxBytes := 3 * 1024 * 1024 * 1024
    Local i, j, cId, nSize, lExcluded

    For i := 1 To Len(aModels)
        cId := aModels[i][1]
        lExcluded := .F.

        For j := 1 To Len(aExcludeKeywords)
            If aExcludeKeywords[j] $ Lower(cId)
                lExcluded := .T.
                Exit
            EndIf
        Next j

        // So aplica os criterios de peso/existencia quando a consulta ao
        // Ollama funcionou (lKnownSizes). Se falhou, mantem tudo sem filtro
        // de peso (fail-open) — melhor arriscar lentidao do que ficar sem
        // nenhum modelo pra oferecer a Agnes.
        If !lExcluded .And. lKnownSizes
            nSize := FindModelSize(aSizes, cId)
            If nSize == 0
                // nao existe no Ollama (ex: "fortress", roteador virtual
                // definido so no models.json) — dispatch direto sempre
                // resultaria em 404
                lExcluded := .T.
            ElseIf nSize > nMaxBytes
                lExcluded := .T.
            EndIf
        EndIf

        If !lExcluded
            aAdd(aOut, aModels[i])
        EndIf
    Next i
Return aOut

/*/{Protheus.doc} GetOllamaModelSizes
    Consulta http://127.0.0.1:11434/api/tags e devolve array {cNome, nBytes}
    por modelo instalado. Array vazio em qualquer falha (Ollama fora do ar,
    JSON invalido, etc.) — chamador deve tratar como "sem info de tamanho".
@type function
/*/
Static Function GetOllamaModelSizes()
    Local aOut := {}
    Local nStatus, oJ, aModelsJson, i

    nStatus := FWHTTPGET("http://127.0.0.1:11434/api/tags")
    If nStatus != 200
        Return aOut
    EndIf

    oJ := JsonObject():New()
    If !oJ:FromJson(FWHTTPBODY())
        Return aOut
    EndIf

    aModelsJson := oJ["models"]
    If ValType(aModelsJson) != "A"
        Return aOut
    EndIf

    For i := 1 To Len(aModelsJson)
        aAdd(aOut, {aModelsJson[i]["name"], aModelsJson[i]["size"]})
    Next i
Return aOut

/*/{Protheus.doc} FindModelSize
    Busca o tamanho (bytes) de cId dentro do array devolvido por
    GetOllamaModelSizes. Retorna 0 quando nao encontrado (tratado como
    "tamanho desconhecido, nao excluir por peso" pelo chamador).
@type function
/*/
Static Function FindModelSize(aSizes, cId)
    Local i
    For i := 1 To Len(aSizes)
        If aSizes[i][1] == cId
            Return aSizes[i][2]
        EndIf
    Next i
Return 0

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
        If oJ:FromJson(cBody)
            oChoice := oJ["choices"][1]
            If ValType(oChoice) == "O"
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
            If oJ:FromJson(cBody)
                oChoice := oJ["choices"][1]
                If ValType(oChoice) == "O" .And. !Empty(AllTrim(oChoice["message"]["content"]))
                    cResponse := FormatMarkdownForBox(cEsc, AllTrim(oChoice["message"]["content"]), nInner, "1;31")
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
    If oJ:FromJson(FWHTTPBODY())
        oChoice := oJ["choices"][1]
        If ValType(oChoice) == "O"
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
Static Function RunMem0Agent(cEsc, cUserId, nWidth, aHistory, oCfg)
    Local cResponse
    Local nStart
    Local nStatus
    Local cBody
    Local oJ, aMemories, oMem
    Local i, cContent, cCat, cConf, cItem
    Local nCount := 0
    Local nInner := nWidth - 2

    nStart := Seconds()
    nStatus := FWHTTPGET("http://127.0.0.1:9081/memories/" + cUserId)

    If nStatus != 200
        cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] HTTP " + AllTrim(Str(nStatus)) + " — mem0 unavailable" + cEsc + "[0m", nInner, "1;32")
    Else
        cBody := FWHTTPBODY()
        oJ := JsonObject():New()
        If oJ:FromJson(cBody)
            aMemories := oJ["memories"]
            If ValType(aMemories) == "A" .And. Len(aMemories) > 0
                cResponse := ""
                For i := 1 To Min(Len(aMemories), 10)
                    oMem := aMemories[i]
                    If ValType(oMem) == "O"
                        cContent := AllTrim(oMem["content"])
                        cCat := oMem["metadata"]["category"]
                        cConf := AllTrim(Str(oMem["metadata"]["confidence"], 5, 2))
                        If !Empty(cContent)
                            Local cPrefix := "[" + cCat + "] conf:" + cConf + " "
                            Local nAvail  := Max(1, nInner - Utf8Len(cPrefix) - 1)
                            nCount++
                            cItem := Left(cContent, nAvail)
                            If Len(cContent) > Len(cItem)
                                cItem := Left(cItem, Max(0, Len(cItem) - 3)) + "..."
                            EndIf
                            cResponse := cResponse + BoxLineAuto(cEsc, cEsc + "[2m" + cPrefix + cEsc + "[0m" + cItem, nInner, "1;32") + Chr(10)
                        EndIf
                    EndIf
                Next i
                If nCount == 0
                    cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO MEMORIES]" + cEsc + "[0m", nInner, "1;32")
                Else
                    cResponse := BoxLineAuto(cEsc, cEsc + "[2m--- " + AllTrim(Str(nCount)) + " of " + AllTrim(Str(Len(aMemories))) + " memories shown ---" + cEsc + "[0m", nInner, "1;32") + Chr(10) + cResponse
                EndIf
            Else
                cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO MEMORIES]" + cEsc + "[0m", nInner, "1;32")
            EndIf
        Else
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[PARSE ERR]" + cEsc + "[0m", nInner, "1;32")
        EndIf
    EndIf

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;32"))
    ConOut(BoxAgentTitle(cEsc, "AGENT:MEM0", "Persistent Memory Store", nInner, "1;32"))
    ConOut(BoxDiv(cEsc, nInner, "1;32"))
    ConOut(cResponse)
    ConOut(BoxBottom(cEsc, nInner, "1;32"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s · " + AllTrim(Str(nCount)) + " results" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {"mem0", "", Seconds() - nStart})
Return Nil

/*/{Protheus.doc} RunErnestoAgent
@type function
/*/
Static Function RunErnestoAgent(cEsc, cPrompt, cModel, nWidth, aHistory, nTimeout, oCfg)
    Local cResponse
    Local nStart
    Local nStatus
    Local cBody, oJ, oChoice
    Local nInner := nWidth - 2

    If nTimeout == Nil .Or. nTimeout <= 0
        nTimeout := 90
    EndIf

    nStart := Seconds()
    cBody := '{"model":"' + cModel + '","messages":[{"role":"user","content":"' + JsonEscape(cPrompt) + '"}],"stream":false,"max_tokens":500}'

    FWHTTPTIMEOUT(nTimeout)
    nStatus := FWHTTPPOST("http://127.0.0.1:9081/v1/chat/completions", cBody, "application/json")
    FWHTTPTIMEOUT(30)

    If nStatus != 200
        Local cErr := FWHTTPERROR()
        If !Empty(cErr) .And. At("timeout", Lower(cErr)) > 0
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[TIMEOUT] RAG pipeline slower than " + AllTrim(Str(nTimeout)) + "s — try /timeout <n> or /agent 1 for fast LLM" + cEsc + "[0m", nInner, "1;35")
        Else
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;31m[ERROR] HTTP " + AllTrim(Str(nStatus)) + " — " + Left(cErr, 40) + cEsc + "[0m", nInner, "1;35")
        EndIf
    Else
        cBody := FWHTTPBODY()
        oJ := JsonObject():New()
        If oJ:FromJson(cBody)
            oChoice := oJ["choices"][1]
            If ValType(oChoice) == "O"
                cResponse := FormatMarkdownForBox(cEsc, AllTrim(oChoice["message"]["content"]), nInner, "1;35")
            Else
                cResponse := BoxLineAuto(cEsc, cEsc + "[2m[NO RESPONSE]" + cEsc + "[0m", nInner, "1;35")
            EndIf
        Else
            cResponse := BoxLineAuto(cEsc, cEsc + "[1;33m[PARSE ERR]" + cEsc + "[0m", nInner, "1;35")
        EndIf
    EndIf

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;35"))
    ConOut(BoxAgentTitle(cEsc, "AGENT:ERNESTO", "RAG + Memory Integrated", nInner, "1;35"))
    ConOut(BoxDiv(cEsc, nInner, "1;35"))
    ConOut(cResponse)
    ConOut(BoxBottom(cEsc, nInner, "1;35"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s response time" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {"ernesto", cPrompt, Seconds() - nStart})
Return Nil

/*/{Protheus.doc} RunMem0Add
@type function
/*/
Static Function RunMem0Add(cEsc, cUserId, cContent, nWidth, aHistory, oCfg)
    Local nStatus
    Local nStart := Seconds()
    Local nInner := nWidth - 2

    nStatus := FWHTTPPOST("http://127.0.0.1:9081/memories/" + cUserId, ;
        '{"content":"' + JsonEscape(cContent) + '"}', ;
        "application/json")

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;32"))
    If nStatus == 200
        ConOut(BoxLineAuto(cEsc, cEsc + "[32m[OK]" + cEsc + "[0m " + cEsc + "[37mMemory saved successfully" + cEsc + "[0m", nInner, "1;32"))
    Else
        ConOut(BoxLineAuto(cEsc, cEsc + "[31m[ERROR]" + cEsc + "[0m " + cEsc + "[37mHTTP " + AllTrim(Str(nStatus)) + " — could not save memory" + cEsc + "[0m", nInner, "1;32"))
    EndIf
    ConOut(BoxBottom(cEsc, nInner, "1;32"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {"mem0/add", cContent, Seconds() - nStart})
Return Nil

/*/{Protheus.doc} RunMem0List
@type function
/*/
Static Function RunMem0List(cEsc, cUserId, nWidth, aHistory, oCfg)
    RunMem0Agent(cEsc, cUserId, nWidth, aHistory, oCfg)
Return Nil

/*/{Protheus.doc} RunMem0Clear
@type function
/*/
Static Function RunMem0Clear(cEsc, cUserId, nWidth, aHistory, oCfg)
    Local nStatus
    Local nStart := Seconds()
    Local nInner := nWidth - 2

    nStatus := FWHTTPDELETE("http://127.0.0.1:9081/memories/" + cUserId)

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;32"))
    If nStatus == 200
        ConOut(BoxLineAuto(cEsc, cEsc + "[32m[OK]" + cEsc + "[0m " + cEsc + "[37mAll memories cleared" + cEsc + "[0m", nInner, "1;32"))
    Else
        ConOut(BoxLineAuto(cEsc, cEsc + "[31m[ERROR]" + cEsc + "[0m " + cEsc + "[37mHTTP " + AllTrim(Str(nStatus)) + " — could not clear" + cEsc + "[0m", nInner, "1;32"))
    EndIf
    ConOut(BoxBottom(cEsc, nInner, "1;32"))
    ConOut(cEsc + "[2m  " + AllTrim(Str(Seconds() - nStart, 10, 1)) + "s" + cEsc + "[0m")
    ConOut("")

    aAdd(aHistory, {"mem0/clear", "", Seconds() - nStart})
Return Nil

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
Static Function ShowUserMessage(cEsc, cMsg, nWidth)
    Local nInner := nWidth - 2
    Local cText, cPlain, cContent

    ConOut("")
    ConOut(BoxTop(cEsc, nInner, "1;33"))
    cText    := Left(cMsg, Max(0, nInner - 8))
    cPlain   := " USER  " + cText
    cContent := " " + cEsc + "[1;37mUSER " + cEsc + "[0m " + cEsc + "[2;33m" + cText + cEsc + "[0m"
    ConOut(BoxLine(cEsc, cContent, Utf8Len(cPlain), nInner, "1;33"))
    ConOut(BoxBottom(cEsc, nInner, "1;33"))
Return Nil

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
Static Function JsonEscape(cText)
    Local cResult := cText
    cResult := StrTran(cResult, "\", "\\")
    cResult := StrTran(cResult, Chr(34), '\"')
    cResult := StrTran(cResult, Chr(10), "\n")
    cResult := StrTran(cResult, Chr(13), "")
Return cResult
