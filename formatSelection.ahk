#Requires AutoHotkey v2.0
#SingleInstance Force

#Include lib/cJSON.ahk
#Include lib/ahk-MenuBuilder.ahk
#Include lib/formatExtra.ahk

; pinMode: "session" | "persist" — all settings in FormatSelection.ini
global g_iniFile := A_ScriptDir "\FormatSelection.ini"
global builder := MenuBuilder({ pinMode: "persist", iniFile: g_iniFile })
; Selection must be captured BEFORE the popup menu runs — after a click,
; many apps have already lost the highlight / focus, so Ctrl+C is empty.
global g_pendingText := ""
global g_targetHwnd := 0
global g_menuHotkey := ""
global g_menuHotkeyReg := ""

BuildMenu()
builder.add()
BuildSnippetsMenu()

builder.add("Settings", "Change menu hotkey...", (*) => ChangeMenuHotkey())
builder.add("Settings")
builder.add("Settings", "About...", (*) => ShowAbout())
builder.add("Settings")
builder.AddPinMenu("Settings")
builder.add("Settings")
builder.add("Settings", "Open log", (*) => OpenLog())
builder.add("Settings", "Clear log", (*) => ClearLog())
builder.add("Settings", "Open script folder", (*) => OpenScriptFolder())
builder.LoadPins()
builder.SetHotkeyRunner(RunMenuActionWithCapture)
builder.LoadHotkeys()
; Seed F1/F2 only when no item hotkeys are stored yet
if builder.HotkeyCount() = 0 {
    builder.EnsureDefaultHotkey("|sentence`tSentencePerLine", "F1")
    builder.EnsureDefaultHotkey("|sentence`tRemoveSentenceBreaks", "F2")
}

; ======================================================
; MENU HOTKEYS
; ======================================================

ShowFormatMenu() {
    global g_pendingText, g_targetHwnd, builder, g_menuHotkey
    g_targetHwnd := WinExist("A")
    clipSaved := A_Clipboard
    g_pendingText := CopySelection()
    A_Clipboard := clipSaved
    if g_pendingText = "" {
        hint := g_menuHotkey != "" ? g_menuHotkey : Chr(96)
        ToolTip("FormatSelection: select text first, then press " hint)
        SetTimer(() => ToolTip(), -2000)
    }
    builder.Show()
}

RegisterMenuHotkey(spec, save := true) {
    global g_menuHotkey, g_menuHotkeyReg, g_iniFile, builder
    spec := Trim(spec)
    if spec = ""
        spec := Chr(96)
    if builder.IsHotkeySpecUsed(spec) {
        MsgBox("That hotkey is already assigned to a menu item.", "Menu hotkey", 48)
        return false
    }
    reg := builder.RegisterSpec(spec)
    if g_menuHotkeyReg != "" {
        try Hotkey(g_menuHotkeyReg, "Off")
    }
    ; Fat-arrow Func — bare function refs can fail as Hotkey callbacks in v2.0
    cb := (*) => ShowFormatMenu()
    try Hotkey(reg, cb)
    catch as err {
        MsgBox("Could not register menu hotkey:`n" err.Message, "Menu hotkey", 16)
        if g_menuHotkeyReg != "" {
            try Hotkey(g_menuHotkeyReg, (*) => ShowFormatMenu())
        }
        return false
    }
    g_menuHotkey := spec
    g_menuHotkeyReg := reg
    builder.menuHotkey := spec
    if save
        SaveAppSettings()
    return true
}

ChangeMenuHotkey() {
    global g_menuHotkey, builder
    result := {ok: false, value: ""}
    g := Gui("+AlwaysOnTop", "Menu hotkey")
    g.AddText("w300", "Choose the key that opens FormatSelection.`n`n"
        . "Click the box and press a key combo.`n"
        . "(Cannot clear — a menu key is required.)")
    hkCtrl := g.AddHotkey("w300", g_menuHotkey)

    OkClick(*) {
        result.ok := true
        result.value := hkCtrl.Value
        g.Destroy()
    }
    CancelClick(*) {
        try g.Destroy()
    }

    g.AddButton("w90 Default", "&OK").OnEvent("Click", OkClick)
    g.AddButton("w90 x+8", "Cancel").OnEvent("Click", CancelClick)
    g.OnEvent("Close", CancelClick)
    g.Show()
    WinWaitClose(g)

    if !result.ok
        return
    val := Trim(result.value)
    if val = "" {
        MsgBox("Menu hotkey cannot be empty.", "Menu hotkey", 48)
        return
    }
    if RegisterMenuHotkey(val, true) {
        ToolTip("Menu hotkey: " builder._prettyHotkey(val))
        SetTimer(() => ToolTip(), -2000)
    }
}

SaveAppSettings() {
    global g_iniFile, g_menuHotkey, builder
    IniWrite(g_menuHotkey != "" ? g_menuHotkey : Chr(96), g_iniFile, "Settings", "MenuHotkey")
    IniWrite(builder.pinMode, g_iniFile, "Settings", "PinMode")
    IniWrite(builder.hotkeyMode, g_iniFile, "Settings", "HotkeyMode")
}

ShowStartupMenuHotkeyTip() {
    global g_menuHotkey, builder
    hk := builder._prettyHotkey(g_menuHotkey != "" ? g_menuHotkey : Chr(96))
    text := "FormatSelection`nMenu hotkey: " hk
    CoordMode("ToolTip", "Screen")
    ; Create tip, then pin its bottom-right to the screen corner
    ToolTip(text, A_ScreenWidth, A_ScreenHeight)
    tip := WinExist("ahk_class tooltips_class32 ahk_pid " DllCall("GetCurrentProcessId"))
    if tip {
        WinGetPos(, , &tw, &th, tip)
        margin := 16
        ToolTip(text, A_ScreenWidth - tw - margin, A_ScreenHeight - th - margin)
    }
    SetTimer(() => ToolTip(), -4000)
}

RegisterMenuHotkey(IniRead(g_iniFile, "Settings", "MenuHotkey", Chr(96)), true)
ShowStartupMenuHotkeyTip()

; Used by MenuBuilder global hotkeys: capture selection then run the bound action
RunMenuActionWithCapture(action) {
    global g_pendingText, g_targetHwnd
    g_targetHwnd := WinExist("A")
    ; Wait until the hotkey's modifiers/keys are released — otherwise Send ^c fails
    ; (Ctrl still down from ^F3, etc.) or steals the keystroke.
    WaitForModifiersReleased()
    clipSaved := A_Clipboard
    g_pendingText := CopySelection(1500)
    A_Clipboard := clipSaved
    if g_pendingText = "" {
        ToolTip("FormatSelection: select text first (or copy failed)")
        SetTimer(() => ToolTip(), -2000)
        return
    }
    if action is Array {
        for fn in action
            fn.Call()
    } else {
        action.Call()
    }
}

WaitForModifiersReleased(timeoutMs := 1000) {
    start := A_TickCount
    Loop {
        if !GetKeyState("Ctrl", "P")
            && !GetKeyState("Shift", "P")
            && !GetKeyState("Alt", "P")
            && !GetKeyState("LWin", "P")
            && !GetKeyState("RWin", "P")
            break
        if (A_TickCount - start > timeoutMs)
            break
        Sleep 15
    }
    ; Force-release in case a key is stuck logically for Send
    Send "{Blind}{Ctrl up}{Shift up}{Alt up}{LWin up}{RWin up}"
    Sleep 40
}

