; ======================================================
; formatExtra.ahk — additional FormatSelection transformers
; Requires helpers from formatSelection.ahk (_mapLines, _splitLines,
; _prompt, JoinArray, NormalizeNewlines, ParseTableRows, BuildMarkdownTable,
; _parseCsvRows, _rowsToCsv, _detectCsvDelim, JSON)
; ======================================================

; ---------- shared helpers ----------

_splitWordsForCase(text) {
    t := Trim(NormalizeNewlines(text))
    if t = ""
        return []
    ; Insert split points at camelCase boundaries, then split on separators
    t := RegExReplace(t, "([a-z0-9])([A-Z])", "$1 $2")
    t := RegExReplace(t, "([A-Z]+)([A-Z][a-z])", "$1 $2")
    t := RegExReplace(t, "[_\-.]+", " ")
    t := RegExReplace(t, "\s+", " ")
    words := []
    for _, w in StrSplit(Trim(t), " ") {
        if w != ""
            words.Push(w)
    }
    return words
}

_joinCaseWords(words, style) {
    if words.Length = 0
        return ""
    out := ""
    switch style {
        case "camel":
            for i, w in words {
                wl := StrLower(w)
                out .= (i = 1) ? wl : StrUpper(SubStr(wl, 1, 1)) SubStr(wl, 2)
            }
        case "pascal":
            for _, w in words {
                wl := StrLower(w)
                out .= StrUpper(SubStr(wl, 1, 1)) SubStr(wl, 2)
            }
        case "snake":
            parts := []
            for _, w in words
                parts.Push(StrLower(w))
            out := JoinArray("_", parts)
        case "kebab":
            parts := []
            for _, w in words
                parts.Push(StrLower(w))
            out := JoinArray("-", parts)
        case "constant":
            parts := []
            for _, w in words
                parts.Push(StrUpper(w))
            out := JoinArray("_", parts)
        case "dot":
            parts := []
            for _, w in words
                parts.Push(StrLower(w))
            out := JoinArray(".", parts)
        default:
            out := JoinArray(" ", words)
    }
    return out
}

_caseMapLines(text, style) {
    cb(line, *) {
        if Trim(line) = ""
            return line
        return _joinCaseWords(_splitWordsForCase(line), style)
    }
    return _mapLines(text, cb)
}

_utf8Bytes(str) {
    ; Return Buffer of UTF-8 bytes (no NUL terminator required for Crypt APIs length)
    buf := Buffer(StrPut(str, "UTF-8"))
    StrPut(str, buf, "UTF-8")
    ; StrPut includes null; Crypt length should exclude trailing NUL
    return {buf: buf, len: buf.Size - 1}
}

_utf8FromBytes(buf, len) {
    return StrGet(buf, len, "UTF-8")
}

_base64Encode(str) {
    u := _utf8Bytes(str)
    if u.len <= 0
        return ""
    ; CRYPT_STRING_BASE64 = 1
    needed := 0
    DllCall("crypt32\CryptBinaryToStringW", "ptr", u.buf, "uint", u.len, "uint", 1
        , "ptr", 0, "uint*", &needed)
    if needed <= 1
        return ""
    out := Buffer(needed * 2)
    if !DllCall("crypt32\CryptBinaryToStringW", "ptr", u.buf, "uint", u.len, "uint", 1
        , "ptr", out, "uint*", &needed)
        return ""
    s := StrGet(out, "UTF-16")
    return RegExReplace(s, "[\r\n]+", "")
}

_base64Decode(b64) {
    b64 := RegExReplace(Trim(b64), "\s+", "")
    if b64 = ""
        return ""
    ; CRYPT_STRING_BASE64 = 1
    needed := 0
    DllCall("crypt32\CryptStringToBinaryW", "wstr", b64, "uint", 0, "uint", 1
        , "ptr", 0, "uint*", &needed, "ptr", 0, "ptr", 0)
    if needed = 0
        return ""
    buf := Buffer(needed)
    if !DllCall("crypt32\CryptStringToBinaryW", "wstr", b64, "uint", 0, "uint", 1
        , "ptr", buf, "uint*", &needed, "ptr", 0, "ptr", 0)
        return ""
    return _utf8FromBytes(buf, needed)
}

_htmlEntityEncodeMap() {
    return Map(
        "&", "&amp;",
        "<", "&lt;",
        ">", "&gt;",
        '"', "&quot;",
        "'", "&#39;"
    )
}

_htmlEntityDecodeMap() {
    return Map(
        "&amp;", "&",
        "&lt;", "<",
        "&gt;", ">",
        "&quot;", '"',
        "&apos;", "'",
        "&#39;", "'",
        "&nbsp;", " "
    )
}

_greekTonosMap() {
    return Map(
        "ά","α", "έ","ε", "ή","η", "ί","ι", "ό","ο", "ύ","υ", "ώ","ω",
        "Ά","Α", "Έ","Ε", "Ή","Η", "Ί","Ι", "Ό","Ο", "Ύ","Υ", "Ώ","Ω",
        "ϊ","ι", "ΐ","ι", "ϋ","υ", "ΰ","υ", "Ϊ","Ι", "Ϋ","Υ"
    )
}

_latinToGreekDigraphs() {
    ; ordered longest-first for replacement
    return [
        ["th","θ"], ["Th","Θ"], ["TH","Θ"],
        ["ch","χ"], ["Ch","Χ"], ["CH","Χ"],
        ["ps","ψ"], ["Ps","Ψ"], ["PS","Ψ"],
        ["ph","φ"], ["Ph","Φ"], ["PH","Φ"]
    ]
}

_latinToGreekChars() {
    return Map(
        "a","α", "A","Α",
        "b","β", "B","Β",
        "g","γ", "G","Γ",
        "d","δ", "D","Δ",
        "e","ε", "E","Ε",
        "z","ζ", "Z","Ζ",
        "i","ι", "I","Ι",
        "k","κ", "K","Κ",
        "l","λ", "L","Λ",
        "m","μ", "M","Μ",
        "n","ν", "N","Ν",
        "x","ξ", "X","Ξ",
        "o","ο", "O","Ο",
        "p","π", "P","Π",
        "r","ρ", "R","Ρ",
        "s","σ", "S","Σ",
        "t","τ", "T","Τ",
        "y","υ", "Y","Υ",
        "f","φ", "F","Φ",
        "v","β", "V","Β",
        "u","ου", "U","ΟΥ",
        "w","ω", "W","Ω",
        "h","η", "H","Η",
        "c","κ", "C","Κ",
        "j","τζ", "J","ΤΖ",
        "q","κ", "Q","Κ"
    )
}

_greeklishToGreekMap() {
    return Map(
        "th","θ", "ps","ψ", "ch","χ", "ph","φ",
        "8","θ", "3","ε", "0","ο", "1","ι", "9","η",
        "w","ω", "h","η", "y","υ", "u","ου",
        "ks","ξ", "x","ξ"
    )
}

_naturalCompare(a, b) {
    ; Compare strings with numeric awareness
    pa := 1, pb := 1
    la := StrLen(a), lb := StrLen(b)
    while pa <= la || pb <= lb {
        if RegExMatch(SubStr(a, pa), "^(\d+)", &ma) && RegExMatch(SubStr(b, pb), "^(\d+)", &mb) {
            na := Integer(ma[1]), nb := Integer(mb[1])
            if na != nb
                return na < nb ? -1 : 1
            pa += StrLen(ma[1]), pb += StrLen(mb[1])
            continue
        }
        ca := pa <= la ? SubStr(a, pa, 1) : ""
        cb := pb <= lb ? SubStr(b, pb, 1) : ""
        cmp := StrCompare(ca, cb)
        if cmp != 0
            return cmp
        pa++, pb++
    }
    return 0
}

_sortLinesCustom(text, cmpFn) {
    lines := _splitLines(text)
    n := lines.Length
    Loop n - 1 {
        i := A_Index
        Loop n - i {
            j := A_Index
            if cmpFn(lines[j], lines[j + 1]) > 0 {
                tmp := lines[j]
                lines[j] := lines[j + 1]
                lines[j + 1] := tmp
            }
        }
    }
    return JoinArray("`n", lines)
}

