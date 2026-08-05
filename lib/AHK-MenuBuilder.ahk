; ======================================================
; AHK-MenuBuilder.ahk
; AutoHotkey v2
;
; Author: https://github.com/alexofrhodes
; Created: 2026-02-01
; Features:
;   v0.2.0
;   - Nested submenus created on the fly
;   - Multi-location items in one line
;   - Multi-call menu items
;   - Ctrl+Click pinning
;   - New-column breaks (+Break / +BarBreak), idempotent
;   - Pin persistence: session-only or cumulative across sessions
;   - Clear session pins / clear all pins
;
; ------------------------------------------------------
; SAMPLE USAGE
; ------------------------------------------------------
;
;   #Requires AutoHotkey v2.0
;   #Include AHK-MenuBuilder.ahk
;
;   builder := MenuBuilder({
;       pinMode: "persist",                      ; "session" | "persist"
;       pinFile: A_ScriptDir "\menu_pins.txt"
;   })
;
;   ; Root items
;   builder.Add(, "Say Hi", (*) => MsgBox("Hi"))
;   builder.Add(, "Beep",   (*) => SoundBeep())
;
;   ; Separator on root
;   builder.Add()
;
;   ; Submenu items (string path, or array for nesting)
;   builder.Add("Tools", "Copy",  (*) => Send("^c"))
;   builder.Add("Tools", "Paste", (*) => Send("^v"))
;   builder.Add(["File", "Export"], "JSON", (*) => MsgBox("export"))
;
;   ; Same item in multiple locations
;   builder.Add([["Tools"], ["Shortcuts"]], "Reload", (*) => Reload())
;
;   ; Multi-call: run several funcs from one click
;   builder.Add("Tools", "Save+Beep", [ (*) => MsgBox("saved"), (*) => SoundBeep() ])
;
;   ; New column on the next item added to that menu (2nd call is a no-op)
;   builder.Column()                 ; root: +BarBreak
;   builder.Column()                 ; ignored — already pending
;   builder.Add("More", "Item", (*) => 0)
;   builder.Column("More", false)    ; inside More submenu, +Break (no bar)
;   builder.Add("More", "Col2", (*) => 0)
;
;   ; Pin controls submenu + restore saved pins (after all Add calls)
;   builder.AddPinMenu()             ; or AddPinMenu("MyPins")
;   builder.LoadPins()
;
;   ; Hotkey to show
;   F10:: builder.Show()
;
;   ; Manual pin API (optional)
;   ; builder.SetPinMode("session")
;   ; builder.ClearPins("session")   ; this-run pins only
;   ; builder.ClearPins("all")       ; memory + pin file
;   ; builder.SavePins()             ; only writes when pinMode is "persist"
;
; User interaction:
;   - Click item            → run action
;   - Ctrl+Click item       → pin to top of root menu
;   - Ctrl+Click pinned     → unpin
;
; ======================================================

class MenuBuilder {

    /**
     * @param {Map|Object} opts Optional: pinMode ("session"|"persist"), pinFile (path)
     */
    __New(opts := unset) {
        this.rootMenu := Menu()
        this.submenus := Map()
        this.menuItems := Map()        ; key = menu path string -> array of items
        this.actions := Map()          ; actionKey -> original action (Func/Array)
        this.PinnedItems := []         ; {label, actionKey, func, fromDisk}
        this.sessionPins := Map()      ; actionKey -> true (added this session)
        this.PIN_ICON := "📌 "
        this._hasPinnedSeparator := false
        this._pendingColumn := Map()   ; menuKey -> "+Break"|"+BarBreak"
        this.pinMode := "session"      ; "session" | "persist"
        this.pinFile := A_ScriptDir "\menu_pins.txt"
        this.pinModeFile := A_ScriptDir "\menu_pinmode.txt"
        this._pinMenuPath := ["Pins"]

        if IsSet(opts) {
            if opts is Map {
                if opts.Has("pinMode")
                    this.pinMode := opts["pinMode"]
                if opts.Has("pinFile")
                    this.pinFile := opts["pinFile"]
            } else if IsObject(opts) {
                if opts.HasOwnProp("pinMode")
                    this.pinMode := opts.pinMode
                if opts.HasOwnProp("pinFile")
                    this.pinFile := opts.pinFile
            }
        }

        ; Load persisted pin mode if available (overrides constructor default)
        if FileExist(this.pinModeFile) {
            try {
                saved := Trim(FileRead(this.pinModeFile, "UTF-8"), " `t`r`n")
                if saved = "persist" || saved = "session"
                    this.pinMode := saved
            }
        }
    }

