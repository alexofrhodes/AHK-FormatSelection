; ======================================================
; AHK-MenuBuilder.ahk
; AutoHotkey v2
;
; Author: https://github.com/alexofrhodes
; Created: 2026-02-01
; Features:
;   v0.3.0
;   - Nested submenus created on the fly
;   - Multi-location items in one line
;   - Multi-call menu items
;   - Ctrl+Click pinning
;   - Shift+Click hotkey assign (Alt is reserved by menus)
;   - Root columns: Pins | Hotkeys | domains
;   - New-column breaks (+Break / +BarBreak), idempotent
;   - Pin + hotkey persistence via FormatSelection.ini (session or across sessions)
;
; User interaction:
;   - Click item            → run action
;   - Ctrl+Click item       → pin / unpin
;   - Shift+Click item      → assign / clear hotkey
;   - Assigned hotkey       → runner callback (or execute action)
;
; ======================================================

class MenuBuilder {

    /**
     * @param {Map|Object} opts Optional: pinMode, hotkeyMode, iniFile
     */
    __New(opts := unset) {
        this.rootMenu := Menu()
        this.submenus := Map()
        this.menuItems := Map()        ; menuKey -> array of item records
        this.actions := Map()          ; actionKey -> action
        this.itemRefs := Map()         ; actionKey -> array of {menu, baseName, label}

        this.PinnedItems := []
        this.sessionPins := Map()
        this.PIN_ICON := "📌 "
        this._hasPinnedSeparator := false

        this.HotkeyItems := []         ; {label, actionKey, func, spec}
        this.hotkeys := Map()          ; actionKey -> hotkey spec (e.g. "^F3")
        this.hotkeyReg := Map()        ; actionKey -> registered Hotkey() string (with $)
        this.sessionHotkeys := Map()
        this._hasHotkeySeparator := false
        this._hotkeyColStarted := false

        this._pendingColumn := Map()
        this.pinMode := "session"
        this._pinMenuPath := ["Pins"]

        this.hotkeyMode := "persist"
        this.iniFile := A_ScriptDir "\FormatSelection.ini"
        this.menuHotkey := Chr(96)     ; popup key owned by app; used for conflict checks
        this._hotkeyRunner := ""       ; optional Func(action)

        if IsSet(opts) {
            if opts is Map {
                if opts.Has("pinMode")
                    this.pinMode := opts["pinMode"]
                if opts.Has("hotkeyMode")
                    this.hotkeyMode := opts["hotkeyMode"]
                if opts.Has("iniFile")
                    this.iniFile := opts["iniFile"]
            } else if IsObject(opts) {
                if opts.HasOwnProp("pinMode")
                    this.pinMode := opts.pinMode
                if opts.HasOwnProp("hotkeyMode")
                    this.hotkeyMode := opts.hotkeyMode
                if opts.HasOwnProp("iniFile")
                    this.iniFile := opts.iniFile
            }
        }

        savedPin := this._iniReadSetting("PinMode", this.pinMode)
        if savedPin = "persist" || savedPin = "session"
            this.pinMode := savedPin
        savedHk := this._iniReadSetting("HotkeyMode", this.hotkeyMode)
        if savedHk = "persist" || savedHk = "session"
            this.hotkeyMode := savedHk
    }

    ; -----------------------------
    ; PUBLIC API
    ; -----------------------------

    Add(Folders := [], name := "", action := unset) {
        if IsObject(Folders) = false && Folders != ""
            Folders := [Folders]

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

        if action is Array {
            for fn in action
                if !(fn is Func)
                    throw Error("All multicall items must be Func/BoundFunc")
        } else if !(action is Func) {
            throw Error("Action must be Func, BoundFunc, or Array of Func")
        }

        if IsObject(Folders) && Folders.Length && IsObject(Folders[1]) {
            for _, Folder in Folders
                this._addItem(Folder, name, action)
            return
        }
        this._addItem(Folders, name, action)
    }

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

    SetPinMode(mode) {
        mode := StrLower(mode)
        if mode != "session" && mode != "persist"
            throw Error('pinMode must be "session" or "persist"')
        this.pinMode := mode
        this._iniWriteSetting("PinMode", mode)
        this._refreshPinModeChecks()
        if this.pinMode = "persist"
            this.SavePins()
        return this.pinMode
    }

