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
    If !Empty(cJson) .And. ValType(oCfg:FromJson(cJson)) != "C"
        Return oCfg
    EndIf

    // Write-once: criar arquivo padrao se nao existir
    Local cDefault := '{"defaults":{"model":"lfm25-1b-uncensored:latest","agent":"ollama","mem0_user":"default"},"agents":{"ollama":{"enabled":true,"url":"http://127.0.0.1:11434/v1/chat/completions","timeout":30,"max_tokens":500},"mem0":{"enabled":true,"base_url":"http://127.0.0.1:9081","timeout":30},"ernesto":{"enabled":true,"url":"http://127.0.0.1:9081/v1/chat/completions","timeout":90,"max_tokens":500},"agnes":{"enabled":true,"url":"https://apihub.agnes-ai.com/v1/chat/completions","timeout":30,"max_tokens":500,"api_key_env":"AGNES_API_KEY","tools_enabled":true,"tools_max_tokens":4096,"workdir":"<HOME>","max_tool_iterations":12,"tool_timeout":60,"max_tool_output":8000,"max_history":60,"load_skills":true,"skills_dir":"<HOME>/.claude/skills"},"orchestrator":{"enabled":true,"agnes_url":"https://apihub.agnes-ai.com/v1/chat/completions","ollama_url":"http://127.0.0.1:11434/v1/chat/completions","timeout":30,"max_tokens":500,"max_model_size_mb":3072}},"routing":{"ernesto_keywords":["campo","tabela","sx2","sx3","six","formulario","rotina","como funciona","onde esta","o que e","query","sql","trigger","indice","protheus","advpl","tlpp","totvs","mata","finan","se1","sa1","sb1","sc1","sd1","sf1","sg1","sh1","d_e_l_e_t_","xfilial","fwexecstatement","tcquery","dbquery","entrada","rotina m","user function","usf_","paramixb"],"mem0_keywords":["/mem0","memoria","lembrar","store"]},"theme":{"colors":{"primary":"1;33","secondary":"1;36","agent_ollama":"1;36","agent_mem0":"1;32","agent_ernesto":"1;35","agent_agnes":"1;33","agent_orchestrator":"1;31"},"border_style":"box","banner_style":"ascii"},"features":{"history_max_entries":100,"mem0_enabled":true,"streaming_enabled":false}}'
    cDefault := StrTran(cDefault, "<HOME>", GetEnv("HOME", ""))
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

    If !(ValType(oCfg) $ "JO") .Or. Empty(cPath)
        Return cDefault
    EndIf

    aParts := SplitDotPath(cPath)
    oCurrent := oCfg
    For i := 1 To Len(aParts)
        cPart := aParts[i]
        If !(ValType(oCurrent) $ "JO") .Or. IsNil(oCurrent[cPart])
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

/*/{Protheus.doc} ConfigSet
     Define valor via dot-notation path no config object.
     Retorna .T. se sucesso, .F. se path invalido.
@type function
/*/
Static Function ConfigSet(oCfg, cPath, cValue)
    Local aParts, cPart, oCurrent, i, nLast
    Local lIsArray := (ValType(cValue) == "A")

    If !(ValType(oCfg) $ "JO") .Or. Empty(cPath)
        Return .F.
    EndIf

    aParts := SplitDotPath(cPath)
    nLast := Len(aParts)
    oCurrent := oCfg

    // Navegar ate o penultimo nivel
    For i := 1 To nLast - 1
        cPart := aParts[i]
        If !(ValType(oCurrent) $ "JO")
            Return .F.
        EndIf
        If IsNil(oCurrent[cPart])
            // Criar objeto intermediário
            oCurrent[cPart] := JsonObject():New()
        EndIf
        oCurrent := oCurrent[cPart]
    Next i

    cPart := aParts[nLast]
    If !(ValType(oCurrent) $ "JO")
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

/*/{Protheus.doc} BuildConfigJson
     Serializa recursivamente um JsonObject (ou array) em string JSON valida.
     Contorna o bug de ToJson() que retorna "Object:JsonObject" para objetos
     aninhados e arrays como "{a, b}" nesta runtime X-Polio.
@type function
/*/
Static Function BuildConfigJson(oObj)
    Local cResult := ""
    Local cType := ValType(oObj)

    If cType $ "JO"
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

/*/{Protheus.doc} SaveConfig
      Salva objeto de config no disco. Retorna .T. se sucesso.
@type function
/*/
Static Function SaveConfig(oCfg, cPath)
    Local cJson
    If !(ValType(oCfg) $ "JO") .Or. Empty(cPath)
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
    Resolve o bug do X-Polio onde Str() em string retorna "0".
@type function
/*/

/*/{Protheus.doc} CfgValToStr
    Converte valor de config para string de exibicao.
    Numericos usam Str(), logicos usam true/false, outros usam AllTrim.
    Resolve o bug do X-Polio onde Str() em string retorna "0".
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

/*/{Protheus.doc} GetBorderStyle
    Retorna o estilo de borda atual do config: "box" (┌─┐) ou "double" (╔═╗).
@type function
/*/

/*/{Protheus.doc} GetBorderStyle
    Retorna o estilo de borda atual do config: "box" (┌─┐) ou "double" (╔═╗).
@type function
/*/
Static Function GetBorderStyle(oCfg)
Return ConfigGet(oCfg, "theme.border_style", "box")

/*/{Protheus.doc} GetBannerStyle
    Retorna o estilo do banner do config: "ascii" (logo art) ou "text" (titulo simples).
@type function
/*/

/*/{Protheus.doc} GetBannerStyle
    Retorna o estilo do banner do config: "ascii" (logo art) ou "text" (titulo simples).
@type function
/*/
Static Function GetBannerStyle(oCfg)
Return ConfigGet(oCfg, "theme.banner_style", "ascii")

/*/{Protheus.doc} RefreshBorderStyle
    Atualiza a variavel de modulo cSCBorderStyle a partir do config.
    Chamada apos /config set, /config reset e /reload, para que as
    caixas de conteudo (BoxTop/BoxLine) reflitam o estilo na hora.
@type function
/*/

/*/{Protheus.doc} RefreshBorderStyle
    Atualiza a variavel de modulo cSCBorderStyle a partir do config.
    Chamada apos /config set, /config reset e /reload, para que as
    caixas de conteudo (BoxTop/BoxLine) reflitam o estilo na hora.
@type function
/*/
Static Function RefreshBorderStyle(oCfg)
    cSCBorderStyle := GetBorderStyle(oCfg)
Return Nil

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