_reverseString(s) {
    out := ""
    Loop Parse s
        out := A_LoopField . out
    return out
}

_arabicToRoman(n) {
    n := Integer(n)
    if n < 1 || n > 3999
        return ""
    vals := [1000,900,500,400,100,90,50,40,10,9,5,4,1]
    syms := ["M","CM","D","CD","C","XC","L","XL","X","IX","V","IV","I"]
    out := ""
    for i, v in vals {
        while n >= v {
            out .= syms[i]
            n -= v
        }
    }
    return out
}

_romanToArabic(s) {
    s := StrUpper(Trim(s))
    if s = "" || !RegExMatch(s, "^[MDCLXVI]+$")
        return ""
    rmap := Map("M",1000,"D",500,"C",100,"L",50,"X",10,"V",5,"I",1)
    total := 0
    i := 1
    len := StrLen(s)
    while i <= len {
        cur := rmap[SubStr(s, i, 1)]
        nxt := i < len ? rmap[SubStr(s, i + 1, 1)] : 0
        if nxt > cur {
            total += nxt - cur
            i += 2
        } else {
            total += cur
            i++
        }
    }
    return total
}

_extractAllNumbers(text) {
    nums := []
    pos := 1
    while pos := RegExMatch(text, "-?\d+(?:\.\d+)?", &m, pos) {
        nums.Push(Number(m[0]))
        pos += m.Len
    }
    return nums
}

; ======================================================
; CASE
; ======================================================

ToCamelCase(text) => _caseMapLines(text, "camel")
ToPascalCase(text) => _caseMapLines(text, "pascal")
ToSnakeCase(text) => _caseMapLines(text, "snake")
ToKebabCase(text) => _caseMapLines(text, "kebab")
ToConstantCase(text) => _caseMapLines(text, "constant")
ToDotCase(text) => _caseMapLines(text, "dot")

CamelToSnake(text) {
    cb(line, *) {
        t := Trim(line)
        if t = ""
            return line
        t := RegExReplace(t, "([a-z0-9])([A-Z])", "$1_$2")
        t := RegExReplace(t, "([A-Z]+)([A-Z][a-z])", "$1_$2")
        return StrLower(t)
    }
    return _mapLines(text, cb)
}

SnakeToCamel(text) {
    cb(line, *) {
        t := Trim(line)
        if t = ""
            return line
        return _joinCaseWords(StrSplit(t, "_"), "camel")
    }
    return _mapLines(text, cb)
}

ToggleCamelSnake(text) {
    cb(line, *) {
        t := Trim(line)
        if t = ""
            return line
        if InStr(t, "_")
            return _joinCaseWords(StrSplit(t, "_"), "camel")
        if RegExMatch(t, "[a-z][A-Z]")
            return CamelToSnake(t)
        return ToSnakeCase(t)
    }
    return _mapLines(text, cb)
}

CapitalizeWords(text) {
    cb(line, *) {
        if Trim(line) = ""
            return line
        words := StrSplit(RegExReplace(Trim(line), "\s+", " "), " ")
        out := []
        for _, w in words {
            if w = ""
                continue
            out.Push(StrUpper(SubStr(w, 1, 1)) StrLower(SubStr(w, 2)))
        }
        return JoinArray(" ", out)
    }
    return _mapLines(text, cb)
}

LowerFirst(text) {
    t := RTrim(text, "`r`n")
    if t = ""
        return text
    return StrLower(SubStr(t, 1, 1)) SubStr(t, 2)
}

UpperFirst(text) {
    t := RTrim(text, "`r`n")
    if t = ""
        return text
    return StrUpper(SubStr(t, 1, 1)) SubStr(t, 2)
}

; ======================================================
; FIND
; ======================================================

FindReplace(text) {
    find := _prompt("Find", "", "Literal text to find:")
    if find = ""
        return ""
    repl := InputBox("Replacement text:", "Replace with", , "")
    if repl.Result != "OK"
        return ""
    return StrReplace(text, find, repl.Value)
}

FindReplaceAllPrompt(text) {
    pairs := _prompt("Multi replace", "old=>new", "One pair per line: old=>new")
    if pairs = ""
        return ""
    out := text
    for _, line in _splitLines(pairs) {
        line := Trim(line)
        if line = "" || !InStr(line, "=>")
            continue
        p := InStr(line, "=>")
        old := SubStr(line, 1, p - 1)
        newv := SubStr(line, p + 2)
        out := StrReplace(out, old, newv)
    }
    return out
}

SurroundSelection(text) {
    leftIb := InputBox("Text to prepend:", "Left wrapper", , "(")
    if leftIb.Result != "OK"
        return ""
    rightIb := InputBox("Text to append:", "Right wrapper", , ")")
    if rightIb.Result != "OK"
        return ""
    return leftIb.Value RTrim(text, "`r`n") rightIb.Value
}

RemoveBetween(text) {
    start := _prompt("Start delimiter", "<!--", "Start delimiter:")
    if start = ""
        return ""
    endd := _prompt("End delimiter", "-->", "End delimiter:")
    if endd = ""
        return ""
    mode := _prompt("Inclusive?", "yes", "Remove delimiters too? yes/no:")
    inclusive := (StrLower(mode) != "no")
    out := text
    Loop {
        p1 := InStr(out, start)
        if !p1
            break
        p2 := InStr(out, endd, false, p1 + StrLen(start))
        if !p2
            break
        if inclusive
            out := SubStr(out, 1, p1 - 1) SubStr(out, p2 + StrLen(endd))
        else
            out := SubStr(out, 1, p1 + StrLen(start) - 1) SubStr(out, p2)
    }
    return out
}

KeepBetween(text) {
    start := _prompt("Start delimiter", "[", "Start delimiter:")
    if start = ""
        return ""
    endd := _prompt("End delimiter", "]", "End delimiter:")
    if endd = ""
        return ""
    p1 := InStr(text, start)
    if !p1
        return ""
    p2 := InStr(text, endd, false, p1 + StrLen(start))
    if !p2
        return ""
    return SubStr(text, p1 + StrLen(start), p2 - p1 - StrLen(start))
}

ReplaceWhitespaceWith(text) {
    ib := InputBox("Replace each whitespace run with:", "Replacement", , "_")
    if ib.Result != "OK"
        return ""
    return RegExReplace(text, "\s+", ib.Value)
}

CollapseRepeatedChars(text) {
    ch := _prompt("Character", "", "Character to collapse (blank = any repeated char):")
    if ch = "" {
        return RegExReplace(text, "(.)\1{2,}", "$1$1")
    }
    esc := RegExReplace(ch, "([\\.\*\?\+\(\)\[\]\{\}\|\^\$])", "\$1")
    return RegExReplace(text, esc "{2,}", ch)
}

TabsToSpaces(text) {
    n := _prompt("Tab width", "4", "Spaces per tab:")
    if n = ""
        return ""
    n := Integer(n)
    if n < 1
        n := 4
    sp := ""
    Loop n
        sp .= " "
    return StrReplace(text, "`t", sp)
}

SpacesToTabs(text) {
    n := _prompt("Tab width", "4", "Spaces that equal one tab:")
    if n = ""
        return ""
    n := Integer(n)
    if n < 1
        n := 4
    sp := ""
    Loop n
        sp .= " "
    return StrReplace(text, sp, "`t")
}

; ======================================================
; ENCODE
; ======================================================

Base64Encode(text) => _base64Encode(RTrim(text, "`r`n"))
Base64Decode(text) => _base64Decode(RTrim(text, "`r`n"))

HexEncode(text) {
    u := _utf8Bytes(RTrim(text, "`r`n"))
    out := ""
    Loop u.len {
        out .= Format("{:02x}", NumGet(u.buf, A_Index - 1, "UChar"))
    }
    return out
}

