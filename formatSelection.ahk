#Requires AutoHotkey v2.0
#SingleInstance Force

#Include lib/cJSON.ahk
#Include lib/ahk-MenuBuilder.ahk

; ======================================================
; GLOBAL STORAGE FOR PROTECTED BLOCKS
; ======================================================

global __codeBlocks := []
global __tables     := []
global __urls       := []
global __lists      := []

global builder := MenuBuilder()
BuildMenu()

; ======================================================
; MENU HOTKEYS
; ======================================================

; personal shortcuts for frequently used functions - these can be customized or removed as desired
F1:: ApplyFormatting(SentencePerLine, true, false, true)
F2:: ApplyFormatting(RemoveSentenceBreaks, true, false, true)

; open menu
`:: builder.Show()

BuildMenu() {
    global builder
    
    ; {builder.add(SubmenuName, MenuItemName, CallbackFunction)}

    ; ApplyFormatting.Bind(fns, paste := true, isAnswer := false, restoreClipboard := true)

    ; - 1st arg: fns (Function / Array of Functions): 
    ;            Accepts a single function object (e.g., SentencePerLine) 
    ;            or an array of sequentially chained functions 
    ;            (e.g., [StripEmptyLines, SortAndDeduplicate])

    ; - 2nd arg: mode (string, optional):
    ;            "replace" (default): Replaces the selected text with the result.
    ;            "answerBelow": Inserts the result in a new line below the selection.
    ;            "copyResult": Copies the result to the clipboard without modifying the selection.
    ;            "pasteAndKeep": Pastes the result over the selection but keeps the original text in the clipboard.
    ;            "clipboardAppend": Appends the result to the current clipboard content.
    ;            "preview": Shows a temporary tooltip preview of the result without modifying the clipboard.
    ;            "insertAbove": Inserts the result in a new line above the selection.

; --- ROOT Tier Transformations ---
    builder.add(,"SentencePerLine"            , ApplyFormatting.Bind(SentencePerLine, "replace"))
    builder.add(,"RemoveSentenceBreaks"       , ApplyFormatting.Bind(RemoveSentenceBreaks, "replace"))

    builder.add()

    ; --- LIST Submenu ---
    builder.add("List", "flatListToTable"    , ApplyFormatting.Bind(flatListToTable, "replace"))
    builder.add("List", "TableToFlatList"    , ApplyFormatting.Bind(TableToFlatList, "replace"))
    builder.add("List", "indentedListToTable", ApplyFormatting.Bind(indentedListToTable, "replace"))
    builder.add("List", "TableToIndentedList", ApplyFormatting.Bind(TableToIndentedList, "replace"))

    builder.add()

    ; --- JSON Submenu ---
    builder.add("JSON", "JSONToIndentedList" , ApplyFormatting.Bind(JSONToIndentedList, "replace"))
    builder.add("JSON", "indentedListToJSON" , ApplyFormatting.Bind(indentedListToJSON, "replace"))
    builder.add("JSON", "JSONToTable"        , ApplyFormatting.Bind(JSONToTable, "replace"))
    builder.add("JSON", "TableToJSON"        , ApplyFormatting.Bind(TableToJSON, "replace"))

    builder.add()
    
    ; --- REGEX Submenu (Silent Data Harvester) ---
    builder.add("Regex", "ExtractEmails"            , ApplyFormatting.Bind(ExtractEmails, "copyResult")) 

    ; --- MARKDOWN Submenu ---
    builder.add("Markdown", "PrettifyMarkdownTable" , ApplyFormatting.Bind(PrettifyMarkdownTable, "replace"))

    ; --- OTHER Submenu ---
    builder.add("Other", "AlignByDelimiter"      , ApplyFormatting.Bind(AlignByDelimiter, "replace"))
    builder.add("Other", "DeduplicateKeepOrder"  , ApplyFormatting.Bind(DeduplicateKeepOrder, "replace"))
    builder.add("Other", "NormalizeQurlyQuotes"  , ApplyFormatting.Bind(NormalizeQurlyQuotes, "replace"))
    builder.add("Other", "SortAndDeduplicate"    , ApplyFormatting.Bind(SortAndDeduplicate, "replace"))
    builder.add("Other", "StripEmptyLines"       , ApplyFormatting.Bind(StripEmptyLines, "replace"))
    builder.add("Other", "WrapInCodeBlock"       , ApplyFormatting.Bind(WrapInCodeBlock, "replace"))
}

CopySelection(timeout := 1000) {
    old := A_Clipboard
    A_Clipboard := ""
    start := A_TickCount

    Loop {
        Send "{Blind}{Ctrl up}{Shift up}{Alt up}"
        Sleep 30
        SendInput "^c"

        if ClipWait(0.1, true) {
            if A_Clipboard != "" && A_Clipboard != old {
                stable := A_Clipboard
                Sleep 30
                if A_Clipboard = stable {
                    Send "{Blind}{Ctrl up}{Shift up}{Alt up}"
                    return A_Clipboard
                }
            }
        }

        if (A_TickCount - start > timeout)
            break
    }
    return ""
}

; ======================================================
; FORMAT WRAPPER
; ======================================================

ApplyFormatting(fns, mode := "replace", ItemName:="", ItemPos:="", Parent:="") {
    if (fns is Func)
        fns := [fns]

    ClipSaved := A_Clipboard
    text := CopySelection()

    if text = ""
        return

    text := StrReplace(text, "`r")
    result := text

    for fn in fns {
        result := fn(result)
        if result = false || result = ""
            goto Restore
    }

    ; ======================================================
    ; EXECUTE WORKFLOW STRATEGY
    ; ======================================================
    switch mode {
        case "replace":
            A_Clipboard := result
            if ClipWait(0.5, true) {
                Sleep 30
                Send "^v"
                Sleep 100 
            }
            A_Clipboard := ClipSaved

        case "answerBelow":
            A_Clipboard := result
            if ClipWait(0.5, true) {
                Sleep 30
                Send "{End}{Enter 2}^v"
                Sleep 100
            }
            A_Clipboard := ClipSaved

        case "copyResult":
            A_Clipboard := result

        case "pasteAndKeep":
            A_Clipboard := result
            if ClipWait(0.5, true) {
                Sleep 30
                Send "^v"
                Sleep 100
            }

        case "clipboardAppend":
            A_Clipboard := ClipSaved "`n" result

        case "preview":
            ToolTip(SubStr(result, 1, 800) . (StrLen(result) > 800 ? "`n...[Truncated]..." : ""))
            SetTimer(() => ToolTip(), -3500)
            A_Clipboard := ClipSaved

        case "insertAbove":
            A_Clipboard := result
            if ClipWait(0.5, true) {
                Sleep 30
                Send "{Home}{Enter}{Up}^v"
                Sleep 100
            }
            A_Clipboard := ClipSaved
        default:
            ; Fallback structural safety check
            A_Clipboard := ClipSaved
    }
    LogToFile(text, result)
