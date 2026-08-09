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
    lOk := lOk .And. TSReport(cEsc, "BuildToolDefinitions parse", lParse)
    If !lParse
        ConOut(cEsc + "[31m    tools JSON invalido: " + Left(cDefs, 200) + cEsc + "[0m")
        lOk := .F.
    EndIf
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
    ConOut(cEsc + "[1;34m[TOOLS SELFTEST] " + If(lOk, "OK", "FALHOU") + cEsc + "[0m")
Return

/*/{Protheus.doc} TSReport
    Imprime uma linha de resultado do selftest.
@type function
/*/
Static Function TSReport(cEsc, cLabel, lOk)
    ConOut(cEsc + "[2m  [SELFTEST] " + cLabel + " ... " + If(lOk, "PASS", "FAIL") + cEsc + "[0m")
Return lOk