HexDecode(text) {
    hex := RegExReplace(Trim(text), "\s+", "")
    if !RegExMatch(hex, "i)^[0-9a-f]*$") || Mod(StrLen(hex), 2)
        return ""
    len := StrLen(hex) // 2
    buf := Buffer(len)
    Loop len {
        NumPut("UChar", Integer("0x" SubStr(hex, (A_Index - 1) * 2 + 1, 2)), buf, A_Index - 1)
    }
    return _utf8FromBytes(buf, len)
}

UnicodeEscape(text) {
    out := ""
    Loop Parse RTrim(text, "`r`n") {
        cp := Ord(A_LoopField)
        if cp < 128 && cp >= 32 && A_LoopField != "\" && A_LoopField != '"'
            out .= A_LoopField
        else
            out .= "\u" Format("{:04x}", cp)
    }
    return out
}

UnicodeUnescape(text) {
    t := RTrim(text, "`r`n")
    pos := 1
    while RegExMatch(t, "\\u([0-9a-fA-F]{4})", &m, pos) {
        t := SubStr(t, 1, m.Pos - 1) Chr(Integer("0x" m[1])) SubStr(t, m.Pos + m.Len)
        pos := m.Pos + 1
    }
    return t
}

HtmlEntitiesEncode(text) {
    m := _htmlEntityEncodeMap()
    out := ""
    Loop Parse text {
        ch := A_LoopField
        out .= m.Has(ch) ? m[ch] : ch
    }
    return out
}

HtmlEntitiesDecode(text) {
    out := text
    for ent, ch in _htmlEntityDecodeMap()
        out := StrReplace(out, ent, ch)
    ; numeric &#NNN; and &#xHH;
    pos := 1
    while RegExMatch(out, "&#(\d+);", &m, pos) {
        out := SubStr(out, 1, m.Pos - 1) Chr(Integer(m[1])) SubStr(out, m.Pos + m.Len)
        pos := m.Pos + 1
    }
    pos := 1
    while RegExMatch(out, "&#x([0-9a-fA-F]+);", &m, pos) {
        out := SubStr(out, 1, m.Pos - 1) Chr(Integer("0x" m[1])) SubStr(out, m.Pos + m.Len)
        pos := m.Pos + 1
    }
    return out
}

DecodeHtmlEntities(text) => HtmlEntitiesDecode(text)

Rot13(text) {
    out := ""
    Loop Parse text {
        c := A_LoopField
        o := Ord(c)
        if o >= 65 && o <= 90
            out .= Chr(Mod(o - 65 + 13, 26) + 65)
        else if o >= 97 && o <= 122
            out .= Chr(Mod(o - 97 + 13, 26) + 97)
        else
            out .= c
    }
    return out
}