BuildMenu() {
    global builder

    ; ========== ROOT COLUMN 1: structure / data ==========
    ; --- Sentence ---
    builder.add("Sentence", "SentencePerLine"       , ApplyFormatting.Bind(SentencePerLine, "replace"))
    builder.add("Sentence", "RemoveSentenceBreaks"  , ApplyFormatting.Bind(RemoveSentenceBreaks, "replace"))
    builder.add("Sentence", "SentenceCase"          , ApplyFormatting.Bind(SentenceCase, "replace"))
    builder.add("Sentence", "UnwrapParagraphs"      , ApplyFormatting.Bind(UnwrapParagraphs, "replace"))
    builder.add("Sentence", "WrapText"              , ApplyFormatting.Bind(WrapText, "replace"))
    builder.add("Sentence", "ParagraphPerLine"      , ApplyFormatting.Bind(ParagraphPerLine, "replace"))
    builder.add("Sentence", "SpaceAfterPunctuation" , ApplyFormatting.Bind(SpaceAfterPunctuation, "replace"))
    builder.add("Sentence", "CollapseBlankLines"    , ApplyFormatting.Bind(CollapseBlankLines, "replace"))
    builder.Column("Sentence")
    builder.add("Sentence", "DoubleSpaceAfterPeriod", ApplyFormatting.Bind(DoubleSpaceAfterPeriod, "replace"))
    builder.add("Sentence", "SingleSpaceAfterPeriod", ApplyFormatting.Bind(SingleSpaceAfterPeriod, "replace"))
    builder.add("Sentence", "RemoveExtraSpacesAroundPunctuation", ApplyFormatting.Bind(RemoveExtraSpacesAroundPunctuation, "replace"))
    builder.add("Sentence", "EllipsisNormalize"     , ApplyFormatting.Bind(EllipsisNormalize, "replace"))
    builder.add("Sentence", "QuotesToGuillemets"    , ApplyFormatting.Bind(QuotesToGuillemets, "replace"))
    builder.add("Sentence", "GuillemetsToQuotes"    , ApplyFormatting.Bind(GuillemetsToQuotes, "replace"))

    ; --- Table ---
    builder.add("Table", "PrettifyMarkdownTable" , ApplyFormatting.Bind(PrettifyMarkdownTable, "replace"))
    builder.add("Table", "TransposeTable"        , ApplyFormatting.Bind(TransposeTable, "replace"))
    builder.add("Table", "SortTableByColumn"     , ApplyFormatting.Bind(SortTableByColumn, "replace"))
    builder.add("Table", "DeleteTableColumn"     , ApplyFormatting.Bind(DeleteTableColumn, "replace"))
    builder.add("Table", "InsertTableColumn"     , ApplyFormatting.Bind(InsertTableColumn, "replace"))
    builder.add("Table", "MoveTableColumn"       , ApplyFormatting.Bind(MoveTableColumn, "replace"))
    builder.add("Table", "FilterTableRows"       , ApplyFormatting.Bind(FilterTableRows, "replace"))
    builder.add("Table", "TableToTsv"            , ApplyFormatting.Bind(TableToTsv, "replace"))
    builder.Column("Table")
    builder.add("Table", "FlattenTable"          , ApplyFormatting.Bind(FlattenTable, "replace"))
    builder.add("Table", "UnflattenToTable"      , ApplyFormatting.Bind(UnflattenToTable, "replace"))
    builder.add("Table", "flatListToTable"       , ApplyFormatting.Bind(flatListToTable, "replace"))
    builder.add("Table", "TableToFlatList"       , ApplyFormatting.Bind(TableToFlatList, "replace"))
    builder.add("Table", "indentedListToTable"   , ApplyFormatting.Bind(indentedListToTable, "replace"))
    builder.add("Table", "TableToIndentedList"   , ApplyFormatting.Bind(TableToIndentedList, "replace"))
    builder.add("Table", "JSONToTable"           , ApplyFormatting.Bind(JSONToTable, "replace"))
    builder.add("Table", "TableToJSON"           , ApplyFormatting.Bind(TableToJSON, "replace"))

    ; --- JSON ---
    builder.add("JSON", "PrettyJSON"          , ApplyFormatting.Bind(PrettyJSON, "replace"))
    builder.add("JSON", "MinifyJSON"          , ApplyFormatting.Bind(MinifyJSON, "replace"))
    builder.add("JSON", "FlattenJSON"         , ApplyFormatting.Bind(FlattenJSON, "replace"))
    builder.add("JSON", "UnflattenJSON"       , ApplyFormatting.Bind(UnflattenJSON, "replace"))
    builder.add("JSON", "SortJsonKeys"        , ApplyFormatting.Bind(SortJsonKeys, "replace"))
    builder.add("JSON", "JsonKeysOnly"        , ApplyFormatting.Bind(JsonKeysOnly, "replace"))
    builder.add("JSON", "JsonValuesOnly"      , ApplyFormatting.Bind(JsonValuesOnly, "replace"))
    builder.add("JSON", "JsonTypeSummary"     , ApplyFormatting.Bind(JsonTypeSummary, "copyResult"))
    builder.Column("JSON")
    builder.add("JSON", "JSONToTable"         , ApplyFormatting.Bind(JSONToTable, "replace"))
    builder.add("JSON", "TableToJSON"         , ApplyFormatting.Bind(TableToJSON, "replace"))
    builder.add("JSON", "JSONToIndentedList"  , ApplyFormatting.Bind(JSONToIndentedList, "replace"))
    builder.add("JSON", "indentedListToJSON"  , ApplyFormatting.Bind(indentedListToJSON, "replace"))
    builder.add("JSON", "JsonArrayToLines"    , ApplyFormatting.Bind(JsonArrayToLines, "replace"))
    builder.add("JSON", "LinesToJsonArray"    , ApplyFormatting.Bind(LinesToJsonArray, "replace"))
    builder.add("JSON", "JsonWrapAsArray"     , ApplyFormatting.Bind(JsonWrapAsArray, "replace"))
    builder.add("JSON", "JsonUnwrapArray"     , ApplyFormatting.Bind(JsonUnwrapArray, "replace"))
    builder.add("JSON", "JsonStringifyValue"  , ApplyFormatting.Bind(JsonStringifyValue, "replace"))
    builder.add("JSON", "JsonParseString"     , ApplyFormatting.Bind(JsonParseString, "replace"))
    builder.add("JSON", "JsonArraySort"       , ApplyFormatting.Bind(JsonArraySort, "replace"))
    builder.add("JSON", "JsonDeduplicateArray", ApplyFormatting.Bind(JsonDeduplicateArray, "replace"))

    ; --- List ---
    builder.add("List", "BulletizeLines"     , ApplyFormatting.Bind(BulletizeLines, "replace"))
    builder.add("List", "NumberedList"       , ApplyFormatting.Bind(NumberedList, "replace"))
    builder.add("List", "LetterList"         , ApplyFormatting.Bind(LetterList, "replace"))
    builder.add("List", "RomanList"          , ApplyFormatting.Bind(RomanList, "replace"))
    builder.add("List", "StripListMarkers"   , ApplyFormatting.Bind(StripListMarkers, "replace"))
    builder.add("List", "CheckboxAdd"        , ApplyFormatting.Bind(CheckboxAdd, "replace"))
    builder.add("List", "TaskListToggle"     , ApplyFormatting.Bind(TaskListToggle, "replace"))
    builder.add("List", "CheckboxCheckAll"   , ApplyFormatting.Bind(CheckboxCheckAll, "replace"))
    builder.add("List", "CheckboxUncheckAll" , ApplyFormatting.Bind(CheckboxUncheckAll, "replace"))
    builder.Column("List")
    builder.add("List", "IncreaseListIndent" , ApplyFormatting.Bind(IncreaseListIndent, "replace"))
    builder.add("List", "DecreaseListIndent" , ApplyFormatting.Bind(DecreaseListIndent, "replace"))
    builder.add("List", "SortListItems"      , ApplyFormatting.Bind(SortListItems, "replace"))
    builder.add("List", "SortListNatural"    , ApplyFormatting.Bind(SortListNatural, "replace"))
    builder.add("List", "DeduplicateListItems", ApplyFormatting.Bind(DeduplicateListItems, "replace"))
    builder.add("List", "ListToComma"        , ApplyFormatting.Bind(ListToComma, "replace"))
    builder.add("List", "CommaToList"        , ApplyFormatting.Bind(CommaToList, "replace"))
    builder.add("List", "FlattenIndentedList", ApplyFormatting.Bind(FlattenIndentedList, "replace"))
    builder.add("List", "UnflattenIndentedList", ApplyFormatting.Bind(UnflattenIndentedList, "replace"))

    ; --- CSV ---
    builder.add("CSV", "CsvToMarkdownTable" , ApplyFormatting.Bind(CsvToMarkdownTable, "replace"))
    builder.add("CSV", "MarkdownTableToCsv" , ApplyFormatting.Bind(MarkdownTableToCsv, "replace"))
    builder.add("CSV", "CsvToJson"          , ApplyFormatting.Bind(CsvToJson, "replace"))
    builder.add("CSV", "JsonToCsv"          , ApplyFormatting.Bind(JsonToCsv, "replace"))
    builder.add("CSV", "TsvToCsv"           , ApplyFormatting.Bind(TsvToCsv, "replace"))
    builder.add("CSV", "CsvToTsv"           , ApplyFormatting.Bind(CsvToTsv, "replace"))
    builder.add("CSV", "CsvTranspose"       , ApplyFormatting.Bind(CsvTranspose, "replace"))
    builder.add("CSV", "CsvSelectColumns"   , ApplyFormatting.Bind(CsvSelectColumns, "replace"))
    builder.add("CSV", "CsvAddHeader"       , ApplyFormatting.Bind(CsvAddHeader, "replace"))
    builder.add("CSV", "FixCsvQuotes"       , ApplyFormatting.Bind(FixCsvQuotes, "replace"))
    builder.add("CSV", "CsvToSqlInsert"     , ApplyFormatting.Bind(CsvToSqlInsert, "replace"))

    ; ========== ROOT COLUMN 2: prose ==========
    builder.Column()

    ; --- Text ---
    builder.add("Text", "Slugify"                  , ApplyFormatting.Bind(Slugify, "replace"))
    builder.add("Text", "TitleCase"                , ApplyFormatting.Bind(TitleCase, "replace"))
    builder.add("Text", "UpperCase"                , ApplyFormatting.Bind(UpperCase, "replace"))
    builder.add("Text", "LowerCase"                , ApplyFormatting.Bind(LowerCase, "replace"))
    builder.add("Text", "SwapCase"                 , ApplyFormatting.Bind(SwapCase, "replace"))
    builder.add("Text", "NormalizeCurlyQuotes"     , ApplyFormatting.Bind(NormalizeCurlyQuotes, "replace"))
    builder.add("Text", "SmartQuotes"              , ApplyFormatting.Bind(SmartQuotes, "replace"))
    builder.add("Text", "CountCharsWordsLines"     , ApplyFormatting.Bind(CountCharsWordsLines, "copyResult"))
    builder.Column("Text")
    builder.add("Text", "ReverseText"              , ApplyFormatting.Bind(ReverseText, "replace"))
    builder.add("Text", "ReverseWords"             , ApplyFormatting.Bind(ReverseWords, "replace"))
    builder.add("Text", "RemoveDiacritics"         , ApplyFormatting.Bind(RemoveDiacritics, "replace"))
    builder.add("Text", "EmDashNormalize"          , ApplyFormatting.Bind(EmDashNormalize, "replace"))
    builder.add("Text", "NbspNormalize"            , ApplyFormatting.Bind(NbspNormalize, "replace"))
    builder.add("Text", "RepeatText"               , ApplyFormatting.Bind(RepeatText, "replace"))
    builder.add("Text", "TruncateText"             , ApplyFormatting.Bind(TruncateText, "replace"))
    builder.add("Text", "TransliterateGreekToLatin", ApplyFormatting.Bind(TransliterateGreekToLatin, "replace"))

    ; --- Case ---
    builder.add("Case", "ToCamelCase"     , ApplyFormatting.Bind(ToCamelCase, "replace"))
    builder.add("Case", "ToPascalCase"    , ApplyFormatting.Bind(ToPascalCase, "replace"))
    builder.add("Case", "ToSnakeCase"     , ApplyFormatting.Bind(ToSnakeCase, "replace"))
    builder.add("Case", "ToKebabCase"     , ApplyFormatting.Bind(ToKebabCase, "replace"))
    builder.add("Case", "ToConstantCase"  , ApplyFormatting.Bind(ToConstantCase, "replace"))
    builder.add("Case", "ToDotCase"       , ApplyFormatting.Bind(ToDotCase, "replace"))
    builder.Column("Case")
    builder.add("Case", "CamelToSnake"    , ApplyFormatting.Bind(CamelToSnake, "replace"))
    builder.add("Case", "SnakeToCamel"    , ApplyFormatting.Bind(SnakeToCamel, "replace"))
    builder.add("Case", "ToggleCamelSnake", ApplyFormatting.Bind(ToggleCamelSnake, "replace"))
    builder.add("Case", "CapitalizeWords" , ApplyFormatting.Bind(CapitalizeWords, "replace"))
    builder.add("Case", "LowerFirst"      , ApplyFormatting.Bind(LowerFirst, "replace"))
    builder.add("Case", "UpperFirst"      , ApplyFormatting.Bind(UpperFirst, "replace"))

    ; --- Lines ---
    builder.add("Lines", "TrimEachLine"             , ApplyFormatting.Bind(TrimEachLine, "replace"))
    builder.add("Lines", "RemoveTrailingWhitespace" , ApplyFormatting.Bind(RemoveTrailingWhitespace, "replace"))
    builder.add("Lines", "StripEmptyLines"          , ApplyFormatting.Bind(StripEmptyLines, "replace"))
    builder.add("Lines", "CollapseWhitespace"       , ApplyFormatting.Bind(CollapseWhitespace, "replace"))
    builder.add("Lines", "RemoveDuplicateSpaces"    , ApplyFormatting.Bind(RemoveDuplicateSpaces, "replace"))
    builder.add("Lines", "NormalizeNewlines"        , ApplyFormatting.Bind(NormalizeNewlines, "replace"))
    builder.add("Lines", "EnsureTrailingNewline"    , ApplyFormatting.Bind(EnsureTrailingNewline, "replace"))
    builder.add("Lines", "StripTrailingNewlines"    , ApplyFormatting.Bind(StripTrailingNewlines, "replace"))
    builder.add("Lines", "AddBlankLineBetween"      , ApplyFormatting.Bind(AddBlankLineBetween, "replace"))
    builder.Column("Lines")
    builder.add("Lines", "PrefixLines"              , ApplyFormatting.Bind(PrefixLines, "replace"))
    builder.add("Lines", "SuffixLines"              , ApplyFormatting.Bind(SuffixLines, "replace"))
    builder.add("Lines", "IndentLines"              , ApplyFormatting.Bind(IndentLines, "replace"))
    builder.add("Lines", "OutdentLines"             , ApplyFormatting.Bind(OutdentLines, "replace"))
    builder.add("Lines", "JoinLines"                , ApplyFormatting.Bind(JoinLines, "replace"))
    builder.add("Lines", "SplitToLines"             , ApplyFormatting.Bind(SplitToLines, "replace"))
    builder.add("Lines", "ReverseLines"             , ApplyFormatting.Bind(ReverseLines, "replace"))
    builder.add("Lines", "MirrorLines"              , ApplyFormatting.Bind(MirrorLines, "replace"))
    builder.add("Lines", "NumberLines"              , ApplyFormatting.Bind(NumberLines, "replace"))
    builder.add("Lines", "SortLines"                , ApplyFormatting.Bind(SortLines, "replace"))
    builder.add("Lines", "SortLinesNatural"         , ApplyFormatting.Bind(SortLinesNatural, "replace"))
    builder.add("Lines", "SortLinesByLength"        , ApplyFormatting.Bind(SortLinesByLength, "replace"))
    builder.add("Lines", "SortLinesReverse"         , ApplyFormatting.Bind(SortLinesReverse, "replace"))
    builder.add("Lines", "ShuffleLines"             , ApplyFormatting.Bind(ShuffleLines, "replace"))
    builder.add("Lines", "SortAndDeduplicate"       , ApplyFormatting.Bind(SortAndDeduplicate, "replace"))
    builder.add("Lines", "DeduplicateKeepOrder"     , ApplyFormatting.Bind(DeduplicateKeepOrder, "replace"))
    builder.add("Lines", "RemoveDuplicateLinesIgnoreCase", ApplyFormatting.Bind(RemoveDuplicateLinesIgnoreCase, "replace"))
    builder.add("Lines", "AlignByDelimiter"         , ApplyFormatting.Bind(AlignByDelimiter, "replace"))
    builder.add("Lines", "PadLinesLeft"             , ApplyFormatting.Bind(PadLinesLeft, "replace"))
    builder.add("Lines", "PadLinesRight"            , ApplyFormatting.Bind(PadLinesRight, "replace"))
    builder.add("Lines", "CenterLines"              , ApplyFormatting.Bind(CenterLines, "replace"))
    builder.add("Lines", "TruncateLines"            , ApplyFormatting.Bind(TruncateLines, "replace"))
    builder.add("Lines", "FilterShorterThan"        , ApplyFormatting.Bind(FilterShorterThan, "replace"))
    builder.add("Lines", "FilterLongerThan"         , ApplyFormatting.Bind(FilterLongerThan, "replace"))

    ; --- Markdown ---
    builder.add("Markdown", "WrapBold"         , ApplyFormatting.Bind(WrapBold, "replace"))
    builder.add("Markdown", "WrapItalic"       , ApplyFormatting.Bind(WrapItalic, "replace"))
    builder.add("Markdown", "WrapStrike"       , ApplyFormatting.Bind(WrapStrike, "replace"))
    builder.add("Markdown", "WrapHighlight"    , ApplyFormatting.Bind(WrapHighlight, "replace"))
    builder.add("Markdown", "WrapInlineCode"   , ApplyFormatting.Bind(WrapInlineCode, "replace"))
    builder.add("Markdown", "WrapInCodeBlock"  , ApplyFormatting.Bind(WrapInCodeBlock, "replace"))
    builder.add("Markdown", "HeadingPromote"   , ApplyFormatting.Bind(HeadingPromote, "replace"))
    builder.add("Markdown", "HeadingDemote"    , ApplyFormatting.Bind(HeadingDemote, "replace"))
    builder.add("Markdown", "LinkFromUrl"      , ApplyFormatting.Bind(LinkFromUrl, "replace"))
    builder.add("Markdown", "ImageFromUrl"     , ApplyFormatting.Bind(ImageFromUrl, "replace"))
    builder.Column("Markdown")
    builder.add("Markdown", "EscapeMarkdown"   , ApplyFormatting.Bind(EscapeMarkdown, "replace"))
    builder.add("Markdown", "StripMarkdown"    , ApplyFormatting.Bind(StripMarkdown, "replace"))
    builder.add("Markdown", "StripMdLinksKeepText", ApplyFormatting.Bind(StripMdLinksKeepText, "replace"))
    builder.add("Markdown", "StripMdLinksKeepUrl" , ApplyFormatting.Bind(StripMdLinksKeepUrl, "replace"))
    builder.add("Markdown", "BlockquoteLines"  , ApplyFormatting.Bind(BlockquoteLines, "replace"))
    builder.add("Markdown", "UnblockquoteLines", ApplyFormatting.Bind(UnblockquoteLines, "replace"))
    builder.add("Markdown", "HorizontalRule"   , ApplyFormatting.Bind(HorizontalRule, "replace"))
    builder.add("Markdown", "TableOfContents"  , ApplyFormatting.Bind(TableOfContents, "replace"))
    builder.add("Markdown", "FootnoteStub"     , ApplyFormatting.Bind(FootnoteStub, "replace"))

    ; --- Greek ---
    builder.add("Greek", "TransliterateGreekToLatin", ApplyFormatting.Bind(TransliterateGreekToLatin, "replace"))
    builder.add("Greek", "TransliterateLatinToGreek", ApplyFormatting.Bind(TransliterateLatinToGreek, "replace"))
    builder.add("Greek", "StripGreekTonos"          , ApplyFormatting.Bind(StripGreekTonos, "replace"))
    builder.add("Greek", "GreekUpper"               , ApplyFormatting.Bind(GreekUpper, "replace"))
    builder.add("Greek", "GreekLower"               , ApplyFormatting.Bind(GreekLower, "replace"))
    builder.add("Greek", "GreeklishToGreek"         , ApplyFormatting.Bind(GreeklishToGreek, "replace"))
    builder.add("Greek", "GreekToGreeklish"         , ApplyFormatting.Bind(GreekToGreeklish, "replace"))

    ; ========== ROOT COLUMN 3: data transforms ==========
    builder.Column()

    ; --- Numbers ---
    builder.add("Numbers", "SumNumbers"           , ApplyFormatting.Bind(SumNumbers, "copyResult"))
    builder.add("Numbers", "ExtractNumberStats"   , ApplyFormatting.Bind(ExtractNumberStats, "copyResult"))
    builder.add("Numbers", "CalcSumOfLines"       , ApplyFormatting.Bind(CalcSumOfLines, "replace"))
    builder.add("Numbers", "PadNumbers"           , ApplyFormatting.Bind(PadNumbers, "replace"))
    builder.add("Numbers", "IncrementNumbers"     , ApplyFormatting.Bind(IncrementNumbers, "replace"))
    builder.add("Numbers", "FormatThousands"      , ApplyFormatting.Bind(FormatThousands, "replace"))
    builder.add("Numbers", "StripThousandsSeparators", ApplyFormatting.Bind(StripThousandsSeparators, "replace"))
    builder.Column("Numbers")
    builder.add("Numbers", "LinesToNumberedMath"  , ApplyFormatting.Bind(LinesToNumberedMath, "replace"))
    builder.add("Numbers", "ArabicToRoman"        , ApplyFormatting.Bind(ArabicToRoman, "replace"))
    builder.add("Numbers", "RomanToArabic"        , ApplyFormatting.Bind(RomanToArabic, "replace"))
    builder.add("Numbers", "BytesToHuman"         , ApplyFormatting.Bind(BytesToHuman, "replace"))

    ; --- Date ---
    builder.add("Date", "NormalizeDatesIso" , ApplyFormatting.Bind(NormalizeDatesIso, "replace"))
    builder.add("Date", "DatesToUnix"       , ApplyFormatting.Bind(DatesToUnix, "replace"))
    builder.add("Date", "UnixToDate"        , ApplyFormatting.Bind(UnixToDate, "replace"))
    builder.add("Date", "SortDateLines"     , ApplyFormatting.Bind(SortDateLines, "replace"))
    builder.add("Date", "AddDaysToDates"    , ApplyFormatting.Bind(AddDaysToDates, "replace"))
    builder.add("Date", "InsertToday"       , ApplyFormatting.Bind(InsertToday, "replace"))
    builder.add("Date", "InsertNow"         , ApplyFormatting.Bind(InsertNow, "replace"))

    ; --- Encode ---
    builder.add("Encode", "Base64Encode"         , ApplyFormatting.Bind(Base64Encode, "replace"))
    builder.add("Encode", "Base64Decode"         , ApplyFormatting.Bind(Base64Decode, "replace"))
    builder.add("Encode", "HexEncode"            , ApplyFormatting.Bind(HexEncode, "replace"))
    builder.add("Encode", "HexDecode"            , ApplyFormatting.Bind(HexDecode, "replace"))
    builder.add("Encode", "UnicodeEscape"        , ApplyFormatting.Bind(UnicodeEscape, "replace"))
    builder.add("Encode", "UnicodeUnescape"      , ApplyFormatting.Bind(UnicodeUnescape, "replace"))
    builder.add("Encode", "HtmlEntitiesEncode"   , ApplyFormatting.Bind(HtmlEntitiesEncode, "replace"))
    builder.add("Encode", "HtmlEntitiesDecode"   , ApplyFormatting.Bind(HtmlEntitiesDecode, "replace"))
    builder.Column("Encode")
    builder.add("Encode", "Rot13"                , ApplyFormatting.Bind(Rot13, "replace"))
    builder.add("Encode", "EscapeBackslashes"    , ApplyFormatting.Bind(EscapeBackslashes, "replace"))
    builder.add("Encode", "UnescapeBackslashes"  , ApplyFormatting.Bind(UnescapeBackslashes, "replace"))
    builder.add("Encode", "UrlEncode"            , ApplyFormatting.Bind(UrlEncode, "replace"))
    builder.add("Encode", "UrlDecode"            , ApplyFormatting.Bind(UrlDecode, "replace"))

    ; --- HTML ---
    builder.add("HTML", "StripHtmlTags"       , ApplyFormatting.Bind(StripHtmlTags, "replace"))
    builder.add("HTML", "WrapHtmlTag"         , ApplyFormatting.Bind(WrapHtmlTag, "replace"))
    builder.add("HTML", "WrapHtmlTagAttr"     , ApplyFormatting.Bind(WrapHtmlTagAttr, "replace"))
    builder.add("HTML", "HtmlToMarkdownLite"  , ApplyFormatting.Bind(HtmlToMarkdownLite, "replace"))
    builder.add("HTML", "MarkdownLinksToHtml" , ApplyFormatting.Bind(MarkdownLinksToHtml, "replace"))
    builder.add("HTML", "DecodeHtmlEntities"  , ApplyFormatting.Bind(DecodeHtmlEntities, "replace"))
    builder.add("HTML", "ExtractHtmlAttr"     , ApplyFormatting.Bind(ExtractHtmlAttr, "copyResult"))
    builder.Column("HTML")
    builder.add("HTML", "MinifyHtml"          , ApplyFormatting.Bind(MinifyHtml, "replace"))
    builder.add("HTML", "PrettifyHtml"        , ApplyFormatting.Bind(PrettifyHtml, "replace"))
    builder.add("HTML", "MinifyCss"           , ApplyFormatting.Bind(MinifyCss, "replace"))
    builder.add("HTML", "PrettifyCss"         , ApplyFormatting.Bind(PrettifyCss, "replace"))

    ; --- Find ---
    builder.add("Find", "FindReplace"            , ApplyFormatting.Bind(FindReplace, "replace"))
    builder.add("Find", "FindReplaceAllPrompt"   , ApplyFormatting.Bind(FindReplaceAllPrompt, "replace"))
    builder.add("Find", "SurroundSelection"      , ApplyFormatting.Bind(SurroundSelection, "replace"))
    builder.add("Find", "RemoveBetween"          , ApplyFormatting.Bind(RemoveBetween, "replace"))
    builder.add("Find", "KeepBetween"            , ApplyFormatting.Bind(KeepBetween, "replace"))
    builder.add("Find", "ReplaceWhitespaceWith"  , ApplyFormatting.Bind(ReplaceWhitespaceWith, "replace"))
    builder.add("Find", "CollapseRepeatedChars"  , ApplyFormatting.Bind(CollapseRepeatedChars, "replace"))
    builder.add("Find", "TabsToSpaces"           , ApplyFormatting.Bind(TabsToSpaces, "replace"))
    builder.add("Find", "SpacesToTabs"           , ApplyFormatting.Bind(SpacesToTabs, "replace"))

    ; ========== ROOT COLUMN 4: extract / code / path ==========
    builder.Column()

    ; --- Extract ---
    builder.add("Extract", "ExtractEmails"   , ApplyFormatting.Bind(ExtractEmails, "copyResult"))
    builder.add("Extract", "ExtractUrls"     , ApplyFormatting.Bind(ExtractUrls, "copyResult"))
    builder.add("Extract", "ExtractNumbers"  , ApplyFormatting.Bind(ExtractNumbers, "copyResult"))
    builder.add("Extract", "ExtractHashtags" , ApplyFormatting.Bind(ExtractHashtags, "copyResult"))
    builder.add("Extract", "ExtractIPs"      , ApplyFormatting.Bind(ExtractIPs, "copyResult"))
    builder.add("Extract", "ExtractDates"    , ApplyFormatting.Bind(ExtractDates, "copyResult"))
    builder.add("Extract", "ExtractPhones"   , ApplyFormatting.Bind(ExtractPhones, "copyResult"))
    builder.add("Extract", "ExtractQuotes"   , ApplyFormatting.Bind(ExtractQuotes, "copyResult"))
    builder.add("Extract", "ExtractFilePaths", ApplyFormatting.Bind(ExtractFilePaths, "copyResult"))
    builder.Column("Extract")
    builder.add("Extract", "ExtractGuid"            , ApplyFormatting.Bind(ExtractGuid, "copyResult"))
    builder.add("Extract", "ExtractHexColors"       , ApplyFormatting.Bind(ExtractHexColors, "copyResult"))
    builder.add("Extract", "ExtractMarkdownLinks"   , ApplyFormatting.Bind(ExtractMarkdownLinks, "copyResult"))
    builder.add("Extract", "ExtractDomains"         , ApplyFormatting.Bind(ExtractDomains, "copyResult"))
    builder.add("Extract", "ExtractCamelIdentifiers", ApplyFormatting.Bind(ExtractCamelIdentifiers, "copyResult"))
    builder.add("Extract", "ExtractWords"           , ApplyFormatting.Bind(ExtractWords, "copyResult"))
    builder.add("Extract", "ExtractDuplicates"      , ApplyFormatting.Bind(ExtractDuplicates, "copyResult"))

    ; --- Regex ---
    builder.add("Regex", "RegexReplacePrompt"  , ApplyFormatting.Bind(RegexReplacePrompt, "replace"))
    builder.add("Regex", "RegexExtractPrompt"  , ApplyFormatting.Bind(RegexExtractPrompt, "copyResult"))
    builder.add("Regex", "KeepMatchingLines"   , ApplyFormatting.Bind(KeepMatchingLines, "replace"))
    builder.add("Regex", "RemoveMatchingLines" , ApplyFormatting.Bind(RemoveMatchingLines, "replace"))
    builder.add("Regex", "KeepNonMatchingLines", ApplyFormatting.Bind(KeepNonMatchingLines, "replace"))
    builder.add("Regex", "CountMatches"        , ApplyFormatting.Bind(CountMatches, "copyResult"))
    builder.add("Regex", "RegexSplitToLines"   , ApplyFormatting.Bind(RegexSplitToLines, "replace"))
    builder.add("Regex", "ReplaceFirstOnly"    , ApplyFormatting.Bind(ReplaceFirstOnly, "replace"))

    ; --- Code ---
    builder.add("Code", "QuoteDouble"           , ApplyFormatting.Bind(QuoteDouble, "replace"))
    builder.add("Code", "QuoteSingle"           , ApplyFormatting.Bind(QuoteSingle, "replace"))
    builder.add("Code", "Unquote"               , ApplyFormatting.Bind(Unquote, "replace"))
    builder.add("Code", "EscapeJsonString"      , ApplyFormatting.Bind(EscapeJsonString, "replace"))
    builder.add("Code", "UnescapeJsonString"    , ApplyFormatting.Bind(UnescapeJsonString, "replace"))
    builder.add("Code", "ToAHKContinuation"     , ApplyFormatting.Bind(ToAHKContinuation, "replace"))
    builder.add("Code", "ToPythonTripleQuotes"  , ApplyFormatting.Bind(ToPythonTripleQuotes, "replace"))
    builder.add("Code", "ToJsTemplateLiteral"   , ApplyFormatting.Bind(ToJsTemplateLiteral, "replace"))
    builder.add("Code", "SqlQuoteList"          , ApplyFormatting.Bind(SqlQuoteList, "replace"))
    builder.Column("Code")
    builder.add("Code", "CommentLinesAHK"       , ApplyFormatting.Bind(CommentLinesAHK, "replace"))
    builder.add("Code", "CommentLinesSlash"     , ApplyFormatting.Bind(CommentLinesSlash, "replace"))
    builder.add("Code", "CommentLinesHash"      , ApplyFormatting.Bind(CommentLinesHash, "replace"))
    builder.add("Code", "CommentLinesHtml"      , ApplyFormatting.Bind(CommentLinesHtml, "replace"))
    builder.add("Code", "UncommentLines"        , ApplyFormatting.Bind(UncommentLines, "replace"))
    builder.add("Code", "StripLineComments"     , ApplyFormatting.Bind(StripLineComments, "replace"))
    builder.add("Code", "LinesToJsArray"        , ApplyFormatting.Bind(LinesToJsArray, "replace"))
    builder.add("Code", "LinesToPythonList"     , ApplyFormatting.Bind(LinesToPythonList, "replace"))

    ; --- Path ---
    builder.add("Path", "PathToUnix"          , ApplyFormatting.Bind(PathToUnix, "replace"))
    builder.add("Path", "PathToWindows"       , ApplyFormatting.Bind(PathToWindows, "replace"))
    builder.add("Path", "Basename"            , ApplyFormatting.Bind(Basename, "replace"))
    builder.add("Path", "Dirname"             , ApplyFormatting.Bind(Dirname, "replace"))
    builder.add("Path", "RemoveExtension"     , ApplyFormatting.Bind(RemoveExtension, "replace"))
    builder.add("Path", "EnsureTrailingSlash" , ApplyFormatting.Bind(EnsureTrailingSlash, "replace"))
    builder.add("Path", "QuotePath"           , ApplyFormatting.Bind(QuotePath, "replace"))
    builder.add("Path", "UrlEncode"           , ApplyFormatting.Bind(UrlEncode, "replace"))
    builder.add("Path", "UrlDecode"           , ApplyFormatting.Bind(UrlDecode, "replace"))
    builder.Column("Path")
    builder.add("Path", "JoinPaths"           , ApplyFormatting.Bind(JoinPaths, "replace"))
    builder.add("Path", "SplitPathParts"      , ApplyFormatting.Bind(SplitPathParts, "replace"))
    builder.add("Path", "NormalizePathDots"   , ApplyFormatting.Bind(NormalizePathDots, "replace"))
    builder.add("Path", "FileUrlToPath"       , ApplyFormatting.Bind(FileUrlToPath, "replace"))
    builder.add("Path", "PathToFileUrl"       , ApplyFormatting.Bind(PathToFileUrl, "replace"))
    builder.add("Path", "EnsureExtension"     , ApplyFormatting.Bind(EnsureExtension, "replace"))
    builder.add("Path", "ChangeExtension"     , ApplyFormatting.Bind(ChangeExtension, "replace"))
    builder.add("Path", "StripDriveLetter"    , ApplyFormatting.Bind(StripDriveLetter, "replace"))
}

