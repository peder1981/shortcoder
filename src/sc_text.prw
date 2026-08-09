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