    ; -----------------------------
    ; PUBLIC API
    ; -----------------------------

    /**
     * Add a menu item, or a separator when action is omitted.
     * Folders: "" / unset = root; "List" or ["A","B"] = submenu path;
     *          [["A"],["B"]] = multi-location.
     */
    Add(Folders := [], name := "", action := unset) {

        ; normalize string → array
        if IsObject(Folders) = false && Folders != ""
            Folders := [Folders]

        ; -----------------------------
        ; SEPARATOR MODE
        ; -----------------------------
        if !IsSet(action) {
            if !IsObject(Folders) || Folders.Length = 0 {
                this.rootMenu.Add()
                if !this.menuItems.Has("root")
                    this.menuItems["root"] := []
                this.menuItems["root"].Push({label:"", func:""})
                return
            }

            if IsObject(Folders[1]) {
                for _, Folder in Folders
                    this._addSeparatorPath(Folder)
            } else {
                this._addSeparatorPath(Folders)
            }
            return
        }

        ; -----------------------------
        ; VALIDATE ACTION
        ; -----------------------------
        if action is Array {
            for fn in action
                if !(fn is Func)
                    throw Error("All multicall items must be Func/BoundFunc")
        } else if !(action is Func) {
            throw Error("Action must be Func, BoundFunc, or Array of Func")
        }

        ; multi-location
        if IsObject(Folders) && Folders.Length && IsObject(Folders[1]) {
            for _, Folder in Folders
                this._addItem(Folder, name, action)
            return
        }

        this._addItem(Folders, name, action)
    }

    /**
     * Start a new column on the next item added to the target menu.
     * No-op if a column break is already pending for that menu.
     * @param Folders Root if blank; otherwise submenu path (string or array)
     * @param bar If true (default), use +BarBreak (vertical divider); else +Break
     */
    Column(Folders := [], bar := true) {
        if IsObject(Folders) = false && Folders != ""
            Folders := [Folders]
        if !IsObject(Folders)
            Folders := []

        key := this._folderKey(Folders)
        if this._pendingColumn.Has(key)
            return false
        this._pendingColumn[key] := bar ? "+BarBreak" : "+Break"
        return true
    }

    /**
     * pinMode: "session" (default) or "persist" (save/load cumulative pins).
     */
    SetPinMode(mode) {
        mode := StrLower(mode)
        if mode != "session" && mode != "persist"
            throw Error('pinMode must be "session" or "persist"')
        this.pinMode := mode
        try FileDelete(this.pinModeFile)
        FileAppend(mode, this.pinModeFile, "UTF-8")
        this._refreshPinModeChecks()
        if this.pinMode = "persist"
            this.SavePins()
        return this.pinMode
    }

    /**
     * Load pins from pinFile. Call after all Add() registrations.
     */
    LoadPins() {
        if !FileExist(this.pinFile)
            return 0

        count := 0
        loop parse FileRead(this.pinFile, "UTF-8"), "`n", "`r" {
            key := Trim(A_LoopField)
            if key = "" || SubStr(key, 1, 1) = ";"
                continue
            if this._pinByActionKey(key, true)
                count++
        }
        this._refreshPinModeChecks()
        return count
    }

    /**
     * Persist current pins when pinMode is "persist".
     */
    SavePins() {
        if this.pinMode != "persist"
            return false

        lines := ""
        for _, pin in this.PinnedItems
            lines .= pin.actionKey "`n"

        dir := RegExReplace(this.pinFile, "[^\\/]+$", "")
        if dir != "" && !DirExist(dir)
            DirCreate(dir)

        try FileDelete(this.pinFile)
        FileAppend(lines, this.pinFile, "UTF-8")
        return true
    }