EscapeBackslashes(text) => StrReplace(text, "\", "\\")
UnescapeBackslashes(text) => StrReplace(text, "\\", "\")

; ======================================================
; HTML
; ======================================================

StripHtmlTags(text) {
    t := RegExReplace(text, "(?s)<script[^>]*>.*?</script>", "")
    t := RegExReplace(t, "(?s)<style[^>]*>.*?</style>", "")
    t := RegExReplace(t, "<[^>]+>", "")
    return HtmlEntitiesDecode(t)
}

WrapHtmlTag(text) {
    tag := _prompt("HTML tag", "div", "Tag name (no brackets):")
    if tag = ""
        return ""
    tag := RegExReplace(tag, "[^A-Za-z0-9:-]", "")
    if tag = ""
        return ""
    return "<" tag ">" RTrim(text, "`r`n") "</" tag ">"
}

WrapHtmlTagAttr(text) {
    tag := _prompt("HTML tag", "a", "Tag name:")
    if tag = ""
        return ""
    attrsIb := InputBox("Attributes (inside opening tag):", "Attributes", , 'href=""')
    if attrsIb.Result != "OK"
        return ""
    tag := RegExReplace(tag, "[^A-Za-z0-9:-]", "")
    attrs := Trim(attrsIb.Value)
    open := attrs != "" ? "<" tag " " attrs ">" : "<" tag ">"
    return open RTrim(text, "`r`n") "</" tag ">"
}

HtmlToMarkdownLite(text) {
    t := text
    t := RegExReplace(t, "i)<h1[^>]*>(.*?)</h1>", "# $1")
    t := RegExReplace(t, "i)<h2[^>]*>(.*?)</h2>", "## $1")
    t := RegExReplace(t, "i)<h3[^>]*>(.*?)</h3>", "### $1")
    t := RegExReplace(t, "i)<strong[^>]*>(.*?)</strong>", "**$1**")
    t := RegExReplace(t, "i)<b[^>]*>(.*?)</b>", "**$1**")
    t := RegExReplace(t, "i)<em[^>]*>(.*?)</em>", "*$1*")
    t := RegExReplace(t, "i)<i[^>]*>(.*?)</i>", "*$1*")
    bt := Chr(96)
    t := RegExReplace(t, "i)<code[^>]*>(.*?)</code>", bt "$1" bt)
    t := RegExReplace(t, "i)<a[^>]*href=[`"']([^`"']+)[`"'][^>]*>(.*?)</a>", "[$2]($1)")
    t := RegExReplace(t, "i)<br\s*/?>", "`n")
    t := RegExReplace(t, "i)</p\s*>", "`n`n")
    t := RegExReplace(t, "i)<p[^>]*>", "")
    t := StripHtmlTags(t)
    return Trim(t, "`r`n")
}

MarkdownLinksToHtml(text) {
    return RegExReplace(text, "\[([^\]]+)\]\(([^)]+)\)", '<a href="$2">$1</a>')
}

ExtractHtmlAttr(text) {
    attr := _prompt("Attribute", "href", "Attribute name to extract:")
    if attr = ""
        return ""
    attr := RegExReplace(attr, "[^A-Za-z0-9:-]", "")
    seen := Map()
    out := []
    pattern := "i)\b" attr "\s*=\s*[`"']([^`"']*)[`"']"
    pos := 1
    while pos := RegExMatch(text, pattern, &m, pos) {
        if !seen.Has(m[1]) {
            seen[m[1]] := true
            out.Push(m[1])
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

MinifyHtml(text) {
    t := NormalizeNewlines(text)
    store := []
    ; Protect script / style / pre / textarea / code blocks
    t := Protect(t, "is)<(script|style|pre|textarea|code)\b[^>]*>.*?</\1>", store, "HBLK")
    t := RegExReplace(t, "<!--.*?-->", "")
    t := RegExReplace(t, ">\s+<", "><")
    t := RegExReplace(t, "\s{2,}", " ")
    t := Trim(t)
    return Restore(t, store, "HBLK")
}

PrettifyHtml(text) {
    t := NormalizeNewlines(MinifyHtml(text))
    store := []
    t := Protect(t, "is)<(script|style|pre|textarea)\b[^>]*>.*?</\1>", store, "HBLK")
    ; Insert newlines between tags
    t := RegExReplace(t, ">\s*<", ">`n<")
    voidTags := "area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr"
    indent := 0
    out := []
    for _, line in _splitLines(t) {
        line := Trim(line)
        if line = ""
            continue
        isClose := RegExMatch(line, "^</")
        isOpen := RegExMatch(line, "^<[^/!?][^>]*>$") && !RegExMatch(line, "i)^<(" voidTags ")(\s|>|/)")
        isSelf := RegExMatch(line, "/>$") || RegExMatch(line, "i)^<(" voidTags ")(\s|>|/)")
        isBoth := RegExMatch(line, "^<[^/!][^>]*>.*</[^>]+>$")
        if isClose && !isBoth
            indent := Max(indent - 1, 0)
        pad := ""
        Loop indent
            pad .= "  "
        out.Push(pad line)
        if isOpen && !isSelf && !isBoth && !isClose
            indent++
    }
    t := JoinArray("`n", out)
    return Restore(t, store, "HBLK")
}

MinifyCss(text) {
    t := NormalizeNewlines(text)
    store := []
    q := Chr(34)
    t := Protect(t, "(?s)" q "[^" q "]*" q "|'[^']*'", store, "CSTR")
    t := RegExReplace(t, "/\*.*?\*/", "")
    t := RegExReplace(t, "\s*([{};:,>+~])\s*", "$1")
    t := RegExReplace(t, "\s+", " ")
    t := Trim(t)
    return Restore(t, store, "CSTR")
}

PrettifyCss(text) {
    t := MinifyCss(text)
    store := []
    q := Chr(34)
    t := Protect(t, "(?s)" q "[^" q "]*" q "|'[^']*'", store, "CSTR")
    t := StrReplace(t, "{", "{`n")
    t := StrReplace(t, "}", "`n}`n")
    t := StrReplace(t, ";", ";`n")
    indent := 0
    out := []
    for _, line in _splitLines(t) {
        line := Trim(line)
        if line = ""
            continue
        if SubStr(line, 1, 1) = "}"
            indent := Max(indent - 1, 0)
        pad := ""
        Loop indent
            pad .= "  "
        out.Push(pad line)
        if InStr(line, "{")
            indent++
    }
    t := JoinArray("`n", out)
    t := RegExReplace(t, "`n{3,}", "`n`n")
    return Restore(t, store, "CSTR")
}

; ======================================================
; NUMBERS
; ======================================================

SumNumbers(text) {
    nums := _extractAllNumbers(text)
    if nums.Length = 0
        return "count: 0"
    sum := 0, mn := nums[1], mx := nums[1]
    for _, n in nums {
        sum += n
        mn := Min(mn, n)
        mx := Max(mx, n)
    }
    return "total: " sum "`nmin: " mn "`nmax: " mx "`ncount: " nums.Length
}

ExtractNumberStats(text) {
    nums := _extractAllNumbers(text)
    if nums.Length = 0
        return "count: 0"
    sum := 0, mn := nums[1], mx := nums[1]
    for _, n in nums {
        sum += n
        mn := Min(mn, n)
        mx := Max(mx, n)
    }
    avg := sum / nums.Length
    return "count: " nums.Length "`nsum: " sum "`nmin: " mn "`nmax: " mx "`navg: " avg
}

CalcSumOfLines(text) {
    sum := 0
    for _, line in _splitLines(text) {
        line := Trim(line)
        if RegExMatch(line, "^-?\d+(?:\.\d+)?$", &m)
            sum += Number(m[0])
    }
    return sum
}

PadNumbers(text) {
    w := _prompt("Width", "3", "Zero-pad integers to width:")
    if w = ""
        return ""
    w := Integer(w)
    out := text
    pos := 1
    while pos := RegExMatch(out, "\b(\d+)\b", &m, pos) {
        padded := Format("{:0" w "}", Integer(m[1]))
        out := SubStr(out, 1, m.Pos - 1) padded SubStr(out, m.Pos + m.Len)
        pos := m.Pos + StrLen(padded)
    }
    return out
}

IncrementNumbers(text) {
    d := _prompt("Delta", "1", "Add this amount to each integer:")
    if d = ""
        return ""
    delta := Integer(d)
    out := text
    pos := 1
    while pos := RegExMatch(out, "-?\d+", &m, pos) {
        neu := Integer(m[0]) + delta
        out := SubStr(out, 1, m.Pos - 1) neu SubStr(out, m.Pos + m.Len)
        pos := m.Pos + StrLen(neu)
    }
    return out
}

FormatThousands(text) {
    sep := _prompt("Separator", ",", "Thousands separator:")
    if sep = ""
        sep := ","
    out := text
    pos := 1
    while pos := RegExMatch(out, "-?\d{4,}", &m, pos) {
        s := m[0]
        neg := SubStr(s, 1, 1) = "-"
        if neg
            s := SubStr(s, 2)
        formatted := ""
        while StrLen(s) > 3 {
            formatted := sep SubStr(s, StrLen(s) - 2) formatted
            s := SubStr(s, 1, StrLen(s) - 3)
        }
        formatted := (neg ? "-" : "") s formatted
        out := SubStr(out, 1, m.Pos - 1) formatted SubStr(out, m.Pos + m.Len)
        pos := m.Pos + StrLen(formatted)
    }
    return out
}

StripThousandsSeparators(text) {
    ; Remove commas used as thousands separators before digits
    return RegExReplace(text, "(\d),(\d{3})\b", "$1$2")
}

LinesToNumberedMath(text) {
    out := []
    for _, line in _splitLines(text) {
        line := Trim(line)
        if RegExMatch(line, "^-?\d+(?:\.\d+)?$")
            out.Push(line)
    }
    return JoinArray("`n", out)
}

ArabicToRoman(text) {
    cb(line, *) {
        line := Trim(line)
        if RegExMatch(line, "^\d+$") {
            r := _arabicToRoman(line)
            return r = "" ? line : r
        }
        return line
    }
    return _mapLines(text, cb)
}

RomanToArabic(text) {
    cb(line, *) {
        line := Trim(line)
        a := _romanToArabic(line)
        return a = "" ? line : a
    }
    return _mapLines(text, cb)
}

BytesToHuman(text) {
    cb(line, *) {
        line := Trim(line)
        if !RegExMatch(line, "^\d+$")
            return line
        n := Number(line)
        units := ["B", "KB", "MB", "GB", "TB"]
        i := 1
        while n >= 1024 && i < units.Length {
            n /= 1024
            i++
        }
        return (i = 1 ? Integer(n) : Round(n, 1)) " " units[i]
    }
    return _mapLines(text, cb)
}

; ======================================================
; DATE
; ======================================================

NormalizeDatesIso(text) {
    hint := _prompt("Input format", "DMY", "DMY (dd/mm/yyyy), MDY (mm/dd/yyyy), or YMD:")
    if hint = ""
        return ""
    hint := StrUpper(Trim(hint))
    out := text
    ; match d-m-y or similar with / - .
    pos := 1
    pattern := "\b(\d{1,4})([./-])(\d{1,2})\2(\d{1,4})\b"
    replacements := []
    while pos := RegExMatch(out, pattern, &m, pos) {
        a := Integer(m[1]), b := Integer(m[3]), c := Integer(m[4])
        y := 0, mo := 0, d := 0
        if hint = "YMD" || (a > 31) {
            y := a, mo := b, d := c
        } else if hint = "MDY" {
            mo := a, d := b, y := c
        } else {
            ; DMY default
            d := a, mo := b, y := c
        }
        if y < 100
            y += 2000
        if mo >= 1 && mo <= 12 && d >= 1 && d <= 31 {
            iso := Format("{:04d}-{:02d}-{:02d}", y, mo, d)
            replacements.Push({pos: m.Pos, len: m.Len, iso: iso})
        }
        pos += m.Len
    }
    ; apply from end
    i := replacements.Length
    while i >= 1 {
        r := replacements[i]
        out := SubStr(out, 1, r.pos - 1) r.iso SubStr(out, r.pos + r.len)
        i--
    }
    return out
}

DatesToUnix(text) {
    cb(line, *) {
        line := Trim(line)
        if RegExMatch(line, "^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?", &m) {
            hh := m[4] != "" ? m[4] : 0
            mm := m[5] != "" ? m[5] : 0
            ss := m[6] != "" ? m[6] : 0
            return DateDiff(m[1] m[2] m[3] Format("{:02d}", hh) Format("{:02d}", mm) Format("{:02d}", ss), "19700101000000", "Seconds")
        }
        return line
    }
    return _mapLines(text, cb)
}

UnixToDate(text) {
    cb(line, *) {
        line := Trim(line)
        if RegExMatch(line, "^\d{9,11}$") {
            ts := Integer(line)
            dt := DateAdd("19700101000000", ts, "Seconds")
            return FormatTime(dt, "yyyy-MM-dd HH:mm:ss")
        }
        return line
    }
    return _mapLines(text, cb)
}

SortDateLines(text) {
    return _sortLinesCustom(text, (a, b) => StrCompare(Trim(a), Trim(b)))
}

InsertToday(text) => FormatTime(, "yyyy-MM-dd")
InsertNow(text) => FormatTime(, "yyyy-MM-dd HH:mm:ss")

AddDaysToDates(text) {
    days := _prompt("Days", "1", "Days to add (negative OK):")
    if days = ""
        return ""
    days := Integer(days)
    out := text
    pos := 1
    while pos := RegExMatch(out, "\b(\d{4})-(\d{2})-(\d{2})\b", &m, pos) {
        dt := DateAdd(m[1] m[2] m[3] "000000", days, "Days")
        iso := FormatTime(dt, "yyyy-MM-dd")
        out := SubStr(out, 1, m.Pos - 1) iso SubStr(out, m.Pos + m.Len)
        pos := m.Pos + StrLen(iso)
    }
    return out
}

; ======================================================
; GREEK
; ======================================================

TransliterateLatinToGreek(text) {
    t := text
    for _, pair in _latinToGreekDigraphs()
        t := StrReplace(t, pair[1], pair[2])
    xlat := _latinToGreekChars()
    out := ""
    Loop Parse t {
        ch := A_LoopField
        out .= xlat.Has(ch) ? xlat[ch] : ch
    }
    ; final sigma
    out := RegExReplace(out, "σ(?=\s|$|[.,;:!?)\]}])", "ς")
    return out
}

StripGreekTonos(text) {
    m := _greekTonosMap()
    out := ""
    Loop Parse text
        out .= m.Has(A_LoopField) ? m[A_LoopField] : A_LoopField
    return out
}

GreekUpper(text) => StrUpper(StripGreekTonos(text))
GreekLower(text) => StrLower(text)

GreeklishToGreek(text) {
    t := StrLower(text)
    digraphs := Map("th","θ", "ps","ψ", "ch","χ", "ph","φ", "ks","ξ", "ou","ου", "ai","αι", "ei","ει", "oi","οι", "ui","υι", "au","αυ", "eu","ευ", "mp","μπ", "nt","ντ", "gk","γκ")
    for k, v in digraphs
        t := StrReplace(t, k, v)
    single := Map(
        "a","α", "b","μπ", "c","κ", "d","δ", "e","ε", "f","φ", "g","γ",
        "h","η", "i","ι", "j","τζ", "k","κ", "l","λ", "m","μ", "n","ν",
        "o","ο", "p","π", "q","κ", "r","ρ", "s","σ", "t","τ", "u","υ",
        "v","β", "w","ω", "x","ξ", "y","υ", "z","ζ",
        "8","θ", "3","ε", "9","η", "0","ο", "1","ι", "4","ψ", "5","φ", "6","ξ", "7","ψ"
    )
    out := ""
    Loop Parse t
        out .= single.Has(A_LoopField) ? single[A_LoopField] : A_LoopField
    out := RegExReplace(out, "σ(?=\s|$|[.,;:!?)\]}])", "ς")
    return out
}

GreekToGreeklish(text) {
    ; reuse latin transliteration then simplify
    t := TransliterateGreekToLatin(text)
    t := StrReplace(t, "Th", "th")
    t := StrReplace(t, "Ch", "ch")
    t := StrReplace(t, "Ps", "ps")
    return StrLower(t)
}

; ======================================================
; LINES (extra)
; ======================================================

ShuffleLines(text) {
    lines := _splitLines(text)
    n := lines.Length
    Loop n - 1 {
        i := n - A_Index + 1
        j := Random(1, i)
        tmp := lines[i]
        lines[i] := lines[j]
        lines[j] := tmp
    }
    return JoinArray("`n", lines)
}

SortLinesNatural(text) => _sortLinesCustom(text, _naturalCompare)

SortLinesByLength(text) {
    return _sortLinesCustom(text, (a, b) => StrLen(a) - StrLen(b))
}

SortLinesReverse(text) {
    lines := _splitLines(Sort(JoinArray("`n", _splitLines(text))))
    out := []
    Loop lines.Length
        out.Push(lines[lines.Length - A_Index + 1])
    return JoinArray("`n", out)
}

RemoveDuplicateLinesIgnoreCase(text) {
    seen := Map()
    out := []
    for _, line in _splitLines(text) {
        key := StrLower(line)
        if seen.Has(key)
            continue
        seen[key] := true
        out.Push(line)
    }
    return JoinArray("`n", out)
}

PadLinesLeft(text) {
    w := _prompt("Width", "40", "Pad left to width:")
    if w = ""
        return ""
    w := Integer(w)
    return _mapLines(text, (line, *) => Format("{:" w "}", line))
}

PadLinesRight(text) {
    w := _prompt("Width", "40", "Pad right to width:")
    if w = ""
        return ""
    w := Integer(w)
    return _mapLines(text, (line, *) => Format("{:-" w "}", line))
}

CenterLines(text) {
    w := _prompt("Width", "40", "Center to width:")
    if w = ""
        return ""
    w := Integer(w)
    cb(line, *) {
        if StrLen(line) >= w
            return line
        pad := w - StrLen(line)
        left := pad // 2
        right := pad - left
        spL := "", spR := ""
        Loop left
            spL .= " "
        Loop right
            spR .= " "
        return spL line spR
    }
    return _mapLines(text, cb)
}

TruncateLines(text) {
    w := _prompt("Max length", "80", "Truncate each line to:")
    if w = ""
        return ""
    w := Integer(w)
    return _mapLines(text, (line, *) => StrLen(line) <= w ? line : SubStr(line, 1, w))
}

MirrorLines(text) => _mapLines(text, (line, *) => _reverseString(line))

AddBlankLineBetween(text) {
    lines := _splitLines(text)
    out := []
    for i, line in lines {
        out.Push(line)
        if i < lines.Length
            out.Push("")
    }
    return JoinArray("`n", out)
}

FilterShorterThan(text) {
    n := _prompt("Max length", "40", "Keep lines shorter than:")
    if n = ""
        return ""
    n := Integer(n)
    out := []
    for _, line in _splitLines(text) {
        if StrLen(line) < n
            out.Push(line)
    }
    return JoinArray("`n", out)
}

FilterLongerThan(text) {
    n := _prompt("Min length", "40", "Keep lines longer than:")
    if n = ""
        return ""
    n := Integer(n)
    out := []
    for _, line in _splitLines(text) {
        if StrLen(line) > n
            out.Push(line)
    }
    return JoinArray("`n", out)
}

; ======================================================
; SENTENCE (extra)
; ======================================================

DoubleSpaceAfterPeriod(text) {
    return RegExReplace(text, "\.([^\s.])", ".  $1")
}

SingleSpaceAfterPeriod(text) {
    return RegExReplace(text, "\. {2,}", ". ")
}

RemoveExtraSpacesAroundPunctuation(text) {
    t := RegExReplace(text, "\s+([,.;:!?])", "$1")
    t := RegExReplace(t, "([(\[{])\s+", "$1")
    t := RegExReplace(t, "\s+([)\]}])", "$1")
    return t
}

EllipsisNormalize(text) {
    mode := _prompt("Direction", "unicode", "unicode (...→…) or ascii (…→...):")
    if mode = ""
        return ""
    if StrLower(mode) = "ascii"
        return StrReplace(text, "…", "...")
    return StrReplace(text, "...", "…")
}

QuotesToGuillemets(text) {
    t := text
    ; pair straight doubles roughly
    flip := false
    out := ""
    Loop Parse t {
        if A_LoopField = '"' {
            out .= flip ? "»" : "«"
            flip := !flip
        } else
            out .= A_LoopField
    }
    return out
}

GuillemetsToQuotes(text) {
    t := StrReplace(text, "«", '"')
    return StrReplace(t, "»", '"')
}

; ======================================================
; TEXT (extra)
; ======================================================

ReverseText(text) => _reverseString(RTrim(text, "`r`n"))

ReverseWords(text) {
    words := StrSplit(RegExReplace(Trim(NormalizeNewlines(text)), "\s+", " "), " ")
    out := []
    Loop words.Length
        out.Push(words[words.Length - A_Index + 1])
    return JoinArray(" ", out)
}

RemoveDiacritics(text) {
    ; Latin common + Greek tonos
    lat := Map(
        "à","a","á","a","â","a","ä","a","ã","a","å","a","À","A","Á","A","Â","A","Ä","A","Ã","A","Å","A",
        "è","e","é","e","ê","e","ë","e","È","E","É","E","Ê","E","Ë","E",
        "ì","i","í","i","î","i","ï","i","Ì","I","Í","I","Î","I","Ï","I",
        "ò","o","ó","o","ô","o","ö","o","õ","o","Ò","O","Ó","O","Ô","O","Ö","O","Õ","O",
        "ù","u","ú","u","û","u","ü","u","Ù","U","Ú","U","Û","U","Ü","U",
        "ý","y","ÿ","y","Ý","Y","ñ","n","Ñ","N","ç","c","Ç","C","ß","ss"
    )
    for k, v in _greekTonosMap()
        lat[k] := v
    out := ""
    Loop Parse text
        out .= lat.Has(A_LoopField) ? lat[A_LoopField] : A_LoopField
    return out
}

SmartQuotes(text) {
    flipD := false, flipS := false
    out := ""
    Loop Parse text {
        ch := A_LoopField
        if ch = '"' {
            out .= flipD ? "”" : "“"
            flipD := !flipD
        } else if ch = "'" {
            out .= flipS ? "’" : "‘"
            flipS := !flipS
        } else
            out .= ch
    }
    return out
}

EmDashNormalize(text) {
    mode := _prompt("Direction", "em", "em (--→—) or ascii (—→--):")
    if mode = ""
        return ""
    if StrLower(mode) = "ascii"
        return StrReplace(text, "—", "--")
    return StrReplace(text, "--", "—")
}

NbspNormalize(text) {
    mode := _prompt("Direction", "nbsp", "nbsp (space→NBSP) or space (NBSP→space):")
    if mode = ""
        return ""
    nbsp := Chr(0xA0)
    if StrLower(mode) = "space"
        return StrReplace(text, nbsp, " ")
    return StrReplace(text, " ", nbsp)
}

RepeatText(text) {
    n := _prompt("Count", "2", "Repeat selection how many times:")
    if n = ""
        return ""
    n := Integer(n)
    if n < 1
        return ""
    t := RTrim(text, "`r`n")
    out := ""
    Loop n
        out .= t
    return out
}

TruncateText(text) {
    n := _prompt("Max length", "80", "Max characters (ellipsis if longer):")
    if n = ""
        return ""
    n := Integer(n)
    t := RTrim(text, "`r`n")
    if StrLen(t) <= n
        return t
    if n <= 3
        return SubStr(t, 1, n)
    return SubStr(t, 1, n - 3) "..."
}

; ======================================================
; LIST (extra)
; ======================================================

LetterList(text) {
    out := []
    i := 0
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        line := RegExReplace(line, "^\s*(?:[-*•+]|\d+[.)]|[a-zA-Z][.)])\s*", "")
        i++
        letter := Chr(96 + Mod(i - 1, 26) + 1)  ; a..z cycling
        out.Push(letter ". " line)
    }
    return JoinArray("`n", out)
}

