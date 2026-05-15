; ======================================================
; AHK-MenuBuilder.ahk
; AutoHotkey v2
; 
; Author: https://github.com/alexofrhodes
; Created: 2026-02-01
; Features:
;   v0.1.0
;   - Nested submenus created on the fly
;   - Multi-location items in one line
;   - Multi-call menu items
;   - Ctrl+Click pinning 
; ======================================================


class MenuBuilder {

    __New() {
        this.rootMenu := Menu()
        this.submenus := Map()
        this.menuItems := Map()        ; key = menu path string -> array of items
        this.PinnedItems := []
        this.PIN_ICON := "📌 "
        this._hasPinnedSeparator := false
    }

    ; -----------------------------
    ; PUBLIC API
    ; -----------------------------
    Add(Folders := [], name := "", action := unset) {

        ; normalize string → array
        if IsObject(Folders) = false && Folders != ""
            Folders := [Folders]

        ; -----------------------------
        ; SEPARATOR MODE
        ; -----------------------------
        if !IsSet(action) {
            ; root menu separator
            if !IsObject(Folders) || Folders.Length = 0 {
                this.rootMenu.Add()
                if !this.menuItems.Has("root")
                    this.menuItems["root"] := []
                this.menuItems["root"].Push({label:"", func:""})
                return
            }

            ; nested separator(s)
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

        ; -----------------------------
        ; WRAP CALLBACK
        ; -----------------------------
        cb := (ItemName, ItemPos, Parent) =>
            this.Callback(ItemName, ItemPos, Parent, action)

        ; -----------------------------
        ; ADD TO MENU
        ; -----------------------------
        if !IsObject(Folders) || Folders.Length = 0 {
            this.rootMenu.Add(name, cb)
            if !this.menuItems.Has("root")
                this.menuItems["root"] := []
            this.menuItems["root"].Push({label:name, func:cb})
            return
        }

        if IsObject(Folders[1]) {
            for _, Folder in Folders
                this._addPath(Folder, name, cb)
        } else {
            this._addPath(Folders, name, cb)
        }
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
    Callback(ItemName, ItemPos, Parent, action) {

        ; CTRL + CLICK → PIN / UNPIN
        if GetKeyState("Ctrl", "P") {

            ; unpin
            if SubStr(ItemName, 1, StrLen(this.PIN_ICON)) = this.PIN_ICON {
                this.PinnedItems.RemoveAt(ItemPos)
                this.rootMenu.Delete(ItemName)
                return
            }

            label := this.PIN_ICON ItemName

            ; remove existing identical pin
            for i, item in this.PinnedItems {
                if item.label = label {
                    this.PinnedItems.RemoveAt(i)
                    this.rootMenu.Delete(label)
                    break
                }
            }

            if !this._hasPinnedSeparator {
                this.rootMenu.Insert("1&", "") ; visual separator
                this._hasPinnedSeparator := true
            }



            ; create bound callback for pinned item
            bound := (n, p, m) =>
                this.Callback(n, p, m, action)

            ; add pin to PinnedItems list
            this.PinnedItems.Push({
                label: label,
                func:  bound
            })

            ; insert at bottom of pinned section
            this.rootMenu.Insert(
                this.PinnedItems.Length "&",
                label,
                bound
            )
            ; track pinned item in menuItems
            this.menuItems["root"].Push({label: label, func: bound})

            return
        }

        ; NORMAL CLICK → EXECUTE
        this._execute(action)
    }
    
    ; -----------------------------
    ; INTERNAL EXECUTION HELPER
    ; -----------------------------
    
    _execute(action) {
        if action is Array {
            for fn in action
                fn.Call()
        } else {
            action.Call()
        }
    }

    ; -----------------------------
    ; INTERNAL PATH ADDITION
    ; -----------------------------
    _addPath(Folder, name, fn, options := "") {
        currentMenu := this.rootMenu
        mapKey := ""

        for _, tag in Folder {
            tag := Trim(tag)
            if tag = ""
                continue

            mapKey .= "|" StrLower(tag)

            if !this.submenus.Has(mapKey) {
                submenu := Menu()
                this.submenus[mapKey] := submenu
                currentMenu.Add(tag, submenu)
                this.menuItems[mapKey] := []
            }

            currentMenu := this.submenus[mapKey]
        }

        currentMenu.Add(name, fn, options)

        key := (mapKey = "") ? "root" : mapKey
        if !this.menuItems.Has(key)
            this.menuItems[key] := []
        this.menuItems[key].Push({label:name, func:fn})
    }

    
    ; -----------------------------
    ; INTERNAL SEPARATOR ADDITION
    ; -----------------------------
    _addSeparatorPath(Folder) {
        currentMenu := this.rootMenu
        mapKey := ""

        for _, tag in Folder {
            tag := Trim(tag)
            if tag = ""
                continue

            mapKey .= "|" StrLower(tag)

            if !this.submenus.Has(mapKey) {
                submenu := Menu()
                this.submenus[mapKey] := submenu
                currentMenu.Add(tag, submenu)
                this.menuItems[mapKey] := []
            }

            currentMenu := this.submenus[mapKey]
        }

        currentMenu.Add()
        key := (mapKey = "") ? "root" : mapKey
        if !this.menuItems.Has(key)
            this.menuItems[key] := []
        this.menuItems[key].Push({label:"", func:""})
    }
    
}