Restore:
    return
}

LogToFile(selectionText, outputText, filename := "format_history.log") {
    ; Construct your exact structural formatting layout block
    logBlock := "`n" 
            . FormatTime(, "yyyy-MM-dd HH:mm:ss") "`n"
            . "====================`n"
            . "selection:`n" selectionText "`n`n"
            . "--------------------------`n"
            . "output:`n" outputText "`n"
    
    ; Append the block to the file safely using UTF-8 encoding
    FileAppend(logBlock, filename, "UTF-8")
}

; ======================================================
; HELPER FUNCTIONS: PROTECT / RESTORE / JOIN
; ======================================================

Protect(text, pattern, store, tag) {
    pos := 1
    while RegExMatch(text, pattern, &m, pos) {
        store.Push(m[0])
        placeholder := "§§" tag store.Length "§§"
        text := SubStr(text, 1, m.Pos - 1) . placeholder . SubStr(text, m.Pos + StrLen(m[0]))
        pos := m.Pos + StrLen(placeholder)
    }
    return text
}

Restore(text, store, tag) {
    for i, v in store
        text := StrReplace(text, "§§" tag i "§§", v)
    return text
}

JoinArray(sep, arr) {
    out := ""
    for i, v in arr {
        if i > 1
            out .= sep
        out .= v
    }
    return out
}