RomanList(text) {
    out := []
    i := 0
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        line := RegExReplace(line, "^\s*(?:[-*•+]|\d+[.)]|[a-zA-Z][.)]|[ivxlcdmIVXLCDM]+[.)])\s*", "")
        i++
        out.Push(StrLower(_arabicToRoman(i)) ". " line)
    }
    return JoinArray("`n", out)
}

CheckboxCheckAll(text) {
    return RegExReplace(text, "\[ \]", "[x]")
}

CheckboxUncheckAll(text) {
    return RegExReplace(text, "\[[xX]\]", "[ ]")
}

ListToComma(text) {
    items := []
    for _, line in _splitLines(text) {
        line := Trim(RegExReplace(line, "^\s*(?:[-*•+]|\d+[.)]|\[.?\]\s*)\s*", ""))
        if line != ""
            items.Push(line)
    }
    return JoinArray(", ", items)
}

CommaToList(text) {
    parts := StrSplit(text, ",")
    out := []
    for _, p in parts {
        p := Trim(p)
        if p != ""
            out.Push("- " p)
    }
    return JoinArray("`n", out)
}

SortListNatural(text) {
    lines := _splitLines(text)
    items := []
    for _, line in lines {
        if RegExMatch(line, "^(\s*(?:[-*•+]|\d+[.)]|\[.\])\s*)(.*)$", &m)
            items.Push({prefix: m[1], body: m[2], raw: line})
        else if Trim(line) != ""
            items.Push({prefix: "- ", body: Trim(line), raw: line})
    }
    n := items.Length
    Loop n - 1 {
        i := A_Index
        Loop n - i {
            j := A_Index
            if _naturalCompare(items[j].body, items[j + 1].body) > 0 {
                tmp := items[j]
                items[j] := items[j + 1]
                items[j + 1] := tmp
            }
        }
    }
    out := []
    for _, it in items
        out.Push(it.prefix it.body)
    return JoinArray("`n", out)
}

