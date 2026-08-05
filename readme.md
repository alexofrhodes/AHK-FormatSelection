# AutoHotkey v2 Text Transformer

Capture selected text, run a pure string transformer (or a chain of them), and paste or copy the result. Driven by hotkeys and a searchable menu.

## Prerequisites

- **AutoHotkey v2.0+**
- Libraries in `lib/`:
  - `lib/cJSON.ahk` — JSON load/dump
  - `lib/AHK-MenuBuilder.ahk` — nested menus with Ctrl+Click pinning

## How it works

```
[Highlight text] → hotkey / menu → ApplyFormatting
  1. Backup clipboard
  2. Copy selection
  3. Run transformer(s)
  4. Apply output mode (replace, copy, preview, …)
  5. Restore clipboard (when mode requires it)
  6. Append to format_history.log
```

Transformers are pure: `(text) => text`. They must not touch the clipboard unless they are intentional extractors used with `"copyResult"`.

## Hotkeys

| Hotkey | Action |
|--------|--------|
| `F1` | `SentencePerLine` (replace selection) |
| `F2` | `RemoveSentenceBreaks` (replace selection) |
| `` ` `` | Open the transformer menu |

## Output modes

Pass as the second argument to `ApplyFormatting` / `.Bind`:

| Mode | Behavior |
|------|----------|
| `replace` | Paste result over selection; restore clipboard |
| `answerBelow` | Insert result two lines below selection |
| `insertAbove` | Insert result on the line above |
| `copyResult` | Put result on clipboard only |
| `pasteAndKeep` | Paste result; leave it on clipboard |
| `clipboardAppend` | Append result under previous clipboard text |
| `preview` | Tooltip preview; restore clipboard |

## Menu catalog

Root is three domain columns. Submenu columns only where a group is long (Table / JSON / Lines).

**Column 1 — structure**
- **Sentence** — per-line / unwrap / wrap / paragraph / punctuation spacing
- **Table** — prettify, sort/delete column, TSV, flatten; list/CSV/JSON converters
- **JSON** — pretty/minify/flatten/sort keys/values; table/CSV/list/array converters
- **List** — bullets, numbers, checkboxes, indent, path flatten

**Column 2 — prose**
- **Text** — case, slugify, quotes, Greek→Latin, counts
- **Lines** — trim/join/split/sort/dedupe/align/indent
- **Markdown** — wrap marks, headings, links, blockquote, HR (tables live under Table)

**Column 3 — extract / code**
- **Extract** — emails, urls, numbers, tags, IPs, dates, phones, quotes, paths
- **Regex** — prompt replace/extract, keep/remove matching lines
- **Code** — quotes, JSON escape, SQL list, AHK/slash comments
- **Path** — slash style, basename/dirname, trailing slash, quote, URL encode

Hotkeys `F1` / `F2` still call SentencePerLine / RemoveSentenceBreaks directly.

## Pinning

- **Ctrl+Click** a menu item to pin it to the top (Ctrl+Click a pin to unpin).
- **Pins** submenu:
  - *Persist pins across sessions* — save to `menu_pins.txt` (cumulative)
  - *Session pins only* — memory only for this run
  - *Clear session pins* — drop pins added this run (keep ones loaded from disk)
  - *Clear all pins* — wipe pins and the save file

```autohotkey
builder := MenuBuilder({ pinMode: "persist", pinFile: A_ScriptDir "\menu_pins.txt" })
BuildMenu()
builder.AddPinMenu()
builder.LoadPins()
```

## Adding a transformer

### 1. Pure function

```autohotkey
ReverseText(text) {
    chars := StrSplit(text)
    reversed := ""
    Loop chars.Length
        reversed .= chars[chars.Length - A_Index + 1]
    return reversed
}
```

### 2. Register in `BuildMenu()`

```autohotkey
builder.add("Custom", "Reverse Selected Text", ApplyFormatting.Bind(ReverseText, "replace"))
```

| Argument | Meaning |
|----------|---------|
| Submenu name | Blank (`,"Name"`) = root item; `"JSON"` = under JSON submenu |
| Item name | Label shown in the menu |
| Callback | `ApplyFormatting.Bind(fn, mode)` or `.Bind([fn1, fn2], mode)` for a chain |

## SentencePerLine notes

Protects code fences, tables, URLs, and list lines, then shields abbreviations before splitting on `.!?` plus whitespace:

- English: `Mr.`, `e.g.`, `i.e.`, `U.S.`, `Ph.D.`, …
- Greek: `π.χ.`, `λ.χ.`, `κ.λπ.`, `κ.ά.`, `κ.ο.κ.`, `δηλ.`, `κτλ.`, `βλ.`, `π.Χ.`, `μ.Χ.`, …
- Single-letter initials: `H. Rackham`, `Α. Παπαδόπουλος`, `J. R. R. Tolkien`

Soft-wrapped lines are joined first via `JoinSoftLineBreaks`. Semicolons are not treated as sentence ends.