; ======================================================
; TEXT PROCESSING FUNCTIONS
; ======================================================

ExtractEmails(text) {
    emails := Map()
    pattern := "(?i)\b[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}\b"
    pos := 1

    while pos := RegExMatch(text, pattern, &m, pos) {
        email := StrLower(m[0])
        emails[email] := true
        pos += m.Len
    }

    output := ""
    for email in emails
        output .= email "`n"

    return RTrim(output, "`n")
}

RemoveSentenceBreaks(text) {
    protected := [] 
    text := Protect(text, "(?m)^\s*(?:\d+[.)]|[-•–*])\s+.*$", protected, "LIST")
    text := Protect(text, "(?m)(?:^\|.*\|\R)+", protected, "TABLE")

    text := RegExReplace(text, "([^\r\n.!?;·])\n(?!\n|\s*(?:[-•–*]|\d+[.)]|\|))", "$1 ")

    text := Restore(text, protected, "LIST")
    text := Restore(text, protected, "TABLE")

    return text
}

SentencePerLine(text) {
    global __codeBlocks, __tables, __urls, __lists

    __codeBlocks := []
    __tables := []
    __urls := []
    __lists := []

    text := Protect(text, "(?s)\x60{3}.*?\x60{3}", __codeBlocks, "CODE")
    text := Protect(text, "(?m)(?:^\|.*\|\R)+", __tables, "TABLE")
    text := Protect(text, "https?://[^\s\)\]\}]+", __urls, "URL")
    text := Protect(text, "(?m)^\s*(?:\d+[.)]|[-•–*])\s+.*$", __lists, "LIST")

    text := RegExReplace(text, "[ \t]+", " ")
    text := RemoveSentenceBreaks(text)
    text := RegExReplace(text, "([.!?;·])([^\S\r\n]+)", "$1`n")
    text := RegExReplace(text, "`n{2,}", "`n`n") 

    text := Restore(text, __lists, "LIST")
    text := Restore(text, __urls, "URL")
    text := Restore(text, __tables, "TABLE")
    text := Restore(text, __codeBlocks, "CODE")

    return text
}

flatListToTable(text, Delimiters := "", MaxColumns := "", MergeOverflow := true, DetectHeader := false) {
    if Delimiters = "" {
        d := InputBox("Enter delimiters (multiple allowed):", "Delimiters", , ":")
        if d.Result != "OK"
            return ""
        Delimiters := d.Value
    }

    if MaxColumns = "" {
        c := InputBox("Maximum number of columns?", "Columns", , "2")
        if c.Result != "OK"
            return ""
        MaxColumns := c.Value + 0
    }

    delimRegex := "[" RegExReplace(Delimiters, "([][\\.^$*+?(){}|])", "\$1") "]"
    lines := StrSplit(text, "`n")
    table := []
    maxCols := 0

    for _, line in lines {
        line := Trim(line)
        if line = ""
            continue

        line := RegExReplace(line, "^\s*(?:[-•–*]|\d+[.)])\s*", "")
        line := StrReplace(line, "**")
        line := StrReplace(line, "__")

        parts := []
        pos := 1

        while pos <= StrLen(line) {
            if RegExMatch(line, delimRegex, &m, pos) {
                parts.Push(Trim(SubStr(line, pos, m.Pos - pos)))
                pos := m.Pos + 1
            } else {
                parts.Push(Trim(SubStr(line, pos)))
                break
            }
        }

        if parts.Length > MaxColumns {
            if MergeOverflow {
                merged := ""
                Loop parts.Length - MaxColumns + 1 {
                    idx := MaxColumns - 1 + A_Index
                    merged .= (merged = "" ? "" : " ") parts[idx]
                }

                tmp := []
                Loop MaxColumns - 1
                    tmp.Push(parts[A_Index])
                tmp.Push(merged)
                parts := tmp
            } else {
                tmp := []
                Loop MaxColumns
                    tmp.Push(parts[A_Index])
                parts := tmp
            }
        }

        while parts.Length < MaxColumns
            parts.Push("")

        table.Push(parts)
        maxCols := Max(maxCols, parts.Length)
    }

    if table.Length = 0
        return ""

    if DetectHeader = ""
        DetectHeader := true

    md := "|"

    if DetectHeader {
        header := table.RemoveAt(1)
        md .= JoinArray(" | ", header) " |`n|"
    } else {
        Loop maxCols
            md .= " Column " A_Index " |"
        md .= "`n|"
    }

    Loop maxCols
        md .= "--------|"
    md .= "`n"

    for _, row in table
        md .= "| " JoinArray(" | ", row) " |`n"

    return md
}

