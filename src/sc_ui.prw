/*/{Protheus.doc} ShowBBSHeader
@type function
/*/
Static Function ShowBBSHeader(cEsc, nWidth, oCfg)
    Local nInner   := nWidth - 2
    Local cWord    := "SHORTCODER"
    Local nLogoW   := Len(cWord) * 6 - 1
    Local nPad     := 0
    Local aLetters := {}
    Local aGlyph
    Local cRow
    Local i, r
    Local cBannerStyle := GetBannerStyle(oCfg)

    ConOut(cEsc + "[1;33m ╔" + Replicate("═", nInner) + "╗" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ║" + cEsc + "[0;34m" + Replicate("░", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")
    ConOut(cEsc + "[1;33m ║" + cEsc + "[1;34m" + Replicate("▒", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")

    If cBannerStyle == "text"
        ConOut(cEsc + "[1;33m ║" + cEsc + "[1;36m" + PadCenter("SHORTCODER", nInner) + cEsc + "[1;33m" + "║" + cEsc + "[0m")
    ElseIf nInner >= nLogoW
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

/*/{Protheus.doc} BoxTop / BoxDiv / BoxBottom
    Bordas de caixa em box-drawing Unicode (estilo ANSI art classico),
    substituindo o antigo "+---+" ASCII usado nas telas legadas.
@type function
/*/
Static Function BoxTop(cEsc, nInner, cColor)
    If cSCBorderStyle == "double"
        Return cEsc + "[" + cColor + "m ╔" + Replicate("═", nInner) + "╗" + cEsc + "[0m"
    EndIf
Return cEsc + "[" + cColor + "m ┌" + Replicate("─", nInner) + "┐" + cEsc + "[0m"

Static Function BoxDiv(cEsc, nInner, cColor)
    If cSCBorderStyle == "double"
        Return cEsc + "[" + cColor + "m ╠" + Replicate("═", nInner) + "╣" + cEsc + "[0m"
    EndIf
Return cEsc + "[" + cColor + "m ├" + Replicate("─", nInner) + "┤" + cEsc + "[0m"

Static Function BoxBottom(cEsc, nInner, cColor)
    If cSCBorderStyle == "double"
        Return cEsc + "[" + cColor + "m ╚" + Replicate("═", nInner) + "╝" + cEsc + "[0m"
    EndIf
Return cEsc + "[" + cColor + "m └" + Replicate("─", nInner) + "┘" + cEsc + "[0m"

/*/{Protheus.doc} BoxTopD / BoxDivD / BoxBottomD / BoxShadeD
    Variante de moldura dupla (╔═╗║╚═╝), a mesma usada no header do
    SHORTCODER — reservada para telas de menu/painel (Help, selecao de
    agente/modelo, historico), que ganham tambem uma faixa de shading
    (▒/░) como nas dele, em vez da caixa simples usada nas respostas
    dinamicas dos agentes.
@type function
/*/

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

/*/{Protheus.doc} BoxLine
    Monta uma linha de conteudo com largura fixa em nInner, calculada a
    partir do comprimento VISIVEL (nVisLen), para a borda direita alinhar
    sempre, independente de quanto texto/cor o chamador colocou dentro.
@type function
/*/
Static Function BoxLine(cEsc, cContent, nVisLen, nInner, cColor)
    Local nPad := Max(0, nInner - nVisLen)
    If cSCBorderStyle == "double"
        Return cEsc + "[" + cColor + "m ║" + cEsc + "[0m" + cContent + Replicate(" ", nPad) + cEsc + "[" + cColor + "m║" + cEsc + "[0m"
    EndIf
Return cEsc + "[" + cColor + "m │" + cEsc + "[0m" + cContent + Replicate(" ", nPad) + cEsc + "[" + cColor + "m│" + cEsc + "[0m"

/*/{Protheus.doc} BoxLineAuto
    Como BoxLine, mas calcula o comprimento visivel automaticamente via
    StripANSI. Uso restrito a mensagens curtas de status/erro, cujo
    tamanho o chamador ja garante caber em nInner (nao ha truncagem segura
    de texto colorido).
@type function
/*/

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

/*/{Protheus.doc} AgentColor
    Cor associada a cada agente (mesma paleta usada em PickAgent), para
    manter a identidade visual consistente onde o nome do agente aparece.
@type function
/*/
Static Function AgentColor(cAgent, oCfg)
Return ConfigGet(oCfg, "theme.colors.agent_" + Lower(cAgent), "1;37")

/*/{Protheus.doc} BoxTitle
    Linha de titulo centralizada dentro da caixa.
@type function
/*/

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
    ConOut(BoxCmdLine(cEsc, "/config", "Show current config", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/config set <p> <v>", "Set config value", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/config reset", "Reset to defaults", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/tools selftest", "Roda o auto-teste do harness de ferramentas do Agnes", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/reload", "Reload config from disk", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/clear", "New session (clear history)", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/history", "View conversation history", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/help", "This help screen", nInner, "1;33"))
    ConOut(BoxCmdLine(cEsc, "/exit", "Disconnect", nInner, "1;33"))
    ConOut(BoxBottomD(cEsc, nInner, "1;33"))
    ConOut("")
Return Nil

/*/{Protheus.doc} PickAgent
@type function
/*/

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
