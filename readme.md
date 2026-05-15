# AutoHotkey v2 Text Transformer CLI / Menu

An advanced AutoHotkey v2 text manipulation framework designed to capture highlighted text sequences instantly, run chainable structural formatting routines, and output cleanly parsed Markdown tables, sanitised JSON objects, or formatted text paragraphs back into your active window.

## 📋 Table of Contents
- [Prerequisites](#prerequisites)
- [Project Architecture](#project-architecture)
- [How It Works](#how-it-works)
- [Usage Manual](#usage-manual)
- [Developer Guide: Adding Custom Routines](#developer-guide-adding-custom-routines)

---

## 🛠️ Prerequisites

This tool requires the execution layer of **AutoHotkey v2.0+** and targets dependency libraries located inside the `lib/` directory relative to the script:
1. `lib/cJSON.ahk` - Handles programmatic compilation and validation of raw JSON payloads.
2. `lib/ahk-MenuBuilder.ahk` - Generates cleanly indexed UI context menus on-the-fly.

---

## 📂 Project Architecture

The core architecture follows a decoupled input-process-output model:

* **Trigger Hotkeys / Menus:** Listens for target keyboard actions (`F1`, `F2`, or `` ` ``).
* **The Global Orchestrator (`ApplyFormatting`):** Intercepts clipboard focus data, backs up existing clipboard structures safely, executes custom data operations, pastes results, and gracefully restores your historical clipboard history.
* **Pure Mutation Parsers:** Pure text manipulation routines (e.g., `TableToJSON`, `indentedListToTable`). They never manipulate system operations directly—they consume an input string string and return a modified output string.

---

## 🚀 How It Works

You are completely right to call that out. I missed a glaring logical error in the original implementation of indentedListToTable.

Inside that function, the code was running child := Trim(lines[j]) before checking if it started with indentation spaces ("  - "). Because Trim() strips away all leading whitespace, the structural checks failed entirely, causing the nested items to be skipped. Furthermore, your sample input contains 3 levels of nesting (tabs/multiple spaces), which the old rigid spacing checks couldn't adapt to.

Here is the breakdown of the fix, new custom utilities to power up your toolkit, and a comprehensive README.md to help you maintain and extend this system.

The Fix: Robust List-to-Table Parser
Replace your existing indentedListToTable function with this updated version. It utilizes flexible regular expressions to correctly identify top-level bullets versus indented sub-items regardless of whether you use spaces or raw tabs (\t), flattening all sub-children into sequential table columns.

AutoHotkey
indentedListToTable(listText, MaxColumns := "") {
    lines := StrSplit(listText, "`n")
    table := []
    maxCols := 0
    currentRow := ""

    for _, line in lines {
        ; Detect top-level items: no leading spaces/tabs, starts with a bullet character
        if RegExMatch(line, "^[-*•]\s+(.*)$", &m) {
            if (currentRow)
                table.Push(currentRow)
            currentRow := [Trim(m[1])]
        }
        ; Detect indented child items: leading whitespace followed by a bullet character
        else if RegExMatch(line, "^\s+[-*•]\s+(.*)$", &m) {
            if (currentRow) {
                currentRow.Push(Trim(m[1]))
            }
        }
    }
    ; Push the trailing final row
    if (currentRow)
        table.Push(currentRow)

    if table.Length = 0
        return ""

    ; Calculate natural max column length dynamically
    for _, row in table
        maxCols := Max(maxCols, row.Length)

    if MaxColumns = "" {
        temp := InputBox("Maximum columns (top + children)? Natural max found: " maxCols, "Max Columns", , maxCols)
        if temp.Result != "OK"
            return ""
        MaxColumns := temp.Value + 0
    }

    ; Pad all rows to match targeted max columns
    for _, row in table {
        while row.Length < MaxColumns
            row.Push("")
    }

    ; Build structural markdown table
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
Recommended Functions to Add
To maximize the utility of a quick-access text formatting routine, here are two highly practical functions you should drop into your workflow:

1. Sort and Deduplicate Lines
Invaluable for handling messy code blocks, variable assignments, or raw extracted text data lists.

AutoHotkey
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
2. URL Slugify
Converts any text string into a clean, lower-cased URL-friendly slug (replaces spaces/special chars with hyphens). Great for developers and file organization.

AutoHotkey
Slugify(text) {
    slug := StrLower(text)
    slug := RegExReplace(slug, "[^a-z0-9\s-]", "") ; Strip non-alphanumeric
    slug := RegExReplace(slug, "[\s_]+", "-")     ; Convert spaces and underscores to hyphens
    slug := RegExReplace(slug, "-{2,}", "-")       ; Remove double hyphens
    return Trim(slug, "-")
}
Remember to bind them within your BuildMenu() wrapper if you choose to adopt them:

AutoHotkey
builder.add("Text", "Sort and Deduplicate", ApplyFormatting.Bind(SortAndDeduplicate, true, false, true))
builder.add("Text", "Slugify Text", ApplyFormatting.Bind(Slugify, true, false, true))
Script documentation (README.md)
Save this documentation layout as README.md alongside your script files so you can easily reference it later or track changes.

Markdown
# AutoHotkey v2 Text Transformer CLI / Menu

An advanced AutoHotkey v2 text manipulation framework designed to capture highlighted text sequences instantly, run chainable structural formatting routines, and output cleanly parsed Markdown tables, sanitised JSON objects, or formatted text paragraphs back into your active window.

## 📋 Table of Contents
- [Prerequisites](#prerequisites)
- [Project Architecture](#project-architecture)
- [How It Works](#how-it-works)
- [Usage Manual](#usage-manual)
- [Developer Guide: Adding Custom Routines](#developer-guide-adding-custom-routines)

---

## 🛠️ Prerequisites

This tool requires the execution layer of **AutoHotkey v2.0+** and targets dependency libraries located inside the `lib/` directory relative to the script:
1. `lib/cJSON.ahk` - Handles programmatic compilation and validation of raw JSON payloads.
2. `lib/ahk-MenuBuilder.ahk` - Generates cleanly indexed UI context menus on-the-fly.

---

## 📂 Project Architecture

The core architecture follows a decoupled input-process-output model:

* **Trigger Hotkeys / Menus:** Listens for target keyboard actions (`F1`, `F2`, or `` ` ``).
* **The Global Orchestrator (`ApplyFormatting`):** Intercepts clipboard focus data, backs up existing clipboard structures safely, executes custom data operations, pastes results, and gracefully restores your historical clipboard history.
* **Pure Mutation Parsers:** Pure text manipulation routines (e.g., `TableToJSON`, `indentedListToTable`). They never manipulate system operations directly—they consume an input string string and return a modified output string.

---

## 🚀 How It Works

[Highlight Text] -> Press Trigger -> [ApplyFormatting Wrapper]
│
┌──────────────────────────────────────┴─────────────────────────────────────┐
▼                                      ▼                                     ▼

Backup Clipboard                2. Run Target Transformer             3. Paste Clean Data
(Saves current clip data)         (Executes text manipulation)          (Restores old clip history)


---

## 📖 Usage Manual

### Hotkey Triggers
* **`F1`**: Triggers `SentencePerLine`. Strips awkward line fragmentation and places one sentence on each line.
* **`F2`**: Triggers `RemoveSentenceBreaks`. Reconstructs layout paragraphs broken by hard wrapped layouts.
* **`` ` `` (Backtick)**: Spawns the dynamic interactive UI search menu tracking your full catalog of parsers.

### Format Types Covered
* **Markdown Lists <─> Tables**: Transmutes messy hierarchies into analytical columns or unified linear flat records.
* **JSON Transformations**: Seamless conversion steps linking nested key-value objects directly into neat markdown arrays.

---

## 💻 Developer Guide: Adding Custom Routines

Extending this script is straightforward thanks to its functional design. Follow these two distinct steps:

### Step 1: Write a Pure Transformer Function
Add a new function near the bottom of your script file. Ensure that it consumes a single string argument and consistently passes back an adjusted string.

> ⚠️ **Rule:** Do not invoke `A_Clipboard` or external copy operations manually within your string function unless it's a specialty extractor block.

```autohotkey
ReverseText(text) {
    chars := StrSplit(text)
    reversed := ""
    Loop chars.Length {
        reversed .= chars[chars.Length - A_Index + 1]
    }
    return reversed
}
```

Step 2: Bind the New Transformer to the UI
Inside the BuildMenu() block, declare a new array binding utilizing the ApplyFormatting.Bind() wrapper to inject the function directly into the context menu:

```AutoHotkey
BuildMenu() {
    global builder
    ; ... Existing menu definitions ...
    
    ; Add your new category group or standalone item:
    builder.add("Custom", "Reverse Selected Text", ApplyFormatting.Bind(ReverseText, true, false, true))
}
```


$$\text{builder.add(SubmenuName, MenuItemName, CallbackFunction)}$$


| Argument Pos | Parameter Name   | What it Represents / Controls|
| ------------ | ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Argument 1   | SubmenuName      | The Menu Hierarchy Group. If left blank (e.g., , "SentencePerLine"), the item is placed directly on the root tier of the pop-up menu. If given a string like "JSON", it generates a cascading flyout submenu titled "JSON" and drops the option inside it. |
| Argument 2   | MenuItemName     | The UI Display Text. This is the literal string name shown inside the graphical menu list that you click on.                                                                                                                                               |
| Argument 3   | CallbackFunction | The Execution Target. The payload function that triggers when that item is selected. Because your wrapper requires explicit runtime parameters passed to it, .Bind() creates a callable object containing those preset execution details ahead of time.    |
