# AutoHotkey v2 Text Transformer

Capture selected text, run a pure string transformer (or a chain of them), and paste or copy the result. Driven by hotkeys and a searchable menu.

## Prerequisites

- **AutoHotkey v2.0+**
- Libraries in `lib/`:
  - `lib/cJSON.ahk` — JSON load/dump
  - `lib/AHK-MenuBuilder.ahk` — nested menus with Ctrl+Click pinning
  - `lib/formatExtra.ahk` — extended catalog (Case, Encode, HTML, Numbers, Date, Greek, Find, …)

## How it works

```
[Highlight text] → hotkey / menu → ApplyFormatting
  1. Backup clipboard
  2. Copy selection (menu hotkey captures *before* the popup)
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
| `` ` `` | Capture selection, then open the transformer menu |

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

Root is **four** domain columns. Submenu columns where a group is long.

**Column 1 — structure**
- **Sentence** — per-line / unwrap / wrap / punctuation / guillemets / ellipsis
- **Table** — prettify, sort/insert/move/filter columns, flatten, list/JSON converters
- **JSON** — pretty/minify/flatten/keys/values/array tools, type summary
- **List** — bullets, numbers, letters, roman, checkboxes, comma convert, flatten
- **CSV** — md/json/tsv converters, select columns, header, SQL INSERT, fix quotes

**Column 2 — prose**
- **Text** — case, slugify, quotes, reverse, diacritics, truncate/repeat, Greek→Latin
- **Case** — camel/pascal/snake/kebab/constant/dot + toggles
- **Lines** — trim/join/sort/shuffle/pad/center/filter/align
- **Markdown** — wraps, headings, links/images, TOC, footnotes, strip links
- **Greek** — transliterate both ways, tonos strip, greeklish

**Column 3 — data**
- **Numbers** — sum/stats, pad, increment, thousands, roman, bytes
- **Date** — normalize ISO, unix, sort, add days, today/now
- **Encode** — Base64, hex, unicode, HTML entities, ROT13, URL, backslashes
- **HTML** — strip tags, wrap, md convert, entities, attr extract; **minify/prettify HTML & CSS**
- **Find** — literal replace, surround, between, tabs/spaces
- **Snippets** — folder-backed (`Snippets\`); add selection, open folders, insert on click

**Column 4 — extract / code**
- **Extract** — emails, urls, numbers, tags, IPs, dates, phones, quotes, paths, GUIDs, colors, domains, words, duplicates
- **Regex** — replace/extract, keep/remove/non-matching, count, split, replace-first
- **Code** — quotes, escapes, AHK/JS/Python wrappers, comments, arrays
- **Path** — slash style, basename/dirname, join/split, file URLs, extensions
- **Settings** — about, pin mode, open/clear log, **open script folder** (`A_ScriptDir`, works compiled)

## Pinning

- **Ctrl+Click** a menu item to pin it to the top (Ctrl+Click a pin to unpin).
- **Settings** submenu:
  - *Persist pins across sessions* — save to `menu_pins.txt` (choice persisted in `menu_pinmode.txt`)
  - *Session pins only*
  - *Clear session pins* / *Clear all pins*
  - *Open log* / *Clear log*
  - *About...*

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

Prefer adding new catalog functions in `lib/formatExtra.ahk`.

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

## Manual tests

See [`test.txt`](test.txt) for per-function fixtures (select one `=====` block at a time).