indentedListToTable(listText, MaxColumns := "") {
    lines := StrSplit(listText, "`n")
    table := []
    maxCols := 0
    currentRow := ""

    for _, line in lines {
        if line = "" || RegExMatch(line, "^\s*$")
            continue

        ; Matches top-level bullets (zero leading indentation)
        if RegExMatch(line, "^[-*•]\s+(.*)$", &m) {
            if (currentRow)
                table.Push(currentRow)
            currentRow := [Trim(m[1], " `t|")]
        }
        ; Matches indented sub-level bullets
        else if RegExMatch(line, "^\s+[-*•]\s+(.*)$", &m) {
            if (currentRow) {
                currentRow.Push(Trim(m[1], " `t|"))
            }
        }
    }
    if (currentRow)
        table.Push(currentRow)

    if table.Length = 0
        return ""

    for _, row in table
        maxCols := Max(maxCols, row.Length)

    if MaxColumns = "" {
        temp := InputBox("Maximum columns (top + children)? Natural max found: " maxCols, "Max Columns", , maxCols)
        if temp.Result != "OK"
            return ""
        MaxColumns := temp.Value + 0
    }

    for _, row in table {
        while row.Length < MaxColumns
            row.Push("")
    }

    md := "|"
    Loop MaxColumns
        md .= " Column " A_Index " |"
    md .= "`n|"
    Loop MaxColumns
        md .= "--------|"
    md .= "`n"

    for _, row in table
        md .= "| " JoinArray(" | ", row) " |`n"

    return md
}

TableToFlatList(text, colSeparator := " | ") {
    rows := StrSplit(text, "`n")
    out := ""

    for _, row in rows {
        row := Trim(row)
        if row = ""
            continue

        if RegExMatch(row, "^\s*\|?\s*-{3,}\s*(\|\s*-{3,}\s*)*\|?\s*$")
            continue

        if InStr(row, "|") {
            cols := StrSplit(RegExReplace(row, "^\||\|$"), "|")
        } else {
            cols := StrSplit(row, ",")
        }

        for i, v in cols
            cols[i] := Trim(v)

        if cols.Length = 0
            continue

        out .= "- " JoinArray(colSeparator, cols) "`n"
    }

    return out
}

TableToIndentedList(tableText) {
    rows := StrSplit(tableText, "`n")
    out := ""

    for _, row in rows {
        row := Trim(row)
        if row = ""
            continue

        if RegExMatch(row, "^\s*\|[-\s|]+\|\s*$")
            continue

        if InStr(row, "|")
            cols := StrSplit(RegExReplace(row, "^\||\|$"), "|")
        else
            cols := StrSplit(row, ",")

        for i, v in cols
            cols[i] := Trim(v)

        if cols.Length = 0
            continue

        out .= "- " cols[1] "`n"

        for i, v in cols
            if i > 1 && v != ""
                out .= "  - " v "`n"
    }

    return out
}