    SetHotkeyMode(mode) {
        mode := StrLower(mode)
        if mode != "session" && mode != "persist"
            throw Error('hotkeyMode must be "session" or "persist"')
        this.hotkeyMode := mode
        this._iniWriteSetting("HotkeyMode", mode)
        this._refreshHotkeyModeChecks()
        if this.hotkeyMode = "persist"
            this.SaveHotkeys()
        return this.hotkeyMode
    }

    /**
     * Optional: Func that receives the bound action and should capture selection then run it.
     * Signature: runner(action) where action is Func or Array of Func.
     */
    SetHotkeyRunner(fn) {
        if !(fn is Func)
            throw Error("SetHotkeyRunner expects a Func")
        this._hotkeyRunner := fn
    }

    HotkeyCount() => this.hotkeys.Count

    ; True if any item already uses this hotkey spec (case-insensitive)
    IsHotkeySpecUsed(spec, excludeActionKey := "") {
        spec := StrLower(Trim(spec))
        for key, s in this.hotkeys {
            if excludeActionKey != "" && key = excludeActionKey
                continue
            if StrLower(s) = spec
                return true
        }
        return false
    }

    RegisterSpec(spec) => this._hotkeyRegisterSpec(spec)

    LoadPins() {
        count := 0
        for _, key in this._iniReadList("Pins") {
            key := Trim(key)
            if key = ""
                continue
            if this._pinByActionKey(key, true)
                count++
        }
        this._refreshPinModeChecks()
        return count
    }

    SavePins() {
        if this.pinMode != "persist"
            return false
        vals := []
        for _, pin in this.PinnedItems
            vals.Push(pin.actionKey)
        this._iniWriteList("Pins", vals)
        return true
    }

    ClearPins(which := "all") {
        which := StrLower(which)
        if which = "session" {
            i := this.PinnedItems.Length
            while i >= 1 {
                if this.sessionPins.Has(this.PinnedItems[i].actionKey)
                    this._removePinAt(i)
                i--
            }
        } else {
            while this.PinnedItems.Length
                this._removePinAt(this.PinnedItems.Length)
            this.sessionPins := Map()
            try IniDelete(this.iniFile, "Pins")
        }
        if this.PinnedItems.Length = 0
            this._clearPinnedSeparator()
        if this.pinMode = "persist" && which = "session"
            this.SavePins()
        this._refreshPinModeChecks()
    }

    LoadHotkeys() {
        count := 0
        for _, line in this._iniReadList("Hotkeys") {
            line := Trim(line)
            if line = ""
                continue
            ; actionKey|spec — split on last |
            p := 0
            pos := 1
            while (found := InStr(line, "|", false, pos)) {
                p := found
                pos := found + 1
            }
            if !p
                continue
            key := SubStr(line, 1, p - 1)
            spec := Trim(SubStr(line, p + 1))
            if key = "" || spec = ""
                continue
            if this.SetHotkey(key, spec, true)
                count++
        }
        this._refreshHotkeyModeChecks()
        return count
    }

    SaveHotkeys() {
        if this.hotkeyMode != "persist"
            return false
        vals := []
        for key, spec in this.hotkeys
            vals.Push(key "|" spec)
        this._iniWriteList("Hotkeys", vals)
        return true
    }

    ClearHotkeys() {
        keys := []
        for key, _ in this.hotkeys
            keys.Push(key)
        for _, key in keys
            this.ClearHotkey(key, false)
        this.sessionHotkeys := Map()
        try IniDelete(this.iniFile, "Hotkeys")
        if this.hotkeyMode = "persist"
            this.SaveHotkeys()
        this._refreshHotkeyModeChecks()
    }

