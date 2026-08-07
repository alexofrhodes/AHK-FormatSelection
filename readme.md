# FormatSelection

Select text anywhere on Windows, transform it, and paste the result back — via a popup menu or your own hotkeys.

Requires **AutoHotkey v2.0+**. Run `formatSelection.ahk`, or use a compiled `FormatSelection.exe` in the same folder (data files stay next to the script/exe via `A_ScriptDir`).

## Quick start

1. Highlight text in any app.
2. Press the **menu hotkey** (default `` ` `` / backtick) to open the menu.
3. Pick a transformer — the selection is replaced (or copied, for extractors).

Selection is captured **when you open the menu** (before the popup steals focus). Assigned hotkeys wait for modifiers to release, then copy and run.

Change the menu hotkey anytime: **Settings → Change menu hotkey…**

## Gestures

| Action | Effect |
|--------|--------|
| Menu hotkey (default `` ` ``) | Capture selection → open menu |
| Click item | Run transformer |
| **Ctrl+Click** | Pin / unpin (Pins column at root) |
| **Shift+Click** | Assign / clear a hotkey (Hotkey GUI; **not Alt** — menus steal Alt) |
| Your hotkey | Capture selection → run that transformer |

Default seeds (first run only, when no item hotkeys are stored yet):

| Key | Transformer |
|-----|-------------|
| `F1` | SentencePerLine |
| `F2` | RemoveSentenceBreaks |

Reassign or clear them anytime with Shift+Click.

## Pins and hotkeys

Root menu leads with two favorite strips (when non-empty):

1. **Pins** — one-click access without opening a submenu (`📌 Name`)
2. **Hotkeys** — every bound item as `[F3] Name` (also prefixed on the original submenu entry)

Pins and hotkeys are independent: pin for visibility, hotkey to skip the menu. You can use both on the same item.

**Settings** (end of menu):

- Change menu hotkey
- Persist vs session-only for pins and for hotkeys (separate toggles)
- Clear session/all pins; clear all hotkeys
- Open / clear `format_history.log`
- Open script folder
- About (email + GitHub links)

All of that (except the log) lives in one file next to the script:

| File | Purpose |
|------|---------|
| `FormatSelection.ini` | `[Settings]` MenuHotkey, PinMode, HotkeyMode; `[Pins]` / `[Hotkeys]` numbered lists |

## Snippets

Folder: `Snippets\` (created automatically under the script directory).

- **Add selection…** — save the current selection; name may be `note.txt` or `html\header.html` (subfolders created; default extension `.txt`)
- **Open Snippets folder** / **Open folder** — Explorer
- Click a snippet file — insert its contents over the selection
- Nested folders become nested submenus

## Menu groups

Favorites (Pins / Hotkeys) sit at the root when present. Domain groups are multi-column:

**Structure** — Sentence, Table, JSON, List, CSV  
**Prose** — Text, Case, Lines, Markdown, Greek  
**Data** — Numbers, Date, Encode, HTML (incl. minify/prettify HTML & CSS), Find, Snippets  
**Dev** — Extract, Regex, Code, Path, Settings  

Extractors and stats use **copyResult** (clipboard + short tooltip), not replace.

## How it works

```
selection → ApplyFormatting
  1. Backup clipboard
  2. Use pending selection (or Ctrl+C)
  3. Normalize newlines (CRLF / CR → LF)
  4. Run pure transformer(s): (text) => text
  5. Paste / copy / preview per mode
  6. Restore clipboard when needed
  7. Append format_history.log
```

Libraries:

| File | Role |
|------|------|
| `lib/cJSON.ahk` | JSON load/dump |
| `lib/AHK-MenuBuilder.ahk` | Nested menus, pins, hotkeys, columns |
| `lib/formatExtra.ahk` | Extra transformers (Case, Encode, HTML, …) |

### Output modes

Second argument to `ApplyFormatting` / `.Bind`:

| Mode | Behavior |
|------|----------|
| `replace` | Paste over selection; restore clipboard |
| `copyResult` | Clipboard only (extractors) |
| `pasteAndKeep` | Paste; leave result on clipboard |
| `clipboardAppend` | Append under previous clipboard |
| `answerBelow` | Insert two lines below |
| `insertAbove` | Insert on the line above |
| `preview` | Tooltip preview; restore clipboard |

## Adding a transformer

1. Pure function (prefer `lib/formatExtra.ahk`):

```autohotkey
ReverseText(text) {
    out := ""
    Loop Parse RTrim(text, "`r`n")
        out := A_LoopField . out
    return out
}
```

2. Register in `BuildMenu()`:

```autohotkey
builder.add("Custom", "Reverse Text", ApplyFormatting.Bind(ReverseText, "replace"))
```

| Argument | Meaning |
|----------|---------|
| Folder | `""` / omit = root; `"JSON"` or `["A","B"]` = submenu path |
| Name | Menu label (stable identity for pins/hotkeys) |
| Callback | `ApplyFormatting.Bind(fn, mode)` or `.Bind([fn1, fn2], mode)` |

Avoid RegExReplace Func callbacks unless you target AHK v2.1+; use match loops on v2.0.

## Tips

**SentencePerLine** protects code fences, tables, URLs, and list lines; shields abbreviations (`Mr.`, `e.g.`, Greek `π.χ.`, `δηλ.`, …) and initials (`H. Rackham`); joins soft line breaks first. Semicolons are not sentence ends.

**Line endings:** processing normalizes to LF. Soft-wrapped lines with no real newline stay one line (relevant for KeepMatchingLines).

**Manual tests:** [`test.txt`](test.txt) — select one `=====` block at a time and run the named tool.

## Author

Alex of Rhodes — [alexofrhodes@gmail.com](mailto:alexofrhodes@gmail.com) · [github.com/alexofrhodes](https://github.com/alexofrhodes)