    /**
     * @param which "session" = pins added this run; "all" = every pin (+ erase file)
     */
    ClearPins(which := "all") {
        which := StrLower(which)
        if which = "session" {
            ; walk backwards so RemoveAt is safe
            i := this.PinnedItems.Length
            while i >= 1 {
                pin := this.PinnedItems[i]
                if this.sessionPins.Has(pin.actionKey) {
                    this._removePinAt(i)
                }
                i--
            }
        } else {
            while this.PinnedItems.Length
                this._removePinAt(this.PinnedItems.Length)
            this.sessionPins := Map()
            try FileDelete(this.pinFile)
        }

        if this.PinnedItems.Length = 0
            this._clearPinnedSeparator()

        if this.pinMode = "persist" && which = "session"
            this.SavePins()

        this._refreshPinModeChecks()
    }

    /**
     * Adds a Pins submenu: mode toggle + clear session / clear all.
     */
    AddPinMenu(folderName := "Pins") {
        this._pinMenuPath := [folderName]
        this.Add(folderName, "Persist pins across sessions", (*) => this.SetPinMode("persist"))
        this.Add(folderName, "Session pins only", (*) => this.SetPinMode("session"))
        this.Add(folderName)
        this.Add(folderName, "Clear session pins", (*) => this.ClearPins("session"))
        this.Add(folderName, "Clear all pins", (*) => this.ClearPins("all"))
        this._refreshPinModeChecks()
    }

    Show() {
        this.rootMenu.Show()
    }

    Menu {
        get => this.rootMenu
    }

    ; -----------------------------
    ; CALLBACK (pin / execute)
    ; -----------------------------
    Callback(ItemName, ItemPos, Parent, action, actionKey := "") {

        ; CTRL + CLICK → PIN / UNPIN
        if GetKeyState("Ctrl", "P") {

            if SubStr(ItemName, 1, StrLen(this.PIN_ICON)) = this.PIN_ICON {
                this._unpinByLabel(ItemName)
                return
            }

            if actionKey = ""
                return

            this._pinByActionKey(actionKey, false)
            return
        }

        ; NORMAL CLICK → EXECUTE
        this._execute(action)
    }

    ; -----------------------------
    ; INTERNAL
    ; -----------------------------

    _execute(action) {
        if action is Array {
            for fn in action
                fn.Call()
        } else {
            action.Call()
        }
    }

    _folderKey(Folder) {
        if !IsObject(Folder) || Folder.Length = 0
            return "root"
        mapKey := ""
        for _, tag in Folder {
            tag := Trim(tag)
            if tag = ""
                continue
            mapKey .= "|" StrLower(tag)
        }
        return mapKey = "" ? "root" : mapKey
    }

    _actionKey(Folder, name) {
        return this._folderKey(Folder) "`t" name
    }

    _consumeColumnOpt(menuKey) {
        if !this._pendingColumn.Has(menuKey)
            return ""
        opt := this._pendingColumn[menuKey]
        this._pendingColumn.Delete(menuKey)
        return opt
    }

    _ensureSubmenu(Folder) {
        currentMenu := this.rootMenu
        mapKey := ""

        for _, tag in Folder {
            tag := Trim(tag)
            if tag = ""
                continue

            parentKey := mapKey = "" ? "root" : mapKey
            mapKey .= "|" StrLower(tag)

            if !this.submenus.Has(mapKey) {
                submenu := Menu()
                this.submenus[mapKey] := submenu
                col := this._consumeColumnOpt(parentKey)
                if col != ""
                    currentMenu.Add(tag, submenu, col)
                else
                    currentMenu.Add(tag, submenu)
                this.menuItems[mapKey] := []
            }

            currentMenu := this.submenus[mapKey]
        }
        return {menu: currentMenu, key: mapKey = "" ? "root" : mapKey}
    }