DeduplicateListItems(text) {
    seen := Map()
    out := []
    for _, line in _splitLines(text) {
        body := RegExReplace(line, "^\s*(?:[-*•+]|\d+[.)]|\[.\])\s*", "")
        key := StrLower(Trim(body))
        if key = "" || seen.Has(key)
            continue
        seen[key] := true
        out.Push(line)
    }
    return JoinArray("`n", out)
}

; ======================================================
; MARKDOWN (extra)
; ======================================================

WrapStrike(text) => "~~" RTrim(text, "`r`n") "~~"
WrapHighlight(text) => "==" RTrim(text, "`r`n") "=="

ImageFromUrl(text) {
    t := Trim(RTrim(text, "`r`n"))
    if RegExMatch(t, "i)^https?://") {
        alt := _prompt("Alt text", "image", "Alt text for image:")
        if alt = ""
            return ""
        return "![" alt "](" t ")"
    }
    url := _prompt("Image URL", "https://", "Image URL:")
    if url = ""
        return ""
    return "![" t "](" url ")"
}

TableOfContents(text) {
    out := []
    for _, line in _splitLines(text) {
        if RegExMatch(line, "^(#{1,6})\s+(.+)$", &m) {
            level := StrLen(m[1])
            title := Trim(m[2])
            anchor := StrLower(RegExReplace(title, "[^\w\s-]", ""))
            anchor := RegExReplace(Trim(anchor), "\s+", "-")
            indent := ""
            Loop level - 1
                indent .= "  "
            out.Push(indent "- [" title "](#" anchor ")")
        }
    }
    return JoinArray("`n", out)
}

FootnoteStub(text) {
    n := _prompt("Footnote number", "1", "Footnote id:")
    if n = ""
        return ""
    t := RTrim(text, "`r`n")
    return t "[^" n "]`n`n[^" n "]: "
}

StripMdLinksKeepText(text) {
    t := RegExReplace(text, "!\[([^\]]*)\]\([^)]+\)", "$1")
    return RegExReplace(t, "\[([^\]]+)\]\([^)]+\)", "$1")
}

StripMdLinksKeepUrl(text) {
    t := RegExReplace(text, "!\[([^\]]*)\]\(([^)]+)\)", "$2")
    return RegExReplace(t, "\[([^\]]+)\]\(([^)]+)\)", "$2")
}

; ======================================================
; TABLE / CSV (extra)
; ======================================================

InsertTableColumn(text) {
    idx := _prompt("Column index", "1", "1-based insert position:")
    if idx = ""
        return ""
    idx := Integer(idx)
    header := _prompt("Header", "New", "New column header:")
    if header = ""
        return ""
    def := _prompt("Default cell", "", "Default cell value:")
    isMd := InStr(text, "|")
    rows := isMd ? ParseTableRows(text) : _parseCsvRows(text)
    if rows.Length = 0
        return text
    for i, row in rows {
        val := (i = 1) ? header : def
        if idx <= 1
            row.InsertAt(1, val)
        else if idx > row.Length
            row.Push(val)
        else
            row.InsertAt(idx, val)
        rows[i] := row
    }
    if isMd {
        headers := rows.RemoveAt(1)
        return BuildMarkdownTable(headers, rows)
    }
    return _rowsToCsv(rows)
}

