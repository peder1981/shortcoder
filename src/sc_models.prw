/*/{Protheus.doc} NewSessionId
@type function
/*/
Static Function NewSessionId()
Return "user-" + DToS(Date()) + "-" + StrTran(Str(Seconds(), 12, 3), ".", "")

/*/{Protheus.doc} LoadModels
@type function
/*/

/*/{Protheus.doc} LoadModels
@type function
/*/
Static Function LoadModels(cPath, aModels, cDefModel)
    Local cJson := MemoRead(cPath)
    Local oRoot := JsonObject():New()
    Local aProvNames, cProv, oProv, aProvModels, oModel
    Local i, j, nIdx, cId, lFound

    If Empty(cJson) .Or. ValType(oRoot:FromJson(cJson)) == "C"
        Return Nil
    EndIf

    If ValType(oRoot["default"]) == "C" .And. !Empty(oRoot["default"])
        cDefModel := oRoot["default"]
        nIdx := At("/", cDefModel)
        If nIdx > 0
            cDefModel := SubStr(cDefModel, nIdx + 1)
        EndIf
    EndIf

    If !(ValType(oRoot["providers"]) $ "JO")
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
    If ValType(oJ:FromJson(FWHTTPBODY())) == "C"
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
