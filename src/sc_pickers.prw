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
    ConOut(BoxOptionLine(cEsc, "1", "1;36", "ollama",  "Local LLM (" + ConfigGet(oCfg, "defaults.model", "lfm25-1b-uncensored:latest") + ")",  nInner, "1;33"))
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