    /**
     * Assign a hotkey. fromDisk skips session tracking / save.
     * @returns true on success
     */
    SetHotkey(actionKey, spec, fromDisk := false) {
        if !this.actions.Has(actionKey)
            return false
        spec := Trim(spec)
        if spec = ""
            return this.ClearHotkey(actionKey, !fromDisk)

        ; conflict: same spec on another item
        for otherKey, otherSpec in this.hotkeys {
            if otherKey != actionKey && StrLower(otherSpec) = StrLower(spec) {
                MsgBox("Hotkey already used by another item:`n" this._baseName(otherKey), "Hotkey", 48)
                return false
            }
        }

        ; unregister previous
        if this.hotkeys.Has(actionKey) {
            oldReg := this.hotkeyReg.Has(actionKey) ? this.hotkeyReg[actionKey] : this.hotkeys[actionKey]
            try Hotkey(oldReg, "Off")
        }

        bound := this._makeHotkeyCallback(actionKey)
        regSpec := this._hotkeyRegisterSpec(spec)
        try {
            Hotkey(regSpec, bound)
        } catch as e {
            MsgBox("Invalid hotkey: " spec "`n`n" e.Message, "Hotkey", 48)
            return false
        }

        this.hotkeys[actionKey] := spec
        this.hotkeyReg[actionKey] := regSpec
        if !fromDisk
            this.sessionHotkeys[actionKey] := true

        this._syncHotkeyRow(actionKey)
        this._refreshAllLabels(actionKey)

        if this.hotkeyMode = "persist" && !fromDisk
            this.SaveHotkeys()
        return true
    }

    ClearHotkey(actionKey, save := true) {
        if !this.hotkeys.Has(actionKey)
            return false
        regSpec := this.hotkeyReg.Has(actionKey) ? this.hotkeyReg[actionKey] : this.hotkeys[actionKey]
        try Hotkey(regSpec, "Off")
        this.hotkeys.Delete(actionKey)
        if this.hotkeyReg.Has(actionKey)
            this.hotkeyReg.Delete(actionKey)
        if this.sessionHotkeys.Has(actionKey)
            this.sessionHotkeys.Delete(actionKey)
        this._removeHotkeyRow(actionKey)
        this._refreshAllLabels(actionKey)
        if save && this.hotkeyMode = "persist"
            this.SaveHotkeys()
        return true
    }

    /**
     * Seed a default hotkey if this action has none yet.
     * Caller should only invoke for first-run defaults (e.g. when hotkey file missing).
     */
    EnsureDefaultHotkey(actionKey, spec) {
        if this.hotkeys.Has(actionKey)
            return false
        return this.SetHotkey(actionKey, spec, false)
    }

    AddPinMenu(folderName := "Pins") {
        this._pinMenuPath := [folderName]
        this.Add(folderName, "Persist pins across sessions", (*) => this.SetPinMode("persist"))
        this.Add(folderName, "Session pins only", (*) => this.SetPinMode("session"))
        this.Add(folderName)
        this.Add(folderName, "Clear session pins", (*) => this.ClearPins("session"))
        this.Add(folderName, "Clear all pins", (*) => this.ClearPins("all"))
        this.Add(folderName)
        this.Add(folderName, "Persist hotkeys across sessions", (*) => this.SetHotkeyMode("persist"))
        this.Add(folderName, "Session hotkeys only", (*) => this.SetHotkeyMode("session"))
        this.Add(folderName)
        this.Add(folderName, "Clear all hotkeys", (*) => this.ClearHotkeys())
        this._refreshPinModeChecks()
        this._refreshHotkeyModeChecks()
    }

    Show() {
        this.rootMenu.Show()
    }

    Menu {
        get => this.rootMenu
    }