    _addItem(Folder, name, action) {
        if !IsObject(Folder)
            Folder := []

        actionKey := this._actionKey(Folder, name)
        this.actions[actionKey] := action

        cb := (ItemName, ItemPos, Parent) =>
            this.Callback(ItemName, ItemPos, Parent, action, actionKey)

        info := this._ensureSubmenu(Folder)
        col := this._consumeColumnOpt(info.key)
        if col != ""
            info.menu.Add(name, cb, col)
        else
            info.menu.Add(name, cb)

        if !this.menuItems.Has(info.key)
            this.menuItems[info.key] := []
        this.menuItems[info.key].Push({label: name, func: cb, actionKey: actionKey})
    }

    _addPath(Folder, name, fn) {
        ; kept for compatibility; prefer _addItem
        this._addItem(Folder, name, fn)
    }

    _addSeparatorPath(Folder) {
        info := this._ensureSubmenu(Folder)
        info.menu.Add()
        if !this.menuItems.Has(info.key)
            this.menuItems[info.key] := []
        this.menuItems[info.key].Push({label:"", func:""})
    }

    _pinByActionKey(actionKey, fromDisk := false) {
        if !this.actions.Has(actionKey)
            return false

        ; already pinned?
        for _, pin in this.PinnedItems {
            if pin.actionKey = actionKey
                return false
        }

        action := this.actions[actionKey]
        ; label = original item name (after tab)
        parts := StrSplit(actionKey, "`t")
        sourceName := parts.Length >= 2 ? parts[2] : actionKey
        label := this.PIN_ICON sourceName

        bound := (n, p, m) =>
            this.Callback(n, p, m, action, actionKey)

        if !this._hasPinnedSeparator {
            this.rootMenu.Insert("1&", "")
            this._hasPinnedSeparator := true
        }

        this.PinnedItems.Push({
            label: label,
            actionKey: actionKey,
            func: bound,
            fromDisk: fromDisk
        })

        this.rootMenu.Insert(
            this.PinnedItems.Length "&",
            label,
            bound
        )

        if !this.menuItems.Has("root")
            this.menuItems["root"] := []
        this.menuItems["root"].Push({label: label, func: bound, actionKey: actionKey})

        if !fromDisk
            this.sessionPins[actionKey] := true

        if this.pinMode = "persist" && !fromDisk
            this.SavePins()

        return true
    }

    _unpinByLabel(label) {
        for i, pin in this.PinnedItems {
            if pin.label = label {
                this._removePinAt(i)
                if this.pinMode = "persist"
                    this.SavePins()
                if this.PinnedItems.Length = 0
                    this._clearPinnedSeparator()
                return true
            }
        }
        return false
    }

    _removePinAt(index) {
        pin := this.PinnedItems[index]
        try this.rootMenu.Delete(pin.label)
        this.PinnedItems.RemoveAt(index)
        if this.sessionPins.Has(pin.actionKey)
            this.sessionPins.Delete(pin.actionKey)

        ; drop from menuItems root tracking
        if this.menuItems.Has("root") {
            arr := this.menuItems["root"]
            j := arr.Length
            while j >= 1 {
                if arr[j].HasOwnProp("label") && arr[j].label = pin.label
                    arr.RemoveAt(j)
                j--
            }
        }
    }

    _clearPinnedSeparator() {
        if !this._hasPinnedSeparator
            return
        ; separator is at position 1 when pins are gone
        try this.rootMenu.Delete("1&")
        this._hasPinnedSeparator := false
    }

    _refreshPinModeChecks() {
        folder := this._pinMenuPath
        persistLabel := "Persist pins across sessions"
        sessionLabel := "Session pins only"
        try {
            if this.pinMode = "persist" {
                this._menuFor(folder).Check(persistLabel)
                this._menuFor(folder).Uncheck(sessionLabel)
            } else {
                this._menuFor(folder).Uncheck(persistLabel)
                this._menuFor(folder).Check(sessionLabel)
            }
        }
    }

    _menuFor(Folder) {
        if !IsObject(Folder) || Folder.Length = 0
            return this.rootMenu
        key := this._folderKey(Folder)
        return this.submenus.Has(key) ? this.submenus[key] : this.rootMenu
    }
}