CopySelection(timeout := 1000) {
    old := A_Clipboard
    A_Clipboard := ""
    ; Empty clipboard so ClipWait can detect a new copy. Do not require
    ; clipboard != old — selection often matches what was already there.
    start := A_TickCount

    Loop {
        Send "{Blind}{Ctrl up}{Shift up}{Alt up}"
        Sleep 30
        SendInput "^c"

        if ClipWait(0.15, true) {
            if A_Clipboard != "" {
                stable := A_Clipboard
                Sleep 40
                if A_Clipboard = stable {
                    Send "{Blind}{Ctrl up}{Shift up}{Alt up}"
                    return A_Clipboard
                }
            }
        }

        if (A_TickCount - start > timeout)
            break
    }
    ; Fallback: some apps never clear/replace clipboard on failed copy
    if old != "" && A_Clipboard = ""
        A_Clipboard := old
    return ""
}

ActivateTargetWindow() {
    global g_targetHwnd
    if g_targetHwnd && WinExist(g_targetHwnd) {
        try WinActivate(g_targetHwnd)
        if WinWaitActive(g_targetHwnd, , 0.4)
            Sleep 40
    }
}

; ======================================================
; FORMAT WRAPPER
; ======================================================

ApplyFormatting(fns, mode := "replace", ItemName:="", ItemPos:="", Parent:="") {
    global g_pendingText, g_targetHwnd
    if (fns is Func)
        fns := [fns]

    ClipSaved := A_Clipboard

    ; Prefer text captured when the menu opened (selection is often gone by now).
    text := g_pendingText
    g_pendingText := ""
    if text = "" {
        if !g_targetHwnd
            g_targetHwnd := WinExist("A")
        ActivateTargetWindow()
        text := CopySelection()
    }

    if text = "" {
        ToolTip("FormatSelection: no text selected (or copy failed)")
        SetTimer(() => ToolTip(), -2000)
        return
    }

    ; Normalize line endings: CRLF and lone CR → LF (do NOT strip CR blindly,
    ; or CR-only text collapses into fewer "lines" for KeepMatchingLines etc.)
    text := NormalizeNewlines(text)
    result := text

    for fn in fns {
        result := fn(result)
        if result = false || result = ""
            goto Restore
    }

    ; Prompts (InputBox) steal focus — return to the editor before paste.
    ActivateTargetWindow()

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
            ToolTip("Result copied to clipboard")
            SetTimer(() => ToolTip(), -1500)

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
            A_Clipboard := ClipSaved
    }
    LogToFile(text, result)