MoveTableColumn(text) {
    from := _prompt("From column", "1", "1-based source column:")
    if from = ""
        return ""
    to := _prompt("To column", "2", "1-based destination:")
    if to = ""
        return ""
    from := Integer(from), to := Integer(to)
    isMd := InStr(text, "|")
    rows := isMd ? ParseTableRows(text) : _parseCsvRows(text)
    for i, row in rows {
        if from < 1 || from > row.Length
            continue
        val := row.RemoveAt(from)
        if to <= 1
            row.InsertAt(1, val)
        else if to > row.Length
            row.Push(val)
        else
            row.InsertAt(to, val)
        rows[i] := row
    }
    if isMd {
        headers := rows.RemoveAt(1)
        return BuildMarkdownTable(headers, rows)
    }
    return _rowsToCsv(rows)
}

FilterTableRows(text) {
    col := _prompt("Column", "1", "1-based column to filter:")
    if col = ""
        return ""
    needle := _prompt("Contains", "", "Keep rows where cell contains:")
    if needle = ""
        return ""
    col := Integer(col)
    isMd := InStr(text, "|")
    rows := isMd ? ParseTableRows(text) : _parseCsvRows(text)
    if rows.Length < 2
        return text
    headers := rows.RemoveAt(1)
    kept := []
    for _, row in rows {
        cell := (col <= row.Length) ? row[col] : ""
        if InStr(cell, needle)
            kept.Push(row)
    }
    if isMd
        return BuildMarkdownTable(headers, kept)
    all := [headers]
    for _, r in kept
        all.Push(r)
    return _rowsToCsv(all)
}

CsvTranspose(text) => TransposeTable(text)

CsvSelectColumns(text) {
    spec := _prompt("Columns", "1,2", "1-based columns, comma-separated:")
    if spec = ""
        return ""
    idxs := []
    for _, p in StrSplit(spec, ",") {
        p := Trim(p)
        if RegExMatch(p, "^\d+$")
            idxs.Push(Integer(p))
    }
    if idxs.Length = 0
        return ""
    isMd := InStr(text, "|")
    rows := isMd ? ParseTableRows(text) : _parseCsvRows(text)
    newRows := []
    for _, row in rows {
        nr := []
        for _, i in idxs
            nr.Push(i <= row.Length ? row[i] : "")
        newRows.Push(nr)
    }
    if isMd {
        headers := newRows.RemoveAt(1)
        return BuildMarkdownTable(headers, newRows)
    }
    return _rowsToCsv(newRows)
}

CsvAddHeader(text) {
    header := _prompt("Header line", "col1,col2", "Header row (same delimiter as data):")
    if header = ""
        return ""
    return header "`n" LTrim(NormalizeNewlines(text), "`n")
}

TsvToCsv(text) {
    rows := _parseCsvRows(text, "`t")
    return _rowsToCsv(rows, ",")
}

CsvToTsv(text) {
    rows := _parseCsvRows(text, ",")
    return _rowsToCsv(rows, "`t")
}

FixCsvQuotes(text) {
    rows := _parseCsvRows(text, _detectCsvDelim(text))
    return _rowsToCsv(rows, ",")
}

; ======================================================
; JSON (extra)
; ======================================================

JsonUnwrapArray(text) {
    obj := JSON.Load(text)
    if (obj is Array) && obj.Length = 1
        return JSON.Dump(obj[1], true)
    return text
}

JsonStringifyValue(text) {
    return JSON.Dump(RTrim(text, "`r`n"))
}

