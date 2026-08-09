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

/*/{Protheus.doc} ToolExecuteJob
    Funcao-alvo de FWJOBSTART: roda em VM isolado, executa UMA ferramenta e
    retorna o resultado como string pura (ou "[ERR] <detalhe>" em falha).
    Sem UI aqui � quem exibe e RunAgnesToolLoop, depois de FWJOBPOLL.
@type function
@param cWorkDir, character, diretorio de trabalho (absoluto)
@param cToolName, character, nome da ferramenta
@param cArgsJson, character, argumentos da ferramenta em JSON
@return character, resultado ou "[ERR] ..."
/*/
Static Function ToolExecuteJob(cWorkDir, cToolName, cArgsJson)
    Local cErr := ""
    Local cRes := ""
    If cToolName == "read_file"
        cRes := ToolReadFile(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "write_file"
        cRes := ToolWriteFile(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "edit_file"
        cRes := ToolEditFile(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "bash"
        cRes := ToolBash(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "glob"
        cRes := ToolGlob(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "grep"
        cRes := ToolGrep(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "list_dir"
        cRes := ToolListDir(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "rag_search"
        cRes := ToolRagSearch(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "mem0_search"
        cRes := ToolMem0Search(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "web_fetch"
        cRes := ToolWebFetch(cWorkDir, cArgsJson, @cErr)
    ElseIf cToolName == "load_skill"
        cRes := ToolLoadSkill(cWorkDir, cArgsJson, @cErr)
    Else
        Return "[ERR] ferramenta desconhecida: " + cToolName
    EndIf
    If !Empty(cErr)
        Return "[ERR] " + cErr
    EndIf
Return cRes

Static Function ToolReadFile(cWorkDir, cArgsJson, cErr)   // TODO(Task2)
Return ""
Static Function ToolWriteFile(cWorkDir, cArgsJson, cErr)  // TODO(Task2)
Return ""
Static Function ToolEditFile(cWorkDir, cArgsJson, cErr)   // TODO(Task2)
Return ""
Static Function ToolBash(cWorkDir, cArgsJson, cErr)       // TODO(Task3)
Return ""
Static Function ToolGlob(cWorkDir, cArgsJson, cErr)       // TODO(Task3)
Return ""
Static Function ToolGrep(cWorkDir, cArgsJson, cErr)       // TODO(Task3)
Return ""
Static Function ToolListDir(cWorkDir, cArgsJson, cErr)    // TODO(Task3)
Return ""
Static Function ToolRagSearch(cWorkDir, cArgsJson, cErr)  // TODO(Task4)
Return ""
Static Function ToolMem0Search(cWorkDir, cArgsJson, cErr) // TODO(Task4)
Return ""
Static Function ToolWebFetch(cWorkDir, cArgsJson, cErr)   // TODO(Task4)
Return ""
Static Function ToolLoadSkill(cWorkDir, cArgsJson, cErr)  // TODO(Task4)
Return ""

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

/*/{Protheus.doc} RunToolsSelfTest
    Auto-teste do harness de ferramentas, invocado por /tools selftest.
    Imprime linhas PASS/FAIL via TSReport.
@type function
/*/
Static Function RunToolsSelfTest(cEsc, nWidth, oCfg)
    Local lOk := .T.
    ConOut(cEsc + "[1;34m[TOOLS SELFTEST]" + cEsc + "[0m")
    // BuildToolDefinitions parse (FromJson retorna Bool e rejeita array
    // top-level — envelopa num objeto para validar o array de tools)
    Local cDefs := BuildToolDefinitions(oCfg)
    Local oDefs := JsonObject():New()
    Local lParse := oDefs:FromJson('{"tools":' + cDefs + '}')
    TSReport(cEsc, "BuildToolDefinitions parse", lParse)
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
Return