Restore:
    return
}

LogToFile(selectionText, outputText, filename := "format_history.log") {
    logBlock := "`n"
            . FormatTime(, "yyyy-MM-dd HH:mm:ss") "`n"
            . "====================`n"
            . "selection:`n" selectionText "`n`n"
            . "--------------------------`n"
            . "output:`n" outputText "`n"

    FileAppend(logBlock, A_ScriptDir "\" filename, "UTF-8")
}

ShowAbout(*) {
    static aboutGui := 0
    if aboutGui {
        try aboutGui.Show()
        return
    }

    g := Gui("+AlwaysOnTop -MinimizeBox", "About FormatSelection")
    g.SetFont("s10", "Segoe UI")
    g.AddText("w360", "AHK FormatSelection")
    g.SetFont("s9")
    g.AddText("w360", "Text transformer toolkit for AutoHotkey v2")
    g.AddText("xm w360", "")
    g.AddText("", "Author:  Alex of Rhodes")

    g.AddText("Section", "Email:   ")
    email := g.AddText("x+0 cBlue", "alexofrhodes@gmail.com")
    email.OnEvent("Click", (*) => Run("mailto:alexofrhodes@gmail.com"))

    g.AddText("xm ys+22 Section", "GitHub:  ")
    github := g.AddText("x+0 cBlue", "https://github.com/alexofrhodes")
    github.OnEvent("Click", (*) => Run("https://github.com/alexofrhodes"))

    g.AddText("xm w360 y+16",
        "Select text anywhere, press the hotkey to open the menu, "
        . "pick a transformer.  Ctrl+Click to pin favourites.  "
        . "Shift+Click to assign a hotkey.")

    g.AddButton("w80 Default", "OK").OnEvent("Click", (*) => g.Hide())
    g.OnEvent("Close", (*) => g.Hide())
    aboutGui := g
    g.Show()
}

OpenLog(*) {
    logPath := A_ScriptDir "\format_history.log"
    if FileExist(logPath)
        Run(logPath)
    else
        MsgBox("No log file found.`n" logPath, "Open log", 48)
}

ClearLog(*) {
    logPath := A_ScriptDir "\format_history.log"
    if !FileExist(logPath) {
        MsgBox("Log is already empty.", "Clear log", 64)
        return
    }
    answer := MsgBox("Delete format_history.log?", "Clear log", 52)
    if answer = "Yes" {
        try FileDelete(logPath)
        MsgBox("Log cleared.", "Clear log", 64)
    }
}

OpenScriptFolder(*) {
    Run('explorer.exe "' A_ScriptDir '"')
}

; ======================================================
; SNIPPETS (folder-backed menu under A_ScriptDir\Snippets)
; ======================================================

SnippetsRoot() => A_ScriptDir "\Snippets"

EnsureSnippetsRoot() {
    root := SnippetsRoot()
    if !DirExist(root)
        DirCreate(root)
    return root
}

BuildSnippetsMenu() {
    global builder
    root := EnsureSnippetsRoot()
    ; Root actions
    builder.add("Snippets", "Add selection…", (*) => SaveSnippetTo(""))
    builder.add("Snippets", "Open Snippets folder", (*) => OpenSnippetsFolder(""))
    builder.add("Snippets")
    _scanSnippetsDir(root, [])
}

_scanSnippetsDir(absDir, relParts) {
    global builder
    menuPath := _snippetsMenuPath(relParts)

    ; Subfolders first
    Loop Files absDir "\*", "D" {
        if A_LoopFileAttrib ~= "[HS]"
            continue
        name := A_LoopFileName
        childRel := relParts.Clone()
        childRel.Push(name)
        childMenu := _snippetsMenuPath(childRel)
        builder.add(childMenu, "Add selection…", SaveSnippetTo.Bind(_relPath(childRel)))
        builder.add(childMenu, "Open folder", OpenSnippetsFolder.Bind(_relPath(childRel)))
        builder.add(childMenu)
        _scanSnippetsDir(A_LoopFileFullPath, childRel)
    }

    ; Files
    Loop Files absDir "\*", "F" {
        if A_LoopFileAttrib ~= "[HS]"
            continue
        fpath := A_LoopFileFullPath
        fname := A_LoopFileName
        builder.add(menuPath, fname, ApplyFormatting.Bind(SnippetLoad.Bind(fpath), "replace"))
    }
}

_snippetsMenuPath(relParts) {
    path := ["Snippets"]
    for _, p in relParts
        path.Push(p)
    return path
}

_relPath(parts) {
    if parts.Length = 0
        return ""
    return JoinArray("\", parts)
}

SnippetLoad(path, text := "") {
    try
        return FileRead(path, "UTF-8")
    catch {
        ToolTip("Snippet not found:`n" path)
        SetTimer(() => ToolTip(), -2000)
        return ""
    }
}

OpenSnippetsFolder(rel := "") {
    root := EnsureSnippetsRoot()
    folder := rel = "" ? root : root "\" StrReplace(rel, "/", "\")
    if !DirExist(folder)
        DirCreate(folder)
    Run('explorer.exe "' folder '"')
}

SaveSnippetTo(relBase := "") {
    global g_pendingText, builder
    text := g_pendingText
    if text = "" {
        ToolTip("FormatSelection: select text first, then save as snippet")
        SetTimer(() => ToolTip(), -2000)
        return
    }

    tip := "Save selection as a snippet file.`n`n"
        . "Examples:`n"
        . "  note.txt`n"
        . "  html\header.html`n"
        . "  code\sql\join.sql`n`n"
        . "Creates subfolders as needed.`n"
        . "If no extension is given, .txt is used."
    def := relBase = "" ? "snippet.txt" : ""
    ib := InputBox(tip, "Add snippet" (relBase != "" ? " → " relBase : ""), "w440 h260", def)
    if ib.Result != "OK" || Trim(ib.Value) = ""
        return

    rel := _sanitizeSnippetRel(ib.Value)
    if rel = "" {
        MsgBox("Invalid snippet name/path.", "Add snippet", 48)
        return
    }

    ; If saving from a subfolder menu, prefix unless user already typed absolute-ish under another path
    if relBase != "" {
        ; If user only typed a filename (no \), put it in this folder
        if !InStr(rel, "\")
            rel := relBase "\" rel
        else if !InStr(StrLower(rel), StrLower(relBase "\")) && SubStr(StrLower(rel), 1, StrLen(relBase) + 1) != StrLower(relBase) "\" {
            ; allow "other\file" from a subfolder menu — treat as under Snippets root (already relative)
            ; keep as-is
        }
    }

    if !RegExMatch(rel, "\.[A-Za-z0-9]+$")
        rel .= ".txt"

    root := EnsureSnippetsRoot()
    full := root "\" rel
    SplitPath(full, &fname, &dir)
    if !DirExist(dir)
        DirCreate(dir)

    if FileExist(full) {
        ans := MsgBox("Overwrite existing snippet?`n" rel, "Add snippet", 52)
        if ans != "Yes"
            return
        try FileDelete(full)
    }

    FileAppend(text, full, "UTF-8")

    ; Register menu item under Snippets\… path
    parts := StrSplit(rel, "\")
    fname := parts.Pop()
    menuPath := _snippetsMenuPath(parts)

    ; Ensure folder action buttons exist for newly created subfolders
    accum := []
    for _, p in parts {
        accum.Push(p)
        childMenu := _snippetsMenuPath(accum)
        try builder.add(childMenu, "Add selection…", SaveSnippetTo.Bind(_relPath(accum)))
        try builder.add(childMenu, "Open folder", OpenSnippetsFolder.Bind(_relPath(accum)))
        try builder.add(childMenu)  ; separator — may duplicate; ignore errors
    }

    builder.add(menuPath, fname, ApplyFormatting.Bind(SnippetLoad.Bind(full), "replace"))
    ToolTip("Snippet saved:`n" rel)
    SetTimer(() => ToolTip(), -2000)
}

_sanitizeSnippetRel(name) {
    name := Trim(name)
    name := StrReplace(name, "/", "\")
    name := RegExReplace(name, "^[\\/]+", "")
    if name = "" || InStr(name, ":") || InStr(name, "..")
        return ""
    ; strip illegal filename chars except backslash for folders
    out := ""
    Loop Parse name {
        ch := A_LoopField
        if ch = "\" {
            out .= ch
            continue
        }
        if RegExMatch(ch, '[<>:"/|?*]') || Ord(ch) < 32
            continue
        out .= ch
    }
    out := RegExReplace(out, "\\{2,}", "\")
    out := RegExReplace(out, "\\$", "")
    return Trim(out)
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

; Prompt helper — returns "" if cancelled (callers should abort with "")
_prompt(title, default := "", prompt := "") {
    ib := InputBox(prompt = "" ? title : prompt, title, , default)
    if ib.Result != "OK"
        return ""
    return ib.Value
}

NormalizeNewlines(text) {
    text := StrReplace(text, "`r`n", "`n")
    text := StrReplace(text, "`r", "`n")
    return text
}

; Map each line through callback(line, index) → string
_mapLines(text, callback) {
    lines := _splitLines(text)
    out := []
    for i, line in lines
        out.Push(callback(line, i))
    return JoinArray("`n", out)
}

; Always normalize CR/LF before splitting into lines
_splitLines(text) {
    return StrSplit(NormalizeNewlines(text), "`n")
}

; Detect CSV delimiter: tab if present on first non-empty line, else comma
_detectCsvDelim(text) {
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        return InStr(line, "`t") ? "`t" : ","
    }
    return ","
}

_parseCsvLine(line, delim := ",") {
    cols := []
    if delim = "`t" {
        for _, c in StrSplit(line, "`t")
            cols.Push(Trim(c))
        return cols
    }
    ; simple CSV with optional double-quoted fields
    i := 1
    len := StrLen(line)
    while i <= len {
        if SubStr(line, i, 1) = '"' {
            i++
            field := ""
            while i <= len {
                ch := SubStr(line, i, 1)
                if ch = '"' {
                    if i < len && SubStr(line, i + 1, 1) = '"' {
                        field .= '"'
                        i += 2
                        continue
                    }
                    i++
                    break
                }
                field .= ch
                i++
            }
            cols.Push(field)
            if SubStr(line, i, 1) = delim
                i++
        } else {
            next := InStr(line, delim, false, i)
            if !next {
                cols.Push(Trim(SubStr(line, i)))
                break
            }
            cols.Push(Trim(SubStr(line, i, next - i)))
            i := next + 1
        }
    }
    return cols
}

_parseCsvRows(text, delim := "") {
    text := NormalizeNewlines(text)
    if delim = ""
        delim := _detectCsvDelim(text)
    rows := []
    for _, line in _splitLines(text) {
        line := Trim(line)
        if line = ""
            continue
        rows.Push(_parseCsvLine(line, delim))
    }
    return rows
}

_csvEscape(val, delim := ",") {
    val := String(val)
    if InStr(val, delim) || InStr(val, '"') || InStr(val, "`n")
        return '"' StrReplace(val, '"', '""') '"'
    return val
}

_rowsToCsv(rows, delim := ",") {
    out := []
    for _, row in rows {
        cells := []
        for _, c in row
            cells.Push(_csvEscape(c, delim))
        out.Push(JoinArray(delim, cells))
    }
    return JoinArray("`n", out)
}


; Join soft-wrapped lines (single newlines) while keeping paragraph breaks,
; list markers, and table rows intact. Does not Protect/Restore — callers
; that need shielding must Protect first.
JoinSoftLineBreaks(text) {
    return RegExReplace(text, "([^\r\n.!?;·])\n(?!\n|\s*(?:[-•–*]|\d+[.)]|\|))", "$1 ")
}

IndentLevel(line) {
    if RegExMatch(line, "^(\s*)", &m)
        return StrLen(StrReplace(m[1], "`t", "    "))
    return 0
}

ParseTableRows(text) {
    rows := []
    for _, row in _splitLines(text) {
        row := Trim(row)
        if row = ""
            continue
        if RegExMatch(row, "^\s*\|?\s*-{3,}\s*(\|\s*-{3,}\s*)*\|?\s*$")
            continue
        if RegExMatch(row, "^\s*\|[-\s|:]+ \|\s*$")
            continue

        if InStr(row, "|")
            cols := StrSplit(RegExReplace(row, "^\||\|$"), "|")
        else
            cols := StrSplit(row, ",")

        for i, v in cols
            cols[i] := Trim(v)

        if cols.Length
            rows.Push(cols)
    }
    return rows
}

BuildMarkdownTable(headers, bodyRows) {
    maxCols := headers.Length
    for _, row in bodyRows
        maxCols := Max(maxCols, row.Length)

    while headers.Length < maxCols
        headers.Push("Column " headers.Length + 1)

    md := "| " JoinArray(" | ", headers) " |`n|"
    Loop maxCols
        md .= "--------|"
    md .= "`n"

    for _, row in bodyRows {
        while row.Length < maxCols
            row.Push("")
        md .= "| " JoinArray(" | ", row) " |`n"
    }
    return md
}

; ======================================================
; SENTENCE / PARAGRAPH
; ======================================================

RemoveSentenceBreaks(text) {
    lists := []
    tables := []
    text := Protect(text, "(?m)^\s*(?:\d+[.)]|[-•–*])\s+.*$", lists, "LIST")
    text := Protect(text, "(?m)(?:^\|.*\|\R)+", tables, "TABLE")

    text := JoinSoftLineBreaks(text)

    text := Restore(text, lists, "LIST")
    text := Restore(text, tables, "TABLE")
    return text
}

SentencePerLine(text) {
    codeBlocks := []
    tables := []
    urls := []
    lists := []
    abbrevs := []
    ellipses := []
    decimals := []

    text := Protect(text, "(?s)\x60{3}.*?\x60{3}", codeBlocks, "CODE")
    text := Protect(text, "(?m)(?:^\|.*\|\R)+", tables, "TABLE")
    text := Protect(text, "https?://[^\s\)\]\}]+", urls, "URL")
    text := Protect(text, "(?m)^\s*(?:\d+[.)]|[-•–*])\s+.*$", lists, "LIST")

    ; Protect ellipsis before abbreviation / sentence split
    text := Protect(text, "\.{3}|…", ellipses, "ELLIP")

    ; Multi-dot abbreviations (protect whole token so internal periods are not split points)
    ; English: e.g. i.e. U.S. a.m. p.m. Ph.D. …
    ; Greek: π.χ. λ.χ. κ.λπ. κ.ά. κ.ο.κ. π.Χ. μ.Χ. π.μ. μ.μ. Α.Ε. …
    multiDot := "(?i)(?:e\.g|i\.e|U\.S|U\.K|a\.m|p\.m|Ph\.D|M\.D|B\.A|M\.A"
        . "|π\.χ|λ\.χ|κ\.λπ|κ\.λ\.π|κ\.ά|κ\.α|κ\.ο\.κ|π\.Χ|μ\.Χ|π\.μ|μ\.μ|α\.α|ο\.π|τ\.μ|Α\.Ε|Ε\.Π\.Ε)\."
    text := Protect(text, multiDot, abbrevs, "ABBR")

    ; Word-form abbreviations ending in a period
    ; Use lookbehind instead of \b so Greek letters count as word chars
    wordAbbr := "(?i)(?<![A-Za-zΑ-Ωα-ωΆΈΉΊΌΎΏάέήίόύώΐΰ0-9])(?:Mr|Mrs|Ms|Dr|Prof|Sr|Jr|vs|etc|Inc|Ltd|Dept|approx|fig|vol|pp|No|St"
        . "|δηλ|κτλ|κλπ|βλ|πρβλ|πβ|αρ|αι|δρ|σελ|τόμ|τομ|κεφ|σημ|περ|χλμ|τηλ|οδ|αγ|στ|κκ|γραμ|εκ|ΥΓ|υγ)\."
    text := Protect(text, wordAbbr, abbrevs, "ABBR")

    ; Single-letter initials: "H. Rackham", "Α. Παπαδόπουλος", "J. R. R. Tolkien"
    text := Protect(text, "(?<![A-Za-zΑ-Ωα-ωΆΈΉΊΌΎΏάέήίόύώΐΰ0-9])[A-ZΑ-ΩΆΈΉΊΌΎΏ]\.", abbrevs, "ABBR")

    ; Digits around a decimal point (3.14, v2.0)
    text := Protect(text, "\d+\.\d+", decimals, "DEC")

    text := RegExReplace(text, "[ \t]+", " ")
    text := JoinSoftLineBreaks(text)

    ; Split on . ! ? followed by whitespace (not ; or ·)
    text := RegExReplace(text, "([.!?])([^\S\r\n]+)", "$1`n")
    text := RegExReplace(text, "`n{3,}", "`n`n")

    ; Trim trailing spaces on each line
    lines := _splitLines(text)
    for i, line in lines
        lines[i] := RTrim(line, " `t")
    text := JoinArray("`n", lines)

    text := Restore(text, decimals, "DEC")
    text := Restore(text, abbrevs, "ABBR")
    text := Restore(text, ellipses, "ELLIP")
    text := Restore(text, lists, "LIST")
    text := Restore(text, urls, "URL")
    text := Restore(text, tables, "TABLE")
    text := Restore(text, codeBlocks, "CODE")

    return text
}

; ======================================================
; LIST / TABLE CONVERSIONS
; ======================================================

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
    lines := _splitLines(text)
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

    if DetectHeader {
        header := table.RemoveAt(1)
        return BuildMarkdownTable(header, table)
    }

    headers := []
    Loop maxCols
        headers.Push("Column " A_Index)
    return BuildMarkdownTable(headers, table)
}

indentedListToTable(listText, MaxColumns := "") {
    lines := _splitLines(listText)
    table := []
    maxCols := 0
    currentRow := ""

    for _, line in lines {
        if line = "" || RegExMatch(line, "^\s*$")
            continue

        if RegExMatch(line, "^[-*•]\s+(.*)$", &m) {
            if (currentRow)
                table.Push(currentRow)
            currentRow := [Trim(m[1], " `t|")]
        } else if RegExMatch(line, "^\s+[-*•]\s+(.*)$", &m) {
            if (currentRow)
                currentRow.Push(Trim(m[1], " `t|"))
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

    headers := []
    Loop MaxColumns
        headers.Push("Column " A_Index)
    return BuildMarkdownTable(headers, table)
}

TableToFlatList(text, colSeparator := " | ") {
    out := ""
    for _, cols in ParseTableRows(text) {
        if cols.Length = 0
            continue
        out .= "- " JoinArray(colSeparator, cols) "`n"
    }
    return out
}

TableToIndentedList(tableText) {
    out := ""
    for _, cols in ParseTableRows(tableText) {
        if cols.Length = 0
            continue
        out .= "- " cols[1] "`n"
        for i, v in cols
            if i > 1 && v != ""
                out .= "  - " v "`n"
    }
    return out
}

BulletizeLines(text) {
    out := []
    for _, line in _splitLines(text) {
        trimmed := Trim(line, "`r")
        if Trim(trimmed, " `t") = ""
            continue
        cleaned := RegExReplace(trimmed, "^\s*(?:[-•–*]|\d+[.)])\s*", "")
        out.Push("- " Trim(cleaned))
    }
    return JoinArray("`n", out)
}

NumberedList(text) {
    out := []
    n := 0
    for _, line in _splitLines(text) {
        trimmed := Trim(line, "`r")
        if Trim(trimmed, " `t") = ""
            continue
        cleaned := RegExReplace(trimmed, "^\s*(?:[-•–*]|\d+[.)])\s*", "")
        n++
        out.Push(n ". " Trim(cleaned))
    }
    return JoinArray("`n", out)
}

StripListMarkers(text) {
    out := []
    for _, line in _splitLines(text) {
        trimmed := Trim(line, "`r")
        if Trim(trimmed, " `t") = "" {
            out.Push("")
            continue
        }
        cleaned := RegExReplace(trimmed, "^(\s*)(?:[-•–*]|\d+[.)])\s+", "$1")
        cleaned := RegExReplace(cleaned, "^(\s*)\[[ xX]\]\s+", "$1")
        out.Push(cleaned)
    }
    return JoinArray("`n", out)
}

; ======================================================
; FLATTEN / UNFLATTEN
; ======================================================

FlattenIndentedList(text) {
    items := []
    for _, line in _splitLines(text) {
        if Trim(line, " `t`r") = ""
            continue
        if !RegExMatch(line, "^(\s*)[-*•]\s+(.*)$", &m)
            continue
        items.Push({level: IndentLevel(m[1]), text: Trim(m[2])})
    }

    out := []
    stack := []
    for i, item in items {
        while stack.Length && stack[stack.Length].level >= item.level
            stack.Pop()
        stack.Push(item)

        isLeaf := (i = items.Length) || (items[i + 1].level <= item.level)
        if isLeaf {
            path := []
            for _, node in stack
                path.Push(node.text)
            out.Push(JoinArray(" > ", path))
        }
    }
    return JoinArray("`n", out)
}

UnflattenIndentedList(text) {
    seen := Map()
    out := []
    for _, line in _splitLines(text) {
        line := Trim(line, "`r")
        if Trim(line, " `t") = ""
            continue

        parts := StrSplit(line, ">")
        pathSoFar := ""
        depth := 0
        for _, part in parts {
            part := Trim(part)
            if part = ""
                continue
            depth++
            pathSoFar := pathSoFar = "" ? part : pathSoFar " > " part
            if seen.Has(pathSoFar)
                continue
            seen[pathSoFar] := true
            indent := ""
            Loop depth - 1
                indent .= "  "
            out.Push(indent "- " part)
        }
    }
    return JoinArray("`n", out)
}

_FlattenJSONWalk(value, prefix, &flat) {
    if value is Map {
        for key, child in value {
            path := prefix = "" ? key : prefix "." key
            _FlattenJSONWalk(child, path, &flat)
        }
    } else if value is Array {
        for i, child in value {
            path := prefix = "" ? i : prefix "." i
            _FlattenJSONWalk(child, path, &flat)
        }
    } else {
        flat[prefix] := value
    }
}

FlattenJSON(jsonText) {
    obj := JSON.Load(jsonText)
    if !IsObject(obj)
        return ""

    flat := Map()
    _FlattenJSONWalk(obj, "", &flat)
    return JSON.Dump(flat, true)
}

UnflattenJSON(jsonText) {
    flat := JSON.Load(jsonText)
    if !(flat is Map)
        return ""

    ; Maps-only nesting for reliable dotted-key round-trips
    root := Map()
    for path, value in flat {
        parts := StrSplit(path, ".")
        cur := root
        Loop parts.Length - 1 {
            key := parts[A_Index]
            if !cur.Has(key) || !(cur[key] is Map)
                cur[key] := Map()
            cur := cur[key]
        }
        cur[parts[parts.Length]] := value
    }
    return JSON.Dump(root, true)
}

FlattenTable(text) {
    rows := ParseTableRows(text)
    if rows.Length = 0
        return ""

    headers := rows.RemoveAt(1)
    out := []
    for _, row in rows {
        pairs := []
        for i, h in headers {
            val := (i <= row.Length) ? row[i] : ""
            pairs.Push(h ": " val)
        }
        out.Push(JoinArray("; ", pairs))
    }
    return JoinArray("`n", out)
}

UnflattenToTable(text) {
    lines := _splitLines(text)
    rows := []
    headers := []
    headerIndex := Map()

    for _, line in lines {
        line := Trim(line)
        if line = ""
            continue

        ; Support "key: value; key2: value2" or "a > b > c"
        if InStr(line, ":") && (InStr(line, ";") || RegExMatch(line, "^[^:]+:\s*.+$")) {
            parts := StrSplit(line, ";")
            rowMap := Map()
            for _, part in parts {
                part := Trim(part)
                if part = ""
                    continue
                if RegExMatch(part, "^([^:]+):\s*(.*)$", &m) {
                    key := Trim(m[1])
                    val := Trim(m[2])
                    if !headerIndex.Has(key) {
                        headers.Push(key)
                        headerIndex[key] := headers.Length
                    }
                    rowMap[key] := val
                }
            }
            rows.Push(rowMap)
        } else if InStr(line, ">") {
            parts := StrSplit(line, ">")
            for i, p in parts
                parts[i] := Trim(p)
            while headers.Length < parts.Length {
                headers.Push("Column " headers.Length + 1)
                headerIndex[headers[headers.Length]] := headers.Length
            }
            rowMap := Map()
            for i, p in parts
                rowMap[headers[i]] := p
            rows.Push(rowMap)
        } else {
            ; fallback: single column
            if headers.Length = 0 {
                headers.Push("Column 1")
                headerIndex["Column 1"] := 1
            }
            rows.Push(Map(headers[1], line))
        }
    }

    if rows.Length = 0
        return ""

    body := []
    for _, rowMap in rows {
        cols := []
        for _, h in headers
            cols.Push(rowMap.Has(h) ? rowMap[h] : "")
        body.Push(cols)
    }
    return BuildMarkdownTable(headers, body)
}

; ======================================================
; JSON
; ======================================================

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
    rows := _splitLines(text)
    result := Map()
    parent := ""

    for _, line in rows {
        if Trim(line, " `t`r") = ""
            continue

        ; Top-level only (no leading indent) — mirrors indentedListToTable
        if RegExMatch(line, "^[-*•]\s+(.*)$", &m) {
            parent := Trim(m[1])
            result[parent] := []
            continue
        }

        if parent != "" && RegExMatch(line, "^\s+[-*•]\s+(.*)$", &m) {
            result[parent].Push(Trim(m[1]))
        }
    }

    return JSON.Dump(result, true)
}

JSONToTable(jsonText) {
    obj := JSON.Load(jsonText)
    if !IsObject(obj)
        return ""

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

    body := []
    for _, rowObj in obj {
        cols := []
        for _, key in headers
            cols.Push(rowObj.Has(key) ? rowObj[key] : "")
        body.Push(cols)
    }
    return BuildMarkdownTable(headers, body)
}

TableToJSON(text) {
    rows := ParseTableRows(text)
    if rows.Length = 0
        return ""

    header := rows.RemoveAt(1)
    outArray := []

    for _, cols in rows {
        obj := Map()
        for i, key in header {
            val := (i <= cols.Length) ? cols[i] : ""
            obj[key] := val
        }
        outArray.Push(obj)
    }

    return JSON.Dump(outArray, true)
}

PrettyJSON(text) {
    obj := JSON.Load(text)
    return JSON.Dump(obj, true)
}

MinifyJSON(text) {
    obj := JSON.Load(text)
    return JSON.Dump(obj, false)
}

; ======================================================
; REGEX / EXTRACT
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

ExtractUrls(text) {
    urls := Map()
    pattern := "https?://[^\s\)\]\}<>]+"
    pos := 1

    while pos := RegExMatch(text, pattern, &m, pos) {
        url := RTrim(m[0], ".,;:!?" . Chr(34) . "'")
        urls[url] := true
        pos += m.Len
    }

    output := ""
    for url in urls
        output .= url "`n"
    return RTrim(output, "`n")
}

ExtractNumbers(text) {
    nums := []
    pattern := "-?\d+(?:\.\d+)?"
    pos := 1

    while pos := RegExMatch(text, pattern, &m, pos) {
        nums.Push(m[0])
        pos += m.Len
    }
    return JoinArray("`n", nums)
}

ExtractHashtags(text) {
    tags := Map()
    pattern := "#[\w]+"
    pos := 1

    while pos := RegExMatch(text, pattern, &m, pos) {
        tags[StrLower(m[0])] := true
        pos += m.Len
    }

    output := ""
    for tag in tags
        output .= tag "`n"
    return RTrim(output, "`n")
}

; ======================================================
; MARKDOWN
; ======================================================

PrettifyMarkdownTable(text) {
    lines := _splitLines(text)
    tableData := []
    colWidths := []

    for _, line in lines {
        line := Trim(line)
        if line = ""
            continue

        isDivider := RegExMatch(RegExReplace(line, "[\s|:-]"), "^$")
        cols := StrSplit(RegExReplace(line, "^\||\|$"), "|")
        rowCells := []

        for i, cell in cols {
            cell := Trim(cell)
            rowCells.Push(cell)

            if !isDivider {
                if (colWidths.Length < i)
                    colWidths.Push(Max(StrLen(cell), 3))
                else
                    colWidths[i] := Max(colWidths[i], StrLen(cell))
            }
        }
        tableData.Push({cells: rowCells, isDivider: isDivider})
    }

    if tableData.Length = 0
        return ""

    out := ""
    for _, rowObj in tableData {
        rowStr := "|"
        for colIndex, cell in rowObj.cells {
            width := (colIndex <= colWidths.Length) ? colWidths[colIndex] : 3

            if rowObj.isDivider {
                dashes := ""
                Loop width
                    dashes .= "-"
                rowStr .= " " dashes " |"
            } else {
                rowStr .= " " Format("{:-" width "}", cell) " |"
            }
        }
        out .= rowStr "`n"
    }
    return RTrim(out, "`n")
}

WrapInCodeBlock(text) {
    ib := InputBox("Enter language syntax label (e.g. ahk, sql, json, md):", "Code Block Wrapper", , "ahk")
    if ib.Result != "OK"
        return text

    lang := ib.Value
    return "``````" lang "`n" RTrim(text, "`r`n") "`n``````"
}

StripMarkdown(text) {
    out := text
    out := RegExReplace(out, "(?s)\x60{3}.*?\x60{3}", "")
    ; strip inline code fences without RegExReplace Func callback (needs AHK v2.1+)
    pos := 1
    rebuilt := ""
    last := 1
    while pos := RegExMatch(out, "\x60+[^\n\x60]+\x60+", &m, pos) {
        rebuilt .= SubStr(out, last, m.Pos - last)
        rebuilt .= RegExReplace(m[0], "^\x60+|\x60+$", "")
        pos := m.Pos + m.Len
        last := pos
    }
    out := rebuilt SubStr(out, last)
    out := RegExReplace(out, "(?m)^#{1,6}\s*", "")
    out := RegExReplace(out, "\*\*([^*]+)\*\*", "$1")
    out := RegExReplace(out, "__([^_]+)__", "$1")
    out := RegExReplace(out, "\*([^*]+)\*", "$1")
    out := RegExReplace(out, "_([^_]+)_", "$1")
    out := RegExReplace(out, "\[([^\]]+)\]\([^)]+\)", "$1")
    out := RegExReplace(out, "(?m)^\s*>\s?", "")
    out := RegExReplace(out, "(?m)^\s*[-*•]\s+", "")
    out := RegExReplace(out, "(?m)^\s*\d+[.)]\s+", "")
    return out
}

TaskListToggle(text) {
    out := []
    for _, line in _splitLines(text) {
        line := Trim(line, "`r")
        if RegExMatch(line, "^(\s*[-*+]\s+)\[ \]\s*(.*)$", &m)
            out.Push(m[1] "[x] " m[2])
        else if RegExMatch(line, "^(\s*[-*+]\s+)\[x\]\s*(.*)$", &m)
            out.Push(m[1] "[ ] " m[2])
        else if RegExMatch(line, "^(\s*[-*+]\s+)\[X\]\s*(.*)$", &m)
            out.Push(m[1] "[ ] " m[2])
        else if RegExMatch(line, "^(\s*)[-*+]\s+(.*)$", &m) && !RegExMatch(line, "^\s*[-*+]\s+\[")
            out.Push(m[1] "- [ ] " m[2])
        else
            out.Push(line)
    }
    return JoinArray("`n", out)
}

; ======================================================
; TEXT
; ======================================================

Slugify(text) {
    slug := StrLower(text)
    slug := RegExReplace(slug, "[^a-z0-9\s-]", "")
    slug := RegExReplace(slug, "[\s_]+", "-")
    slug := RegExReplace(slug, "-{2,}", "-")
    return Trim(slug, "-")
}

TitleCase(text) {
    return RegExReplace(StrLower(text), "(?:^|[^a-zA-Z'])\K[a-zA-Z]", (m) => StrUpper(m[0]))
}

UpperCase(text) {
    return StrUpper(text)
}

LowerCase(text) {
    return StrLower(text)
}

ReverseLines(text) {
    lines := _splitLines(text)
    out := []
    Loop lines.Length
        out.Push(Trim(lines[lines.Length - A_Index + 1], "`r"))
    return JoinArray("`n", out)
}

NumberLines(text) {
    lines := _splitLines(text)
    width := StrLen(lines.Length)
    out := []
    for i, line in lines
        out.Push(Format("{:" width "}", i) ". " Trim(line, "`r"))
    return JoinArray("`n", out)
}

TrimEachLine(text) {
    out := []
    for _, line in _splitLines(text)
        out.Push(Trim(line, "`r `t"))
    return JoinArray("`n", out)
}

CollapseWhitespace(text) {
    text := RegExReplace(text, "[ \t]+", " ")
    text := RegExReplace(text, "`n{3,}", "`n`n")
    return Trim(text, " `t`n`r")
}

; ======================================================
; OTHER
; ======================================================

SortAndDeduplicate(text) {
    lines := []
    for _, line in _splitLines(text) {
        cleaned := Trim(line, "`r`n ")
        if cleaned != ""
            lines.Push(cleaned)
    }
    if lines.Length = 0
        return ""
    return Sort(JoinArray("`n", lines), "U")
}

SortLines(text) {
    lines := []
    for _, line in _splitLines(text) {
        cleaned := Trim(line, "`r`n")
        if cleaned != ""
            lines.Push(cleaned)
    }
    if lines.Length = 0
        return ""
    return Sort(JoinArray("`n", lines))
}

DeduplicateKeepOrder(text) {
    seen := Map()
    outArray := []
    lines := _splitLines(text)

    for _, line in lines {
        cleaned := Trim(line, "`r ")
        if cleaned != "" && !seen.Has(cleaned) {
            seen[cleaned] := true
            outArray.Push(line)
        }
    }
    return JoinArray("`n", outArray)
}

AlignByDelimiter(text) {
    sample := "One delimiter (spaces OK), e.g.  - `n"
        . "or: =`n`n"
        . "Several as quoted CSV, e.g.`n"
        . '", ","?"," - "`n'
        . 'or: "=",":"'
    ib := InputBox(sample, "Align by delimiter(s)", "w440 h200", '", "')
    if ib.Result != "OK" || ib.Value == ""
        return text

    delims := _parseDelimiterList(ib.Value)
    if delims.Length = 0
        return text

    ; Longest match first (so " - " wins over "-")
    Loop delims.Length - 1 {
        i := A_Index
        Loop delims.Length - i {
            j := A_Index
            if StrLen(delims[j]) < StrLen(delims[j + 1]) {
                tmp := delims[j]
                delims[j] := delims[j + 1]
                delims[j + 1] := tmp
            }
        }
    }

    lines := _splitLines(text)
    parsed := []
    colWidths := []

    for _, line in lines {
        parts := _splitLineByDelims(line, delims)
        if parts.delims.Length = 0 {
            parsed.Push({fields: [line], delims: [], align: false})
            continue
        }
        ; Trim field edges for stable padding
        fields := []
        for i, f in parts.fields {
            if i = 1
                fields.Push(RTrim(f))
            else if i = parts.fields.Length
                fields.Push(LTrim(f))
            else
                fields.Push(Trim(f))
        }
        for i, f in fields {
            if colWidths.Length < i
                colWidths.Push(StrLen(f))
            else
                colWidths[i] := Max(colWidths[i], StrLen(f))
        }
        parsed.Push({fields: fields, delims: parts.delims, align: true})
    }

    out := []
    for _, item in parsed {
        if !item.align {
            out.Push(item.fields[1])
            continue
        }
        row := ""
        for i, f in item.fields {
            width := (i <= colWidths.Length) ? colWidths[i] : StrLen(f)
            ; Last column: no trailing pad required
            if i < item.fields.Length
                row .= Format("{:-" width "}", f) item.delims[i]
            else
                row .= f
        }
        out.Push(row)
    }
    return JoinArray("`n", out)
}

; Parse delimiter spec: whole string = one delim (spaces kept), or CSV of quoted tokens
_parseDelimiterList(spec) {
    if spec = ""
        return []
    ; Quoted list like: ", ","?"," - "
    if InStr(spec, '"')
        return _parseCsvLine(Trim(spec), ",")
    ; Single delimiter — do not Trim (spaces are significant), e.g. " - " or ", "
    return [spec]
}

; Split line on any of delims (already longest-first). Keeps which delim was used.
_splitLineByDelims(line, delims) {
    fields := []
    usedDelims := []
    pos := 1
    len := StrLen(line)
    while pos <= len {
        foundAt := 0
        foundDelim := ""
        for _, d in delims {
            if d = ""
                continue
            p := InStr(line, d, false, pos)
            if p && (!foundAt || p < foundAt || (p = foundAt && StrLen(d) > StrLen(foundDelim))) {
                foundAt := p
                foundDelim := d
            }
        }
        if !foundAt {
            fields.Push(SubStr(line, pos))
            break
        }
        fields.Push(SubStr(line, pos, foundAt - pos))
        usedDelims.Push(foundDelim)
        pos := foundAt + StrLen(foundDelim)
        if pos > len {
            fields.Push("")  ; trailing delimiter
            break
        }
    }
    if fields.Length = 0
        fields.Push(line)
    return {fields: fields, delims: usedDelims}
}

StripEmptyLines(text) {
    lines := _splitLines(text)
    out := []

    for _, line in lines {
        if Trim(line, "`r`n `t") != ""
            out.Push(Trim(line, "`r"))
    }
    return JoinArray("`n", out)
}

NormalizeCurlyQuotes(text) {
    out := text
    out := StrReplace(out, "“", '"')
    out := StrReplace(out, "”", '"')
    out := StrReplace(out, "‘", "'")
    out := StrReplace(out, "’", "'")
    out := StrReplace(out, "—", "--")
    return out
}

RemoveTrailingWhitespace(text) {
    return _mapLines(text, (line, *) => RTrim(line, " `t"))
}

TransliterateGreekToLatin(text) {
    xlat := Map(
        "α","a", "ά","a", "Α","A", "Ά","A",
        "β","b", "Β","B",
        "γ","g", "Γ","G",
        "δ","d", "Δ","D",
        "ε","e", "έ","e", "Ε","E", "Έ","E",
        "ζ","z", "Ζ","Z",
        "η","i", "ή","i", "Η","I", "Ή","I",
        "θ","th", "Θ","Th",
        "ι","i", "ί","i", "ϊ","i", "ΐ","i", "Ι","I", "Ί","I", "Ϊ","I",
        "κ","k", "Κ","K",
        "λ","l", "Λ","L",
        "μ","m", "Μ","M",
        "ν","n", "Ν","N",
        "ξ","x", "Ξ","X",
        "ο","o", "ό","o", "Ο","O", "Ό","O",
        "π","p", "Π","P",
        "ρ","r", "Ρ","R",
        "σ","s", "ς","s", "Σ","S",
        "τ","t", "Τ","T",
        "υ","y", "ύ","y", "ϋ","y", "ΰ","y", "Υ","Y", "Ύ","Y", "Ϋ","Y",
        "φ","f", "Φ","F",
        "χ","ch", "Χ","Ch",
        "ψ","ps", "Ψ","Ps",
        "ω","o", "ώ","o", "Ω","O", "Ώ","O"
    )
    out := ""
    Loop Parse text {
        ch := A_LoopField
        out .= xlat.Has(ch) ? xlat[ch] : ch
    }
    return out
}

; ======================================================
; LIST (extra)
; ======================================================

IncreaseListIndent(text) {
    return _mapLines(text, (line, *) =>
        RegExMatch(line, "^\s*([-*•+]|\d+[.)])\s") ? "  " line : line)
}

DecreaseListIndent(text) {
    return _mapLines(text, (line, *) =>
        RegExMatch(line, "^  ") ? SubStr(line, 3) : RegExMatch(line, "^\t") ? SubStr(line, 2) : line)
}

SortListItems(text) {
    lines := _splitLines(text)
    out := []
    group := []
    flush() {
        if group.Length = 0
            return
        bodies := []
        for _, g in group
            bodies.Push(g.body)
        sorted := Sort(JoinArray("`n", bodies))
        i := 0
        for _, body in StrSplit(sorted, "`n") {
            i++
            ; rematch original markers by sorted body order — rebuild from sorted bodies with first marker style
            prefix := group[1].prefix
            out.Push(prefix body)
        }
        group := []
    }
    for _, line in lines {
        line := Trim(line, "`r")
        if RegExMatch(line, "^(\s*(?:[-*•+]|\d+[.)])\s+)(.*)$", &m) {
            group.Push({prefix: m[1], body: m[2]})
        } else {
            flush()
            out.Push(line)
        }
    }
    flush()
    return JoinArray("`n", out)
}

CheckboxAdd(text) {
    cb(line, *) {
        if RegExMatch(line, "^\s*[-*+]\s+\[[ xX]\]")
            return line
        if RegExMatch(line, "^(\s*)[-*+]\s+(.*)$", &m)
            return m[1] "- [ ] " m[2]
        if Trim(line, " `t") = ""
            return line
        return "- [ ] " Trim(line)
    }
    return _mapLines(text, cb)
}

; ======================================================
; MARKDOWN (extra)
; ======================================================

WrapBold(text) => "**" RTrim(text, "`r`n") "**"
WrapItalic(text) => "*" RTrim(text, "`r`n") "*"
WrapInlineCode(text) => Chr(96) RTrim(text, "`r`n") Chr(96)

HeadingPromote(text) {
    cb(line, *) {
        if RegExMatch(line, "^(#{1,5})\s+(.*)$", &m)
            return m[1] "# " m[2]
        if Trim(line) != "" && !RegExMatch(line, "^#")
            return "# " Trim(line)
        return line
    }
    return _mapLines(text, cb)
}

HeadingDemote(text) {
    cb(line, *) {
        if RegExMatch(line, "^(#{2,6})\s+(.*)$", &m)
            return SubStr(m[1], 2) " " m[2]
        if RegExMatch(line, "^#\s+(.*)$", &m)
            return m[1]
        return line
    }
    return _mapLines(text, cb)
}

LinkFromUrl(text) {
    t := Trim(text, " `t`r`n")
    if RegExMatch(t, "^(.+?)\s*\|\s*(https?://\S+)$", &m)
        return "[" Trim(m[1]) "](" m[2] ")"
    if RegExMatch(t, "^(https?://\S+)$", &m) {
        title := _prompt("Link title", "link", "Title for markdown link:")
        if title = ""
            return ""
        return "[" title "](" m[1] ")"
    }
    url := _prompt("URL", "https://", "URL to wrap selection as link text:")
    if url = ""
        return ""
    return "[" t "](" url ")"
}

EscapeMarkdown(text) {
    special := "\`*_{}[]()#+-.!|" Chr(96)
    out := ""
    Loop Parse text {
        ch := A_LoopField
        out .= InStr(special, ch) ? "\" ch : ch
    }
    return out
}

; ======================================================
; TEXT (extra)
; ======================================================

SwapCase(text) {
    out := ""
    Loop Parse text {
        ch := A_LoopField
        if ch ~= "[A-Z]"
            out .= StrLower(ch)
        else if ch ~= "[a-z]"
            out .= StrUpper(ch)
        else
            out .= ch
    }
    return out
}

SentenceCase(text) {
    text := StrLower(text)
    pos := 1
    while pos := RegExMatch(text, "(?:^|[.!?]\s+)\K[a-z]", &m, pos) {
        text := SubStr(text, 1, m.Pos - 1) StrUpper(m[0]) SubStr(text, m.Pos + 1)
        pos := m.Pos + 1
    }
    return text
}

RemoveDuplicateSpaces(text) {
    return RegExReplace(text, "[ \t]+", " ")
}

EnsureTrailingNewline(text) {
    text := NormalizeNewlines(text)
    return RegExMatch(text, "`n$") ? text : text "`n"
}

StripTrailingNewlines(text) {
    return RTrim(NormalizeNewlines(text), "`n")
}

PrefixLines(text) {
    ib := InputBox("Text to prepend to each line:", "Prefix", , "")
    if ib.Result != "OK"
        return ""
    prefix := ib.Value
    return _mapLines(text, (line, *) => prefix line)
}

SuffixLines(text) {
    ib := InputBox("Text to append to each line:", "Suffix", , "")
    if ib.Result != "OK"
        return ""
    suffix := ib.Value
    return _mapLines(text, (line, *) => line suffix)
}

IndentLines(text) {
    n := _prompt("Indent width", "4", "Number of spaces to indent:")
    if n = ""
        return ""
    n := Integer(n)
    pad := ""
    Loop n
        pad .= " "
    return _mapLines(text, (line, *) => pad line)
}

OutdentLines(text) {
    n := _prompt("Outdent width", "4", "Max spaces (or one tab) to remove:")
    if n = ""
        return ""
    n := Integer(n)
    cb(line, *) {
        if RegExMatch(line, "^\t")
            return SubStr(line, 2)
        removed := 0
        while removed < n && SubStr(line, 1, 1) = " " {
            line := SubStr(line, 2)
            removed++
        }
        return line
    }
    return _mapLines(text, cb)
}

JoinLines(text) {
    ib := InputBox("Join lines with:", "Join delimiter", , ", ")
    if ib.Result != "OK"
        return ""
    delim := ib.Value
    parts := []
    for _, line in _splitLines(text) {
        line := Trim(line, "`r")
        if Trim(line, " `t") != ""
            parts.Push(Trim(line))
    }
    return JoinArray(delim, parts)
}

SplitToLines(text) {
    ib := InputBox("Split on delimiter:", "Split to lines", , ", ")
    if ib.Result != "OK"
        return ""
    delim := ib.Value
    if delim = ""
        return text
    parts := StrSplit(NormalizeNewlines(text), delim)
    out := []
    for _, p in parts
        out.Push(Trim(p))
    return JoinArray("`n", out)
}

WrapText(text) {
    w := _prompt("Wrap width", "80", "Max characters per line:")
    if w = ""
        return ""
    width := Integer(w)
    if width < 8
        width := 8

    codeBlocks := []
    urls := []
    text := Protect(text, "(?s)\x60{3}.*?\x60{3}", codeBlocks, "CODE")
    text := Protect(text, "https?://[^\s\)\]\}]+", urls, "URL")

    paras := StrSplit(NormalizeNewlines(text), "`n`n")
    outParas := []
    for _, para in paras {
        para := Trim(RegExReplace(para, "`n", " "), " `t")
        if para = "" {
            outParas.Push("")
            continue
        }
        words := StrSplit(para, " ")
        line := ""
        lines := []
        for _, word in words {
            if word = ""
                continue
            candidate := line = "" ? word : line " " word
            if StrLen(candidate) > width && line != "" {
                lines.Push(line)
                line := word
            } else {
                line := candidate
            }
        }
        if line != ""
            lines.Push(line)
        outParas.Push(JoinArray("`n", lines))
    }
    text := JoinArray("`n`n", outParas)
    text := Restore(text, urls, "URL")
    text := Restore(text, codeBlocks, "CODE")
    return text
}

UnwrapParagraphs(text) {
    lists := []
    tables := []
    codeBlocks := []
    urls := []
    text := Protect(text, "(?s)\x60{3}.*?\x60{3}", codeBlocks, "CODE")
    text := Protect(text, "(?m)(?:^\|.*\|\R)+", tables, "TABLE")
    text := Protect(text, "https?://[^\s\)\]\}]+", urls, "URL")
    text := Protect(text, "(?m)^\s*(?:\d+[.)]|[-•–*])\s+.*$", lists, "LIST")
    text := JoinSoftLineBreaks(text)
    text := Restore(text, lists, "LIST")
    text := Restore(text, urls, "URL")
    text := Restore(text, tables, "TABLE")
    text := Restore(text, codeBlocks, "CODE")
    return text
}

CountCharsWordsLines(text) {
    raw := NormalizeNewlines(text)
    chars := StrLen(raw)
    charsNoWs := StrLen(RegExReplace(raw, "\s", ""))
    lines := _splitLines(raw).Length
    words := 0
    pos := 1
    while pos := RegExMatch(raw, "\S+", &m, pos) {
        words++
        pos += m.Len
    }
    return "chars: " chars "`nchars (no whitespace): " charsNoWs "`nwords: " words "`nlines: " lines
}

; ======================================================
; CSV / TSV
; ======================================================

CsvToMarkdownTable(text) {
    delim := _detectCsvDelim(text)
    def := delim = "`t" ? "tab" : ","
    prompt := _prompt("Delimiter", def, "Delimiter (tab or comma or semicolon):")
    if prompt = ""
        return ""
    delim := (StrLower(prompt) = "tab") ? "`t" : SubStr(prompt, 1, 1)
    rows := _parseCsvRows(text, delim)
    if rows.Length = 0
        return ""
    headers := rows.RemoveAt(1)
    return BuildMarkdownTable(headers, rows)
}

MarkdownTableToCsv(text) {
    rows := ParseTableRows(text)
    if rows.Length = 0
        return ""
    return _rowsToCsv(rows, ",")
}

CsvToJson(text) {
    delim := _detectCsvDelim(text)
    rows := _parseCsvRows(text, delim)
    if rows.Length < 1
        return ""
    headers := rows.RemoveAt(1)
    arr := []
    for _, row in rows {
        obj := Map()
        for i, h in headers
            obj[h] := (i <= row.Length) ? row[i] : ""
        arr.Push(obj)
    }
    return JSON.Dump(arr, true)
}

JsonToCsv(text) {
    obj := JSON.Load(text)
    if !IsObject(obj)
        return ""
    if obj is Map {
        tmp := []
        tmp.Push(obj)
        obj := tmp
    }
    if !(obj is Array) || obj.Length = 0
        return ""
    headers := []
    seen := Map()
    for _, row in obj {
        if !(row is Map)
            continue
        for k, _ in row {
            if !seen.Has(k) {
                seen[k] := true
                headers.Push(k)
            }
        }
    }
    rows := [headers]
    for _, row in obj {
        cols := []
        for _, h in headers
            cols.Push(row is Map && row.Has(h) ? row[h] : "")
        rows.Push(cols)
    }
    return _rowsToCsv(rows, ",")
}

TransposeTable(text) {
    if InStr(text, "|")
        rows := ParseTableRows(text)
    else
        rows := _parseCsvRows(text)
    if rows.Length = 0
        return ""
    maxCols := 0
    for _, row in rows
        maxCols := Max(maxCols, row.Length)
    transposed := []
    Loop maxCols {
        c := A_Index
        newRow := []
        for _, row in rows
            newRow.Push(c <= row.Length ? row[c] : "")
        transposed.Push(newRow)
    }
    if InStr(text, "|") {
        headers := transposed.RemoveAt(1)
        return BuildMarkdownTable(headers, transposed)
    }
    return _rowsToCsv(transposed, _detectCsvDelim(text))
}

; ======================================================
; CODE
; ======================================================

QuoteDouble(text) => '"' StrReplace(RTrim(text, "`r`n"), '"', '""') '"'
QuoteSingle(text) => "'" StrReplace(RTrim(text, "`r`n"), "'", "''") "'"

Unquote(text) {
    t := Trim(text, " `t`r`n")
    if RegExMatch(t, '^"(.*)"$', &m)
        return StrReplace(m[1], '""', '"')
    if RegExMatch(t, "^'(.*)'$", &m)
        return m[1]
    return text
}

EscapeJsonString(text) {
    t := RTrim(text, "`r`n")
    t := StrReplace(t, "\", "\\")
    t := StrReplace(t, '"', '\"')
    t := StrReplace(t, "`n", "\n")
    t := StrReplace(t, "`r", "\r")
    t := StrReplace(t, "`t", "\t")
    return '"' t '"'
}

UnescapeJsonString(text) {
    t := Trim(text, " `t`r`n")
    if RegExMatch(t, '^"(.*)"$', &m)
        t := m[1]
    t := StrReplace(t, "\n", "`n")
    t := StrReplace(t, "\r", "`r")
    t := StrReplace(t, "\t", "`t")
    t := StrReplace(t, '\"', '"')
    t := StrReplace(t, "\\", "\")
    return t
}

ToAHKContinuation(text) {
    lines := _splitLines(text)
    out := []
    for _, line in lines {
        esc := StrReplace(line, '"', '`"')
        out.Push('"' esc '"')
    }
    return JoinArray(" .`n", out)
}

SqlQuoteList(text) {
    vals := []
    for _, line in _splitLines(text) {
        v := Trim(line, "`r `t")
        if v = ""
            continue
        vals.Push("'" StrReplace(v, "'", "''") "'")
    }
    return JoinArray(",", vals)
}

; ======================================================
; PATH / URL
; ======================================================

PathToUnix(text) => _mapLines(text, (line, *) => StrReplace(line, "\", "/"))
PathToWindows(text) => _mapLines(text, (line, *) => StrReplace(line, "/", "\"))

Basename(text) {
    cb(line, *) {
        line := StrReplace(Trim(line), "/", "\")
        SplitPath(line, &name)
        return name = "" ? Trim(line) : name
    }
    return _mapLines(text, cb)
}

Dirname(text) {
    cb(line, *) {
        line := StrReplace(Trim(line), "/", "\")
        SplitPath(line, , &dir)
        return dir = "" ? Trim(line) : dir
    }
    return _mapLines(text, cb)
}

RemoveExtension(text) {
    cb(line, *) {
        line := Trim(line)
        SplitPath(StrReplace(line, "/", "\"), &name, &dir, &ext, &nameNoExt)
        if dir != ""
            return dir "\" nameNoExt
        return nameNoExt = "" ? line : nameNoExt
    }
    return _mapLines(text, cb)
}

UrlEncode(text) {
    t := RTrim(text, "`r`n")
    out := ""
    Loop Parse t {
        ch := A_LoopField
        o := Ord(ch)
        if (o >= 0x30 && o <= 0x39) || (o >= 0x41 && o <= 0x5A) || (o >= 0x61 && o <= 0x7A)
            || ch = "-" || ch = "_" || ch = "." || ch = "~"
            out .= ch
        else if ch = " "
            out .= "+"
        else
            out .= Format("%{:02X}", o)
    }
    return out
}

UrlDecode(text) {
    t := RTrim(StrReplace(text, "+", " "), "`r`n")
    out := ""
    i := 1
    len := StrLen(t)
    while i <= len {
        ch := SubStr(t, i, 1)
        if ch = "%" && i + 2 <= len {
            hex := SubStr(t, i + 1, 2)
            if RegExMatch(hex, "i)^[0-9a-f]{2}$") {
                out .= Chr(Integer("0x" hex))
                i += 3
                continue
            }
        }
        out .= ch
        i++
    }
    return out
}

ExtractFilePaths(text) {
    seen := Map()
    out := []
    ; Drive letter paths and UNC paths (stop at whitespace)
    pattern := "(?i)(?:\\\\[^\s]+|[A-Z]:\\[^\s]*)"
    pos := 1
    while pos := RegExMatch(text, pattern, &m, pos) {
        p := RTrim(m[0], ".,;:)`"'")
        if !seen.Has(p) {
            seen[p] := true
            out.Push(p)
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

; ======================================================
; REGEX (extra)
; ======================================================

ExtractIPs(text) {
    seen := Map()
    out := []
    pattern := "\b(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\b"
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

ExtractDates(text) {
    seen := Map()
    out := []
    pattern := "\b(?:\d{4}-\d{2}-\d{2}|\d{1,2}[/-]\d{1,2}[/-]\d{2,4})\b"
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

RegexReplacePrompt(text) {
    pat := _prompt("Regex pattern", "", "PCRE pattern to find:")
    if pat = ""
        return ""
    repl := InputBox("Replacement (may use $1, $2, …):", "Regex replace", , "")
    if repl.Result != "OK"
        return ""
    try
        return RegExReplace(text, pat, repl.Value)
    catch as e {
        MsgBox("Regex error: " e.Message, "RegexReplacePrompt", 16)
        return ""
    }
}

RegexExtractPrompt(text) {
    pat := _prompt("Regex pattern", "", "PCRE pattern — all matches, one per line:")
    if pat = ""
        return ""
    out := []
    pos := 1
    try {
        while pos := RegExMatch(text, pat, &m, pos) {
            out.Push(m[0])
            pos += Max(m.Len, 1)
        }
    } catch as e {
        MsgBox("Regex error: " e.Message, "RegexExtractPrompt", 16)
        return ""
    }
    return JoinArray("`n", out)
}

KeepMatchingLines(text) {
    pat := _prompt("Keep lines matching", "", "PCRE pattern:")
    if pat = ""
        return ""
    out := []
    try {
        for _, line in _splitLines(text) {
            line := Trim(line, "`r")
            if RegExMatch(line, pat)
                out.Push(line)
        }
    } catch as e {
        MsgBox("Regex error: " e.Message, "KeepMatchingLines", 16)
        return ""
    }
    return JoinArray("`n", out)
}

RemoveMatchingLines(text) {
    pat := _prompt("Remove lines matching", "", "PCRE pattern:")
    if pat = ""
        return ""
    out := []
    try {
        for _, line in _splitLines(text) {
            line := Trim(line, "`r")
            if !RegExMatch(line, pat)
                out.Push(line)
        }
    } catch as e {
        MsgBox("Regex error: " e.Message, "RemoveMatchingLines", 16)
        return ""
    }
    return JoinArray("`n", out)
}

; ======================================================
; JSON (extra)
; ======================================================

JsonKeysOnly(text) {
    obj := JSON.Load(text)
    if !IsObject(obj)
        return ""
    keys := []
    if obj is Array {
        Loop obj.Length
            keys.Push(A_Index)
    } else if obj is Map {
        flat := Map()
        _FlattenJSONWalk(obj, "", &flat)
        for k, _ in flat
            keys.Push(k)
    }
    return JoinArray("`n", keys)
}

JsonArrayToLines(text) {
    obj := JSON.Load(text)
    if !(obj is Array)
        return ""
    out := []
    for _, v in obj
        out.Push(IsObject(v) ? JSON.Dump(v) : String(v))
    return JoinArray("`n", out)
}

LinesToJsonArray(text) {
    arr := []
    for _, line in _splitLines(text) {
        line := Trim(line, "`r")
        if line = ""
            continue
        arr.Push(line)
    }
    return JSON.Dump(arr, true)
}

; ======================================================
; SENTENCE (extra)
; ======================================================

ParagraphPerLine(text) {
    ; Soft-join within paragraphs, keep blank line between paragraphs
    lists := []
    tables := []
    codeBlocks := []
    urls := []
    text := Protect(text, "(?s)\x60{3}.*?\x60{3}", codeBlocks, "CODE")
    text := Protect(text, "(?m)(?:^\|.*\|\R)+", tables, "TABLE")
    text := Protect(text, "https?://[^\s\)\]\}]+", urls, "URL")
    text := Protect(text, "(?m)^\s*(?:\d+[.)]|[-•–*])\s+.*$", lists, "LIST")
    paras := StrSplit(NormalizeNewlines(text), "`n`n")
    out := []
    for _, para in paras {
        para := Trim(JoinSoftLineBreaks(para), " `t`n")
        if para != ""
            out.Push(para)
    }
    text := JoinArray("`n`n", out)
    text := Restore(text, lists, "LIST")
    text := Restore(text, urls, "URL")
    text := Restore(text, tables, "TABLE")
    text := Restore(text, codeBlocks, "CODE")
    return text
}

SpaceAfterPunctuation(text) {
    ; Ensure a single space after . ! ? , : ; when followed by a letter
    text := RegExReplace(text, "([.!?,:;])([^\s\d])", "$1 $2")
    text := RegExReplace(text, "([.!?,:;]) {2,}", "$1 ")
    return text
}

CollapseBlankLines(text) {
    text := NormalizeNewlines(text)
    return RegExReplace(text, "`n{3,}", "`n`n")
}

; ======================================================
; TABLE (extra)
; ======================================================

SortTableByColumn(text) {
    col := _prompt("Sort column", "1", "1-based column number to sort by:")
    if col = ""
        return ""
    col := Integer(col)
    if col < 1
        return ""

    isMd := InStr(text, "|")
    rows := isMd ? ParseTableRows(text) : _parseCsvRows(text)
    if rows.Length < 2
        return text

    header := rows.RemoveAt(1)
    Loop rows.Length - 1 {
        i := A_Index
        Loop rows.Length - i {
            j := A_Index
            a := (col <= rows[j].Length) ? rows[j][col] : ""
            b := (col <= rows[j + 1].Length) ? rows[j + 1][col] : ""
            if StrCompare(a, b) > 0 {
                tmp := rows[j]
                rows[j] := rows[j + 1]
                rows[j + 1] := tmp
            }
        }
    }
    if isMd
        return BuildMarkdownTable(header, rows)
    all := [header]
    for _, row in rows
        all.Push(row)
    return _rowsToCsv(all, _detectCsvDelim(text))
}

DeleteTableColumn(text) {
    col := _prompt("Delete column", "1", "1-based column number to delete:")
    if col = ""
        return ""
    col := Integer(col)
    if col < 1
        return ""

    isMd := InStr(text, "|")
    rows := isMd ? ParseTableRows(text) : _parseCsvRows(text)
    if rows.Length = 0
        return ""

    outRows := []
    for _, row in rows {
        if col > row.Length {
            outRows.Push(row)
            continue
        }
        newRow := []
        for i, cell in row {
            if i != col
                newRow.Push(cell)
        }
        outRows.Push(newRow)
    }
    if outRows.Length = 0 || outRows[1].Length = 0
        return ""
    if isMd {
        headers := outRows.RemoveAt(1)
        return BuildMarkdownTable(headers, outRows)
    }
    return _rowsToCsv(outRows, _detectCsvDelim(text))
}

TableToTsv(text) {
    rows := InStr(text, "|") ? ParseTableRows(text) : _parseCsvRows(text)
    if rows.Length = 0
        return ""
    return _rowsToCsv(rows, "`t")
}

; ======================================================
; JSON (extra)
; ======================================================

JsonValuesOnly(text) {
    obj := JSON.Load(text)
    if !IsObject(obj)
        return ""
    vals := []
    if obj is Array {
        for _, v in obj
            vals.Push(IsObject(v) ? JSON.Dump(v) : String(v))
    } else if obj is Map {
        flat := Map()
        _FlattenJSONWalk(obj, "", &flat)
        for _, v in flat
            vals.Push(IsObject(v) ? JSON.Dump(v) : String(v))
    }
    return JoinArray("`n", vals)
}

SortJsonKeys(text) {
    obj := JSON.Load(text)
    if !(obj is Map)
        return PrettyJSON(text)
    keys := []
    for k, _ in obj
        keys.Push(k)
    if keys.Length = 0
        return "{}"
    sorted := Sort(JoinArray("`n", keys))
    out := Map()
    for _, k in StrSplit(sorted, "`n")
        out[k] := obj[k]
    return JSON.Dump(out, true)
}

JsonWrapAsArray(text) {
    obj := JSON.Load(text)
    if obj is Array
        return JSON.Dump(obj, true)
    arr := []
    arr.Push(obj)
    return JSON.Dump(arr, true)
}

; ======================================================
; MARKDOWN (extra)
; ======================================================

BlockquoteLines(text) {
    return _mapLines(text, (line, *) =>
        Trim(line, " `t") = "" ? line : (RegExMatch(line, "^\s*>") ? line : "> " line))
}

UnblockquoteLines(text) {
    return _mapLines(text, (line, *) => RegExReplace(line, "^\s*>\s?", ""))
}

HorizontalRule(text) {
    t := RTrim(text, "`r`n")
    return (t = "" ? "" : t "`n") "---`n"
}

; ======================================================
; EXTRACT (extra)
; ======================================================

ExtractPhones(text) {
    seen := Map()
    out := []
    pattern := "(?:\+?\d{1,3}[\s.-]?)?(?:\(?\d{2,4}\)?[\s.-]?)?\d{3,4}[\s.-]?\d{3,4}"
    pos := 1
    while pos := RegExMatch(text, pattern, &m, pos) {
        p := RegExReplace(m[0], "\s+", " ")
        if StrLen(RegExReplace(p, "\D", "")) >= 7 && !seen.Has(p) {
            seen[p] := true
            out.Push(Trim(p))
        }
        pos += m.Len
    }
    return JoinArray("`n", out)
}

ExtractQuotes(text) {
    seen := Map()
    out := []
    ; straight and curly double/single quotes via hex
    pattern := '(?:"([^"]*)"|' . "'" . "([^']*)" . "'|\x{201C}([^\x{201D}]*)\x{201D}|\x{2018}([^\x{2019}]*)\x{2019})"
    pos := 1
    while pos := RegExMatch(text, pattern, &m, pos) {
        q := ""
        Loop 4 {
            if m[A_Index] != "" {
                q := m[A_Index]
                break
            }
        }
        if q != "" && !seen.Has(q) {
            seen[q] := true
            out.Push(q)
        }
        pos += Max(m.Len, 1)
    }
    return JoinArray("`n", out)
}

; ======================================================
; CODE (extra)
; ======================================================

CommentLinesAHK(text) {
    return _mapLines(text, (line, *) =>
        Trim(line, " `t") = "" ? line : (RegExMatch(line, "^\s*;") ? line : "; " line))
}

CommentLinesSlash(text) {
    return _mapLines(text, (line, *) =>
        Trim(line, " `t") = "" ? line : (RegExMatch(line, "^\s*//") ? line : "// " line))
}

UncommentLines(text) {
    cb(line, *) {
        if RegExMatch(line, "^(\s*);[ ]?(.*)$", &m)
            return m[1] m[2]
        if RegExMatch(line, "^(\s*)//[ ]?(.*)$", &m)
            return m[1] m[2]
        if RegExMatch(line, "^(\s*)#[ ]?(.*)$", &m)
            return m[1] m[2]
        return line
    }
    return _mapLines(text, cb)
}

; ======================================================
; PATH (extra)
; ======================================================

EnsureTrailingSlash(text) {
    cb(line, *) {
        line := Trim(line)
        if line = ""
            return line
        if RegExMatch(line, "[\\/]$")
            return line
        return InStr(line, "/") && !InStr(line, "\") ? line "/" : line "\"
    }
    return _mapLines(text, cb)
}

QuotePath(text) {
    cb(line, *) {
        line := Trim(line)
        if line = ""
            return line
        if RegExMatch(line, '^".*"$')
            return line
        return '"' line '"'
    }
    return _mapLines(text, cb)
}

