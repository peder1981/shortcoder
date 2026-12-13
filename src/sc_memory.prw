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
        If ValType(oJ:FromJson(cBody)) != "C"
            aMemories := oJ["memories"]
            If ValType(aMemories) == "A" .And. Len(aMemories) > 0
                cResponse := ""
                For i := 1 To Min(Len(aMemories), 10)
                    oMem := aMemories[i]
                    If ValType(oMem) $ "JO"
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
        If ValType(oJ:FromJson(cBody)) != "C"
            oChoice := oJ["choices"][1]
            If ValType(oChoice) $ "JO"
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

/*/{Protheus.doc} RunMem0List
@type function
/*/
Static Function RunMem0List(cEsc, cUserId, nWidth, aHistory, oCfg)
    RunMem0Agent(cEsc, cUserId, nWidth, aHistory, oCfg)
Return Nil

/*/{Protheus.doc} RunMem0Clear
@type function
/*/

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