JSONToIndentedList(jsonText) {
    obj := JSON.Load(jsonText)
    if !IsObject(obj)
        return ""

    out := ""
    for parent, children in obj {
        out .= "- " parent "`n"
        if IsObject(children)
            for _, child in children
                out .= "  - " child "`n"
    }
    return out
}

indentedListToJSON(text) {
    rows := StrSplit(text, "`n")
    result := Map() 
    parent := ""

    for _, line in rows {
        line := Trim(line)
        if line = ""
            continue

        if RegExMatch(line, "^\s*- ") {
            parent := RegExReplace(line, "^\s*-\s*", "")
            result[parent] := []
            continue
        }

        if parent != "" && RegExMatch(line, "^\s{2,}- ") {
            child := RegExReplace(line, "^\s{2,}-\s*", "")
            result[parent].Push(child)
        }
    }

    return JSON.Dump(result)
}

JSONToTable(jsonText) {
    obj := JSON.Load(jsonText)
    if !IsObject(obj)
        return ""

    ; Dynamic wrap if string represents a flat JSON Object rather than an Array
    if (obj is Map) {
        tmp := []
        tmp.Push(obj)
        obj := tmp
    }

    if (obj.Length = 0 || !IsObject(obj[1]))
        return ""

    headers := []
    for key, _ in obj[1]
        headers.Push(key)

    md := "| " JoinArray(" | ", headers) " |`n|"
    Loop headers.Length
        md .= "--------|"
    md .= "`n"

    for _, rowObj in obj {
        cols := []
        for _, key in headers
            cols.Push(rowObj.Has(key) ? rowObj[key] : "") 
        md .= "| " JoinArray(" | ", cols) " |`n"
    }
    return md
}

TableToJSON(text) {
    rows := StrSplit(text, "`n")
    header := []
    outArray := []

    for _, row in rows {
        row := Trim(row)
        if row = "" || RegExMatch(row, "^\s*\|[-\s|]+\|\s*$")
            continue

        if header.Length = 0 {
            if InStr(row, "|")
                header := StrSplit(RegExReplace(row, "^\||\|$"), "|")
            else
                header := StrSplit(row, ",")
            for i, v in header
                header[i] := Trim(v)
            continue
        }

        if InStr(row, "|")
            cols := StrSplit(RegExReplace(row, "^\||\|$"), "|")
        else
            cols := StrSplit(row, ",")
        
        obj := Map() 
        for i, key in header {
            val := (i <= cols.Length) ? Trim(cols[i]) : ""
            obj[key] := val
        }
        outArray.Push(obj)
    }

    return JSON.Dump(outArray)
}

SortAndDeduplicate(text) {
    lines := StrSplit(text, "`n")
    uniqueMap := Map()
    sortedArray := []
    
    for _, line in lines {
        cleaned := Trim(line, "`r`n ")
        if cleaned != "" && !uniqueMap.Has(cleaned) {
            uniqueMap[cleaned] := true
            sortedArray.Push(cleaned)
        }
    }
    
    ; Internal alpha sorting algorithm
    for i in [1, sortedArray.Length] {
        Loop sortedArray.Length - 1 {
            idx := A_Index
            if (StrCompare(sortedArray[idx], sortedArray[idx+1]) > 0) {
                temp := sortedArray[idx]
                sortedArray[idx] := sortedArray[idx+1]
                sortedArray[idx+1] := temp
            }
        }
    }
    
    return JoinArray("`n", sortedArray)
}