    ; -----------------------------
    ; CALLBACK
    ; -----------------------------
    Callback(ItemName, ItemPos, Parent, action, actionKey := "") {

        ; CTRL + CLICK → PIN / UNPIN (checked before Shift)
        if GetKeyState("Ctrl", "P") {
            if this._isPinLabel(ItemName) {
                this._unpinByLabel(ItemName)
                return
            }
            if actionKey = ""
                return
            this._pinByActionKey(actionKey, false)
            return
        }

        ; SHIFT + CLICK → ASSIGN HOTKEY (Alt collapses Win32 menus)
        if GetKeyState("Shift", "P") {
            if actionKey = ""
                return
            this._assignHotkeyDialog(actionKey)
            return
        }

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

    _runHotkeyAction(actionKey) {
        if !this.actions.Has(actionKey)
            return
        action := this.actions[actionKey]
        if this._hotkeyRunner is Func
            this._hotkeyRunner.Call(action)
        else
            this._execute(action)
    }

    _makeHotkeyCallback(actionKey) {
        return (*) => this._runHotkeyAction(actionKey)
    }

    ; Use $ (hook) so Send inside the action cannot re-fire the hotkey
    _hotkeyRegisterSpec(spec) {
        spec := Trim(spec)
        if spec = ""
            return spec
        if InStr(spec, "$")
            return spec
        ; Keep ~ if present; prepend $ after optional ~
        if SubStr(spec, 1, 1) = "~"
            return "~$" SubStr(spec, 2)
        return "$" spec
    }

    _baseName(actionKey) {
        parts := StrSplit(actionKey, "`t")
        return parts.Length >= 2 ? parts[2] : actionKey
    }

    _prettyHotkey(spec) {
        s := spec
        s := StrReplace(s, "++", "+Plus")
        out := ""
        ; modifiers
        while RegExMatch(s, "^[\^!\+#]", &m) {
            switch m[0] {
                case "^": out .= "Ctrl+"
                case "!": out .= "Alt+"
                case "+": out .= "Shift+"
                case "#": out .= "Win+"
            }
            s := SubStr(s, 2)
        }
        return out s
    }

    _displayName(baseName, actionKey, kind := "normal") {
        hk := ""
        if this.hotkeys.Has(actionKey)
            hk := "[" this._prettyHotkey(this.hotkeys[actionKey]) "] "
        switch kind {
            case "pin":
                return this.PIN_ICON hk baseName
            case "hotkey":
                return hk baseName
            default:
                return hk baseName
        }
    }

    _isPinLabel(label) {
        return SubStr(label, 1, StrLen(this.PIN_ICON)) = this.PIN_ICON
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
        label := this._displayName(name, actionKey, "normal")

        cb := (ItemName, ItemPos, Parent) =>
            this.Callback(ItemName, ItemPos, Parent, action, actionKey)

        info := this._ensureSubmenu(Folder)
        col := this._consumeColumnOpt(info.key)
        if col != ""
            info.menu.Add(label, cb, col)
        else
            info.menu.Add(label, cb)

        if !this.menuItems.Has(info.key)
            this.menuItems[info.key] := []
        this.menuItems[info.key].Push({label: label, baseName: name, func: cb, actionKey: actionKey, menu: info.menu})

        if !this.itemRefs.Has(actionKey)
            this.itemRefs[actionKey] := []
        this.itemRefs[actionKey].Push({menu: info.menu, baseName: name, label: label, kind: "normal"})
    }

    _addPath(Folder, name, fn) {
        this._addItem(Folder, name, fn)
    }

    _addSeparatorPath(Folder) {
        info := this._ensureSubmenu(Folder)
        info.menu.Add()
        if !this.menuItems.Has(info.key)
            this.menuItems[info.key] := []
        this.menuItems[info.key].Push({label:"", func:""})
    }

    _assignHotkeyDialog(actionKey) {
        base := this._baseName(actionKey)
        cur := this.hotkeys.Has(actionKey) ? this.hotkeys[actionKey] : ""
        result := {ok: false, clear: false, value: ""}

        g := Gui("+AlwaysOnTop", "Hotkey — " base)
        g.AddText("w300", "Choose a hotkey for:`n" base
            . "`n`nClick the box and press a key combo.`n"
            . "(Shift+Click assigns; Alt is reserved by menus.)")
        hkCtrl := g.AddHotkey("w300", cur)

        OkClick(*) {
            result.ok := true
            result.value := hkCtrl.Value
            g.Destroy()
        }
        ClearClick(*) {
            result.ok := true
            result.clear := true
            g.Destroy()
        }
        CancelClick(*) {
            try g.Destroy()
        }

        g.AddButton("w90 Default", "&OK").OnEvent("Click", OkClick)
        g.AddButton("w90 x+8", "C&lear").OnEvent("Click", ClearClick)
        g.AddButton("w90 x+8", "Cancel").OnEvent("Click", CancelClick)
        g.OnEvent("Close", CancelClick)
        g.Show()
        WinWaitClose(g)

        if !result.ok
            return
        if result.clear || result.value = "" {
            this.ClearHotkey(actionKey)
            ToolTip("Hotkey cleared: " base)
            SetTimer(() => ToolTip(), -1500)
            return
        }
        val := result.value
        if StrLower(val) = StrLower(Trim(this.menuHotkey)) {
            MsgBox("That key opens the FormatSelection menu.", "Hotkey", 48)
            return
        }
        if this.IsHotkeySpecUsed(val, actionKey) {
            MsgBox("That hotkey is already assigned to another item.", "Hotkey", 48)
            return
        }
        if this.SetHotkey(actionKey, val) {
            ToolTip("Hotkey set: " this._prettyHotkey(val) " → " base)
            SetTimer(() => ToolTip(), -2000)
        }
    }

    _refreshAllLabels(actionKey) {
        base := this._baseName(actionKey)
        ; submenu / original refs
        if this.itemRefs.Has(actionKey) {
            for _, ref in this.itemRefs[actionKey] {
                if ref.kind != "normal"
                    continue
                newLabel := this._displayName(ref.baseName, actionKey, "normal")
                if newLabel != ref.label {
                    try ref.menu.Rename(ref.label, newLabel)
                    this._updateMenuItemsLabel(ref.menu, ref.label, newLabel)
                    ref.label := newLabel
                }
            }
        }
        ; pins
        for _, pin in this.PinnedItems {
            if pin.actionKey != actionKey
                continue
            newLabel := this._displayName(base, actionKey, "pin")
            if newLabel != pin.label {
                try this.rootMenu.Rename(pin.label, newLabel)
                this._updateMenuItemsLabel(this.rootMenu, pin.label, newLabel)
                pin.label := newLabel
            }
        }
        ; hotkey column rows
        for _, hk in this.HotkeyItems {
            if hk.actionKey != actionKey
                continue
            newLabel := this._displayName(base, actionKey, "hotkey")
            if newLabel != hk.label {
                try this.rootMenu.Rename(hk.label, newLabel)
                this._updateMenuItemsLabel(this.rootMenu, hk.label, newLabel)
                hk.label := newLabel
            }
        }
    }

    _updateMenuItemsLabel(menu, oldLabel, newLabel) {
        ; best-effort update of tracking arrays
        for key, arr in this.menuItems {
            for _, it in arr {
                if it.HasOwnProp("label") && it.label = oldLabel && it.HasOwnProp("menu") && it.menu = menu
                    it.label := newLabel
            }
        }
    }

    _hotkeyInsertPos() {
        ; after pins (+ pin separator if present)
        n := this.PinnedItems.Length
        if this._hasPinnedSeparator
            n += 1
        return n + 1
    }

    _syncHotkeyRow(actionKey) {
        base := this._baseName(actionKey)
        label := this._displayName(base, actionKey, "hotkey")
        action := this.actions[actionKey]
        bound := (n, p, m) => this.Callback(n, p, m, action, actionKey)

        ; update existing row?
        for i, hk in this.HotkeyItems {
            if hk.actionKey = actionKey {
                if hk.label != label {
                    try this.rootMenu.Rename(hk.label, label)
                    this._updateMenuItemsLabel(this.rootMenu, hk.label, label)
                    hk.label := label
                }
                hk.spec := this.hotkeys[actionKey]
                hk.func := bound
                return
            }
        }

        ; insert new row after pins (and after existing hotkey rows, before separator)
        pos := this._hotkeyInsertPos() + this.HotkeyItems.Length
        opt := ""
        if !this._hotkeyColStarted && this.PinnedItems.Length > 0 {
            opt := "+BarBreak"
            this._hotkeyColStarted := true
        } else if !this._hotkeyColStarted {
            this._hotkeyColStarted := true
        }

        insertAt := pos "&"
        try {
            if opt != ""
                this.rootMenu.Insert(insertAt, label, bound, opt)
            else
                this.rootMenu.Insert(insertAt, label, bound)
        } catch as e {
            regSpec := this.hotkeyReg.Has(actionKey) ? this.hotkeyReg[actionKey] : this.hotkeys[actionKey]
            try Hotkey(regSpec, "Off")
            this.hotkeys.Delete(actionKey)
            if this.hotkeyReg.Has(actionKey)
                this.hotkeyReg.Delete(actionKey)
            throw e
        }

        this.HotkeyItems.Push({
            label: label,
            actionKey: actionKey,
            func: bound,
            spec: this.hotkeys[actionKey]
        })

        if !this._hasHotkeySeparator {
            sepPos := (this._hotkeyInsertPos() + this.HotkeyItems.Length) "&"
            ; Plain separator after the hotkeys block (same pattern as pins)
            this.rootMenu.Insert(sepPos, "")
            this._hasHotkeySeparator := true
        }

        if !this.menuItems.Has("root")
            this.menuItems["root"] := []
        this.menuItems["root"].Push({label: label, func: bound, actionKey: actionKey})
    }

    _removeHotkeyRow(actionKey) {
        i := this.HotkeyItems.Length
        while i >= 1 {
            hk := this.HotkeyItems[i]
            if hk.actionKey = actionKey {
                try this.rootMenu.Delete(hk.label)
                this.HotkeyItems.RemoveAt(i)
                if this.menuItems.Has("root") {
                    arr := this.menuItems["root"]
                    j := arr.Length
                    while j >= 1 {
                        if arr[j].HasOwnProp("label") && arr[j].label = hk.label
                            arr.RemoveAt(j)
                        j--
                    }
                }
            }
            i--
        }
        if this.HotkeyItems.Length = 0
            this._clearHotkeySeparator()
    }

    _clearHotkeySeparator() {
        if !this._hasHotkeySeparator
            return
        ; After removing all hotkeys, the BarBreak separator remains just after pins (or at 1).
        ; Delete by position: hotkeyInsertPos
        try this.rootMenu.Delete(this._hotkeyInsertPos() "&")
        this._hasHotkeySeparator := false
        this._hotkeyColStarted := false
    }

    _pinByActionKey(actionKey, fromDisk := false) {
        if !this.actions.Has(actionKey)
            return false
        for _, pin in this.PinnedItems {
            if pin.actionKey = actionKey
                return false
        }

        action := this.actions[actionKey]
        baseName := this._baseName(actionKey)
        label := this._displayName(baseName, actionKey, "pin")
        bound := (n, p, m) => this.Callback(n, p, m, action, actionKey)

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

        this.rootMenu.Insert(this.PinnedItems.Length "&", label, bound)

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
        try this.rootMenu.Delete("1&")
        this._hasPinnedSeparator := false
    }

    _refreshPinModeChecks() {
        folder := this._pinMenuPath
        try {
            if this.pinMode = "persist" {
                this._menuFor(folder).Check("Persist pins across sessions")
                this._menuFor(folder).Uncheck("Session pins only")
            } else {
                this._menuFor(folder).Uncheck("Persist pins across sessions")
                this._menuFor(folder).Check("Session pins only")
            }
        }
    }

    _refreshHotkeyModeChecks() {
        folder := this._pinMenuPath
        try {
            if this.hotkeyMode = "persist" {
                this._menuFor(folder).Check("Persist hotkeys across sessions")
                this._menuFor(folder).Uncheck("Session hotkeys only")
            } else {
                this._menuFor(folder).Uncheck("Persist hotkeys across sessions")
                this._menuFor(folder).Check("Session hotkeys only")
            }
        }
    }

    _menuFor(Folder) {
        if !IsObject(Folder) || Folder.Length = 0
            return this.rootMenu
        key := this._folderKey(Folder)
        return this.submenus.Has(key) ? this.submenus[key] : this.rootMenu
    }

    _iniReadSetting(key, default := "") {
        return Trim(IniRead(this.iniFile, "Settings", key, default), " `t`r`n")
    }

    _iniWriteSetting(key, value) {
        IniWrite(value, this.iniFile, "Settings", key)
    }

    _iniReadList(section) {
        arr := []
        count := Integer(IniRead(this.iniFile, section, "Count", 0))
        if count < 1
            return arr
        Loop count {
            v := IniRead(this.iniFile, section, A_Index, "")
            if v = "" || v = "ERROR"
                continue
            arr.Push(v)
        }
        return arr
    }

    _iniWriteList(section, values) {
        try IniDelete(this.iniFile, section)
        IniWrite(values.Length, this.iniFile, section, "Count")
        for i, v in values
            IniWrite(v, this.iniFile, section, i)
    }
}