JsonParseString(text) {
    try {
        v := JSON.Load(Trim(text))
        if v is String
            return v
        return JSON.Dump(v, true)
    } catch {
        ; try wrapping as JSON string
        try {
            return JSON.Load('"' StrReplace(StrReplace(Trim(text), "\", "\\"), '"', '\"') '"')
        } catch {
            return text
        }
    }
}

JsonArraySort(text) {
    obj := JSON.Load(text)
    if !(obj is Array)
        return text
    strs := []
    for _, v in obj
        strs.Push(v is String || v is Number ? v : JSON.Dump(v))
    sorted := Sort(JoinArray("`n", strs))
    arr := []
    for _, line in StrSplit(sorted, "`n") {
        if RegExMatch(line, "^-?\d+(?:\.\d+)?$")
            arr.Push(Number(line))
        else
            arr.Push(line)
    }
    return JSON.Dump(arr, true)
}

JsonDeduplicateArray(text) {
    obj := JSON.Load(text)
    if !(obj is Array)
        return text
    seen := Map()
    arr := []
    for _, v in obj {
        key := JSON.Dump(v)
        if seen.Has(key)
            continue
        seen[key] := true
        arr.Push(v)
    }
    return JSON.Dump(arr, true)
}

JsonTypeSummary(text) {
    obj := JSON.Load(text)
    out := []
    _typeOf(v) {
        if v is Map
            return "object"
        if v is Array
            return "array"
        if v is Number
            return "number"
        if v is String
            return "string"
        if v = true || v = false
            return "boolean"
        return Type(v)
    }
    if obj is Map {
        for k, v in obj
            out.Push(k ": " _typeOf(v))
    } else if obj is Array {
        out.Push("array length: " obj.Length)
        if obj.Length
            out.Push("element0: " _typeOf(obj[1]))
    } else
        out.Push(_typeOf(obj))
    return JoinArray("`n", out)
}

; ======================================================
; EXTRACT (extra)
; ======================================================

ExtractGuid(text) {
    seen := Map(), out := []
    pattern := "i)\{?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\}?"
    pos := 1
    while pos := RegExMatch(text, pattern, &m, pos) {
        if !seen.Has(m[0]) {
            seen[m[0]] := true
            out.Push(m[0])
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractHexColors(text) {
    seen := Map(), out := []
    pos := 1
    while pos := RegExMatch(text, "i)#(?:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})\b", &m, pos) {
        if !seen.Has(m[0]) {
            seen[m[0]] := true
            out.Push(m[0])
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractMarkdownLinks(text) {
    out := []
    pos := 1
    while pos := RegExMatch(text, "\[([^\]]+)\]\(([^)]+)\)", &m, pos) {
        out.Push(m[1] " | " m[2])
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractDomains(text) {
    seen := Map(), out := []
    pos := 1
    while pos := RegExMatch(text, "i)https?://([^/\s:]+)", &m, pos) {
        d := StrLower(m[1])
        if !seen.Has(d) {
            seen[d] := true
            out.Push(d)
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractCamelIdentifiers(text) {
    seen := Map(), out := []
    pos := 1
    while pos := RegExMatch(text, "\b[a-z]+(?:[A-Z][a-z0-9]*)+\b", &m, pos) {
        if !seen.Has(m[0]) {
            seen[m[0]] := true
            out.Push(m[0])
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractWords(text) {
    seen := Map(), out := []
    pos := 1
    while pos := RegExMatch(text, "[\p{L}']+", &m, pos) {
        w := StrLower(m[0])
        if !seen.Has(w) {
            seen[w] := true
            out.Push(w)
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractDuplicates(text) {
    counts := Map()
    for _, line in _splitLines(text) {
        key := line
        counts[key] := counts.Has(key) ? counts[key] + 1 : 1
    }
    out := []
    for line, c in counts {
        if c > 1
            out.Push(line)
    }
    return JoinArray("`n", out)
}

; ======================================================
; REGEX (extra)
; ======================================================

KeepNonMatchingLines(text) {
    pat := _prompt("Remove lines matching", "", "Keep lines that do NOT match PCRE:")
    if pat = ""
        return ""
    out := []
    for _, line in _splitLines(text) {
        try {
            if !RegExMatch(line, pat)
                out.Push(line)
        } catch {
            out.Push(line)
        }
    }
    return JoinArray("`n", out)
}

CountMatches(text) {
    pat := _prompt("Pattern", "", "PCRE pattern to count:")
    if pat = ""
        return ""
    count := 0
    pos := 1
    try {
        while pos := RegExMatch(text, pat, &m, pos) {
            count++
            pos += Max(m.Len, 1)
        }
    } catch {
        return "error: invalid pattern"
    }
    return "matches: " count
}

RegexSplitToLines(text) {
    pat := _prompt("Split pattern", "\s+", "PCRE split pattern:")
    if pat = ""
        return ""
    out := []
    pos := 1
    last := 1
    try {
        while pos := RegExMatch(text, pat, &m, pos) {
            out.Push(SubStr(text, last, m.Pos - last))
            pos := m.Pos + Max(m.Len, 1)
            last := pos
        }
        out.Push(SubStr(text, last))
    } catch {
        return text
    }
    return JoinArray("`n", out)
}

ReplaceFirstOnly(text) {
    mode := _prompt("Mode", "literal", "literal or regex:")
    if mode = ""
        return ""
    find := _prompt("Find", "", "Text/pattern to find:")
    if find = ""
        return ""
    repl := InputBox("Replacement:", "Replace first", , "")
    if repl.Result != "OK"
        return ""
    if StrLower(mode) = "regex" {
        try
            return RegExReplace(text, find, repl.Value, &cnt := 0, 1)
        catch
            return text
    }
    p := InStr(text, find)
    if !p
        return text
    return SubStr(text, 1, p - 1) repl.Value SubStr(text, p + StrLen(find))
}

; ======================================================
; CODE (extra)
; ======================================================

CommentLinesHash(text) {
    return _mapLines(text, (line, *) =>
        Trim(line, " `t") = "" ? line : (RegExMatch(line, "^\s*#") ? line : "# " line))
}

CommentLinesHtml(text) {
    t := RTrim(text, "`r`n")
    return "<!--`n" t "`n-->"
}

ToPythonTripleQuotes(text) {
    t := RTrim(text, "`r`n")
    return '"""`n' t '`n"""'
}

ToJsTemplateLiteral(text) {
    t := RTrim(text, "`r`n")
    bt := Chr(96)
    t := StrReplace(t, bt, "\" bt)
    t := StrReplace(t, "${", "\${")
    return bt t bt
}

CsvToSqlInsert(text) {
    table := _prompt("Table name", "my_table", "SQL table name:")
    if table = ""
        return ""
    delim := _detectCsvDelim(text)
    rows := _parseCsvRows(text, delim)
    if rows.Length < 2
        return ""
    headers := rows.RemoveAt(1)
    cols := JoinArray(", ", headers)
    out := []
    for _, row in rows {
        vals := []
        for i, h in headers {
            v := i <= row.Length ? row[i] : ""
            vals.Push("'" StrReplace(v, "'", "''") "'")
        }
        out.Push("INSERT INTO " table " (" cols ") VALUES (" JoinArray(", ", vals) ");")
    }
    return JoinArray("`n", out)
}

LinesToJsArray(text) {
    items := []
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        items.Push('"' StrReplace(line, '"', '\"') '"')
    }
    return "[" JoinArray(", ", items) "]"
}

LinesToPythonList(text) {
    items := []
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        items.Push("'" StrReplace(line, "'", "\'") "'")
    }
    return "[" JoinArray(", ", items) "]"
}

StripLineComments(text) {
    style := _prompt("Style", "auto", "auto | ahk | slash | hash:")
    if style = ""
        return ""
    style := StrLower(style)
    cb(line, *) {
        if style = "ahk" || (style = "auto" && RegExMatch(line, "^\s*;"))
            return RegExReplace(line, "^(\s*);.*$", "$1")
        if style = "slash" || (style = "auto" && RegExMatch(line, "^\s*//"))
            return RegExReplace(line, "^(\s*)//.*$", "$1")
        if style = "hash" || (style = "auto" && RegExMatch(line, "^\s*#"))
            return RegExReplace(line, "^(\s*)#.*$", "$1")
        ; inline
        if style = "slash" || style = "auto"
            line := RegExReplace(line, "\s//.*$", "")
        if style = "hash"
            line := RegExReplace(line, "\s#.*$", "")
        if style = "ahk"
            line := RegExReplace(line, "\s;.*$", "")
        return line
    }
    return _mapLines(text, cb)
}

; ======================================================
; PATH (extra)
; ======================================================

JoinPaths(text) {
    parts := []
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        line := RegExReplace(line, "[\\/]+$", "")
        parts.Push(line)
    }
    if parts.Length = 0
        return ""
    out := parts[1]
    Loop parts.Length - 1 {
        p := parts[A_Index + 1]
        p := RegExReplace(p, "^[\\/]+", "")
        out .= "\" p
    }
    return out
}

SplitPathParts(text) {
    line := Trim(_splitLines(text)[1])
    line := StrReplace(line, "/", "\")
    SplitPath(line, &name, &dir, &ext, &nameNoExt, &drive)
    return "drive: " drive "`ndir: " dir "`nname: " name "`next: " ext "`nnameNoExt: " nameNoExt
}

NormalizePathDots(text) {
    cb(line, *) {
        line := Trim(line)
        if line = ""
            return line
        sep := InStr(line, "/") && !InStr(line, "\") ? "/" : "\"
        line := StrReplace(line, "/", "\")
        parts := StrSplit(line, "\")
        stack := []
        for i, p in parts {
            if p = "." || (p = "" && i > 1 && i < parts.Length)
                continue
            if p = ".." {
                if stack.Length && stack[stack.Length] != ".."
                    stack.Pop()
                else
                    stack.Push(p)
                continue
            }
            stack.Push(p)
        }
        out := JoinArray("\", stack)
        return sep = "/" ? StrReplace(out, "\", "/") : out
    }
    return _mapLines(text, cb)
}

FileUrlToPath(text) {
    cb(line, *) {
        line := Trim(line)
        if RegExMatch(line, "i)^file:///(.*)$", &m) {
            p := RegExReplace(m[1], "/", "\")
            p := RegExReplace(p, "%20", " ")
            return p
        }
        if RegExMatch(line, "i)^file://([^/]+)(/.*)$", &m)
            return "\\" m[1] StrReplace(m[2], "/", "\")
        return line
    }
    return _mapLines(text, cb)
}

PathToFileUrl(text) {
    cb(line, *) {
        line := Trim(line)
        if line = ""
            return line
        p := StrReplace(line, "\", "/")
        if RegExMatch(p, "^//")
            return "file:" p
        return "file:///" p
    }
    return _mapLines(text, cb)
}

EnsureExtension(text) {
    ext := _prompt("Extension", ".txt", "Extension (with or without dot):")
    if ext = ""
        return ""
    if SubStr(ext, 1, 1) != "."
        ext := "." ext
    cb(line, *) {
        line := Trim(line)
        if line = ""
            return line
        SplitPath(StrReplace(line, "/", "\"), &name, &dir, &curext)
        if curext != ""
            return line
        return line ext
    }
    return _mapLines(text, cb)
}

ChangeExtension(text) {
    ext := _prompt("New extension", ".md", "New extension (with or without dot):")
    if ext = ""
        return ""
    if SubStr(ext, 1, 1) != "."
        ext := "." ext
    cb(line, *) {
        line := Trim(line)
        if line = ""
            return line
        SplitPath(StrReplace(line, "/", "\"), &name, &dir, &curext, &nameNoExt)
        base := dir != "" ? dir "\" nameNoExt : nameNoExt
        return base ext
    }
    return _mapLines(text, cb)
}

StripDriveLetter(text) {
    cb(line, *) {
        line := Trim(line)
        return RegExReplace(line, "^[A-Za-z]:", "")
    }
    return _mapLines(text, cb)
}