PrettifyMarkdownTable(text) {
    lines := StrSplit(text, "`n")
    tableData := []
    colWidths := []

    ; First Pass: Parse rows and calculate max character width per column
    for _, line in lines {
        line := Trim(line)
        if line = ""
            continue
        
        ; Safely detect divider rows (lines containing only spaces, pipes, dashes, or alignment colons)
        isDivider := RegExMatch(RegExReplace(line, "[\s|:-]"), "^$")
        
        ; Split columns and strip outer pipes
        cols := StrSplit(RegExReplace(line, "^\||\|$"), "|")
        rowCells := []
        
        for i, cell in cols {
            cell := Trim(cell)
            rowCells.Push(cell)
            
            ; Only calculate column widths from actual text rows, not the divider lines
            if !isDivider {
                if (colWidths.Length < i)
                    colWidths.Push(Max(StrLen(cell), 3)) ; Minimum width of 3 for clean looks
                else
                    colWidths[i] := Max(colWidths[i], StrLen(cell))
            }
        }
        tableData.Push({cells: rowCells, isDivider: isDivider})
    }

    if tableData.Length = 0
        return ""

    ; Second Pass: Rebuild the table using computed column widths
    out := ""
    for _, rowObj in tableData {
        rowStr := "|"
        for colIndex, cell in rowObj.cells {
            ; Fallback to a minimum width of 3 if a row has mismatched column counts
            width := (colIndex <= colWidths.Length) ? colWidths[colIndex] : 3
            
            if rowObj.isDivider {
                ; Loop to generate a clean string of dashes matching the column width
                dashes := ""
                Loop width
                    dashes .= "-"
                rowStr .= " " dashes " |"
            } else {
                ; Left-align standard text cells with spaces using valid AHK v2 syntax
                rowStr .= " " Format("{:-" width "}", cell) " |"
            }
        }
        out .= rowStr "`n"
    }
    return RTrim(out, "`n")
}

DeduplicateKeepOrder(text) {
    seen := Map()
    outArray := []
    lines := StrSplit(text, "`n")
    
    for _, line in lines {
        cleaned := Trim(line, "`r ")
        if cleaned != "" && !seen.Has(cleaned) {
            seen[cleaned] := true
            outArray.Push(line) ; keeps original formatting/newlines
        }
    }
    return JoinArray("`n", outArray)
}

AlignByDelimiter(text) {
    ib := InputBox("Enter character to align by (e.g., =, :, |):", "Align Columns", , "=")
    if ib.Result != "OK" || ib.Value == ""
        return text
    
    delim := ib.Value
    lines := StrSplit(text, "`n")
    maxPos := 0
    parsedLines := []
    
    for _, line in lines {
        line := Trim(line, "`r")
        pos := InStr(line, delim)
        if pos {
            leftSide := RTrim(SubStr(line, 1, pos - 1))
            rightSide := LTrim(SubStr(line, pos + StrLen(delim)))
            maxPos := Max(maxPos, StrLen(leftSide))
            parsedLines.Push({left: leftSide, right: rightSide, original: line, hasDelim: true})
        } else {
            parsedLines.Push({original: line, hasDelim: false})
        }
    }
    
    out := ""
    for _, item in parsedLines {
        if item.hasDelim {
            ; Pad the left side dynamically to align the delimiters
            paddedLeft := Format("{:-" maxPos "}", item.left)
            out .= paddedLeft " " delim " " item.right "`n"
        } else {
            out .= item.original "`n"
        }
    }
    return RTrim(out, "`n")
}

StripEmptyLines(text) {
    lines := StrSplit(text, "`n")
    out := []
    
    for _, line in lines {
        if Trim(line, "`r`n `t") != ""
            out.Push(Trim(line, "`r"))
    }
    return JoinArray("`n", out)
}

WrapInCodeBlock(text) {
    ib := InputBox("Enter language syntax label (e.g. ahk, sql, json, md):", "Code Block Wrapper", , "ahk")
    if ib.Result != "OK"
        return text
        
    lang := ib.Value
    return "``````" lang "`n" RTrim(text, "`r`n") "`n``````"
}

NormalizeQurlyQuotes(text) {
    out := text
    out := StrReplace(out, "“", '"')
    out := StrReplace(out, "”", '"')
    out := StrReplace(out, "‘", "'")
    out := StrReplace(out, "’", "'")
    out := StrReplace(out, "—", "--") ; Converts em-dashes
    return out
}

