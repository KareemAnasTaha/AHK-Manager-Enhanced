#Requires AutoHotkey v2.0

#SingleInstance Off



; ==============================================================================

; Admin Privileges Check

; ==============================================================================

if !A_IsAdmin {

    try {

        params := ""

        for arg in A_Args

            params .= " " arg

            

        Run('*RunAs "' A_ScriptFullPath '"' params)

    } catch {

        MsgBox("Failed to run script with admin privileges.", "Error", 16)

    }

    ExitApp()

}



; ==============================================================================
; Native Windows 10/11 Dark Mode for ALL Win32 Popup & Tray Menus
; ==============================================================================
AHK_EnableDarkMenus() {
    try {
        static hUx := 0, fnPreferred := 0, fnFlush := 0
        if (!hUx) {
            hUx := DllCall("GetModuleHandle", "Str", "uxtheme.dll", "Ptr")
            if (!hUx)
                hUx := DllCall("LoadLibrary", "Str", "uxtheme.dll", "Ptr")
        }
        if (hUx) {
            if (!fnPreferred)
                fnPreferred := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 135, "Ptr")
            if (!fnFlush)
                fnFlush := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 136, "Ptr")
            if (fnPreferred)
                DllCall(fnPreferred, "Int", 2) ; ForceDark
            if (fnFlush)
                DllCall(fnFlush)
        }
    }
}

AHK_EnableDarkMenus()

; ==============================================================================
; Single Instance Handling (Lock Mode Safe)
; ==============================================================================
prevDHW := A_DetectHiddenWindows
DetectHiddenWindows(true)
myPid := DllCall("GetCurrentProcessId", "UInt")
isLockedIni := false
try isLockedIni := (IniRead(A_ScriptDir "\settings.ini", "LockMode", "Enabled", "0") == "1")
dupPids := []
for hWin in WinGetList("ahk_class AutoHotkey") {
    try {
        if (hWin = A_ScriptHwnd)
            continue
        t := WinGetTitle("ahk_id " hWin)
        if (InStr(t, A_ScriptFullPath) || InStr(t, A_ScriptName) || InStr(t, "AHK_Manager_Enhanced")) {
            p := WinGetPID("ahk_id " hWin)
            if (p && p != myPid)
                dupPids.Push(p)
        }
    }
}
existingHwnd := WinExist("AHK Manager ahk_class AutoHotkeyGUI")
if (!existingHwnd)
    existingHwnd := WinExist("AHK Manager [LOCKED] ahk_class AutoHotkeyGUI")
if (isLockedIni && (existingHwnd || dupPids.Length > 0)) {
    ; Never kill a locked instance — just bring it to front and exit this duplicate launch
    if (existingHwnd) {
        try {
            WinShow("ahk_id " existingHwnd)
            WinRestore("ahk_id " existingHwnd)
            try WinActivate("ahk_id " existingHwnd)
        }
    }
    DetectHiddenWindows(prevDHW)
    ExitApp()
}
for p in dupPids {
    try ProcessClose(p)
}
if (existingHwnd) {
    try {
        ep := WinGetPID("ahk_id " existingHwnd)
        if (ep && ep != myPid)
            ProcessClose(ep)
    }
}
DetectHiddenWindows(prevDHW)

global g_ahkMgrInst := 0
global g_popupAppsSet := Map()
global g_popupAllApps := false
global g_popupMonMode := "Mouse Monitor"
global g_popupCornerMode := "Top-Center"
global g_popupMovedHwnds := Map()
global g_popupMovedMon := Map()
global g_popupOnlyInGame := false
global g_popupAutoDetectFs := true
global g_popupGameAppsSet := Map()
global g_popupLastInGameState := -1
global g_mmpLastNonPopupFgHwnd := 0
global g_mmpLastNonPopupFgExe := "" 
global g_lockedAppsSet := Map()
global g_appLockUnlocked := Map()
global g_appLockPromptOpen := false
global g_appLockLastPromptTick := 0
global g_lockAllowedDrives := Map()
global g_lockStartTime := ""
ManagerApp := AhkManager()

; Auto Self-Reload whenever AHK_Manager_Enhanced.ahk is overwritten or saved on disk (when not locked)
global g_ahkSelfModTime := ""
try g_ahkSelfModTime := FileGetTime(A_ScriptFullPath, "M")
SetTimer(AHK_WatchSelfFileUpdate, 1500)
AHK_WatchSelfFileUpdate() {
    global g_ahkSelfModTime, g_ahkMgrInst
    if (IsSet(g_ahkMgrInst) && IsObject(g_ahkMgrInst) && g_ahkMgrInst.LockModeActive)
        return
    try {
        curMod := FileGetTime(A_ScriptFullPath, "M")
        if (curMod != "" && g_ahkSelfModTime != "" && curMod != g_ahkSelfModTime) {
            g_ahkSelfModTime := curMod
            Sleep(250)
            Reload()
        }
    }
}



class AhkManager {

    MainGui := ""

    HeaderBg := ""
    DupWarnBar := ""
    DupWarnVisible := false
    DuplicateDetails := []
    UndoStack := []

    StatusBg := ""

    StatusLabel := ""

    ScriptCountLabel := ""

    SearchContainer := ""
    SearchInnerBg := ""
    SearchIcon := ""
    SearchFocused := false
    SearchPillW := 100
    ScriptListHeaderHwnd := 0

    SearchBox := ""

    TrayIconFilePath := ""

    RefreshIcon := ""

    BtnSettings := ""

    ShortcutsBtn := ""

    BtnQuickActions := ""
    BtnLockMode := ""
    LockBannerBar := ""

    ; Lock Mode State & Anti-Close Guardian
    LockModeActive := false
    LockPasswordHash := ""
    LockPasswordSalt := ""
    LockWatchdogPid := 0
    LockWatchdogPath := A_Temp "\ahk_mgr_lock_guard.ahk"
    LockedScriptPaths := []
    LockFailedAttempts := 0
    LockCooldownUntilTick := 0
    StrictBlockItems := []
    StrictEndEpoch := 0
    StrictLockActive := false
    LvStrictBlock := ""
    LblStrictStatus := ""
    DdlStrictDur := ""
    BtnStrictStart := ""
    BtnStrictRem := "" 
    LockPasswordGui := ""
    IsLockDialogOpen := false

    ScriptList := ""

    DefaultScriptDir := A_MyDocuments

    ScriptEditorGui := ""

    IsEditorOpen := false

    CurrentEditingFile := ""

    EditorHeaderBg := ""

    EditorGrpFile := ""

    EditorGrpCode := ""

    EditorNameBox := ""

    EditorDirBox := ""

    EditorCodeBox := ""

    EditorStatusBg := ""

    EditorStatusLbl := ""

    MasterAddGui := ""

    IsMasterAddOpen := false

    ; Script Info Pop-Out Window

    ScriptInfoGui := ""

    IsScriptInfoOpen := false

    ScriptInfoCurrentPath := ""

    ScriptInfoTitleLbl := ""

    ScriptInfoMetaLbl := ""

    ScriptInfoSummaryBox := ""

    ScriptInfoNoteBox := ""

    ScriptInfoSizeLbl := ""

    ScriptInfoStatusLbl := ""

    ScriptNotesFilePath := A_ScriptDir "\script_notes.ini"

    ; Drag-and-Drop State (Move Scripts Between Masters)

    DragCandidateRow := 0

    DragCandidateItem := ""

    DragCandidateItems := []

    DragPendingSingleClickRow := 0

    IsSweepSelecting := false
    _isRefreshing := false
    _isRendering := false

    SweepLastRow := -1

    SuppressAutoReloadUntil := 0

    DragStartX := 0

    DragStartY := 0

    IsDraggingScript := false
    DragMouseButton := ""
    SuppressNextContextMenu := false
    DragActionMode := ""
    DragTargetIndex := 0
    TopScriptOrder := []

    DragHoverRow := -1

    DragTargetMaster := ""

    ToolTipLastHwnd := 0

    

    ; Unified Settings GUI elements

    SettingsGui := ""

    IsSettingsOpen := false

    TabHeader1 := ""
    TabHeader1Icon := ""
    GdipToken := 0
    MenuRoundHook := 0
    MenuRoundCb := 0

    TabHeader2 := ""

    TabIndicator := ""

    Tab1Controls := []

    Tab2Controls := []
    Tab3Controls := []
    Tab3Layout := ""
    TabHeader3 := ""
    LvLockedApps := ""
    LblAppLockStatus := ""
    EdPopupApps := ""
    DdlPopupMon := ""
    DdlPopupCorner := ""
    PopupTargetApps := "TickTick.exe"
    PopupMonitor := "Mouse Monitor"
    PopupCorner := "Top-Center"
    PopupAllApps := false
    ChkPopupAllApps := ""
    PopupOnlyInGame := false
    PopupAutoDetectFs := true
    PopupGameApps := ""
    ChkPopupOnlyInGame := ""
    BtnPopupTriggerApps := ""
    LockedApps := []
    HiddenFolders := []
    IntruderSnap := true
    IntruderSnapDir := ""
    ChkIntruderSnap := ""
    LockShutdownOnFail := false
    LockShutdownMaxAttempts := 5
    ChkLockShutdown := ""
    DdlLockMaxTries := ""
    BtnHiddenFolders := ""

    

    LvStartupScripts := ""

    LvAppLinked := ""

    LvAutoPause := ""
    ChkAutoPauseFocusOnly := ""
    AutoPauseFocusOnly := false
    AutoPauseTempExceptions := Map()
    AutoPausePendingState := Map()
    MenuPopupHook := 0
    ShowColVersion := true
    ShowColStatus := true
    ShowColType := true
    ShowColDateMod := true
    ShowColSize := true

    ShowColSortName := true
    ShowColRam := true
    RamHeaderMode := "All" ; "Scripts" | "Manager" | "All"
    SortMode := ""
    SortAsc := true
    TypeFilter := "All"
    ShowManagerInList := false

    LastRunScriptDir := ""
    AutoReloadOnChange := true
    FileModTimes := Map()
    KnownFolderScripts := Map()
    LastAutoReloadTick := 0

    LvAppConflict := ""

    LvFocusMode := ""

    

    ; Sub Guis Tracker

    ActiveSubGui := ""

    IsDialogActive := false

    

    ; Shortcuts Help / Configuration GUI

    HelpGui := ""

    IsHelpOpen := false

    ShortcutCtrls := Map()

    HelpCloseBtn := ""

    HelpTabBtn1 := ""

    HelpTabBtn2 := ""

    HelpTabIndicator := ""

    HelpTab1Ctrls := []

    HelpTab2Ctrls := []

    HelpActiveTab := 1

    HelpSearchBox := ""

    HelpScriptFilter := ""

    HelpScriptsLV := ""

    HelpDetailBox := ""

    HelpCountLbl := ""

    HelpAllShortcutRows := []

    HelpFilteredRows := []

    HelpSelectedScriptPath := ""
    HelpSelectedRow := ""
    HelpLastConflictSig := ""
    HelpConflictCount := 0
    HelpConflictSummary := ""

    

    GroupAll := ""

    GroupSingle := ""

    GroupUtils := ""

    

    BtnReloadAll := ""

    BtnSuspendAll := ""

    BtnKillAll := ""

    BtnReload := ""

    BtnSuspend := ""

    BtnKill := ""

    BtnEdit := ""

    BtnInfo := ""

    BtnOpenGui := ""

    BtnGuiReload := ""

    BtnGuiEdit := ""

    BtnQuit := ""

    

    ScriptMap := Map()

    AllScripts := []

    DisplayList := []

    ExpandedMasters := Map()
    ChildWeightCache := Map()

    

    SuspendedScripts := Map()

    AutoSuspendedMap := Map()

    ProcessStateMap := Map()

    AutoProcessRules := []

    RulesFilePath := A_ScriptDir "\rules.json"

    

    ; Manager, Startup & Automation Config

    SettingsFilePath := A_ScriptDir "\settings.ini"

    ManagerStartup := true

    GlassOpacity := 215     ; Window Opacity (80-255)

    GlassBlur := 0          ; Frosted Blur / Tint Intensity (0-255)

    StartupScripts := []

    StartupMinimizedMap := Map()

    AppLinkedRules := []    ; Array of {exe: "app.exe", script: "path.ahk"}

    AppConflictRules := []  ; Array of {trigger: "app1.exe", targets: ["app2.exe", ...], action: "Suspend"/"CloseOnly"/"CloseReopen"}

    ConflictRuntimeState := Map()

    

    ; Focus Mode / Anti-Popup State

    FocusModeApps := []     ; Array of {exe: "app.exe", mode: "Anti-Notification"|"Anti-Popup"|"Both"}
    ActiveFocusModeType := ""
    OriginalToastEnabledState := 1

    OriginalGlobalToastsState := 1

    OriginalWnfQuietHoursState := 0
    NotificationsMutedByFocus := false
    LastUserSwitchTick := 0

    FocusModeEngaged := false

    LastActiveGameHwnd := 0

    OriginalNotificationSoundState := 1

    

    ; Hotkeys Management

    ShortcutsFilePath := A_ScriptDir "\shortcuts.json"

    DefaultShortcuts := Map(

        "ReloadSingle", "^r",

        "ReloadAll", "^+r",

        "SuspendSingle", "^s",

        "SuspendAll", "^+s",

        "KillSingle", "^k",

        "KillAll", "^+k",

        "EditScript", "^e",
        "UndoAction", "!z",

        "OpenGui", "^g",

        "Refresh", "F5",

        "FocusSearch", "^f",

        "Settings", "^p",

        "Help", "F1",

        "NewScript", "^n",

        "ScriptInfo", "^i",

        "LaunchScript", "^o",

        "ToggleManager", "!+q"

    )

    CurrentShortcuts := Map()

    RegisteredGuiHotkeysList := []

    RegisteredGlobalHotkeysList := []

    

    ShortcutLabels := [

        {key: "ReloadSingle", label: "Reload Selected Script:"},

        {key: "ReloadAll", label: "Reload All Scripts:"},

        {key: "SuspendSingle", label: "Suspend Selected Script:"},

        {key: "SuspendAll", label: "Suspend All Scripts:"},

        {key: "KillSingle", label: "Kill Selected Script:"},

        {key: "KillAll", label: "Kill All Scripts:"},

        {key: "EditScript", label: "Edit Selected Script:"},
        {key: "UndoAction", label: "Undo / Restore Last Action:"},

        {key: "OpenGui", label: "Open Selected GUI:"},

        {key: "Refresh", label: "Refresh Script List:"},

        {key: "FocusSearch", label: "Focus Search Box:"},

        {key: "Settings", label: "Open Settings Rules:"},

        {key: "Help", label: "Open Shortcuts Window:"},

        {key: "NewScript", label: "New AHK Script / Editor:"},

        {key: "ScriptInfo", label: "Script Info Pop-Out:"},

        {key: "LaunchScript", label: "Run / Launch AHK Script(s):"},

        {key: "ToggleManager", label: "Open/Toggle AHK Manager:"}

    ]

    

    ActionHistory := [] 

    IsProcessing := false

    EditorPath := ""

    

    SearchBoxOldProc := 0

    ListViewOldProc := 0

    ClearStatusFn := ""

    

    __New() {

        AHK_EnableDarkMenus()
        this.EnsureMenuRoundHook()

        this.ExpandedMasters.CaseSense := "Off"
        this.LoadSettings()
        this.InitStrictFocusFromIni()

        this.LoadShortcuts()

        this.LoadRules()
        SetTimer(() => this.RestoreOrphanedAutoPauseMasters(), -1500)

        this.SetupTray()

        this.SyncManagerStartup()

        this.FindEditor()

        

        this.ClearStatusFn := this.ClearStatus.Bind(this)

        this.BuildGui()

        this.ApplyTaskbarAppIdentity(this.MainGui.Hwnd)

        this.RegisterAllHotkeys()

        

        OnMessage(0x004E, this.OnListViewNotify.Bind(this))

        OnMessage(0x001C, this.OnAppActivate.Bind(this)) ; WM_ACTIVATEAPP

        OnMessage(0x0200, this.OnMouseMoveToolTip.Bind(this)) ; WM_MOUSEMOVE

        OnMessage(0x0100, this.OnGlobalEditKeyDown.Bind(this)) ; WM_KEYDOWN (Ctrl+Backspace in any Edit)

        OnMessage(0x0102, this.OnGlobalEditChar.Bind(this)) ; WM_CHAR (suppress 0x7F box char)



        local startMinimized := false

        for arg in A_Args {

            if (arg = "/startup" || arg = "-startup" || arg = "--startup") {

                startMinimized := true

                break

            }

        }



        this.LaunchStartupScripts()



        if (startMinimized) {

            this.RefreshScripts()

        } else {

            this.ShowMainGuiOnTargetMonitor(1120, 580)

        this.DefocusControl()

            this.UpdateAllGlass()

            this.RefreshScripts()

            this.ScriptList.Focus() 

        }

        

        SetTimer(this.AutoRefresh.Bind(this), 1000)

        SetTimer(this.WatchProcessRules.Bind(this), 300)

        SetTimer(this.WatchAppLinkedRules.Bind(this), 1200)

        SetTimer(this.WatchAppConflictRules.Bind(this), 1000)

        SetTimer(this.WatchFocusMode.Bind(this), 150)

        SetTimer(this.WatchScriptFileChanges.Bind(this), 1200)

        OnExit(this.OnAppExit.Bind(this))
        OnMessage(0x0010, this.OnWmClose.Bind(this))      ; WM_CLOSE
        OnMessage(0x0112, this.OnWmSysCommand.Bind(this)) ; WM_SYSCOMMAND (SC_CLOSE)
        OnMessage(0x8055, this.OnMmpTrayOpenRequest.Bind(this)) ; Admin Tray-Open Bridge from Windhawk Explorer
        try DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", this.MainGui.Hwnd, "UInt", 0x8055, "UInt", 1, "Ptr", 0)
        try DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd, "UInt", 0x8055, "UInt", 1, "Ptr", 0)
        this.LockModeActive := false

    }



    ; ==============================================================================

    ; Click-Outside Minimize Handler (Minimizes without closing Settings/Sub-Guis)

    ; ==============================================================================

    OnAppActivate(wParam, lParam, msg, hwnd) {

        if (!wParam) {

            ToolTip()

            this.ToolTipLastHwnd := 0

        }

    }



    OnMouseMoveToolTip(wParam, lParam, msg, hwnd) {

        if (hwnd == this.ToolTipLastHwnd)

            return

        this.ToolTipLastHwnd := hwnd

        try {

            ctrl := GuiCtrlFromHwnd(hwnd)

            if (ctrl && ctrl.HasOwnProp("ToolTip") && ctrl.ToolTip != "") {

                ToolTip(ctrl.ToolTip)

                SetTimer(() => ToolTip(), -2500)

                return

            }

        }

        ToolTip()

    }

    ; ==============================================================================
    ; Global Ctrl+Backspace Support Across Every Edit Box in AHK Manager
    ; ==============================================================================
    OnGlobalEditChar(wParam, lParam, msg, hwnd) {
        if (wParam == 0x7F) {
            try {
                if (WinGetClass("ahk_id " hwnd) == "Edit")
                    return 0
            }
        }
    }

    OnGlobalEditKeyDown(wParam, lParam, msg, hwnd) {
        if (wParam != 0x08 || !GetKeyState("Ctrl", "P")) ; VK_BACK + Ctrl
            return
        if (this.SearchBox && hwnd == this.SearchBox.Hwnd)
            return ; Already handled by SearchBoxWndProc
        try {
            if (WinGetClass("ahk_id " hwnd) != "Edit")
                return
            if (WinGetStyle("ahk_id " hwnd) & 0x0800) ; ES_READONLY
                return

            local selStart := 0, selEnd := 0
            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x00B0, "UInt*", &selStart, "UInt*", &selEnd) ; EM_GETSEL

            if (selStart != selEnd) {
                DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x00C2, "Ptr", 1, "Str", "") ; EM_REPLACESEL (undoable)
                return 0
            }

            if (selStart <= 0)
                return 0

            local txt := ControlGetText("ahk_id " hwnd)
            local pos := selStart

            ; If right after CRLF newline, delete just the newline
            if (pos >= 2 && SubStr(txt, pos - 1, 2) == "`r`n") {
                pos -= 2
            } else if (pos >= 1 && (SubStr(txt, pos, 1) == "`n" || SubStr(txt, pos, 1) == "`r")) {
                pos -= 1
            } else {
                ; Skip trailing spaces/tabs on the same line
                while (pos >= 1 && (SubStr(txt, pos, 1) == " " || SubStr(txt, pos, 1) == "`t"))
                    pos--
                ; Delete previous word (alphanumeric/Arabic/underscore) or punctuation run
                if (pos >= 1) {
                    local ch := SubStr(txt, pos, 1)
                    if RegExMatch(ch, "[\w\x{0600}-\x{06FF}]") {
                        while (pos >= 1 && RegExMatch(SubStr(txt, pos, 1), "[\w\x{0600}-\x{06FF}]"))
                            pos--
                    } else if (ch != "`n" && ch != "`r") {
                        while (pos >= 1 && !RegExMatch(SubStr(txt, pos, 1), "[\s\w\x{0600}-\x{06FF}]"))
                            pos--
                    }
                }
            }

            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x00B1, "Ptr", pos, "Ptr", selStart) ; EM_SETSEL
            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x00C2, "Ptr", 1, "Str", "")       ; EM_REPLACESEL
            return 0
        }
    }



    ; ==============================================================================

    ; Dual-Control Glass Engine (Synchronizes Opacity + Blurness & Locks Window Color)

    ; ==============================================================================

    UpdateAllGlass() {
        try {
            if (IsObject(this.MainGui) && WinExist("ahk_id " this.MainGui.Hwnd))
                this.ApplyGlass(this.MainGui)
        }
        try {
            if (IsObject(this.SettingsGui) && WinExist("ahk_id " this.SettingsGui.Hwnd))
                this.ApplyGlass(this.SettingsGui)
        }
        try {
            if (IsObject(this.HelpGui) && WinExist("ahk_id " this.HelpGui.Hwnd))
                this.ApplySolidDarkTheme(this.HelpGui)
        }
        try {
            if (IsObject(this.ScriptEditorGui) && WinExist("ahk_id " this.ScriptEditorGui.Hwnd))
                this.ApplySolidDarkTheme(this.ScriptEditorGui)
        }
        try {
            if (IsObject(this.MasterAddGui) && WinExist("ahk_id " this.MasterAddGui.Hwnd))
                this.ApplySolidDarkTheme(this.MasterAddGui)
        }
        try {
            if (IsObject(this.ScriptInfoGui) && WinExist("ahk_id " this.ScriptInfoGui.Hwnd))
                this.ApplySolidDarkTheme(this.ScriptInfoGui)
        }
        try {
            if (IsObject(this.ActiveSubGui) && WinExist("ahk_id " this.ActiveSubGui.Hwnd))
                this.ApplyGlass(this.ActiveSubGui)
        }
    }



    ApplySolidDarkTheme(guiObj) {

        if !IsObject(guiObj)

            return

        hwnd := guiObj.Hwnd

        prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)

        try {

            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x0127, "Ptr", 0x00010001, "Ptr", 0)

            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x0128, "Ptr", 0x00010001, "Ptr", 0)



            guiObj.BackColor := "121216"



            noBackdrop := 1

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 38, "Int*", noBackdrop, "UInt", 4)



            darkMode := 1

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 20, "Int*", darkMode, "UInt", 4)



            colorRef := 0x00161212 ; Deep solid dark #121216

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 35, "UInt*", colorRef, "UInt", 4)



            textColor := 0x00FFFFFF

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 36, "UInt*", textColor, "UInt", 4)



            borderColor := 0x002E2E36

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 34, "UInt*", borderColor, "UInt", 4)

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33, "Int*", 2, "UInt", 4) ; DWMWCP_ROUND (Win11 rounded corners)

            this.EnsureMenuRoundHook()
            this.ApplyDarkButtons(guiObj)
            this.ApplyRoundedLists(guiObj)
            local gRef := guiObj
            SetTimer(((gr, *) => (IsObject(gr) ? this.ApplyRoundedLists(gr) : 0)).Bind(gRef), -50)



            ; Keep 100% solid opaque (zero gray bleed-through)

            WinSetTransparent("Off", hwnd)

        }

        DetectHiddenWindows(prevDHW)

    }



    ApplyGlass(guiObj) {

        if !IsObject(guiObj)

            return

        hwnd := guiObj.Hwnd

        opacity := this.GlassOpacity

        blur := this.GlassBlur



        prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)

        try {

            ; 1. Suppress dotted focus rectangles across the window

            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x0127, "Ptr", 0x00010001, "Ptr", 0)

            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x0128, "Ptr", 0x00010001, "Ptr", 0)



            ; 2. Lock rich deep obsidian dark surface (never turns grey when dragging Blurness)

            if (guiObj.BackColor != "101014")

                guiObj.BackColor := "101014"



            if (guiObj == this.MainGui) {

                if this.HeaderBg

                    this.HeaderBg.Opt("Background18181e")

                if (this.StatusBg && this.StatusLabel.Value = "Ready")

                    this.StatusBg.Opt("Background14141a")

            }



            ; 3. Disable Windows 11 SystemBackdrop (Attr 38 = 1) so inactive windows NEVER turn grey!

            noBackdrop := 1 ; DWMSBT_NONE

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 38, "Int*", noBackdrop, "UInt", 4)



            ; 4. Lock Dark Mode + Exact Titlebar & Border Color so active & inactive windows look 100% identical

            darkMode := 1

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 20, "Int*", darkMode, "UInt", 4)

            

            colorRef := 0x00141010 ; Deep obsidian #101014

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 35, "UInt*", colorRef, "UInt", 4) ; DWMWA_CAPTION_COLOR

            

            textColor := 0x00FFFFFF

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 36, "UInt*", textColor, "UInt", 4) ; DWMWA_TEXT_COLOR



            borderColor := 0x002B2B2B

            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 34, "UInt*", borderColor, "UInt", 4) ; DWMWA_BORDER_COLOR

            this.EnsureMenuRoundHook()
            this.ApplyDarkButtons(guiObj)

            ; 5. Use native Windows 11 smooth rounded corners (DWMWCP_ROUND = 2)
            ; (Skipping legacy Win10 SetWindowCompositionAttribute because it forces sharp 90-degree corners on Win11!)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33, "Int*", 2, "UInt", 4)

            this.ApplyRoundedLists(guiObj)



            ; 6. Smoothly blend Gaussian blur diffusion across the full 0-255 Blurness range

            effectiveAlpha := Round(opacity - ((blur / 255) * 85))

            if (effectiveAlpha < 105)

                effectiveAlpha := 105

            if (effectiveAlpha > 255)

                effectiveAlpha := 255



            WinSetTransparent(effectiveAlpha, hwnd)

        }

        DetectHiddenWindows(prevDHW)

    }



    ; ==============================================================================

    ; Configuration & Persistence

    ; ==============================================================================

    LoadSettings() {

        try this.ManagerStartup := (IniRead(this.SettingsFilePath, "General", "ManagerStartup", "1") == "1")
        try this.EditMode := Trim(IniRead(this.SettingsFilePath, "General", "EditMode", "notepad"))
        try this.AutoPauseFocusOnly := (IniRead(this.SettingsFilePath, "General", "AutoPauseFocusOnly", "0") == "1")
        try this.ShowColVersion := (IniRead(this.SettingsFilePath, "Columns", "Version", "1") == "1")
        try this.ShowColStatus := (IniRead(this.SettingsFilePath, "Columns", "Status", "1") == "1")
        try this.ShowColType := (IniRead(this.SettingsFilePath, "Columns", "Type", "1") == "1")
        try this.ShowColDateMod := (IniRead(this.SettingsFilePath, "Columns", "DateModified", "1") == "1")
        try this.ShowColSize := (IniRead(this.SettingsFilePath, "Columns", "Size", "1") == "1")

        try this.ShowColSortName := (IniRead(this.SettingsFilePath, "Columns", "SortName", "1") == "1")
        try this.ShowColRam := (IniRead(this.SettingsFilePath, "Columns", "RAM", "1") == "1")
        try {
            local rhm := Trim(IniRead(this.SettingsFilePath, "Columns", "RamHeaderMode", "All"))
            this.RamHeaderMode := (rhm = "Scripts" || rhm = "Manager" || rhm = "All") ? rhm : "All"
        }
        try this.ShowManagerInList := (IniRead(this.SettingsFilePath, "General", "ShowManagerInList", "0") == "1")

        try this.LastRunScriptDir := Trim(IniRead(this.SettingsFilePath, "General", "LastRunScriptDir", ""))
        try this.AutoReloadOnChange := (IniRead(this.SettingsFilePath, "General", "AutoReloadOnChange", "1") == "1")
        try {
            local rawOrder := Trim(IniRead(this.SettingsFilePath, "General", "TopScriptOrder", ""))
            this.TopScriptOrder := []
            if (rawOrder != "") {
                for ordName in StrSplit(rawOrder, "|") {
                    local tOrd := Trim(ordName)
                    if (tOrd != "")
                        this.TopScriptOrder.Push(tOrd)
                }
            }
        }

        try this.GlassOpacity := Integer(IniRead(this.SettingsFilePath, "General", "GlassOpacity", "215"))

        try this.GlassBlur := Integer(IniRead(this.SettingsFilePath, "General", "GlassBlur", "0"))

        try {

            savedDir := Trim(IniRead(this.SettingsFilePath, "General", "DefaultScriptDir", A_MyDocuments))

            this.DefaultScriptDir := (savedDir != "" && DirExist(savedDir)) ? savedDir : A_MyDocuments

        } catch {

            this.DefaultScriptDir := A_MyDocuments

        }

        

        this.StartupScripts := []

        try {

            local rawStartup := IniRead(this.SettingsFilePath, "StartupScripts", "Paths", "")

            if (rawStartup != "") {

                for path in StrSplit(rawStartup, "|") {

                    pTrim := Trim(path)

                    if (pTrim != "" && FileExist(pTrim))

                        this.StartupScripts.Push(pTrim)

                }

            }

        }

        this.StartupMinimizedMap := Map()

        try {

            local rawMin := IniRead(this.SettingsFilePath, "StartupScripts", "MinimizedPaths", "")

            if (rawMin != "") {

                for mp in StrSplit(rawMin, "|") {

                    local mTrim := Trim(mp)

                    if (mTrim != "")

                        this.StartupMinimizedMap[StrLower(mTrim)] := true

                }

            }

        }



        this.AppLinkedRules := []

        try {

            local rawAppRules := IniRead(this.SettingsFilePath, "AppLinkedScripts", "Data", "")

            if (rawAppRules != "") {

                for item in StrSplit(rawAppRules, "|") {

                    if InStr(item, "*") {

                        parts := StrSplit(item, "*", , 2)

                        exePart := Trim(parts[1])

                        scrPart := Trim(parts[2])

                        if (exePart != "" && scrPart != "" && FileExist(scrPart))

                            this.AppLinkedRules.Push({exe: exePart, script: scrPart})

                    }

                }

            }

        }



        this.AppConflictRules := []

        try {

            local rawConflicts := IniRead(this.SettingsFilePath, "AppConflictRules", "Data", "")

            if (rawConflicts != "") {

                for item in StrSplit(rawConflicts, "|") {

                    if InStr(item, "*") {

                        parts := StrSplit(item, "*", , 3)

                        if (parts.Length >= 3) {

                            trig := Trim(parts[1])

                            targsStr := Trim(parts[2])

                            act := Trim(parts[3])

                            targets := []

                            for t in StrSplit(targsStr, ",") {

                                tTrim := Trim(t)

                                if (tTrim != "")

                                    targets.Push(tTrim)

                            }

                            if (trig != "" && targets.Length > 0)

                                this.AppConflictRules.Push({trigger: trig, targets: targets, action: act})

                        }

                    }

                }

            }

        }



        this.FocusModeApps := []

        try {

            local rawFocus := IniRead(this.SettingsFilePath, "FocusMode", "Apps", "")

            if (rawFocus != "") {

                for entry in StrSplit(rawFocus, "|") {

                    local eTrim := Trim(entry)

                    if (eTrim = "")

                        continue

                    local parts := StrSplit(eTrim, "*")

                    local fExe := Trim(parts[1])

                    local fMode := (parts.Length >= 2 && Trim(parts[2]) != "") ? Trim(parts[2]) : "Both"

                    if (fMode != "Anti-Notification" && fMode != "Anti-Popup" && fMode != "Both")

                        fMode := "Both"

                    if (fExe != "")

                        this.FocusModeApps.Push({exe: fExe, mode: fMode})

                }

            }

        }

        try {
            global g_ahkMgrInst := this
        this.LockPasswordHash := Trim(IniRead(this.SettingsFilePath, "LockMode", "PasswordHash", ""))
        this.PopupTargetApps := Trim(IniRead(this.SettingsFilePath, "PopupPos", "Apps", "TickTick.exe"))
        this.PopupMonitor := Trim(IniRead(this.SettingsFilePath, "PopupPos", "Monitor", "Mouse Monitor"))
        this.PopupCorner := Trim(IniRead(this.SettingsFilePath, "PopupPos", "Corner", "Top-Center"))
        this.PopupAllApps := (IniRead(this.SettingsFilePath, "PopupPos", "AllApps", "0") == "1")
        this.PopupOnlyInGame := (IniRead(this.SettingsFilePath, "PopupPos", "OnlyInGame", "0") == "1")
        this.PopupAutoDetectFs := (IniRead(this.SettingsFilePath, "PopupPos", "AutoDetectFs", "1") == "1")
        this.PopupGameApps := Trim(IniRead(this.SettingsFilePath, "PopupPos", "GameApps", ""))
        this.LockedApps := []
        rawLocked := Trim(IniRead(this.SettingsFilePath, "LockMode", "LockedApps", ""))
        if (rawLocked != "") {
            for item in StrSplit(rawLocked, "|") {
                t := StrLower(Trim(item))
                if (t != "")
                    this.LockedApps.Push(t)
            }
        }
        this.HiddenFolders := []
        rawHid := Trim(IniRead(this.SettingsFilePath, "LockMode", "HiddenFolders", ""))
        if (rawHid != "") {
            for fp in StrSplit(rawHid, "|") {
                t := Trim(fp)
                if (t != "")
                    this.HiddenFolders.Push(t)
            }
        }
        this.IntruderSnap := (IniRead(this.SettingsFilePath, "LockMode", "IntruderSnap", "1") == "1")
        this.BlockNewInstalls := (IniRead(this.SettingsFilePath, "LockMode", "BlockNewInstalls", "1") == "1")
        this.IntruderSnapDir := Trim(IniRead(this.SettingsFilePath, "LockMode", "IntruderSnapDir", EnvGet("LOCALAPPDATA") "\AHKManager\IntruderLogs"))
        this.LockShutdownOnFail := (IniRead(this.SettingsFilePath, "LockMode", "ShutdownOnFail", "0") == "1")
        local _maxTries := Integer(IniRead(this.SettingsFilePath, "LockMode", "ShutdownMaxAttempts", "5"))
        this.LockShutdownMaxAttempts := (_maxTries >= 2 && _maxTries <= 20) ? _maxTries : 5
        this.VaultItems := []
        this.VaultStrictMode := (IniRead(this.SettingsFilePath, "VaultLock", "StrictMode", "0") == "1")
        this.VaultHotkeysEnabled := (IniRead(this.SettingsFilePath, "VaultLock", "HotkeysEnabled", "0") == "1")
        MMP_SyncPopupAndLockConfig(this)
            this.LockModeActive := false
        } catch {
            this.LockModeActive := false
        }

    }



    SaveSettings() {

        try {

            IniWrite(this.ManagerStartup ? "1" : "0", this.SettingsFilePath, "General", "ManagerStartup")
            IniWrite(this.EditMode, this.SettingsFilePath, "General", "EditMode")
            IniWrite(this.AutoPauseFocusOnly ? "1" : "0", this.SettingsFilePath, "General", "AutoPauseFocusOnly")
            IniWrite(this.ShowColVersion ? "1" : "0", this.SettingsFilePath, "Columns", "Version")
            IniWrite(this.ShowColStatus ? "1" : "0", this.SettingsFilePath, "Columns", "Status")
            IniWrite(this.ShowColType ? "1" : "0", this.SettingsFilePath, "Columns", "Type")
            IniWrite(this.ShowColDateMod ? "1" : "0", this.SettingsFilePath, "Columns", "DateModified")
            IniWrite(this.ShowColSize ? "1" : "0", this.SettingsFilePath, "Columns", "Size")

            IniWrite(this.ShowColSortName ? "1" : "0", this.SettingsFilePath, "Columns", "SortName")
            IniWrite(this.ShowColRam ? "1" : "0", this.SettingsFilePath, "Columns", "RAM")
            IniWrite(this.RamHeaderMode, this.SettingsFilePath, "Columns", "RamHeaderMode")
            IniWrite(this.ShowManagerInList ? "1" : "0", this.SettingsFilePath, "General", "ShowManagerInList")

            if (this.LastRunScriptDir != "")

                IniWrite(this.LastRunScriptDir, this.SettingsFilePath, "General", "LastRunScriptDir")
            IniWrite(this.AutoReloadOnChange ? "1" : "0", this.SettingsFilePath, "General", "AutoReloadOnChange")
            local joinedOrder := ""
            for idx, ordName in this.TopScriptOrder
                joinedOrder .= (idx > 1 ? "|" : "") ordName
            IniWrite(joinedOrder, this.SettingsFilePath, "General", "TopScriptOrder")

            IniWrite(this.GlassOpacity, this.SettingsFilePath, "General", "GlassOpacity")

            IniWrite(this.GlassBlur, this.SettingsFilePath, "General", "GlassBlur")

            IniWrite(this.DefaultScriptDir, this.SettingsFilePath, "General", "DefaultScriptDir")

            

            joinedStartup := ""

            for p in this.StartupScripts

                joinedStartup .= (joinedStartup = "" ? "" : "|") . p

            IniWrite(joinedStartup, this.SettingsFilePath, "StartupScripts", "Paths")

            local joinedMin := ""

            for mp, isMin in this.StartupMinimizedMap {

                if (isMin)

                    joinedMin .= (joinedMin = "" ? "" : "|") mp

            }

            IniWrite(joinedMin, this.SettingsFilePath, "StartupScripts", "MinimizedPaths")

            

            joinedLinked := ""

            for r in this.AppLinkedRules

                joinedLinked .= (joinedLinked = "" ? "" : "|") . r.exe "*" r.script

            IniWrite(joinedLinked, this.SettingsFilePath, "AppLinkedScripts", "Data")



            joinedConflicts := ""

            for c in this.AppConflictRules {

                tJoined := ""

                for t in c.targets

                    tJoined .= (tJoined = "" ? "" : ",") t

                joinedConflicts .= (joinedConflicts = "" ? "" : "|") . c.trigger "*" tJoined "*" c.action

            }

            IniWrite(joinedConflicts, this.SettingsFilePath, "AppConflictRules", "Data")



            joinedFocus := ""

            for a in this.FocusModeApps {

                local fExe := IsObject(a) ? a.exe : a

                local fMode := IsObject(a) ? a.mode : "Both"

                joinedFocus .= (joinedFocus = "" ? "" : "|") . fExe "*" fMode

            }

            IniWrite(joinedFocus, this.SettingsFilePath, "FocusMode", "Apps")

            IniWrite(this.LockModeActive ? "1" : "0", this.SettingsFilePath, "LockMode", "Enabled")
            IniWrite(this.LockPasswordHash, this.SettingsFilePath, "LockMode", "PasswordHash")
            IniWrite(this.LockPasswordSalt, this.SettingsFilePath, "LockMode", "Salt")

        }

    }



    SyncManagerStartup() {

        local cleanName := "AHK_Manager.lnk"

        local cleanPath := A_Startup "\" cleanName



        for oldName in ["AHK Manager.lnk", "AHK_Manager.ahk.lnk", "AHK Manager.ahk.lnk"] {

            if FileExist(A_Startup "\" oldName) {

                try FileDelete(A_Startup "\" oldName)

            }

        }



        if (this.ManagerStartup) {

            try {

                FileCreateShortcut(A_ScriptFullPath, cleanPath, A_ScriptDir, "/startup", "AHK_Manager", A_ScriptFullPath, "", 1, 7)

            }

        } else {

            if FileExist(cleanPath) {

                try FileDelete(cleanPath)

            }

        }

    }



    IsStartupItemRunning(itemPath) {

        if (itemPath = "")

            return false

        SplitPath(itemPath, &fName, , &fExt)

        if (StrLower(fExt) = "ahk")

            return this.IsScriptRunning(itemPath)

        if (StrLower(fExt) = "exe") {

            return ProcessExist(fName) != 0

        }

        return false

    }



    IsStartupItemMinimized(itemPath) {

        return (itemPath != "" && this.StartupMinimizedMap.Has(StrLower(itemPath)) && this.StartupMinimizedMap[StrLower(itemPath)])

    }



    PreseedScriptModTimes(scriptPath) {
        if (scriptPath = "" || !FileExist(scriptPath))
            return
        try {
            local sig := this.GetFileChangeSig(scriptPath)
            if (sig != "")
                this.FileModTimes[StrLower(scriptPath)] := sig
        }
        SplitPath(scriptPath, , &sDir, &fExt)
        if (StrLower(fExt) != "ahk")
            return
        try {
            local content := FileRead(scriptPath, "UTF-8")
            for rawLine in StrSplit(content, "`n", "`r") {
                if RegExMatch(Trim(rawLine), 'i)^#Include\s+"?([^"]+)"?', &m) {
                    local incRel := Trim(m[1])
                    local incFull := RegExMatch(incRel, "^[A-Za-z]:\\") ? incRel : (sDir "\" incRel)
                    if (FileExist(incFull)) {
                        local cSig := this.GetFileChangeSig(incFull)
                        if (cSig != "")
                            this.FileModTimes[StrLower(incFull)] := cSig
                    }
                }
            }
        }
    }

    LaunchStartupItem(itemPath) {
        if (itemPath = "" || !FileExist(itemPath))
            return false
        SplitPath(itemPath, &fName, &sDir, &fExt)
        local extLow := StrLower(fExt)
        local isAhk := (extLow = "ahk")
        local startMin := this.IsStartupItemMinimized(itemPath)
        local targetExe := fName
        local runDir := sDir

        ; Resolve .lnk shortcuts (e.g. anki.exe.lnk -> anki.exe) so minimized polling tracks the real process!
        if (extLow = "lnk") {
            try {
                FileGetShortcut(itemPath, &lnkOut, &lnkDir)
                if (lnkOut != "") {
                    SplitPath(lnkOut, &lnkExe)
                    if (lnkExe != "")
                        targetExe := lnkExe
                    if (lnkDir != "" && DirExist(lnkDir))
                        runDir := lnkDir
                }
            }
        }

        local pid := 0
        try {
            if (isAhk) {
                this.PreseedScriptModTimes(itemPath)
                Run('"' A_AhkPath '" "' itemPath '"', sDir, startMin ? "Min" : "", &pid)
                if (startMin && pid > 0) {
                    local deadlineAhk := A_TickCount + 8000
                    local stateAhk := {seenHwnd: 0, seenTick: 0, minCount: 0}
                    local fnAhk := ""
                    fnAhk := () => this._PollMinimizeLaunchedApp("", pid, Map(), stateAhk, deadlineAhk, fnAhk)
                    SetTimer(fnAhk, 220)
                }
                return true
            }

            local prevWins := Map()
            if (startMin && targetExe != "") {
                local prevDHW := A_DetectHiddenWindows
                DetectHiddenWindows(false)
                try {
                    for hw in WinGetList("ahk_exe " targetExe) {
                        if (DllCall("user32\IsWindowVisible", "Ptr", hw, "Int"))
                            prevWins[hw] := true
                    }
                }
                DetectHiddenWindows(prevDHW)
            }

            Run('"' itemPath '"', runDir, , &pid)
            if (startMin) {
                local deadline := A_TickCount + 15000
                local capExe := targetExe
                local capPid := pid
                local stateObj := {seenHwnd: 0, seenTick: 0, minCount: 0}
                local fn := ""
                fn := () => this._PollMinimizeLaunchedApp(capExe, capPid, prevWins, stateObj, deadline, fn)
                SetTimer(fn, 220)
            }
            return true
        }
        return false
    }

    _PollMinimizeLaunchedApp(exeName, pid, prevWins, stateObj, deadline, timerFn) {
        if (A_TickCount > deadline) {
            SetTimer(timerFn, 0)
            return
        }
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(false)
        local done := false
        try {
            local wins := []
            if (pid > 0) {
                for hw in WinGetList("ahk_pid " pid)
                    wins.Push(hw)
            }
            if (exeName != "") {
                for hw in WinGetList("ahk_exe " exeName) {
                    if (!prevWins.Has(hw)) {
                        local dup := false
                        for existing in wins
                            if (existing == hw)
                                dup := true
                        if (!dup)
                            wins.Push(hw)
                    }
                }
            }
            for hw in wins {
                if (!DllCall("user32\IsWindowVisible", "Ptr", hw, "Int"))
                    continue
                local exStyle := DllCall("user32\GetWindowLongPtrW", "Ptr", hw, "Int", -20, "Ptr")
                if (exStyle & 0x00000080) ; Skip WS_EX_TOOLWINDOW tooltips/popups
                    continue
                local wx := 0, wy := 0, ww := 0, wh := 0
                try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hw)
                if (ww < 180 || wh < 120)
                    continue
                if (DllCall("user32\IsHungAppWindow", "Ptr", hw, "Int"))
                    continue
                if (stateObj.seenHwnd != hw) {
                    stateObj.seenHwnd := hw
                    stateObj.seenTick := A_TickCount
                    break
                }
                if ((A_TickCount - stateObj.seenTick) < 350)
                    break
                local st := 0
                try st := WinGetMinMax("ahk_id " hw)
                if (st != -1) {
                    PostMessage(0x0112, 0xF020, 0,, "ahk_id " hw) ; SC_MINIMIZE
                    DllCall("user32\ShowWindowAsync", "Ptr", hw, "Int", 6) ; SW_MINIMIZE fallback
                }
                stateObj.minCount += 1
                if (stateObj.minCount >= 2)
                    done := true
                break
            }
        }
        DetectHiddenWindows(prevDHW)
        if (done)
            SetTimer(timerFn, 0)
    }



    ShouldLaunchStartupAppsThisBoot() {
        ; Compute current Windows boot epoch (UTC seconds minus uptime seconds)
        local bootEpoch := DateDiff(A_NowUTC, "19700101000000", "Seconds") - Floor(A_TickCount / 1000)
        local lastBootEpoch := 0
        try lastBootEpoch := Integer(IniRead(this.IniFile, "Runtime", "LastStartupAppsBootEpoch", "0"))
        ; Already launched Startup .exe apps during this Windows boot session (or Manager reloaded)
        if (lastBootEpoch > 0 && Abs(bootEpoch - lastBootEpoch) <= 180)
            return false
        ; Only auto-launch .exe apps if Windows actually booted recently (within 10 min) OR first-ever boot tracking
        try IniWrite(bootEpoch, this.IniFile, "Runtime", "LastStartupAppsBootEpoch")
        return (A_TickCount <= 600000)
    }

    LaunchStartupScripts() {
        if (!IsObject(this.StartupScripts) || this.StartupScripts.Length == 0)
            return
        local allowExeApps := this.ShouldLaunchStartupAppsThisBoot()
        local toLaunch := []
        for scriptPath in this.StartupScripts {
            if (!FileExist(scriptPath))
                continue
            SplitPath(scriptPath, , , &fExt)
            if (StrLower(fExt) != "ahk" && !allowExeApps)
                continue
            if (!this.IsStartupItemRunning(scriptPath))
                toLaunch.Push(scriptPath)
        }
        if (toLaunch.Length == 0)
            return
        this.SuppressAutoReloadUntil := A_TickCount + Max(6500, toLaunch.Length * 500 + 3500)
        for idx, sp in toLaunch {
            local delayMs := (idx - 1) * 280
            if (delayMs <= 0)
                this.LaunchStartupItem(sp)
            else
                SetTimer(ObjBindMethod(this, "LaunchStartupItem", sp), -delayMs)
        }
    }

    IsScriptRunning(fullPath, &foundHwnd := 0) {

        prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)

        foundHwnd := 0

        local isRunning := false

        

        try {

            for hwnd in WinGetList("ahk_class AutoHotkey") {

                if !WinExist("ahk_id " hwnd)

                    continue

                local title := WinGetTitle("ahk_id " hwnd)

                local scriptPath := RegExReplace(title, " - AutoHotkey v[^\s]+$")

                if (StrCompare(scriptPath, fullPath, false) == 0) {

                    isRunning := true

                    foundHwnd := hwnd

                    break

                }

            }

        }

        DetectHiddenWindows(prevDHW)

        return isRunning

    }



    ; ==============================================================================

    ; Automation Watchers

    ; ==============================================================================

    WatchAppLinkedRules() {

        if this.IsProcessing

            return



        for rule in this.AppLinkedRules {

            if !FileExist(rule.script)

                continue

                

            local isAppRunning := ProcessExist(rule.exe) ? true : false

            local scriptHwnd := 0

            local isScriptRunning := this.IsScriptRunning(rule.script, &scriptHwnd)

            

            if (isAppRunning && !isScriptRunning) {

                SplitPath(rule.script, , &lnkDir)
                try Run('"' A_AhkPath '" "' rule.script '"', lnkDir)

            } else if (!isAppRunning && isScriptRunning && scriptHwnd && WinExist("ahk_id " scriptHwnd)) {

                try PostMessage(0x111, 65405, 0,, "ahk_id " scriptHwnd)

            }

        }

    }



    WatchAppConflictRules() {

        if this.IsProcessing

            return



        for idx, rule in this.AppConflictRules {

            local ruleKey := rule.trigger "->" rule.action "->" idx

            if !this.ConflictRuntimeState.Has(ruleKey) {

                this.ConflictRuntimeState[ruleKey] := {wasRunning: false, suspendedMap: Map(), closedPathsMap: Map()}

            }

            local state := this.ConflictRuntimeState[ruleKey]

            local isTriggerRunning := ProcessExist(rule.trigger) ? true : false



            if (isTriggerRunning && !state.wasRunning) {

                state.wasRunning := true

                local affectedCount := 0



                for targetExe in rule.targets {

                    if (StrCompare(targetExe, rule.trigger, false) == 0)

                        continue



                    if (rule.action = "Suspend") {

                        pids := this.GetProcessPids(targetExe)

                        if !state.suspendedMap.Has(targetExe)

                            state.suspendedMap[targetExe] := []



                        for p in pids {

                            if this.SuspendProcessByPid(p) {

                                state.suspendedMap[targetExe].Push(p)

                                affectedCount++

                            }

                        }

                    } 

                    else if (rule.action = "CloseOnly") {

                        targetPid := ProcessExist(targetExe)

                        if (targetPid) {

                            try ProcessClose(targetPid)

                            affectedCount++

                        }

                    }

                    else if (rule.action = "CloseReopen" || rule.action = "Close") {

                        targetPid := ProcessExist(targetExe)

                        if (targetPid) {

                            try {

                                pPath := ProcessGetPath(targetPid)

                                state.closedPathsMap[targetExe] := pPath

                            } catch {

                                state.closedPathsMap[targetExe] := ""

                            }

                            try ProcessClose(targetPid)

                            affectedCount++

                        }

                    }

                }



                if (affectedCount > 0) {

                    local actText := (rule.action = "Suspend") ? "Frozen " : "Closed "

                    this.ShowStatus(actText affectedCount " target apps (Triggered by " rule.trigger ")", 3000, (rule.action = "Suspend" ? "suspend" : "kill"))

                }

            }

            else if (!isTriggerRunning && state.wasRunning) {

                state.wasRunning := false

                local restoredCount := 0



                if (rule.action = "Suspend") {

                    for targetExe, pids in state.suspendedMap {

                        for p in pids {

                            if this.ResumeProcessByPid(p)

                                restoredCount++

                        }

                    }

                    state.suspendedMap.Clear()

                    if (restoredCount > 0)

                        this.ShowStatus("Resumed targets (Trigger " rule.trigger " closed)", 3000, "success")

                }

                else if (rule.action = "CloseReopen" || rule.action = "Close") {

                    for targetExe, pPath in state.closedPathsMap {

                        if (pPath != "" && FileExist(pPath)) {

                            try Run('"' pPath '"')

                            restoredCount++

                        } else {

                            try {

                                Run(targetExe)

                                restoredCount++

                            }

                        }

                    }

                    state.closedPathsMap.Clear()

                    if (restoredCount > 0)

                        this.ShowStatus("Re-opened " restoredCount " target apps", 3000, "success")

                }

            }

        }

    }



    ; ==============================================================================

    ; Robust Focus Mode & Anti-Popup Engine

    ; ==============================================================================

    GetFocusModeLabel(mode) {

        if (mode = "Anti-Notification")

            return "Anti-Notification (Windows Alerts Only)"

        if (mode = "Anti-Popup")

            return "Anti-Popup (Block Focus-Stealing Windows)"

        return "Both (Anti-Popup + Anti-Notification)"

    }



    ; Windows 10/11 Native Focus Assist / Do Not Disturb via WNF

    ; WNF_SHEL_QUIETHOURS_ACTIVE_PROFILE_CHANGED = {0xA3BF1C75, 0x0D83063E}

    ; Profiles: 0 = Off, 1 = Priority Only, 2 = Alarms Only (Full Do Not Disturb)

    QueryWindowsQuietHours() {

        try {

            local wnfName := Buffer(8, 0)

            NumPut("UInt", 0xA3BF1C75, "UInt", 0x0D83063E, wnfName, 0)

            local changeStamp := 0

            local dataBuf := Buffer(4, 0)

            local bufSize := 4

            local hr := DllCall("ntdll\NtQueryWnfStateData", "Ptr", wnfName, "Ptr", 0, "Ptr", 0, "UInt*", &changeStamp, "Ptr", dataBuf, "UInt*", &bufSize, "Int")

            if (hr == 0 && bufSize >= 4)

                return NumGet(dataBuf, 0, "UInt")

        }

        return 0

    }



    SetWindowsQuietHours(profileVal) {

        try {

            local wnfName := Buffer(8, 0)

            NumPut("UInt", 0xA3BF1C75, "UInt", 0x0D83063E, wnfName, 0)

            local dataBuf := Buffer(4, 0)

            NumPut("UInt", profileVal, dataBuf, 0)

            DllCall("ntdll\NtUpdateWnfStateData", "Ptr", wnfName, "Ptr", dataBuf, "UInt", 4, "Ptr", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "Int")

            return true

        }

        return false

    }



    EngageNotificationBlock() {

        if (this.NotificationsMutedByFocus)

            return

        this.NotificationsMutedByFocus := true



        ; Save current Windows 11 Do Not Disturb (Quiet Hours) & Registry states

        this.OriginalWnfQuietHoursState := this.QueryWindowsQuietHours()

        try {

            this.OriginalNotificationSoundState := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", "NOC_GLOBAL_SETTING_ALLOW_NOTIFICATION_SOUND")

        } catch {

            this.OriginalNotificationSoundState := 1

        }

        try {

            this.OriginalGlobalToastsState := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", "NOC_GLOBAL_SETTING_TOASTS_ENABLED")

        } catch {

            this.OriginalGlobalToastsState := 1

        }

        try {

            this.OriginalToastEnabledState := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\PushNotifications", "ToastEnabled")

        } catch {

            this.OriginalToastEnabledState := 1

        }



        ; 1) Instantly engage Windows 11 Do Not Disturb (Alarms Only = 2) via WNF -> blocks ALL banners & sounds in 0ms!

        this.SetWindowsQuietHours(2)



        ; 2) Also disable global toasts & notification sounds in Registry + notify Shell

        try RegWrite(0, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", "NOC_GLOBAL_SETTING_ALLOW_NOTIFICATION_SOUND")

        try RegWrite(0, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", "NOC_GLOBAL_SETTING_TOASTS_ENABLED")

        try RegWrite(0, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\PushNotifications", "ToastEnabled")

        try DllCall("user32\SendNotifyMessageW", "Ptr", 0xFFFF, "UInt", 0x001A, "UPtr", 0, "WStr", "Policy")

    }



    RestoreNotificationBlock() {

        if (!this.NotificationsMutedByFocus)

            return

        this.NotificationsMutedByFocus := false



        ; 1) Restore Windows 11 Do Not Disturb (Quiet Hours) immediately via WNF

        this.SetWindowsQuietHours(this.OriginalWnfQuietHoursState)



        ; 2) Restore Registry notification keys + notify Shell

        try RegWrite(this.OriginalNotificationSoundState, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", "NOC_GLOBAL_SETTING_ALLOW_NOTIFICATION_SOUND")

        try RegWrite(this.OriginalGlobalToastsState, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", "NOC_GLOBAL_SETTING_TOASTS_ENABLED")

        try RegWrite(this.OriginalToastEnabledState, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\PushNotifications", "ToastEnabled")

        try DllCall("user32\SendNotifyMessageW", "Ptr", 0xFFFF, "UInt", 0x001A, "UPtr", 0, "WStr", "Policy")

    }



    IsSafeSystemOrGuiWindow(hwnd, gameHwnd := 0) {

        if (!hwnd)

            return true

        try {

            ; Never attack AHK Manager itself or any AHK script GUI (AutoHotkeyGUI)

            if (IsObject(this.MainGui) && hwnd == this.MainGui.Hwnd)

                return true

            if (IsObject(this.SettingsGui) && hwnd == this.SettingsGui.Hwnd)

                return true

            local cls := WinGetClass("ahk_id " hwnd)

            if (cls = "AutoHotkeyGUI" || cls = "AutoHotkey"

             || cls = "Shell_TrayWnd" || cls = "Shell_SecondaryTrayWnd"

             || cls = "Progman" || cls = "WorkerW"

             || cls = "XamlExplorerHostIslandWindow"

             || cls = "MultitaskingViewFrame" || cls = "TaskSwitcherWnd"

             || cls = "NotifyIconOverflowWindow" || cls = "TopLevelWindowForOverflowXamlIsland"

             || cls = "Windows.UI.Core.CoreWindow" || cls = "#32768" || cls = "#32770")

                return true

            local exe := WinGetProcessName("ahk_id " hwnd)

            if (StrCompare(exe, "Taskmgr.exe", false) == 0 || StrCompare(exe, "explorer.exe", false) == 0)

                return true

            ; Never minimize dialogs/sub-windows owned by the protected game/app itself

            if (gameHwnd && WinExist("ahk_id " gameHwnd)) {

                local gamePid := WinGetPID("ahk_id " gameHwnd)

                if (WinGetPID("ahk_id " hwnd) == gamePid)

                    return true

            }

        }

        return false

    }



    WatchFocusMode() {

        if (this.FocusModeApps.Length == 0) {

            if (this.FocusModeEngaged || this.NotificationsMutedByFocus) {

                this.FocusModeEngaged := false

                this.ActiveFocusModeType := ""

                this.RestoreNotificationBlock()

            }

            return

        }



        ; Track intentional user switch input continuously so Alt+Tab / Win / Click NEVER gets yanked back!

        if (GetKeyState("Alt", "P") || GetKeyState("LWin", "P") || GetKeyState("RWin", "P")

         || GetKeyState("Tab", "P") || GetKeyState("LButton", "P") || GetKeyState("RButton", "P")) {

            this.LastUserSwitchTick := A_TickCount

        }



        local activeHwnd := WinExist("A")

        if (!activeHwnd)

            return



        local activeExe := ""

        try activeExe := WinGetProcessName("ahk_id " activeHwnd)



        local matchedRule := ""

        for rule in this.FocusModeApps {

            local rExe := IsObject(rule) ? rule.exe : rule

            if (activeExe != "" && StrCompare(activeExe, rExe, false) == 0) {

                matchedRule := IsObject(rule) ? rule : {exe: rExe, mode: "Both"}

                break

            }

        }



        if (IsObject(matchedRule)) {

            this.LastActiveGameHwnd := activeHwnd

            local mode := matchedRule.mode

            local wantNotif := (mode = "Anti-Notification" || mode = "Both")



            if (!this.FocusModeEngaged || this.ActiveFocusModeType != mode) {

                this.FocusModeEngaged := true

                this.ActiveFocusModeType := mode

                if (wantNotif)

                    this.EngageNotificationBlock()

                else

                    this.RestoreNotificationBlock()

                this.ShowStatus(mode " Active for " activeExe, 2500, "success")

            }



            if (wantNotif)

                this.SuppressToastNotifications()

            return

        }



        if (this.FocusModeEngaged) {

            local mode := this.ActiveFocusModeType

            local wantPopup := (mode = "Anti-Popup" || mode = "Both")

            local wantNotif := (mode = "Anti-Notification" || mode = "Both")



            ; In Anti-Notification ONLY mode: NEVER touch/minimize windows or hijack focus!

            if (!wantPopup) {

                this.FocusModeEngaged := false

                this.ActiveFocusModeType := ""

                this.RestoreNotificationBlock()

                this.ShowStatus("Anti-Notification Paused (Switched window)", 2000, "info")

                return

            }



            ; In Anti-Popup / Both mode: respect intentional Alt+Tab/Win/Click (900ms grace) AND safe system/AHK GUIs!

            local userSwitched := ((A_TickCount - this.LastUserSwitchTick) < 900)

                               || this.IsSafeSystemOrGuiWindow(activeHwnd, this.LastActiveGameHwnd)



            if (!userSwitched && this.LastActiveGameHwnd && WinExist("ahk_id " this.LastActiveGameHwnd)) {

                ; Only push back genuine intrusive background popups (normal visible windows from another app)

                try {

                    local st := WinGetStyle("ahk_id " activeHwnd)

                    local isNormalTop := (st & 0x10000000) && !(st & 0x40000000) ; WS_VISIBLE && !WS_CHILD

                    if (isNormalTop) {

                        WinSetAlwaysOnTop(0, "ahk_id " activeHwnd)

                        WinMinimize("ahk_id " activeHwnd)

                    }

                }

                try WinActivate("ahk_id " this.LastActiveGameHwnd)

                if (wantNotif)

                    this.SuppressToastNotifications()

                return

            }



            ; User intentionally switched away -> pause cleanly and restore notifications

            this.FocusModeEngaged := false

            this.ActiveFocusModeType := ""

            this.RestoreNotificationBlock()

            this.ShowStatus("Protection Paused (Normal window active)", 2200, "info")

        }

    }



    SuppressToastNotifications() {

        local prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)



        ; 1. Classic / Shell toast notification banners ONLY

        for hToast in WinGetList("ahk_class Shell_ToastWindow") {

            try WinHide("ahk_id " hToast)

            try PostMessage(0x0010, 0, 0,, "ahk_id " hToast)

        }



        ; 2. Windows 10/11 UWP Toast Notification popups ONLY (never hide Start Menu, Quick Settings, or Shell_Dialog!)

        for hToast in WinGetList("ahk_class Windows.UI.Core.CoreWindow") {

            try {

                local tTitle := WinGetTitle("ahk_id " hToast)

                if (tTitle = "New notification" || tTitle = "إشعار جديد") {

                    WinHide("ahk_id " hToast)

                }

            }

        }



        DetectHiddenWindows(prevDHW)

    }



    SuspendProcessByPid(pid) {

        hProcess := DllCall("OpenProcess", "UInt", 0x0800, "Int", 0, "UInt", pid, "Ptr")

        if hProcess {

            DllCall("ntdll.dll\NtSuspendProcess", "Ptr", hProcess)

            DllCall("CloseHandle", "Ptr", hProcess)

            return true

        }

        return false

    }



    ResumeProcessByPid(pid) {

        hProcess := DllCall("OpenProcess", "UInt", 0x0800, "Int", 0, "UInt", pid, "Ptr")

        if hProcess {

            DllCall("ntdll.dll\NtResumeProcess", "Ptr", hProcess)

            DllCall("CloseHandle", "Ptr", hProcess)

            return true

        }

        return false

    }



    GetProcessPids(exeName) {

        pids := []

        for hwnd in WinGetList() {

            try {

                pName := WinGetProcessName(hwnd)

                if (StrCompare(pName, exeName, false) == 0) {

                    p := WinGetPID(hwnd)

                    found := false

                    for existingPid in pids {

                        if (existingPid == p) {

                            found := true

                            break

                        }

                    }

                    if (!found)

                        pids.Push(p)

                }

            }

        }

        try {

            singlePid := ProcessExist(exeName)

            if (singlePid) {

                found := false

                for existingPid in pids {

                    if (existingPid == singlePid) {

                        found := true

                        break

                    }

                }

                if (!found)

                    pids.Push(singlePid)

            }

        }

        return pids

    }



    LoadShortcuts() {

        this.CurrentShortcuts := this.DefaultShortcuts.Clone()

        if FileExist(this.ShortcutsFilePath) {

            try {

                raw := FileRead(this.ShortcutsFilePath, "UTF-8")

                for line in StrSplit(raw, "`n", "`r") {

                    line := Trim(line)

                    if (line = "" || SubStr(line, 1, 1) = "#")

                        continue

                    parts := StrSplit(line, "=")

                    if (parts.Length >= 2 && this.CurrentShortcuts.Has(Trim(parts[1]))) {

                        this.CurrentShortcuts[Trim(parts[1])] := Trim(parts[2])

                    }

                }

            }

        }

    }



    SaveShortcuts() {

        try {

            out := ""

            for k, v in this.CurrentShortcuts {

                out .= k "=" v "`n"

            }

            if FileExist(this.ShortcutsFilePath)

                FileDelete(this.ShortcutsFilePath)

            FileAppend(out, this.ShortcutsFilePath, "UTF-8")

        }

    }



    RegisterAllHotkeys() {

        if this.RegisteredGuiHotkeysList.Length > 0 {

            HotIfWinActive("ahk_id " this.MainGui.Hwnd)

            for hk in this.RegisteredGuiHotkeysList {

                try Hotkey(hk, "Off")

            }

            HotIfWinActive()

            this.RegisteredGuiHotkeysList := []

        }



        if this.RegisteredGlobalHotkeysList.Length > 0 {

            HotIf()

            for hk in this.RegisteredGlobalHotkeysList {

                try Hotkey(hk, "Off")

            }

            this.RegisteredGlobalHotkeysList := []

        }



        if this.CurrentShortcuts.Has("ToggleManager") {

            hkGlobal := this.CurrentShortcuts["ToggleManager"]

            if (hkGlobal != "") {

                HotIf()

                try {

                    Hotkey(hkGlobal, (*) => this.ToggleManagerWindow(), "On")

                    this.RegisteredGlobalHotkeysList.Push(hkGlobal)

                }

            }

        }

        ; Lock Mode global hotkey removed



        HotIfWinActive("ahk_id " this.MainGui.Hwnd)

        this.BindGuiHotkey("ReloadSingle", (*) => this.OnReloadSingle())

        this.BindGuiHotkey("ReloadAll", (*) => this.OnReloadAll())

        this.BindGuiHotkey("SuspendSingle", (*) => this.OnSuspendSingle())

        this.BindGuiHotkey("SuspendAll", (*) => this.OnSuspendAll())

        this.BindGuiHotkey("KillSingle", (*) => this.OnKillSingle())

        this.BindGuiHotkey("KillAll", (*) => this.OnKillAll())

        this.BindGuiHotkey("EditScript", (*) => this.EditScript())
        this.BindGuiHotkey("UndoAction", (*) => this.UndoUnified())
        try {
            Hotkey("$!vk5A", (*) => this.UndoUnified(), "On")
            this.RegisteredGuiHotkeysList.Push("$!vk5A")
        }
        try {
            Hotkey("$^vk5A", (*) => this.OnCtrlZHotkey(), "On")
            this.RegisteredGuiHotkeysList.Push("$^vk5A")
        }

        this.BindGuiHotkey("OpenGui", (*) => this.OpenSelectedGui())

        this.BindGuiHotkey("Refresh", (*) => this.RefreshScripts(true))

        this.BindGuiHotkey("FocusSearch", (*) => this.SearchBox.Focus())

        this.BindGuiHotkey("Settings", (*) => this.OpenSettingsWindow())

        this.BindGuiHotkey("Help", (*) => this.OpenShortcutsWindow())

        this.BindGuiHotkey("NewScript", (*) => this.OpenNewScriptEditor())

        this.BindGuiHotkey("ScriptInfo", (*) => this.OpenScriptInfoPopout())

        this.BindGuiHotkey("LaunchScript", (*) => this.LaunchAhkScripts())

        HotIfWinActive()

    }



    BindGuiHotkey(actionKey, callback) {

        if this.CurrentShortcuts.Has(actionKey) {

            hk := this.CurrentShortcuts[actionKey]

            if (hk != "") {

                try {

                    local regHk := RegExMatch(hk, "^[$~*]") ? hk : ("$" hk)

                    Hotkey(regHk, callback, "On")

                    this.RegisteredGuiHotkeysList.Push(regHk)

                }

            }

        }

    }



    ToggleManagerWindow() {

        if (WinActive("ahk_id " this.MainGui.Hwnd) || (this.SettingsGui && WinActive("ahk_id " this.SettingsGui.Hwnd)) || (this.HelpGui && WinActive("ahk_id " this.HelpGui.Hwnd)) || (this.ScriptEditorGui && WinActive("ahk_id " this.ScriptEditorGui.Hwnd)) || (this.MasterAddGui && WinActive("ahk_id " this.MasterAddGui.Hwnd))) {

            this.MainGui.Minimize()

        } else {

            this.ShowGui()

        }

    }



    LoadRules() {

        this.AutoProcessRules := []

        if FileExist(this.RulesFilePath) {

            try {

                raw := FileRead(this.RulesFilePath, "UTF-8")

                for line in StrSplit(raw, "`n", "`r") {

                    line := Trim(line)

                    if (line = "" || SubStr(line, 1, 1) = "#")

                        continue

                    eqPos := InStr(line, "=")

                    if (eqPos > 1) {

                        exePart := Trim(SubStr(line, 1, eqPos - 1))
                        rhs := Trim(SubStr(line, eqPos + 1))
                        scriptsStr := rhs
                        exceptStr := ""
                        exPos := InStr(rhs, "|EXCEPT=", false)
                        if (exPos > 0) {
                            scriptsStr := Trim(SubStr(rhs, 1, exPos - 1))
                            exceptStr := Trim(SubStr(rhs, exPos + 8))
                        }

                        scriptList := []
                        for sName in StrSplit(scriptsStr, ",") {
                            sTrimmed := Trim(sName)
                            if (sTrimmed != "")
                                scriptList.Push(sTrimmed)
                        }

                        exceptList := []
                        if (exceptStr != "") {
                            for eName in StrSplit(exceptStr, ",") {
                                eTrimmed := Trim(eName)
                                if (eTrimmed != "")
                                    exceptList.Push(eTrimmed)
                            }
                        }

                        this.AutoProcessRules.Push({exe: exePart, scripts: scriptList, exceptions: exceptList})

                    }

                }

            }

        }

    }



    SaveRules() {

        try {

            out := ""

            for rule in this.AutoProcessRules {

                sCombined := ""

                for s in rule.scripts {

                    sCombined .= (sCombined = "" ? "" : ",") s

                }

                eCombined := ""
                if (rule.HasProp("exceptions") && IsObject(rule.exceptions)) {
                    for ex in rule.exceptions
                        eCombined .= (eCombined = "" ? "" : ",") ex
                }

                out .= rule.exe "=" sCombined (eCombined != "" ? ("|EXCEPT=" eCombined) : "") "`n"

            }

            if FileExist(this.RulesFilePath)

                FileDelete(this.RulesFilePath)

            FileAppend(out, this.RulesFilePath, "UTF-8")

        }

    }



    ; ==============================================================================

    ; Tray Menu Setup

    ; ==============================================================================

    ApplyBriefcaseTrayIcon() {
        local localIco := A_ScriptDir "\briefcase.ico"
        if FileExist(localIco) {
            try {
                this.TrayIconFilePath := localIco
                TraySetIcon(localIco)
                return
            }
        }

        local tempIco := A_Temp "\AHK_Manager_briefcase.ico"
        if (!FileExist(tempIco) || FileGetSize(tempIco) != 4286) {
            local b64 := "
        (Join
        AAABAAEAICAAAAEAIACoEAAAFgAAACgAAAAgAAAAQAAAAAEAIAAAAAAAABAAAMILAADCCwAAAAAAAAAAAAAAAAAAAAAABQAAABUAAAAZAAAAGQAAABkAAAAZ

        AAAAGQAAABkAAAAZAAAAGQAAABkAAAAZAAAAGQAAABkAAAAZAAAAGQAAABkAAAAZAAAAGQAAABkAAAAZAAAAGQAAABkAAAAZAAAAGQAAABkAAAAZAAAAGQAA

        ABUAAAAFAAAAAAAAACMAAAGWAgQG0QMFCNUDBQjVAwUI1QMFCNUDBQjVAwUI1QMFCNUDBQjVAwUI1QMFCNUDBQjVAwUI1QMFCNUDBQjVAwUI1QMFCNUDBQjV

        AwUI1QMFCNUDBQjVAwUI1QMFCNUDBQjVAwUI1QMFCNUDBQjVAgQG0QAAAZYAAAAjAAAAsxAYKP8jNVj/JDdb/yI0WP8iNFf/IjRX/yI0V/8iNFf/IjRX/yI0

        V/8iNFf/IjRX/yI0V/8iNFf/IjRX/yI0V/8iNFf/IjRX/yI0V/8iNFf/IjRX/yI0V/8iNFf/IjRX/yI0V/8iNFf/IjRX/yI0V/8hMlP/Dxcm/wAAALMDBQn4

        JThd/zBIeP8vR3b/LkZ0/yxDcP8sQ2//LENv/yxDb/8sQ2//LENv/yxDb/8sQ2//LENv/yxDb/8sQ2//LENv/yxDb/8sQ2//LENv/yxDb/8sQ2//LENv/yxD

        b/8sQ2//LENv/yxDb/8sQ2//LENv/y1Ecf8iNFf/AwUI+AUHDP8mO2L/Lkd2/y5Gdf8uRnX/LUVz/yxDb/8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/

        K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Nv/yQ3XP8EBwv/BQcM/yY6Yv8uR3b/LkZ1/y5G

        df8uRnX/LUV0/yxDcP8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8sQ2//K0Nv/ytDb/8sQ2//K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/

        K0Ju/ytCbv8rQ2//JDdc/wQHC/8FBwz/Jjpi/y5Hdv8uRnX/LkZ1/y5Gdf8uRnX/LkV0/yxDcP8rQm7/K0Ju/ytCbv8rQm7/K0Ju/yI0Vv8UHjL/FB4y/yI0

        Vv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytDb/8kN1z/BAcL/wUHDP8mOmL/Lkd2/y5Gdf8uRnX/LkZ1/y5Gdf8uRnX/

        LkZ0/yxDcP8rQm7/K0Ju/ytDb/8hM1X/CRMe/xNDaf8TQ2n/CRMe/yEzVf8rQ2//K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Nv/yQ3

        XP8EBwv/BQcM/yY6Yv8uR3b/LkZ1/y5Gdf8uRnX/LkZ1/y5Gdf8uRnX/LkZ1/yxEcf8rQm7/K0Jv/xMbLv8VSHH/I3i8/yN4vP8VSHH/Exsu/ytCb/8rQm7/

        K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQ2//JDdc/wQHC/8FBwz/Jjpi/y5Hdv8uRnX/LkZ1/y5Gdf8uRnX/LkZ1/y5Gdf8uRnX/LkZ1/y1E

        cv8rQm7/Dxcm/xtglf8fcbL/H3Gy/xtglf8PFyb/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytDb/8kN1z/BAcL/wUHDP8mOmL/

        Lkd2/y5Gdf8uRnX/LkZ1/y5Gdf8uRnX/LkZ1/y5Gdf8uRnT/LENx/yc7Y/8MEh7/CDVZ/w5dnf8OXZ3/CDVZ/wwSHv8nO2P/K0Ft/ytCbv8rQm7/K0Ju/ytC

        bv8rQm7/K0Ju/ytCbv8rQm7/K0Nv/yQ3XP8EBwv/BQcM/yY6Yv8uR3b/LkZ1/y5Gdf8uRnX/LkZ1/y5Gdf8tRXT/LEJv/yU5YP8YJj//CxEd/wIEBv8JHi//

        DzVS/w81Uv8JHi//AgQG/wsRHf8YJj//JThe/ypAa/8rQm7/K0Ju/ytCbv8rQm7/K0Ju/ytCbv8rQ2//JDdc/wQHC/8FBwz/Jjpi/y5Hdv8uRnX/LkZ1/y5G

        df8tRXP/KkFs/yM1WP8UHzT/CQ4X/w0TIP8dK0n/DhQj/xNKav8jgbv/I4G7/xNKav8OFCP/HStJ/w0TIP8JDhf/FR80/yI0V/8pP2n/K0Ju/ytCbv8rQm7/

        K0Ju/ytDb/8kN1z/BAcL/wUHDP8mOmL/Lkd2/y5GdP8tRHL/KT9p/x8wUP8QGSr/CQ0W/xMbLP8kNVj/L0Z2/zNLf/8bKEP/CxId/wwWI/8MFiP/CxId/xso

        Q/8zS3//L0Z2/yIzVf8QGCn/CA0V/xEZKv8fL0//KD1m/ytBbf8rQm7/K0Nv/yQ3XP8EBwv/BQcM/yY6Yf8tRHH/Jztk/xsqRv8NFCH/Cg4X/xgjOf8sQGj/

        OFGE/zlTiP80TYH/Mkp9/zFIev8vRXX/L0V1/y9Fdf8vRXX/MUh6/zJKff8ySn3/M0t//zFIev8nOWH/FR80/wkNFv8NFCH/GypG/yY7Yv8rQW3/JDdc/wQH

        C/8EBgr/Hi1M/xgkPP8LEBv/DBId/x4rRv8xR3P/OVOH/zpUif85U4f/OVOH/zlShv81ToH/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/

        Mkp9/zNLf/8ySn3/Kj9q/xomQf8LEBv/ChAa/xgkPP8dLUv/BAYK/wEBAv8HChL/EBcm/yM0VP80THv/OlSI/zpUiP85U4f/OVOH/zlTh/85U4f/OVOH/zlT

        h/82T4L/Mkt+/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8yS37/M0t+/y1Dcv8fLk3/DhUj/wcKEf8BAQP/AwUI/yQ0Vf83UIL/

        OlSJ/zlTiP85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/83UIP/M0t+/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJK

        ff8ySn3/Mkp+/zNLf/8wR3j/IC5P/wMEB/8GCA7/MEZy/zpUif85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/83UYT/

        M0x//zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zNLf/8qP2r/BQcN/wYIDf8wRXH/OlSI/zlTh/85U4f/OVOH/zlT

        h/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/84UYX/NEyA/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/

        M0t+/yo+aP8FBwz/BggN/zBFcf86VIj/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/84Uob/NE2B/zJK

        ff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8zS37/Kj5o/wUHDP8GCA3/MEVx/zpUiP85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/

        OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85Uob/NU6C/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/Mkp9/zNLfv8qPmj/BQcM/wYI

        Df8wRXH/OlSI/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/OVOH/zlTh/85U4f/Nk+D/zJLfv8ySn3/

        Mkp9/zJKff8ySn3/Mkp9/zJKff8ySn3/M0t+/yo+af8FBwz/AwQH7Cg6X/86VYr/OlSJ/zpUif86VIn/OlSJ/zpUif86VIn/OlSJ/zpUif86VIn/OlSJ/zpU

        if86VIn/OlSJ/zpUif86VIn/OlSJ/zpUif86VIn/OFGG/zRMgP8zS3//M0t//zNLf/8zS3//M0t//zNLf/8zTID/IzRY/wIEBuwAAACCCg4X9RsoQP8eK0b/

        HitG/x4rRv8eK0b/HitG/x4rRv8eK0b/HixH/x4rRv8eLEf/HitG/x4rRv8eK0b/HitG/x4rRv8eK0b/HixH/x4rRv8eLEf/HClE/xonQf8aJ0H/GidB/xon

        Qf8aJ0H/GidB/xgjPP8JDRX1AAAAggAAAAoAAABTAAAAjwAAAJYAAACWAAAAlgAAAJYAAACWAAAAlgAAAJwBAQLqCxAb/wUHDP8AAAC7AAAAlAAAAJYAAACW

        AAAAlAAAALsFBwz/CxAb/wEBAuoAAACcAAAAlgAAAJYAAACWAAAAlgAAAJYAAACWAAAAjwAAAFMAAAAKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

        AAAAAAAAAAAADwIDBcweLUv/DRQh/gAAAFoAAAAAAAAAAAAAAAAAAAAAAAAAWg0UIf4eLUv/AgMFzAAAAA8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPAgMFzB8vTv8NFCL+AAAAjAAAAEoAAABNAAAATQAAAEoAAACMDRQi/h8v

        Tv8CAwXMAAAADwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwBAgPE

        HSxK/xcjO/8LEBv8CxEc+gsRHPoLERz6CxEc+gsQG/wXIzv/HSxK/wECA8QAAAAMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgMGAAAAAIMLER3/Hi5N/yAwUf8gMFH/IDBR/yAwUf8gMFH/IDBR/x4uTf8LER3/AAAAgwIDBgAAAAAA

        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFAAAAIcCAwXOAwUI1QMF

        CNUDBQjVAwUI1QMFCNUDBQjVAgMFzgAAAIcAAAAUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAAABQAAAAZAAAAGQAAABkAAAAZAAAAGQAAABkAAAAUAAAAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

        AAAAAAAAAAAAAAAAAAAAAAAAgAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/g8H//4AB//+AAf//wAP//8AD///gB/8=
        )"
            try {
                local needed := 0
                if DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &needed, "Ptr", 0, "Ptr", 0) && needed > 0 {
                    local buf := Buffer(needed, 0)
                    if DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", buf, "UInt*", &needed, "Ptr", 0, "Ptr", 0) {
                        local f := FileOpen(tempIco, "w")
                        f.RawWrite(buf, needed)
                        f.Close()
                    }
                }
            }
        }

        if FileExist(tempIco) {
            try {
                this.TrayIconFilePath := tempIco
                TraySetIcon(tempIco)
                return
            }
        }

        try TraySetIcon("shell32.dll", 210)
    }

    SetupTray() {
        AHK_EnableDarkMenus()
        this.ApplyBriefcaseTrayIcon()
        this.RebuildTrayMenu()
        OnMessage(0x404, this.OnTrayClick.Bind(this))
    }

    RebuildTrayMenu() {
        AHK_EnableDarkMenus()
        A_IconTip := "AHK Manager"
        A_TrayMenu.Delete()
        this.OpenMonMenu := Menu()
        this.OpenMonMenu.Add("Mouse Cursor Monitor", (*) => this.SetOpenMonitorMode("cursor"))
        this.OpenMonMenu.Add("Screen 1 (Primary)", (*) => this.SetOpenMonitorMode("screen1"))
        this.OpenMonMenu.Add("Screen 2 (Secondary)", (*) => this.SetOpenMonitorMode("screen2"))
        A_TrayMenu.Add("Open Monitor", this.OpenMonMenu)
        this.RefreshOpenMonitorTrayMenu()
        A_TrayMenu.Add()
        A_TrayMenu.Add("Exit", (*) => this.RequestExit())
    }



    FindEditor() {

        this.EditorPath := "notepad.exe"
        if (!this.HasOwnProp("EditMode") || this.EditMode = "")
            this.EditMode := "notepad"

    }



    BuildGui() {

        this.MainGui := Gui("-Resize -MaximizeBox", "AHK Manager")

        

        this.MainGui.BackColor := "141414"

        this.MainGui.MarginX := 8

        this.MainGui.MarginY := 5

        this.MainGui.SetFont("s9", "Segoe UI")

        

        this.MainGui.OnEvent("Close", (*) => this.MainGui.Minimize())

        this.MainGui.OnEvent("Escape", (*) => this.OnMainEscape())

        OnMessage(0x0201, this.OnGlobalLButtonDown.Bind(this))

        this.MainGui.OnEvent("Size", this.OnGuiSize.Bind(this))



        this.HeaderBg := this.MainGui.AddText("x0 y0 w850 h48 Background1f1f1f")

       

        local title := this.MainGui.AddText("x12 y5 w200 h24 c00dd77 BackgroundTrans", "AHK Manager")

        title.SetFont("s12 Bold", "Segoe UI")



        this.ScriptCountLabel := this.MainGui.AddText("x12 y28 w200 h16 c888888 BackgroundTrans", "0 scripts running")

        this.ScriptCountLabel.SetFont("s8 Bold", "Segoe UI")



        this.BtnLockMode := ""

        this.BtnQuickActions := this.MainGui.AddButton("x164 y9 w32 h30 -0x10000", Chr(0xE710))

        this.BtnQuickActions.SetFont("s12", "Segoe MDL2 Assets")

        this.BtnQuickActions.ToolTip := "Quick Actions: Run Script / Add to Master"

        this.BtnQuickActions.OnEvent("Click", (*) => (this.DefocusControl(), this.ShowQuickActionsMenu()))



        this.ShortcutsBtn := this.MainGui.AddButton("x200 y9 w32 h30 -0x10000", Chr(0x2328))

        this.ShortcutsBtn.SetFont("s13", "Segoe UI")

        this.ShortcutsBtn.ToolTip := "Shortcuts Manager (F1)"

        this.ShortcutsBtn.OnEvent("Click", (*) => (this.DefocusControl(), this.OpenShortcutsWindow()))



        this.BtnSettings := this.MainGui.AddButton("x236 y9 w32 h30 -0x10000", Chr(0xE713))

        this.BtnSettings.SetFont("s12", "Segoe MDL2 Assets")

        this.BtnSettings.ToolTip := "Settings & Automation (Ctrl+P)"

        this.BtnSettings.OnEvent("Click", (*) => (this.DefocusControl(), this.OpenSettingsWindow()))



        ; Modern sleek rounded Search Bar (Win11 Fluent Dark, left-aligned typing)
        this.SearchContainer := this.MainGui.AddText("x272 y9 w100 h30 Background383848 Disabled")

        this.SearchInnerBg := this.MainGui.AddText("x273 y10 w98 h28 Background1E1E28 Disabled")

        this.SearchIcon := this.MainGui.AddText("x281 y12 w20 h24 c949CB0 Center +0x200 Background1E1E28", Chr(0xE721))

        this.SearchIcon.SetFont("s10", "Segoe MDL2 Assets")

        this.SearchIcon.OnEvent("Click", (*) => this.SearchBox.Focus())

        this.SearchBox := this.MainGui.AddEdit("x304 y15 w58 h18 Background1E1E28 cF0F4F8 -E0x200 -Border +0x0080", "")

        this.SearchBox.SetFont("s9.5", "Segoe UI")

        this.SearchBox.OnEvent("Change", this.FilterScripts.Bind(this))

        this.SearchBox.OnEvent("Focus", (*) => this.SetSearchFocusState(true))

        this.SearchBox.OnEvent("LoseFocus", (*) => this.SetSearchFocusState(false))

        DllCall("uxtheme\SetWindowTheme", "Ptr", this.SearchBox.Hwnd, "Str", " ", "Str", " ")

        ; Native left-aligned placeholder cue text ("Search...") + rounded pill corners
        DllCall("user32\SendMessageW", "Ptr", this.SearchBox.Hwnd, "UInt", 0x1501, "Ptr", 1, "WStr", "Search...")
        this.ApplySearchPillCorners(100, 30)

        this.SearchBoxOldProc := DllCall("SetWindowLongPtr", "Ptr", this.SearchBox.Hwnd, "Int", -4, "Ptr", CallbackCreate(this.SearchBoxWndProc.Bind(this), "", 4), "Ptr")



        this.RefreshIcon := this.MainGui.AddButton("x385 y9 w32 h30 -0x10000", Chr(0x1F504))

        this.RefreshIcon.SetFont("s14", "Segoe UI")

        this.RefreshIcon.ToolTip := "Refresh (F5)"

        this.RefreshIcon.OnEvent("Click", (*) => (this.DefocusControl(), this.RefreshScripts(true)))



        this.LockBannerBar := ""

        this.DupWarnBar := this.MainGui.AddText("x8 y52 w410 h24 cFFCC33 +0x200 Background33270C Hidden +0x4000", "")
        this.DupWarnBar.SetFont("s9 Bold", "Segoe UI")
        this.DupWarnBar.OnEvent("Click", (*) => this.ShowDuplicateDetails())

        this.ScriptList := this.MainGui.AddListView("x8 y55 w410 h200 +LV0x10000 +0x8 Background0a0a0a c00ee88 Multi NoSort", ["Script", "Version", "Status", "Type", "Date Modified", "Size", "Sort Name", "RAM"])
        this.ScriptList.ModifyCol(7, "Center")

        this.ScriptList.SetFont("s10 Bold", "Segoe UI")

        

        this.ScriptList.OnEvent("DoubleClick", this.OnListDoubleClick.Bind(this))

        this.ScriptList.OnEvent("ItemSelect", (*) => this.UpdateButtonStates())

        this.ScriptList.OnEvent("Click", this.OnListClick.Bind(this))

        ; Right-click context menu removed

        this.ScriptList.OnEvent("ColClick", this.OnScriptListColClick.Bind(this))



        this.ScriptListHeaderHwnd := DllCall("user32\SendMessageW", "Ptr", this.ScriptList.Hwnd, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr")

        this.ListViewOldProc := DllCall("SetWindowLongPtr", "Ptr", this.ScriptList.Hwnd, "Int", -4, "Ptr", CallbackCreate(this.ListViewWndProc.Bind(this), "", 4), "Ptr")



        this.StatusBg := this.MainGui.AddText("x8 y246 w410 h24 Background1a1a1a")

        this.StatusLabel := this.MainGui.AddText("x8 y246 w410 h24 c888888 Center BackgroundTrans +0x200", "Ready")

        this.StatusLabel.SetFont("s10 Bold", "Segoe UI")



        this.GroupAll := this.MainGui.AddGroupBox("x8 y272 w410 h50 c777777", "All Scripts")

        

        this.BtnReloadAll := this.MainGui.AddButton("x18 y290 w130 h25 -0x10000", Chr(0x1F504) " Reload All")

        this.BtnReloadAll.OnEvent("Click", (*) => (this.DefocusControl(), this.OnReloadAll()))

        this.BtnReloadAll.SetFont("s10 Bold")

        

        this.BtnSuspendAll := this.MainGui.AddButton("x153 yp wp hp -0x10000", Chr(0x275A) Chr(0x275A) " Suspend All")

        this.BtnSuspendAll.OnEvent("Click", (*) => (this.DefocusControl(), this.OnSuspendAll()))

        this.BtnSuspendAll.SetFont("s10 Bold")

        

        this.BtnKillAll := this.MainGui.AddButton("x288 yp wp hp -0x10000", Chr(0x2716) " Kill All")

        this.BtnKillAll.OnEvent("Click", (*) => (this.DefocusControl(), this.OnKillAll()))

        this.BtnKillAll.SetFont("s10 Bold")



        this.GroupSingle := this.MainGui.AddGroupBox("x8 y326 w410 h50 c777777", "Selection")

 

        this.BtnReload := this.MainGui.AddButton("x18 y344 w75 h25 -0x10000", Chr(0x1F504) " Reload")

        this.BtnReload.OnEvent("Click", (*) => (this.DefocusControl(), this.OnReloadSingle()))

        this.BtnReload.SetFont("s10 Bold")



        this.BtnSuspend := this.MainGui.AddButton("x+5 yp w75 hp -0x10000", Chr(0x275A) Chr(0x275A) " Suspend")

        this.BtnSuspend.OnEvent("Click", (*) => (this.DefocusControl(), this.OnSuspendSingle()))

        this.BtnSuspend.SetFont("s10 Bold")



        this.BtnEdit := this.MainGui.AddButton("x+5 yp w75 hp -0x10000", Chr(0x270F) " Edit")

        this.BtnEdit.OnEvent("Click", (*) => (this.DefocusControl(), this.EditScript()))

        this.BtnEdit.SetFont("s10 Bold")

        this.BtnInfo := this.MainGui.AddButton("x+5 yp w75 hp -0x10000", Chr(0x2139) " Info")

        this.BtnInfo.ToolTip := "Show Script Info Pop-Out (Ctrl+I)"

        this.BtnInfo.OnEvent("Click", (*) => (this.DefocusControl(), this.OpenScriptInfoPopout()))

        this.BtnInfo.SetFont("s10 Bold")



        this.BtnOpenGui := this.MainGui.AddButton("x+5 yp w85 hp -0x10000", "🖥 Open GUI")

        this.BtnOpenGui.OnEvent("Click", (*) => (this.DefocusControl(), this.OpenSelectedGui()))

        this.BtnOpenGui.SetFont("s10 Bold")



        this.BtnKill := this.MainGui.AddButton("x+5 yp w75 hp -0x10000", Chr(0x2716) " Kill")

        this.BtnKill.OnEvent("Click", (*) => (this.DefocusControl(), this.OnKillSingle()))

        this.BtnKill.SetFont("s10 Bold")



        this.GroupUtils := this.MainGui.AddGroupBox("x8 y380 w410 h46 c777777", "Manager")

        

        this.BtnGuiReload := this.MainGui.AddButton("x18 y398 w130 h24 -0x10000", Chr(0x1F504) " Reload Manager")

        this.BtnGuiReload.OnEvent("Click", (*) => (this.DefocusControl(), this.RequestReloadManager()))

        this.BtnGuiReload.SetFont("s10 Bold")



        this.BtnGuiEdit := this.MainGui.AddButton("x153 yp wp hp -0x10000", Chr(0x270F) " Edit Manager")

        this.BtnGuiEdit.OnEvent("Click", (*) => (this.DefocusControl(), this.EditManagerScript()))

        this.BtnGuiEdit.SetFont("s10 Bold")



        this.BtnQuit := this.MainGui.AddButton("x288 yp wp hp -0x10000", Chr(0x2716) " Exit Manager")

        this.BtnQuit.OnEvent("Click", (*) => this.RequestExit())

        this.BtnQuit.SetFont("s10 Bold")

    }



    DefocusControl() {
        this.SetSearchFocusState(false)

        if this.ScriptList

            this.ScriptList.Focus()

    }

    OnGlobalLButtonDown(wParam, lParam, msg, hwnd) {
        if (!this.SearchFocused || !IsObject(this.MainGui) || !IsObject(this.SearchBox))
            return
        if (hwnd == this.SearchBox.Hwnd)
            return
        if (IsObject(this.SearchIcon) && hwnd == this.SearchIcon.Hwnd)
            return
        if (IsObject(this.SearchContainer) && hwnd == this.SearchContainer.Hwnd)
            return
        if (IsObject(this.SearchInnerBg) && hwnd == this.SearchInnerBg.Hwnd)
            return
        ; Clicked anywhere outside the Search box -> immediately drop focus & turn gray
        local rootHwnd := DllCall("user32\GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
        if (rootHwnd == this.MainGui.Hwnd)
            this.DefocusControl()
    }



    ; ==============================================================================

    ; Unified Settings GUI (Dual Sliders: Opacity & Blurness)

    ; ==============================================================================

    OpenSettingsWindow() {
        if (this.GuardLockMode())
            return

        this.IsSettingsOpen := true

        if (this.SettingsGui && WinExist("ahk_id " this.SettingsGui.Hwnd)) {

            this.SettingsGui.Show()

            this.UpdateAllGlass()

            try WinActivate("ahk_id " this.SettingsGui.Hwnd)

            return

        }



        sGui := Gui("+Owner" this.MainGui.Hwnd " +Resize +MaximizeBox +MinSize840x710", "AHK Manager Settings & Automation")

        this.SettingsGui := sGui

        sGui.BackColor := "141414"

        sGui.SetFont("s9", "Segoe UI")

        sGui.MarginX := 15

        sGui.MarginY := 15

        sGui.OnEvent("Close", (*) => this.CloseSettingsWindow())

        sGui.OnEvent("Escape", (*) => this.CloseSettingsWindow())



        this.Tab1Controls := []

        this.Tab2Controls := []
        this.Tab3Controls := []



        chkStartup := sGui.AddCheckbox("x15 y12 w255 h24 c00dd77 -0x10000", "Run AHK Manager on Startup")

        chkStartup.SetFont("s9 Bold")

        chkStartup.Value := this.ManagerStartup ? 1 : 0

        chkStartup.OnEvent("Click", (ctrl, *) => (this.ManagerStartup := (ctrl.Value = 1), this.SyncManagerStartup(), this.SaveSettings()))



        ; 1. Opacity Slider

        lblOpacity := sGui.AddText("x280 y14 w55 h20 cWhite", "Opacity:")

        lblOpacity.SetFont("s8 Bold")

        sldOpacity := sGui.AddSlider("x335 y11 w195 h24 Range80-255 ToolTip -0x10000", this.GlassOpacity)

        sldOpacity.OnEvent("Change", (ctrl, *) => (

            this.GlassOpacity := ctrl.Value, 

            this.UpdateAllGlass(), 

            this.SaveSettings()

        ))



        ; 2. Blurness Slider

        lblBlur := sGui.AddText("x545 y14 w60 h20 cWhite", "Blurness:")

        lblBlur.SetFont("s8 Bold")

        sldBlur := sGui.AddSlider("x605 y11 w210 h24 Range0-255 ToolTip -0x10000", this.GlassBlur)

        sldBlur.OnEvent("Change", (ctrl, *) => (

            this.GlassBlur := ctrl.Value, 

            this.UpdateAllGlass(), 

            this.SaveSettings()

        ))



        ; Custom Styled Dark Tab Bar (Unified GDI+ Vector </> Code Logo + Text — Zero Overlap)

        this.TabHeader1 := sGui.AddPicture("x15 y45 w230 h32 +0xE Background252525")

        this.TabHeader1.OnEvent("Click", (*) => this.SwitchSettingsTab(1))

        this.TabHeader1Icon := ""



        this.TabHeader2 := sGui.AddText("x250 y45 w290 h32 Center +0x200 Background1a1a1a c888888", "🛡️ App Protection && Focus Mode")

        this.TabHeader2.SetFont("s10 Bold", "Segoe UI")

        this.TabHeader2.OnEvent("Click", (*) => this.SwitchSettingsTab(2))

        this.TabHeader3 := ""



        this.TabIndicator := sGui.AddText("x15 y77 w230 h3 Background00dd77")



        ; TAB 1 CONTROLS

        grp1 := sGui.AddGroupBox("x25 y85 w790 h215 c777777", "1. Startup Scripts && Programs (Launch automatically with Manager)")



        this.LvStartupScripts := sGui.AddListView("x35 y105 w770 h155 Background0d0d0d c00ee88 -Multi +LV0x10000", ["Name", "Start Mode", "Full Path"])

        this.LvStartupScripts.OnEvent("DoubleClick", (*) => this.OnToggleStartupMinimizedClick())



        this.LvStartupScripts.ModifyCol(1, 185)

        this.LvStartupScripts.ModifyCol(2, 95)



        this.LvStartupScripts.ModifyCol(3, 475)



        for path in this.StartupScripts {



            SplitPath(path, &fName)



            this.LvStartupScripts.Add(, fName, this.IsStartupItemMinimized(path) ? "Minimized" : "Normal", path)



        }



        btnAddStartup := sGui.AddButton("x35 y265 w115 h26 -0x10000", "➕ Add Script")

        btnAddStartup.SetFont("s8 Bold")

        btnAddStartup.OnEvent("Click", (*) => this.OpenAddStartupWindow())



        btnAddStartupExe := sGui.AddButton("x158 y265 w125 h26 -0x10000", "➕ Add App (.exe)")

        btnAddStartupExe.SetFont("s8 Bold")

        btnAddStartupExe.OnEvent("Click", (*) => this.OnBrowseStartupExeClick())



        btnAddRunningApps := sGui.AddButton("x291 y265 w128 h26 -0x10000", "📋 Running Apps")

        btnAddRunningApps.SetFont("s8 Bold")

        btnAddRunningApps.OnEvent("Click", (*) => this.OpenPickRunningAppsForStartup())



        btnRemStartup := sGui.AddButton("x427 y265 w130 h26 -0x10000", "➖ Remove Selected")

        btnRemStartup.SetFont("s8 Bold")

        btnRemStartup.OnEvent("Click", (*) => this.OnRemoveStartupScriptClick())



        ; Toggle Minimized & Test Run buttons removed



        grp2 := sGui.AddGroupBox("x25 y310 w790 h165 c777777", "2. App-Linked Scripts (Launch when App opens, Close when App exits)")

        this.LvAppLinked := sGui.AddListView("x35 y332 w770 h105 Background0d0d0d c00ee88 -Multi +LV0x10000", ["Target App (.exe)", "Script Path"])

        this.LvAppLinked.ModifyCol(1, 200)

        this.LvAppLinked.ModifyCol(2, 550)

        for rule in this.AppLinkedRules {

            this.LvAppLinked.Add(, rule.exe, rule.script)

        }

        btnAddAppRule := sGui.AddButton("x35 y442 w120 h26 -0x10000", "➕ Add App Link")

        btnAddAppRule.SetFont("s8 Bold")

        btnAddAppRule.OnEvent("Click", (*) => this.OpenAddAppLinkedWindow())



        btnRemAppRule := sGui.AddButton("x165 y442 w130 h26 -0x10000", "➖ Remove Selected")

        btnRemAppRule.SetFont("s8 Bold")

        btnRemAppRule.OnEvent("Click", (*) => this.OnRemoveAppLinkedRuleClick())



        grp3 := sGui.AddGroupBox("x25 y485 w790 h165 c777777", "3. Auto-Pause Rules (Pause Scripts when App/Game Launches)")

        this.LvAutoPause := sGui.AddListView("x35 y507 w770 h105 Background0d0d0d c00ee88 -Multi +LV0x10000", ["Target App (.exe)", "Scripts to Auto-Pause", "Master Exceptions (Keep Running)"])

        this.LvAutoPause.ModifyCol(1, 185)

        this.LvAutoPause.ModifyCol(2, 270)

        this.LvAutoPause.ModifyCol(3, 295)

        this.LvAutoPause.OnEvent("DoubleClick", (*) => this.OnEditAutoPauseRuleClick())

        this.PopulateAutoPauseListView()

        btnAddAutoPause := sGui.AddButton("x35 y617 w135 h26 -0x10000", "➕ Add Rule")

        btnAddAutoPause.SetFont("s8 Bold")

        btnAddAutoPause.OnEvent("Click", (*) => this.OpenAddAutoPauseWindow())

        btnEditAutoPause := sGui.AddButton("x176 y617 w96 h26 -0x10000", "✏️ Edit")

        btnEditAutoPause.SetFont("s8 Bold")

        btnEditAutoPause.OnEvent("Click", (*) => this.OnEditAutoPauseRuleClick())

        btnRemAutoPause := sGui.AddButton("x278 y617 w110 h26 -0x10000", "➖ Remove")

        btnRemAutoPause.SetFont("s8 Bold")

        btnRemAutoPause.OnEvent("Click", (*) => this.OnRemoveAutoPauseRuleClick())

        this.ChkAutoPauseFocusOnly := sGui.AddCheckbox("x398 y621 w408 h20 c00ee88 Background181818" (this.AutoPauseFocusOnly ? " Checked" : ""), "Only when focused (Resume on Alt+Tab, Suspend on return)")
        this.ChkAutoPauseFocusOnly.SetFont("s8 Bold", "Segoe UI")
        try DllCall("uxtheme\SetWindowTheme", "Ptr", this.ChkAutoPauseFocusOnly.Hwnd, "Str", "", "Str", "")
        this.ChkAutoPauseFocusOnly.OnEvent("Click", (ctrl, *) => this.OnToggleAutoPauseFocusOnly(ctrl.Value == 1))



        this.Tab1Controls := [grp1, this.LvStartupScripts, btnAddStartup, btnAddStartupExe, btnAddRunningApps, btnRemStartup

                            , grp2, this.LvAppLinked, btnAddAppRule, btnRemAppRule

                            , grp3, this.LvAutoPause, btnAddAutoPause, btnEditAutoPause, btnRemAutoPause, this.ChkAutoPauseFocusOnly]



        ; TAB 2 CONTROLS

        grp4 := sGui.AddGroupBox("x25 y85 w790 h175 c777777", "1. App Blocker Rules (Freeze or Close Apps when another App Opens)")
        this.LvAppConflict := sGui.AddListView("x35 y105 w770 h115 Background0d0d0d c00ee88 -Multi +LV0x10000", ["When App Opens (Trigger)", "Action", "Target Apps"])
        this.LvAppConflict.ModifyCol(1, 180)
        this.LvAppConflict.ModifyCol(2, 130)
        this.LvAppConflict.ModifyCol(3, 440)
        for rule in this.AppConflictRules {
            tCombined := ""
            for t in rule.targets
                tCombined .= (tCombined = "" ? "" : ", ") t
            actDisp := (rule.action = "Suspend") ? "Suspend" : (rule.action = "CloseOnly" ? "Close Only" : "Close & Reopen")
            this.LvAppConflict.Add(, rule.trigger, actDisp, tCombined)
        }
        btnAddConflict := sGui.AddButton("x35 y226 w150 h26 -0x10000", "➕ Add App Blocker")
        btnAddConflict.SetFont("s8 Bold")
        btnAddConflict.OnEvent("Click", (*) => this.OpenAddAppConflictWindow())
        btnRemConflict := sGui.AddButton("x195 y226 w130 h26 -0x10000", "➖ Remove Selected")
        btnRemConflict.SetFont("s8 Bold")
        btnRemConflict.OnEvent("Click", (*) => this.OnRemoveAppConflictRuleClick())

        grp5 := sGui.AddGroupBox("x25 y268 w790 h182 c777777", "2. App Protection: Anti-Notification && Anti-Popup (Focus Mode)")
        lblFocusDesc := sGui.AddText("x35 y286 w770 h22 c999999", "Per-app mode: Anti-Notification, Anti-Popup, or Both. Double-click any row to switch mode.")
        lblFocusDesc.SetFont("s8.5 Norm", "Segoe UI")
        this.LvFocusMode := sGui.AddListView("x35 y310 w770 h102 Background0d0d0d c00ee88 -Multi +LV0x10000", ["Protected App / Game (.exe)", "Protection Mode", "Behavior"])
        this.LvFocusMode.ModifyCol(1, 240)
        this.LvFocusMode.ModifyCol(2, 165)
        this.LvFocusMode.ModifyCol(3, 345)
        for rule in this.FocusModeApps {
            local rExe := IsObject(rule) ? rule.exe : rule
            local rMode := IsObject(rule) ? rule.mode : "Both"
            this.LvFocusMode.Add(, rExe, rMode, this.GetFocusModeLabel(rMode))
        }
        this.LvFocusMode.OnEvent("DoubleClick", (*) => this.OnCycleFocusModeClick())
        btnAddFocusApp := sGui.AddButton("x35 y418 w160 h26 -0x10000", "➕ Add Protected App")
        btnAddFocusApp.SetFont("s8 Bold")
        btnAddFocusApp.OnEvent("Click", (*) => this.OpenAddFocusModeWindow())
        btnCycleFocusMode := sGui.AddButton("x205 y418 w145 h26 -0x10000", "🔄 Change Mode")
        btnCycleFocusMode.SetFont("s8 Bold")
        btnCycleFocusMode.OnEvent("Click", (*) => this.OnCycleFocusModeClick())
        btnRemFocusApp := sGui.AddButton("x360 y418 w130 h26 -0x10000", "➖ Remove Selected")
        btnRemFocusApp.SetFont("s8 Bold")
        btnRemFocusApp.OnEvent("Click", (*) => this.OnRemoveFocusModeClick())

        grp6 := sGui.AddGroupBox("x25 y458 w790 h194 c777777", "3. Strict Focus Lock (Cold-Turkey App && Website Blocker — Unkillable Until Timer Ends)")
        this.LvStrictBlock := sGui.AddListView("x35 y478 w770 h110 Background0d0d0d c00ee88 -Multi +LV0x10000", ["Type", "Blocked App (.exe) or Website", "Status"])
        this.LvStrictBlock.ModifyCol(1, 100)
        this.LvStrictBlock.ModifyCol(2, 420)
        this.LvStrictBlock.ModifyCol(3, 230)
        this.PopulateStrictBlockLV()

        btnStrictAddApp := sGui.AddButton("x35 y594 w125 h26 -0x10000", "➕ Add App (.exe)")
        btnStrictAddApp.SetFont("s8 Bold")
        btnStrictAddApp.OnEvent("Click", (*) => this.OnStrictAddApp())
        btnStrictAddWeb := sGui.AddButton("x166 y594 w125 h26 -0x10000", "🌐 Add Website")
        btnStrictAddWeb.SetFont("s8 Bold")
        btnStrictAddWeb.OnEvent("Click", (*) => this.OnStrictAddWebsite())
        this.BtnStrictRem := sGui.AddButton("x297 y594 w96 h26 -0x10000", "➖ Remove")
        this.BtnStrictRem.SetFont("s8 Bold")
        this.BtnStrictRem.OnEvent("Click", (*) => this.OnStrictRemoveSelected())
        this.DdlStrictDur := sGui.AddDropDownList("x400 y595 w95 Background1a1a22 cFFFFFF Choose2", ["15 min", "30 min", "45 min", "60 min", "90 min", "120 min"])
        try DllCall("uxtheme\SetWindowTheme", "Ptr", this.DdlStrictDur.Hwnd, "WStr", "DarkMode_CFD", "Ptr", 0)
        this.BtnStrictStart := sGui.AddButton("x502 y594 w158 h26 -0x10000", "🔒 Start Strict Lock")
        this.BtnStrictStart.SetFont("s8 Bold")
        this.BtnStrictStart.OnEvent("Click", (*) => this.OnStartStrictLock())
        this.LblStrictStatus := sGui.AddText("x35 y626 w770 h20 c00dd77 BackgroundTrans", "")
        this.LblStrictStatus.SetFont("s8.5 Bold", "Segoe UI")
        this.UpdateStrictFocusUI()



        this.Tab2Controls := [grp4, this.LvAppConflict, btnAddConflict, btnRemConflict
                            , grp5, lblFocusDesc, this.LvFocusMode, btnAddFocusApp, btnCycleFocusMode, btnRemFocusApp
                            , grp6, this.LvStrictBlock, btnStrictAddApp, btnStrictAddWeb, this.BtnStrictRem, this.DdlStrictDur, this.BtnStrictStart, this.LblStrictStatus]

        this._sGrp4 := grp4, this._sGrp5 := grp5, this._sGrp6 := grp6, this._sLblFocusDesc := lblFocusDesc
        this._sTab2Row4 := [btnAddConflict, btnRemConflict]
        this._sTab2Row5 := [btnAddFocusApp, btnCycleFocusMode, btnRemFocusApp]
        this._sTab2Row6 := [btnStrictAddApp, btnStrictAddWeb, this.BtnStrictRem, this.DdlStrictDur, this.BtnStrictStart]

        btnClose := sGui.AddButton("x725 y665 w100 h30 Default -0x10000", "Close")

        btnClose.SetFont("s9 Bold")

        btnClose.OnEvent("Click", (*) => this.CloseSettingsWindow())

        this.Tab3Controls := []
        this.Tab3Layout := ""

        ; Responsive Fullscreen / Maximize Layout for Settings & Automation
        local sGrp1 := grp1, sGrp2 := grp2, sGrp3 := grp3, sBtnClose := btnClose
        local sRow1Btns := [btnAddStartup, btnAddStartupExe, btnAddRunningApps, btnRemStartup]
        local sRow2Btns := [btnAddAppRule, btnRemAppRule]
        local sRow3Btns := [btnAddAutoPause, btnEditAutoPause, btnRemAutoPause, this.ChkAutoPauseFocusOnly]
        sGui.OnEvent("Size", (gObj, minMax, w, h) => (
            minMax = -1 ? 0 : this._ResizeSettingsLayout(w, h, sGrp1, sGrp2, sGrp3, sRow1Btns, sRow2Btns, sRow3Btns, sBtnClose)
        ))



        this.SwitchSettingsTab(1)

        local sx := "", sy := ""
        try {
            if (IsObject(this.MainGui) && WinExist("ahk_id " this.MainGui.Hwnd)) {
                WinGetPos(&mx, &my, &mw, &mh, "ahk_id " this.MainGui.Hwnd)
                sx := mx + ((mw - 840) // 2)
                sy := my + ((mh - 710) // 2)
            }
        }
        if (sx != "" && sy != "")
            sGui.Show("x" sx " y" sy " w840 h710")
        else
            sGui.Show("w840 h710 Center")

        this.UpdateAllGlass()

    }



    CloseSettingsWindow() {

        this.IsSettingsOpen := false

        if this.SettingsGui

            this.SettingsGui.Hide()

    }



    _ResizeSettingsLayout(w, h, grp1, grp2, grp3, row1Btns, row2Btns, row3Btns, btnClose) {
        if (w < 400 || h < 400)
            return
        local marginX := 25
        local grpW := Max(760, w - marginX * 2)
        local lvW  := grpW - 20
        local topY := 85
        local footerH := 56
        if (IsObject(this.Tab3Layout)) {
            t3 := this.Tab3Layout
            t3.grpPop.Move(marginX, topY, grpW, 165)
            rightEdge := marginX + grpW - 14
            t3.btnBrw.Move(rightEdge - 104, topY + 23, 104, 26)
            t3.btnRun.Move(rightEdge - 226, topY + 23, 116, 26)
            t3.edApps.Move(198, topY + 24, Max(220, rightEdge - 234 - 198), 24)
            if (t3.HasOwnProp("btnTrigger") && IsObject(t3.btnTrigger))
                t3.btnTrigger.Move(rightEdge - 130, topY + 92, 130, 25)
            if (t3.HasOwnProp("chkOnlyGame") && IsObject(t3.chkOnlyGame))
                t3.chkOnlyGame.Move(326, topY + 95, Max(300, rightEdge - 138 - 326), 20)
            t3.lblHint.Move(242, topY + 125, Max(300, rightEdge - 242), 24)
            lockY := topY + 177
            lockH := Max(340, h - lockY - footerH - 8)
            t3.grpLock.Move(marginX, lockY, grpW, lockH)
            t3.btnLockPass.Move(marginX + grpW - 166, lockY + 22, 152, 28)
            t3.btnLockToggle.Move(marginX + grpW - 324, lockY + 22, 150, 28)
            lvLockH := Max(145, lockH - 152)
            t3.lvLock.Move(marginX + 13, lockY + 60, grpW - 26, lvLockH)
            try t3.lvLock.ModifyCol(1, Max(360, grpW - 270))
            btnY := lockY + lockH - 82
            bx := marginX + 13
            for b in t3.lockBtns {
                b.GetPos(, , &bw, &bh)
                b.Move(bx, btnY)
                bx += bw + 6
            }
            if (t3.HasOwnProp("chkSnap") && IsObject(t3.chkSnap))
                t3.chkSnap.Move(marginX + 13, lockY + lockH - 48, 276, 18)
            if (t3.HasOwnProp("chkBlockInst") && IsObject(t3.chkBlockInst))
                t3.chkBlockInst.Move(marginX + 295, lockY + lockH - 48, Max(280, grpW - 462), 18)
            if (t3.HasOwnProp("btnSnapDir") && IsObject(t3.btnSnapDir))
                t3.btnSnapDir.Move(marginX + grpW - 158, lockY + lockH - 51, 144, 22)
            if (t3.HasOwnProp("chkShut") && IsObject(t3.chkShut))
                t3.chkShut.Move(marginX + 13, lockY + lockH - 25, 300, 20)
            if (t3.HasOwnProp("ddlTries") && IsObject(t3.ddlTries))
                t3.ddlTries.Move(marginX + 318, lockY + lockH - 27, 62)
        }
        local availH := Max(560, h - topY - footerH)
        local gap := 10
        local h1 := Max(195, Round((availH - gap * 2) * 0.38))
        local h2 := Max(155, Round((availH - gap * 2) * 0.31))
        local h3 := Max(155, availH - h1 - h2 - gap * 2)

        local y1 := topY
        grp1.Move(marginX, y1, grpW, h1)
        this.LvStartupScripts.Move(marginX + 10, y1 + 20, lvW, Max(80, h1 - 60))
        this.LvStartupScripts.ModifyCol(3, Max(300, lvW - 295))
        for b in row1Btns {
            b.GetPos(&bx)
            b.Move(bx, y1 + h1 - 35)
        }

        local y2 := y1 + h1 + gap
        grp2.Move(marginX, y2, grpW, h2)
        this.LvAppLinked.Move(marginX + 10, y2 + 22, lvW, Max(70, h2 - 60))
        this.LvAppLinked.ModifyCol(2, Max(300, lvW - 215))
        for b in row2Btns {
            b.GetPos(&bx)
            b.Move(bx, y2 + h2 - 33)
        }

        local y3 := y2 + h2 + gap
        grp3.Move(marginX, y3, grpW, h3)
        this.LvAutoPause.Move(marginX + 10, y3 + 22, lvW, Max(70, h3 - 60))
        this.LvAutoPause.ModifyCol(2, Max(220, Round((lvW - 200) * 0.48)))
        this.LvAutoPause.ModifyCol(3, Max(220, Round((lvW - 200) * 0.50)))
        for idx, b in row3Btns {
            b.GetPos(&bx)
            b.Move(bx, y3 + h3 - (idx = 4 ? 29 : 33))
        }

        if (this.HasProp("_sGrp4") && this._sGrp4) {
            local th1 := Max(165, Round((availH - gap * 2) * 0.31))
            local th2 := Max(175, Round((availH - gap * 2) * 0.33))
            local th3 := Max(185, availH - th1 - th2 - gap * 2)

            local ty1 := topY
            this._sGrp4.Move(marginX, ty1, grpW, th1)
            this.LvAppConflict.Move(marginX + 10, ty1 + 20, lvW, Max(75, th1 - 58))
            this.LvAppConflict.ModifyCol(3, Max(280, lvW - 325))
            for b in this._sTab2Row4 {
                b.GetPos(&bx)
                b.Move(bx, ty1 + th1 - 33)
            }

            local ty2 := ty1 + th1 + gap
            this._sGrp5.Move(marginX, ty2, grpW, th2)
            this._sLblFocusDesc.Move(marginX + 10, ty2 + 18, lvW, 20)
            this.LvFocusMode.Move(marginX + 10, ty2 + 40, lvW, Max(70, th2 - 78))
            this.LvFocusMode.ModifyCol(3, Max(240, lvW - 420))
            for b in this._sTab2Row5 {
                b.GetPos(&bx)
                b.Move(bx, ty2 + th2 - 33)
            }

            local ty3 := ty2 + th2 + gap
            this._sGrp6.Move(marginX, ty3, grpW, th3)
            this.LvStrictBlock.Move(marginX + 10, ty3 + 20, lvW, Max(75, th3 - 82))
            this.LvStrictBlock.ModifyCol(2, Max(260, lvW - 345))
            for b in this._sTab2Row6 {
                b.GetPos(&bx)
                b.Move(bx, ty3 + th3 - 56)
            }
            this.LblStrictStatus.Move(marginX + 10, ty3 + th3 - 24, lvW, 20)
        }

        btnClose.Move(w - 115, h - 45)
        this.UpdateAllGlass()
    }

    ; ==========================================================================
    ; STRICT FOCUS LOCK ENGINE (COLD-TURKEY APP & WEBSITE BLOCKER + TASKMGR LOCK)
    ; ==========================================================================
    InitStrictFocusFromIni() {
        this.StrictBlockItems := []
        try {
            local raw := IniRead(this.SettingsFilePath, "StrictFocusLock", "Targets", "")
            if (raw != "") {
                Loop Parse, raw, "|" {
                    local part := Trim(A_LoopField)
                    if (!InStr(part, "::"))
                        continue
                    local sp := StrSplit(part, "::", , 2)
                    if (sp.Length = 2 && Trim(sp[2]) != "")
                        this.StrictBlockItems.Push({type: sp[1], target: StrLower(Trim(sp[2]))})
                }
            }
            local endEp := Integer(IniRead(this.SettingsFilePath, "StrictFocusLock", "EndEpoch", "0"))
            local nowEp := DateDiff(A_NowUTC, "19700101000000", "Seconds")
            if (endEp > nowEp) {
                this.StrictEndEpoch := endEp
                this.StrictLockActive := true
                this.ApplyStrictHostsBlock(true)
                this.ApplyTaskMgrLock(true)
                SetTimer(() => this.StrictFocusTick(), 1000)
            } else if (endEp > 0) {
                ; Timer expired while PC was off -> auto-clean hosts & restore Task Manager!
                this.EndStrictFocusLock(true)
            }
        }
    }

    SaveStrictFocusToIni() {
        local joined := ""
        for it in this.StrictBlockItems
            joined .= (joined = "" ? "" : "|") it.type "::" it.target
        try IniWrite(joined, this.SettingsFilePath, "StrictFocusLock", "Targets")
        try IniWrite(this.StrictEndEpoch, this.SettingsFilePath, "StrictFocusLock", "EndEpoch")
    }

    PopulateStrictBlockLV() {
        if (!IsObject(this.LvStrictBlock))
            return
        this.LvStrictBlock.Delete()
        local stTxt := this.StrictLockActive ? "🔒 BLOCKED NOW" : "Ready"
        for it in this.StrictBlockItems
            this.LvStrictBlock.Add(, it.type, it.target, stTxt)
    }

    UpdateStrictFocusUI() {
        if (!IsObject(this.LblStrictStatus))
            return
        if (this.StrictLockActive) {
            local rem := Max(0, this.StrictEndEpoch - DateDiff(A_NowUTC, "19700101000000", "Seconds"))
            local mm := Floor(rem / 60), ss := Mod(rem, 60)
            this.LblStrictStatus.Opt("cFF6B6B")
            this.LblStrictStatus.Value := Format("🔒 STRICT LOCK ACTIVE — {:02d}:{:02d} remaining (Task Manager, blocked apps & websites locked)", mm, ss)
            try this.BtnStrictStart.Enabled := false
            try this.BtnStrictRem.Enabled := false
            try this.DdlStrictDur.Enabled := false
        } else {
            this.LblStrictStatus.Opt("c00dd77")
            this.LblStrictStatus.Value := "READY — Add apps or websites above, choose duration, and press Start Strict Lock."
            try this.BtnStrictStart.Enabled := true
            try this.BtnStrictRem.Enabled := true
            try this.DdlStrictDur.Enabled := true
        }
    }

    OnStrictAddApp() {
        local picked := FileSelect(3, , "Select Application (.exe) to Block", "Executables (*.exe)")
        if (picked = "")
            return
        SplitPath(picked, &fName)
        local low := StrLower(Trim(fName))
        for it in this.StrictBlockItems {
            if (it.type = "App" && it.target = low)
                return
        }
        this.StrictBlockItems.Push({type: "App", target: low})
        this.SaveStrictFocusToIni()
        this.PopulateStrictBlockLV()
        if (this.StrictLockActive)
            this.StrictFocusTick()
    }

    OnStrictAddWebsite() {
        local ib := InputBox("Enter website domain to block during Strict Focus Lock (e.g. youtube.com, facebook.com, x.com):", "Add Blocked Website", "w380 h130")
        if (ib.Result != "OK")
            return
        local dom := StrLower(Trim(ib.Value))
        dom := RegExReplace(dom, "^https?://")
        dom := RegExReplace(dom, "^www\.")
        dom := RegExReplace(dom, "/.*$")
        if (dom = "" || !InStr(dom, "."))
            return
        for it in this.StrictBlockItems {
            if (it.type = "Website" && it.target = dom)
                return
        }
        this.StrictBlockItems.Push({type: "Website", target: dom})
        this.SaveStrictFocusToIni()
        this.PopulateStrictBlockLV()
        if (this.StrictLockActive)
            this.ApplyStrictHostsBlock(true)
    }

    OnStrictRemoveSelected() {
        if (this.StrictLockActive) {
            this.ShowStatus("Cannot remove blocked items while Strict Focus Lock is active!", 3000, "kill")
            return
        }
        local row := this.LvStrictBlock.GetNext(0, "Focused")
        if (!row || row > this.StrictBlockItems.Length)
            return
        this.StrictBlockItems.RemoveAt(row)
        this.SaveStrictFocusToIni()
        this.PopulateStrictBlockLV()
    }

    OnStartStrictLock() {
        if (this.StrictLockActive)
            return
        if (this.StrictBlockItems.Length = 0) {
            this.ShowStatus("Add at least one App or Website first before starting Strict Lock.", 3000, "warning")
            return
        }
        local durTxt := this.DdlStrictDur.Text
        local mins := Integer(RegExReplace(durTxt, "\D"))
        if (mins < 1)
            mins := 30
        local ans := MsgBox("Start Strict Focus Lock for " mins " minutes?`n`n• Task Manager will be disabled until the timer ends.`n• All listed apps & websites will be strictly blocked.`n• You CANNOT stop it early.", "Confirm Strict Focus Lock", "YesNo Icon! 4096")
        if (ans != "Yes")
            return
        this.StrictEndEpoch := DateDiff(A_NowUTC, "19700101000000", "Seconds") + (mins * 60)
        this.StrictLockActive := true
        this.SaveStrictFocusToIni()
        this.ApplyStrictHostsBlock(true)
        this.ApplyTaskMgrLock(true)
        this.PopulateStrictBlockLV()
        this.UpdateStrictFocusUI()
        SetTimer(() => this.StrictFocusTick(), 1000)
        this.StrictFocusTick()
    }

    ApplyStrictHostsBlock(enable) {
        local hostsPath := A_WinDir "\System32\drivers\etc\hosts"
        try {
            local content := FileExist(hostsPath) ? FileRead(hostsPath, "UTF-8") : ""
            ; Remove any previous AHKMGR_STRICT block cleanly
            content := RegExReplace(content, "s)\r?\n?# AHKMGR_STRICT_START.*?# AHKMGR_STRICT_END\r?\n?", "`r`n")
            if (enable) {
                local blk := "`r`n# AHKMGR_STRICT_START`r`n"
                local webCount := 0
                for it in this.StrictBlockItems {
                    if (it.type = "Website") {
                        blk .= "127.0.0.1 " it.target "`r`n"
                        blk .= "127.0.0.1 www." it.target "`r`n"
                        webCount += 1
                    }
                }
                blk .= "# AHKMGR_STRICT_END`r`n"
                if (webCount > 0)
                    content := RTrim(content, "`r`n") blk
            }
            local f := FileOpen(hostsPath, "w", "UTF-8-RAW")
            if (f) {
                f.Write(content)
                f.Close()
            }
            try RunWait("ipconfig /flushdns", , "Hide")
        }
    }

    StrictFocusTick() {
        if (!this.StrictLockActive)
            return
        local nowEp := DateDiff(A_NowUTC, "19700101000000", "Seconds")
        if (nowEp >= this.StrictEndEpoch) {
            this.EndStrictFocusLock(false)
            return
        }
        ; Enforce TaskMgr lock + kill blocked apps
        this.BlockLockBypassTools()
        for it in this.StrictBlockItems {
            if (it.type = "App" && ProcessExist(it.target))
                try ProcessClose(it.target)
        }
        this.UpdateStrictFocusUI()
    }

    EndStrictFocusLock(silent := false) {
        this.StrictLockActive := false
        this.StrictEndEpoch := 0
        this.SaveStrictFocusToIni()
        this.ApplyStrictHostsBlock(false)
        if (!this.LockModeActive)
            this.ApplyTaskMgrLock(false)
        this.PopulateStrictBlockLV()
        this.UpdateStrictFocusUI()
        if (!silent)
            try TrayTip("Strict Focus Lock finished! Task Manager, apps & websites are unlocked.", "AHK Manager", "Iconi")
    }

    SwitchSettingsTab(tabNum) {
        if (IsObject(this.TabHeader1))
            this.RenderScriptsAutomationTab(this.TabHeader1, tabNum == 1)
        if (IsObject(this.TabHeader2))
            this.TabHeader2.Opt(tabNum == 2 ? "Background252525 cWhite" : "Background1a1a1a c888888")

        if (tabNum == 1)
            this.TabIndicator.Move(15, 77, 230, 3)
        else
            this.TabIndicator.Move(250, 77, 290, 3)

        for ctrl in this.Tab1Controls
            ctrl.Visible := (tabNum == 1)
        for ctrl in this.Tab2Controls
            ctrl.Visible := (tabNum == 2)
    }
































    EnsureGdiPlus() {
        if (this.GdipToken)
            return true
        if (!DllCall("kernel32\GetModuleHandleW", "WStr", "gdiplus", "Ptr"))
            DllCall("kernel32\LoadLibraryW", "WStr", "gdiplus", "Ptr")
        local si := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        NumPut("UInt", 1, si, 0)
        local tok := 0
        if (DllCall("gdiplus\GdiplusStartup", "Ptr*", &tok, "Ptr", si, "Ptr", 0) = 0) {
            this.GdipToken := tok
            return true
        }
        return false
    }

    RenderScriptsAutomationTab(picCtrl, isActive := true) {
        if (!IsObject(picCtrl) || !this.EnsureGdiPlus())
            return
        local scale := A_ScreenDPI / 96.0
        local w := Round(230 * scale)
        local h := Round(32 * scale)
        local ss := 2
        local sw := w * ss
        local sh := h * ss
        local u := scale * ss

        local bgArgb     := isActive ? 0xFF252525 : 0xFF1A1A1A
        local badgeFill  := isActive ? 0xFF0E2B20 : 0xFF202026
        local badgeEdge  := isActive ? 0xFF00DD77 : 0xFF565662
        local brkColor   := isActive ? 0xFF00FF99 : 0xFF8C8C96
        local slashColor := isActive ? 0xFFFFFFFF : 0xFF787884
        local textColor  := isActive ? 0xFFFFFFFF : 0xFF888888

        local pHiBmp := 0, pHiG := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", sw, "Int", sh, "Int", 0, "Int", 0xE200B, "Ptr", 0, "Ptr*", &pHiBmp)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pHiBmp, "Ptr*", &pHiG)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pHiG, "Int", 4)      ; AntiAlias
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", pHiG, "Int", 2)    ; HighQuality
        DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", pHiG, "Int", 4)  ; TextRenderingHintAntiAlias
        DllCall("gdiplus\GdipSetTextContrast", "Ptr", pHiG, "UInt", 1)
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", pHiG, "UInt", bgArgb)

        ; Sleek rounded </> Code Badge positioned cleanly to the left of the title
        local bx := 31.0 * u, by := 6.0 * u, bw := 21.0 * u, bh := 20.0 * u, d := 8.5 * u
        local pPath := 0
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &pPath)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", bx, "Float", by, "Float", d, "Float", d, "Float", 180.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", bx + bw - d, "Float", by, "Float", d, "Float", d, "Float", 270.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", bx + bw - d, "Float", by + bh - d, "Float", d, "Float", d, "Float", 0.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", bx, "Float", by + bh - d, "Float", d, "Float", d, "Float", 90.0, "Float", 90.0)
        DllCall("gdiplus\GdipClosePathFigure", "Ptr", pPath)

        local pFillBrush := 0, pEdgePen := 0
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", badgeFill, "Ptr*", &pFillBrush)
        DllCall("gdiplus\GdipFillPath", "Ptr", pHiG, "Ptr", pFillBrush, "Ptr", pPath)
        DllCall("gdiplus\GdipCreatePen1", "UInt", badgeEdge, "Float", 1.2 * u, "Int", 2, "Ptr*", &pEdgePen)
        DllCall("gdiplus\GdipDrawPath", "Ptr", pHiG, "Ptr", pEdgePen, "Ptr", pPath)

        ; Crisp vector "< / >" code symbol inside badge
        local pBrkPen := 0, pSlashPen := 0
        DllCall("gdiplus\GdipCreatePen1", "UInt", brkColor, "Float", 1.55 * u, "Int", 2, "Ptr*", &pBrkPen)
        DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pBrkPen, "Int", 2)
        DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pBrkPen, "Int", 2)
        DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", pBrkPen, "Int", 2)
        ; "<"
        DllCall("gdiplus\GdipDrawLine", "Ptr", pHiG, "Ptr", pBrkPen, "Float", bx + 7.2 * u, "Float", by + 6.8 * u, "Float", bx + 4.0 * u, "Float", by + 10.0 * u)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pHiG, "Ptr", pBrkPen, "Float", bx + 4.0 * u, "Float", by + 10.0 * u, "Float", bx + 7.2 * u, "Float", by + 13.2 * u)
        ; ">"
        DllCall("gdiplus\GdipDrawLine", "Ptr", pHiG, "Ptr", pBrkPen, "Float", bx + 13.8 * u, "Float", by + 6.8 * u, "Float", bx + 17.0 * u, "Float", by + 10.0 * u)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pHiG, "Ptr", pBrkPen, "Float", bx + 17.0 * u, "Float", by + 10.0 * u, "Float", bx + 13.8 * u, "Float", by + 13.2 * u)
        ; "/"
        DllCall("gdiplus\GdipCreatePen1", "UInt", slashColor, "Float", 1.45 * u, "Int", 2, "Ptr*", &pSlashPen)
        DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pSlashPen, "Int", 2)
        DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pSlashPen, "Int", 2)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pHiG, "Ptr", pSlashPen, "Float", bx + 11.7 * u, "Float", by + 5.7 * u, "Float", bx + 9.3 * u, "Float", by + 14.3 * u)

        ; Crisp bold "Scripts Automation" label
        local pFamily := 0, pFont := 0, pFormat := 0, pTextBrush := 0
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &pFamily)
        DllCall("gdiplus\GdipCreateFont", "Ptr", pFamily, "Float", 13.3 * u, "Int", 1, "Int", 2, "Ptr*", &pFont)
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0x1000, "UShort", 0, "Ptr*", &pFormat)
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", pFormat, "Int", 0)     ; Left
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", pFormat, "Int", 1) ; Vertical Center
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", textColor, "Ptr*", &pTextBrush)
        local rectF := Buffer(16, 0)
        NumPut("Float", 58.0 * u, "Float", 0.0, "Float", Float(sw) - 62.0 * u, "Float", Float(sh), rectF)
        DllCall("gdiplus\GdipDrawString", "Ptr", pHiG, "WStr", "Scripts Automation", "Int", -1, "Ptr", pFont, "Ptr", rectF, "Ptr", pFormat, "Ptr", pTextBrush)

        ; Downsample cleanly to 1x HBITMAP
        local pDstBmp := 0, pDstG := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", w, "Int", h, "Int", 0, "Int", 0xE200B, "Ptr", 0, "Ptr*", &pDstBmp)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pDstBmp, "Ptr*", &pDstG)
        DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", pDstG, "Int", 7)
        DllCall("gdiplus\GdipDrawImageRectI", "Ptr", pDstG, "Ptr", pHiBmp, "Int", 0, "Int", 0, "Int", w, "Int", h)

        local hBmp := 0
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", pDstBmp, "Ptr*", &hBmp, "UInt", bgArgb)
        if (hBmp) {
            local oldBmp := DllCall("user32\SendMessageW", "Ptr", picCtrl.Hwnd, "UInt", 0x172, "Ptr", 0, "Ptr", hBmp, "Ptr")
            if (oldBmp)
                DllCall("gdi32\DeleteObject", "Ptr", oldBmp)
        }

        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pDstG)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", pDstBmp)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", pTextBrush)
        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pFormat)
        DllCall("gdiplus\GdipDeleteFont", "Ptr", pFont)
        DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", pFamily)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pSlashPen)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pBrkPen)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pEdgePen)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", pFillBrush)
        DllCall("gdiplus\GdipDeletePath", "Ptr", pPath)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pHiG)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", pHiBmp)
    }

    SetSearchFocusState(isFocused) {
        this.SearchFocused := isFocused ? true : false
        try {
            if (IsObject(this.SearchContainer)) {
                this.SearchContainer.Opt(this.SearchFocused ? "Background00DD77" : "Background323240")
                this.SearchContainer.Redraw()
            }
            if (IsObject(this.SearchInnerBg))
                this.SearchInnerBg.Redraw()
            if (IsObject(this.SearchIcon)) {
                this.SearchIcon.Opt(this.SearchFocused ? "c00EE88" : "c98A0B2")
                this.SearchIcon.Redraw()
            }
            if (IsObject(this.SearchBox))
                this.SearchBox.Redraw()
        }
    }

    ApplyRoundRgn(hwnd, pw, ph, radius) {
        if (!hwnd || pw <= 2 || ph <= 2)
            return
        try {
            local hRgn := DllCall("gdi32\CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", pw + 1, "Int", ph + 1, "Int", radius, "Int", radius, "Ptr")
            if (hRgn)
                DllCall("user32\SetWindowRgn", "Ptr", hwnd, "Ptr", hRgn, "Int", 1)
        }
    }

    ApplyRoundedLists(guiObj) {
        ; Intentionally keep native Win11 uniform button/ListView corners (zero SetWindowRgn mismatch!)
        return
    }

    CreateRoundedCard(guiObj, x, y, w, h, titleText) {
        local outer := guiObj.AddText("x" x " y" y " w" w " h" h " Background2E2E3A Disabled")
        local inner := guiObj.AddText("x" (x + 1) " y" (y + 1) " w" (w - 2) " h" (h - 2) " Background16161C Disabled")
        local lbl   := guiObj.AddText("x" (x + 12) " y" (y + 3) " w" Max(40, w - 24) " h15 c9E9EAE Background16161C Disabled", titleText)
        lbl.SetFont("s8 Bold", "Segoe UI")
        local card := AHK_RoundedCard(outer, inner, lbl, this)
        card.ApplyCorners(w, h)
        return card
    }

    EnsureMenuRoundHook() {
        if (this.MenuRoundHook)
            return
        try {
            this.MenuRoundCb := CallbackCreate(this.OnMenuWinEvent.Bind(this), "Fast", 7)
            local pid := DllCall("kernel32\GetCurrentProcessId", "UInt")
            ; Hook CREATE..SHOW (0x8000..0x8002) AND MENUPOPUPSTART (0x0006) so reused #32768 menus NEVER revert to sharp!
            this.MenuRoundHook := DllCall("user32\SetWinEventHook", "UInt", 0x8000, "UInt", 0x8002, "Ptr", 0, "Ptr", this.MenuRoundCb, "UInt", pid, "UInt", 0, "UInt", 0, "Ptr")
            this.MenuPopupHook := DllCall("user32\SetWinEventHook", "UInt", 0x0006, "UInt", 0x0006, "Ptr", 0, "Ptr", this.MenuRoundCb, "UInt", pid, "UInt", 0, "UInt", 0, "Ptr")
        }
    }

    ApplyRoundToMenuHwnd(hwnd) {
        if (!hwnd || !WinExist("ahk_id " hwnd))
            return
        try {
            AHK_EnableDarkMenus()
            static hUx := 0, fnAllowDark := 0
            if (!hUx)
                hUx := DllCall("GetModuleHandle", "Str", "uxtheme.dll", "Ptr")
            if (hUx && !fnAllowDark)
                fnAllowDark := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 133, "Ptr")
            if (fnAllowDark)
                DllCall(fnAllowDark, "Ptr", hwnd, "Int", 1)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 20, "Int*", 1, "UInt", 4) ; DWMWA_USE_IMMERSIVE_DARK_MODE
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33, "Int*", 2, "UInt", 4) ; DWMWCP_ROUND
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 34, "UInt*", 0x00362E2E, "UInt", 4)
        }
    }

    ApplyDarkButtons(guiObj) {
        if (!IsObject(guiObj))
            return
        try {
            for ctrl in guiObj {
                if (ctrl.Type = "Button") {
                    DllCall("uxtheme\SetWindowTheme", "Ptr", ctrl.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
                }
            }
        }
    }

    OnMenuWinEvent(hHook, event, hwnd, idObject, idChild, dwEventThread, dwmsEventTime) {
        if (!hwnd)
            return
        if (event != 0x0006 && (idObject != 0 || idChild != 0))
            return
        local clsBuf := Buffer(64, 0)
        if (DllCall("user32\GetClassNameW", "Ptr", hwnd, "Ptr", clsBuf.Ptr, "Int", 32) > 0) {
            if (StrGet(clsBuf, "UTF-16") = "#32768") {
                this.ApplyRoundToMenuHwnd(hwnd)
                ; Re-lock at 10ms & 40ms in case Win11 DWM resets corner preference on first paint of a reused menu
                local mHwnd := hwnd
                SetTimer(((h, *) => this.ApplyRoundToMenuHwnd(h)).Bind(mHwnd), -10)
                SetTimer(((h, *) => this.ApplyRoundToMenuHwnd(h)).Bind(mHwnd), -40)
            }
        }
    }

    ApplySearchPillCorners(logicalW, logicalH) {
        try {
            local scale := A_ScreenDPI / 96.0
            local pw := Round(logicalW * scale)
            local ph := Round(logicalH * scale)
            local dOuter := Round(18 * scale)
            local dInner := Round(16 * scale)
            if (IsObject(this.SearchContainer))
                this.ApplyRoundRgn(this.SearchContainer.Hwnd, pw, ph, dOuter)
            if (IsObject(this.SearchInnerBg))
                this.ApplyRoundRgn(this.SearchInnerBg.Hwnd, Max(10, pw - 2), Max(10, ph - 2), dInner)
        }
    }

    OnMainEscape() {
        if (IsObject(this.SearchBox) && Trim(this.SearchBox.Value) != "") {
            this.SearchBox.Value := ""
            this.FilterScripts()
            this.DefocusControl()
            return
        }
        try this.MainGui.Hide()
    }

    ; ==============================================================================

    ; Focus Mode Window & Operations

    ; ==============================================================================

    OpenAddFocusModeWindow() {

        fGui := Gui("+Owner" this.SettingsGui.Hwnd " -MaximizeBox", "Add Protected App for Focus Mode")

        this.ActiveSubGui := fGui

        fGui.BackColor := "141414"

        fGui.SetFont("s10", "Segoe UI")

        fGui.MarginX := 15

        fGui.MarginY := 15



        fGui.SetFont("s11 Bold c00dd77")

        fGui.AddText("w560", "Add App to Protection Mode")

        fGui.SetFont("s9 Norm c888888")

        fGui.AddText("w560", "Select the app/game and choose whether to block Windows notifications, intrusive popups, or both.")



        fGui.SetFont("s10 Bold cWhite")

        fGui.AddGroupBox("w560 h255", "1. Select Application")

        fGui.SetFont("s9 Norm")



        procList := this.GetRunningProcessList()



        fGui.AddText("xp+15 yp+25 w200 cWhite", "Target Process (.exe):")

        btnBrowseExe := fGui.AddButton("x+185 yp-4 w135 h27 -0x10000", "📁 Browse EXE")

        btnBrowseExe.SetFont("s9 Bold")



        lvProcs := fGui.AddListView("xm+15 y+10 w530 h155 Background0d0d0d c00ee88 +LV0x10000 -Multi", ["Process (.exe)", "Type"])

        lvProcs.ModifyCol(1, 250)

        lvProcs.ModifyCol(2, 260)



        for p in procList {

            lvProcs.Add(, p, "Running Process")

        }



        btnBrowseExe.OnEvent("Click", (*) => this.BrowseAndAddExeToLV(lvProcs))



        fGui.SetFont("s10 Bold cWhite")

        fGui.AddGroupBox("xm y+22 w560 h72", "2. Protection Mode")

        fGui.SetFont("s9 Norm")

        ddlMode := fGui.AddDropDownList("xp+15 yp+28 w530 Choose1", [

            "Anti-Notification  —  Silence & hide Windows notifications only (zero UI interference)",

            "Anti-Popup  —  Block background apps from stealing focus (safe for Alt+Tab & GUIs)",

            "Both  —  Anti-Popup + Anti-Notification combined"

        ])



        btnAdd := fGui.AddButton("xm+15 y+22 w185 h32 -0x10000", "➕ Add Protected App")

        btnAdd.SetFont("s9 Bold")

        btnAdd.OnEvent("Click", (*) => this.SaveFocusModeApp(fGui, lvProcs, ddlMode))



        btnCancel := fGui.AddButton("x+10 yp w120 h32 -0x10000", "Cancel")

        btnCancel.SetFont("s9 Bold")

        btnCancel.OnEvent("Click", (*) => fGui.Destroy())



        fGui.Show("w590 h465 Center")

        this.ApplyGlass(fGui)

    }



    SaveFocusModeApp(fGui, lvCtrl, ddlMode) {

        local row := lvCtrl.GetNext(0)

        if (row == 0) {

            this.IsDialogActive := true

            MsgBox("Please select an application from the list.", "Selection Missing", 48)

            this.IsDialogActive := false

            return

        }



        local exeName := lvCtrl.GetText(row, 1)

        if (exeName = "")

            return



        local modeChoice := ddlMode.Value

        local modeStr := (modeChoice == 1) ? "Anti-Notification" : ((modeChoice == 2) ? "Anti-Popup" : "Both")



        for a in this.FocusModeApps {

            local aExe := IsObject(a) ? a.exe : a

            if (StrCompare(aExe, exeName, false) == 0) {

                if (IsObject(a))

                    a.mode := modeStr

                this.SaveSettings()

                this.RefreshFocusModeList()

                this.ShowStatus("Updated " exeName " -> " modeStr, 3000, "success")

                fGui.Destroy()

                return

            }

        }



        this.FocusModeApps.Push({exe: exeName, mode: modeStr})

        this.SaveSettings()

        this.RefreshFocusModeList()

        this.ShowStatus("Added " exeName " (" modeStr ")", 3000, "success")

        fGui.Destroy()

    }



    RefreshFocusModeList() {

        if (!this.LvFocusMode)

            return

        this.LvFocusMode.Delete()

        for rule in this.FocusModeApps {

            local rExe := IsObject(rule) ? rule.exe : rule

            local rMode := IsObject(rule) ? rule.mode : "Both"

            this.LvFocusMode.Add(, rExe, rMode, this.GetFocusModeLabel(rMode))

        }

    }



    OnCycleFocusModeClick() {

        if (!this.LvFocusMode)

            return

        local row := this.LvFocusMode.GetNext(0)

        if (row == 0) {

            this.ShowStatus("Select a protected app first", 2000, "warning")

            return

        }

        local exeName := this.LvFocusMode.GetText(row, 1)

        for rule in this.FocusModeApps {

            local rExe := IsObject(rule) ? rule.exe : rule

            if (StrCompare(rExe, exeName, false) == 0) {

                local cur := IsObject(rule) ? rule.mode : "Both"

                local nextMode := (cur = "Anti-Notification") ? "Anti-Popup" : ((cur = "Anti-Popup") ? "Both" : "Anti-Notification")

                if (IsObject(rule))

                    rule.mode := nextMode

                this.SaveSettings()

                this.RefreshFocusModeList()

                try this.LvFocusMode.Modify(row, "Select Focus")

                this.ShowStatus(exeName " -> " nextMode, 2500, "success")

                return

            }

        }

    }



    OnRemoveFocusModeClick() {

        local row := this.LvFocusMode.GetNext(0)

        if (row == 0)

            return



        local exeName := this.LvFocusMode.GetText(row, 1)

        for idx, a in this.FocusModeApps {

            local aExe := IsObject(a) ? a.exe : a

            if (StrCompare(aExe, exeName, false) == 0) {

                this.FocusModeApps.RemoveAt(idx)

                break

            }

        }

        this.SaveSettings()

        this.LvFocusMode.Delete(row)

        this.ShowStatus("Removed " exeName " from Protection Mode", 3000, "kill")

    }



    ; ==============================================================================

    ; Focus Mode Window & Operations

    ; ==============================================================================




    ; ==============================================================================

    ; Startup Scripts Window

    ; ==============================================================================

    AddPathsToStartupList(pathList) {

        local added := 0

        for itemPath in pathList {

            if (itemPath = "" || !FileExist(itemPath))

                continue

            local exists := false

            for ex in this.StartupScripts {

                if (StrCompare(ex, itemPath, false) == 0) {

                    exists := true

                    break

                }

            }

            if (!exists) {

                this.StartupScripts.Push(itemPath)

                SplitPath(itemPath, &fName)

                if (IsObject(this.LvStartupScripts))

                    try this.LvStartupScripts.Add(, fName, this.IsStartupItemMinimized(itemPath) ? "Minimized" : "Normal", itemPath)

                added++

            }

        }

        if (added > 0) {

            this.SaveSettings()

            this.ShowStatus("Added " added " item(s) to Startup", 2500, "success")

        } else {

            this.ShowStatus("Selected item(s) already in Startup", 2200, "info")

        }

    }

    AddPathsToStartupListWithMode(pathList, minimized := false) {
        for itemPath in pathList {
            if (itemPath = "" || !FileExist(itemPath))
                continue
            local k := StrLower(itemPath)
            if (minimized)
                this.StartupMinimizedMap[k] := true
            else if (this.StartupMinimizedMap.Has(k))
                this.StartupMinimizedMap.Delete(k)
        }
        this.AddPathsToStartupList(pathList)
        this.SaveSettings()
    }

    RemovePathsFromStartupList(pathList) {
        local removed := 0
        for itemPath in pathList {
            if (itemPath = "")
                continue
            local idx := this.StartupScripts.Length
            while (idx >= 1) {
                if (StrCompare(this.StartupScripts[idx], itemPath, false) == 0) {
                    this.StartupScripts.RemoveAt(idx)
                    removed++
                }
                idx--
            }
            local k := StrLower(itemPath)
            if (this.StartupMinimizedMap.Has(k))
                this.StartupMinimizedMap.Delete(k)
        }
        if (removed > 0) {
            if (IsObject(this.LvStartupScripts)) {
                try {
                    this.LvStartupScripts.Delete()
                    for sp in this.StartupScripts {
                        SplitPath(sp, &sn)
                        this.LvStartupScripts.Add(, sn, this.IsStartupItemMinimized(sp) ? "Minimized" : "Normal", sp)
                    }
                }
            }
            this.SaveSettings()
            this.ShowStatus("Removed " removed " item(s) from Startup", 2500, "info")
        } else {
            this.ShowStatus("Selected item(s) were not in Startup", 2200, "info")
        }
    }

    CountPathsInStartup(pathList) {
        local cnt := 0
        for p in pathList {
            for ex in this.StartupScripts {
                if (StrCompare(ex, p, false) == 0) {
                    cnt++
                    break
                }
            }
        }
        return cnt
    }

    OpenSettingsSubTool(which := "") {
        if (!IsObject(this.SettingsGui) || !WinExist("ahk_id " this.SettingsGui.Hwnd))
            this.OpenSettings()
        if (which = "applink")
            SetTimer(() => this.OpenAddAppLinkedWindow(), -80)
        else if (which = "autopause")
            SetTimer(() => this.OpenAddAutoPauseWindow(), -80)
    }



    OnBrowseStartupExeClick() {

        this.IsDialogActive := true

        local picked := ""

        try picked := FileSelect("M3", "", "Select Program(s) or Script(s) for Startup", "Programs & Scripts (*.exe; *.ahk; *.lnk; *.bat)")

        this.IsDialogActive := false

        if (!IsObject(picked) || picked.Length == 0)

            return

        this.AddPathsToStartupList(picked)

    }



    OpenPickRunningAppsForStartup() {

        local pGui := Gui("+Owner" this.SettingsGui.Hwnd " -MaximizeBox", "Add Running Apps")

        this.ActiveSubGui := pGui

        pGui.BackColor := "141414"

        pGui.SetFont("s10", "Segoe UI")

        pGui.MarginX := 15

        pGui.MarginY := 15



        pGui.SetFont("s11 Bold c00dd77")

        pGui.AddText("w560", "Select Running Apps for Startup")

        pGui.SetFont("s9 Norm c888888")

        pGui.AddText("w560", "Check the running programs below to launch automatically whenever AHK Manager starts.")



        pGui.SetFont("s10 Bold cWhite")

        pGui.AddGroupBox("w560 h260", "Running Programs (.exe)")

        pGui.SetFont("s9 Norm")



        local btnSelectAll := pGui.AddButton("xp+15 yp+25 w80 h24 -0x10000", "Select All")

        btnSelectAll.SetFont("s8 Bold")



        local btnClearAll := pGui.AddButton("x+5 yp w80 h24 -0x10000", "Clear All")

        btnClearAll.SetFont("s8 Bold")



        local btnBrowseExe := pGui.AddButton("x+5 yp w115 h24 -0x10000", "📁 Browse .exe")

        btnBrowseExe.SetFont("s8 Bold")



        local btnRefresh := pGui.AddButton("x+5 yp w85 h24 -0x10000", "🔄 Refresh")

        btnRefresh.SetFont("s8 Bold")



        local lvApps := pGui.AddListView("xm+15 y+8 w530 h180 +Checked -Hdr Background0d0d0d c00ee88 +LV0x10000", ["App (.exe)", "Full Path"])

        lvApps.ModifyCol(1, 200)

        lvApps.ModifyCol(2, 320)



        local skipExes := Map(

            "explorer.exe", 1, "textinputhost.exe", 1, "shellexperiencehost.exe", 1,

            "startmenuexperiencehost.exe", 1, "searchhost.exe", 1, "applicationframehost.exe", 1,

            "systemsettings.exe", 1, "lockapp.exe", 1, "widgets.exe", 1, "autohotkey64.exe", 1, "autohotkey32.exe", 1

        )



        local scanFn := (*) => this._ScanRunningAppsToLV(lvApps, skipExes)

        scanFn()



        btnSelectAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvApps, true))

        btnClearAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvApps, false))

        btnBrowseExe.OnEvent("Click", (*) => this._BrowseExeIntoLV(lvApps))

        btnRefresh.OnEvent("Click", scanFn)



        local btnSave := pGui.AddButton("xm+15 y+15 w200 h32 -0x10000", "➕ Save to Startup")

        btnSave.SetFont("s9 Bold")

        btnSave.OnEvent("Click", (*) => this._CommitCheckedRunningApps(lvApps, pGui))



        local btnClose := pGui.AddButton("x+10 yp w120 h32 -0x10000", "Cancel")

        btnClose.SetFont("s9 Bold")

        btnClose.OnEvent("Click", (*) => (pGui.Destroy(), this.ActiveSubGui := ""))



        pGui.OnEvent("Close", (*) => (pGui.Destroy(), this.ActiveSubGui := ""))

        pGui.OnEvent("Escape", (*) => (pGui.Destroy(), this.ActiveSubGui := ""))



        pGui.Show("w590 h380 Center")

        this.ApplyGlass(pGui)

    }



    _ScanRunningAppsToLV(lvApps, skipExes) {

        local existingMap := Map()

        for ex in this.StartupScripts

            existingMap[StrLower(ex)] := true



        lvApps.Opt("-Redraw")

        lvApps.Delete()

        local seenExe := Map()

        for hwnd in WinGetList() {

            try {

                local title := Trim(WinGetTitle("ahk_id " hwnd))

                if (title = "")

                    continue

                local exePath := WinGetProcessPath("ahk_id " hwnd)

                if (exePath = "" || !FileExist(exePath))

                    continue

                SplitPath(exePath, &exeName)

                local key := StrLower(exeName)

                if (skipExes.Has(key) || seenExe.Has(key))

                    continue

                seenExe[key] := true

                local chk := existingMap.Has(StrLower(exePath)) ? "+Check" : "-Check"

                lvApps.Add(chk, exeName, exePath)

            }

        }

        lvApps.Opt("+Redraw")

    }



    _BrowseExeIntoLV(lvApps) {

        this.IsDialogActive := true

        local picked := ""

        try picked := FileSelect("M3", "", "Select Program(s)", "Programs (*.exe; *.lnk; *.bat)")

        this.IsDialogActive := false

        if (!IsObject(picked) || picked.Length == 0)

            return

        for p in picked {

            if (p = "" || !FileExist(p))

                continue

            SplitPath(p, &fName)

            lvApps.Add("+Check", fName, p)

        }

    }



    _CommitCheckedRunningApps(lvApps, pGui) {

        local toAdd := []

        local r := 0

        while (r := lvApps.GetNext(r, "C")) {

            local p := lvApps.GetText(r, 2)

            if (p != "" && FileExist(p))

                toAdd.Push(p)

        }

        pGui.Destroy()

        this.ActiveSubGui := ""

        if (toAdd.Length > 0)

            this.AddPathsToStartupList(toAdd)

    }



    OpenAddStartupWindow() {

        stGui := Gui("+Owner" this.SettingsGui.Hwnd " -MaximizeBox", "Add Startup Scripts")

        this.ActiveSubGui := stGui

        stGui.BackColor := "141414"

        stGui.SetFont("s10", "Segoe UI")

        stGui.MarginX := 15

        stGui.MarginY := 15



        stGui.SetFont("s11 Bold c00dd77")

        stGui.AddText("w560", "Select Scripts for Startup")

        stGui.SetFont("s9 Norm c888888")

        stGui.AddText("w560", "Check the scripts below to run automatically whenever AHK Manager starts.")



        stGui.SetFont("s10 Bold cWhite")

        stGui.AddGroupBox("w560 h260", "Available Scripts")

        stGui.SetFont("s9 Norm")



        btnSelectAll := stGui.AddButton("xp+15 yp+25 w80 h24 -0x10000", "Select All")

        btnSelectAll.SetFont("s8 Bold")



        btnClearAll := stGui.AddButton("x+5 yp w80 h24 -0x10000", "Clear All")

        btnClearAll.SetFont("s8 Bold")



        btnAddScriptFile := stGui.AddButton("x+5 yp w120 h24 -0x10000", "📁 Add Other .ahk")

        btnAddScriptFile.SetFont("s8 Bold")



        lvScripts := stGui.AddListView("xm+15 y+8 w530 h180 +Checked -Hdr Background0d0d0d c00ee88 +LV0x10000", ["Script Name", "Path"])

        lvScripts.ModifyCol(1, 230)

        lvScripts.ModifyCol(2, 290)



        existingMap := Map()

        for p in this.StartupScripts

            existingMap[StrLower(p)] := true



        for item in this.AllScripts {

            isChk := existingMap.Has(StrLower(item["path"])) ? "+Check" : "-Check"

            lvScripts.Add(isChk, item["name"], item["path"])

            

            if item.Has("children") {

                childIdx := 1

                for child in item["children"] {

                    cChk := existingMap.Has(StrLower(child["path"])) ? "+Check" : "-Check"

                    lvScripts.Add(cChk, "   " childIdx ". " child["name"], child["path"])

                    childIdx++

                }

            }

        }



        btnSelectAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, true))

        btnClearAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, false))

        btnAddScriptFile.OnEvent("Click", (*) => this.BrowseAndAddScriptToLV(lvScripts))



        btnSave := stGui.AddButton("xm+15 y+15 w200 h32 -0x10000", "➕ Save to Startup")

        btnSave.SetFont("s9 Bold")

        btnSave.OnEvent("Click", (*) => this.SaveCheckedToStartup(stGui, lvScripts))



        btnClose := stGui.AddButton("x+10 yp w120 h32 -0x10000", "Cancel")

        btnClose.SetFont("s9 Bold")

        btnClose.OnEvent("Click", (*) => stGui.Destroy())



        stGui.Show("w590 h380 Center")

        this.ApplyGlass(stGui)

    }



    SaveCheckedToStartup(stGui, lvCtrl) {

        newStartup := []

        seen := Map()



        row := 0

        while (row := lvCtrl.GetNext(row, "C")) {

            fullPath := lvCtrl.GetText(row, 2)

            if (fullPath != "" && FileExist(fullPath) && !seen.Has(StrLower(fullPath))) {

                seen[StrLower(fullPath)] := true

                newStartup.Push(fullPath)

            }

        }

        ; Preserve any non-.ahk (.exe/.lnk/.bat) programs already configured in Startup

        for oldPath in this.StartupScripts {

            SplitPath(oldPath, , , &oldExt)

            if (StrLower(oldExt) != "ahk" && FileExist(oldPath) && !seen.Has(StrLower(oldPath))) {

                seen[StrLower(oldPath)] := true

                newStartup.Push(oldPath)

            }

        }



        this.StartupScripts := newStartup

        this.SaveSettings()



        if (this.LvStartupScripts) {

            this.LvStartupScripts.Delete()

            for path in this.StartupScripts {

                SplitPath(path, &fName)

                this.LvStartupScripts.Add(, fName, this.IsStartupItemMinimized(path) ? "Minimized" : "Normal", path)

            }

        }



        this.ShowStatus("Updated startup scripts list", 3000, "success")

        stGui.Destroy()

    }



    OnToggleStartupMinimizedClick() {

        local row := this.LvStartupScripts.GetNext(0)

        if (row == 0) {

            this.ShowStatus("Select a Startup item first", 2000, "warning")

            return

        }

        local itemPath := this.LvStartupScripts.GetText(row, 3)

        if (itemPath = "")

            return

        local k := StrLower(itemPath)

        local newState := !this.IsStartupItemMinimized(itemPath)

        if (newState)

            this.StartupMinimizedMap[k] := true

        else if (this.StartupMinimizedMap.Has(k))

            this.StartupMinimizedMap.Delete(k)

        this.LvStartupScripts.Modify(row, , , newState ? "Minimized" : "Normal")

        this.SaveSettings()

        SplitPath(itemPath, &fName)

        this.ShowStatus(fName " -> Start " (newState ? "Minimized" : "Normal"), 2200, "info")

    }

    OnTestLaunchStartupClick() {
        local row := this.LvStartupScripts.GetNext(0)
        if (row == 0) {
            this.ShowStatus("Select a Startup item first", 2000, "warning")
            return
        }
        local itemPath := this.LvStartupScripts.GetText(row, 3)
        if (itemPath = "" || !FileExist(itemPath)) {
            this.ShowStatus("File not found", 2000, "warning")
            return
        }
        SplitPath(itemPath, &fName)
        if (this.LaunchStartupItem(itemPath))
            this.ShowStatus("Launched " fName " (" (this.IsStartupItemMinimized(itemPath) ? "Minimized" : "Normal") ")", 2500, "success")
        else
            this.ShowStatus("Failed to launch " fName, 2500, "warning")
    }



    OnRemoveStartupScriptClick() {

        local row := this.LvStartupScripts.GetNext(0)

        if (row == 0)

            return



        local itemPath := this.LvStartupScripts.GetText(row, 3)

        for idx, p in this.StartupScripts {

            if (StrCompare(p, itemPath, false) == 0) {

                this.StartupScripts.RemoveAt(idx)

                break

            }

        }

        local k := StrLower(itemPath)

        if (this.StartupMinimizedMap.Has(k))

            this.StartupMinimizedMap.Delete(k)

        this.SaveSettings()

        this.LvStartupScripts.Delete(row)

    }



    ; ==============================================================================

    ; App-Linked Scripts Window

    ; ==============================================================================

    OpenAddAppLinkedWindow() {

        appGui := Gui("+Owner" this.SettingsGui.Hwnd " -MaximizeBox", "Add App-Linked Scripts")

        this.ActiveSubGui := appGui

        appGui.BackColor := "141414"

        appGui.SetFont("s10", "Segoe UI")

        appGui.MarginX := 15

        appGui.MarginY := 15



        appGui.SetFont("s11 Bold c00dd77")

        appGui.AddText("w560", "Link Scripts to Application")

        appGui.SetFont("s9 Norm c888888")

        appGui.AddText("w560", "Choose a program, then select scripts to run when it opens and close when it exits.")



        appGui.SetFont("s10 Bold cWhite")

        appGui.AddGroupBox("w560 h290", "Link Configuration")

        appGui.SetFont("s9 Norm")



        procList := this.GetRunningProcessList()

        appGui.AddText("xp+15 yp+25 w145 cWhite", "1. Target App (.exe):")

        appExeCombo := appGui.AddComboBox("x+5 yp-3 w250 Background0d0d0d c00ee88", procList)

        

        btnBrowseExe := appGui.AddButton("x+8 yp-1 w120 h27 -0x10000", "📁 Browse EXE")

        btnBrowseExe.SetFont("s9 Bold")

        btnBrowseExe.OnEvent("Click", (*) => this.BrowseProcessExe(appExeCombo))



        appGui.AddText("xm+15 y+12 w230 cWhite", "2. Select Linked Scripts:")

        

        btnSelectAll := appGui.AddButton("x+5 yp-4 w80 h24 -0x10000", "Select All")

        btnSelectAll.SetFont("s8 Bold")



        btnClearAll := appGui.AddButton("x+5 yp w80 h24 -0x10000", "Clear All")

        btnClearAll.SetFont("s8 Bold")



        btnAddScriptFile := appGui.AddButton("x+5 yp w120 h24 -0x10000", "📁 Add Other .ahk")

        btnAddScriptFile.SetFont("s8 Bold")



        lvScripts := appGui.AddListView("xm+15 y+8 w530 h130 +Checked -Hdr Background0d0d0d c00ee88 +LV0x10000", ["Script Name", "Path"])

        lvScripts.ModifyCol(1, 240)

        lvScripts.ModifyCol(2, 280)



        for item in this.AllScripts {

            lvScripts.Add("-Check", item["name"], item["path"])

            if item.Has("children") {

                childIdx := 1

                for child in item["children"] {

                    lvScripts.Add("-Check", "   " childIdx ". " child["name"], child["path"])

                    childIdx++

                }

            }

        }



        btnSelectAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, true))

        btnClearAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, false))

        btnAddScriptFile.OnEvent("Click", (*) => this.BrowseAndAddScriptToLV(lvScripts))



        btnAdd := appGui.AddButton("xm+15 y+15 w180 h32 -0x10000", "➕ Add / Save Link")

        btnAdd.SetFont("s9 Bold")

        btnAdd.OnEvent("Click", (*) => this.SaveAppLinkedRule(appGui, appExeCombo, lvScripts))



        btnClose := appGui.AddButton("x+10 yp w120 h32 -0x10000", "Cancel")

        btnClose.SetFont("s9 Bold")

        btnClose.OnEvent("Click", (*) => appGui.Destroy())



        appGui.Show("w590 h415 Center")

        this.ApplyGlass(appGui)

    }



    SaveAppLinkedRule(appGui, comboCtrl, lvCtrl) {

        exeVal := Trim(comboCtrl.Text)

        if (exeVal = "") {

            try exeVal := Trim(ControlGetText(comboCtrl.Hwnd))

        }



        if (exeVal = "") {

            this.IsDialogActive := true

            MsgBox("Please select or enter a target process (.exe).", "Input Missing", 48)

            this.IsDialogActive := false

            return

        }



        if !RegExMatch(exeVal, "i)\.exe$")

            exeVal .= ".exe"



        checkedPaths := []

        row := 0

        while (row := lvCtrl.GetNext(row, "C")) {

            fullPath := lvCtrl.GetText(row, 2)

            if (fullPath != "" && FileExist(fullPath))

                checkedPaths.Push(fullPath)

        }



        if (checkedPaths.Length = 0) {

            this.IsDialogActive := true

            MsgBox("Please check at least one script to link with " exeVal, "No Scripts Selected", 48)

            this.IsDialogActive := false

            return

        }



        for path in checkedPaths {

            alreadyExists := false

            for r in this.AppLinkedRules {

                if (StrCompare(r.exe, exeVal, false) == 0 && StrCompare(r.script, path, false) == 0) {

                    alreadyExists := true

                    break

                }

            }

            if (!alreadyExists) {

                this.AppLinkedRules.Push({exe: exeVal, script: path})

                if (this.LvAppLinked)

                    this.LvAppLinked.Add(, exeVal, path)

            }

        }



        this.SaveSettings()

        this.WatchAppLinkedRules()

        this.ShowStatus("Linked scripts saved for " exeVal, 3000, "success")

        appGui.Destroy()

    }



    OnRemoveAppLinkedRuleClick() {

        row := this.LvAppLinked.GetNext(0)

        if (row == 0)

            return



        targetExe := this.LvAppLinked.GetText(row, 1)

        targetPath := this.LvAppLinked.GetText(row, 2)

        

        for idx, r in this.AppLinkedRules {

            if (StrCompare(r.exe, targetExe, false) == 0 && StrCompare(r.script, targetPath, false) == 0) {

                this.AppLinkedRules.RemoveAt(idx)

                break

            }

        }

        this.SaveSettings()

        this.LvAppLinked.Delete(row)

    }



    ; ==============================================================================

    ; Auto-Pause Rules Window & Operations

    ; ==============================================================================

    PopulateAutoPauseListView() {
        if (!this.LvAutoPause)
            return
        this.LvAutoPause.Delete()
        for rule in this.AutoProcessRules {
            local sCombined := ""
            for s in rule.scripts
                sCombined .= (sCombined = "" ? "" : ", ") s
            local eCombined := ""
            if (rule.HasProp("exceptions") && IsObject(rule.exceptions) && rule.exceptions.Length > 0) {
                for ex in rule.exceptions
                    eCombined .= (eCombined = "" ? "" : ", ") ex
            } else {
                eCombined := "-"
            }
            this.LvAutoPause.Add(, rule.exe, sCombined, eCombined)
        }
    }

    OnEditAutoPauseRuleClick() {
        if (!this.LvAutoPause)
            return
        local row := this.LvAutoPause.GetNext(0)
        if (row == 0)
            return
        local exeSelected := this.LvAutoPause.GetText(row, 1)
        for rule in this.AutoProcessRules {
            if (StrCompare(rule.exe, exeSelected, false) == 0) {
                this.OpenAddAutoPauseWindow(rule)
                return
            }
        }
    }

    OpenAddAutoPauseWindow(editRule := "") {

        local isEdit := IsObject(editRule)
        apGui := Gui("+Owner" this.SettingsGui.Hwnd " -MaximizeBox", isEdit ? "Edit Auto-Pause Rule" : "Add Auto-Pause Rule")

        this.ActiveSubGui := apGui

        apGui.BackColor := "141414"

        apGui.SetFont("s10", "Segoe UI")

        apGui.MarginX := 15

        apGui.MarginY := 15

        apGui.SetFont("s11 Bold c00dd77")

        apGui.AddText("w570", isEdit ? ("Edit Auto-Pause Rule — " editRule.exe) : "Add Auto-Pause Rule for Game/App")

        apGui.SetFont("s9 Norm c888888")

        apGui.AddText("w570", "Pause selected scripts when this app opens, and optionally keep specific scripts inside Master running.")

        apGui.SetFont("s10 Bold cWhite")

        apGui.AddGroupBox("w570 h455", "Rule Settings")

        apGui.SetFont("s9 Norm")

        procList := this.GetRunningProcessList()

        apGui.AddText("xp+15 yp+25 w145 cWhite", "1. Target App (.exe):")

        comboExe := apGui.AddComboBox("x+5 yp-3 w260 Background0d0d0d c00ee88", procList)
        if (isEdit)
            comboExe.Text := editRule.exe

        btnBrowse := apGui.AddButton("x+8 yp-1 w120 h27 -0x10000", "📁 Browse EXE")

        btnBrowse.SetFont("s9 Bold")

        btnBrowse.OnEvent("Click", (*) => this.BrowseProcessExe(comboExe))

        apGui.AddText("xm+15 y+12 w240 cWhite", "2. Select Scripts to Auto-Pause:")

        btnSelAll := apGui.AddButton("x+5 yp-4 w80 h24 -0x10000", "Select All")

        btnSelAll.SetFont("s8 Bold")

        btnClearAll := apGui.AddButton("x+5 yp w80 h24 -0x10000", "Clear All")

        btnClearAll.SetFont("s8 Bold")

        btnAddAhk := apGui.AddButton("x+5 yp w120 h24 -0x10000", "📁 Add Other .ahk")

        btnAddAhk.SetFont("s8 Bold")

        lvScripts := apGui.AddListView("xm+15 y+8 w540 h135 +Checked -Hdr Background0d0d0d c00ee88 +LV0x10000", ["Script Name", "Path"])

        lvScripts.ModifyCol(1, 245)

        lvScripts.ModifyCol(2, 275)

        local prePauseMap := Map()
        local preExMap := Map()
        if (isEdit) {
            for s in editRule.scripts
                prePauseMap[StrLower(s)] := true
            if (editRule.HasProp("exceptions") && IsObject(editRule.exceptions)) {
                for ex in editRule.exceptions
                    preExMap[StrLower(ex)] := true
            }
        }

        for item in this.AllScripts {

            local chkOpt := prePauseMap.Has(StrLower(item["name"])) ? "+Check" : "-Check"
            lvScripts.Add(chkOpt, item["name"], item["path"])

            if item.Has("children") {

                childIdx := 1

                for child in item["children"] {

                    local cChkOpt := prePauseMap.Has(StrLower(child["name"])) ? "+Check" : "-Check"
                    lvScripts.Add(cChkOpt, "   " childIdx ". " child["name"], child["path"])

                    childIdx++

                }

            }

        }

        ; Section 3: Master Exceptions (Keep Running when Master is Paused)
        apGui.SetFont("s9 Bold cBB86FC")
        apGui.AddText("xm+15 y+12 w415", "3. Master Exceptions (Keep Running when Master is Paused):")
        apGui.SetFont("s9 Norm")
        btnClearEx := apGui.AddButton("x+5 yp-4 w120 h24 -0x10000", "Clear Exceptions")
        btnClearEx.SetFont("s8 Bold")

        lvExceptions := apGui.AddListView("xm+15 y+8 w540 h145 +Checked Background0d0d0d cBB86FC +LV0x10000", ["Child Script (Keep Running)", "Inside Master"])
        lvExceptions.ModifyCol(1, 330)
        lvExceptions.ModifyCol(2, 190)

        local addedEx := Map()
        for item in this.AllScripts {
            if (item.Has("isMaster") && item["isMaster"] && item.Has("children")) {
                for child in item["children"] {
                    local ck := StrLower(child["name"])
                    if (addedEx.Has(ck))
                        continue
                    addedEx[ck] := true
                    local eChk := preExMap.Has(ck) ? "+Check" : "-Check"
                    lvExceptions.Add(eChk, child["name"], item["name"])
                }
            }
        }

        btnSelAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, true))

        btnClearAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, false))

        btnAddAhk.OnEvent("Click", (*) => this.BrowseAndAddScriptToLV(lvScripts))

        btnClearEx.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvExceptions, false))

        btnSave := apGui.AddButton("xm+15 y+14 w185 h32 -0x10000", isEdit ? "💾 Save Changes" : "➕ Add / Save Rule")

        btnSave.SetFont("s9 Bold")

        btnSave.OnEvent("Click", (*) => this.SaveAutoPauseRule(apGui, comboExe, lvScripts, lvExceptions))

        btnCancel := apGui.AddButton("x+10 yp w120 h32 -0x10000", "Cancel")

        btnCancel.SetFont("s9 Bold")

        btnCancel.OnEvent("Click", (*) => apGui.Destroy())

        apGui.Show("w600 h580 Center")

        this.ApplyGlass(apGui)

    }

    SaveAutoPauseRule(apGui, comboCtrl, lvCtrl, lvExCtrl := "") {

        exeVal := Trim(comboCtrl.Text)

        if (exeVal = "") {

            try exeVal := Trim(ControlGetText(comboCtrl.Hwnd))

        }

        if (exeVal = "") {

            this.IsDialogActive := true

            MsgBox("Please select or enter a target process (.exe).", "Input Missing", 48)

            this.IsDialogActive := false

            return

        }

        if !RegExMatch(exeVal, "i)\.exe$")

            exeVal .= ".exe"

        sList := []

        row := 0

        while (row := lvCtrl.GetNext(row, "C")) {

            rawName := lvCtrl.GetText(row, 1)

            cleanName := RegExReplace(rawName, "^\s*(?:\d+\.\s*)?")

            sList.Push(cleanName)

        }

        if (sList.Length = 0) {

            this.IsDialogActive := true

            MsgBox("Please check at least one script to auto-pause.", "No Scripts Selected", 48)

            this.IsDialogActive := false

            return

        }

        exList := []
        if (IsObject(lvExCtrl)) {
            local eRow := 0
            while (eRow := lvExCtrl.GetNext(eRow, "C")) {
                local exName := Trim(lvExCtrl.GetText(eRow, 1))
                if (exName != "")
                    exList.Push(exName)
            }
        }

        updated := false

        for idx, rule in this.AutoProcessRules {

            if (StrLower(rule.exe) = StrLower(exeVal)) {

                this.AutoProcessRules[idx].scripts := sList
                this.AutoProcessRules[idx].exceptions := exList

                updated := true

                break

            }

        }

        if (!updated)

            this.AutoProcessRules.Push({exe: exeVal, scripts: sList, exceptions: exList})

        this.SaveRules()

        this.PopulateAutoPauseListView()

        ; Reset live state for this rule so newly added/removed Master Exceptions apply immediately!
        this.StopAutoPauseTempExceptions(exeVal)
        this.ProcessStateMap[exeVal] := false
        SetTimer(() => this.WatchProcessRules(), -60)

        this.ShowStatus("Auto-pause rule saved for " exeVal (exList.Length > 0 ? (" (" exList.Length " Master exception(s))") : ""), 3000, "success")

        apGui.Destroy()

    }

    OnRemoveAutoPauseRuleClick() {

        row := this.LvAutoPause.GetNext(0)

        if (row == 0)

            return

        exeSelected := this.LvAutoPause.GetText(row, 1)

        this.StopAutoPauseTempExceptions(exeSelected)

        for idx, rule in this.AutoProcessRules {

            if (StrCompare(rule.exe, exeSelected, false) == 0) {

                this.AutoProcessRules.RemoveAt(idx)

                break

            }

        }

        this.SaveRules()

        this.LvAutoPause.Delete(row)

        this.ShowStatus("Removed rule for " exeSelected, 3000, "kill")

    }



    ; ==============================================================================

    ; App Blocker Rules Window

    ; ==============================================================================

    OpenAddAppConflictWindow() {

        confGui := Gui("+Owner" this.SettingsGui.Hwnd " -MaximizeBox", "Add App Blocker / Conflict Rule")

        this.ActiveSubGui := confGui

        confGui.BackColor := "141414"

        confGui.SetFont("s10", "Segoe UI")

        confGui.MarginX := 15

        confGui.MarginY := 15



        confGui.SetFont("s11 Bold c00dd77")

        confGui.AddText("w560", "Freeze or Close Apps when another App Opens")

        confGui.SetFont("s9 Norm c888888")

        confGui.AddText("w560", "Choose a trigger program, select target apps, and configure whether they suspend, close permanently, or auto-reopen.")



        confGui.SetFont("s10 Bold cWhite")

        confGui.AddGroupBox("w560 h425", "Rule Configuration")

        confGui.SetFont("s9 Norm")



        procList := this.GetRunningProcessList()



        ; 1. Trigger App

        confGui.AddText("xp+15 yp+25 w200 cWhite", "1. When this App opens (Trigger):")

        comboTrigger := confGui.AddComboBox("x+5 yp-3 w200 Background0d0d0d c00ee88", procList)

        btnBrowseTrigger := confGui.AddButton("x+8 yp-1 w110 h27 -0x10000", "📁 Browse EXE")

        btnBrowseTrigger.SetFont("s9 Bold")

        btnBrowseTrigger.OnEvent("Click", (*) => this.BrowseProcessExe(comboTrigger))



        ; 2. Target Apps (Multiple Selection Checklist)

        confGui.AddText("xm+15 y+16 w200 cWhite", "2. Select Target Apps:")

        btnSelAll := confGui.AddButton("x+5 yp-4 w80 h24 -0x10000", "Select All")

        btnSelAll.SetFont("s8 Bold")

        btnClearAll := confGui.AddButton("x+5 yp w80 h24 -0x10000", "Clear All")

        btnClearAll.SetFont("s8 Bold")

        btnAddExe := confGui.AddButton("x+5 yp w120 h24 -0x10000", "📁 Add Other .exe")

        btnAddExe.SetFont("s8 Bold")



        lvTargets := confGui.AddListView("xm+15 y+8 w530 h140 +Checked -Hdr Background0d0d0d c00ee88 +LV0x10000", ["Process (.exe)", "Path / Type"])

        lvTargets.ModifyCol(1, 240)

        lvTargets.ModifyCol(2, 280)



        for proc in procList {

            lvTargets.Add("-Check", proc, "Running Process")

        }



        btnSelAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvTargets, true))

        btnClearAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvTargets, false))

        btnAddExe.OnEvent("Click", (*) => this.BrowseAndAddExeToLV(lvTargets))



        ; 3. Three distinct Action Types

        confGui.AddText("xm+15 y+16 w200 cWhite", "3. Action on Target Apps:")

        radSuspend := confGui.AddRadio("xm+25 y+8 c00dd77 Checked -0x10000", "1. Suspend: Freeze in RAM & resume automatically when trigger closes.")

        radCloseOnly := confGui.AddRadio("xm+25 y+6 cff5555 -0x10000", "2. Close Only: Terminate completely without reopening.")

        radCloseReopen := confGui.AddRadio("xm+25 y+6 cffaa44 -0x10000", "3. Close & Auto-Reopen: Kill while trigger is open, then relaunch automatically.")



        btnAdd := confGui.AddButton("xm+15 y+22 w180 h32 -0x10000", "➕ Add / Save Rule")

        btnAdd.SetFont("s9 Bold")

        btnAdd.OnEvent("Click", (*) => this.SaveAppConflictRule(confGui, comboTrigger, lvTargets, radSuspend.Value ? "Suspend" : (radCloseOnly.Value ? "CloseOnly" : "CloseReopen")))



        btnCancel := confGui.AddButton("x+10 yp w120 h32 -0x10000", "Cancel")

        btnCancel.SetFont("s9 Bold")

        btnCancel.OnEvent("Click", (*) => confGui.Destroy())



        confGui.Show("w590 h545 Center")

        this.ApplyGlass(confGui)

    }



    BrowseProcessExe(comboCtrl) {

        parentGui := comboCtrl.Gui

        this.IsDialogActive := true

        parentGui.Opt("+OwnDialogs")

        selected := FileSelect(3, , "Select Executable File", "Programs (*.exe)")

        this.ApplyGlass(parentGui)

        this.IsDialogActive := false

        

        if (selected != "") {

            SplitPath(selected, &fName)

            comboCtrl.Text := fName

        }

    }



    BrowseAndAddExeToLV(lvCtrl) {

        parentGui := lvCtrl.Gui

        this.IsDialogActive := true

        parentGui.Opt("+OwnDialogs")

        selected := FileSelect(3, , "Select Executable File", "Executables (*.exe)")

        this.ApplyGlass(parentGui)

        this.IsDialogActive := false

        

        if (selected != "") {

            SplitPath(selected, &fName)

            exists := false

            loop lvCtrl.GetCount() {

                if (StrCompare(lvCtrl.GetText(A_Index, 1), fName, false) == 0) {

                    lvCtrl.Modify(A_Index, "+Check")

                    exists := true

                    break

                }

            }

            if (!exists) {

                lvCtrl.Add("+Check", fName, selected)

            }

        }

    }



    BrowseAndAddScriptToLV(lvCtrl) {

        parentGui := lvCtrl.Gui

        this.IsDialogActive := true

        parentGui.Opt("+OwnDialogs")

        selected := FileSelect(3, , "Select AutoHotkey Script", "AHK Scripts (*.ahk)")

        this.ApplyGlass(parentGui)

        this.IsDialogActive := false

        

        if (selected != "") {

            SplitPath(selected, &fName)

            exists := false

            loop lvCtrl.GetCount() {

                if (lvCtrl.GetText(A_Index, 2) = selected) {

                    lvCtrl.Modify(A_Index, "+Check")

                    exists := true

                    break

                }

            }

            if (!exists) {

                lvCtrl.Add("+Check", fName, selected)

            }

        }

    }



    ToggleLVCheckboxes(lvCtrl, checkState) {

        loop lvCtrl.GetCount() {

            lvCtrl.Modify(A_Index, checkState ? "+Check" : "-Check")

        }

    }



    SaveAppConflictRule(confGui, comboTrig, lvCtrl, actionType) {

        trigVal := Trim(comboTrig.Text)

        if (trigVal = "")

            try trigVal := Trim(ControlGetText(comboTrig.Hwnd))



        if (trigVal = "") {

            this.IsDialogActive := true

            MsgBox("Please select or enter a trigger process (.exe).", "Input Missing", 48)

            this.IsDialogActive := false

            return

        }



        if !RegExMatch(trigVal, "i)\.exe$")

            trigVal .= ".exe"



        targetList := []

        row := 0

        while (row := lvCtrl.GetNext(row, "C")) {

            tName := lvCtrl.GetText(row, 1)

            if (StrCompare(tName, trigVal, false) != 0)

                targetList.Push(tName)

        }



        if (targetList.Length = 0) {

            this.IsDialogActive := true

            MsgBox("Please check at least one target program to apply the action to.", "No Target Selected", 48)

            this.IsDialogActive := false

            return

        }



        updated := false

        for idx, r in this.AppConflictRules {

            if (StrCompare(r.trigger, trigVal, false) == 0 && StrCompare(r.action, actionType, false) == 0) {

                r.targets := targetList

                updated := true

                break

            }

        }

        if (!updated)

            this.AppConflictRules.Push({trigger: trigVal, targets: targetList, action: actionType})



        this.SaveSettings()



        if (this.LvAppConflict) {

            this.LvAppConflict.Delete()

            for rule in this.AppConflictRules {

                tCombined := ""

                for t in rule.targets

                    tCombined .= (tCombined = "" ? "" : ", ") t

                actDisp := (rule.action = "Suspend") ? "Suspend" : (rule.action = "CloseOnly" ? "Close Only" : "Close & Reopen")

                this.LvAppConflict.Add(, rule.trigger, actDisp, tCombined)

            }

        }



        this.ShowStatus("App Blocker rule added for " trigVal, 3000, "success")

        confGui.Destroy()

    }



    OnRemoveAppConflictRuleClick() {

        row := this.LvAppConflict.GetNext(0)

        if (row == 0)

            return



        trigVal := this.LvAppConflict.GetText(row, 1)

        actDisp := this.LvAppConflict.GetText(row, 2)

        actInternal := (actDisp = "Suspend") ? "Suspend" : (actDisp = "Close Only" ? "CloseOnly" : "CloseReopen")



        for idx, r in this.AppConflictRules {

            if (StrCompare(r.trigger, trigVal, false) == 0 && (r.action = actInternal || (actInternal = "CloseReopen" && r.action = "Close"))) {

                this.AppConflictRules.RemoveAt(idx)

                break

            }

        }

        this.SaveSettings()

        this.LvAppConflict.Delete(row)

        this.ShowStatus("Removed App Blocker rule", 3000, "kill")

    }



    ; ==============================================================================

    ; Shortcuts Window

    ; ==============================================================================

    OpenShortcutsWindow() {
        this.IsHelpOpen := true
        if (this.HelpGui && WinExist("ahk_id " this.HelpGui.Hwnd)) {
            this.PopulateShortcutControls()
            local _hm := this.GetOpenMonitorMode()
            local _hwa := MMP_GetTargetWorkArea(_hm = "screen2" ? "Screen 2" : (_hm = "screen1" ? "Screen 1" : "Mouse Monitor"))
            WinGetPos(, , &_hw, &_hh, "ahk_id " this.HelpGui.Hwnd)
            if (_hw > 100 && _hh > 100) {
                local _hx := _hwa.l + Floor((_hwa.r - _hwa.l - _hw) / 2)
                local _hy := _hwa.t + Floor((_hwa.b - _hwa.t - _hh) / 2)
                this.HelpGui.Show("x" _hx " y" _hy)
            } else {
                this.HelpGui.Show()
            }
            this.ApplySolidDarkTheme(this.HelpGui)
            if (this.HelpCloseBtn)
                this.HelpCloseBtn.Focus()
            return
        }

        local winW := 820
        local winH := 540

        this.HelpGui := Gui("+Owner" this.MainGui.Hwnd " +Resize +MaximizeBox +MinSize740x520", "AHK Manager — Shortcuts")
        this.HelpGui.BackColor := "121216"
        this.HelpGui.SetFont("s9", "Segoe UI")
        this.HelpGui.OnEvent("Close", (*) => this.CloseShortcutsWindow())
        this.HelpGui.OnEvent("Escape", (*) => this.CloseShortcutsWindow())
        this.HelpGui.OnEvent("Size", this.OnHelpGuiSize.Bind(this))

        ; Top Header Bar
        this.HelpHdrBg := this.HelpGui.AddText("x0 y0 w" winW " h56 Background18181e")
        local hdrTitle := this.HelpGui.AddText("x18 y8 w460 h22 c00dd77 BackgroundTrans", "Manager Shortcuts")
        hdrTitle.SetFont("s12 Bold", "Segoe UI")
        this.HelpHdrSub := this.HelpGui.AddText("x18 y31 w" (winW - 36) " h18 c888899 BackgroundTrans", "Configure AHK Manager keyboard shortcuts and hotkeys.")
        this.HelpHdrSub.SetFont("s8", "Segoe UI")
        this.HelpTabDivider := this.HelpGui.AddText("x0 y56 w" winW " h1 Background262632")

        this.HelpTab1Ctrls := []
        this.HelpTab2Ctrls := []
        this.ShortcutCtrls := Map()

        ; Manager Shortcuts (Clean 2-Column Layout — 8 rows per column)
        local leftKeys := ["ReloadSingle", "ReloadAll", "SuspendSingle", "SuspendAll", "KillSingle", "KillAll", "EditScript", "OpenGui"]
        local rightKeys := ["Refresh", "FocusSearch", "Settings", "Help", "NewScript", "ScriptInfo", "LaunchScript", "ToggleManager"]

        local labelLookup := Map()
        for item in this.ShortcutLabels
            labelLookup[item.key] := item.label

        this.HelpGrpLeft := this.HelpGui.AddGroupBox("x16 y72 w384 h404 c00dd77", "Script Controls")
        this.HelpGrpLeft.SetFont("s9 Bold", "Segoe UI")
        this.HelpTab1Ctrls.Push(this.HelpGrpLeft)

        this.HelpGrpRight := this.HelpGui.AddGroupBox("x416 y72 w388 h404 c00dd77", "Manager && Tools")
        this.HelpGrpRight.SetFont("s9 Bold", "Segoe UI")
        this.HelpTab1Ctrls.Push(this.HelpGrpRight)

        this.HelpTab1LeftRows := []
        this.HelpTab1RightRows := []

        local yL := 102
        for k in leftKeys {
            local lblTxt := StrReplace(labelLookup.Has(k) ? labelLookup[k] : (k ":"), "&", "&&")
            local tCtrl := this.HelpGui.AddText("x30 y" (yL + 3) " w164 h22 cD8D8E4 BackgroundTrans", lblTxt)
            tCtrl.SetFont("s9", "Segoe UI")
            local curVal := this.CurrentShortcuts.Has(k) ? this.CurrentShortcuts[k] : ""
            local hkCtrl := this.HelpGui.AddHotkey("x200 y" yL " w180 h24", curVal)
            this.ShortcutCtrls[k] := hkCtrl
            this.HelpTab1Ctrls.Push(tCtrl, hkCtrl)
            this.HelpTab1LeftRows.Push({lbl: tCtrl, hk: hkCtrl, y: yL})
            yL += 45
        }

        local yR := 102
        for k in rightKeys {
            local lblTxt := StrReplace(labelLookup.Has(k) ? labelLookup[k] : (k ":"), "&", "&&")
            local tCtrl := this.HelpGui.AddText("x430 y" (yR + 3) " w168 h22 cD8D8E4 BackgroundTrans", lblTxt)
            tCtrl.SetFont("s9", "Segoe UI")
            local curVal := this.CurrentShortcuts.Has(k) ? this.CurrentShortcuts[k] : ""
            local hkCtrl := this.HelpGui.AddHotkey("x604 y" yR " w180 h24", curVal)
            this.ShortcutCtrls[k] := hkCtrl
            this.HelpTab1Ctrls.Push(tCtrl, hkCtrl)
            this.HelpTab1RightRows.Push({lbl: tCtrl, hk: hkCtrl, y: yR})
            yR += 45
        }

        this.HelpBtnSave := this.HelpGui.AddButton("x16 y" (winH - 50) " w160 h34 -0x10000", "Save Shortcuts")
        this.HelpBtnSave.SetFont("s9 Bold", "Segoe UI")
        this.HelpBtnSave.OnEvent("Click", this.OnSaveShortcutsClick.Bind(this))
        this.HelpTab1Ctrls.Push(this.HelpBtnSave)

        this.HelpBtnReset := this.HelpGui.AddButton("x186 y" (winH - 50) " w160 h34 -0x10000", "Reset Defaults")
        this.HelpBtnReset.SetFont("s9 Bold", "Segoe UI")
        this.HelpBtnReset.OnEvent("Click", this.OnResetShortcutsClick.Bind(this))
        this.HelpTab1Ctrls.Push(this.HelpBtnReset)

        ; Shared Close Button
        this.HelpCloseBtn := this.HelpGui.AddButton("x" (winW - 176) " y" (winH - 50) " w160 h34 -0x10000", "Close")
        this.HelpCloseBtn.SetFont("s9 Bold", "Segoe UI")
        this.HelpCloseBtn.OnEvent("Click", (*) => this.CloseShortcutsWindow())

        local _hm := this.GetOpenMonitorMode()
        local _hwa := MMP_GetTargetWorkArea(_hm = "screen2" ? "Screen 2" : (_hm = "screen1" ? "Screen 1" : "Mouse Monitor"))
        local _hx := _hwa.l + Floor((_hwa.r - _hwa.l - winW) / 2)
        local _hy := _hwa.t + Floor((_hwa.b - _hwa.t - winH) / 2)
        this.HelpGui.Show("x" _hx " y" _hy " w" winW " h" winH)
        this.ApplySolidDarkTheme(this.HelpGui)
        this.HelpCloseBtn.Focus()
    }

    OnHelpGuiSize(GuiObj, MinMax, W, H) {
        if (MinMax = -1 || W < 400 || H < 300)
            return
        try {
            this.HelpHdrBg.Move(0, 0, W, 56)
            this.HelpHdrSub.Move(18, 31, Max(200, W - 36), 18)
            this.HelpTabDivider.Move(0, 56, W, 1)

            local btnY := H - 50
            this.HelpCloseBtn.Move(W - 176, btnY, 160, 34)

            local halfW := Floor((W - 48) / 2)
            local rightX := 16 + halfW + 16
            local rightW := W - (32 + halfW + 16)
            local grpH := Max(380, H - 136)
            this.HelpGrpLeft.Move(16, 72, halfW, grpH)
            this.HelpGrpRight.Move(rightX, 72, rightW, grpH)
            this.HelpGrpLeft.Redraw()
            this.HelpGrpRight.Redraw()
            local leftLblW := 164
            local leftHkW := Max(150, Min(280, halfW - leftLblW - 34))
            if (this.HasOwnProp("HelpTab1LeftRows") && IsObject(this.HelpTab1LeftRows)) {
                for rowObj in this.HelpTab1LeftRows {
                    rowObj.lbl.Move(30, rowObj.y + 3, leftLblW, 22)
                    rowObj.hk.Move(30 + leftLblW + 6, rowObj.y, leftHkW, 24)
                    rowObj.lbl.Redraw()
                }
            }
            local rightLblW := 168
            local rightHkW := Max(150, Min(280, rightW - rightLblW - 34))
            if (this.HasOwnProp("HelpTab1RightRows") && IsObject(this.HelpTab1RightRows)) {
                for rowObj in this.HelpTab1RightRows {
                    rowObj.lbl.Move(rightX + 14, rowObj.y + 3, rightLblW, 22)
                    rowObj.hk.Move(rightX + 14 + rightLblW + 6, rowObj.y, rightHkW, 24)
                    rowObj.lbl.Redraw()
                }
            }
            this.HelpBtnSave.Move(16, btnY, 160, 34)
            this.HelpBtnReset.Move(186, btnY, 160, 34)
            this.HelpHdrSub.Redraw()
        }
    }

    SwitchHelpTab(tabNum) {
        this.HelpActiveTab := 1
    }













    CloseShortcutsWindow() {
        this.IsHelpOpen := false
        if this.HelpGui
            this.HelpGui.Hide()
    }

    PopulateShortcutControls() {
        for key, ctrl in this.ShortcutCtrls {
            if this.CurrentShortcuts.Has(key)
                ctrl.Value := this.CurrentShortcuts[key]
        }
    }

    OnSaveShortcutsClick(*) {
        for key, ctrl in this.ShortcutCtrls {
            this.CurrentShortcuts[key] := ctrl.Value
        }
        this.SaveShortcuts()
        this.RegisterAllHotkeys()
        this.ShowStatus("Shortcuts saved and applied successfully!", 3000, "success")
        this.CloseShortcutsWindow()
    }

    OnResetShortcutsClick(*) {
        this.CurrentShortcuts := this.DefaultShortcuts.Clone()
        this.PopulateShortcutControls()
        this.SaveShortcuts()
        this.RegisterAllHotkeys()
        this.ShowStatus("Shortcuts reset to default!", 3000, "warning")
    }

    FindScriptItemByName(scriptName) {
        for item in this.AllScripts {
            if (StrCompare(item["name"], scriptName, false) == 0 || StrCompare(item["path"], scriptName, false) == 0)
                return item
            if (item.Has("children")) {
                for ch in item["children"] {
                    if (StrCompare(ch["name"], scriptName, false) == 0 || StrCompare(ch["path"], scriptName, false) == 0)
                        return ch
                }
            }
        }
        return ""
    }

    OnToggleAutoPauseFocusOnly(isOn) {
        this.AutoPauseFocusOnly := isOn ? true : false
        this.SaveSettings()
        this.ShowStatus(this.AutoPauseFocusOnly
            ? "Auto-Pause: Focus-only mode ON (Reload on Alt+Tab, Suspend on return)"
            : "Auto-Pause: Process mode ON (Paused while app is open)", 3000, "info")
        SetTimer(() => this.WatchProcessRules(), -60)
    }

    GetExeNameFromPidSafe(pid) {
        if (!pid)
            return ""
        local hProc := DllCall("OpenProcess", "UInt", 0x1000, "Int", 0, "UInt", pid, "Ptr") ; PROCESS_QUERY_LIMITED_INFORMATION
        if (!hProc)
            return ""
        local buf := Buffer(1024, 0)
        local sz := 512
        local ok := DllCall("QueryFullProcessImageNameW", "Ptr", hProc, "UInt", 0, "Ptr", buf, "UInt*", &sz)
        DllCall("CloseHandle", "Ptr", hProc)
        if (!ok || sz <= 0)
            return ""
        local fullPath := StrGet(buf, sz, "UTF-16")
        SplitPath(fullPath, &fileName)
        return fileName
    }

    GetForegroundExeName() {
        local fgHwnd := DllCall("GetForegroundWindow", "Ptr")
        if (!fgHwnd)
            return ""
        local pid := 0
        DllCall("GetWindowThreadProcessId", "Ptr", fgHwnd, "UInt*", &pid)
        local exe := this.GetExeNameFromPidSafe(pid)
        if (exe = "") {
            try exe := WinGetProcessName("ahk_id " fgHwnd)
        }
        ; For UWP / Microsoft Store apps hosted by ApplicationFrameHost.exe (e.g. RecallNex), inspect child CoreWindow!
        if (StrCompare(exe, "ApplicationFrameHost.exe", false) == 0) {
            local childHwnd := DllCall("FindWindowExW", "Ptr", fgHwnd, "Ptr", 0, "WStr", "Windows.UI.Core.CoreWindow", "Ptr", 0, "Ptr")
            if (childHwnd) {
                local cPid := 0
                DllCall("GetWindowThreadProcessId", "Ptr", childHwnd, "UInt*", &cPid)
                if (cPid && cPid != pid) {
                    local cExe := this.GetExeNameFromPidSafe(cPid)
                    if (cExe != "")
                        return cExe
                }
            }
        }
        return exe
    }

    FindLiveScriptHwnd(scriptName, item := "") {
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        local foundHwnd := 0
        try {
            if (IsObject(item)) {
                local cachedId := item.Has("id") ? item["id"] : (item.Has("parentId") ? item["parentId"] : 0)
                if (cachedId && WinExist("ahk_id " cachedId)) {
                    foundHwnd := cachedId
                }
            }
            if (!foundHwnd) {
                ; Live scan AutoHotkey hidden main windows so we NEVER miss a script after Reload!
                local wantLower := StrLower(Trim(scriptName))
                for hwnd in WinGetList("ahk_class AutoHotkey") {
                    local title := ""
                    try title := WinGetTitle("ahk_id " hwnd)
                    if (title = "")
                        continue
                    local pathOnly := RegExReplace(title, "\s+-\s+AutoHotkey.*$")
                    SplitPath(pathOnly, &fName)
                    if (StrLower(fName) == wantLower || StrLower(pathOnly) == wantLower) {
                        if (IsObject(item) && item.Has("id"))
                            item["id"] := hwnd
                        foundHwnd := hwnd
                        break
                    }
                }
            }
        } finally {
            DetectHiddenWindows(prevDHW)
        }
        return foundHwnd
    }

    IsAutoPauseRuleActive(exeName, activeExe := "") {
        if (this.AutoPauseFocusOnly) {
            if (activeExe = "")
                activeExe := this.GetForegroundExeName()
            return (activeExe != "" && StrCompare(activeExe, exeName, false) == 0)
        }
        return ProcessExist(exeName) ? true : false
    }

    IsScriptBlockedByAnotherAutoPause(scriptName, ignoreExe, activeExe := "") {
        for rule in this.AutoProcessRules {
            if (StrCompare(rule.exe, ignoreExe, false) == 0)
                continue
            if (!this.IsAutoPauseRuleActive(rule.exe, activeExe))
                continue
            for s in rule.scripts {
                if (StrCompare(s, scriptName, false) == 0)
                    return true
            }
        }
        return false
    }

    IsExceptionNeededByAnotherAutoPause(exName, ignoreExe, activeExe := "") {
        for rule in this.AutoProcessRules {
            if (StrCompare(rule.exe, ignoreExe, false) == 0)
                continue
            if (!this.IsAutoPauseRuleActive(rule.exe, activeExe))
                continue
            if (rule.HasProp("exceptions") && IsObject(rule.exceptions)) {
                for ex in rule.exceptions {
                    if (StrCompare(ex, exName, false) == 0)
                        return true
                }
            }
        }
        return false
    }

    IsTempAutoPauseExceptionPath(scriptPath) {
        if (scriptPath = "" || this.AutoPauseTempExceptions.Count == 0)
            return false
        for _, exArr in this.AutoPauseTempExceptions {
            for exObj in exArr {
                if (StrCompare(exObj.path, scriptPath, false) == 0)
                    return true
            }
        }
        return false
    }

    ApplySelectiveMasterAutoPause(masterPath, exceptionsArr) {
        if (masterPath = "" || !FileExist(masterPath))
            return false
        local exMap := Map()
        for exName in exceptionsArr {
            local cleanEx := Trim(RegExReplace(exName, "i)\s*\[GUI\]$"))
            if (cleanEx != "")
                exMap[StrLower(cleanEx)] := true
        }

        SplitPath(masterPath, , &mDir)
        try {
            local content := FileRead(masterPath, "UTF-8")
            local outLines := []
            local changed := false

            for rawLine in StrSplit(content, "`n", "`r") {
                local tr := Trim(rawLine)
                ; If already tagged with [AHK_AUTOPAUSE], normalize first
                local wasAutoPaused := false
                local baseLine := rawLine
                if RegExMatch(tr, "i)^;\s*\[AHK_AUTOPAUSE\]\s*(.+)$", &am) {
                    wasAutoPaused := true
                    baseLine := am[1]
                    tr := Trim(baseLine)
                }

                ; Keep manually suspended [AHK_SUSPENDED] lines completely untouched!
                if RegExMatch(tr, "i)^;\s*\[AHK_SUSPENDED\]") {
                    outLines.Push(rawLine)
                    continue
                }

                local trNoComment := Trim(RegExReplace(tr, "\s+;.*$"))
                if RegExMatch(trNoComment, "i)^#Include(?:Again)?\s+(?:\*i\s+)?[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                    local incPath := Trim(m[1])
                    local resolved := incPath
                    if !RegExMatch(incPath, "^[A-Za-z]:\\")
                        resolved := mDir "\" incPath
                    SplitPath(resolved, &incFileName)
                    local isExcepted := exMap.Has(StrLower(incFileName)) || exMap.Has(StrLower(resolved))
                    if (isExcepted) {
                        if (wasAutoPaused)
                            changed := true
                        outLines.Push(baseLine)
                    } else {
                        if (!wasAutoPaused)
                            changed := true
                        outLines.Push("; [AHK_AUTOPAUSE] " tr)
                    }
                    continue
                }
                outLines.Push(rawLine)
            }

            if (!changed)
                return false

            ; Wait until modifier keys are released so reloading Master NEVER drops a KeyUp and sticks keys!
            this.WaitModifiersUpSafe(350)

            this.SuppressAutoReloadUntil := A_TickCount + 3500
            local outText := ""
            for idx, l in outLines
                outText .= (idx > 1 ? "`r`n" : "") l
            local f := FileOpen(masterPath, "w", "UTF-8")
            f.Write(outText)
            f.Close()
            try this.FileModTimes[StrLower(masterPath)] := this.GetFileChangeSig(masterPath)
            this.SafeReloadScriptByPath(masterPath)
            return true
        }
        return false
    }

    WaitModifiersUpSafe(maxWaitMs := 350) {
        local deadline := A_TickCount + maxWaitMs
        while (A_TickCount < deadline) {
            if (!GetKeyState("Alt", "P") && !GetKeyState("Ctrl", "P") && !GetKeyState("Shift", "P") && !GetKeyState("LWin", "P") && !GetKeyState("RWin", "P"))
                break
            Sleep(15)
        }
    }

    ReleaseStuckModifiers() {
        try {
            if (!GetKeyState("LAlt", "P"))
                Send("{LAlt Up}")
            if (!GetKeyState("RAlt", "P"))
                Send("{RAlt Up}")
            if (!GetKeyState("LCtrl", "P"))
                Send("{LCtrl Up}")
            if (!GetKeyState("RCtrl", "P"))
                Send("{RCtrl Up}")
            if (!GetKeyState("LShift", "P"))
                Send("{LShift Up}")
            if (!GetKeyState("RShift", "P"))
                Send("{RShift Up}")
        }
    }

    RestoreOrphanedAutoPauseMasters() {
        for item in this.AllScripts {
            if (item.Has("isMaster") && item["isMaster"] && item.Has("path")) {
                local mPath := item["path"]
                if (FileExist(mPath)) {
                    local raw := ""
                    try raw := FileRead(mPath, "UTF-8")
                    if (InStr(raw, "[AHK_AUTOPAUSE]")) {
                        ; Only restore if no Auto-Pause rule is currently active
                        local anyActive := false
                        for rule in this.AutoProcessRules {
                            if (this.IsAutoPauseRuleActive(rule.exe)) {
                                anyActive := true
                                break
                            }
                        }
                        if (!anyActive)
                            this.RestoreSelectiveMasterAutoPause(mPath)
                    }
                }
            }
        }
    }

    RestoreSelectiveMasterAutoPause(masterPath) {
        if (masterPath = "" || !FileExist(masterPath))
            return false
        try {
            local content := FileRead(masterPath, "UTF-8")
            if !InStr(content, "[AHK_AUTOPAUSE]")
                return false
            local outLines := []
            local changed := false
            for rawLine in StrSplit(content, "`n", "`r") {
                local tr := Trim(rawLine)
                if RegExMatch(tr, "i)^;\s*\[AHK_AUTOPAUSE\]\s*(.+)$", &am) {
                    outLines.Push(am[1])
                    changed := true
                } else {
                    outLines.Push(rawLine)
                }
            }
            if (!changed)
                return false

            this.WaitModifiersUpSafe(350)

            this.SuppressAutoReloadUntil := A_TickCount + 3500
            local outText := ""
            for idx, l in outLines
                outText .= (idx > 1 ? "`r`n" : "") l
            local f := FileOpen(masterPath, "w", "UTF-8")
            f.Write(outText)
            f.Close()
            try this.FileModTimes[StrLower(masterPath)] := this.GetFileChangeSig(masterPath)
            this.SafeReloadScriptByPath(masterPath)
            return true
        }
        return false
    }

    StopAutoPauseTempExceptions(exeName, activeExe := "") {
        local key := StrLower(exeName)
        if (!this.AutoPauseTempExceptions.Has(key))
            return 0
        local restored := 0
        for mPath in this.AutoPauseTempExceptions[key] {
            if (this.RestoreSelectiveMasterAutoPause(mPath))
                restored++
        }
        this.AutoPauseTempExceptions.Delete(key)
        return restored
    }

    WatchProcessRules() {
        if (this.IsProcessing)
            return

        local activeExe := ""
        if (this.AutoPauseFocusOnly) {
            ; Ignore transient Alt+Tab overlay / Task Switching window so Master never reloads mid-Alt+Tab!
            try {
                local fgCls := WinGetClass("A")
                if (fgCls = "MultitaskingViewFrame" || fgCls = "TaskSwitcherWnd" || fgCls = "XamlExplorerHostIslandWindow")
                    return
            }
            activeExe := this.GetForegroundExeName()
        }

        local stateChanged := false
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)

        for rule in this.AutoProcessRules {
            local exeName := rule.exe
            local hasExceptions := (rule.HasProp("exceptions") && IsObject(rule.exceptions) && rule.exceptions.Length > 0)
            ; Rules with Master Exceptions use Process Mode (launch/exit ONCE) so Master NEVER reloads on Alt+Tab!
            local isRunning := hasExceptions ? (ProcessExist(exeName) ? true : false) : this.IsAutoPauseRuleActive(exeName, activeExe)
            local wasRunning := this.ProcessStateMap.Has(exeName) ? this.ProcessStateMap[exeName] : false

            ; For Selective Master Auto-Pause (which reloads Master), debounce 550ms & skip while Alt/Ctrl/Shift is held
            if (hasExceptions && (isRunning != wasRunning)) {
                if (GetKeyState("Alt", "P") || GetKeyState("Ctrl", "P") || GetKeyState("Shift", "P"))
                    continue
                local pKey := StrLower(exeName)
                local wantStr := isRunning ? "ON" : "OFF"
                if (!this.AutoPausePendingState.Has(pKey) || this.AutoPausePendingState[pKey].want != wantStr) {
                    this.AutoPausePendingState[pKey] := {want: wantStr, since: A_TickCount}
                    continue
                }
                if ((A_TickCount - this.AutoPausePendingState[pKey].since) < 550)
                    continue
                this.AutoPausePendingState.Delete(pKey)
            } else if (hasExceptions) {
                local pKeyClr := StrLower(exeName)
                if (this.AutoPausePendingState.Has(pKeyClr))
                    this.AutoPausePendingState.Delete(pKeyClr)
            }

            if (isRunning && !wasRunning) {
                local seenHwnds := Map()
                local pausedAny := false
                local missedAny := false
                local key := StrLower(exeName)
                local selectiveMasters := []

                for scriptName in rule.scripts {
                    local item := this.FindScriptItemByName(scriptName)
                    local targetId := this.FindLiveScriptHwnd(scriptName, item)
                    if (!targetId) {
                        missedAny := true
                        continue
                    }
                    if (seenHwnds.Has(targetId))
                        continue
                    seenHwnds[targetId] := true

                    local itemPath := IsObject(item) ? item["path"] : scriptName
                    local isMasterItem := IsObject(item) && item.Has("isMaster") && item["isMaster"]

                    if (isMasterItem && hasExceptions) {
                        if (this.IsScriptSuspended(targetId, itemPath)) {
                            PostMessage(0x111, 65404, 0,, "ahk_id " targetId)
                            this.SuspendedScripts[itemPath] := false
                            this.AutoSuspendedMap[itemPath] := false
                        }
                        if (this.ApplySelectiveMasterAutoPause(itemPath, rule.exceptions)) {
                            selectiveMasters.Push(itemPath)
                            pausedAny := true
                            stateChanged := true
                        } else {
                            selectiveMasters.Push(itemPath)
                        }
                    } else {
                        local isSuspended := this.IsScriptSuspended(targetId, itemPath)
                        if (!isSuspended) {
                            PostMessage(0x111, 65404, 0,, "ahk_id " targetId) ; ID_FILE_SUSPEND
                            this.SuspendedScripts[itemPath] := true
                            this.AutoSuspendedMap[itemPath] := true
                            pausedAny := true
                            stateChanged := true
                        } else {
                            this.AutoSuspendedMap[itemPath] := true
                        }
                    }
                }

                if (selectiveMasters.Length > 0)
                    this.AutoPauseTempExceptions[key] := selectiveMasters

                if (!missedAny || pausedAny || selectiveMasters.Length > 0)
                    this.ProcessStateMap[exeName] := true
                if (pausedAny) {
                    local exNote := (hasExceptions && selectiveMasters.Length > 0) ? (" (" rule.exceptions.Length " exception(s) active)") : ""
                    this.ShowStatus((this.AutoPauseFocusOnly ? "Focused: " : "Target detected: ") exeName " (Auto-Paused" exNote ")", 2800, "suspend")
                }
            }
            else if (!isRunning && wasRunning) {
                local restoredSel := this.StopAutoPauseTempExceptions(exeName, activeExe)
                if (restoredSel > 0)
                    stateChanged := true

                local seenHwnds := Map()
                local reloadedAny := false
                for scriptName in rule.scripts {
                    if this.IsScriptBlockedByAnotherAutoPause(scriptName, exeName, activeExe)
                        continue

                    local item := this.FindScriptItemByName(scriptName)
                    local targetId := this.FindLiveScriptHwnd(scriptName, item)
                    if (!targetId || seenHwnds.Has(targetId))
                        continue
                    seenHwnds[targetId] := true

                    local itemPath := IsObject(item) ? item["path"] : scriptName
                    local currentlySusp := this.IsScriptSuspended(targetId, itemPath)
                    if (currentlySusp) {
                        PostMessage(0x111, 65404, 0,, "ahk_id " targetId) ; ID_FILE_SUSPEND (Unsuspend)
                        this.SuspendedScripts[itemPath] := false
                        this.AutoSuspendedMap[itemPath] := false
                        if (IsObject(item) && item.Has("children")) {
                            for ch in item["children"] {
                                if !(ch.Has("indivSuspended") && ch["indivSuspended"])
                                    this.SuspendedScripts[ch["path"]] := false
                                this.AutoSuspendedMap[ch["path"]] := false
                            }
                        }
                        reloadedAny := true
                        stateChanged := true
                    }
                }
                this.ProcessStateMap[exeName] := false
                if (reloadedAny || restoredSel > 0)
                    this.ShowStatus((this.AutoPauseFocusOnly ? "Switched away from: " : "Target closed: ") exeName " (Resumed)", 2500, "success")
            }
        }

        DetectHiddenWindows(prevDHW)

        if (stateChanged) {
            this.RestoreSystemCursor()
            SetTimer(() => this.RestoreSystemCursor(), -350)
            SetTimer(() => this.RefreshScripts(), -850)
        }
    }

    ; ==============================================================================

    ; Core Actions & Master Script Support

    ; ==============================================================================

    EditManagerScript() {
        if (this.GuardLockMode())
            return

        try {

            Run('"' this.EditorPath '" "' A_ScriptFullPath '"')

            this.ShowStatus("Opening AHK Manager in editor...", 2500, "success")

        } catch {

            this.ShowStatus("Failed to open manager script", 3000, "warning")

        }

    }



    CheckHasGui(filePath) {
        if !FileExist(filePath)
            return false
        try {
            local content := FileRead(filePath, "UTF-8")
            ; Strip comment-only lines so commented-out examples don't trigger false positives
            local codeOnly := RegExReplace(content, "m)^\s*;.*$", "")
            if RegExMatch(codeOnly, "i)\bGui\s*\(") {
                ; Confirm it has interactive controls or GUI callbacks (not just a passive OSD toast)
                if RegExMatch(codeOnly, "i)(?:\.Add(?:Button|Edit|Checkbox|Radio|DDL|DropDownList|ComboBox|Slider|ListView|ListBox|Hotkey|Tab|Progress|UpDown)\s*\(|\.Add\s*\(\s*[\x22\x27](?:Button|Edit|Checkbox|Radio|DDL|DropDownList|ComboBox|Slider|ListView|ListBox|Hotkey|Tab|Progress|UpDown)[\x22\x27]|\.OnEvent\s*\(\s*[\x22\x27](?:Click|Change|DoubleClick)[\x22\x27]|ShowGui|OpenGui|OpenSettingsGui|ToggleSettingsGui|GuiHotkey)")
                    return true
            }
            if RegExMatch(codeOnly, "i)Global\s+\w*GuiHotkey\s*:=")
                return true
            if RegExMatch(codeOnly, "i)Hotkey\s*\(\s*[\x22\x27][^\x22\x27]+[\x22\x27]\s*,\s*(?:\(\*\)\s*=>\s*)?(?:this\.)?\w*(?:Show|Open|Toggle)\w*Gui")
                return true
        }
        return false
    }

    GetGuiHotkey(filePath, parentPath := "") {
        if !FileExist(filePath)
            return ""
        try {
            local content := FileRead(filePath, "UTF-8")
            SplitPath(filePath, , &sDir)
            local searchDirs := [sDir]
            if (parentPath != "") {
                SplitPath(parentPath, , &pDir)
                if (pDir != "" && StrCompare(pDir, sDir, false) != 0)
                    searchDirs.Push(pDir)
            } else {
                ; Also check immediate parent folder in case script is inside a "Master Scripts" subfolder
                SplitPath(sDir, , &upDir)
                if (upDir != "" && StrCompare(upDir, sDir, false) != 0)
                    searchDirs.Push(upDir)
            }

            ; 1. Check saved INI override if script uses a Settings INI (e.g. SoundOutput_Settings.ini / MediaControls_Settings.ini)
            if RegExMatch(content, "i)[\x22\x27]\\?([\w\-]+_Settings\.ini)[\x22\x27]", &iniM) {
                for dirCand in searchDirs {
                    local iniFile := dirCand "\" iniM[1]
                    if FileExist(iniFile) {
                        for sec in ["General", "Hotkeys", "Settings"] {
                            for keyName in ["Hotkey", "OpenGui", "GuiHotkey", "ToggleHotkey"] {
                                local v := ""
                                try v := Trim(IniRead(iniFile, sec, keyName, ""))
                                if (v != "")
                                    return v
                            }
                        }
                    }
                }
            }

            ; 2a. Any prefixed/named *GuiHotkey variable FIRST (e.g. Global Net_CurrentGuiHotkey := "^!r")
            if RegExMatch(content, "i)(?:Global|static)\s+\w*GuiHotkey\s*:=\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]", &m)
                return m[1]

            ; 2b. Generic DefaultHotkey / CurrentHotkey / Hotkey := "..."
            if RegExMatch(content, "i)(?:Global|static)\s+(?:Default|Current)?Hotkey\s*:=\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]", &m)
                return m[1]

            ; 3. Hotkey("...", ShowGui / OpenSettingsGui / ToggleSettingsGui / TogglePopup / ShowMainWindow) — strictly GUI openers only!
            if RegExMatch(content, "i)Hotkey\s*\(\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]\s*,\s*(?:\(\*\)\s*=>\s*)?(?:[\w\.]+\.)?\w*(?:Show|Open|Toggle)\w*(?:Gui|Popup|Window|Main|Settings|Panel|Flyout)\s*(?:\(|,)", &m) {
                if !RegExMatch(m[1], "i)^[~\$\*]*(?:LWin|RWin|#x|#r|#e|#d|#l|Escape|Enter|Space)$")
                    return m[1]
            }

            ; 4. Map entry like "OpenGui", "^!s" or "GuiHotkey", "^!a"
            if RegExMatch(content, "i)[\x22\x27](?:OpenGui|GuiHotkey|ToggleGui)[\x22\x27]\s*,\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]", &m)
                return m[1]

            ; 5. IniRead default fallback for OpenGui / Hotkey
            if RegExMatch(content, "i)IniRead\s*\([^,]+,\s*[\x22\x27][^\x22\x27]+[\x22\x27]\s*,\s*[\x22\x27](?:OpenGui|GuiHotkey|Hotkey|ToggleHotkey)[\x22\x27]\s*,\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]", &m)
                return m[1]

            ; 6. Static hotkey line (e.g. ^!a:: or #h::) whose body opens/toggles a GUI
            local lines := StrSplit(content, "`n", "`r")
            for idx, ln in lines {
                local t := Trim(RegExReplace(ln, "\s+;.*$"))
                if (t = "" || SubStr(t, 1, 1) = ";")
                    continue
                if RegExMatch(t, "^([^\s:;]+)::(.*)$", &hkM) {
                    local rawKey := hkM[1]
                    if RegExMatch(rawKey, "i)^(if|else|for|while|loop|switch|case|default|try|catch|finally|return|class|[~\$\*]*(?:LWin|RWin|#x|#r|#e|#d|#l|Escape|Enter|Space))$")
                        continue
                    local block := hkM[2]
                    loop Min(14, lines.Length - idx) {
                        local nxt := Trim(RegExReplace(lines[idx + A_Index], "\s+;.*$"))
                        if (nxt = "" || SubStr(nxt, 1, 1) = ";")
                            continue
                        if (RegExMatch(nxt, "^[^\s:;]+::"))
                            break
                        block .= " " nxt
                    }
                    if RegExMatch(block, "i)(?:ShowGui|OpenGui|ToggleGui|OpenSettingsGui|ToggleSettingsGui|TogglePopup|\.Show\s*\(|\bGui\s*\()")
                        return rawKey
                }
            }
        }
        return ""
    }



    GetIncludedScripts(masterPath) {

        children := []

        if !FileExist(masterPath)

            return children

            

        SplitPath(masterPath, &masterFileName, &masterDir, , &masterNameNoExt)

        seenMap := Map()



        try {

            content := FileRead(masterPath, "UTF-8")

            for line in StrSplit(content, "`n", "`r") {

                line := Trim(line)

                local isIndivSusp := false
                local checkLine := line
                if RegExMatch(checkLine, "i)^;\s*\[(?:AHK_SUSPENDED|AHK_AUTOPAUSE)\]\s*(.+)$", &sm) {
                    isIndivSusp := true
                    checkLine := Trim(sm[1])
                }

                if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {

                    incPath := Trim(m[1])

                    fullPath := incPath

                    if !RegExMatch(incPath, "^[A-Za-z]:\\")

                        fullPath := masterDir "\" incPath

                    if FileExist(fullPath) && StrCompare(fullPath, A_ScriptFullPath, false) != 0 && !RegExMatch(fullPath, "i)(?:^|\\)AHK_Manager[^\\]*\.ahk$") && !seenMap.Has(StrLower(fullPath)) {

                        SplitPath(fullPath, &childName)

                        seenMap[StrLower(fullPath)] := true

                        guiHk := this.GetGuiHotkey(fullPath, masterPath)

                        hasGui := (guiHk != "") && this.CheckHasGui(fullPath)

                        this.SuspendedScripts[fullPath] := isIndivSusp

                        childData := Map()

                        childData["name"] := childName

                        childData["path"] := fullPath

                        childData["parentPath"] := masterPath

                        childData["isChild"] := true

                        childData["indivSuspended"] := isIndivSusp

                        childData["hasGui"] := hasGui

                        childData["guiHk"] := guiHk

                        children.Push(childData)

                    }

                }

            }

        }



        candidateDirs := [

            masterDir "\Gaming Master Scripts",

            masterDir "\All Main Master Scripts",

            masterDir "\" masterNameNoExt " Scripts"

        ]



        for cDir in candidateDirs {

            if DirExist(cDir) {

                loop files cDir "\*.ahk" {

                    if StrCompare(A_LoopFileFullPath, A_ScriptFullPath, false) != 0 && StrCompare(A_LoopFileName, A_ScriptName, false) != 0 && !RegExMatch(A_LoopFileName, "i)^AHK_Manager.*\.ahk$") && !seenMap.Has(StrLower(A_LoopFileFullPath)) {

                        seenMap[StrLower(A_LoopFileFullPath)] := true

                        

                        guiHk := this.GetGuiHotkey(A_LoopFileFullPath, masterPath)

                        hasGui := (guiHk != "") && this.CheckHasGui(A_LoopFileFullPath)



                        this.SuspendedScripts[A_LoopFileFullPath] := false

                        childData := Map()

                        childData["name"] := A_LoopFileName

                        childData["path"] := A_LoopFileFullPath

                        childData["parentPath"] := masterPath

                        childData["isChild"] := true

                        childData["indivSuspended"] := false

                        childData["hasGui"] := hasGui

                        childData["guiHk"] := guiHk

                        children.Push(childData)

                    }

                }

            }

        }



        return children

    }



    GetRunningProcessList() {

        procs := Map()

        for hwnd in WinGetList() {

            try {

                if !WinGetTitle(hwnd)

                    continue

                pName := WinGetProcessName(hwnd)

                if (pName && StrLower(pName) != "explorer.exe" && !InStr(pName, "AutoHotkey") && StrLower(pName) != "searchhost.exe")

                    procs[pName] := true

            }

        }

        list := []

        for name, _ in procs

            list.Push(name)

        return list

    }



    ConvertHotkeyForSend(hk) {
        hk := Trim(hk)
        ; Strip hook/passthrough prefixes ($, ~, *) and directional modifier symbols (<, >)
        hk := RegExReplace(hk, "^[\$~\*]+")
        local mods := ""
        local s := hk
        loop {
            if (SubStr(s, 1, 2) = "<^" || SubStr(s, 1, 2) = ">^") {
                mods .= "^", s := SubStr(s, 3)
            } else if (SubStr(s, 1, 2) = "<!" || SubStr(s, 1, 2) = ">!") {
                mods .= "!", s := SubStr(s, 3)
            } else if (SubStr(s, 1, 2) = "<+" || SubStr(s, 1, 2) = ">+") {
                mods .= "+", s := SubStr(s, 3)
            } else if (SubStr(s, 1, 2) = "<#" || SubStr(s, 1, 2) = ">#") {
                mods .= "#", s := SubStr(s, 3)
            } else if (InStr("^!+#", SubStr(s, 1, 1))) {
                mods .= SubStr(s, 1, 1), s := SubStr(s, 2)
            } else {
                break
            }
        }
        s := Trim(s)
        ; Convert single ASCII letter/digit to layout-independent {vkXX} so it works in Arabic AND English layouts!
        if (StrLen(s) == 1) {
            local code := Ord(StrUpper(s))
            if ((code >= 65 && code <= 90) || (code >= 48 && code <= 57))
                return mods . Format("{vk{:02X}}", code)
        }
        if (StrLen(s) > 1 && SubStr(s, 1, 1) != "{")
            s := "{" . s . "}"
        return mods . s
    }

    OpenSelectedGui() {
        if (this.GuardLockMode())
            return
        if (this.HasOwnProp("_openingGui") && this._openingGui) {
            this.ShowStatus("Opening GUI...", 1200, "info")
            return
        }

        local targets := this.GetSelectedScripts()
        if (targets.Length == 0) {
            local row := this.ScriptList.GetNext(0, "Focused")
            if (row > 0) {
                local name := this.ScriptList.GetText(row, 1)
                if this.ScriptMap.Has(name)
                    targets.Push(this.ScriptMap[name])
            }
        }

        if (targets.Length == 0) {
            this.ShowStatus("No script selected", 2000, "warning")
            return
        }

        local foundAny := false
        local skippedSuspended := ""

        for item in targets {
            ; 0) Check if the target script (or its parent Master) is currently Suspended
            local isChildItem := item.Has("isChild") && item["isChild"]
            local isSuspended := false
            if (item.Has("indivSuspended") && item["indivSuspended"])
                isSuspended := true
            else if (item.Has("statusRaw") && item["statusRaw"] = "Suspended")
                isSuspended := true
            else if (item.Has("path") && this.SuspendedScripts.Has(item["path"]) && this.SuspendedScripts[item["path"]])
                isSuspended := true
            else if (isChildItem && item.Has("parentPath") && this.SuspendedScripts.Has(item["parentPath"]) && this.SuspendedScripts[item["parentPath"]])
                isSuspended := true

            if (isSuspended) {
                if (skippedSuspended = "")
                    skippedSuspended := item["name"]
                continue
            }

            local filePath := item["path"]
            local parentPath := item.Has("parentPath") ? item["parentPath"] : ""
            local guiHk := this.GetGuiHotkey(filePath, parentPath)
            if (guiHk = "" && item.Has("guiHk"))
                guiHk := item["guiHk"]

            local liveHwnd := this.FindLiveScriptHwnd(item["name"], item)
            if (!liveHwnd && item.Has("parentId") && item["parentId"] && WinExist("ahk_id " item["parentId"]))
                liveHwnd := item["parentId"]

            ; 1) Direct IPC message (0x5523) for scripts supporting instant Open GUI (e.g. Sound_Media_Controller.ahk)
            local ipcSent := false
            try {
                local prevDHW_ipc := A_DetectHiddenWindows
                DetectHiddenWindows(true)
                if (liveHwnd && FileExist(filePath) && InStr(FileRead(filePath, "UTF-8"), "0x5523")) {
                    try MMP_PreParkPidToScreen2(WinGetPID("ahk_id " liveHwnd))
                    try DllCall("AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)
                    DllCall("user32\PostMessageW", "Ptr", liveHwnd, "UInt", 0x5523, "UPtr", 1, "Ptr", 0)
                    ipcSent := true
                }
                DetectHiddenWindows(prevDHW_ipc)
            }
            if (ipcSent) {
                foundAny := true
                this.ShowStatus("Opened GUI for " item["name"], 2500, "success")
                break
            }

            ; 2) For standalone scripts with an existing GUI window, wake it directly (zero keystrokes, never sticks keys)
            if (!isChildItem && liveHwnd && this.TryShowStandaloneScriptGui(liveHwnd, true)) {
                foundAny := true
                this.ShowStatus("Opened GUI for " item["name"], 2500, "success")
                break
            }

            ; 3) Trigger via hotkey asynchronously (after button click / focus finishes) with stuck-modifier safety
            if (guiHk != "") {
                foundAny := true
                this._openingGui := true
                local capItem := item
                local capHk := guiHk
                local capIsChild := isChildItem
                local capHwnd := liveHwnd
                try {
                    if (capHwnd)
                        MMP_PreParkPidToScreen2(WinGetPID("ahk_id " capHwnd))
                }
                SetTimer(() => this._DispatchOpenGuiHotkey(capItem, capHk, capIsChild, capHwnd), -30)
                break
            } else if (liveHwnd && this.TryShowStandaloneScriptGui(liveHwnd)) {
                foundAny := true
                this.ShowStatus("Opened GUI for " item["name"], 2500, "success")
                break
            }
        }

        if (!foundAny) {
            if (skippedSuspended != "")
                this.ShowStatus("Cannot open GUI — " skippedSuspended " is Suspended (Reload to resume)", 3500, "warning")
            else
                this.ShowStatus("Selected script does not have an active GUI", 3000, "warning")
        }
    }

    _DispatchOpenGuiHotkey(item, guiHk, isChildItem, liveHwnd) {
        try {
            ; Wait briefly for mouse button & physical modifiers to release so nothing collides
            if GetKeyState("LButton", "P")
                KeyWait("LButton", "T0.25")
            for modKey in ["LCtrl", "RCtrl", "LAlt", "RAlt", "LShift", "RShift", "LWin", "RWin"] {
                if GetKeyState(modKey, "P")
                    KeyWait(modKey, "T0.35")
            }

            local sendHk := this.ConvertHotkeyForSend(guiHk)
            local prevSusp := A_IsSuspended
            local prevLevel := A_SendLevel
            local prevDelay := A_KeyDelay
            local prevDur := A_KeyDuration
            try {
                Suspend(true)
                SetKeyDelay(10, 20)
                SendLevel(1)
                try DllCall("AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)
                SendEvent(sendHk)
            } finally {
                SetKeyDelay(prevDelay, prevDur)
                SendLevel(prevLevel)
                ; Release any logically-stuck modifier keys (never leaves Ctrl/Alt/Shift stuck)
                for modKey in ["LCtrl", "RCtrl", "LAlt", "RAlt", "LShift", "RShift"] {
                    if (!GetKeyState(modKey, "P") && GetKeyState(modKey))
                        try SendInput("{" modKey " Up}")
                }
                Suspend(prevSusp)
            }

            ; For standalone scripts: verify a visible GUI appeared; if hotkey didn't wake it, also try tray open
            if (!isChildItem && liveHwnd) {
                Sleep(80)
                if (!this.HasVisibleGuiForScript(liveHwnd))
                    this.TryShowStandaloneScriptGui(liveHwnd)
            }
            this.ShowStatus("Opened GUI [" guiHk "] for " item["name"], 3000, "success")
        } finally {
            this._openingGui := false
        }
    }

    HasVisibleGuiForScript(scriptHwnd) {
        if (!scriptHwnd)
            return false
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(false)
        local foundVis := false
        try {
            local targetPid := WinGetPID("ahk_id " scriptHwnd)
            for hw in WinGetList("ahk_class AutoHotkeyGUI") {
                if (WinGetPID(hw) == targetPid) {
                    local wx := 0, wy := 0, ww := 0, wh := 0
                    try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hw)
                    if (ww >= 120 && wh >= 70) {
                        foundVis := true
                        break
                    }
                }
            }
        }
        DetectHiddenWindows(prevDHW)
        return foundVis
    }

    TryShowStandaloneScriptGui(scriptHwnd, existingOnly := false) {
        if (!scriptHwnd)
            return false
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        local opened := false
        try {
            if (WinExist("ahk_id " scriptHwnd)) {
                local targetPid := WinGetPID("ahk_id " scriptHwnd)
                local bestHw := 0
                local bestArea := 0
                for hw in WinGetList("ahk_class AutoHotkeyGUI") {
                    if (WinGetPID(hw) == targetPid) {
                        local wx := 0, wy := 0, ww := 0, wh := 0
                        try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hw)
                        ; Skip tiny 1x1 hidden helper/tray-host/OSD windows
                        if (ww >= 120 && wh >= 70 && (ww * wh) > bestArea) {
                            bestArea := ww * wh
                            bestHw := hw
                        }
                    }
                }
                if (bestHw) {
                    try {
                        local preMon := MMP_AdminResolveTargetMon(bestHw)
                        if (preMon = 1 || preMon = 2)
                            MMP_AdminMoveToMon(bestHw, preMon, true)
                    }
                    try DllCall("AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)
                    try WinShow("ahk_id " bestHw)
                    try WinRestore("ahk_id " bestHw)
                    try WinActivate("ahk_id " bestHw)
                    opened := true
                } else if (!existingOnly) {
                    ; Fallback: simulate standard AHK Tray Icon double-click (AHK_NOTIFYICON = 0x0404, WM_LBUTTONDBLCLK = 0x0203)
                    try DllCall("AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)
                    try PostMessage(0x0404, 0, 0x0203, , "ahk_id " scriptHwnd)
                    Sleep(60)
                    if (!this.HasVisibleGuiForScript(scriptHwnd))
                        try PostMessage(0x0404, 0, 0x0202, , "ahk_id " scriptHwnd)
                    opened := true
                }
            }
        }
        DetectHiddenWindows(prevDHW)
        return opened
    }

    OnReloadAll(*) {
        if (this.GuardLockMode())
            return

        filtered := []
        for s in this.AllScripts {
            if (IsObject(s) && s.HasOwnProp("Path") && InStr(StrLower(s.Path), "ahk_mgr_lock_guard.ahk"))
                continue
            filtered.Push(s)
        }
        this.ExecuteAction(filtered, "Reload")

    }



    OnReloadSingle(*) {
        if (this.GuardLockMode())
            return
        if (this.IsProcessing) {
            this.ShowStatus("Still processing previous action...", 1500, "warning")
            return
        }
        local targets := this.GetSelectedScripts()
        if (targets.Length == 0) {
            this.ShowStatus("No script selected", 2000, "warning")
            return
        }

        local childTargets := []
        local processTargets := []
        for t in targets {
            if (t.Has("isChild") && t["isChild"] && t.Has("parentPath") && t["parentPath"] != "")
                childTargets.Push(t)
            else
                processTargets.Push(t)
        }

        ; If both a Master and its children are selected, avoid double-reloading the same Master
        if (childTargets.Length > 0 && processTargets.Length > 0) {
            local childMasters := Map()
            for ch in childTargets
                childMasters[StrLower(ch["parentPath"])] := true
            local filteredProc := []
            for pt in processTargets {
                if !(pt.Has("path") && childMasters.Has(StrLower(pt["path"])))
                    filteredProc.Push(pt)
            }
            processTargets := filteredProc
        }

        if (childTargets.Length > 0)
            this.ReloadChildScriptsInMaster(childTargets)

        if (processTargets.Length > 0)
            this.ExecuteAction(processTargets, "Reload")
    }

    OnSuspendAll(*) {
        if (this.GuardLockMode())
            return
        if (this.IsProcessing) {
            this.ShowStatus("Still processing previous action...", 1500, "warning")
            return
        }
        this.ExecuteAction(this.AllScripts, "Suspend")
    }

    OnSuspendSingle(*) {
        if (this.GuardLockMode())
            return
        if (this.IsProcessing) {
            this.ShowStatus("Still processing previous action...", 1500, "warning")
            return
        }

        local targets := this.GetSelectedScripts()
        if (targets.Length == 0) {
            this.ShowStatus("No script selected", 2000, "warning")
            return
        }

        local childTargets := []
        local processTargets := []
        local selectedMasterPaths := Map()
        for t in targets {
            if (t.Has("isChild") && t["isChild"] && t.Has("parentPath") && t["parentPath"] != "") {
                childTargets.Push(t)
            } else {
                processTargets.Push(t)
                if (t.Has("path") && t["path"] != "")
                    selectedMasterPaths[StrLower(t["path"])] := true
            }
        }

        ; If a parent Master itself is selected alongside its children, suspend the Master directly (0ms, no reload)
        if (childTargets.Length > 0 && selectedMasterPaths.Count > 0) {
            local filteredChildren := []
            for ch in childTargets {
                if !selectedMasterPaths.Has(StrLower(ch["parentPath"]))
                    filteredChildren.Push(ch)
            }
            childTargets := filteredChildren
        }

        if (childTargets.Length > 0)
            this.ToggleChildScriptsSuspend(childTargets, true)

        if (processTargets.Length > 0)
            this.ExecuteAction(processTargets, "Suspend", true)
    }

    EnsureMasterSingleInstance(text) {
        if !RegExMatch(text, "im)^\s*#SingleInstance\b")
            return "#SingleInstance Force`r`n" text
        return text
    }

    GetAllScriptInstances(fullPath) {
        local list := []
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        try {
            for hwnd in WinGetList("ahk_class AutoHotkey") {
                if !WinExist("ahk_id " hwnd)
                    continue
                local title := ""
                try title := WinGetTitle("ahk_id " hwnd)
                local sp := RegExReplace(title, " - AutoHotkey v[^\s]+$")
                if (StrCompare(sp, fullPath, false) == 0) {
                    local pid := 0
                    try pid := WinGetPID("ahk_id " hwnd)
                    list.Push({hwnd: hwnd, pid: pid})
                }
            }
        }
        DetectHiddenWindows(prevDHW)
        return list
    }

    ; Non-blocking clean restart for Master script(s):
    ; Closes ALL running instances first (eliminating duplicates & dual-hook freezes),
    ; waits asynchronously for old PIDs to exit, then launches exactly ONE clean instance.
    SafeRestartMasters(masterPaths, statusMsg := "", statusType := "success") {
        if (!IsObject(masterPaths) || masterPaths.Length == 0)
            return
        if (this.HasOwnProp("_RestartInProgress") && this._RestartInProgress)
            return

        this._RestartInProgress := true
        this.IsProcessing := true
        this.ToggleButtons(false)
        this.SuppressAutoReloadUntil := A_TickCount + 8500

        local seen := Map()
        local uniquePaths := []
        local pendingPids := []
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)

        for mp in masterPaths {
            local key := StrLower(mp)
            if (seen.Has(key) || !FileExist(mp))
                continue
            seen[key] := true
            uniquePaths.Push(mp)
            this.PreseedScriptModTimes(mp)

            ; Close any duplicate extra instances first, and gracefully exit existing Master PIDs
            local instances := this.GetAllScriptInstances(mp)
            for inst in instances {
                if (inst.hwnd && WinExist("ahk_id " inst.hwnd))
                    try PostMessage(0x111, 65405, 0,, "ahk_id " inst.hwnd)
                if (inst.pid)
                    pendingPids.Push(inst.pid)
            }
        }
        DetectHiddenWindows(prevDHW)

        local startTick := A_TickCount
        local maxWaitMs := 1400
        local pollFn := ""
        pollFn := () => (
            this._PollSafeRestartMasters(uniquePaths, pendingPids, startTick, maxWaitMs, statusMsg, statusType, pollFn)
        )
        SetTimer(pollFn, 60)
    }

    _PollSafeRestartMasters(uniquePaths, pendingPids, startTick, maxWaitMs, statusMsg, statusType, pollFn) {
        local anyAlive := false
        for pid in pendingPids {
            if (pid && ProcessExist(pid)) {
                anyAlive := true
                break
            }
        }

        if (anyAlive && (A_TickCount - startTick) < maxWaitMs)
            return

        SetTimer(pollFn, 0)

        ; Force-close any stubborn hung PID so no duplicate or dead keyboard hook remains
        if (anyAlive) {
            for pid in pendingPids {
                if (pid && ProcessExist(pid))
                    try ProcessClose(pid)
            }
            Sleep(100)
        }

        ; Suppress auto-reload watcher while Masters initialize so they are NEVER killed again
        this.SuppressAutoReloadUntil := A_TickCount + 8500

        ; Launch exactly ONE clean instance per Master using /restart
        for idx, mp in uniquePaths {
            if (FileExist(mp)) {
                this.PreseedScriptModTimes(mp)
                SplitPath(mp, , &mDir)
                try Run('"' A_AhkPath '" /restart "' mp '"', mDir)
                SetTimer(ObjBindMethod(this, "_VerifyMasterRelaunched", mp), -1500)
            }
        }

        this._RestartInProgress := false
        this.IsProcessing := false
        this.ToggleButtons(true)
        if (statusMsg != "")
            this.ShowStatus(statusMsg, 3500, statusType)

        SetTimer(() => this.RefreshScripts(), -750)
        SetTimer(() => this.RefreshScripts(), -1800)
    }

    _VerifyMasterRelaunched(mp) {
        if (mp != "" && FileExist(mp) && !this.IsScriptRunning(mp)) {
            this.SuppressAutoReloadUntil := A_TickCount + 6000
            this.PreseedScriptModTimes(mp)
            SplitPath(mp, , &mDir)
            try Run('"' A_AhkPath '" /restart "' mp '"', mDir)
            SetTimer(() => this.RefreshScripts(), -800)
        }
    }

    ToggleChildScriptsSuspend(childTargets, suspendOnly := true) {
        if (this.IsProcessing) {
            this.ShowStatus("Still processing previous action...", 1500, "warning")
            return
        }

        ; Group selected child scripts by their parent Master file
        local byMaster := Map()
        for ch in childTargets {
            local mp := ch["parentPath"]
            if !byMaster.Has(mp)
                byMaster[mp] := []
            byMaster[mp].Push(ch)
        }

        local suspendedNames := []
        local resumedNames := []
        local mastersToReload := []

        for masterPath, chList in byMaster {
            if !FileExist(masterPath)
                continue
            SplitPath(masterPath, , &mDir)

            local content := ""
            try content := FileRead(masterPath, "UTF-8")
            catch
                continue

            ; Build lookup of target child paths & filenames
            local targetByPath := Map()
            local targetByName := Map()
            for ch in chList {
                targetByPath[StrLower(ch["path"])] := ch
                SplitPath(ch["path"], &cFileName)
                targetByName[StrLower(cFileName)] := ch
            }

            local newLines := []
            local modified := false

            for rawLine in StrSplit(content, "`n", "`r") {
                local trimmed := Trim(rawLine)
                local wasCommented := false
                local checkLine := trimmed
                if RegExMatch(trimmed, "i)^;\s*\[AHK_SUSPENDED\]\s*(.+)$", &sm) {
                    wasCommented := true
                    checkLine := Trim(sm[1])
                }

                if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                    local incPath := Trim(m[1])
                    local resolved := RegExMatch(incPath, "^[A-Za-z]:\\") ? incPath : (mDir "\" incPath)
                    SplitPath(resolved, &incName)

                    local matchedCh := ""
                    if targetByPath.Has(StrLower(resolved))
                        matchedCh := targetByPath[StrLower(resolved)]
                    else if targetByName.Has(StrLower(incName))
                        matchedCh := targetByName[StrLower(incName)]

                    if IsObject(matchedCh) {
                        if (wasCommented) {
                            if (suspendOnly) {
                                ; Already suspended -> do NOT resume or reload on Suspend click!
                                newLines.Push(rawLine)
                                continue
                            }
                            ; Resume this individual script
                            newLines.Push(checkLine)
                            this.SuspendedScripts[matchedCh["path"]] := false
                            resumedNames.Push(matchedCh["name"])
                        } else {
                            ; Suspend ONLY this individual script
                            newLines.Push("; [AHK_SUSPENDED] " trimmed)
                            this.SuspendedScripts[matchedCh["path"]] := true
                            suspendedNames.Push(matchedCh["name"])
                        }
                        modified := true
                        continue
                    }
                }
                newLines.Push(rawLine)
            }

            if (modified) {
                local outText := ""
                for idx, ln in newLines
                    outText .= (idx > 1 ? "`r`n" : "") ln
                outText := this.EnsureMasterSingleInstance(outText)
                try {
                    local f := FileOpen(masterPath, "w", "UTF-8")
                    f.Write(outText)
                    f.Close()
                    mastersToReload.Push(masterPath)
                }
            }
        }

        if (mastersToReload.Length == 0) {
            if (suspendOnly)
                this.ShowStatus("Already suspended (use Reload to resume)", 2500, "info")
            else
                this.ShowStatus("No matching #Include line found in Master script", 3000, "warning")
            return
        }

        local statusMsg := ""
        local statusType := "success"
        if (suspendedNames.Length > 0 && resumedNames.Length == 0) {
            local label := (suspendedNames.Length == 1) ? suspendedNames[1] : (suspendedNames.Length " scripts")
            statusMsg := "Suspended " label " (other scripts still running)"
            statusType := "suspend"
        } else if (resumedNames.Length > 0 && suspendedNames.Length == 0) {
            local label := (resumedNames.Length == 1) ? resumedNames[1] : (resumedNames.Length " scripts")
            statusMsg := "Resumed " label
            statusType := "success"
        } else {
            statusMsg := "Updated " (suspendedNames.Length + resumedNames.Length) " script(s) in Master"
            statusType := "success"
        }

        this.ShowStatus("Restarting Master cleanly...", 2000, "info")
        this.SafeRestartMasters(mastersToReload, statusMsg, statusType)
    }

    ReloadChildScriptsInMaster(childTargets) {

        if (this.IsProcessing) {

            this.ShowStatus("Still processing previous action...", 1500, "warning")

            return

        }



        ; Uncomment selected child script(s) in their parent Master and restart Master cleanly.

        ; If the entire parent Master was Suspended, keep all OTHER children suspended (; [AHK_SUSPENDED])

        ; so ONLY the selected child script(s) wake up!

        local byMaster := Map()

        for ch in childTargets {

            local mp := ch["parentPath"]

            if !byMaster.Has(mp)

                byMaster[mp] := []

            byMaster[mp].Push(ch)

        }



        local resumedCount := 0

        local mastersToReload := []



        for masterPath, chList in byMaster {

            if !FileExist(masterPath)

                continue

            SplitPath(masterPath, , &mDir)



            local wasMasterSuspended := (this.SuspendedScripts.Has(masterPath) && this.SuspendedScripts[masterPath])



            local content := ""

            try content := FileRead(masterPath, "UTF-8")

            catch

                continue



            local targetByPath := Map()

            local targetByName := Map()

            for ch in chList {

                targetByPath[StrLower(ch["path"])] := ch

                SplitPath(ch["path"], &cFileName)

                targetByName[StrLower(cFileName)] := ch

            }



            local newLines := []

            local modified := false

            for rawLine in StrSplit(content, "`n", "`r") {

                local trimmed := Trim(rawLine)

                local wasCommented := false

                local checkLine := trimmed

                if RegExMatch(trimmed, "i)^;\s*\[AHK_SUSPENDED\]\s*(.+)$", &sm) {

                    wasCommented := true

                    checkLine := Trim(sm[1])

                }



                if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {

                    local incPath := Trim(m[1])

                    local resolved := RegExMatch(incPath, "^[A-Za-z]:\\") ? incPath : (mDir "\" incPath)

                    SplitPath(resolved, &incName)

                    local matchedCh := ""

                    if targetByPath.Has(StrLower(resolved))

                        matchedCh := targetByPath[StrLower(resolved)]

                    else if targetByName.Has(StrLower(incName))

                        matchedCh := targetByName[StrLower(incName)]



                    if IsObject(matchedCh) {

                        ; Selected child -> ensure active (uncommented)

                        if (wasCommented) {

                            newLines.Push(checkLine)

                            modified := true

                        } else {

                            newLines.Push(rawLine)

                        }

                        matchedCh["indivSuspended"] := false

                        this.SuspendedScripts[matchedCh["path"]] := false

                        this.AutoSuspendedMap[matchedCh["path"]] := false

                        resumedCount++

                        continue

                    } else if (wasMasterSuspended && !wasCommented) {

                        ; Parent Master was fully suspended -> keep unselected siblings suspended!

                        newLines.Push("; [AHK_SUSPENDED] " checkLine)

                        this.SuspendedScripts[resolved] := true

                        modified := true

                        continue

                    }

                }

                newLines.Push(rawLine)

            }



            if (modified) {

                local outText := ""

                for idx, ln in newLines

                    outText .= (idx > 1 ? "`r`n" : "") ln

                outText := this.EnsureMasterSingleInstance(outText)

                try {

                    local f := FileOpen(masterPath, "w", "UTF-8")

                    f.Write(outText)

                    f.Close()

                }

            }

            this.SuspendedScripts[masterPath] := false

            this.AutoSuspendedMap[masterPath] := false

            mastersToReload.Push(masterPath)

        }



        if (mastersToReload.Length == 0)

            return



        local msg := (resumedCount > 0) ? ("Reloaded & resumed ONLY " resumedCount " selected script(s)") : "Reloaded parent Master script"

        this.ShowStatus("Restarting Master cleanly...", 2000, "info")

        this.SafeRestartMasters(mastersToReload, msg, "success")

    }



    RestoreMasterSuspendedIncludes(masterPath) {
        if (masterPath = "" || !FileExist(masterPath))
            return false
        try {
            local content := FileRead(masterPath, "UTF-8")
            if !InStr(content, "[AHK_SUSPENDED]")
                return false
            local newLines := []
            local changed := false
            for rawLine in StrSplit(content, "`n", "`r") {
                local trimmed := Trim(rawLine)
                if RegExMatch(trimmed, "i)^;\s*\[AHK_SUSPENDED\]\s*(.+)$", &sm) {
                    newLines.Push(Trim(sm[1]))
                    changed := true
                } else {
                    newLines.Push(rawLine)
                }
            }
            if (changed) {
                local outText := ""
                for idx, ln in newLines
                    outText .= (idx > 1 ? "`r`n" : "") ln
                local f := FileOpen(masterPath, "w", "UTF-8")
                f.Write(outText)
                f.Close()
                return true
            }
        }
        return false
    }



    OnKillAll(*) {
        if (this.GuardLockMode())
            return

        this.ExecuteAction(this.AllScripts, "Kill")

    }



    OnKillSingle(*) {
        if (this.GuardLockMode())
            return
        local targets := this.GetSelectedScripts()
        if (targets.Length == 0) {
            this.ShowStatus("No script selected", 2000, "warning")
            return
        }

        local childTargets := []
        local regularTargets := []
        for t in targets {
            if (t.Has("isChild") && t["isChild"] && t.Has("parentPath") && t["parentPath"] != "")
                childTargets.Push(t)
            else
                regularTargets.Push(t)
        }

        if (childTargets.Length > 0)
            this.KillChildScriptsInMaster(childTargets)

        if (regularTargets.Length > 0) {
            local killedPaths := []
            for rt in regularTargets
                killedPaths.Push({path: rt["path"], name: rt["name"]})
            this.PushUndo({type: "kill_standalone", items: killedPaths})
            this.ExecuteAction(regularTargets, "Kill")
        }
    }

    KillChildScriptsInMaster(childList) {
        local touchedMasters := Map()
        local killedCount := 0

        for child in childList {
            local masterPath := child["parentPath"]
            local childPath := child["path"]
            if (!FileExist(masterPath))
                continue

            SplitPath(masterPath, , &masterDir)
            SplitPath(childPath, &childFileName)

            try {
                local content := FileRead(masterPath, "UTF-8")
                local kept := []
                local removed := false
                for rawLine in StrSplit(content, "`n", "`r") {
                    local tr := Trim(rawLine)
                    local checkLine := RegExReplace(tr, "i)^;\s*\[AHK_SUSPENDED\]\s*", "")
                    if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                        local incPath := Trim(m[1])
                        local resolved := incPath
                        if !RegExMatch(incPath, "^[A-Za-z]:\\")
                            resolved := masterDir "\" incPath
                        SplitPath(resolved, &incFileName)
                        if (StrCompare(resolved, childPath, false) == 0 || StrCompare(incFileName, childFileName, false) == 0) {
                            removed := true
                            this.PushUndo({type: "kill_child", masterPath: masterPath, childPath: childPath, incLine: rawLine, name: childFileName})
                            continue
                        }
                    }
                    kept.Push(rawLine)
                }

                if (removed) {
                    local outText := ""
                    for idx, l in kept
                        outText .= (idx > 1 ? "`r`n" : "") l
                    local f := FileOpen(masterPath, "w", "UTF-8")
                    f.Write(outText)
                    f.Close()
                    touchedMasters[masterPath] := true
                    killedCount++
                }
            }
        }

        if (killedCount > 0) {
            local prevDHW := A_DetectHiddenWindows
            DetectHiddenWindows(true)
            for mPath, _ in touchedMasters {
                local mHwnd := 0
                if (this.IsScriptRunning(mPath, &mHwnd) && mHwnd)
                    try PostMessage(0x111, 65400, 0,, "ahk_id " mHwnd)
            }
            DetectHiddenWindows(prevDHW)
            this.ShowStatus("Stopped " killedCount " child script(s) without closing Master", 3000, "success")
            SetTimer(() => this.RefreshScripts(), -600)
        } else {
            this.ShowStatus("Could not find child #include line in Master", 2500, "warning")
        }
    }

    DetachChildFromMaster(childItem) {
        if (!IsObject(childItem) || !childItem.Has("parentPath") || !childItem.Has("path"))
            return
        local masterPath := childItem["parentPath"]
        local childPath := childItem["path"]
        if (!FileExist(masterPath) || !FileExist(childPath)) {
            this.ShowStatus("Master or script file not found on disk", 2500, "warning")
            return
        }

        SplitPath(masterPath, , &masterDir)
        SplitPath(childPath, &childFileName)

        try {
            local content := FileRead(masterPath, "UTF-8")
            local kept := []
            local removed := false
            local removedLine := ""
            for rawLine in StrSplit(content, "`n", "`r") {
                local tr := Trim(rawLine)
                local checkLine := RegExReplace(tr, "i)^;\s*\[AHK_SUSPENDED\]\s*", "")
                if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                    local incPath := Trim(m[1])
                    local resolved := incPath
                    if !RegExMatch(incPath, "^[A-Za-z]:\\")
                        resolved := masterDir "\" incPath
                    SplitPath(resolved, &incFileName)
                    if (StrCompare(resolved, childPath, false) == 0 || StrCompare(incFileName, childFileName, false) == 0) {
                        removed := true
                        removedLine := rawLine
                        continue
                    }
                }
                kept.Push(rawLine)
            }

            if (!removed) {
                this.ShowStatus("Could not find #include line for " childFileName " in Master", 2500, "warning")
                return
            }

            this.PushUndo({
                type: "master_snapshot",
                masters: [{path: masterPath, content: content}],
                closePaths: [childPath],
                launchPaths: [],
                fileMoves: [],
                label: "Restored " childFileName " to exact position in Master"
            })

            local outText := ""
            for idx, l in kept
                outText .= (idx > 1 ? "`r`n" : "") l
            local f := FileOpen(masterPath, "w", "UTF-8")
            f.Write(outText)
            f.Close()

            ; Reload Master so it drops the child first, then launch the script standalone!
            local prevDHW := A_DetectHiddenWindows
            DetectHiddenWindows(true)
            local mHwnd := 0
            if (this.IsScriptRunning(masterPath, &mHwnd) && mHwnd)
                try PostMessage(0x111, 65400, 0,, "ahk_id " mHwnd)
            DetectHiddenWindows(prevDHW)

            local launchPath := childPath
            SetTimer(() => this.LaunchDetachedStandalone(launchPath), -350)
            this.ShowStatus("Detached " childFileName " from Master -> Running standalone", 3000, "success")
            SetTimer(() => this.RefreshScripts(), -1000)
        } catch as err {
            this.ShowStatus("Detach failed: " err.Message, 3000, "warning")
        }
    }

    LaunchDetachedStandalone(scriptPath) {
        if (!FileExist(scriptPath))
            return
        local hRunning := 0
        if (this.IsScriptRunning(scriptPath, &hRunning))
            return
        try Run('"' scriptPath '"')
    }

    RemoveChildFromMaster(childItem) {
        if (!IsObject(childItem) || !childItem.Has("parentPath") || !childItem.Has("path"))
            return

        ; Support removing multiple selected child scripts at once if right-clicked inside a multi-selection
        local targets := []
        local clickedInSel := false
        local sRow := 0
        while (sRow := this.ScriptList.GetNext(sRow)) {
            if (sRow >= 1 && sRow <= this.DisplayList.Length) {
                local sIt := this.DisplayList[sRow]
                if (sIt.Has("isChild") && sIt["isChild"] && sIt.Has("parentPath") && sIt.Has("path")) {
                    targets.Push(sIt)
                    if (StrCompare(sIt["path"], childItem["path"], false) == 0 && StrCompare(sIt["parentPath"], childItem["parentPath"], false) == 0)
                        clickedInSel := true
                }
            }
        }
        if (!clickedInSel || targets.Length <= 1)
            targets := [childItem]

        local byMaster := Map()
        for t in targets {
            local mp := t["parentPath"]
            if (!FileExist(mp))
                continue
            if (!byMaster.Has(mp))
                byMaster[mp] := []
            byMaster[mp].Push(t)
        }

        if (byMaster.Count == 0) {
            this.ShowStatus("Master script file not found on disk", 2500, "warning")
            return
        }

        local totalRemoved := 0
        local lastRemovedName := ""
        local lastMasterName := ""
        local reloadMasters := []
        local undoMasters := []
        local undoClosePaths := []

        this.SuppressAutoReloadUntil := A_TickCount + 3000

        try {
            for masterPath, childArr in byMaster {
                SplitPath(masterPath, &masterName, &masterDir)
                local content := FileRead(masterPath, "UTF-8")
                local kept := []
                local removedHere := 0

                for rawLine in StrSplit(content, "`n", "`r") {
                    local tr := Trim(rawLine)
                    local checkLine := RegExReplace(tr, "i)^;\s*\[AHK_SUSPENDED\]\s*", "")
                    local checkNoComment := RegExReplace(checkLine, "\s+;.*$", "")
                    local matchedChild := ""
                    if RegExMatch(checkNoComment, "i)^#Include(?:Again)?\s+(?:\*i\s+)?[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                        local incPath := Trim(m[1])
                        local resolved := incPath
                        if !RegExMatch(incPath, "^[A-Za-z]:\\")
                            resolved := masterDir "\" incPath
                        SplitPath(resolved, &incFileName)
                        for ch in childArr {
                            local cPath := ch["path"]
                            SplitPath(cPath, &cFileName)
                            if (StrCompare(resolved, cPath, false) == 0 || StrCompare(incFileName, cFileName, false) == 0) {
                                matchedChild := ch
                                break
                            }
                        }
                    }
                    if (matchedChild != "") {
                        SplitPath(matchedChild["path"], &rmName)
                        undoClosePaths.Push(matchedChild["path"])
                        removedHere++
                        totalRemoved++
                        lastRemovedName := rmName
                        lastMasterName := masterName
                        continue
                    }
                    kept.Push(rawLine)
                }

                if (removedHere > 0) {
                    undoMasters.Push({path: masterPath, content: content})
                    local outText := ""
                    for idx, l in kept
                        outText .= (idx > 1 ? "`r`n" : "") l
                    local f := FileOpen(masterPath, "w", "UTF-8")
                    f.Write(outText)
                    f.Close()
                    try this.FileModTimes[StrLower(masterPath)] := this.GetFileChangeSig(masterPath)
                    reloadMasters.Push(masterPath)
                }
            }

            if (undoMasters.Length > 0) {
                local uLbl := (totalRemoved == 1) ? ("Restored " lastRemovedName " to exact position in " lastMasterName) : ("Restored " totalRemoved " script(s) to Master")
                this.PushUndo({
                    type: "master_snapshot",
                    masters: undoMasters,
                    closePaths: undoClosePaths,
                    launchPaths: [],
                    fileMoves: [],
                    label: uLbl
                })
            }

            if (totalRemoved == 0) {
                SplitPath(childItem["path"], &nfName)
                this.ShowStatus("Could not find #include line for " nfName " in Master", 2500, "warning")
                return
            }

            local prevDHW := A_DetectHiddenWindows
            DetectHiddenWindows(true)
            for mp in reloadMasters {
                local mHwnd := 0
                if (this.IsScriptRunning(mp, &mHwnd) && mHwnd)
                    try PostMessage(0x111, 65400, 0,, "ahk_id " mHwnd)
            }
            DetectHiddenWindows(prevDHW)

            ; Keep each removed script running standalone after Master reloads
            for t in targets {
                local lp := t["path"]
                SetTimer(((p, *) => this.LaunchDetachedStandalone(p)).Bind(lp), -350)
            }

            if (totalRemoved == 1)
                this.ShowStatus("Removed " lastRemovedName " from " lastMasterName " (running standalone)", 3000, "success")
            else
                this.ShowStatus("Removed " totalRemoved " scripts from Master (running standalone)", 3000, "success")
            SetTimer(() => this.RefreshScripts(), -1000)
        } catch as err {
            this.ShowStatus("Remove from Master failed: " err.Message, 3000, "warning")
        }
    }



    ; ==============================================================================

    ; Real-time AHK Suspend State Inspection (Main Window File Menu)

    ; ==============================================================================

    IsScriptSuspended(hwnd, scriptPath := "") {

        if (hwnd && WinExist("ahk_id " hwnd)) {

            try {

                local hMenu := DllCall("GetMenu", "Ptr", hwnd, "Ptr")

                if (hMenu) {

                    local hFileMenu := DllCall("GetSubMenu", "Ptr", hMenu, "Int", 0, "Ptr")

                    if (hFileMenu) {

                        ; 65404 = ID_FILE_SUSPEND, 0 = MF_BYCOMMAND, 0x8 = MF_CHECKED

                        local state := DllCall("GetMenuState", "Ptr", hFileMenu, "UInt", 65404, "UInt", 0, "UInt")

                        if (state != 0xFFFFFFFF)

                            return (state & 0x8) != 0

                    }

                }

            }

        }

        return (scriptPath != "" && this.SuspendedScripts.Has(scriptPath)) ? this.SuspendedScripts[scriptPath] : false

    }



    ExecuteAction(targetList, actionType, suspendOnly := false) {

        if this.IsProcessing

            return



        ; Strict Main-Window File Menu WM_COMMAND IDs (never collide with custom tray menus)

        static ID_FILE_RELOAD  := 65400

        static ID_FILE_SUSPEND := 65404

        static ID_FILE_EXIT    := 65405



        local msgId := 0

        if (actionType = "Reload") {

            msgId := ID_FILE_RELOAD

        } else if (actionType = "Suspend") {

            msgId := ID_FILE_SUSPEND

        } else if (actionType = "Kill") {

            msgId := ID_FILE_EXIT

        } else {

            return

        }



        this.IsProcessing := true

        this.ToggleButtons(false)



        local prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)



        local successCount := 0

        local killedBatch := []

        local desiredSuspend := true



        try {

            ; 1. Deduplicate targets by HWND so each script process receives the exact command ONCE

            local uniqueTargets := []

            local seenHwnds := Map()

            for item in targetList {

                local targetHwnd := item.Has("id") ? item["id"] : (item.Has("parentId") ? item["parentId"] : 0)

                if (!targetHwnd || seenHwnds.Has(targetHwnd) || !WinExist("ahk_id " targetHwnd))

                    continue

                seenHwnds[targetHwnd] := true

                uniqueTargets.Push({hwnd: targetHwnd, item: item})

            }



            if (uniqueTargets.Length == 0) {

                this.ShowStatus("No active target scripts found", 2000, "warning")

                return

            }



            local scriptSuffix := (uniqueTargets.Length == 1) ? " script..." : " scripts..."

            this.ShowStatus(actionType "ing " uniqueTargets.Length scriptSuffix)



            ; 2. For Suspend / Suspend All: if ANY target is running, suspend only running ones.

            ;    If ALL targets are already suspended, resume all of them.

            if (actionType = "Suspend") {
                if (suspendOnly) {
                    desiredSuspend := true
                } else {
                    local anyRunning := false
                    for t in uniqueTargets {
                        if !this.IsScriptSuspended(t.hwnd, t.item["path"]) {
                            anyRunning := true
                            break
                        }
                    }
                    desiredSuspend := anyRunning
                }
            }



            ; 3. Dispatch exact command to each unique script window

            for t in uniqueTargets {

                try {

                    local targetHwnd := t.hwnd

                    local item := t.item

                    local itemPath := item["path"]



                    if (!WinExist("ahk_id " targetHwnd))

                        continue



                    if (actionType = "Kill") {

                        killedBatch.Push(itemPath)

                        PostMessage(0x111, ID_FILE_EXIT, 0,, "ahk_id " targetHwnd)

                        if this.SuspendedScripts.Has(itemPath)

                            this.SuspendedScripts.Delete(itemPath)

                        if this.AutoSuspendedMap.Has(itemPath)

                            this.AutoSuspendedMap.Delete(itemPath)

                        successCount++

                    }

                    else if (actionType = "Suspend") {

                        local curSusp := this.IsScriptSuspended(targetHwnd, itemPath)

                        if (curSusp != desiredSuspend) {

                            PostMessage(0x111, ID_FILE_SUSPEND, 0,, "ahk_id " targetHwnd)

                            this.SuspendedScripts[itemPath] := desiredSuspend

                            if (!desiredSuspend)

                                this.AutoSuspendedMap[itemPath] := false

                            successCount++

                        } else {

                            this.SuspendedScripts[itemPath] := curSusp

                        }

                    }

                    else if (actionType = "Reload") {

                        if (item.Has("isMaster") && item["isMaster"]) {
                            this.RestoreMasterSuspendedIncludes(itemPath)
                        }

                        PostMessage(0x111, ID_FILE_RELOAD, 0,, "ahk_id " targetHwnd)

                        this.SuspendedScripts[itemPath] := false

                        this.AutoSuspendedMap[itemPath] := false

                        if (item.Has("children")) {
                            for ch in item["children"] {
                                ch["indivSuspended"] := false
                                this.SuspendedScripts[ch["path"]] := false
                                this.AutoSuspendedMap[ch["path"]] := false
                            }
                        }

                        successCount++

                    }

                    Sleep(40)

                }

            }



            if (actionType = "Kill" && killedBatch.Length > 0) {

                this.ActionHistory.Push({type: "process_kill", paths: killedBatch, ts: A_TickCount})

            }



            local suffix := (successCount == 1) ? " script" : " scripts"

            local statusColor := "success"

            local statusMsg := actionType "ed " successCount suffix



            if (actionType = "Kill") {

                statusColor := "kill"

                statusMsg := "Killed " successCount suffix

            } else if (actionType = "Suspend") {

                if (desiredSuspend) {

                    statusColor := "suspend"

                    statusMsg := "Suspended " successCount suffix

                } else {

                    statusColor := "success"

                    statusMsg := "Resumed " successCount suffix

                }

            }



            this.ShowStatus(statusMsg, 3000, statusColor)

        } finally {

            DetectHiddenWindows(prevDHW)

            this.ToggleButtons(true)

            this.UpdateButtonStates()

            this.IsProcessing := false

        }



        local refreshDelay := (actionType = "Kill") ? -900 : -350

        SetTimer(() => this.RefreshScripts(), refreshDelay)



        try WinActivate("ahk_id " this.MainGui.Hwnd)

        this.ScriptList.Focus()

    }



    ; ==============================================================================

    ; Quick Actions Menu & ListView Context Menu

    ; ==============================================================================

    ShowQuickActionsMenu() {
        AHK_EnableDarkMenus()
        qMenu := Menu()
        qMenu.Add("Run / Launch AHK Script(s)...`tCtrl+O", (*) => this.LaunchAhkScripts())
        qMenu.Add("Add Scripts to Master...", (*) => this.OpenAddToMasterWindow())

        local rect := Buffer(16, 0)
        DllCall("GetWindowRect", "Ptr", this.BtnQuickActions.Hwnd, "Ptr", rect)
        local menuX := NumGet(rect, 0, "Int")
        local menuY := NumGet(rect, 12, "Int") + 2

        CoordMode("Menu", "Screen")
        this.IsDialogActive := true
        try {
            qMenu.Show(menuX, menuY)
        } finally {
            this.IsDialogActive := false
        }
    }

    LaunchAllStartupScriptsNow() {
        if (this.GuardLockMode())
            return
        if (!IsObject(this.StartupScripts) || this.StartupScripts.Length == 0) {
            this.ShowStatus("No Startup scripts configured in Settings", 2500, "warning")
            return
        }
        local toLaunch := []
        local alreadyUp := 0
        for scriptPath in this.StartupScripts {
            if (!FileExist(scriptPath))
                continue
            SplitPath(scriptPath, , , &fExt)
            if (StrLower(fExt) != "ahk")
                continue
            if (this.IsStartupItemRunning(scriptPath)) {
                alreadyUp++
                continue
            }
            toLaunch.Push(scriptPath)
        }
        if (toLaunch.Length == 0) {
            if (alreadyUp > 0)
                this.ShowStatus("All Startup scripts are already running", 2500, "info")
            else
                this.ShowStatus("Startup script files not found", 2500, "warning")
            return
        }
        local totalDelay := (toLaunch.Length - 1) * 280
        this.SuppressAutoReloadUntil := A_TickCount + Max(6500, totalDelay + 4500)
        for idx, sp in toLaunch {
            this.PreseedScriptModTimes(sp)
            this.ExpandedMasters[sp] := true
            local delayMs := (idx - 1) * 280
            if (delayMs <= 0)
                this.LaunchStartupItem(sp)
            else
                SetTimer(ObjBindMethod(this, "LaunchStartupItem", sp), -delayMs)
        }
        this.ShowStatus("Launching " toLaunch.Length " Startup item(s)...", 3000, "success")
        SetTimer(() => this.RefreshScripts(), -(totalDelay + 750))
        SetTimer(() => this.RefreshScripts(), -(totalDelay + 1850))
    }

    ReorderChildInMaster(childItem, direction, skipUndo := false) {
        if (!IsObject(childItem) || !childItem.Has("parentPath") || !childItem.Has("path"))
            return
        local masterPath := childItem["parentPath"]
        local childPath := childItem["path"]
        if (!FileExist(masterPath))
            return

        SplitPath(masterPath, &mFileName, &mDir)
        local content := ""
        try content := FileRead(masterPath, "UTF-8")
        if (content = "")
            return

        local rawLines := StrSplit(content, "`n", "`r")
        local incEntries := []
        local seenMap := Map()

        for lineIdx, rawLine in rawLines {
            local checkLine := Trim(rawLine)
            if RegExMatch(checkLine, "i)^;\s*\[AHK_SUSPENDED\]\s*(.+)$", &sm)
                checkLine := Trim(sm[1])

            if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                local incPath := Trim(m[1])
                local fullPath := incPath
                if !RegExMatch(incPath, "^[A-Za-z]:\\")
                    fullPath := mDir "\" incPath
                if FileExist(fullPath) && StrCompare(fullPath, A_ScriptFullPath, false) != 0 && !RegExMatch(fullPath, "i)(?:^|\\)AHK_Manager[^\\]*\.ahk$") && !seenMap.Has(StrLower(fullPath)) {
                    seenMap[StrLower(fullPath)] := true
                    incEntries.Push({lineIdx: lineIdx, fullPath: fullPath})
                }
            }
        }

        local curPos := 0
        for idx, ent in incEntries {
            if (StrCompare(ent.fullPath, childPath, false) == 0) {
                curPos := idx
                break
            }
        }
        if (curPos < 1)
            return

        local targetPos := curPos
        if (IsObject(direction) && direction.HasOwnProp("toIndex")) {
            targetPos := Max(1, Min(incEntries.Length, direction.toIndex))
        } else if (direction = "top") {
            targetPos := 1
        } else if (direction = "bottom") {
            targetPos := incEntries.Length
        } else {
            targetPos := curPos + direction
        }
        if (targetPos < 1 || targetPos > incEntries.Length || targetPos == curPos)
            return

        local movedLine := rawLines[incEntries[curPos].lineIdx]
        if (targetPos < curPos) {
            local idxShift := curPos
            while (idxShift > targetPos) {
                rawLines[incEntries[idxShift].lineIdx] := rawLines[incEntries[idxShift - 1].lineIdx]
                idxShift -= 1
            }
            rawLines[incEntries[targetPos].lineIdx] := movedLine
        } else {
            local idxShift := curPos
            while (idxShift < targetPos) {
                rawLines[incEntries[idxShift].lineIdx] := rawLines[incEntries[idxShift + 1].lineIdx]
                idxShift += 1
            }
            rawLines[incEntries[targetPos].lineIdx] := movedLine
        }

        local newContent := ""
        for idx, l in rawLines
            newContent .= (idx > 1 ? "`r`n" : "") l

        try {
            local f := FileOpen(masterPath, "w", "UTF-8")
            f.Write(newContent)
            f.Close()
        } catch as err {
            this.ShowStatus("Failed to update Master file: " err.Message, 3500, "error")
            return
        }

        ; Sync file watcher BEFORE reloading so WatchScriptFileChanges never double-reloads the Master
        this.SyncWatcherAfterMove(masterPath)
        this.SuppressAutoReloadUntil := A_TickCount + 3000

        ; Reload parent Master cleanly if running so execution order also matches
        this.SafeReloadScriptByPath(masterPath)

        if (!skipUndo) {
            this.PushUndo({
                type: "master_snapshot",
                masters: [{path: masterPath, content: content}],
                closePaths: [],
                launchPaths: [],
                fileMoves: [],
                label: "Restored " childItem["name"] " to #" curPos " in " mFileName
            })
        }

        local moveVerb := IsObject(direction) ? "Moved to #" targetPos ": " : (direction = "top" ? "Moved to Top: " : (direction = "bottom" ? "Moved to Bottom: " : (direction < 0 ? "Moved Up: " : "Moved Down: ")))
        this.ShowStatus(moveVerb childItem["name"] " in " mFileName, 2500, "success")
        SetTimer(() => this.RestoreSystemCursor(), -450)
        if (this.SortMode != "") {
            this.SortMode := ""
            this.SortAsc := true
            this.UpdateColumnSortHeaders()
        }
        this.RefreshScripts()
        SetTimer(() => this.RefreshScripts(), -600)
    }

    ReorderTopScript(scriptItem, direction) {
        if (!IsObject(scriptItem) || !scriptItem.Has("name") || this.AllScripts.Length <= 1)
            return

        ; Snapshot current visible top-level order
        local orderList := []
        local curPos := 0
        for idx, it in this.AllScripts {
            orderList.Push(it["name"])
            if (StrCompare(it["path"], scriptItem["path"], false) == 0 || StrCompare(it["name"], scriptItem["name"], false) == 0)
                curPos := idx
        }
        if (curPos < 1)
            return

        local targetPos := curPos
        if (IsObject(direction) && direction.HasOwnProp("toIndex")) {
            targetPos := Max(1, Min(orderList.Length, direction.toIndex))
        } else if (direction = "top") {
            targetPos := 1
        } else if (direction = "bottom") {
            targetPos := orderList.Length
        } else {
            targetPos := curPos + direction
        }
        if (targetPos < 1 || targetPos > orderList.Length || targetPos == curPos)
            return

        local prevOrder := orderList.Clone()
        local movedName := orderList.RemoveAt(curPos)
        orderList.InsertAt(targetPos, movedName)
        this.TopScriptOrder := orderList
        this.SaveSettings()
        this.PushUndo({type: "reorder_top", prevOrder: prevOrder, name: scriptItem["name"]})

        local verb := IsObject(direction) ? "Moved to #" targetPos ": " : (direction = "top" ? "Moved to Top: " : (direction = "bottom" ? "Moved to Bottom: " : (direction < 0 ? "Moved Up: " : "Moved Down: ")))
        this.ShowStatus(verb scriptItem["name"], 2200, "success")
        this.AllScripts := this.SortList(this.AllScripts)
        this.RenderDisplayList()
    }

    OnListContextMenu(ctrl, itemRow, isRightClick, x, y) {
        return
    }



    CopyManagerScriptFile() {
        if (this.GuardLockMode())
            return

        if !FileExist(A_ScriptFullPath) {

            this.ShowStatus("AHK Manager file not found on disk", 3000, "warning")

            return

        }

        if this.CopyFilesToClipboard([A_ScriptFullPath], false) {

            this.ShowStatus("Copied AHK Manager file to clipboard (Ctrl+V to paste)", 3500, "success")

        } else {

            this.ShowStatus("Failed to copy AHK Manager file to clipboard", 3000, "warning")

        }

    }

    CopySelectedScriptFiles(fallbackItem := "") {
        local paths := []
        local sel := this.GetSelectedScripts()
        local clickedIncluded := false

        if (IsObject(fallbackItem) && fallbackItem.Has("path")) {
            for s in sel {
                if (StrCompare(s["path"], fallbackItem["path"], false) == 0) {
                    clickedIncluded := true
                    break
                }
            }
        }

        if (clickedIncluded && sel.Length > 0) {
            for s in sel {
                if (s.Has("path") && FileExist(s["path"]))
                    paths.Push(s["path"])
            }
        } else if (IsObject(fallbackItem) && fallbackItem.Has("path") && FileExist(fallbackItem["path"])) {
            paths.Push(fallbackItem["path"])
        }

        if (paths.Length == 0) {
            this.ShowStatus("Script file not found on disk", 3000, "warning")
            return
        }

        if this.CopyFilesToClipboard(paths, false) {
            if (paths.Length == 1) {
                SplitPath(paths[1], &fName)
                this.ShowStatus("Copied " fName " to clipboard (Ctrl+V to paste)", 3500, "success")
            } else {
                this.ShowStatus("Copied " paths.Length " script files to clipboard (Ctrl+V to paste)", 3500, "success")
            }
        } else {
            this.ShowStatus("Failed to copy script file to clipboard", 3000, "warning")
        }
    }

    TrackFileDialogDir(dlgTitle) {

        try {

            local dlgHwnd := WinExist(dlgTitle " ahk_class #32770")

            if (!dlgHwnd)

                return

            ; Read Windows File Explorer dialog address bar ("Address: C:\...")

            for ctrl in WinGetControls("ahk_id " dlgHwnd) {

                if (InStr(ctrl, "ToolbarWindow32")) {

                    local txt := ""

                    try txt := ControlGetText(ctrl, "ahk_id " dlgHwnd)

                    if RegExMatch(txt, "^[^:]+:\s*([A-Za-z]:\\.+)$", &m) {

                        local p := Trim(m[1])

                        if (DirExist(p)) {

                            this.LastRunScriptDir := p

                            return

                        }

                    }

                }

            }

        }

    }



    LaunchAhkScripts() {
        if (this.GuardLockMode())
            return

        local initDir := ""

        if (this.LastRunScriptDir != "" && DirExist(this.LastRunScriptDir))

            initDir := this.LastRunScriptDir

        else if (this.DefaultScriptDir != "" && DirExist(this.DefaultScriptDir))

            initDir := this.DefaultScriptDir

        else

            initDir := A_MyDocuments



        local dlgTitle := "Select AHK Script(s) to Run"

        local prevDir := this.LastRunScriptDir

        local trackFn := () => this.TrackFileDialogDir(dlgTitle)

        SetTimer(trackFn, 120)



        this.IsDialogActive := true

        local selected := ""

        try {

            selected := FileSelect("M3", initDir, dlgTitle, "AutoHotkey Scripts (*.ahk)")

        } finally {

            SetTimer(trackFn, 0)

            this.IsDialogActive := false

        }



        if (IsObject(selected) && selected.Length > 0) {

            SplitPath(selected[1], , &pickedDir)

            if (pickedDir != "" && DirExist(pickedDir))

                this.LastRunScriptDir := pickedDir

        }



        if (this.LastRunScriptDir != "" && this.LastRunScriptDir != prevDir)

            this.SaveSettings()



        if (!IsObject(selected) || selected.Length == 0)

            return

        local launchedCount := 0
        local alreadyCount := 0
        local lastLaunchedName := ""

        for scriptPath in selected {
            if (!FileExist(scriptPath))
                continue
            if (StrCompare(scriptPath, A_ScriptFullPath, false) == 0)
                continue
            if (this.IsScriptRunning(scriptPath)) {
                alreadyCount++
                continue
            }
            try {
                Run('"' A_AhkPath '" "' scriptPath '"')
                launchedCount++
                SplitPath(scriptPath, &lastLaunchedName)
            }
        }

        if (launchedCount > 0) {
            local msg := (launchedCount == 1) ? ("Launched " lastLaunchedName) : ("Launched " launchedCount " scripts")
            if (alreadyCount > 0)
                msg .= " (" alreadyCount " already running)"
            this.ShowStatus(msg, 3500, "success")
            SetTimer(() => this.RefreshScripts(), -600)
        } else if (alreadyCount > 0) {
            this.ShowStatus("Selected script(s) are already running", 3000, "warning")
        } else {
            this.ShowStatus("Could not launch selected script(s)", 3000, "warning")
        }
    }

    OpenRenameScriptDialog(item) {
        if (!IsObject(item) || !item.Has("path") || !FileExist(item["path"])) {
            this.ShowStatus("Script file not found on disk", 3000, "warning")
            return
        }

        local oldPath := item["path"]
        SplitPath(oldPath, &oldFileName, &oldDir, , &oldNameNoExt)

        local rGui := Gui("-MinimizeBox -MaximizeBox +Owner" this.MainGui.Hwnd, "Rename Script")
        rGui.BackColor := "121216"
        rGui.SetFont("s9", "Segoe UI")

        local lbl := rGui.AddText("x14 y12 w352 h18 c00dd77 BackgroundTrans", "New name for: " oldFileName)
        lbl.SetFont("s9 Bold", "Segoe UI")

        local edName := rGui.AddEdit("x14 y36 w352 h26 Background0d0d11 c00ee88 -E0x200 +Border", oldNameNoExt)
        edName.SetFont("s10 Bold", "Segoe UI")
        DllCall("uxtheme\SetWindowTheme", "Ptr", edName.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)

        local errLbl := rGui.AddText("x14 y66 w352 h16 cffaa44 BackgroundTrans", "")
        errLbl.SetFont("s8", "Segoe UI")

        local btnOk := rGui.AddButton("x170 y88 w95 h26 Default -0x10000", "Rename")
        btnOk.SetFont("s9 Bold", "Segoe UI")

        local btnCancel := rGui.AddButton("x271 y88 w95 h26 -0x10000", "Cancel")
        btnCancel.SetFont("s9 Bold", "Segoe UI")

        closeDlg(*) {
            this.IsDialogActive := false
            try rGui.Destroy()
        }

        doRename(*) {
            local rawNew := Trim(edName.Value)
            if (rawNew = "") {
                errLbl.Value := "Please enter a valid name."
                return
            }
            if RegExMatch(rawNew, '[\\/:*?"<>|]') {
                errLbl.Value := 'Name cannot contain \ / : * ? " < > |'
                return
            }
            local newFileName := RegExMatch(rawNew, "i)\.ahk$") ? rawNew : (rawNew ".ahk")
            if (StrCompare(newFileName, oldFileName, false) == 0) {
                closeDlg()
                return
            }
            local newPath := oldDir "\" newFileName
            if FileExist(newPath) {
                errLbl.Value := "A file with this name already exists."
                return
            }
            closeDlg()
            this.ExecuteRenameScript(item, oldPath, newPath)
        }

        btnOk.OnEvent("Click", doRename)
        btnCancel.OnEvent("Click", closeDlg)
        rGui.OnEvent("Close", closeDlg)
        rGui.OnEvent("Escape", closeDlg)

        this.IsDialogActive := true
        rGui.Show("w380 h126 Center")
        this.ApplySolidDarkTheme(rGui)
        edName.Focus()
        SendMessage(0x00B1, 0, -1, edName.Hwnd) ; Select all text for quick typing
    }

    ExecuteRenameScript(item, oldPath, newPath) {
        SplitPath(oldPath, &oldFileName, &oldDir)
        SplitPath(newPath, &newFileName, &newDir)

        local isChild := item.Has("isChild") && item["isChild"]
        local parentPath := (isChild && item.Has("parentPath")) ? item["parentPath"] : ""
        local oldHwnd := (!isChild && item.Has("id")) ? item["id"] : 0

        try {
            FileMove(oldPath, newPath, false)
        } catch as err {
            this.ShowStatus("Failed to rename: " err.Message, 3500, "warning")
            return
        }

        ; Migrate any saved custom note to the new path
        local oldNote := this.LoadScriptNote(oldPath)
        if (oldNote != "")
            this.SaveScriptNoteForPath(newPath, oldNote)

        ; If child script, update its #Include line inside the parent Master and reload the Master
        if (isChild && parentPath != "" && FileExist(parentPath)) {
            SplitPath(parentPath, , &pDir)
            try {
                local pContent := FileRead(parentPath, "UTF-8")
                local newLines := []
                local updatedInc := false
                for rawLine in StrSplit(pContent, "`n", "`r") {
                    local trimmed := Trim(rawLine)
                    if RegExMatch(trimmed, "i)^(#Include(?:Again)?\s+[\*<\x22\x27]?)([^\x22\x27>]+)([\x22\x27>]?.*)$", &m) {
                        local incPath := Trim(m[2])
                        local resolved := RegExMatch(incPath, "^[A-Za-z]:\\") ? incPath : (pDir "\" incPath)
                        SplitPath(resolved, &incFileName)
                        if (StrCompare(resolved, oldPath, false) == 0 || StrCompare(incFileName, oldFileName, false) == 0) {
                            local newInc := StrReplace(incPath, oldFileName, newFileName)
                            newLines.Push(m[1] newInc m[3])
                            updatedInc := true
                            continue
                        }
                    }
                    newLines.Push(rawLine)
                }
                if (updatedInc) {
                    local joined := ""
                    for idx, l in newLines
                        joined .= (idx > 1 ? "`r`n" : "") l
                    local fP := FileOpen(parentPath, "w", "UTF-8")
                    fP.Write(joined)
                    fP.Close()
                }
            }

            this.PreseedScriptModTimes(parentPath)
            this.SuppressAutoReloadUntil := A_TickCount + 6500
            if (this.IsScriptRunning(parentPath))
                this.SafeRestartMasters([parentPath], "Renamed " oldFileName " -> " newFileName, "success")
        } else {
            ; Standalone or Master script: preserve expand state, close old instance, launch renamed script
            if (this.ExpandedMasters.Has(oldPath)) {
                this.ExpandedMasters[newPath] := this.ExpandedMasters[oldPath]
                this.ExpandedMasters.Delete(oldPath)
            }
            if (oldHwnd) {
                local prevDHW := A_DetectHiddenWindows
                DetectHiddenWindows(true)
                try PostMessage(0x111, 65405, 0,, "ahk_id " oldHwnd) ; ID_FILE_EXIT
                DetectHiddenWindows(prevDHW)
                Sleep(120)
            }
            try Run('"' A_AhkPath '" "' newPath '"')
        }

        if (this.IsScriptInfoOpen && StrCompare(this.ScriptInfoCurrentPath, oldPath, false) == 0) {
            item["path"] := newPath
            item["name"] := newFileName
            this.UpdateScriptInfoPopout(item)
        }

        this.ShowStatus("Renamed " oldFileName " -> " newFileName, 3500, "success")
        SetTimer(() => this.RefreshScripts(), -600)
    }

    ; ==============================================================================
    ; Taskbar Jump List Identity ("AHK Manager" + Briefcase Logo on Right-Click)
    ; ==============================================================================
    ApplyTaskbarAppIdentity(hwnd) {
        if (!hwnd)
            return
        try {
            local iid := Buffer(16, 0)
            DllCall("ole32\CLSIDFromString", "WStr", "{886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99}", "Ptr", iid)
            local pStore := 0
            if (DllCall("shell32\SHGetPropertyStoreForWindow", "Ptr", hwnd, "Ptr", iid, "Ptr*", &pStore) == 0 && pStore) {
                this.SetWindowPropStr(pStore, 5, "AHK.Manager.Enhanced.App")
                this.SetWindowPropStr(pStore, 4, "AHK Manager")
                if (this.TrayIconFilePath != "" && FileExist(this.TrayIconFilePath))
                    this.SetWindowPropStr(pStore, 3, this.TrayIconFilePath ",0")
                this.SetWindowPropStr(pStore, 2, '"' A_AhkPath '" "' A_ScriptFullPath '"')
                ComCall(7, pStore) ; Commit
                ObjRelease(pStore)
            }
        }
    }

    SetWindowPropStr(pStore, pid, strVal) {
        local pkey := Buffer(20, 0)
        DllCall("ole32\CLSIDFromString", "WStr", "{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}", "Ptr", pkey)
        NumPut("UInt", pid, pkey, 16)

        local pv := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        NumPut("UShort", 31, pv, 0) ; VT_LPWSTR
        NumPut("Ptr", StrPtr(strVal), pv, 8)
        ComCall(6, pStore, "Ptr", pkey, "Ptr", pv) ; SetValue
    }

    CenterSearchBoxText() {
        if (!this.SearchBox)
            return
        try {
            local hwnd := this.SearchBox.Hwnd
            local rc := Buffer(16, 0)
            if !DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rc)
                return
            local clientW := NumGet(rc, 8, "Int")
            local clientH := NumGet(rc, 12, "Int")

            local tmHeight := 16
            local hFont := SendMessage(0x0031, 0, 0, hwnd) ; WM_GETFONT
            local hDC := DllCall("GetDC", "Ptr", hwnd, "Ptr")
            if (hDC) {
                local oldFont := hFont ? DllCall("SelectObject", "Ptr", hDC, "Ptr", hFont, "Ptr") : 0
                local tm := Buffer(60, 0) ; TEXTMETRICW
                if DllCall("GetTextMetricsW", "Ptr", hDC, "Ptr", tm)
                    tmHeight := NumGet(tm, 0, "Int")
                if (oldFont)
                    DllCall("SelectObject", "Ptr", hDC, "Ptr", oldFont, "Ptr")
                DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", hDC)
            }

            local topPad := Max(0, Floor((clientH - tmHeight) / 2))
            local padX := 5
            local fmtRc := Buffer(16, 0)
            NumPut("Int", padX, fmtRc, 0)
            NumPut("Int", topPad, fmtRc, 4)
            NumPut("Int", Max(padX + 10, clientW - padX), fmtRc, 8)
            NumPut("Int", clientH, fmtRc, 12)
            SendMessage(0x00B3, 0, fmtRc.Ptr, hwnd) ; EM_SETRECT
        }
    }

    ; ==============================================================================
    ; Drag-and-Drop Transfer Between Master Scripts
    ; ==============================================================================
    FindMasterByPath(masterPath) {
        for item in this.AllScripts {
            if (item.Has("isMaster") && item["isMaster"] && StrCompare(item["path"], masterPath, false) == 0)
                return item
        }
        return ""
    }

    FindDisplayRowByPath(scriptPath, mastersOnly := false) {
        for idx, item in this.DisplayList {
            if (mastersOnly && !(item.Has("isMaster") && item["isMaster"]))
                continue
            if (StrCompare(item["path"], scriptPath, false) == 0)
                return idx - 1 ; 0-based row index for ListView
        }
        return -1
    }

    HasAnyMasterTarget(excludeMasterPath := "") {
        for item in this.AllScripts {
            if (item.Has("isMaster") && item["isMaster"] && StrCompare(item["path"], excludeMasterPath, false) != 0)
                return true
        }
        return false
    }

    CancelScriptDrag(hwnd := 0) {
        local wasDragging := this.IsDraggingScript
        this.IsDraggingScript := false
        this.DragMouseButton := ""
        this.DragCandidateRow := 0
        this.DragCandidateItem := ""
        this.DragCandidateItems := []
        this.DragPendingSingleClickRow := 0
        this.DragActionMode := ""
        this.DragTargetIndex := 0
        this.DragHoverRow := -1
        this.DragTargetMaster := ""
        ToolTip()
        if (wasDragging) {
            try DllCall("ReleaseCapture")
            if (hwnd)
                DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", 0)
            else if (this.ScriptList)
                DllCall("InvalidateRect", "Ptr", this.ScriptList.Hwnd, "Ptr", 0, "Int", 0)
        }
    }

    ResolveMasterScriptsDir(masterPath) {
        SplitPath(masterPath, , &mDir, , &mNameNoExt)
        if (InStr(mNameNoExt, "Gaming") && DirExist(mDir "\Gaming Master Scripts"))
            return mDir "\Gaming Master Scripts"
        if (StrCompare(mNameNoExt, "Master", false) == 0 && DirExist(mDir "\All Main Master Scripts"))
            return mDir "\All Main Master Scripts"
        if DirExist(mDir "\" mNameNoExt " Scripts")
            return mDir "\" mNameNoExt " Scripts"
        return mDir
    }

    SyncWatcherAfterMove(extraPaths*) {
        this.LastAutoReloadTick := A_TickCount
        for p in extraPaths {
            if (p != "" && FileExist(p)) {
                try this.FileModTimes[StrLower(p)] := this.GetFileChangeSig(p)
            }
        }
        for item in this.AllScripts {
            local mPath := item.Has("path") ? item["path"] : ""
            if (mPath != "" && FileExist(mPath)) {
                try this.FileModTimes[StrLower(mPath)] := this.GetFileChangeSig(mPath)
                SplitPath(mPath, , &mDir, , &mNoExt)
                local candDirs := [mDir "\" mNoExt " Scripts"]
                if (StrCompare(mNoExt, "Master", false) == 0)
                    candDirs.Push(mDir "\All Main Master Scripts")
                for cDir in candDirs {
                    if (!DirExist(cDir))
                        continue
                    local dk := StrLower(cDir)
                    local knownMap := Map()
                    loop files, cDir "\*.ahk" {
                        knownMap[StrLower(A_LoopFileFullPath)] := true
                        try this.FileModTimes[StrLower(A_LoopFileFullPath)] := this.GetFileChangeSig(A_LoopFileFullPath)
                    }
                    this.KnownFolderScripts[dk] := knownMap
                }
            }
            if (item.Has("children") && item["children"].Length > 0) {
                for ch in item["children"] {
                    local cPath := ch.Has("path") ? ch["path"] : ""
                    if (cPath != "" && FileExist(cPath)) {
                        try this.FileModTimes[StrLower(cPath)] := this.GetFileChangeSig(cPath)
                    }
                }
            }
        }
    }

    SafeReloadScriptByPath(scriptPath) {
        if (scriptPath = "" || !FileExist(scriptPath))
            return
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        local matchingHwnds := []
        try {
            local winList := WinGetList("ahk_class AutoHotkey")
            for hwnd in winList {
                local title := ""
                try title := WinGetTitle("ahk_id " hwnd)
                if (title = "")
                    continue
                local winPath := RegExReplace(title, " - AutoHotkey v[\d\.]+.*$", "")
                if (StrCompare(winPath, scriptPath, false) == 0)
                    matchingHwnds.Push(hwnd)
            }
        }
        if (matchingHwnds.Length > 1) {
            ; Close any duplicate extra instances first, keep only the first one to reload
            local idx := 2
            while (idx <= matchingHwnds.Length) {
                try PostMessage(0x111, 65405, 0,, "ahk_id " matchingHwnds[idx]) ; ID_FILE_EXIT
                idx += 1
            }
            Sleep(120)
        }
        if (matchingHwnds.Length >= 1 && WinExist("ahk_id " matchingHwnds[1])) {
            try PostMessage(0x111, 65400, 0,, "ahk_id " matchingHwnds[1]) ; ID_FILE_RELOAD
        }
        DetectHiddenWindows(prevDHW)
    }

    OpenScriptLocation(scriptItem) {

        if (!IsObject(scriptItem) || !scriptItem.Has("path"))

            return

        local sp := scriptItem["path"]

        if (sp = "" || !FileExist(sp)) {

            this.ShowStatus("Script file not found on disk", 2500, "warning")

            return

        }

        try {

            Run('explorer.exe /select,"' sp '"')

            this.ShowStatus("Opened folder for " scriptItem["name"], 2200, "info")

        } catch as err {

            this.ShowStatus("Could not open folder: " err.Message, 3000, "warning")

        }

    }



    DeleteSelectedScripts(fallbackItem, permanent := false) {

        if (this.IsProcessing) {

            this.ShowStatus("Still processing previous action...", 1500, "warning")

            return

        }



        local targets := []

        local seen := Map()

        local clickedInSel := false

        for selIt in this.GetSelectedScripts() {

            if (!IsObject(selIt) || !selIt.Has("path"))

                continue

            local sp := selIt["path"]

            if (sp = "" || StrCompare(sp, A_ScriptFullPath, false) == 0)

                continue

            local k := StrLower(sp)

            if (!seen.Has(k)) {

                seen[k] := true

                targets.Push(selIt)

                if (IsObject(fallbackItem) && fallbackItem.Has("path") && StrCompare(sp, fallbackItem["path"], false) == 0)

                    clickedInSel := true

            }

        }

        if ((targets.Length == 0 || !clickedInSel) && IsObject(fallbackItem) && fallbackItem.Has("path")) {

            if (StrCompare(fallbackItem["path"], A_ScriptFullPath, false) != 0)

                targets := [fallbackItem]

        }



        if (targets.Length == 0) {

            this.ShowStatus("No deletable script selected", 2500, "warning")

            return

        }



        ; Build confirmation prompt

        local namePreview := ""

        local maxShow := Min(targets.Length, 8)

        loop maxShow {

            namePreview .= "• " targets[A_Index]["name"] "`n"

        }

        if (targets.Length > maxShow)

            namePreview .= "... and " (targets.Length - maxShow) " more`n"



        local titleStr := permanent ? "Delete Permanently" : "Move to Recycle Bin"

        local bodyStr := permanent

            ? ("Permanently delete " targets.Length " script(s) from disk?`nThis CANNOT be undone!`n`n" namePreview)

            : ("Move " targets.Length " script(s) to the Recycle Bin?`n`n" namePreview)

        ; 0x134 = Yes/No + Warning Icon + Default Button 2 (No) for permanent delete

        ; 0x24  = Yes/No + Question Icon for Recycle Bin

        local mbFlags := permanent ? 0x134 : 0x24



        this.IsDialogActive := true

        local resp := MsgBox(bodyStr, titleStr, mbFlags)

        this.IsDialogActive := false

        if (resp != "Yes")

            return



        this.IsProcessing := true

        this.SuppressAutoReloadUntil := A_TickCount + 4500



        local affectedMasters := []

        local affectedMasterSet := Map()

        local deletedCount := 0

        local failedCount := 0



        try {

            ; 1. Remove any child #Include lines from their parent Master(s)

            local byMaster := Map()

            for it in targets {

                if (it.Has("isChild") && it["isChild"] && it.Has("parentPath") && FileExist(it["parentPath"])) {

                    local mk := StrLower(it["parentPath"])

                    if (!byMaster.Has(mk))

                        byMaster[mk] := {path: it["parentPath"], items: []}

                    byMaster[mk].items.Push(it)

                }

            }



            for mk, mInfo in byMaster {

                local mPath := mInfo.path

                SplitPath(mPath, , &mDir)

                try {

                    local content := FileRead(mPath, "UTF-8")

                    local kept := []

                    local changed := false

                    for rawLine in StrSplit(content, "`n", "`r") {

                        local trimmed := Trim(rawLine)

                        local checkLine := trimmed

                        if RegExMatch(checkLine, "i)^;\s*\[(?:AHK_SUSPENDED|AHK_AUTOPAUSE)\]\s*(.+)$", &sm)

                            checkLine := Trim(sm[1])

                        local removeLine := false

                        if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {

                            local incP := Trim(m[1])

                            local resolved := RegExMatch(incP, "^[A-Za-z]:\\") ? incP : (mDir "\" incP)

                            SplitPath(resolved, &incName)

                            for delIt in mInfo.items {

                                SplitPath(delIt["path"], &delName)

                                if (StrCompare(resolved, delIt["path"], false) == 0 || StrCompare(incName, delName, false) == 0) {

                                    removeLine := true

                                    changed := true

                                    break

                                }

                            }

                        }

                        if (!removeLine)

                            kept.Push(rawLine)

                    }

                    if (changed) {

                        local outTxt := ""

                        for idx, ln in kept

                            outTxt .= (idx > 1 ? "`r`n" : "") ln

                        outTxt := this.EnsureMasterSingleInstance(outTxt)

                        local f := FileOpen(mPath, "w", "UTF-8")

                        f.Write(outTxt)

                        f.Close()

                        if (!affectedMasterSet.Has(mk)) {

                            affectedMasterSet[mk] := true

                            affectedMasters.Push(mPath)

                        }

                    }

                }

            }



            ; 2. Close any standalone running instances of the files to delete so Windows unlocks them

            for it in targets {

                local sp := it["path"]

                local insts := this.GetAllScriptInstances(sp)

                for inst in insts {

                    if (inst.hwnd && WinExist("ahk_id " inst.hwnd)) {

                        try PostMessage(0x111, 65405, 0,, "ahk_id " inst.hwnd)

                    }

                }

            }

            Sleep(180)

            for it in targets {

                local sp := it["path"]

                local insts := this.GetAllScriptInstances(sp)

                for inst in insts {

                    if (inst.pid && ProcessExist(inst.pid)) {

                        try ProcessClose(inst.pid)

                    }

                }

            }



            ; 3. Move to Recycle Bin or Delete Permanently

            for it in targets {

                local sp := it["path"]

                if (!FileExist(sp))

                    continue

                try {

                    if (permanent)

                        FileDelete(sp)

                    else

                        FileRecycle(sp)

                    deletedCount++

                } catch {

                    failedCount++

                }

            }

        } finally {

            this.IsProcessing := false

        }



        local verb := permanent ? "Permanently deleted " : "Moved to Recycle Bin: "

        local statusTxt := verb deletedCount " script(s)" (failedCount > 0 ? (" (" failedCount " failed)") : "")

        local statusKind := (failedCount > 0 && deletedCount == 0) ? "warning" : "success"



        if (affectedMasters.Length > 0) {

            this.SafeRestartMasters(affectedMasters, statusTxt, statusKind)

        } else {

            this.ShowStatus(statusTxt, 3500, statusKind)

            SetTimer(() => this.RefreshScripts(), -350)

        }

    }



    MoveScriptBetweenMasters(scriptItem, targetMaster) {
        if (!IsObject(scriptItem) || !IsObject(targetMaster))
            return
        this.MoveScriptsBatchToMaster([scriptItem], targetMaster)
    }

    MoveScriptsBatchToMaster(scriptItems, targetMaster) {
        if (this.IsProcessing || !IsObject(scriptItems) || scriptItems.Length == 0 || !IsObject(targetMaster))
            return

        local targetMasterPath := targetMaster["path"]
        if (!FileExist(targetMasterPath)) {
            this.ShowStatus("Target Master file not found", 3000, "warning")
            return
        }

        SplitPath(targetMasterPath, &targetMasterName, &targetMasterDir)
        local targetScriptsDir := this.ResolveMasterScriptsDir(targetMasterPath)

        ; Deduplicate & filter valid movable non-Master scripts
        local validItems := []
        local seenSrc := Map()
        for it in scriptItems {
            if (!IsObject(it) || !it.Has("path"))
                continue
            if (it.Has("isMaster") && it["isMaster"])
                continue
            local sp := it["path"]
            if (!FileExist(sp))
                continue
            local sk := StrLower(sp)
            if (seenSrc.Has(sk))
                continue
            local isCh := it.Has("isChild") && it["isChild"]
            local srcM := (isCh && it.Has("parentPath")) ? it["parentPath"] : ""
            if (srcM != "" && StrCompare(srcM, targetMasterPath, false) == 0)
                continue
            seenSrc[sk] := true
            validItems.Push({item: it, srcPath: sp, sourceMasterPath: srcM})
        }

        if (validItems.Length == 0) {
            this.ShowStatus("Selected script(s) are already in " targetMaster["name"], 2500, "warning")
            return
        }

        this.IsProcessing := true
        this.SuppressAutoReloadUntil := A_TickCount + 4500

        try {
            ; 1. Group scripts by source Master so each source Master file is edited ONCE
            local sourceMastersMap := Map()
            for entry in validItems {
                if (entry.sourceMasterPath != "" && FileExist(entry.sourceMasterPath)) {
                    local mk := StrLower(entry.sourceMasterPath)
                    if (!sourceMastersMap.Has(mk))
                        sourceMastersMap[mk] := {path: entry.sourceMasterPath, entries: []}
                    sourceMastersMap[mk].entries.Push(entry)
                }
            }

            local undoSnapMasters := []
            local undoFileMoves := []
            local undoRelaunchStandalone := []

            for mk, smInfo in sourceMastersMap {
                local smPath := smInfo.path
                SplitPath(smPath, , &srcMasterDir)
                try {
                    local srcMasterContent := FileRead(smPath, "UTF-8")
                    local keptLines := []
                    local removedAny := false

                    for rawLine in StrSplit(srcMasterContent, "`n", "`r") {
                        local trimmed := Trim(rawLine)
                        local checkLine := trimmed
                        if RegExMatch(checkLine, "i)^;\s*\[AHK_SUSPENDED\]\s*(.+)$", &smSusp)
                            checkLine := Trim(smSusp[1])

                        local shouldRemove := false
                        if RegExMatch(checkLine, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                            local incPath := Trim(m[1])
                            local resolved := incPath
                            if !RegExMatch(incPath, "^[A-Za-z]:\\")
                                resolved := srcMasterDir "\" incPath
                            SplitPath(resolved, &incFileName)
                            for e in smInfo.entries {
                                SplitPath(e.srcPath, &eFileName)
                                if (StrCompare(resolved, e.srcPath, false) == 0 || StrCompare(incFileName, eFileName, false) == 0) {
                                    shouldRemove := true
                                    removedAny := true
                                    break
                                }
                            }
                        }
                        if (!shouldRemove)
                            keptLines.Push(rawLine)
                    }

                    if (removedAny) {
                        undoSnapMasters.Push({path: smPath, content: srcMasterContent})
                        local newSrcMasterText := ""
                        for idx, l in keptLines
                            newSrcMasterText .= (idx > 1 ? "`r`n" : "") l
                        local fSrc := FileOpen(smPath, "w", "UTF-8")
                        fSrc.Write(newSrcMasterText)
                        fSrc.Close()
                    }
                } catch as err {
                    this.ShowStatus("Failed to update source Master: " err.Message, 3500, "warning")
                }
            }

            ; 2. Move script files into the target Master's scripts folder & collect new #include lines
            local targetContent := ""
            try targetContent := FileRead(targetMasterPath, "UTF-8")
            local existingIncPaths := Map()
            local existingIncNames := Map()
            for rawLine in StrSplit(targetContent, "`n", "`r") {
                local trimmed := Trim(rawLine)
                if RegExMatch(trimmed, "i)^;\s*\[AHK_SUSPENDED\]\s*(.+)$", &smSusp2)
                    trimmed := Trim(smSusp2[1])
                if RegExMatch(trimmed, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m2) {
                    local incP := Trim(m2[1])
                    local resP := incP
                    if !RegExMatch(incP, "^[A-Za-z]:\\")
                        resP := targetMasterDir "\" incP
                    SplitPath(resP, &incFN)
                    existingIncPaths[StrLower(resP)] := true
                    existingIncNames[StrLower(incFN)] := true
                }
            }

            local newIncludeLines := []
            local movedCount := 0
            local lastMovedInfo := ""
            local prefixDir := RTrim(targetMasterDir, "\") "\"

            for entry in validItems {
                local srcPath := entry.srcPath
                SplitPath(srcPath, &srcFileName, &srcDir)
                local finalScriptPath := srcPath

                if (targetScriptsDir != "" && StrCompare(RTrim(srcDir, "\"), RTrim(targetScriptsDir, "\"), false) != 0) {
                    local destFilePath := targetScriptsDir "\" srcFileName
                    try {
                        FileMove(srcPath, destFilePath, true)
                        finalScriptPath := destFilePath
                        undoFileMoves.Push({origPath: srcPath, newPath: destFilePath})
                        local oldNote := this.LoadScriptNote(srcPath)
                        if (oldNote != "")
                            this.SaveScriptNoteForPath(finalScriptPath, oldNote)
                    }
                }

                if (!existingIncPaths.Has(StrLower(finalScriptPath)) && !existingIncNames.Has(StrLower(srcFileName))) {
                    local includeTarget := finalScriptPath
                    local isRelative := false
                    if (StrLen(finalScriptPath) > StrLen(prefixDir) && StrCompare(SubStr(finalScriptPath, 1, StrLen(prefixDir)), prefixDir, false) == 0) {
                        includeTarget := SubStr(finalScriptPath, StrLen(prefixDir) + 1)
                        isRelative := true
                    }
                    local incLine := isRelative ? ("#include " includeTarget) : ('#Include "' includeTarget '"')
                    newIncludeLines.Push(incLine)
                    existingIncPaths[StrLower(finalScriptPath)] := true
                    existingIncNames[StrLower(srcFileName)] := true
                }

                if (entry.sourceMasterPath = "")
                    undoRelaunchStandalone.Push(srcPath)
                movedCount += 1
                lastMovedInfo := {
                    origPath: srcPath,
                    newPath: finalScriptPath,
                    sourceMasterPath: entry.sourceMasterPath,
                    fileName: srcFileName
                }
            }

            ; 3. Insert all new #Include lines into target Master ONCE
            if (newIncludeLines.Length > 0) {
                undoSnapMasters.Push({path: targetMasterPath, content: targetContent})
                try {
                    this.InsertIncludesIntoMaster(targetMasterPath, newIncludeLines)
                } catch as err {
                    this.ShowStatus("Failed to update target Master: " err.Message, 3500, "warning")
                }
            }

            ; 4. Sync file watcher BEFORE reloading Masters so WatchScriptFileChanges never fires a duplicate reload!
            this.SyncWatcherAfterMove(targetMasterPath)
            this.SuppressAutoReloadUntil := A_TickCount + 4500

            ; 5. Close any standalone running instance(s) of scripts just added to Master so they only run inside Master
            local prevDHWMove := A_DetectHiddenWindows
            DetectHiddenWindows(true)
            for entry in validItems {
                local stHwnd := 0
                if (this.IsScriptRunning(entry.srcPath, &stHwnd) && stHwnd)
                    try PostMessage(0x111, 65405, 0,, "ahk_id " stHwnd) ; ID_FILE_EXIT
            }
            DetectHiddenWindows(prevDHWMove)

            ; 6. Expand target Master and collect all affected Masters for zero-duplicate restart
            this.ExpandedMasters[targetMasterPath] := true
            local mastersToRestart := []
            for mk, smInfo in sourceMastersMap {
                mastersToRestart.Push(smInfo.path)
            }
            mastersToRestart.Push(targetMasterPath)

            if (undoSnapMasters.Length > 0) {
                local mLbl := (movedCount == 1 && IsObject(lastMovedInfo)) ? ("Undid move of " lastMovedInfo.fileName) : ("Undid move of " movedCount " scripts")
                this.PushUndo({
                    type: "master_snapshot",
                    masters: undoSnapMasters,
                    closePaths: [],
                    launchPaths: undoRelaunchStandalone,
                    fileMoves: undoFileMoves,
                    label: mLbl
                })
            }
            local finalMsg := ""
            if (movedCount == 1 && IsObject(lastMovedInfo)) {
                local verb := (lastMovedInfo.sourceMasterPath != "") ? "Moved " : "Added "
                finalMsg := verb lastMovedInfo.fileName " -> " targetMasterName
            } else {
                finalMsg := "Moved " movedCount " scripts -> " targetMasterName
            }
        } finally {
            this.IsProcessing := false
        }

        this.RestoreSystemCursor()
        SetTimer(() => this.RestoreSystemCursor(), -450)
        if (IsSet(mastersToRestart) && mastersToRestart.Length > 0) {
            this.SafeRestartMasters(mastersToRestart, finalMsg, "success")
        } else {
            SetTimer(() => this.RefreshScripts(), -750)
        }
    }

    InsertIncludesIntoMaster(masterPath, includeLines) {
        if (!IsObject(includeLines) || includeLines.Length == 0)
            return

        local raw := ""
        try raw := FileRead(masterPath, "UTF-8")
        local lines := StrSplit(raw, "`n", "`r")

        ; Detect the "; INCLUDE OTHER SCRIPTS" section and find its last #include line
        local inIncludeSection := false
        local sawSectionDivider := false
        local sectionHeaderEndIdx := 0
        local lastSectionIncludeIdx := 0
        local lastAnyIncludeIdx := 0

        for idx, line in lines {
            local tr := Trim(line)
            local isInc := RegExMatch(tr, "i)^(?:;\s*\[AHK_SUSPENDED\]\s*)?#Include(?:Again)?\b")
            if (isInc)
                lastAnyIncludeIdx := idx

            if (!inIncludeSection) {
                if (InStr(tr, "INCLUDE OTHER SCRIPTS", false)) {
                    inIncludeSection := true
                    sectionHeaderEndIdx := idx
                }
            } else {
                if (!sawSectionDivider && RegExMatch(tr, "^;-{5,}")) {
                    sawSectionDivider := true
                    sectionHeaderEndIdx := idx
                    continue
                }
                if (isInc) {
                    lastSectionIncludeIdx := idx
                } else if (sawSectionDivider && (RegExMatch(tr, "^;-{5,}") || InStr(tr, "SCRIPT WATCHERS", false))) {
                    ; Reached the next section banner - stop scanning the include block
                    break
                }
            }
        }

        local insertAfterIdx := 0
        if (lastSectionIncludeIdx > 0)
            insertAfterIdx := lastSectionIncludeIdx
        else if (sectionHeaderEndIdx > 0)
            insertAfterIdx := sectionHeaderEndIdx
        else if (lastAnyIncludeIdx > 0)
            insertAfterIdx := lastAnyIncludeIdx

        local outLines := []
        if (insertAfterIdx > 0) {
            for idx, line in lines {
                outLines.Push(line)
                if (idx == insertAfterIdx) {
                    for incLine in includeLines
                        outLines.Push(incLine)
                }
            }
        } else {
            for line in lines
                outLines.Push(line)
            for incLine in includeLines
                outLines.Push(incLine)
        }

        local finalText := ""
        for idx, l in outLines
            finalText .= (idx > 1 ? "`r`n" : "") l

        local fDst := FileOpen(masterPath, "w", "UTF-8")
        fDst.Write(finalText)
        fDst.Close()
    }

    ; ==============================================================================
    ; Script Info Pop-Out Window (Clear Purpose Summary + File Size + Custom Notes)
    ; ==============================================================================
    OpenScriptInfoPopout(targetItem := "") {
        if (this.GuardLockMode())
            return
        if (!IsObject(targetItem)) {
            local sel := this.GetSelectedScripts()
            if (sel.Length > 0) {
                targetItem := sel[1]
            } else {
                local row := this.ScriptList.GetNext(0, "Focused")
                if (row > 0) {
                    local nm := this.ScriptList.GetText(row, 1)
                    if this.ScriptMap.Has(nm)
                        targetItem := this.ScriptMap[nm]
                }
            }
        }

        if (!IsObject(targetItem)) {
            this.ShowStatus("Select a script first to view its info", 2500, "warning")
            return
        }

        if (this.IsScriptInfoOpen && this.ScriptInfoGui) {
            this.UpdateScriptInfoPopout(targetItem)
            this.ScriptInfoGui.Show("NA")
            return
        }

        local popW := 410
        local popH := 465

        local pGui := Gui("-MinimizeBox -MaximizeBox +Owner" this.MainGui.Hwnd, "Script Info")
        pGui.BackColor := "121216"
        pGui.SetFont("s9", "Segoe UI")
        pGui.OnEvent("Close", (*) => this.CloseScriptInfoPopout())
        pGui.OnEvent("Escape", (*) => this.CloseScriptInfoPopout())

        ; Header bar
        pGui.AddText("x0 y0 w" popW " h54 Background18181e")
        this.ScriptInfoTitleLbl := pGui.AddText("x14 y8 w" (popW - 28) " h22 c00dd77 BackgroundTrans +0x80", "")
        this.ScriptInfoTitleLbl.SetFont("s11 Bold", "Segoe UI")

        this.ScriptInfoMetaLbl := pGui.AddText("x14 y31 w" (popW - 28) " h18 c888899 BackgroundTrans +0x80", "")
        this.ScriptInfoMetaLbl.SetFont("s8", "Segoe UI")

        ; Section 1: Clear, plain-language explanation
        local lblWhat := pGui.AddText("x14 y62 w280 h18 c00dd77 BackgroundTrans", "What This Script Does")
        lblWhat.SetFont("s9 Bold", "Segoe UI")

        this.ScriptInfoSummaryBox := pGui.AddEdit("x14 y82 w" (popW - 28) " h218 Multi ReadOnly VScroll Background0d0d11 cE6E6EE -E0x200 +Border", "")
        this.ScriptInfoSummaryBox.SetFont("s9", "Segoe UI")
        DllCall("uxtheme\SetWindowTheme", "Ptr", this.ScriptInfoSummaryBox.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)

        ; Section 2: User custom note
        local lblNote := pGui.AddText("x14 y308 w280 h18 ccccccc BackgroundTrans", "Your Note")
        lblNote.SetFont("s8 Bold", "Segoe UI")

        this.ScriptInfoNoteBox := pGui.AddEdit("x14 y328 w" (popW - 28) " h62 Multi VScroll WantReturn Background0d0d11 c00ee88 -E0x200 +Border", "")
        this.ScriptInfoNoteBox.SetFont("s9", "Segoe UI")
        DllCall("uxtheme\SetWindowTheme", "Ptr", this.ScriptInfoNoteBox.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)

        ; Dedicated bottom Size & Info strip
        pGui.AddText("x14 y398 w" (popW - 28) " h24 Background18181e")
        this.ScriptInfoSizeLbl := pGui.AddText("x22 y402 w210 h16 c00dd77 BackgroundTrans", "Size: --")
        this.ScriptInfoSizeLbl.SetFont("s8 Bold", "Segoe UI")

        this.ScriptInfoStatusLbl := pGui.AddText("x235 y402 w" (popW - 255) " h16 c888899 Right BackgroundTrans +0x80", "")
        this.ScriptInfoStatusLbl.SetFont("s8", "Segoe UI")

        ; Action buttons
        local btnSave := pGui.AddButton("x14 y430 w115 h26 -0x10000", "Save Note")
        btnSave.SetFont("s9 Bold", "Segoe UI")
        btnSave.OnEvent("Click", (*) => this.SaveScriptNote())

        local btnEdit := pGui.AddButton("x137 y430 w115 h26 -0x10000", "Edit Script")
        btnEdit.SetFont("s9 Bold", "Segoe UI")
        btnEdit.OnEvent("Click", (*) => (this.ScriptInfoCurrentPath != "" ? this.OpenNewScriptEditor(this.ScriptInfoCurrentPath) : ""))

        local btnClose := pGui.AddButton("x" (popW - 104) " y430 w90 h26 -0x10000", "Close")
        btnClose.SetFont("s9 Bold", "Segoe UI")
        btnClose.OnEvent("Click", (*) => this.CloseScriptInfoPopout())

        this.ScriptInfoGui := pGui
        this.IsScriptInfoOpen := true
        this.UpdateScriptInfoPopout(targetItem)

        ; Position pop-out cleanly beside MainGui
        local showOpts := "w" popW " h" popH
        try {
            WinGetPos(&mx, &my, &mw, &mh, "ahk_id " this.MainGui.Hwnd)
            MonitorGetWorkArea(, &monL, &monT, &monR, &monB)
            local popX := mx + mw + 8
            local popY := my
            if (popX + popW > monR)
                popX := mx - popW - 8
            if (popX < monL)
                popX := Max(monL + 10, monR - popW - 10)
            if (popY + popH > monB)
                popY := Max(monT + 10, monB - popH - 10)
            showOpts := "x" popX " y" popY " w" popW " h" popH
        }

        pGui.Show(showOpts)
        this.ApplySolidDarkTheme(pGui)
        try {
            SendMessage(0x00B1, 0, 0, this.ScriptInfoSummaryBox.Hwnd)
            btnClose.Focus()
        }
    }

    FormatFileSizeReadable(bytes) {
        if (bytes < 1024)
            return bytes " B"
        else if (bytes < 1048576)
            return Round(bytes / 1024, 1) " KB"
        else
            return Round(bytes / 1048576, 2) " MB"
    }

    UpdateScriptInfoPopout(item) {
        if (!this.IsScriptInfoOpen || !this.ScriptInfoGui || !IsObject(item))
            return

        local sPath := item["path"]
        local sName := item["name"]
        this.ScriptInfoCurrentPath := sPath

        local isMaster := item.Has("isMaster") && item["isMaster"]
        local isChild := item.Has("isChild") && item["isChild"]
        local statusTxt := item.Has("statusRaw") ? item["statusRaw"] : "Running"
        local verTxt := (item.Has("version") && item["version"] != "") ? (" • " item["version"]) : ""

        local roleTxt := "Standalone Script"
        if (isMaster) {
            local cCount := item.Has("children") ? item["children"].Length : 0
            roleTxt := "Master Script (" cCount " included)"
        } else if (isChild && item.Has("parentPath")) {
            SplitPath(item["parentPath"], &pName)
            roleTxt := "Inside " pName
        }

        this.ScriptInfoTitleLbl.Value := sName
        this.ScriptInfoMetaLbl.Value := roleTxt " • " statusTxt verTxt

        local sizeBytes := FileExist(sPath) ? FileGetSize(sPath) : 0
        local lineCount := 0
        if FileExist(sPath) {
            try {
                local rawContent := FileRead(sPath, "UTF-8")
                lineCount := StrSplit(rawContent, "`n", "`r").Length
            }
        }
        this.ScriptInfoSizeLbl.Value := "Size: " this.FormatFileSizeReadable(sizeBytes) "  •  " lineCount " lines"
        this.ScriptInfoStatusLbl.Opt("c888899")
        this.ScriptInfoStatusLbl.Value := statusTxt

        this.ScriptInfoSummaryBox.Value := this.AnalyzeScriptDetails(item)
        this.ScriptInfoNoteBox.Value := this.LoadScriptNote(sPath)
        try SendMessage(0x00B1, 0, 0, this.ScriptInfoSummaryBox.Hwnd)
    }

    CloseScriptInfoPopout() {
        if (this.ScriptInfoGui) {
            try this.ScriptInfoGui.Destroy()
            this.ScriptInfoGui := ""
        }
        this.IsScriptInfoOpen := false
        this.ScriptInfoCurrentPath := ""
    }

    GetNoteKeyForPath(scriptPath) {
        local k := StrLower(Trim(scriptPath))
        k := StrReplace(k, "=", "_")
        k := StrReplace(k, "[", "_")
        k := StrReplace(k, "]", "_")
        return k
    }

    LoadScriptNote(scriptPath) {
        if (scriptPath = "" || !FileExist(this.ScriptNotesFilePath))
            return ""
        try {
            local raw := IniRead(this.ScriptNotesFilePath, "Notes", this.GetNoteKeyForPath(scriptPath), "")
            return StrReplace(raw, "\n", "`r`n")
        }
        return ""
    }

    SaveScriptNoteForPath(scriptPath, noteText) {
        if (scriptPath = "")
            return false
        try {
            local clean := StrReplace(noteText, "`r`n", "\n")
            clean := StrReplace(clean, "`n", "\n")
            IniWrite(clean, this.ScriptNotesFilePath, "Notes", this.GetNoteKeyForPath(scriptPath))
            return true
        }
        return false
    }

    SaveScriptNote() {
        if (this.ScriptInfoCurrentPath = "" || !this.ScriptInfoNoteBox)
            return
        local noteVal := Trim(this.ScriptInfoNoteBox.Value)
        if this.SaveScriptNoteForPath(this.ScriptInfoCurrentPath, noteVal) {
            this.ScriptInfoStatusLbl.Opt("c00dd77")
            this.ScriptInfoStatusLbl.Value := "Saved!"
            this.ShowStatus("Saved note for script", 2500, "success")
        } else {
            this.ScriptInfoStatusLbl.Opt("cff5555")
            this.ScriptInfoStatusLbl.Value := "Save failed"
        }
    }

    FormatHotkeyReadable(rawHk) {
        local hk := Trim(rawHk)
        hk := RegExReplace(hk, "^[~*$]+")
        local out := ""
        while (StrLen(hk) > 1) {
            local ch := SubStr(hk, 1, 1)
            if (ch = "^") {
                out .= "Ctrl+"
                hk := SubStr(hk, 2)
            } else if (ch = "!") {
                out .= "Alt+"
                hk := SubStr(hk, 2)
            } else if (ch = "+") {
                out .= "Shift+"
                hk := SubStr(hk, 2)
            } else if (ch = "#") {
                out .= "Win+"
                hk := SubStr(hk, 2)
            } else if (ch = "<") {
                out .= "Left "
                hk := SubStr(hk, 2)
            } else if (ch = ">") {
                out .= "Right "
                hk := SubStr(hk, 2)
            } else {
                break
            }
        }
        return out . hk
    }

    SummarizeHotkeyBody(lines, startIdx, afterColons) {
        if RegExMatch(afterColons, ";\s*(.+)$", &cm)
            return Trim(cm[1])

        local snippet := ""
        local inlineCode := Trim(RegExReplace(afterColons, "\s*;.*$"))
        if (inlineCode != "" && inlineCode != "{") {
            snippet := inlineCode
        } else {
            local collected := 0
            local maxLook := Min(lines.Length, startIdx + 10)
            local i := startIdx + 1
            while (i <= maxLook && collected < 5) {
                local ln := Trim(lines[i])
                if (ln = "" || ln = "{" || SubStr(ln, 1, 1) = ";") {
                    i++
                    continue
                }
                if (ln = "}" || RegExMatch(ln, "^[^\s:;]+::"))
                    break
                snippet .= (snippet != "" ? " | " : "") ln
                collected++
                i++
            }
        }

        if (snippet = "")
            return ""

        if RegExMatch(snippet, "i)\.(Show|Hide|Minimize)\s*\(") || RegExMatch(snippet, "i)(Toggle|Show|Open)[A-Za-z0-9_]*Gui\s*\(")
            return "Opens / toggles control window"
        if RegExMatch(snippet, "i)ToggleNetwork|NetAdapter|netsh")
            return "Toggles internet / network adapter"
        if RegExMatch(snippet, "i)\bShutdown\s*\(\s*(\d+)", &sm) {
            local code := Integer(sm[1])
            if (code & 2)
                return "Restarts PC"
            if (code & 1 || code & 8)
                return "Shuts down PC"
            if (code = 0)
                return "Signs out of Windows"
        }
        if RegExMatch(snippet, "i)SetSuspendState")
            return "Puts PC to Sleep / Hibernate"
        if RegExMatch(snippet, "i)LockWorkStation")
            return "Locks Windows"
        if RegExMatch(snippet, "i)WinSetAlwaysOnTop")
            return "Pins / unpins window Always-On-Top"
        if RegExMatch(snippet, "i)WinClose\s*\(")
            return "Closes the active window"
        if RegExMatch(snippet, "i)(Volume_Up|Volume_Down|Volume_Mute|SoundSetVolume|SoundSetMute)")
            return "Controls volume / mute"
        if RegExMatch(snippet, "i)(Media_Play_Pause|Media_Next|Media_Prev|Media_Stop)")
            return "Controls media playback"
        if RegExMatch(snippet, "i)WM_INPUTLANGCHANGEREQUEST|0x50|ActivateKeyboardLayout")
            return "Switches keyboard language"
        if RegExMatch(snippet, "i)\{\s*(\w+)\s+Down\s*\}", &hdM)
            return "Holds / toggles " hdM[1] " key"
        if RegExMatch(snippet, "i)A_PriorHotkey|A_TimeSincePriorHotkey|KeyWait") && RegExMatch(snippet, "i)Send\w*\s*\(\s*[\x22\x27]([^\x22\x27]+)", &snd)
            return "Double-tap -> sends " snd[1]
        if RegExMatch(snippet, "i)\bSend(?:Input|Event|Play|Text)?\s*\(\s*[\x22\x27]([^\x22\x27]{1,28})[\x22\x27]", &snd2)
            return "Sends " snd2[1]
        if RegExMatch(snippet, "i)MouseMove|MouseClick|Click\s*\(")
            return "Controls mouse movement / click"
        if RegExMatch(snippet, "i)SetTimer\s*\(")
            return "Toggles automatic timer"
        return ""
    }

    AnalyzeScriptDetails(item) {
        local sPath := item["path"]
        if !FileExist(sPath)
            return "File not found on disk."

        local content := ""
        try content := FileRead(sPath, "UTF-8")
        catch
            return "Unable to read script file."

        local lines := StrSplit(content, "`n", "`r")
        local headerComments := []
        local hotkeys := []
        local seenHotkeys := Map()
        local hotstrings := []
        local totalHotstrings := 0
        local targetApps := Map()
        local guiButtons := []
        local seenButtons := Map()
        local currentHotIf := ""
        local inBlockComment := false
        local headerDone := false

        for idx, rawLine in lines {
            local trimmed := Trim(rawLine)

            if (!headerDone && idx <= 45) {
                if (trimmed = "") {
                    continue
                } else if (SubStr(trimmed, 1, 2) = "/*") {
                    inBlockComment := true
                    local rest := Trim(SubStr(trimmed, 3))
                    if (InStr(rest, "*/")) {
                        inBlockComment := false
                        rest := Trim(StrReplace(rest, "*/", ""))
                    }
                    if (rest != "" && !RegExMatch(rest, "^[=\-\*_#\s]+$"))
                        headerComments.Push(rest)
                    continue
                } else if (inBlockComment) {
                    if (InStr(trimmed, "*/")) {
                        inBlockComment := false
                        local beforeEnd := Trim(RegExReplace(trimmed, "\*/.*$"))
                        if (beforeEnd != "" && !RegExMatch(beforeEnd, "^[=\-\*_#\s]+$"))
                            headerComments.Push(beforeEnd)
                    } else {
                        local cleanedB := Trim(RegExReplace(trimmed, "^[\*\s]+"))
                        if (cleanedB != "" && !RegExMatch(cleanedB, "^[=\-\*_#\s]+$"))
                            headerComments.Push(cleanedB)
                    }
                    continue
                } else if (SubStr(trimmed, 1, 1) = ";") {
                    local cleaned := Trim(LTrim(trimmed, "; "))
                    if (cleaned != "" && !RegExMatch(cleaned, "^[=\-\*_#\s]+$"))
                        headerComments.Push(cleaned)
                    continue
                } else if (RegExMatch(trimmed, "i)^#(Requires|SingleInstance|NoTrayIcon|Persistent|Warn|UseHook|MaxThreads)")) {
                    continue
                } else {
                    headerDone := true
                }
            }

            if (SubStr(trimmed, 1, 1) = ";" || trimmed = "")
                continue

            if RegExMatch(trimmed, "i)^#HotIf\b(.*)$", &hm) {
                currentHotIf := Trim(RegExReplace(hm[1], "\s+;.*$"))
                if RegExMatch(currentHotIf, "i)ahk_exe\s+([^\x22\x27\)\s]+)", &exeM)
                    targetApps[exeM[1]] := true
                else if RegExMatch(currentHotIf, "i)WinActive\(\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]", &waM)
                    targetApps[waM[1]] := true
                continue
            }

            if RegExMatch(trimmed, "^:[^:]*:([^:]+)::(.*)$", &hsM) {
                totalHotstrings++
                if (hotstrings.Length < 6)
                    hotstrings.Push(hsM[1] " -> " Trim(SubStr(hsM[2], 1, 30)))
                continue
            }

            if RegExMatch(trimmed, "^([^\s:;]+(?:\s*&\s*[^\s:;]+)?)::(.*)$", &hkM) {
                local rawKey := hkM[1]
                local afterColons := Trim(hkM[2])
                if !RegExMatch(rawKey, "i)^(if|else|for|while|loop|switch|case|default|try|catch|finally|return|class)$") {
                    local readable := this.FormatHotkeyReadable(rawKey)
                    local bodyDesc := this.SummarizeHotkeyBody(lines, idx, afterColons)
                    local hkKey := StrLower(readable)
                    if (!seenHotkeys.Has(hkKey) && hotkeys.Length < 12) {
                        seenHotkeys[hkKey] := true
                        hotkeys.Push("  • " readable (bodyDesc != "" ? "  ->  " bodyDesc : ""))
                    }
                }
                continue
            }

            if RegExMatch(trimmed, "i)\bHotkey\s*\(\s*[\x22\x27]([^\x22\x27]+)[\x22\x27]\s*,", &dhk) {
                local readableD := this.FormatHotkeyReadable(dhk[1])
                local dKey := StrLower(readableD)
                if (!seenHotkeys.Has(dKey) && hotkeys.Length < 12) {
                    seenHotkeys[dKey] := true
                    hotkeys.Push("  • " readableD)
                }
            }

            if RegExMatch(trimmed, "i)\.Add(?:Button|Checkbox|Radio)\s*\([^,]*,\s*[\x22\x27]([^\x22\x27]{1,30})[\x22\x27]", &gbM) {
                local lbl := Trim(RegExReplace(gbM[1], "[^\x20-\x7E\x{0600}-\x{06FF}]"))
                if (lbl != "" && !RegExMatch(lbl, "i)^(ok|cancel|close|save|reset|apply|exit)$") && !seenButtons.Has(StrLower(lbl)) && guiButtons.Length < 10) {
                    seenButtons[StrLower(lbl)] := true
                    guiButtons.Push(lbl)
                }
            }
        }

        ; Build clear, plain-language Purpose sentences (zero developer jargon)
        local purposeLines := []

        if (item.Has("isMaster") && item["isMaster"]) {
            local cnt := item.Has("children") ? item["children"].Length : 0
            purposeLines.Push("Master script that runs and manages " cnt " scripts together as one group.")
        }

        ; Power control
        local powerActs := []
        if RegExMatch(content, "i)\bShutdown\s*\(\s*[189]|shutdown(?:\.exe)?\s+/[sp]|ExitWindowsEx")
            powerActs.Push("Shutdown")
        if RegExMatch(content, "i)\bShutdown\s*\(\s*[26]|shutdown(?:\.exe)?\s+/r")
            powerActs.Push("Restart")
        if RegExMatch(content, "i)SetSuspendState|Hibernate|SleepMode|powercfg")
            powerActs.Push("Sleep / Hibernate")
        if RegExMatch(content, "i)LockWorkStation")
            powerActs.Push("Lock Screen")
        if (powerActs.Length > 0) {
            local pStr := ""
            for pa in powerActs
                pStr .= (pStr != "" ? ", " : "") pa
            purposeLines.Push("Controls PC power actions (" pStr ") quickly via shortcut or popup.")
        }

        ; Network control
        if RegExMatch(content, "i)(Enable-NetAdapter|Disable-NetAdapter|ToggleNetwork|netsh.*interface|NetworkAdapter)")
            purposeLines.Push("Turns your PC internet / network adapters (Wi-Fi or Ethernet) On and Off quickly.")

        ; Audio / Media
        if RegExMatch(content, "i)(IMMDeviceEnumerator|IPolicyConfig)")
            purposeLines.Push("Switches your Windows audio output device (headphones / speakers) and controls volume.")
        else if RegExMatch(content, "i)\b(SoundSetVolume|SoundSetMute|Volume_Up|Volume_Down|Volume_Mute)\b")
            purposeLines.Push("Controls system volume and mute using keyboard shortcuts.")
        if RegExMatch(content, "i)\b(Media_Play_Pause|Media_Next|Media_Prev|Media_Stop)\b")
            purposeLines.Push("Controls media playback (Play/Pause, Next, Previous track) with shortcuts.")

        ; Language switching
        if RegExMatch(content, "i)(WM_INPUTLANGCHANGEREQUEST|0x0050|0x50|ActivateKeyboardLayout|GetKeyboardLayout|LoadKeyboardLayout)") {
            if RegExMatch(content, "i)WinActive|SetTimer")
                purposeLines.Push("Automatically switches your keyboard language when a specific app or window is active.")
            else
                purposeLines.Push("Switches your keyboard input language (e.g., Arabic / English) using a quick shortcut.")
        }

        ; Cursor hider / Mouse emulation
        if RegExMatch(content, "i)(ShowCursor|SetSystemCursor|SystemCursor|SPI_SETCURSORS)")
            purposeLines.Push("Hides the mouse cursor automatically when idle or on demand, and restores it when moved.")
        if RegExMatch(content, "i)\b(MouseMove|DllCall\([^)]*mouse_event|MouseClickDrag)\b")
            purposeLines.Push("Lets you move and click the mouse cursor using keyboard keys.")

        ; Auto-hold
        if RegExMatch(content, "i)\{\s*\w+\s+Down\s*\}") && RegExMatch(content, "i)\{\s*\w+\s+Up\s*\}")
            purposeLines.Push("Automatically holds down a key or mouse button for you until you toggle it off.")

        ; Double-tap
        if RegExMatch(content, "i)(A_PriorHotkey|A_TimeSincePriorHotkey)")
            purposeLines.Push("Triggers an action when you double-tap a key quickly.")

        ; Window management
        local winActs := []
        if RegExMatch(content, "i)WinSetAlwaysOnTop")
            winActs.Push("pin windows Always-On-Top")
        if RegExMatch(content, "i)WinClose\s*\(")
            winActs.Push("close specific windows")
        if RegExMatch(content, "i)WinMove\s*\(")
            winActs.Push("move or resize windows")
        if RegExMatch(content, "i)WinActivate\s*\(")
            winActs.Push("switch between windows")
        if (winActs.Length > 0) {
            local wStr := ""
            for wa in winActs
                wStr .= (wStr != "" ? ", " : "") wa
            purposeLines.Push("Helps manage windows: " wStr ".")
        }

        ; AutoCorrect / Hotstrings
        if (totalHotstrings > 0)
            purposeLines.Push("Auto-corrects spelling or expands short text abbreviations (" totalHotstrings " rules).")

        ; Clipboard / Text editing
        if RegExMatch(content, "i)\b(A_Clipboard|ClipWait)\b")
            purposeLines.Push("Automates copying, editing, or pasting text via the clipboard.")

        ; Fallback if none of the specific domains matched
        if (purposeLines.Length == 0) {
            if (hotkeys.Length > 0)
                purposeLines.Push("Adds custom keyboard / mouse shortcuts (" hotkeys.Length " trigger" (hotkeys.Length == 1 ? "" : "s") ").")
            else if RegExMatch(content, "i)\bGui\s*\(")
                purposeLines.Push("Provides a custom utility popup window.")
            else
                purposeLines.Push("Background AutoHotkey utility script.")
        }

        ; Assemble clean, easy-to-read output
        local out := ""

        if (headerComments.Length > 0) {
            out .= "About:`r`n"
            local maxC := Min(headerComments.Length, 4)
            loop maxC
                out .= "  " headerComments[A_Index] "`r`n"
            out .= "`r`n"
        }

        out .= "Purpose:`r`n"
        for pLine in purposeLines
            out .= "  • " pLine "`r`n"

        if (guiButtons.Length > 0) {
            local bList := ""
            for btnLbl in guiButtons
                bList .= (bList != "" ? ", " : "") btnLbl
            out .= "`r`nOptions Inside Window:`r`n  " bList "`r`n"
        }

        if (hotkeys.Length > 0) {
            out .= "`r`nShortcuts:`r`n"
            for hkLine in hotkeys
                out .= hkLine "`r`n"
        }

        if (targetApps.Count > 0) {
            local appList := ""
            for appName in targetApps
                appList .= (appList != "" ? ", " : "") appName
            out .= "`r`nActive Only In: " appList "`r`n"
        }

        if (hotstrings.Length > 0) {
            out .= "`r`nText Replacements (" totalHotstrings " total):`r`n"
            for hsLine in hotstrings
                out .= "  • " hsLine "`r`n"
        }

        if (item.Has("isMaster") && item["isMaster"] && item.Has("children") && item["children"].Length > 0) {
            out .= "`r`nIncluded Scripts (" item["children"].Length "):`r`n"
            local maxCh := Min(item["children"].Length, 15)
            loop maxCh
                out .= "  " A_Index ". " item["children"][A_Index]["name"] "`r`n"
            if (item["children"].Length > maxCh)
                out .= "  ... +" (item["children"].Length - maxCh) " more`r`n"
        }

        return RTrim(out, "`r`n")
    }

    ; ==============================================================================

    ; Add Scripts to Master Script Window (Solid Dark Theme)

    ; ==============================================================================

    OpenAddToMasterWindow(preselectMasterPath := "", precheckScriptPaths := "") {
        if (this.GuardLockMode())
            return

        if (this.MasterAddGui && WinExist("ahk_id " this.MasterAddGui.Hwnd)) {

            this.MasterAddGui.Destroy()

            this.MasterAddGui := ""

        }



        this.IsMasterAddOpen := true

        mGui := Gui("+Owner" this.MainGui.Hwnd " -MaximizeBox", "Add Scripts to Master")

        this.MasterAddGui := mGui

        mGui.BackColor := "121216"

        mGui.SetFont("s9", "Segoe UI")

        mGui.MarginX := 0

        mGui.MarginY := 0

        mGui.OnEvent("Close", (*) => this.CloseAddToMasterWindow())



        ; Solid Dark Header

        mGui.AddText("x0 y0 w640 h50 Background1b1b22")

        local mTitle := mGui.AddText("x16 y6 w460 h22 c00dd77 BackgroundTrans", "Add Scripts to Master")

        mTitle.SetFont("s11 Bold", "Segoe UI")

        local mSub := mGui.AddText("x16 y28 w580 h16 c999999 BackgroundTrans", "Include one or more .ahk scripts inside a Master script and reload automatically")

        mSub.SetFont("s8 Norm", "Segoe UI")



        ; Build candidate Master scripts list (Masters first, then other running scripts)

        local masterEntries := []

        local masterLabels := []

        local seenMasters := Map()



        if (preselectMasterPath != "" && FileExist(preselectMasterPath)) {

            SplitPath(preselectMasterPath, &pName)

            masterEntries.Push({name: pName, path: preselectMasterPath})

            masterLabels.Push(pName)

            seenMasters[StrLower(preselectMasterPath)] := true

        }



        for item in this.AllScripts {

            if (item.Has("isMaster") && item["isMaster"] && !seenMasters.Has(StrLower(item["path"]))) {

                masterEntries.Push({name: item["name"], path: item["path"]})

                masterLabels.Push(item["name"])

                seenMasters[StrLower(item["path"])] := true

            }

        }

        for item in this.AllScripts {

            if (!seenMasters.Has(StrLower(item["path"]))) {

                masterEntries.Push({name: item["name"], path: item["path"]})

                masterLabels.Push(item["name"])

                seenMasters[StrLower(item["path"])] := true

            }

        }



        ; Section 1: Target Master Script

        mGui.SetFont("s9 Bold c888888", "Segoe UI")

        mGui.AddGroupBox("x14 y58 w612 h86", "1. Target Master Script")



        mGui.SetFont("s9 Bold cWhite", "Segoe UI")

        mGui.AddText("x26 y82 w90 h22", "Master Script:")

        mGui.SetFont("s9 Norm", "Segoe UI")

        ddlMaster := mGui.AddDropDownList("x120 y79 w370 Choose1 Background0a0a0e c00ee88", masterLabels)

        btnBrowseMaster := mGui.AddButton("x498 y78 w116 h25 -0x10000", "Browse Master...")

        btnBrowseMaster.SetFont("s8 Bold")



        mGui.SetFont("s8 Norm c999999", "Segoe UI")

        local initMasterPath := (masterEntries.Length > 0) ? masterEntries[1].path : "(No Master script selected — click Browse Master)"

        txtMasterPath := mGui.AddText("x26 y113 w586 h20", initMasterPath)



        ; Section 2: Scripts to Include

        mGui.SetFont("s9 Bold c888888", "Segoe UI")

        mGui.AddGroupBox("x14 y152 w612 h252", "2. Select Scripts to Add")



        btnBrowseScripts := mGui.AddButton("x26 y174 w150 h26 -0x10000", "Browse .ahk Files...")

        btnBrowseScripts.SetFont("s8 Bold")



        btnSelAll := mGui.AddButton("x184 y174 w85 h26 -0x10000", "Select All")

        btnSelAll.SetFont("s8 Bold")



        btnClrAll := mGui.AddButton("x275 y174 w85 h26 -0x10000", "Clear All")

        btnClrAll.SetFont("s8 Bold")



        lvScripts := mGui.AddListView("x26 y208 w588 h184 +Checked Background0a0a0e c00ee88 +LV0x10000", ["Script Name", "Full Path"])

        lvScripts.ModifyCol(1, 210)

        lvScripts.ModifyCol(2, 360)



        ; Pre-populate ListView with pre-checked scripts + other running scripts

        local addedInLv := Map()

        if IsObject(precheckScriptPaths) {

            for p in precheckScriptPaths {

                if (FileExist(p) && !addedInLv.Has(StrLower(p))) {

                    SplitPath(p, &fName)

                    lvScripts.Add("+Check", fName, p)

                    addedInLv[StrLower(p)] := true

                }

            }

        }



        for item in this.AllScripts {

            local p := item["path"]

            if (!addedInLv.Has(StrLower(p)) && (masterEntries.Length == 0 || StrCompare(p, masterEntries[1].path, false) != 0)) {

                lvScripts.Add("-Check", item["name"], p)

                addedInLv[StrLower(p)] := true

            }

        }



        ; Options

        mGui.SetFont("s9 Norm cWhite", "Segoe UI")

        chkCopyToFolder := mGui.AddCheckbox("x18 y414 w340 h22 -0x10000", "Copy script files into Master's scripts folder")

        chkReloadMaster := mGui.AddCheckbox("x18 y438 w340 h22 Checked -0x10000", "Reload Master script immediately after adding")



        ; Status Strip

        mGui.AddText("x14 y468 w612 h24 Background1b1b22")

        mGui.SetFont("s8 Bold c999999", "Segoe UI")

        lblMasterStatus := mGui.AddText("x22 y468 w596 h24 BackgroundTrans +0x200", "Choose a Master script and check or browse the scripts you want to add.")



        ; Bottom Action Buttons

        btnApply := mGui.AddButton("x14 y500 w180 h32 -0x10000", "Add to Master")

        btnApply.SetFont("s9 Bold")



        btnClose := mGui.AddButton("x506 y500 w120 h32 -0x10000", "Close")

        btnClose.SetFont("s9 Bold")

        btnClose.OnEvent("Click", (*) => this.CloseAddToMasterWindow())



        ; State wrapper for current target master path

        local state := {

            masterPath: (masterEntries.Length > 0) ? masterEntries[1].path : "",

            entries: masterEntries

        }



        ddlMaster.OnEvent("Change", (*) => (

            idx := ddlMaster.Value,

            (idx >= 1 && idx <= state.entries.Length) ? (

                state.masterPath := state.entries[idx].path,

                txtMasterPath.Value := state.masterPath

            ) : 0

        ))



        btnBrowseMaster.OnEvent("Click", (*) => this.BrowseMasterFileForDialog(mGui, ddlMaster, txtMasterPath, state))

        btnBrowseScripts.OnEvent("Click", (*) => this.BrowseMultiScriptsToLV(mGui, lvScripts))

        btnSelAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, true))

        btnClrAll.OnEvent("Click", (*) => this.ToggleLVCheckboxes(lvScripts, false))

        btnApply.OnEvent("Click", (*) => this.ExecuteAddScriptsToMaster(mGui, state.masterPath, lvScripts, chkCopyToFolder.Value == 1, chkReloadMaster.Value == 1, lblMasterStatus))



        mGui.Show("w640 h546 Center")

        this.ApplySolidDarkTheme(mGui)

    }



    CloseAddToMasterWindow() {

        this.IsMasterAddOpen := false

        if (this.MasterAddGui) {

            this.MasterAddGui.Destroy()

            this.MasterAddGui := ""

        }

    }



    BrowseMasterFileForDialog(parentGui, ddlCtrl, txtPathCtrl, stateObj) {

        this.IsDialogActive := true

        parentGui.Opt("+OwnDialogs")

        local selected := ""

        try {

            selected := FileSelect(3, this.DefaultScriptDir, "Select Master AHK Script", "AutoHotkey Scripts (*.ahk)")

        } finally {

            this.ApplySolidDarkTheme(parentGui)

            this.IsDialogActive := false

        }

        if (selected != "" && FileExist(selected)) {

            SplitPath(selected, &fName)

            local foundIdx := 0

            for i, e in stateObj.entries {

                if (StrCompare(e.path, selected, false) == 0) {

                    foundIdx := i

                    break

                }

            }

            if (foundIdx == 0) {

                stateObj.entries.Push({name: fName, path: selected})

                ddlCtrl.Add([fName])

                foundIdx := stateObj.entries.Length

            }

            ddlCtrl.Choose(foundIdx)

            stateObj.masterPath := selected

            txtPathCtrl.Value := selected

        }

    }



    BrowseMultiScriptsToLV(parentGui, lvCtrl) {

        this.IsDialogActive := true

        parentGui.Opt("+OwnDialogs")

        local selectedFiles := ""

        try {

            selectedFiles := FileSelect("M3", this.DefaultScriptDir, "Select AutoHotkey Scripts to Add", "AutoHotkey Scripts (*.ahk)")

        } finally {

            this.ApplySolidDarkTheme(parentGui)

            this.IsDialogActive := false

        }



        if !IsObject(selectedFiles) || selectedFiles.Length == 0

            return



        for fPath in selectedFiles {

            if !FileExist(fPath)

                continue

            SplitPath(fPath, &fName)

            local exists := false

            loop lvCtrl.GetCount() {

                if (StrCompare(lvCtrl.GetText(A_Index, 2), fPath, false) == 0) {

                    lvCtrl.Modify(A_Index, "+Check")

                    exists := true

                    break

                }

            }

            if (!exists)

                lvCtrl.Add("+Check", fName, fPath)

        }

    }



    ExecuteAddScriptsToMaster(mGui, masterPath, lvCtrl, copyToFolder, reloadMaster, statusCtrl) {

        if (masterPath = "" || !FileExist(masterPath)) {

            statusCtrl.Opt("cffaa44")

            statusCtrl.Value := "Please select a valid Master script first."

            return

        }



        local selectedPaths := []

        local row := 0

        while (row := lvCtrl.GetNext(row, "C")) {

            local p := lvCtrl.GetText(row, 2)

            if (p != "" && FileExist(p) && StrCompare(p, masterPath, false) != 0)

                selectedPaths.Push(p)

        }



        if (selectedPaths.Length == 0) {

            statusCtrl.Opt("cffaa44")

            statusCtrl.Value := "Please check or browse at least one script to add."

            return

        }



        SplitPath(masterPath, &masterFileName, &masterDir, , &masterNameNoExt)



        ; Read existing Master content & already-included script paths

        local masterContent := ""

        try masterContent := FileRead(masterPath, "UTF-8")



        local existingIncludes := Map()

        for inc in this.GetIncludedScripts(masterPath)

            existingIncludes[StrLower(inc["path"])] := true



        ; Determine optional copy target folder

        local copyDestDir := ""

        if (copyToFolder) {

            for cand in [masterDir "\" masterNameNoExt " Scripts", masterDir "\Gaming Master Scripts", masterDir "\All Main Master Scripts"] {

                if DirExist(cand) {

                    copyDestDir := cand

                    break

                }

            }

            if (copyDestDir = "") {

                copyDestDir := masterDir "\" masterNameNoExt " Scripts"

                try DirCreate(copyDestDir)

            }

        }



        local linesToAppend := ""

        local addedCount := 0

        local skippedCount := 0



        for srcPath in selectedPaths {

            local finalPath := srcPath

            SplitPath(srcPath, &sName)



            if (copyToFolder && copyDestDir != "") {

                local destPath := copyDestDir "\" sName

                if (StrCompare(srcPath, destPath, false) != 0) {

                    try {

                        FileCopy(srcPath, destPath, true)

                        finalPath := destPath

                    }

                }

            }



            if existingIncludes.Has(StrLower(finalPath)) {

                skippedCount++

                continue

            }



            ; Use clean relative path when inside masterDir, otherwise full path

            local includeTarget := finalPath

            local prefixDir := RTrim(masterDir, "\") "\"

            if (StrLen(finalPath) > StrLen(prefixDir) && StrCompare(SubStr(finalPath, 1, StrLen(prefixDir)), prefixDir, false) == 0) {

                includeTarget := SubStr(finalPath, StrLen(prefixDir) + 1)

            }



            linesToAppend .= (RegExMatch(includeTarget, '^[A-Za-z]:\\') ? ('#Include "' includeTarget '"') : ('#include ' includeTarget)) '`r`n'

            existingIncludes[StrLower(finalPath)] := true

            addedCount++

        }



        if (addedCount == 0) {

            statusCtrl.Opt("cffaa44")

            statusCtrl.Value := "All selected scripts are already included in " masterFileName "."

            return

        }



        try {
            local incArr := []
            for ln in StrSplit(Trim(linesToAppend, "`r`n"), "`n", "`r") {
                local tln := Trim(ln)
                if (tln != "")
                    incArr.Push(tln)
            }
            this.InsertIncludesIntoMaster(masterPath, incArr)
        } catch as err {

            statusCtrl.Opt("cff5555")

            statusCtrl.Value := "Failed to update Master script: " err.Message

            return

        }



        ; Expand this Master in the list so the user immediately sees the newly added scripts

        this.ExpandedMasters[masterPath] := true



        ; Close any standalone running instance(s) of the scripts just added to Master
        local prevDHWAdd := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        for spAdd in selectedPaths {
            local stAddHwnd := 0
            if (this.IsScriptRunning(spAdd, &stAddHwnd) && stAddHwnd)
                try PostMessage(0x111, 65405, 0,, "ahk_id " stAddHwnd) ; ID_FILE_EXIT
        }
        DetectHiddenWindows(prevDHWAdd)

        ; Sync watcher & suppress false auto-reload BEFORE restarting Master
        this.SyncWatcherAfterMove(masterPath)
        this.PreseedScriptModTimes(masterPath)
        this.SuppressAutoReloadUntil := A_TickCount + 6500

        ; Restart Master cleanly if requested and running
        if (reloadMaster) {
            if (this.IsScriptRunning(masterPath)) {
                this.SafeRestartMasters([masterPath], "Updated & restarted " masterFileName, "success")
            }
        }



        local msg := "Added " addedCount (addedCount == 1 ? " script" : " scripts") " to " masterFileName

        if (skippedCount > 0)

            msg .= " (" skippedCount " already included)"

        this.ShowStatus(msg, 3500, "success")

        this.CloseAddToMasterWindow()

        SetTimer(() => this.RefreshScripts(), -500)

    }



    ; ==============================================================================

    ; Integrated New AHK Script Creator & Solid Dark In-App Editor

    ; ==============================================================================

    OpenNewScriptEditor(existingFilePath := "") {
        if (this.GuardLockMode())
            return

        this.IsEditorOpen := true

        if (this.ScriptEditorGui && WinExist("ahk_id " this.ScriptEditorGui.Hwnd)) {

            if (existingFilePath != "" && FileExist(existingFilePath)) {

                this.LoadFileIntoEditor(existingFilePath)

            }

            this.ScriptEditorGui.Show()

            this.ApplySolidDarkTheme(this.ScriptEditorGui)

            try WinActivate("ahk_id " this.ScriptEditorGui.Hwnd)

            return

        }



        edGui := Gui("+Owner" this.MainGui.Hwnd " +Resize +MinSize660x480", "New AHK Script & Editor")

        this.ScriptEditorGui := edGui

        edGui.BackColor := "121216"

        edGui.SetFont("s9", "Segoe UI")

        edGui.MarginX := 0

        edGui.MarginY := 0

        edGui.OnEvent("Close", (*) => this.CloseNewScriptEditor())

        edGui.OnEvent("Size", this.OnEditorGuiSize.Bind(this))



        ; Solid Dark Header Strip

        this.EditorHeaderBg := edGui.AddText("x0 y0 w760 h50 Background1b1b22")

        local hdrTitle := edGui.AddText("x16 y6 w460 h22 c00dd77 BackgroundTrans", "New AHK Script && Editor")

        hdrTitle.SetFont("s11 Bold", "Segoe UI")

        local hdrSub := edGui.AddText("x16 y28 w560 h16 c999999 BackgroundTrans", "Create a script in Documents (or any folder) and edit it right here")

        hdrSub.SetFont("s8 Norm", "Segoe UI")



        ; Section 1: Script File Settings GroupBox

        edGui.SetFont("s9 Bold c888888", "Segoe UI")

        this.EditorGrpFile := edGui.AddGroupBox("x14 y58 w732 h86", "Script File")



        edGui.SetFont("s9 Bold cWhite", "Segoe UI")

        edGui.AddText("x26 y82 w86 h22", "Script Name:")

        edGui.SetFont("s9 Norm", "Segoe UI")

        this.EditorNameBox := edGui.AddEdit("x116 y79 w390 h24 Background0a0a0e c00ee88", "NewScript.ahk")

        DllCall("uxtheme\SetWindowTheme", "Ptr", this.EditorNameBox.Hwnd, "Str", " ", "Str", " ")



        btnCreate := edGui.AddButton("x514 y78 w108 h26 -0x10000", "Create File")

        btnCreate.SetFont("s9 Bold")

        btnCreate.Name := "BtnEdCreate"

        btnCreate.OnEvent("Click", (*) => this.CreateNewScriptFile())



        btnOpenOther := edGui.AddButton("x628 y78 w106 h26 -0x10000", "Open File...")

        btnOpenOther.SetFont("s9 Bold")

        btnOpenOther.Name := "BtnEdOpen"

        btnOpenOther.OnEvent("Click", (*) => this.BrowseOpenScriptInEditor())



        edGui.SetFont("s9 Bold cWhite", "Segoe UI")

        edGui.AddText("x26 y113 w86 h22", "Save Folder:")

        edGui.SetFont("s9 Norm", "Segoe UI")

        local startDir := DirExist(this.DefaultScriptDir) ? this.DefaultScriptDir : A_MyDocuments

        this.EditorDirBox := edGui.AddEdit("x116 y110 w390 h24 ReadOnly Background0a0a0e cCCCCCC", startDir)

        DllCall("uxtheme\SetWindowTheme", "Ptr", this.EditorDirBox.Hwnd, "Str", " ", "Str", " ")



        btnBrowseDir := edGui.AddButton("x514 y109 w108 h26 -0x10000", "Change Folder")

        btnBrowseDir.SetFont("s9 Bold")

        btnBrowseDir.Name := "BtnEdBrowseDir"

        btnBrowseDir.OnEvent("Click", (*) => this.ChangeDefaultScriptDir())



        btnResetDocs := edGui.AddButton("x628 y109 w106 h26 -0x10000", "Documents")

        btnResetDocs.SetFont("s9 Bold")

        btnResetDocs.Name := "BtnEdResetDocs"

        btnResetDocs.ToolTip := "Reset save folder to Documents"

        btnResetDocs.OnEvent("Click", (*) => this.ResetDefaultScriptDir())



        ; Section 2: Code Editor GroupBox

        edGui.SetFont("s9 Bold c888888", "Segoe UI")

        this.EditorGrpCode := edGui.AddGroupBox("x14 y152 w732 h332", "Code Editor")



        edGui.SetFont("s10 Norm", "Consolas")

        local defaultTemplate := "#Requires AutoHotkey v2.0`r`n#SingleInstance Force`r`n`r`n; Write your AutoHotkey v2 code here`r`n"

        this.EditorCodeBox := edGui.AddEdit("x24 y172 w712 h302 Multi +WantTab +HScroll +VScroll -Wrap Background0a0a0e cE6EDF3", defaultTemplate)

        DllCall("uxtheme\SetWindowTheme", "Ptr", this.EditorCodeBox.Hwnd, "Str", " ", "Str", " ")



        ; Status Strip

        this.EditorStatusBg := edGui.AddText("x14 y492 w732 h24 Background1b1b22")

        edGui.SetFont("s8 Bold c999999", "Segoe UI")

        this.EditorStatusLbl := edGui.AddText("x22 y492 w716 h24 BackgroundTrans +0x200", "Ready — enter a script name and click Create File, or edit and click Save.")



        ; Bottom Action Bar (6 evenly spaced, clean buttons)

        btnSave := edGui.AddButton("x14 y524 w116 h30 -0x10000", "Save (Ctrl+S)")

        btnSave.SetFont("s9 Bold")

        btnSave.Name := "BtnEdSave"

        btnSave.OnEvent("Click", (*) => this.SaveEditorScript(false))



        btnSaveRun := edGui.AddButton("x136 y524 w116 h30 -0x10000", "Save && Run")

        btnSaveRun.SetFont("s9 Bold")

        btnSaveRun.Name := "BtnEdSaveRun"

        btnSaveRun.OnEvent("Click", (*) => this.SaveEditorScript(true))



        btnAddMaster := edGui.AddButton("x258 y524 w122 h30 -0x10000", "Add to Master")

        btnAddMaster.SetFont("s9 Bold")

        btnAddMaster.Name := "BtnEdAddMaster"

        btnAddMaster.OnEvent("Click", (*) => this.AddCurrentEditorScriptToMaster())



        btnOpenLoc := edGui.AddButton("x386 y524 w116 h30 -0x10000", "Open Folder")

        btnOpenLoc.SetFont("s9 Bold")

        btnOpenLoc.Name := "BtnEdOpenLoc"

        btnOpenLoc.OnEvent("Click", (*) => this.OpenEditorScriptFolder())



        btnExtEdit := edGui.AddButton("x508 y524 w122 h30 -0x10000", "External Editor")

        btnExtEdit.SetFont("s9 Bold")

        btnExtEdit.Name := "BtnEdExternal"

        btnExtEdit.OnEvent("Click", (*) => this.OpenEditorScriptExternal())



        btnEdClose := edGui.AddButton("x636 y524 w110 h30 -0x10000", "Close")

        btnEdClose.SetFont("s9 Bold")

        btnEdClose.Name := "BtnEdClose"

        btnEdClose.OnEvent("Click", (*) => this.CloseNewScriptEditor())



        ; Register Ctrl+S inside Editor window

        HotIfWinActive("ahk_id " edGui.Hwnd)

        try Hotkey("^s", (*) => this.SaveEditorScript(false), "On")

        HotIfWinActive()



        this.CurrentEditingFile := ""

        if (existingFilePath != "" && FileExist(existingFilePath)) {

            this.LoadFileIntoEditor(existingFilePath)

        }



        edGui.Show("w760 h568 Center")

        this.ApplySolidDarkTheme(edGui)

        this.EditorNameBox.Focus()

    }



    AddCurrentEditorScriptToMaster() {

        if (this.CurrentEditingFile = "" || !FileExist(this.CurrentEditingFile)) {

            if !this.SaveEditorScript(false)

                return

        } else {

            this.SaveEditorScript(false)

        }

        this.OpenAddToMasterWindow("", [this.CurrentEditingFile])

    }



    OnEditorGuiSize(GuiObj, MinMax, Width, Height) {

        if (MinMax = -1 || Width < 640 || Height < 440)

            return



        DllCall("SendMessage", "Ptr", GuiObj.Hwnd, "UInt", 0xB, "Ptr", 0, "Ptr", 0)



        local m := 14

        local cw := Width - (m * 2)



        this.EditorHeaderBg.Move(0, 0, Width, 50)

        this.EditorGrpFile.Move(m, 58, cw, 86)



        local rightBtnW := 106

        local midBtnW := 108

        local btn2X := Width - m - 12 - rightBtnW

        local btn1X := btn2X - 6 - midBtnW

        local inputW := btn1X - 116 - 8

        if (inputW < 180)

            inputW := 180



        this.EditorNameBox.Move(116, 79, inputW, 24)

        this.EditorDirBox.Move(116, 110, inputW, 24)

        try GuiObj["BtnEdCreate"].Move(btn1X, 78, midBtnW, 26)

        try GuiObj["BtnEdOpen"].Move(btn2X, 78, rightBtnW, 26)

        try GuiObj["BtnEdBrowseDir"].Move(btn1X, 109, midBtnW, 26)

        try GuiObj["BtnEdResetDocs"].Move(btn2X, 109, rightBtnW, 26)



        local codeGrpH := Height - 152 - 84

        if (codeGrpH < 140)

            codeGrpH := 140

        this.EditorGrpCode.Move(m, 152, cw, codeGrpH)

        this.EditorCodeBox.Move(m + 10, 172, cw - 20, codeGrpH - 30)



        local stY := 152 + codeGrpH + 8

        this.EditorStatusBg.Move(m, stY, cw, 24)

        this.EditorStatusLbl.Move(m + 8, stY, cw - 16, 24)



        local btnY := stY + 32

        local gap := 6

        local bw := (cw - (gap * 5)) // 6

        try GuiObj["BtnEdSave"].Move(m, btnY, bw, 30)

        try GuiObj["BtnEdSaveRun"].Move(m + (bw + gap), btnY, bw, 30)

        try GuiObj["BtnEdAddMaster"].Move(m + (bw + gap) * 2, btnY, bw, 30)

        try GuiObj["BtnEdOpenLoc"].Move(m + (bw + gap) * 3, btnY, bw, 30)

        try GuiObj["BtnEdExternal"].Move(m + (bw + gap) * 4, btnY, bw, 30)

        try GuiObj["BtnEdClose"].Move(m + (bw + gap) * 5, btnY, cw - ((bw + gap) * 5), 30)



        DllCall("SendMessage", "Ptr", GuiObj.Hwnd, "UInt", 0xB, "Ptr", 1, "Ptr", 0)

        DllCall("RedrawWindow", "Ptr", GuiObj.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0185)

    }



    CloseNewScriptEditor() {

        this.IsEditorOpen := false

        if (this.ScriptEditorGui) {

            HotIfWinActive("ahk_id " this.ScriptEditorGui.Hwnd)

            try Hotkey("^s", "Off")

            HotIfWinActive()

            this.ScriptEditorGui.Destroy()

            this.ScriptEditorGui := ""

        }

    }



    ChangeDefaultScriptDir() {

        if !this.ScriptEditorGui

            return

        this.IsDialogActive := true

        this.ScriptEditorGui.Opt("+OwnDialogs")

        local chosenDir := ""

        try {

            chosenDir := DirSelect("*" this.DefaultScriptDir, 3, "Select Default Folder for New AHK Scripts")

        } finally {

            this.ApplySolidDarkTheme(this.ScriptEditorGui)

            this.IsDialogActive := false

        }

        if (chosenDir != "" && DirExist(chosenDir)) {

            this.DefaultScriptDir := chosenDir

            this.EditorDirBox.Value := chosenDir

            this.SaveSettings()

            this.SetEditorStatus("Save folder updated: " chosenDir, "00dd77")

        }

    }



    ResetDefaultScriptDir() {

        this.DefaultScriptDir := A_MyDocuments

        if (this.EditorDirBox)

            this.EditorDirBox.Value := A_MyDocuments

        this.SaveSettings()

        this.SetEditorStatus("Save folder reset to Documents: " A_MyDocuments, "00dd77")

    }



    BuildTargetScriptPath() {

        local rawName := Trim(this.EditorNameBox.Value)

        if (rawName = "")

            return ""

        rawName := RegExReplace(rawName, '[\/:*?"<>|]', "")

        rawName := Trim(rawName)

        if (rawName = "")

            return ""

        if !RegExMatch(rawName, "i)\.ahk$")

            rawName .= ".ahk"

        this.EditorNameBox.Value := rawName



        local targetDir := Trim(this.EditorDirBox.Value)

        if (targetDir = "" || !DirExist(targetDir))

            targetDir := A_MyDocuments

        return RTrim(targetDir, "") "" rawName

    }



    CreateNewScriptFile() {

        local fullPath := this.BuildTargetScriptPath()

        if (fullPath = "") {

            this.SetEditorStatus("Please enter a valid script name first.", "ffaa44")

            this.EditorNameBox.Focus()

            return false

        }



        if FileExist(fullPath) {

            this.IsDialogActive := true

            this.ScriptEditorGui.Opt("+OwnDialogs")

            local choice := ""

            try {

                choice := MsgBox("A script with this name already exists:`n" fullPath "`n`nYes = Open existing file in editor`nNo = Overwrite with current editor text`nCancel = Abort", "File Already Exists", "YesNoCancel Icon?")

            } finally {

                this.IsDialogActive := false

            }

            if (choice = "Cancel")

                return false

            if (choice = "Yes") {

                this.LoadFileIntoEditor(fullPath)

                return true

            }

        }



        try {

            local content := this.EditorCodeBox.Value

            if (Trim(content) = "")

                content := "#Requires AutoHotkey v2.0`r`n#SingleInstance Force`r`n`r`n"

            local f := FileOpen(fullPath, "w", "UTF-8")

            f.Write(content)

            f.Close()



            this.CurrentEditingFile := fullPath

            this.ScriptEditorGui.Title := "AHK Script Editor — " fullPath

            this.SetEditorStatus("Created and opened for editing: " fullPath, "00dd77")

            this.ShowStatus("Created script: " fullPath, 3000, "success")

            this.EditorCodeBox.Focus()

            return true

        } catch as err {

            this.SetEditorStatus("Failed to create file: " err.Message, "ff5555")

            return false

        }

    }



    LoadFileIntoEditor(filePath) {

        if !FileExist(filePath)

            return

        try {

            local content := FileRead(filePath, "UTF-8")

            SplitPath(filePath, &fName, &fDir)

            this.EditorNameBox.Value := fName

            this.EditorDirBox.Value := fDir

            this.EditorCodeBox.Value := content

            this.CurrentEditingFile := filePath

            this.ScriptEditorGui.Title := "AHK Script Editor — " filePath

            this.SetEditorStatus("Opened for editing: " filePath, "00dd77")

            this.EditorCodeBox.Focus()

        } catch as err {

            this.SetEditorStatus("Failed to read file: " err.Message, "ff5555")

        }

    }



    BrowseOpenScriptInEditor() {

        if !this.ScriptEditorGui

            return

        this.IsDialogActive := true

        this.ScriptEditorGui.Opt("+OwnDialogs")

        local selected := ""

        try {

            selected := FileSelect(3, this.DefaultScriptDir, "Open AHK Script in Editor", "AutoHotkey Scripts (*.ahk)")

        } finally {

            this.ApplySolidDarkTheme(this.ScriptEditorGui)

            this.IsDialogActive := false

        }

        if (selected != "" && FileExist(selected)) {

            this.LoadFileIntoEditor(selected)

        }

    }



    SaveEditorScript(runAfterSave := false) {

        local fullPath := this.BuildTargetScriptPath()

        if (fullPath = "") {

            this.SetEditorStatus("Please enter a valid script name before saving.", "ffaa44")

            this.EditorNameBox.Focus()

            return false

        }



        try {

            local f := FileOpen(fullPath, "w", "UTF-8")

            f.Write(this.EditorCodeBox.Value)

            f.Close()



            this.CurrentEditingFile := fullPath

            this.ScriptEditorGui.Title := "AHK Script Editor — " fullPath



            if (runAfterSave) {

                Run('"' fullPath '"')

                this.SetEditorStatus("Saved and launched: " fullPath, "00dd77")

                this.ShowStatus("Saved and launched: " fullPath, 3000, "success")

                SetTimer(() => this.RefreshScripts(), -600)

            } else {

                this.SetEditorStatus("Saved successfully: " fullPath, "00dd77")

                this.ShowStatus("Saved script: " fullPath, 2500, "success")

            }

            return true

        } catch as err {

            this.SetEditorStatus("Save failed: " err.Message, "ff5555")

            return false

        }

    }



    OpenEditorScriptFolder() {

        local targetPath := (this.CurrentEditingFile != "" && FileExist(this.CurrentEditingFile)) ? this.CurrentEditingFile : this.BuildTargetScriptPath()

        if (targetPath != "" && FileExist(targetPath)) {

            try Run('explorer.exe /select,"' targetPath '"')

        } else {

            local dir := Trim(this.EditorDirBox.Value)

            if (dir != "" && DirExist(dir))

                try Run('explorer.exe "' dir '"')

        }

    }



    OpenEditorScriptExternal() {

        if (this.CurrentEditingFile = "" || !FileExist(this.CurrentEditingFile)) {

            if !this.SaveEditorScript(false)

                return

        }

        try {

            Run('"' this.EditorPath '" "' this.CurrentEditingFile '"')

            this.SetEditorStatus("Opened in external editor.", "00dd77")

        } catch as err {

            this.SetEditorStatus("Failed to launch external editor: " err.Message, "ff5555")

        }

    }



    SetEditorStatus(msg, colorHex := "999999") {

        if (this.EditorStatusLbl) {

            this.EditorStatusLbl.Opt("c" colorHex)

            this.EditorStatusLbl.Value := msg

        }

    }

    

    GetSelectedScripts() {

        local targetScripts := []

        local row := 0

        while (row := this.ScriptList.GetNext(row)) {

            local name := this.ScriptList.GetText(row, 1)

            if this.ScriptMap.Has(name)

                targetScripts.Push(this.ScriptMap[name])

        }

        return targetScripts

    }



    OnListClick(ctrl, itemNum) {

        if (itemNum == 0)

            return



        CoordMode("Mouse", "Client")

        MouseGetPos(&mX, &mY)

        

        name := this.ScriptList.GetText(itemNum, 1)

        if this.ScriptMap.Has(name) {

            item := this.ScriptMap[name]

            ; Arrow expand/collapse is handled cleanly on WM_LBUTTONDOWN (avoid double-toggle on mouse-up!)

            if (this.IsScriptInfoOpen && this.ScriptInfoGui)

                this.UpdateScriptInfoPopout(item)

        }

        this.UpdateButtonStates()

    }



    OnListDoubleClick(ctrl, rowNum) {
        if (this.GuardLockMode())
            return

        if (rowNum == 0)

            return

            

        name := this.ScriptList.GetText(rowNum, 1)

        if this.ScriptMap.Has(name) {

            item := this.ScriptMap[name]

            if (item.Has("isMaster") && item["isMaster"]) {

                this.ToggleMasterExpand(item)

                return

            }

        }

        this.EditScript()

    }



    ToggleMasterExpand(item) {

        p := item["path"]

        isExp := this.ExpandedMasters.Has(p) ? this.ExpandedMasters[p] : false

        this.ExpandedMasters[p] := !isExp

        this._LastRenderSig := ""
        this.RenderDisplayList()

    }



    OnListViewNotify(wParam, lParam, msg, hwnd) {

        static NM_CUSTOMDRAW := -12

        static CDDS_PREPAINT := 0x1

        static CDDS_ITEMPREPAINT := 0x10001

        static CDDS_SUBITEMPREPAINT := 0x30001

        static CDRF_NOTIFYITEMDRAW := 0x20

        static CDRF_NOTIFYSUBITEMDRAW := 0x20

        static CDRF_NEWFONT := 0x2

        static CDIS_FOCUS := 0x10

        static CDIS_SELECTED := 0x1

        static LVIS_SELECTED := 0x0002



        if (NumGet(lParam, A_PtrSize * 2, "Int") != NM_CUSTOMDRAW)

            return



        local dwDrawStage := NumGet(lParam, A_PtrSize * 3, "UInt")

        local ctrlHwnd := NumGet(lParam, 0, "Ptr")



        if (dwDrawStage = CDDS_PREPAINT) {

            return CDRF_NOTIFYITEMDRAW

        } 

        else if (dwDrawStage = CDDS_ITEMPREPAINT) {

            local offsetState := A_PtrSize == 8 ? 64 : 40

            local uItemState := NumGet(lParam, offsetState, "UInt")

            

            if (uItemState & CDIS_FOCUS) {

                NumPut("UInt", uItemState & ~CDIS_FOCUS, lParam, offsetState)

            }



            if (ctrlHwnd = this.ScriptList.Hwnd && (uItemState & CDIS_SELECTED)) {

                NumPut("UInt", uItemState & ~(CDIS_FOCUS | CDIS_SELECTED), lParam, offsetState)

            }

            return CDRF_NOTIFYSUBITEMDRAW

        }

        else if (dwDrawStage = CDDS_SUBITEMPREPAINT && ctrlHwnd = this.ScriptList.Hwnd) {

            local offsetItemSpec := A_PtrSize == 8 ? 56 : 36

            local row := NumGet(lParam, offsetItemSpec, "UPtr")

            

            local isSelected := SendMessage(0x102C, row, LVIS_SELECTED, this.ScriptList.Hwnd) & LVIS_SELECTED

            

            local offsetSubItem := A_PtrSize == 8 ? 88 : 56

            local iSubItem := NumGet(lParam, offsetSubItem, "Int")

            

            local offsetClrText := A_PtrSize == 8 ? 80 : 48

            local offsetClrTextBk := A_PtrSize == 8 ? 84 : 52

            

            local bgColor := (this.IsDraggingScript && row == this.DragHoverRow) ? 0x00335C1E : (isSelected ? 0x3d3d3d : 0x0a0a0a)

            

            if (row >= 0 && row < this.DisplayList.Length) {

                local item := this.DisplayList[row + 1]

                local isChild := item.Has("isChild") && item["isChild"]

                

                if (iSubItem == 0) { 

                    textColor := isChild ? 0xFFFFFF : 0x44FF44

                    NumPut("UInt", textColor, lParam, offsetClrText)

                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)

                    return CDRF_NEWFONT

                }

                

                if (iSubItem == 1) { 

                    textColor := 0xFFFF00

                    NumPut("UInt", textColor, lParam, offsetClrText)

                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)

                    return CDRF_NEWFONT

                }

                

                if (iSubItem == 2) { 

                    local status := item.Has("statusRaw") ? item["statusRaw"] : ""

                    if (status = "Suspended") {

                        NumPut("UInt", 0x00D7FF, lParam, offsetClrText) 

                    } else {

                        NumPut("UInt", 0x44FF44, lParam, offsetClrText) 

                    }

                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)

                    return CDRF_NEWFONT

                }

                if (iSubItem == 3) {
                    local tHasGui := item.Has("hasGui") && item["hasGui"]
                    NumPut("UInt", tHasGui ? 0x00FC86BB : 0x00888888, lParam, offsetClrText)
                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)
                    return CDRF_NEWFONT
                }

                if (iSubItem == 4) {
                    NumPut("UInt", 0x00C0B8B0, lParam, offsetClrText)
                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)
                    return CDRF_NEWFONT
                }

                if (iSubItem == 5) {
                    NumPut("UInt", 0x00D6C698, lParam, offsetClrText)
                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)
                    return CDRF_NEWFONT
                }

                if (iSubItem == 6) {
                    NumPut("UInt", 0x00A8E6CF, lParam, offsetClrText)
                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)
                    return CDRF_NEWFONT
                }
                if (iSubItem == 7) {
                    NumPut("UInt", 0x00F0D870, lParam, offsetClrText)
                    NumPut("UInt", bgColor, lParam, offsetClrTextBk)
                    return CDRF_NEWFONT
                }

            }

        }

        return 0

    }



    SearchBoxWndProc(hwnd, msg, wParam, lParam) {

        static WM_KEYDOWN := 0x100, VK_BACK := 0x08, VK_RETURN := 0x0D, WM_CHAR := 0x102, DEL_CHAR := 0x7F

        if (msg = WM_CHAR && (wParam = DEL_CHAR || wParam = 0x0D || wParam = 0x0A))

            return 0

        if (msg = WM_KEYDOWN && wParam = VK_RETURN)

            return 0

        

        if (msg = WM_KEYDOWN && wParam = VK_BACK && GetKeyState("Ctrl", "P")) {

            local text := this.SearchBox.Value

            if (StrLen(text) > 0) {

                local result := SendMessage(0xB0, 0, 0, hwnd)

                local caretPos := result & 0xFFFF

                

                if (caretPos > 0) {

                    local i := caretPos

                    while (i >= 1 && SubStr(text, i, 1) = " ")

                        i--

                    while (i >= 1 && SubStr(text, i, 1) != " ")

                        i--

                    

                    local before := (i >= 1) ? SubStr(text, 1, i) : ""

                    local after := (caretPos < StrLen(text)) ? SubStr(text, caretPos + 1) : ""

                    

                    this.SearchBox.Value := before . after

                    SendMessage(0xB1, i, i, hwnd)

                    this.FilterScripts(this.SearchBox, "")

                }

            }

            return 0

        }

        return DllCall("CallWindowProc", "Ptr", this.SearchBoxOldProc, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")

    }



    ListViewWndProc(hwnd, msg, wParam, lParam) {

        static WM_KEYDOWN := 0x100, VK_DELETE := 0x2E, VK_ESCAPE := 0x1B

        static VK_A := 0x41, VK_C := 0x43, VK_X := 0x58, VK_Z := 0x5A

        static WM_MOUSEMOVE := 0x200

        static WM_LBUTTONDOWN := 0x201

        static WM_LBUTTONUP := 0x202

        static WM_RBUTTONDOWN := 0x204

        static WM_RBUTTONUP := 0x205

        static WM_CAPTURECHANGED := 0x215

        static LVM_HITTEST := 0x1012

        static LVIS_SELECTED := 0x0002

        static lastRow := -1

        if (msg = 0x004E && (this.SortMode = "Name" || this.SortMode = "DateModified" || this.SortMode = "Size")) { ; WM_NOTIFY -> Far-right sort arrow on column header
            local hHeader := this.ScriptListHeaderHwnd
            if (hHeader && NumGet(lParam, 0, "Ptr") == hHeader && NumGet(lParam, A_PtrSize * 2, "Int") == -12) { ; NM_CUSTOMDRAW
                local stage := NumGet(lParam, A_PtrSize * 3, "UInt")
                if (stage == 0x1) ; CDDS_PREPAINT
                    return 0x20 ; CDRF_NOTIFYITEMDRAW
                if (stage == 0x10001) ; CDDS_ITEMPREPAINT
                    return 0x10 ; CDRF_NOTIFYPOSTPAINT
                if (stage == 0x10002) { ; CDDS_ITEMPOSTPAINT
                    local colIdx := NumGet(lParam, A_PtrSize = 8 ? 56 : 36, "UPtr")
                    if ((colIdx == 4 && this.SortMode = "DateModified") || (colIdx == 5 && this.SortMode = "Size") || (colIdx == 6 && this.SortMode = "Name")) {
                        local hdc := NumGet(lParam, A_PtrSize = 8 ? 32 : 16, "Ptr")
                        local rcOff := A_PtrSize = 8 ? 40 : 20
                        local rLeft := NumGet(lParam, rcOff, "Int")
                        local rTop := NumGet(lParam, rcOff + 4, "Int")
                        local rRight := NumGet(lParam, rcOff + 8, "Int")
                        local rBottom := NumGet(lParam, rcOff + 12, "Int")
                        if ((rRight - rLeft) > 22) {
                            local cx := rRight - 10
                            local cy := (rTop + rBottom) // 2
                            local pts := Buffer(24, 0)
                            if (this.SortAsc) {
                                NumPut("Int", cx,     "Int", cy - 3, pts, 0)
                                NumPut("Int", cx - 4, "Int", cy + 2, pts, 8)
                                NumPut("Int", cx + 4, "Int", cy + 2, pts, 16)
                            } else {
                                NumPut("Int", cx - 4, "Int", cy - 2, pts, 0)
                                NumPut("Int", cx + 4, "Int", cy - 2, pts, 8)
                                NumPut("Int", cx,     "Int", cy + 3, pts, 16)
                            }
                            local hBrush := DllCall("gdi32\CreateSolidBrush", "UInt", 0x001E1E1E, "Ptr")
                            local hPen := DllCall("gdi32\CreatePen", "Int", 0, "Int", 1, "UInt", 0x001E1E1E, "Ptr")
                            local oldBrush := DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", hBrush, "Ptr")
                            local oldPen := DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", hPen, "Ptr")
                            DllCall("gdi32\Polygon", "Ptr", hdc, "Ptr", pts, "Int", 3)
                            DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", oldBrush)
                            DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", oldPen)
                            DllCall("gdi32\DeleteObject", "Ptr", hBrush)
                            DllCall("gdi32\DeleteObject", "Ptr", hPen)
                        }
                    }
                    return 0
                }
            }
            if (hHeader && NumGet(lParam, 0, "Ptr") == hHeader) {
                local hdrNotifyCode := NumGet(lParam, A_PtrSize * 2, "Int")
                if (hdrNotifyCode == -327 || hdrNotifyCode == -307) { ; HDN_ENDTRACKW / HDN_ENDTRACKA
                    SetTimer(() => this.FixHorizontalScrollAfterTrack(), -15)
                }
            }
        }

        if (msg = 0x007B) { ; WM_CONTEXTMENU -> Right-click menu disabled
            return 0
        }

        if (msg = 0x0203) { ; WM_LBUTTONDBLCLK -> Instant expand/collapse on Master row
            if (this.LockModeActive)
                return 0
            local dbx := lParam & 0xFFFF
            if (dbx > 0x7FFF)
                dbx -= 0x10000
            local dby := (lParam >> 16) & 0xFFFF
            if (dby > 0x7FFF)
                dby -= 0x10000
            local htDbl := Buffer(24, 0)
            NumPut("Int", dbx, htDbl, 0)
            NumPut("Int", dby, htDbl, 4)
            local dblRow := SendMessage(LVM_HITTEST, 0, htDbl.Ptr, hwnd)
            if (dblRow >= 0 && (dblRow + 1) <= this.DisplayList.Length) {
                local dblItem := this.DisplayList[dblRow + 1]
                if (dblItem.Has("isMaster") && dblItem["isMaster"]) {
                    local dmPath := dblItem["path"]
                    this.ExpandedMasters[dmPath] := !(this.ExpandedMasters.Has(dmPath) && this.ExpandedMasters[dmPath])
                    this._LastRenderSig := ""
                    this.RenderDisplayList()
                    return 0
                }
            }
        }

        if (msg = WM_LBUTTONDOWN) {
            if (this.LockModeActive)
                return DllCall("CallWindowProc", "Ptr", this.ListViewOldProc, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")

            local dx := lParam & 0xFFFF

            if (dx > 0x7FFF)

                dx -= 0x10000

            local dy := (lParam >> 16) & 0xFFFF

            if (dy > 0x7FFF)

                dy -= 0x10000



            this.CancelScriptDrag(hwnd)

            this.IsSweepSelecting := false

            this.SweepLastRow := -1



            if (!GetKeyState("Shift", "P") && !GetKeyState("Ctrl", "P")) {

                local htDown := Buffer(24, 0)

                NumPut("Int", dx, htDown, 0)

                NumPut("Int", dy, htDown, 4)

                local downRow := SendMessage(LVM_HITTEST, 0, htDown.Ptr, hwnd)

                if (downRow >= 0 && (downRow + 1) <= this.DisplayList.Length) {

                    local candItem := this.DisplayList[downRow + 1]
                    ; Instant 1-click expand/collapse when clicking the ▶ / ▼ arrow on a Master row!
                    local arrowHitPx := Round(36 * (A_ScreenDPI / 96.0))
                    if (candItem.Has("isMaster") && candItem["isMaster"] && dx <= arrowHitPx) {
                        local mPath := candItem["path"]
                        this.ExpandedMasters[mPath] := !(this.ExpandedMasters.Has(mPath) && this.ExpandedMasters[mPath])
                        this._LastRenderSig := ""
                        this.RenderDisplayList()
                        return 0
                    }

                    local rowState := SendMessage(0x102C, downRow, 2, hwnd) ; LVM_GETITEMSTATE, LVIS_SELECTED = 2



                    if (rowState & 2) {

                        ; Clicked an ALREADY SELECTED row -> Drag-and-Drop ONLY the selected scripts!

                        if (this.SortMode = "") {

                            local selItems := []

                            local sRow := 0

                            while (sRow := this.ScriptList.GetNext(sRow)) {

                                if (sRow >= 1 && sRow <= this.DisplayList.Length) {

                                    local sIt := this.DisplayList[sRow]

                                    if !(sIt.Has("isMaster") && sIt["isMaster"])

                                        selItems.Push(sIt)

                                }

                            }

                            this.DragCandidateRow := downRow + 1

                            this.DragCandidateItem := candItem

                            this.DragStartX := dx

                            this.DragStartY := dy

                            this.DragMouseButton := "L"

                            if (selItems.Length >= 1 && !(candItem.Has("isMaster") && candItem["isMaster"])) {

                                this.DragCandidateItems := selItems

                            } else {

                                this.DragCandidateItems := [candItem]

                            }

                            this.DragPendingSingleClickRow := downRow + 1

                            return 0

                        }

                    } else {

                        ; Clicked an UNSELECTED row -> Hold Left-Click to Sweep-Select multiple scripts!

                        this.IsSweepSelecting := true

                        this.SweepLastRow := downRow

                        this.DragCandidateRow := 0

                        this.DragCandidateItem := ""

                        this.DragCandidateItems := []

                        this.DragPendingSingleClickRow := 0

                        this.ScriptList.Modify(0, "-Select")

                        this.ScriptList.Modify(downRow + 1, "Select Focus")

                        this.UpdateButtonStates()

                        DllCall("SetCapture", "Ptr", hwnd)

                        return 0

                    }

                }

            }

        }



        if (msg = WM_RBUTTONDOWN) {
            if (this.LockModeActive)
                return DllCall("CallWindowProc", "Ptr", this.ListViewOldProc, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
            local rdx := lParam & 0xFFFF
            if (rdx > 0x7FFF)
                rdx -= 0x10000
            local rdy := (lParam >> 16) & 0xFFFF
            if (rdy > 0x7FFF)
                rdy -= 0x10000

            this.CancelScriptDrag(hwnd)

            if (this.SortMode = "" && this.TypeFilter = "All") {
                local htRDown := Buffer(24, 0)
                NumPut("Int", rdx, htRDown, 0)
                NumPut("Int", rdy, htRDown, 4)
                local rDownRow := SendMessage(LVM_HITTEST, 0, htRDown.Ptr, hwnd)
                if (rDownRow >= 0 && (rDownRow + 1) <= this.DisplayList.Length) {
                    local rCand := this.DisplayList[rDownRow + 1]
                    this.DragCandidateRow := rDownRow + 1
                    this.DragCandidateItem := rCand
                    this.DragCandidateItems := [rCand]
                    this.DragStartX := rdx
                    this.DragStartY := rdy
                    this.DragMouseButton := "R"
                }
            }
        }

        if (msg = WM_RBUTTONUP) {
            if (this.IsDraggingScript && this.DragMouseButton = "R") {
                local rDroppedItem := this.DragCandidateItem
                local rDroppedMaster := this.DragTargetMaster
                local rDropMode := this.DragActionMode
                local rDropIdx := this.DragTargetIndex
                this.SuppressNextContextMenu := true
                SetTimer(() => (this.SuppressNextContextMenu := false), -250)
                this.CancelScriptDrag(hwnd)
                if (rDropMode = "move_master" && IsObject(rDroppedMaster) && IsObject(rDroppedItem)) {
                    SetTimer(() => this.MoveScriptBetweenMasters(rDroppedItem, rDroppedMaster), -10)
                } else if (IsObject(rDroppedItem)) {
                    if (rDropMode = "reorder_child" && rDropIdx > 0)
                        SetTimer(() => this.ReorderChildInMaster(rDroppedItem, {toIndex: rDropIdx}), -10)
                    else if (rDropMode = "reorder_top" && rDropIdx > 0)
                        SetTimer(() => this.ReorderTopScript(rDroppedItem, {toIndex: rDropIdx}), -10)
                }
                return 0
            }
            if (this.DragMouseButton = "R") {
                this.DragCandidateRow := 0
                this.DragCandidateItem := ""
                this.DragCandidateItems := []
                this.DragMouseButton := ""
            }
        }

        if (msg = WM_CAPTURECHANGED) {
            if (this.IsSweepSelecting) {
                this.IsSweepSelecting := false
                this.SweepLastRow := -1
            }
            if (this.IsDraggingScript)
                this.CancelScriptDrag(hwnd)
        }

        if (msg = WM_LBUTTONUP) {

            lastRow := -1
            if (this.IsSweepSelecting) {
                this.IsSweepSelecting := false
                this.SweepLastRow := -1
                try DllCall("ReleaseCapture")
                this.UpdateButtonStates()
                return 0
            }
            if (this.IsDraggingScript) {
                local droppedItem := this.DragCandidateItem
                local droppedItems := this.DragCandidateItems
                local droppedMaster := this.DragTargetMaster
                local dropMode := this.DragActionMode
                local dropIdx := this.DragTargetIndex
                this.CancelScriptDrag(hwnd)
                if (dropMode = "move_master" && IsObject(droppedMaster)) {
                    if (IsObject(droppedItems) && droppedItems.Length > 1)
                        SetTimer(() => this.MoveScriptsBatchToMaster(droppedItems, droppedMaster), -10)
                    else if (IsObject(droppedItem))
                        SetTimer(() => this.MoveScriptBetweenMasters(droppedItem, droppedMaster), -10)
                } else if (IsObject(droppedItem)) {
                    if (dropMode = "reorder_child" && dropIdx > 0)
                        SetTimer(() => this.ReorderChildInMaster(droppedItem, {toIndex: dropIdx}), -10)
                    else if (dropMode = "reorder_top" && dropIdx > 0)
                        SetTimer(() => this.ReorderTopScript(droppedItem, {toIndex: dropIdx}), -10)
                }
                return 0
            }
            if (this.DragPendingSingleClickRow > 0) {
                local clickRow := this.DragPendingSingleClickRow
                this.DragPendingSingleClickRow := 0
                this.ScriptList.Modify(0, "-Select")
                this.ScriptList.Modify(clickRow, "Select Focus")
            }
            this.DragCandidateRow := 0
            this.DragCandidateItem := ""
            this.DragCandidateItems := []

        }

        if (msg = WM_MOUSEMOVE && this.IsSweepSelecting && (wParam & 0x0001)) {

            local sx := lParam & 0xFFFF

            if (sx > 0x7FFF)

                sx -= 0x10000

            local sy := (lParam >> 16) & 0xFFFF

            if (sy > 0x7FFF)

                sy -= 0x10000

            local htSw := Buffer(24, 0)

            NumPut("Int", sx, htSw, 0)

            NumPut("Int", sy, htSw, 4)

            local swRow := SendMessage(LVM_HITTEST, 0, htSw.Ptr, hwnd)

            if (swRow >= 0 && (swRow + 1) <= this.DisplayList.Length) {

                local rFrom := (this.SweepLastRow >= 0) ? Min(this.SweepLastRow, swRow) : swRow

                local rTo := (this.SweepLastRow >= 0) ? Max(this.SweepLastRow, swRow) : swRow

                loop (rTo - rFrom + 1) {

                    local curR := rFrom + A_Index

                    if (curR >= 1 && curR <= this.DisplayList.Length)

                        this.ScriptList.Modify(curR, "Select")

                }

                this.ScriptList.Modify(swRow + 1, "Focus Vis")

                this.SweepLastRow := swRow

                this.UpdateButtonStates()

            }

            return 0

        }



        if (msg = WM_MOUSEMOVE && (((this.DragMouseButton = "R") && (wParam & 0x0002)) || ((this.DragMouseButton != "R") && (wParam & 0x0001)))) {

            local x := lParam & 0xFFFF
            if (x > 0x7FFF)
                x -= 0x10000
            local y := (lParam >> 16) & 0xFFFF
            if (y > 0x7FFF)
                y -= 0x10000

            if (this.DragCandidateRow > 0 && !this.IsDraggingScript) {
                if (Abs(x - this.DragStartX) > 6 || Abs(y - this.DragStartY) > 6) {
                    this.IsDraggingScript := true
                    DllCall("SetCapture", "Ptr", hwnd)
                }
            }

            if (this.IsDraggingScript) {
                local htDrag := Buffer(24, 0)
                NumPut("Int", x, htDrag, 0)
                NumPut("Int", y, htDrag, 4)
                local hoverRow := SendMessage(LVM_HITTEST, 0, htDrag.Ptr, hwnd)

                local dragItem := this.DragCandidateItem
                local dragCount := IsObject(this.DragCandidateItems) ? this.DragCandidateItems.Length : 1
                local isMultiDrag := (dragCount > 1)
                local dragIsMaster := !isMultiDrag && dragItem.Has("isMaster") && dragItem["isMaster"]
                local dragIsChild := !isMultiDrag && dragItem.Has("isChild") && dragItem["isChild"]
                local srcParentPath := (dragIsChild && dragItem.Has("parentPath")) ? dragItem["parentPath"] : ""

                this.DragActionMode := ""
                this.DragTargetMaster := ""
                this.DragTargetIndex := 0
                local newHighlight := -1

                if (hoverRow >= 0 && (hoverRow + 1) <= this.DisplayList.Length) {
                    local hoverItem := this.DisplayList[hoverRow + 1]
                    local hoverIsMaster := hoverItem.Has("isMaster") && hoverItem["isMaster"]
                    local hoverIsChild := hoverItem.Has("isChild") && hoverItem["isChild"]
                    local hoverParentPath := (hoverIsChild && hoverItem.Has("parentPath")) ? hoverItem["parentPath"] : ""

                    if (dragIsMaster) {
                        ; Dragging a Master script -> reorder among top-level scripts!
                        local tgtTopPath := hoverIsChild ? hoverParentPath : hoverItem["path"]
                        if (tgtTopPath != "" && StrCompare(tgtTopPath, dragItem["path"], false) != 0) {
                            for tIdx, tIt in this.AllScripts {
                                if (StrCompare(tIt["path"], tgtTopPath, false) == 0) {
                                    this.DragActionMode := "reorder_top"
                                    this.DragTargetIndex := tIdx
                                    newHighlight := this.FindDisplayRowByPath(tIt["path"], true)
                                    if (newHighlight < 0)
                                        newHighlight := hoverRow
                                    ToolTip("Reorder '" dragItem["name"] "' -> #" tIdx)
                                    break
                                }
                            }
                        } else {
                            ToolTip("Drag '" dragItem["name"] "' up or down to reorder")
                        }
                    } else if (dragIsChild && hoverIsMaster && srcParentPath != "" && StrCompare(hoverItem["path"], srcParentPath, false) == 0) {
                        this.DragActionMode := "reorder_child"
                        this.DragTargetIndex := 1
                        newHighlight := hoverRow
                        ToolTip("Reorder '" dragItem["name"] "' -> #1 (Top) in " hoverItem["name"])
                    } else if (dragIsChild && hoverIsChild && srcParentPath != "" && StrCompare(hoverParentPath, srcParentPath, false) == 0) {
                        ; Dragging a child over a sibling in the SAME Master -> reorder in-place!
                        if (StrCompare(hoverItem["path"], dragItem["path"], false) != 0) {
                            local pM := this.FindMasterByPath(srcParentPath)
                            if (IsObject(pM) && pM.Has("children")) {
                                for cIdx, ch in pM["children"] {
                                    if (StrCompare(ch["path"], hoverItem["path"], false) == 0) {
                                        this.DragActionMode := "reorder_child"
                                        this.DragTargetIndex := cIdx
                                        newHighlight := hoverRow
                                        ToolTip("Reorder '" dragItem["name"] "' -> #" cIdx " in " pM["name"])
                                        break
                                    }
                                }
                            }
                        } else {
                            ToolTip("Drag '" dragItem["name"] "' up/down to reorder or onto another Master")
                        }
                    } else {
                        ; Moving child/standalone to a DIFFERENT Master, or reordering standalone among top-level scripts
                        local candidateMaster := ""
                        local highlightRow := -1
                        if (hoverIsMaster) {
                            candidateMaster := hoverItem
                            highlightRow := hoverRow
                        } else if (hoverIsChild && hoverParentPath != "") {
                            local pMaster := this.FindMasterByPath(hoverParentPath)
                            if (IsObject(pMaster)) {
                                candidateMaster := pMaster
                                highlightRow := this.FindDisplayRowByPath(pMaster["path"], true)
                            }
                        }
                        local canMoveToCand := false
                        if (IsObject(candidateMaster)) {
                            if (isMultiDrag) {
                                for mIt in this.DragCandidateItems {
                                    local mParent := (mIt.Has("isChild") && mIt["isChild"] && mIt.Has("parentPath")) ? mIt["parentPath"] : ""
                                    if (StrCompare(candidateMaster["path"], mParent, false) != 0) {
                                        canMoveToCand := true
                                        break
                                    }
                                }
                            } else if (StrCompare(candidateMaster["path"], srcParentPath, false) != 0) {
                                canMoveToCand := true
                            }
                        }
                        if (canMoveToCand) {
                            this.DragActionMode := "move_master"
                            this.DragTargetMaster := candidateMaster
                            newHighlight := highlightRow
                            if (isMultiDrag) {
                                ToolTip("Move " dragCount " scripts -> " candidateMaster["name"])
                            } else {
                                local verb := (srcParentPath != "") ? "Move" : "Add"
                                ToolTip(verb " '" dragItem["name"] "' -> " candidateMaster["name"])
                            }
                        } else if (!isMultiDrag && !dragIsChild && !hoverIsChild && StrCompare(hoverItem["path"], dragItem["path"], false) != 0) {
                            for tIdx, tIt in this.AllScripts {
                                if (StrCompare(tIt["path"], hoverItem["path"], false) == 0) {
                                    this.DragActionMode := "reorder_top"
                                    this.DragTargetIndex := tIdx
                                    newHighlight := hoverRow
                                    ToolTip("Reorder '" dragItem["name"] "' -> #" tIdx)
                                    break
                                }
                            }
                        } else {
                            ToolTip(isMultiDrag ? ("Drag " dragCount " scripts onto another Master to move") : ("Drag '" dragItem["name"] "' up/down to reorder or onto another Master"))
                        }
                    }
                } else {
                    ToolTip(isMultiDrag ? ("Drag " dragCount " scripts onto another Master to move") : ("Drag '" dragItem["name"] "' up or down to reorder"))
                }

                if (newHighlight != this.DragHoverRow) {
                    this.DragHoverRow := newHighlight
                    DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", 0)
                }
                return 0
            }

            local htInfo := Buffer(24, 0)

            NumPut("Int", x, htInfo, 0)

            NumPut("Int", y, htInfo, 4)

            local row := SendMessage(LVM_HITTEST, 0, htInfo.Ptr, hwnd)

            if (row != -1 && row != lastRow) {

                lastRow := row

                local focusedRow := this.ScriptList.GetNext(0, "Focused")

                if (focusedRow > 0) {

                    local targetRow := row + 1

                    this.ScriptList.Opt("-Redraw")

                    this.ScriptList.Modify(0, "-Select")

                    local start := (focusedRow < targetRow) ? focusedRow : targetRow

                    local end := (focusedRow > targetRow) ? focusedRow : targetRow

                    loop (end - start + 1) {

                        this.ScriptList.Modify(start + A_Index - 1, "Select")

                    }

                    this.ScriptList.Opt("+Redraw")

                    this.UpdateButtonStates()

                }

            }

        }

        if (msg = WM_KEYDOWN) {
            if (this.LockModeActive) {
                if (wParam = VK_DELETE || GetKeyState("Ctrl") || GetKeyState("Ctrl", "P")) {
                    this.GuardLockMode()
                    return 0
                }
                return DllCall("CallWindowProc", "Ptr", this.ListViewOldProc, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
            }

            local ctrl := GetKeyState("Ctrl") || GetKeyState("Ctrl", "P")

            if (wParam = VK_ESCAPE && this.IsDraggingScript) {

                this.CancelScriptDrag(hwnd)

                return 0

            } else if (wParam = VK_DELETE) {

                this.HandleFileDeletion()

                return 0

            } else if (ctrl && wParam = VK_A) {

                this.ScriptList.Modify(0, "Select")

                this.UpdateButtonStates()

                return 0

            } else if (ctrl && wParam = VK_C) {

                this.ClipboardHandler(false)

                return 0

            } else if (ctrl && wParam = VK_X) {

                this.ClipboardHandler(true)

                return 0

            } else if (ctrl && wParam = 0x56) { ; Ctrl+V -> Paste & run .ahk script file(s) from Clipboard

                this.PasteScriptsFromClipboard()

                return 0

            } else if (ctrl && wParam = VK_Z) {

                this.UndoUnified()

                return 0

            }

        }

        if (msg = 0x104 && wParam = VK_Z && (GetKeyState("Alt") || GetKeyState("Alt", "P"))) { ; WM_SYSKEYDOWN -> Alt+Z reliable fallback
            if (this.GuardLockMode())
                return 0
            this.UndoUnified()
            return 0
        }

        return DllCall("CallWindowProc", "Ptr", this.ListViewOldProc, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")

    }



    PushUndo(actionObj) {
        try actionObj.ts := A_TickCount
        this.UndoStack.Push(actionObj)
        if (this.UndoStack.Length > 25)
            this.UndoStack.RemoveAt(1)
    }

    OnCtrlZHotkey() {
        if (this.GuardLockMode())
            return
        try {
            if (IsObject(this.SearchBox) && this.MainGui.FocusedCtrl == this.SearchBox) {
                Send("^z")
                return
            }
        }
        this.UndoUnified()
    }

    UndoUnified() {
        if (this.GuardLockMode())
            return
        local hasStack := (this.UndoStack.Length > 0)
        local hasHist := (this.ActionHistory.Length > 0)
        if (!hasStack && !hasHist) {
            this.ShowStatus("Nothing to undo (Alt+Z / Ctrl+Z)", 2000, "warning")
            return
        }
        if (hasStack && !hasHist) {
            this.UndoManagerAction()
            return
        }
        if (!hasStack && hasHist) {
            this.UndoLastAction()
            return
        }
        local tsStack := 0
        local tsHist := 0
        try tsStack := this.UndoStack[this.UndoStack.Length].ts
        try tsHist := this.ActionHistory[this.ActionHistory.Length].ts
        if (tsStack >= tsHist)
            this.UndoManagerAction()
        else
            this.UndoLastAction()
    }

    UndoManagerAction() {
        if (this.UndoStack.Length == 0) {
            if (this.ActionHistory.Length > 0) {
                this.UndoLastAction()
                return
            }
            this.ShowStatus("Nothing to undo (Alt+Z / Ctrl+Z)", 2200, "warning")
            return
        }
        local act := this.UndoStack.Pop()
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        try {
            if (act.type = "master_snapshot") {
                this.SuppressAutoReloadUntil := A_TickCount + 4500
                ; 1. Close any temporary standalone instances spawned by the undone action
                if (act.HasProp("closePaths") && IsObject(act.closePaths)) {
                    for cp in act.closePaths {
                        local cHw := 0
                        if (this.IsScriptRunning(cp, &cHw) && cHw)
                            try PostMessage(0x111, 65405, 0,, "ahk_id " cHw) ; ID_FILE_EXIT
                    }
                }
                ; 2. Reverse any file moves back to exact original paths
                if (act.HasProp("fileMoves") && IsObject(act.fileMoves)) {
                    local fmIdx := act.fileMoves.Length
                    while (fmIdx >= 1) {
                        local fm := act.fileMoves[fmIdx]
                        if (fm.origPath != fm.newPath && FileExist(fm.newPath))
                            try FileMove(fm.newPath, fm.origPath, true)
                        fmIdx -= 1
                    }
                }
                ; 3. Restore exact previous file content of every modified Master and reload cleanly
                if (act.HasProp("masters") && IsObject(act.masters)) {
                    for mSnap in act.masters {
                        if (mSnap.path != "" && FileExist(mSnap.path)) {
                            local fUndo := FileOpen(mSnap.path, "w", "UTF-8")
                            fUndo.Write(mSnap.content)
                            fUndo.Close()
                            this.SyncWatcherAfterMove(mSnap.path)
                            this.SafeReloadScriptByPath(mSnap.path)
                        }
                    }
                }
                ; 4. Re-launch any scripts that were originally running standalone
                if (act.HasProp("launchPaths") && IsObject(act.launchPaths)) {
                    for lp in act.launchPaths {
                        if (FileExist(lp)) {
                            local lpCopy := lp
                            SetTimer(((p, *) => this.LaunchDetachedStandalone(p)).Bind(lpCopy), -350)
                        }
                    }
                }
                local uMsg := (act.HasProp("label") && act.label != "") ? act.label : "Restored previous state"
                this.ShowStatus("Undo: " uMsg, 3000, "success")
                SetTimer(() => this.RefreshScripts(), -800)
            } else if (act.type = "kill_standalone") {
                local cnt := 0
                for it in act.items {
                    if (FileExist(it.path)) {
                        try {
                            Run('"' it.path '"')
                            cnt++
                        }
                    }
                }
                this.ShowStatus("Undo: Relaunched " cnt " script(s)", 3000, "success")
                SetTimer(() => this.RefreshScripts(), -600)
            } else if (act.type = "kill_child") {
                if (FileExist(act.masterPath)) {
                    ; If it was running standalone after removal, close the standalone instance first to avoid duplicates
                    if (act.HasProp("childPath") && act.childPath != "") {
                        local cHwnd := 0
                        if (this.IsScriptRunning(act.childPath, &cHwnd) && cHwnd)
                            try PostMessage(0x111, 65405, 0,, "ahk_id " cHwnd) ; ID_FILE_EXIT
                    }
                    this.SuppressAutoReloadUntil := A_TickCount + 3000
                    this.InsertIncludesIntoMaster(act.masterPath, [act.incLine])
                    try this.FileModTimes[StrLower(act.masterPath)] := this.GetFileChangeSig(act.masterPath)
                    local mHwnd := 0
                    if (this.IsScriptRunning(act.masterPath, &mHwnd) && mHwnd)
                        try PostMessage(0x111, 65400, 0,, "ahk_id " mHwnd)
                    this.ShowStatus("Undo: Restored " act.name " to Master", 3000, "success")
                    SetTimer(() => this.RefreshScripts(), -800)
                }
            } else if (act.type = "move_master") {
                ; Remove from target Master
                if (FileExist(act.targetMasterPath)) {
                    SplitPath(act.targetMasterPath, , &tDir)
                    local tContent := FileRead(act.targetMasterPath, "UTF-8")
                    local tKept := []
                    for rawL in StrSplit(tContent, "`n", "`r") {
                        local tr := Trim(rawL)
                        if RegExMatch(tr, "i)^#Include(?:Again)?\s+[\*<\x22\x27]?([^\x22\x27>]+)[\x22\x27>]?", &m) {
                            SplitPath(Trim(m[1]), &fn)
                            if (StrCompare(fn, act.fileName, false) == 0)
                                continue
                        }
                        tKept.Push(rawL)
                    }
                    local tOut := ""
                    for idx, l in tKept
                        tOut .= (idx > 1 ? "`r`n" : "") l
                    local fT := FileOpen(act.targetMasterPath, "w", "UTF-8")
                    fT.Write(tOut)
                    fT.Close()
                }
                ; Move file back if it was moved
                if (act.origPath != act.newPath && FileExist(act.newPath)) {
                    try FileMove(act.newPath, act.origPath, true)
                }
                ; Re-add to source Master if it came from one
                if (act.sourceMasterPath != "" && FileExist(act.sourceMasterPath)) {
                    SplitPath(act.sourceMasterPath, , &sDir)
                    local pref := RTrim(sDir, "\") "\"
                    local incStr := (StrLen(act.origPath) > StrLen(pref) && StrCompare(SubStr(act.origPath, 1, StrLen(pref)), pref, false) == 0)
                        ? ("#include " SubStr(act.origPath, StrLen(pref) + 1))
                        : ('#Include "' act.origPath '"')
                    this.InsertIncludesIntoMaster(act.sourceMasterPath, [incStr])
                    local sHwnd := 0
                    if (this.IsScriptRunning(act.sourceMasterPath, &sHwnd) && sHwnd)
                        try PostMessage(0x111, 65400, 0,, "ahk_id " sHwnd)
                }
                local tHwnd := 0
                if (this.IsScriptRunning(act.targetMasterPath, &tHwnd) && tHwnd)
                    try PostMessage(0x111, 65400, 0,, "ahk_id " tHwnd)
                if (act.sourceMasterPath = "" && FileExist(act.origPath)) {
                    local uPath := act.origPath
                    SetTimer(((p, *) => this.LaunchDetachedStandalone(p)).Bind(uPath), -350)
                }
                this.ShowStatus("Undo: Moved " act.fileName " back", 3000, "success")
                SetTimer(() => this.RefreshScripts(), -600)
            } else if (act.type = "reorder_child") {
                if (FileExist(act.masterPath)) {
                    local rItem := Map("parentPath", act.masterPath, "path", act.childPath, "name", act.name)
                    this.ReorderChildInMaster(rItem, {toIndex: act.fromPos}, true)
                    this.ShowStatus("Undo: Restored " act.name " to #" act.fromPos, 2800, "success")
                }
            } else if (act.type = "reorder_top") {
                if (IsObject(act.prevOrder)) {
                    this.TopScriptOrder := act.prevOrder
                    this.SaveSettings()
                    this.AllScripts := this.SortList(this.AllScripts)
                    this.RenderDisplayList()
                    this.ShowStatus("Undo: Restored order for " act.name, 2500, "success")
                }
            }
        } finally {
            DetectHiddenWindows(prevDHW)
        }
    }

    UpdateDuplicateWarning() {
        local counts := Map()
        local details := Map()

        ; Count every active running standalone script AND every active (non-suspended) child script inside running Masters
        for item in this.AllScripts {
            local isChild := item.Has("isChild") && item["isChild"]
            local isSusp := item.Has("isSuspended") && item["isSuspended"]
            if (isChild && isSusp)
                continue
            local fn := ""
            SplitPath(item["path"], &fn)
            if (fn = "")
                continue
            local key := StrLower(fn)
            counts[key] := counts.Has(key) ? (counts[key] + 1) : 1
            if (!details.Has(key))
                details[key] := {name: fn, sources: []}
            local srcLabel := isChild ? ("inside " item["parentName"]) : "standalone"
            details[key].sources.Push(srcLabel)
        }

        local dups := []
        local dupNames := []
        for k, cnt in counts {
            if (cnt > 1) {
                dups.Push(details[k])
                dupNames.Push(details[k].name " (x" cnt ")")
            }
        }
        this.DuplicateDetails := dups

        local shouldShow := (dups.Length > 0)
        local changed := (shouldShow != this.DupWarnVisible)
        this.DupWarnVisible := shouldShow

        if (this.DupWarnBar) {
            if (shouldShow) {
                local summary := ""
                for idx, dn in dupNames
                    summary .= (idx > 1 ? ", " : "") dn
                this.DupWarnBar.Text := "  ⚠  Duplicate running: " summary
                this.DupWarnBar.Visible := true
            } else {
                this.DupWarnBar.Visible := false
            }
        }

        if (changed && this.MainGui && WinExist("ahk_id " this.MainGui.Hwnd)) {
            local cw := 0, ch := 0
            try {
                this.MainGui.GetClientPos(,, &cw, &ch)
                if (cw > 0 && ch > 0)
                    this.OnGuiSize(this.MainGui, 0, cw, ch)
            }
        }
    }

    ShowDuplicateDetails() {
        if (this.DuplicateDetails.Length == 0)
            return
        local msg := "The following script(s) are running more than once:`n`n"
        for d in this.DuplicateDetails {
            local whereStr := ""
            for idx, s in d.sources
                whereStr .= (idx > 1 ? " + " : "") s
            msg .= "• " d.name "  (" whereStr ")`n"
        }
        msg .= "`nClose/Kill one copy and this warning will disappear automatically."
        MsgBox(msg, "Duplicate Scripts Warning", "Icon! 262144")
    }

    RefreshScripts(force := false) {

        if (this.IsProcessing || this._isRefreshing)
            return
        this._isRefreshing := true
        if (force) {
            try this.ChildWeightCache.Clear()
            this._LastRenderSig := ""
        }



        this.SearchBox.Value := ""

        local prevDHW := A_DetectHiddenWindows

        local prevTMM := A_TitleMatchMode

        DetectHiddenWindows(true)

        SetTitleMatchMode(2)

        

        this.AllScripts := []

        local newList := []



        try {

            for hwnd in WinGetList("ahk_class AutoHotkey") {

                if !WinExist("ahk_id " hwnd)

                    continue



                local title := WinGetTitle("ahk_id " hwnd)



                local version := ""

                if RegExMatch(title, " - AutoHotkey (v[^\s]+)$", &verMatch) {

                    version := verMatch[1]

                }

                

                local scriptPath := RegExReplace(title, " - AutoHotkey v[^\s]+$")

                local scriptName := ""

                SplitPath(scriptPath, &scriptName)



                if (!this.ShowManagerInList && (StrCompare(scriptPath, A_ScriptFullPath, false) == 0 || StrCompare(scriptName, A_ScriptName, false) == 0 || RegExMatch(scriptName, "i)^AHK_Manager.*\.ahk$") || hwnd == A_ScriptHwnd))

                    continue

                if !FileExist(scriptPath)

                    continue

                  

                if (scriptName = "launcher.ahk")

                    continue



                if !(scriptName ~= "\.exe$") {

                    local isMasterSusp := this.IsScriptSuspended(hwnd, scriptPath)

                    this.SuspendedScripts[scriptPath] := isMasterSusp

                    local status := isMasterSusp ? "Suspended" : "Running"

                    

                    children := this.GetIncludedScripts(scriptPath)

                    isMaster := (children.Length > 0) || InStr(scriptName, "Master")

                    guiHk := this.GetGuiHotkey(scriptPath)

                    hasGui := (guiHk != "") && this.CheckHasGui(scriptPath)



                    local data := Map()

                    data["name"] := scriptName

                    data["version"] := version

                    data["id"] := hwnd

                    data["path"] := scriptPath

                    data["statusRaw"] := status

                    data["isMaster"] := isMaster

                    data["hasGui"] := hasGui

                    data["guiHk"] := guiHk

                    data["children"] := children



                    for c in children {

                        local isChildSusp := (c.Has("indivSuspended") && c["indivSuspended"]) || isMasterSusp

                        c["parentId"] := hwnd

                        c["statusRaw"] := isChildSusp ? "Suspended" : "Running"

                        c["version"] := version

                    }

                    

                    newList.Push(data)

                }

            }

        }

         

        this.AllScripts := this.SortList(newList)

        

        totalCount := 0

        for item in this.AllScripts {

            totalCount++

            if item.Has("children")

                totalCount += item["children"].Length

        }

        

        this.ScriptCountLabel.Value := (totalCount = 1) ? "1 script running" : totalCount " scripts running"
        this.UpdateDuplicateWarning()

        

        DetectHiddenWindows(prevDHW)

        SetTitleMatchMode(prevTMM)

        

        this.RenderDisplayList(force)
        if (force)
            this.ShowStatus("List, file sizes & RAM refreshed", 1800, "success")

        this._isRefreshing := false
    }



    MatchesTypeFilter(it) {
        if (this.TypeFilter = "All")
            return true
        local hg := it.Has("hasGui") && it["hasGui"]
        return (this.TypeFilter = "GUI") ? hg : !hg
    }

    BuildDisplayFingerprint(searchText) {
        local sig := searchText "|" this.TypeFilter "|" this.SortMode "|" (this.SortAsc ? "1" : "0") "|" this.RamHeaderMode "|" this.AllScripts.Length
        for it in this.AllScripts {
            local p := it["path"]
            local isExp := (this.ExpandedMasters.Has(p) && this.ExpandedMasters[p]) ? "1" : "0"
            local isSusp := (this.SuspendedScripts.Has(p) && this.SuspendedScripts[p]) ? "1" : "0"
            local cCnt := (it.Has("children") && IsObject(it["children"])) ? it["children"].Length : 0
            sig .= "`n" p "|" isExp "|" isSusp "|" cCnt "|" this.FormatFileModified(p) "|" this.GetFileSizeSortKey(p) "|" this.FormatScriptRam(it)
            if (isExp = "1" && cCnt > 0) {
                for ch in it["children"] {
                    local cp := ch["path"]
                    local cs := (ch.Has("indivSuspended") && ch["indivSuspended"]) ? "1" : "0"
                    sig .= ";" cp ":" cs ":" this.FormatFileModified(cp) ":" this.GetFileSizeSortKey(cp)
                }
            }
        }
        return sig
    }

    RenderDisplayList(force := false) {
        if (this._isRendering)
            return
        local curSearch := Trim(this.SearchBox.Value)
        local curSig := this.BuildDisplayFingerprint(curSearch)
        if (!force && this.HasOwnProp("_LastRenderSig") && this._LastRenderSig == curSig && this.ScriptList.GetCount() > 0) {
            this.UpdateButtonStates()
            return
        }
        this._LastRenderSig := curSig
        this._isRendering := true
        local prevCrit := A_IsCritical
        Critical("On")
        local prevTopIdx := 0
        try prevTopIdx := SendMessage(0x1027, 0, 0, this.ScriptList.Hwnd) ; LVM_GETTOPINDEX
        try {

        this.ScriptList.Opt("-Redraw")

        this.ScriptList.Delete()

        this.ScriptMap.Clear()

        this.DisplayList := []

        searchText := Trim(this.SearchBox.Value)
        hasActiveFilter := (searchText != "" || this.TypeFilter != "All")

        if (this.SortMode = "Name" || this.SortMode = "DateModified" || this.SortMode = "Size" || this.SortMode = "RAM") {
            ; Keep Master parent -> children tree 100% intact while sorting both top-level items & children within each Master!
            local groups := []
            for item in this.AllScripts {
                hasChildren := item.Has("isMaster") && item["isMaster"]
                isExpanded := this.ExpandedMasters.Has(item["path"]) && this.ExpandedMasters[item["path"]]
                parentMatches := (searchText = "" || InStr(item["name"], searchText)) && this.MatchesTypeFilter(item)
                matchingChildren := []
                if (hasChildren) {
                    for child in item["children"] {
                        if ((searchText = "" || InStr(child["name"], searchText)) && this.MatchesTypeFilter(child))
                            matchingChildren.Push(child)
                    }
                }
                showChildren := hasActiveFilter ? (matchingChildren.Length > 0) : isExpanded
                if (parentMatches || matchingChildren.Length > 0) {
                    local pPath := item["path"]
                    local pKey := (this.SortMode = "Name") ? item["name"] : ((this.SortMode = "DateModified") ? this.GetFileModSortKey(pPath) : ((this.SortMode = "RAM") ? this.GetScriptRamBytes(item) : this.GetFileSizeSortKey(pPath)))
                    local cList := []
                    if (showChildren) {
                        local srcChildren := hasActiveFilter ? matchingChildren : item["children"]
                        for ch in srcChildren {
                            local cPath := ch["path"]
                            local cKey := (this.SortMode = "Name") ? ch["name"] : ((this.SortMode = "DateModified") ? this.GetFileModSortKey(cPath) : ((this.SortMode = "RAM") ? this.GetChildRamBytes(item, ch) : this.GetFileSizeSortKey(cPath)))
                            cList.Push({child: ch, sortKey: cKey})
                        }
                        if (cList.Length > 1) {
                            loop cList.Length - 1 {
                                local ci := A_Index
                                loop cList.Length - ci {
                                    local cj := A_Index
                                    local ca := cList[cj], cb := cList[cj + 1]
                                    local cCmp := (this.SortMode = "Name") ? DllCall("shlwapi\StrCmpLogicalW", "WStr", ca.sortKey, "WStr", cb.sortKey, "Int") : ((this.SortMode = "DateModified") ? StrCompare(ca.sortKey, cb.sortKey) : ((ca.sortKey < cb.sortKey) ? -1 : ((ca.sortKey > cb.sortKey) ? 1 : 0)))
                                    if (cCmp == 0)
                                        cCmp := DllCall("shlwapi\StrCmpLogicalW", "WStr", ca.child["name"], "WStr", cb.child["name"], "Int")
                                    if (this.SortAsc ? (cCmp > 0) : (cCmp < 0)) {
                                        cList[cj] := cb
                                        cList[cj + 1] := ca
                                    }
                                }
                            }
                        }
                    }
                    groups.Push({item: item, hasChildren: hasChildren, showChildren: showChildren, sortKey: pKey, children: cList})
                }
            }
            if (groups.Length > 1) {
                loop groups.Length - 1 {
                    local gi := A_Index
                    loop groups.Length - gi {
                        local gj := A_Index
                        local ga := groups[gj], gb := groups[gj + 1]
                        local gCmp := (this.SortMode = "Name") ? DllCall("shlwapi\StrCmpLogicalW", "WStr", ga.sortKey, "WStr", gb.sortKey, "Int") : ((this.SortMode = "DateModified") ? StrCompare(ga.sortKey, gb.sortKey) : ((ga.sortKey < gb.sortKey) ? -1 : ((ga.sortKey > gb.sortKey) ? 1 : 0)))
                        if (gCmp == 0)
                            gCmp := DllCall("shlwapi\StrCmpLogicalW", "WStr", ga.item["name"], "WStr", gb.item["name"], "Int")
                        if (this.SortAsc ? (gCmp > 0) : (gCmp < 0)) {
                            groups[gj] := gb
                            groups[gj + 1] := ga
                        }
                    }
                }
            }
            for grp in groups {
                local item := grp.item
                local hasGui := item.Has("hasGui") && item["hasGui"]
                local prefix := grp.hasChildren ? (grp.showChildren ? "▼ " : "▶ ") : "   "
                local guiTag := hasGui ? " [GUI]" : ""
                local displayName := prefix . item["name"] . guiTag
                local isMasterSusp := (this.SuspendedScripts.Has(item["path"]) && this.SuspendedScripts[item["path"]])
                item["statusRaw"] := isMasterSusp ? "Suspended" : "Running"
                this.ScriptList.Add(, displayName, item["version"], item["statusRaw"], hasGui ? "GUI" : "No GUI", this.FormatFileModified(item["path"]), this.FormatFileSize(item["path"]), this.FormatSortNameTag(item["name"]), this.FormatScriptRam(item))
                this.ScriptMap[displayName] := item
                this.ScriptMap[item["name"]] := item
                this.DisplayList.Push(item)
                if (grp.showChildren) {
                    local childIndex := 1
                    for ce in grp.children {
                        local child := ce.child
                        local cHasGui := child.Has("hasGui") && child["hasGui"]
                        local cGuiTag := cHasGui ? " [GUI]" : ""
                        local childDisplayName := "      " childIndex ". " child["name"] . cGuiTag
                        local isChildSusp := (child.Has("indivSuspended") && child["indivSuspended"]) || isMasterSusp
                        child["statusRaw"] := isChildSusp ? "Suspended" : "Running"
                        this.ScriptList.Add(, childDisplayName, item["version"], child["statusRaw"], cHasGui ? "GUI" : "No GUI", this.FormatFileModified(child["path"]), this.FormatFileSize(child["path"]), this.FormatSortNameTag(child["name"]), this.FormatChildRam(item, child))
                        this.ScriptMap[childDisplayName] := child
                        this.ScriptMap[child["name"]] := child
                        this.DisplayList.Push(child)
                        childIndex++
                    }
                }
            }
        } else {

            for item in this.AllScripts {

                hasChildren := item.Has("isMaster") && item["isMaster"]

                isExpanded := this.ExpandedMasters.Has(item["path"]) && this.ExpandedMasters[item["path"]]

                parentMatches := (searchText = "" || InStr(item["name"], searchText)) && this.MatchesTypeFilter(item)

                matchingChildren := []

                if (hasChildren) {

                    for child in item["children"] {

                        if ((searchText = "" || InStr(child["name"], searchText)) && this.MatchesTypeFilter(child))

                            matchingChildren.Push(child)

                    }

                }

                showChildren := hasActiveFilter ? (matchingChildren.Length > 0) : isExpanded

                if (parentMatches || matchingChildren.Length > 0) {

                    hasGui := item.Has("hasGui") && item["hasGui"]

                    prefix := hasChildren ? (showChildren ? "▼ " : "▶ ") : "   "

                    guiTag := hasGui ? " [GUI]" : ""

                    displayName := prefix . item["name"] . guiTag

                    isMasterSusp := (this.SuspendedScripts.Has(item["path"]) && this.SuspendedScripts[item["path"]])

                    item["statusRaw"] := isMasterSusp ? "Suspended" : "Running"

                    this.ScriptList.Add(, displayName, item["version"], item["statusRaw"], hasGui ? "GUI" : "No GUI", this.FormatFileModified(item["path"]), this.FormatFileSize(item["path"]), this.FormatSortNameTag(item["name"]), this.FormatScriptRam(item))

                    this.ScriptMap[displayName] := item

                    this.ScriptMap[item["name"]] := item

                    this.DisplayList.Push(item)

                    if (showChildren) {

                        childListToRender := hasActiveFilter ? matchingChildren : item["children"]

                        childIndex := 1

                        for child in childListToRender {

                            cHasGui := child.Has("hasGui") && child["hasGui"]

                            cGuiTag := cHasGui ? " [GUI]" : ""

                            childDisplayName := "      " childIndex ". " child["name"] . cGuiTag

                            isChildSusp := (child.Has("indivSuspended") && child["indivSuspended"]) || isMasterSusp

                            child["statusRaw"] := isChildSusp ? "Suspended" : "Running"

                            this.ScriptList.Add(, childDisplayName, item["version"], child["statusRaw"], cHasGui ? "GUI" : "No GUI", this.FormatFileModified(child["path"]), this.FormatFileSize(child["path"]), this.FormatSortNameTag(child["name"]), this.FormatChildRam(item, child))

                            this.ScriptMap[childDisplayName] := child

                            this.ScriptMap[child["name"]] := child

                            this.DisplayList.Push(child)

                            childIndex++

                        }

                    }

                }

            }

        }

        try this.UpdateColumnSortHeaders()

        this.AdjustColumns()
        if (prevTopIdx > 0 && this.ScriptList.GetCount() > prevTopIdx)
            try SendMessage(0x1013, prevTopIdx, 0, this.ScriptList.Hwnd)
        } finally {
            this.ScriptList.Opt("+Redraw")
            this._isRendering := false
            Critical(prevCrit)
        }
        this.UpdateButtonStates()

    }



    AutoRefresh() {

        if (this.IsProcessing)

            return

            

        static lastHash := ""

        local prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)

        

        local hwndList := []

        try {

            for hwnd in WinGetList("ahk_class AutoHotkey") {

                hwndList.Push(hwnd)

            }

        }



        DetectHiddenWindows(prevDHW)



        if (hwndList.Length == 0 && lastHash == "")

            return



        local currentHash := ""

        if (hwndList.Length > 0) {

            loop hwndList.Length - 1 {

                local i := A_Index

                loop hwndList.Length - i {

                    local j := A_Index

                    if (hwndList[j] > hwndList[j+1]) {

                        local temp := hwndList[j]

                        hwndList[j] := hwndList[j+1]

                        hwndList[j+1] := temp

                    }

                }

            }

            

            for h in hwndList {

                currentHash .= h "|"

            }

        }

        

        if (currentHash != lastHash) {

            lastHash := currentHash

            this.RefreshScripts()

        }

    }



    FilterScripts(ctrl, *) {

        this.RenderDisplayList()

    }



    UndoLastAction() {

        if (this.ActionHistory.Length = 0) {

            this.ShowStatus("Nothing to undo", 1500, "warning")

            this.ScriptList.Focus()

            return

        }



        local lastAction := this.ActionHistory.Pop()

        

        if (lastAction.type = "process_kill") {

            this.ShowStatus("Undoing last kill action...")

            local restoredCount := 0

            

            for path in lastAction.paths {

                local fName := ""

                SplitPath(path, &fName)

                if (fName = "launcher.ahk")

                    continue



                try {

                    if FileExist(path) {

                        Run(path)

                        restoredCount++

                    }

                }

            }

            if (restoredCount > 0)

                this.ShowStatus("Restored " restoredCount (restoredCount == 1 ? " script" : " scripts"), 3000, "success")

            else

                this.ShowStatus("Restoration failed", 3000, "warning")

                 

        } else if (lastAction.type = "file_delete") {

            try {

                local f := FileOpen(lastAction.path, "w")

                if (lastAction.data.Size > 0)

                    f.RawWrite(lastAction.data)

                f.Close()

                this.ShowStatus("Restored script", 3000, "success")

            } catch {

                this.ShowStatus("Failed to restore file", 3000, "warning")

            }

        }

            

        SetTimer(() => this.RefreshScripts(), -500)

        try WinActivate("ahk_id " this.MainGui.Hwnd)

        this.ScriptList.Focus()

    }



    SetEditMode(mode) {
        this.EditMode := (mode = "builtin") ? "builtin" : "notepad"
        this.SaveSettings()
        this.ShowStatus("Edit mode set to: " (this.EditMode = "builtin" ? "Built-in Dark Editor" : "Notepad"), 2500, "success")
    }

    OpenBuiltInCodeEditor(scriptInfo) {
        local filePath := scriptInfo["path"]
        if (!FileExist(filePath)) {
            this.ShowStatus("File not found: " filePath, 2500, "warning")
            return
        }

        SplitPath(filePath, &fileName)
        local parentPath := (scriptInfo.Has("isChild") && scriptInfo["isChild"] && scriptInfo.Has("parentPath")) ? scriptInfo["parentPath"] : ""
        local content := ""
        try content := FileRead(filePath, "UTF-8")

        local edW := 860
        local edH := 600
        local edGui := Gui("+Resize +MinSize640x400", "Editor - " fileName)
        edGui.BackColor := "121216"
        edGui.SetFont("s9", "Segoe UI")

        ; Apply Windows 11 dark title bar, border & ForceDark scrollbars
        try {
            local hUx := DllCall("GetModuleHandle", "Str", "uxtheme.dll", "Ptr")
            if (!hUx)
                hUx := DllCall("LoadLibrary", "Str", "uxtheme.dll", "Ptr")
            if (hUx) {
                local fnAppMode := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 135, "Ptr")
                if (fnAppMode)
                    DllCall(fnAppMode, "Int", 2) ; ForceDark
                local fnFlush := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 136, "Ptr")
                if (fnFlush)
                    DllCall(fnFlush)
            }
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", edGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", edGui.Hwnd, "UInt", 35, "UInt*", 0x00161212, "UInt", 4)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", edGui.Hwnd, "UInt", 36, "UInt*", 0x00FFFFFF, "UInt", 4)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", edGui.Hwnd, "UInt", 34, "UInt*", 0x0033333D, "UInt", 4)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", edGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
        }

        ; Top toolbar
        local topBg := edGui.AddText("x0 y0 w" edW " h44 Background18181E", "")
        local titleLbl := edGui.AddText("x14 y11 w195 h22 c00EE88 Background18181E +0x4000", fileName)
        titleLbl.SetFont("s10 Bold", "Segoe UI")

        local btnFindMode := edGui.AddButton("x214 y10 w54 h24 -0x10000", "Text")
        btnFindMode.SetFont("s8 Bold", "Segoe UI")

        local findEd := edGui.AddEdit("x272 y10 w160 h24 Background0D0D11 cFFFFFF -E0x200 +Border", "")
        findEd.SetFont("s9", "Segoe UI")
        SendMessage(0x1501, 1, StrPtr("Find text..."), findEd.Hwnd) ; EM_SETCUEBANNER
        try DllCall("uxtheme\SetWindowTheme", "Ptr", findEd.Hwnd, "Str", "DarkMode_Explorer", "Str", " ")

        local btnFind := edGui.AddButton("x438 y10 w56 h24 -0x10000", "Find")
        btnFind.SetFont("s8 Bold", "Segoe UI")

        local btnSave := edGui.AddButton("x504 y10 w76 h24 -0x10000", "Save")
        btnSave.SetFont("s8 Bold", "Segoe UI")

        local btnSaveRel := edGui.AddButton("x586 y10 w114 h24 -0x10000", "Save && Reload")
        btnSaveRel.SetFont("s8 Bold", "Segoe UI")

        local btnExt := edGui.AddButton("x706 y10 w76 h24 -0x10000", "Notepad")
        btnExt.SetFont("s8", "Segoe UI")

        local btnClose := edGui.AddButton("x788 y10 w58 h24 -0x10000", "Close")
        btnClose.SetFont("s8", "Segoe UI")

        ; Main code editor area
        local codeEd := edGui.AddEdit("x10 y52 w" (edW - 20) " h" (edH - 84) " Multi WantTab HScroll VScroll Background0D0D11 cE6E8EE -E0x200 +Border", content)
        codeEd.SetFont("s10", "Consolas")
        try DllCall("uxtheme\SetWindowTheme", "Ptr", codeEd.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)

        ; Bottom status strip
        local lineCnt := StrSplit(content, "`n").Length
        local statusTxt := edGui.AddText("x12 y" (edH - 24) " w" (edW - 24) " h18 c88889A Background121216 +0x4000", filePath "  |  " lineCnt " lines  |  Ctrl+S Save & Reload  |  Ctrl+F Text  |  Ctrl+G Line #")
        statusTxt.SetFont("s8", "Segoe UI")

        local isDirty := false
        local lastFindPos := 1
        local findMode := "text" ; "text" or "line"

        setSearchMode := (mode) => (
            findMode := mode,
            btnFindMode.Text := (mode = "line") ? "Line #" : "Text",
            btnFind.Text := (mode = "line") ? "Go" : "Find",
            SendMessage(0x1501, 1, StrPtr(mode = "line" ? "Go to line #..." : "Find text..."), findEd.Hwnd),
            findEd.Focus()
        )

        btnFindMode.OnEvent("Click", (*) => setSearchMode(findMode = "text" ? "line" : "text"))

        codeEd.OnEvent("Change", (*) => (
            isDirty := true,
            titleLbl.Text := fileName " *"
        ))

        doSave := (alsoReload := true) => (
            FileOpen(filePath, "w", "UTF-8").Write(codeEd.Value),
            isDirty := false,
            titleLbl.Text := fileName,
            statusTxt.Opt("c00EE88"),
            statusTxt.Text := (alsoReload ? "Saved & Reloaded: " : "Saved: ") fileName " (" StrSplit(codeEd.Value, "`n").Length " lines)",
            alsoReload ? this.ReloadScriptOrMaster(filePath, parentPath) : 0
        )

        doFind := (*) => (
            needle := Trim(findEd.Value),
            needle = "" ? 0 : (
                findMode = "line"
                    ? this.GoToLineInCodeEdit(codeEd, needle, statusTxt)
                    : this.FindInCodeEdit(codeEd, needle, &lastFindPos, statusTxt)
            )
        )

        btnSave.OnEvent("Click", (*) => doSave(true))
        btnSaveRel.OnEvent("Click", (*) => doSave(true))
        btnFind.OnEvent("Click", doFind)
        btnExt.OnEvent("Click", (*) => (Run('"' this.EditorPath '" "' filePath '"')))
        btnClose.OnEvent("Click", (*) => edGui.Destroy())
        edGui.OnEvent("Close", (*) => edGui.Destroy())
        edGui.OnEvent("Escape", (*) => edGui.Destroy())

        edGui.OnEvent("Size", (gObj, minMax, w, h) => (
            minMax == -1 ? 0 : (
                topBg.Move(0, 0, w, 44),
                btnClose.Move(w - 68, 10),
                btnExt.Move(w - 150, 10),
                btnSaveRel.Move(w - 270, 10),
                btnSave.Move(w - 352, 10),
                btnFind.Move(w - 414, 10),
                findEd.Move(Max(210, w - 580), 10, 160),
                btnFindMode.Move(Max(152, w - 638), 10, 54),
                titleLbl.Move(14, 11, Max(110, w - 658)),
                codeEd.Move(10, 52, w - 20, h - 84),
                statusTxt.Move(12, h - 24, w - 24, 18)
            )
        ))

        ; Scoped editor hotkeys (Ctrl+S, Ctrl+Shift+S, Ctrl+F Text, Ctrl+G Line #, Enter in Find box)
        HotIfWinActive("ahk_id " edGui.Hwnd)
        try Hotkey("^s", (*) => doSave(true), "On")
        try Hotkey("^+s", (*) => doSave(true), "On")
        try Hotkey("^f", (*) => setSearchMode("text"), "On")
        try Hotkey("^g", (*) => setSearchMode("line"), "On")
        try Hotkey("Enter", (*) => (edGui.FocusedCtrl == findEd ? doFind() : Send("{Enter}")), "On")
        HotIfWinActive()

        edGui.Show("w" edW " h" edH " Center")
        codeEd.Focus()
        SendMessage(0x00B1, 0, 0, codeEd.Hwnd) ; EM_SETSEL -> place cursor at start (no full-file blue select)
    }

    GoToLineInCodeEdit(codeEd, lineStr, statusTxt) {
        if !RegExMatch(lineStr, "^\d+$") {
            statusTxt.Opt("cFFAA44")
            statusTxt.Text := "Enter a valid line number (e.g. 120)"
            return
        }
        local totalLines := SendMessage(0x00BA, 0, 0, codeEd.Hwnd) ; EM_GETLINECOUNT
        local targetLine := Integer(lineStr)
        if (targetLine < 1)
            targetLine := 1
        if (targetLine > totalLines)
            targetLine := totalLines
        local charIdx := SendMessage(0x00BB, targetLine - 1, 0, codeEd.Hwnd) ; EM_LINEINDEX
        local lineLen := SendMessage(0x00C1, charIdx, 0, codeEd.Hwnd) ; EM_LINELENGTH
        codeEd.Focus()
        SendMessage(0x00B1, charIdx, charIdx + lineLen, codeEd.Hwnd) ; EM_SETSEL
        SendMessage(0x00B7, 0, 0, codeEd.Hwnd) ; EM_SCROLLCARET
        statusTxt.Opt("c00EE88")
        statusTxt.Text := "Jumped to line " targetLine " / " totalLines
    }

    FindInCodeEdit(codeEd, needle, &lastPos, statusTxt) {
        local txt := codeEd.Value
        local found := InStr(txt, needle, false, lastPos)
        if (!found && lastPos > 1)
            found := InStr(txt, needle, false, 1)
        if (found) {
            local startIdx := found - 1
            local endIdx := startIdx + StrLen(needle)
            codeEd.Focus()
            SendMessage(0x00B1, startIdx, endIdx, codeEd.Hwnd) ; EM_SETSEL
            SendMessage(0x00B7, 0, 0, codeEd.Hwnd) ; EM_SCROLLCARET
            lastPos := found + StrLen(needle)
            statusTxt.Opt("c00EE88")
            statusTxt.Text := "Found match for: " needle
        } else {
            statusTxt.Opt("cFFAA44")
            statusTxt.Text := "No match found for: " needle
        }
    }

    ReloadScriptOrMaster(filePath, parentPath := "") {
        local target := (parentPath != "" && FileExist(parentPath)) ? parentPath : filePath
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        local hwnd := 0
        if (this.IsScriptRunning(target, &hwnd) && hwnd)
            try PostMessage(0x111, 65400, 0,, "ahk_id " hwnd)
        DetectHiddenWindows(prevDHW)
        SetTimer(() => this.RefreshScripts(), -500)
    }

    EditScript() {
        if (this.GuardLockMode())
            return

        local targetScripts := this.GetSelectedScripts()



        if (targetScripts.Length == 0) {

            local focusedRow := this.ScriptList.GetNext(0, "Focused")

            if (focusedRow) {

                local name := this.ScriptList.GetText(focusedRow, 1)

                if this.ScriptMap.Has(name)

                    targetScripts.Push(this.ScriptMap[name])

            }

        }



        if (targetScripts.Length == 0) {

            this.ShowStatus("No script selected", 2000, "warning")

            return

        }



        local openedCount := 0



        for scriptInfo in targetScripts {

            if !FileExist(scriptInfo["path"]) {

                continue

            }



            try {
                if (this.EditMode = "builtin") {
                    this.OpenBuiltInCodeEditor(scriptInfo)
                    openedCount++
                    break ; Open one organized editor window at a time
                } else {
                    Run('"' this.EditorPath '" "' scriptInfo["path"] '"')
                    openedCount++
                }
            }

        }

        

        if (openedCount > 0)

            this.ShowStatus("Editing " openedCount (openedCount == 1 ? " script" : " scripts"), 3000, "success")

        else

            this.ShowStatus("Failed to open scripts", 3000, "warning")

    }



    HandleFileDeletion() {
        if (this.GuardLockMode())
            return

        if this.IsProcessing

            return

            

        local targets := this.GetSelectedScripts()



        if (targets.Length == 0) {

            local row := this.ScriptList.GetNext(0, "Focused")

            if (row > 0) {

                local name := this.ScriptList.GetText(row, 1)

                if this.ScriptMap.Has(name)

                    targets.Push(this.ScriptMap[name])

            }

        }



        if (targets.Length == 0)

            return



        this.IsProcessing := true 

        this.MainGui.Opt("+OwnDialogs") 



        local isPerm := GetKeyState("Shift", "P")

        local msg := ""

        

        if (targets.Length == 1) {

            msg := isPerm ? "Permanently delete this script?`n`n" targets[1]["path"] : "Move this script to Recycle Bin?`n`n" targets[1]["path"]

        } else {

            msg := isPerm ? "Permanently delete " targets.Length " scripts?" : "Move " targets.Length " scripts to Recycle Bin?"

        }



        this.IsDialogActive := true

        confirmed := (MsgBox(msg, "Confirm", "YesNo Icon!") == "Yes")

        this.IsDialogActive := false



        if (!confirmed) {

            this.IsProcessing := false

            return

        }

            

        local deletedCount := 0

        local errorCount := 0



        for info in targets {

            local backupBuf := Buffer(0)

            try {

                if FileExist(info["path"]) {

                    local f := FileOpen(info["path"], "r")

                    backupBuf.Size := f.Length

                    f.Pos := 0

                    f.RawRead(backupBuf)

                    f.Close()

                    

                    this.ActionHistory.Push({type: "file_delete", path: info["path"], data: backupBuf, ts: A_TickCount})

                }

            }



            try {

                targetHwnd := info.Has("id") ? info["id"] : (info.Has("parentId") ? info["parentId"] : 0)

                if (targetHwnd && WinExist("ahk_id " targetHwnd)) {

                    PostMessage(0x111, 65405, 0,, "ahk_id " targetHwnd)

                    Sleep(50)

                    if WinExist("ahk_id " targetHwnd)

                        ProcessClose(WinGetPID("ahk_id " targetHwnd))

                }

            }



            try {

                if FileExist(info["path"]) {

                    if isPerm

                        FileDelete(info["path"])

                    else

                        FileRecycle(info["path"])

                    

                    deletedCount++

                }

            } catch as err {

                errorCount++

            }

        }



        if (errorCount > 0)

            this.ShowStatus("Deleted " deletedCount ", Failed " errorCount, 3000, "warning")

        else

            this.ShowStatus("Deleted " deletedCount (deletedCount == 1 ? " script" : " scripts"), 3000, "kill")



        this.IsProcessing := false

        this.RefreshScripts()

    }



    ClipboardHandler(isCut) {
        if (this.GuardLockMode())
            return

        local targetScripts := []

        local seenPaths := Map()

        local row := 0

        while (row := this.ScriptList.GetNext(row)) {

            local name := this.ScriptList.GetText(row, 1)

            if this.ScriptMap.Has(name) {

                local p := this.ScriptMap[name]["path"]

                if (!seenPaths.Has(StrLower(p)) && FileExist(p)) {

                    seenPaths[StrLower(p)] := true

                    targetScripts.Push(p)

                }

            }

        }



        if (targetScripts.Length = 0) {

            this.ShowStatus("No scripts selected", 1500, "warning")

            return

        }



        if this.CopyFilesToClipboard(targetScripts, isCut) {

            local suffix := (targetScripts.Length == 1) ? " script " : " scripts "

            this.ShowStatus(targetScripts.Length suffix (isCut ? "cut" : "copied"), 3000, "success")

        } else {

            this.ShowStatus("Clipboard busy — please try again", 2500, "warning")

        }

    }

    PasteScriptsFromClipboard() {
        if (this.GuardLockMode())
            return
        local clipPaths := []
        ; 1) Try CF_HDROP (copied files from Windows Explorer)
        if DllCall("user32\OpenClipboard", "Ptr", 0) {
            local hDrop := DllCall("user32\GetClipboardData", "UInt", 15, "Ptr")
            if (hDrop) {
                local cnt := DllCall("shell32\DragQueryFileW", "Ptr", hDrop, "UInt", 0xFFFFFFFF, "Ptr", 0, "UInt", 0, "UInt")
                loop cnt {
                    local len := DllCall("shell32\DragQueryFileW", "Ptr", hDrop, "UInt", A_Index - 1, "Ptr", 0, "UInt", 0, "UInt")
                    if (len > 0) {
                        local buf := Buffer((len + 1) * 2, 0)
                        DllCall("shell32\DragQueryFileW", "Ptr", hDrop, "UInt", A_Index - 1, "Ptr", buf, "UInt", len + 1, "UInt")
                        local p := StrGet(buf, "UTF-16")
                        if (RegExMatch(p, "i)\.ahk$") && FileExist(p))
                            clipPaths.Push(p)
                    }
                }
            }
            DllCall("user32\CloseClipboard")
        }
        ; 2) Fallback: plain text file paths in clipboard
        if (clipPaths.Length == 0 && A_Clipboard != "") {
            for line in StrSplit(A_Clipboard, "`n", "`r") {
                local p := Trim(line, ' "`t')
                if (RegExMatch(p, "i)\.ahk$") && FileExist(p))
                    clipPaths.Push(p)
            }
        }
        if (clipPaths.Length == 0) {
            this.ShowStatus("Clipboard has no .ahk script files to run", 2200, "warning")
            return
        }
        local launched := 0
        for p in clipPaths {
            SplitPath(p, , &pDir)
            try {
                Run('"' A_AhkPath '" "' p '"', pDir)
                launched++
            }
        }
        if (launched > 0) {
            this.ShowStatus("Launched " launched (launched == 1 ? " pasted script" : " pasted scripts"), 2800, "success")
            SetTimer(() => this.RefreshScripts(), -650)
        }
    }



    CopyFilesToClipboard(filePaths, isCut := false) {

        if (filePaths.Length = 0)

            return false



        local totalLen := 0

        for path in filePaths

            totalLen += StrPut(path, "UTF-16")



        local dropSize := 20 + totalLen + 2

        local hDrop := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", dropSize, "Ptr")

        if (!hDrop)

            return false



        local pDrop := DllCall("GlobalLock", "Ptr", hDrop, "Ptr")

        if (!pDrop) {

            DllCall("GlobalFree", "Ptr", hDrop)

            return false

        }



        NumPut("UInt", 20, pDrop, 0) ; pFiles offset

        NumPut("UInt", 1, pDrop, 16) ; fWide = TRUE (Unicode)



        local offset := 20

        for path in filePaths {

            local written := StrPut(path, pDrop + offset, "UTF-16")

            offset += written

        }

        NumPut("UShort", 0, pDrop + offset) ; Double null terminator

        DllCall("GlobalUnlock", "Ptr", hDrop)



        if !DllCall("OpenClipboard", "Ptr", 0) {

            DllCall("GlobalFree", "Ptr", hDrop)

            return false

        }



        DllCall("EmptyClipboard")

        if !DllCall("SetClipboardData", "UInt", 15, "Ptr", hDrop, "Ptr") {

            DllCall("CloseClipboard")

            DllCall("GlobalFree", "Ptr", hDrop)

            return false

        }



        ; Set Preferred DropEffect (1 = DROPEFFECT_COPY, 2 = DROPEFFECT_MOVE/CUT)

        local fmt := DllCall("RegisterClipboardFormat", "Str", "Preferred DropEffect", "UInt")

        if (fmt) {

            local hMem := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", 4, "Ptr")

            if (hMem) {

                local pMem := DllCall("GlobalLock", "Ptr", hMem, "Ptr")

                if (pMem) {

                    NumPut("UInt", isCut ? 2 : 1, pMem)

                    DllCall("GlobalUnlock", "Ptr", hMem)

                    if !DllCall("SetClipboardData", "UInt", fmt, "Ptr", hMem, "Ptr")

                        DllCall("GlobalFree", "Ptr", hMem)

                } else {

                    DllCall("GlobalFree", "Ptr", hMem)

                }

            }

        }



        DllCall("CloseClipboard")

        return true

    }



    ResetSortAndFilter() {
        this.SortMode := ""
        this.SortAsc := true
        this.TypeFilter := "All"
        this.UpdateColumnSortHeaders()
        this.RenderDisplayList()
        this.ShowStatus("Reset sort & filter -> Default order", 2000, "info")
    }

    SetNameSort(asc := true) {
        this.SortMode := "Name"
        this.SortAsc := asc
        this.UpdateColumnSortHeaders()
        this.RenderDisplayList()
        this.ShowStatus(asc ? "Sorted by Name (A → Z)" : "Sorted by Name (Z → A)", 2000, "info")
    }

    OnScriptListColClick(ctrl, colNum) {
        if (this.GuardLockMode())
            return
        if (colNum == 1) {
            ; Script column -> reset sort & Type filter back to natural Master order
            if (this.SortMode != "" || this.TypeFilter != "All")
                this.ResetSortAndFilter()
            return
        }
        if (colNum == 7) {
            if (this.SortMode = "Name")
                this.SetNameSort(!this.SortAsc)
            else
                this.SetNameSort(true)
            return
        }
        if (colNum == 4) {
            ; Type column -> cycle filter: All -> GUI -> NoGUI -> All
            if (this.TypeFilter = "All")
                this.TypeFilter := "GUI"
            else if (this.TypeFilter = "GUI")
                this.TypeFilter := "NoGUI"
            else
                this.TypeFilter := "All"
            this.UpdateColumnSortHeaders()
            this.RenderDisplayList()
            local fMsg := (this.TypeFilter = "GUI") ? "Filter: GUI scripts only" : ((this.TypeFilter = "NoGUI") ? "Filter: No-GUI scripts only" : "Filter: All scripts")
            this.ShowStatus(fMsg, 2200, "info")
            return
        }
        if (colNum == 5) {
            if (this.SortMode = "DateModified")
                this.SortAsc := !this.SortAsc
            else {
                this.SortMode := "DateModified"
                this.SortAsc := true
            }
            this.UpdateColumnSortHeaders()
            this.RenderDisplayList()
            return
        }
        if (colNum == 6) {
            if (this.SortMode = "Size")
                this.SortAsc := !this.SortAsc
            else {
                this.SortMode := "Size"
                this.SortAsc := true
            }
            this.UpdateColumnSortHeaders()
            this.RenderDisplayList()
            return
        }
        if (colNum == 8) {
            if (this.SortMode = "RAM")
                this.SortAsc := !this.SortAsc
            else {
                this.SortMode := "RAM"
                this.SortAsc := false ; Highest RAM first
            }
            this.UpdateColumnSortHeaders()
            this.RenderDisplayList()
            return
        }
    }

    UpdateColumnSortHeaders() {
        try {
            local typeHdr := (this.TypeFilter = "GUI") ? "Type: GUI" : ((this.TypeFilter = "NoGUI") ? "Type: No GUI" : "Type")
            this.ScriptList.ModifyCol(4, , typeHdr)
            this.ScriptList.ModifyCol(5, , "Date Modified")
            this.ScriptList.ModifyCol(6, , "Size")
            this.ScriptList.ModifyCol(7, "Center", "Sort Name")
            this.ScriptList.ModifyCol(8, , this.GetTotalRamHeaderLabel())
            local hHeader := this.ScriptListHeaderHwnd ? this.ScriptListHeaderHwnd : SendMessage(0x101F, 0, 0, this.ScriptList.Hwnd) ; LVM_GETHEADER
            if (hHeader)
                DllCall("user32\InvalidateRect", "Ptr", hHeader, "Ptr", 0, "Int", 1)
        }
    }

    GetFileModSortKey(filePath) {
        if (filePath = "" || !FileExist(filePath))
            return ""
        try return FileGetTime(filePath, "M")
        return ""
    }

    GetFileSizeSortKey(filePath) {
        if (filePath = "" || !FileExist(filePath))
            return -1
        try return FileGetSize(filePath)
        return -1
    }

    FormatFileModified(filePath) {
        if (filePath = "" || !FileExist(filePath))
            return "-"
        try {
            local ts := FileGetTime(filePath, "M")
            if (ts != "")
                return FormatTime(ts, "yyyy-MM-dd  hh:mm tt")
        }
        return "-"
    }

    FormatSortNameTag(scriptName) {
        local clean := Trim(scriptName)
        if (clean = "")
            return "-"
        return StrUpper(SubStr(clean, 1, 1))
    }

    GetPidRamBytes(pid) {
        if (!pid)
            return -1
        local hProc := DllCall("kernel32\OpenProcess", "UInt", 0x1000, "Int", 0, "UInt", pid, "Ptr") ; PROCESS_QUERY_LIMITED_INFORMATION
        if (!hProc)
            return -1
        ; Exact Task Manager metric: PrivateWorkingSetSize via PROCESS_MEMORY_COUNTERS_EX2 (Win10 2004+ / Win11)
        local pmc2Size := (A_PtrSize == 8) ? 96 : 56
        local pmc2 := Buffer(pmc2Size, 0)
        NumPut("UInt", pmc2Size, pmc2, 0)
        local ok := DllCall("kernel32\K32GetProcessMemoryInfo", "Ptr", hProc, "Ptr", pmc2, "UInt", pmc2Size, "Int")
        if (ok) {
            local privWs := NumGet(pmc2, (A_PtrSize == 8) ? 80 : 44, "UPtr") ; PrivateWorkingSetSize
            if (privWs > 0) {
                DllCall("kernel32\CloseHandle", "Ptr", hProc)
                return privWs
            }
            local privCommit := NumGet(pmc2, (A_PtrSize == 8) ? 72 : 40, "UPtr") ; PrivateUsage
            if (privCommit > 0) {
                DllCall("kernel32\CloseHandle", "Ptr", hProc)
                return privCommit
            }
        }
        ; Fallback for older Windows builds: PROCESS_MEMORY_COUNTERS_EX -> PrivateUsage
        local pmcExSize := (A_PtrSize == 8) ? 80 : 44
        local pmcEx := Buffer(pmcExSize, 0)
        NumPut("UInt", pmcExSize, pmcEx, 0)
        ok := DllCall("kernel32\K32GetProcessMemoryInfo", "Ptr", hProc, "Ptr", pmcEx, "UInt", pmcExSize, "Int")
        DllCall("kernel32\CloseHandle", "Ptr", hProc)
        if (!ok)
            return -1
        local fallbackPriv := NumGet(pmcEx, (A_PtrSize == 8) ? 72 : 40, "UPtr") ; PrivateUsage
        if (fallbackPriv > 0)
            return fallbackPriv
        return NumGet(pmcEx, (A_PtrSize == 8) ? 16 : 12, "UPtr") ; WorkingSetSize
    }

    FormatRamBytesShort(bytes) {
        if (bytes >= 1073741824)
            return Format("{:.2f} GB", bytes / 1073741824.0)
        if (bytes >= 1048576)
            return Format("{:.1f} MB", bytes / 1048576.0)
        if (bytes >= 1024)
            return Format("{:.0f} KB", bytes / 1024.0)
        return "0 MB"
    }

    GetRamBreakdownBytes() {
        local myPid := DllCall("kernel32\GetCurrentProcessId", "UInt")
        local mgrBytes := myPid ? Max(0, this.GetPidRamBytes(myPid)) : 0
        local seenPids := Map()
        local scriptsBytes := 0
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        if (IsObject(this.AllScripts)) {
            for item in this.AllScripts {
                if (!IsObject(item) || (item.Has("isChild") && item["isChild"]))
                    continue
                local pid := 0
                if (item.Has("pid") && item["pid"])
                    pid := item["pid"]
                else if (item.Has("id") && item["id"])
                    try pid := WinGetPID("ahk_id " item["id"])
                if (pid && pid != myPid && !seenPids.Has(pid)) {
                    seenPids[pid] := true
                    local b := this.GetPidRamBytes(pid)
                    if (b > 0)
                        scriptsBytes += b
                }
            }
        }
        DetectHiddenWindows(prevDHW)
        return {scripts: scriptsBytes, manager: mgrBytes, all: scriptsBytes + mgrBytes}
    }

    GetTotalRamHeaderLabel() {
        local br := this.GetRamBreakdownBytes()
        local base := ""
        if (this.RamHeaderMode = "Manager")
            base := "RAM [Mgr] (" this.FormatRamBytesShort(br.manager) ")"
        else if (this.RamHeaderMode = "Scripts")
            base := "RAM (" this.FormatRamBytesShort(br.scripts) ")"
        else
            base := "RAM [All] (" this.FormatRamBytesShort(br.all) ")"
        return (this.SortMode = "RAM") ? (this.SortAsc ? (base " ▲") : (base " ▼")) : base
    }

    GetScriptRamBytes(item) {
        if (!IsObject(item) || (item.Has("isChild") && item["isChild"]))
            return -1
        local pid := 0
        if (item.Has("pid") && item["pid"])
            pid := item["pid"]
        else if (item.Has("id") && item["id"]) {
            local prevDHW := A_DetectHiddenWindows
            DetectHiddenWindows(true)
            try pid := WinGetPID("ahk_id " item["id"])
            DetectHiddenWindows(prevDHW)
        }
        if (!pid)
            return -1
        return this.GetPidRamBytes(pid)
    }

    GetChildWeight(childItem, isMasterSusp := false, liveWinBoost := 0.0) {
        local cPath := childItem.Has("path") ? childItem["path"] : ""
        if (cPath = "" || !FileExist(cPath))
            return 1.0
        local sig := this.GetFileChangeSig(cPath)
        local key := StrLower(cPath)
        local baseW := 1.0
        if (this.ChildWeightCache.Has(key) && this.ChildWeightCache[key].sig = sig) {
            baseW := this.ChildWeightCache[key].w
        } else {
            local txt := ""
            try txt := FileRead(cPath, "UTF-8")
            local effKb := 1.0
            if (txt != "") {
                ; Strip block & line comments so comments do not skew script runtime footprint
                local stripped := RegExReplace(txt, "s)/\*.*?\*/", "")
                stripped := RegExReplace(stripped, "m)^[ \t]*;.*$", "")
                effKb := Max(1.0, StrLen(stripped) / 1024.0)
                baseW := 0.65 + Min(5.5, effKb * 0.032)
                if (InStr(stripped, "gdiplus", false) || InStr(stripped, "GdipCreateBitmap", false) || InStr(stripped, "CreateDIBSection", false))
                    baseW += 3.8
                local guiCnt := 0
                local gPos := 1
                while (gPos := InStr(stripped, "Gui(", false, gPos)) {
                    guiCnt++
                    gPos += 4
                    if (guiCnt >= 6)
                        break
                }
                if (guiCnt > 0)
                    baseW += 1.6 + (guiCnt - 1) * 0.65
                if (InStr(stripped, "AddListView", false) || InStr(stripped, "AddPicture", false))
                    baseW += 0.9
                if (InStr(stripped, "ComObject(", false) || InStr(stripped, "ComCall(", false) || InStr(stripped, "Buffer(", false))
                    baseW += 1.4
                if (InStr(stripped, "SetTimer(", false))
                    baseW += 0.75
                if (InStr(stripped, "OnMessage(", false) || InStr(stripped, "InputHook(", false))
                    baseW += 0.45
            } else {
                try effKb := Max(1.0, FileGetSize(cPath) / 1024.0)
                baseW := 0.65 + Min(5.5, effKb * 0.032)
            }
            this.ChildWeightCache[key] := {sig: sig, w: baseW}
        }
        local totalChildW := baseW + liveWinBoost
        local isSusp := isMasterSusp || (childItem.Has("indivSuspended") && childItem["indivSuspended"])
        return isSusp ? (totalChildW * 0.30) : totalChildW
    }

    GetChildRamBytes(masterItem, childItem) {
        if (!IsObject(masterItem) || !IsObject(childItem))
            return -1
        local masterBytes := this.GetScriptRamBytes(masterItem)
        if (masterBytes <= 0 || !masterItem.Has("children") || masterItem["children"].Length == 0)
            return -1
        local isMasterSusp := (this.SuspendedScripts.Has(masterItem["path"]) && this.SuspendedScripts[masterItem["path"]])
        ; Inspect live AutoHotkeyGUI windows owned by this Master PID to reward active GUIs
        local masterPid := (masterItem.Has("pid") && masterItem["pid"]) ? masterItem["pid"] : 0
        local liveTitles := []
        if (masterPid) {
            local prevDHW := A_DetectHiddenWindows
            DetectHiddenWindows(true)
            try {
                for hwnd in WinGetList("ahk_pid " masterPid) {
                    try {
                        if (WinGetClass("ahk_id " hwnd) = "AutoHotkeyGUI") {
                            local t := WinGetTitle("ahk_id " hwnd)
                            if (t != "")
                                liveTitles.Push(StrLower(t))
                        }
                    }
                }
            }
            DetectHiddenWindows(prevDHW)
        }
        ; Reserve realistic AHK interpreter runtime core (~10% capped at 2.2 MB) so children reflect actual incremental footprint
        local baseOverhead := Min(Round(masterBytes * 0.10), Round(2.2 * 1024 * 1024))
        local distBytes := Max(0, masterBytes - baseOverhead)
        local totalW := 0.0
        local targetW := 0.0
        local targetPath := childItem.Has("path") ? childItem["path"] : ""
        for ch in masterItem["children"] {
            local boost := 0.0
            if (liveTitles.Length > 0 && ch.Has("name")) {
                local stem := StrLower(RegExReplace(ch["name"], "\.ahk$", ""))
                local normStem := StrReplace(stem, "_", " ")
                for lt in liveTitles {
                    if (InStr(lt, normStem) || InStr(lt, stem)) {
                        boost += 1.2
                        break
                    }
                }
            }
            local w := this.GetChildWeight(ch, isMasterSusp, boost)
            totalW += w
            if (StrCompare(ch.Has("path") ? ch["path"] : "", targetPath, false) == 0)
                targetW := w
        }
        if (totalW <= 0 || targetW <= 0)
            return -1
        return Round(distBytes * (targetW / totalW))
    }

    FormatChildRam(masterItem, childItem) {
        local bytes := this.GetChildRamBytes(masterItem, childItem)
        if (bytes < 0)
            return "Shared"
        if (bytes >= 1048576)
            return Format("{:.1f} MB", bytes / 1048576.0)
        if (bytes >= 1024)
            return Format("{:.0f} KB", bytes / 1024.0)
        return bytes " B"
    }

    FormatScriptRam(item) {
        if (IsObject(item) && item.Has("isChild") && item["isChild"])
            return "Shared"
        local bytes := this.GetScriptRamBytes(item)
        if (bytes < 0)
            return "-"
        if (bytes >= 1048576)
            return Format("{:.1f} MB", bytes / 1048576.0)
        if (bytes >= 1024)
            return Format("{:.0f} KB", bytes / 1024.0)
        return bytes " B"
    }

    FormatFileSize(filePath) {
        if (filePath = "" || !FileExist(filePath))
            return "-"
        try {
            local bytes := FileGetSize(filePath)
            if (bytes >= 1048576)
                return Format("{:.2f} MB", bytes / 1048576.0)
            if (bytes >= 1024)
                return Format("{:.1f} KB", bytes / 1024.0)
            return bytes " B"
        }
        return "-"
    }

    BuildColumnsSubMenu() {
        local m := Menu()
        m.Add("Sort by Name (A → Z)", (*) => this.SetNameSort(true))
        m.Add("Sort by Name (Z → A)", (*) => this.SetNameSort(false))
        if (this.SortMode != "" || this.TypeFilter != "All")
            m.Add("Reset Sort (Default Order)", (*) => this.ResetSortAndFilter())
        if (this.SortMode = "Name" && this.SortAsc)
            m.Check("Sort by Name (A → Z)")
        else if (this.SortMode = "Name" && !this.SortAsc)
            m.Check("Sort by Name (Z → A)")
        m.Add()
        m.Add("Version", (*) => this.ToggleColumn("Version"))
        m.Add("Status", (*) => this.ToggleColumn("Status"))
        m.Add("Type", (*) => this.ToggleColumn("Type"))
        m.Add("Date Modified", (*) => this.ToggleColumn("DateModified"))
        m.Add("Size", (*) => this.ToggleColumn("Size"))
        m.Add("Sort Name", (*) => this.ToggleColumn("SortName"))
        m.Add("RAM", (*) => this.ToggleColumn("RAM"))
        if (this.ShowColVersion)
            m.Check("Version")
        if (this.ShowColStatus)
            m.Check("Status")
        if (this.ShowColType)
            m.Check("Type")
        if (this.ShowColDateMod)
            m.Check("Date Modified")
        if (this.ShowColSize)
            m.Check("Size")
        if (this.ShowColSortName)
            m.Check("Sort Name")
        if (this.ShowColRam)
            m.Check("RAM")
        return m
    }

    ShowColumnsMenu() {
        if (this.GuardLockMode())
            return
        local m := this.BuildColumnsSubMenu()
        m.Show()
    }

    SetRamHeaderMode(mode) {
        this.RamHeaderMode := mode
        this.SaveSettings()
        this.UpdateColumnSortHeaders()
        this.AdjustColumns()
    }

    ShowRamHeaderMenu() {
        if (this.GuardLockMode())
            return
        local br := this.GetRamBreakdownBytes()
        local lblScripts := "All Scripts Only  (" this.FormatRamBytesShort(br.scripts) ")"
        local lblMgr     := "AHK Manager Only  (" this.FormatRamBytesShort(br.manager) ")"
        local lblAll     := "All Scripts + Master + Manager  (" this.FormatRamBytesShort(br.all) ")"
        local m := Menu()
        m.Add(lblScripts, (*) => this.SetRamHeaderMode("Scripts"))
        m.Add(lblMgr, (*) => this.SetRamHeaderMode("Manager"))
        m.Add(lblAll, (*) => this.SetRamHeaderMode("All"))
        if (this.RamHeaderMode = "Scripts")
            m.Check(lblScripts)
        else if (this.RamHeaderMode = "Manager")
            m.Check(lblMgr)
        else
            m.Check(lblAll)
        m.Add()
        m.Add("Show / Hide Columns", this.BuildColumnsSubMenu())
        m.Show()
    }

    ToggleShowManagerInList() {
        this.ShowManagerInList := !this.ShowManagerInList
        this.SaveSettings()
        this.RefreshScripts()
        this.ShowStatus(this.ShowManagerInList ? "AHK Manager shown in list" : "AHK Manager hidden from list", 2200, "info")
    }

    ToggleAutoReloadOnChange() {
        this.AutoReloadOnChange := !this.AutoReloadOnChange
        this.FileModTimes := Map()
        this.KnownFolderScripts := Map()
        this.SaveSettings()
        this.ShowStatus(this.AutoReloadOnChange ? "Auto-Reload on Edit / Add: ON" : "Auto-Reload on Edit / Add: OFF", 2500, "info")
    }

    GetFileChangeSig(filePath) {

        if (filePath = "" || !FileExist(filePath))

            return ""

        try {

            local ts := FileGetTime(filePath, "M")

            local sz := FileGetSize(filePath)

            return ts "|" sz

        }

        return ""

    }



    CollectScriptIniPaths(scriptPath, parentMasterPath := "") {

        local list := []

        if (scriptPath = "")

            return list

        SplitPath(scriptPath, , &sDir, , &sNoExt)

        local cands := [sDir "\" sNoExt ".ini", sDir "\" sNoExt "_Settings.ini"]

        if (parentMasterPath != "") {

            SplitPath(parentMasterPath, , &mDir)

            if (StrCompare(mDir, sDir, false) != 0) {

                cands.Push(mDir "\" sNoExt ".ini")

                cands.Push(mDir "\" sNoExt "_Settings.ini")

            }

        }

        for p in cands {

            if (FileExist(p))

                list.Push(p)

        }

        return list

    }



    WatchScriptFileChanges() {

        if (!this.AutoReloadOnChange || this.IsProcessing)

            return

        if (this.SuppressAutoReloadUntil > 0 && A_TickCount < this.SuppressAutoReloadUntil)

            return

        if ((A_TickCount - this.LastAutoReloadTick) < 1200)

            return



        local prevDHW := A_DetectHiddenWindows

        DetectHiddenWindows(true)



        ; 1. Watch AHK Manager itself for external edits (timestamp + size)

        try {

            if (FileExist(A_ScriptFullPath)) {

                local mgrKey := StrLower(A_ScriptFullPath)

                local mgrSig := this.GetFileChangeSig(A_ScriptFullPath)

                if (this.FileModTimes.Has(mgrKey)) {

                    if (mgrSig != "" && mgrSig != this.FileModTimes[mgrKey]) {

                        this.FileModTimes[mgrKey] := mgrSig

                        DetectHiddenWindows(prevDHW)
                        if (!this.LockModeActive)
                            Reload()
                        return

                    }

                } else if (mgrSig != "") {

                    this.FileModTimes[mgrKey] := mgrSig

                }

            }

        }



        ; 2. Watch all running scripts, child scripts, AND their companion .ini settings files!

        local reloadTargets := Map()

        local changedNames := []

        local iniChangedOnly := false

        local addedAny := false



        for item in this.AllScripts {

            local mPath := item.Has("path") ? item["path"] : ""

            local mName := item.Has("name") ? item["name"] : ""

            local mHwnd := this.FindLiveScriptHwnd(mName, item)



            ; Watch top-level script (.ahk)

            if (mPath != "" && FileExist(mPath)) {

                local mk := StrLower(mPath)

                local mSig := this.GetFileChangeSig(mPath)

                if (this.FileModTimes.Has(mk)) {

                    if (mSig != "" && mSig != this.FileModTimes[mk]) {

                        this.FileModTimes[mk] := mSig

                        if (mHwnd) {

                            reloadTargets[mHwnd] := mName

                            changedNames.Push(mName)

                        }

                    }

                } else if (mSig != "") {

                    this.FileModTimes[mk] := mSig

                }




            }



            if (item.Has("children") && item["children"].Length > 0) {

                for ch in item["children"] {

                    local cPath := ch.Has("path") ? ch["path"] : ""

                    if (cPath = "" || !FileExist(cPath))

                        continue

                    local ck := StrLower(cPath)

                    local cSig := this.GetFileChangeSig(cPath)

                    if (this.FileModTimes.Has(ck)) {

                        if (cSig != "" && cSig != this.FileModTimes[ck]) {

                            this.FileModTimes[ck] := cSig

                            local soloChildHwnd := 0
                            if (this.IsScriptRunning(cPath, &soloChildHwnd) && soloChildHwnd && soloChildHwnd != mHwnd) {
                                reloadTargets[soloChildHwnd] := ch["name"]
                                changedNames.Push(ch["name"])
                            } else if (mHwnd) {
                                reloadTargets[mHwnd] := mName
                                changedNames.Push(ch["name"])
                            }

                        }

                    } else if (cSig != "") {

                        this.FileModTimes[ck] := cSig

                    }




                }



                ; Also watch this Master's Scripts subfolder for brand-new .ahk files dropped/created inside it!

                if (mPath != "") {

                    SplitPath(mPath, , &mDir, , &mNoExt)

                    local candDirs := [mDir "\" mNoExt " Scripts"]

                    if (StrCompare(mNoExt, "Master", false) == 0)

                        candDirs.Push(mDir "\All Main Master Scripts")

                    for cDir in candDirs {

                        if (!DirExist(cDir))

                            continue

                        local dk := StrLower(cDir)

                        local isFirstScan := !this.KnownFolderScripts.Has(dk)

                        if (isFirstScan)

                            this.KnownFolderScripts[dk] := Map()

                        local knownMap := this.KnownFolderScripts[dk]

                        local newIncludes := []

                        loop files, cDir "\*.ahk" {

                            local fk := StrLower(A_LoopFileFullPath)

                            if (StrCompare(A_LoopFileFullPath, A_ScriptFullPath, false) == 0 || RegExMatch(A_LoopFileName, "i)^AHK_Manager.*\.ahk$"))

                                continue

                            if (!knownMap.Has(fk)) {

                                knownMap[fk] := true

                                if (!isFirstScan) {

                                    local alreadyInc := false

                                    for ch in item["children"] {

                                        if (StrCompare(ch["path"], A_LoopFileFullPath, false) == 0 || StrCompare(ch["name"], A_LoopFileName, false) == 0) {

                                            alreadyInc := true

                                            break

                                        }

                                    }

                                    if (!alreadyInc) {

                                        local relSub := SubStr(cDir, StrLen(mDir) + 2)

                                        newIncludes.Push('#Include "' relSub "\" A_LoopFileName '"')

                                        changedNames.Push(A_LoopFileName " (added)")

                                        addedAny := true

                                    }

                                }

                            }

                        }

                        if (newIncludes.Length > 0 && mHwnd) {

                            try {

                                this.InsertIncludesIntoMaster(mPath, newIncludes)
                                this.PreseedScriptModTimes(mPath)
                                this.SuppressAutoReloadUntil := A_TickCount + 6500
                                reloadTargets[mHwnd] := mName

                            }

                        }

                    }

                }

            }

        }



        if (reloadTargets.Count > 0) {

            this.LastAutoReloadTick := A_TickCount

            local masterReloadPaths := []

            for rHwnd, rName in reloadTargets {

                local isMasterTarget := false

                local targetPath := ""

                for itCheck in this.AllScripts {

                    if (itCheck.Has("id") && itCheck["id"] == rHwnd && itCheck.Has("isMaster") && itCheck["isMaster"]) {

                        isMasterTarget := true

                        targetPath := itCheck["path"]

                        break

                    }

                }

                if (isMasterTarget && targetPath != "") {

                    masterReloadPaths.Push(targetPath)

                } else if WinExist("ahk_id " rHwnd) {

                    try PostMessage(0x111, 65400, 0,, "ahk_id " rHwnd) ; ID_FILE_RELOAD

                }

            }

            local msgLabel := (changedNames.Length > 0) ? changedNames[1] : "script"

            if (masterReloadPaths.Length > 0) {

                this.SafeRestartMasters(masterReloadPaths, "Auto-updated && reloaded (" msgLabel ")", "success")

            } else {

                this.ShowStatus("Auto-reloaded (" msgLabel ")", 3000, "success")

                SetTimer(() => this.RefreshScripts(), -650)

            }

            this.RestoreSystemCursor()

        } else if (iniChangedOnly) {

            ; Settings changed from an open script GUI -> refresh Manager metadata silently without interrupting the GUI!

            this.LastAutoReloadTick := A_TickCount

            SetTimer(() => this.RefreshScripts(), -350)

        }



        DetectHiddenWindows(prevDHW)

    }

    ToggleColumn(colKey) {
        if (colKey = "Version")
            this.ShowColVersion := !this.ShowColVersion
        else if (colKey = "Status")
            this.ShowColStatus := !this.ShowColStatus
        else if (colKey = "Type")
            this.ShowColType := !this.ShowColType
        else if (colKey = "DateModified")
            this.ShowColDateMod := !this.ShowColDateMod
        else if (colKey = "Size")
            this.ShowColSize := !this.ShowColSize
        else if (colKey = "SortName")
            this.ShowColSortName := !this.ShowColSortName
        else if (colKey = "RAM")
            this.ShowColRam := !this.ShowColRam
        local needReRender := false
        if ((this.SortMode = "DateModified" && !this.ShowColDateMod) || (this.SortMode = "Size" && !this.ShowColSize) || (this.SortMode = "Name" && !this.ShowColSortName) || (this.SortMode = "RAM" && !this.ShowColRam)) {
            this.SortMode := ""
            this.SortAsc := true
            needReRender := true
        }
        if (this.TypeFilter != "All" && !this.ShowColType) {
            this.TypeFilter := "All"
            needReRender := true
        }
        if (needReRender) {
            this.UpdateColumnSortHeaders()
            this.RenderDisplayList()
        }
        this.SaveSettings()
        this.AdjustColumns()
        try DllCall("RedrawWindow", "Ptr", this.ScriptList.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0185)
    }

    AdjustColumns() {
        local hwnd := this.ScriptList.Hwnd
        this.ScriptList.Opt("-Redraw")

        local rect := Buffer(16, 0)
        DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rect)
        local clientW := NumGet(rect, 8, "Int")
        if (clientW <= 0) {
            this.ScriptList.Opt("+Redraw")
            return
        }

        local col2W := this.ShowColVersion ? 80 : 0
        local col3W := this.ShowColStatus ? 86 : 0
        local col4W := this.ShowColType ? ((this.TypeFilter != "All") ? 96 : 74) : 0
        local col5W := this.ShowColDateMod ? ((this.SortMode = "DateModified") ? 158 : 148) : 0
        local col6W := this.ShowColSize ? ((this.SortMode = "Size") ? 86 : 78) : 0
        local col7W := this.ShowColSortName ? ((this.SortMode = "Name") ? 96 : 84) : 0
        local col8W := this.ShowColRam ? ((this.SortMode = "RAM") ? 186 : 172) : 0
        local fitW := clientW - col2W - col3W - col4W - col5W - col6W - col7W - col8W
        if (fitW < 120)
            fitW := 120

        ; Measure widest script text in column 0 so horizontal scroll appears ONLY when window is too narrow
        local maxTextW := 0
        local rowCount := this.ScriptList.GetCount()
        loop rowCount {
            local txt := this.ScriptList.GetText(A_Index, 1)
            local w := SendMessage(0x1057, 0, StrPtr(txt), hwnd) ; LVM_GETSTRINGWIDTHW
            if (w > maxTextW)
                maxTextW := w
        }
        local col0W := (fitW < 200 && (maxTextW + 22) > fitW) ? (maxTextW + 22) : fitW

        ; Stretch the rightmost visible column (RAM by default) flush to clientW so no stray vertical line appears at the right edge!
        local widths := [col0W, col2W, col3W, col4W, col5W, col6W, col7W, col8W]
        local lastVis := 1
        loop 8 {
            if (widths[A_Index] > 0)
                lastVis := A_Index
        }
        local sumBeforeLast := 0
        loop 8 {
            if (A_Index != lastVis)
                sumBeforeLast += widths[A_Index]
        }
        if (clientW > sumBeforeLast)
            widths[lastVis] := Max(widths[lastVis], clientW - sumBeforeLast)

        loop 8
            SendMessage(0x101E, A_Index - 1, widths[A_Index], hwnd)

        local totalW := sumBeforeLast + widths[lastVis]
        if (totalW <= clientW)
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 0, "Int", 0)

        this.ScriptList.Opt("+Redraw")
    }

    FixHorizontalScrollAfterTrack() {
        if (!this.ScriptList || !WinExist("ahk_id " this.ScriptList.Hwnd))
            return
        local hwnd := this.ScriptList.Hwnd
        local rect := Buffer(16, 0)
        DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rect)
        local clientW := NumGet(rect, 8, "Int")
        if (clientW <= 0)
            return
        local lastVis := 0
        local sumAll := 0
        local colW := []
        loop 8 {
            local w := SendMessage(0x101D, A_Index - 1, 0, hwnd) ; LVM_GETCOLUMNWIDTH
            colW.Push(w)
            sumAll += w
            if (w > 0)
                lastVis := A_Index - 1
        }
        local sumOthers := sumAll - colW[1]
        local availCol0 := clientW - sumOthers
        this.ScriptList.Opt("-Redraw")
        if (availCol0 >= 140 && sumAll > clientW) {
            SendMessage(0x101E, 0, availCol0, hwnd) ; LVM_SETCOLUMNWIDTH
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 0, "Int", 0)
        } else if (sumAll < clientW) {
            local sumBeforeLast := sumAll - colW[lastVis + 1]
            SendMessage(0x101E, lastVis, clientW - sumBeforeLast, hwnd)
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 0, "Int", 0)
        } else {
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 0, "Int", 0)
        }
        this.ScriptList.Opt("+Redraw")
    }



    UpdateButtonStates() {
        if (this.LockModeActive) {
            this.BtnReload.Enabled := false
            this.BtnSuspend.Enabled := false
            this.BtnKill.Enabled := false
            this.BtnEdit.Enabled := false
            this.BtnInfo.Enabled := false
            this.BtnOpenGui.Enabled := false
            return
        }

        local hasSel := (this.ScriptList.GetNext(0) > 0)

        this.BtnReload.Enabled := hasSel

        this.BtnSuspend.Enabled := hasSel

        this.BtnKill.Enabled := hasSel

        this.BtnEdit.Enabled := hasSel

        this.BtnInfo.Enabled := hasSel

        this.BtnOpenGui.Enabled := hasSel

    }



    ToggleButtons(enabled) {
        local eff := this.LockModeActive ? false : enabled

        this.BtnReloadAll.Enabled := eff

        this.BtnSuspendAll.Enabled := eff

        this.BtnKillAll.Enabled := eff

        this.BtnReload.Enabled := eff

        this.BtnSuspend.Enabled := eff

        this.BtnKill.Enabled := eff

        this.BtnEdit.Enabled := eff

        this.BtnInfo.Enabled := eff

        this.BtnOpenGui.Enabled := eff

        this.BtnGuiReload.Enabled := eff

        this.BtnGuiEdit.Enabled := eff

        if (IsObject(this.BtnQuit))
            this.BtnQuit.Enabled := !this.LockModeActive

    }



    ShowStatus(msg, duration := 3000, type := "") {
        if (type = "success" || type = "suspend" || type = "warning") {
            this.RestoreSystemCursor()
            SetTimer(() => this.RestoreSystemCursor(), -400)
        }

        if (type = "success") {

            this.StatusLabel.Opt("c00dd77")

            this.StatusBg.Opt("Background1a3320")

        } else if (type = "warning") {

            this.StatusLabel.Opt("cffaa44")

            this.StatusBg.Opt("Background3d2a10")

        } else if (type = "kill") {

            this.StatusLabel.Opt("cff4444")

            this.StatusBg.Opt("Background440000")

        } else if (type = "suspend") {

            this.StatusLabel.Opt("cffcc00")

            this.StatusBg.Opt("Background443300")

        } else {

            this.StatusLabel.Opt("c888888")

            this.StatusBg.Opt("Background1f1f1f")

        }

        this.StatusLabel.Value := msg

        

        SetTimer(this.ClearStatusFn, 0)

        SetTimer(this.ClearStatusFn, -duration)

    }



    ClearStatus() {
        if (this.LockModeActive) {
            this.StatusLabel.Value := "LOCK MODE ACTIVE — Enter password to unlock"
            this.StatusLabel.Opt("cFF6B6B")
            this.StatusBg.Opt("Background3D1218")
            return
        }

        this.StatusLabel.Value := "Ready"

        this.StatusLabel.Opt("c888888")

        this.StatusBg.Opt("Background1f1f1f")

    }



    GetTopOrderIndex(scriptName) {
        for idx, ordName in this.TopScriptOrder {
            if (StrCompare(ordName, scriptName, false) == 0)
                return idx
        }
        return 999999
    }

    SortList(dataList) {

        if (dataList.Length <= 1)

            return dataList

            

        loop dataList.Length - 1 {

            local i := A_Index

            loop dataList.Length - i {

                local j := A_Index

                

                local ordA := this.GetTopOrderIndex(dataList[j]["name"])
                local ordB := this.GetTopOrderIndex(dataList[j+1]["name"])
                local shouldSwap := (ordA != ordB) ? (ordA > ordB) : (DllCall("shlwapi\StrCmpLogicalW", "WStr", dataList[j]["name"], "WStr", dataList[j+1]["name"], "Int") > 0)
                if (shouldSwap) {

                    local swapItem := dataList[j]

                    dataList[j] := dataList[j+1]

                    dataList[j+1] := swapItem

                }

            }

        }

        return dataList

    }



    OnGuiSize(GuiObj, MinMax, Width, Height) {

        if (MinMax = -1)

            return



        ; When restored from minimized state, keep sub-windows open if they were open

        if (MinMax = 0) {

            this.UpdateAllGlass()

            if (this.IsSettingsOpen && this.SettingsGui)

                this.SettingsGui.Show("NA")

            if (this.IsHelpOpen && this.HelpGui)

                this.HelpGui.Show("NA")

            if (this.IsEditorOpen && this.ScriptEditorGui)

                this.ScriptEditorGui.Show("NA")

            if (this.IsMasterAddOpen && this.MasterAddGui)

                this.MasterAddGui.Show("NA")

            if (this.IsScriptInfoOpen && this.ScriptInfoGui)

                this.ScriptInfoGui.Show("NA")

        }



        if (Width < 400 || Height < 450)

            return

            

        static lastW := 0, lastH := 0

        if (Width = lastW && Height = lastH)

            return

        lastW := Width

        lastH := Height



        DllCall("SendMessage", "Ptr", GuiObj.Hwnd, "UInt", 0xB, "Ptr", 0, "Ptr", 0)

        

        local m := 10

        local cw := Width - (m * 2)

        

        this.HeaderBg.Move(0, 0, Width, 48)

        

        this.RefreshIcon.Move(Width - 45, 9, 32, 30)

        this.BtnSettings.Move(Width - 81, 9, 32, 30)

        this.ShortcutsBtn.Move(Width - 117, 9, 32, 30)

        this.BtnQuickActions.Move(Width - 153, 9, 32, 30)

        local searchW := Min(186, Max(80, Width - 320))

        local searchX := Width - 161 - searchW

        this.SearchContainer.Move(searchX, 9, searchW, 30)

        if (IsObject(this.SearchInnerBg))
            this.SearchInnerBg.Move(searchX + 1, 10, Max(20, searchW - 2), 28)

        if (IsObject(this.SearchIcon))
            this.SearchIcon.Move(searchX + 10, 12, 20, 24)

        this.SearchBox.Move(searchX + 28, 14, Max(20, searchW - 40), 20)

        this.SearchPillW := searchW
        this.ApplySearchPillCorners(searchW, 30)

        this.CenterSearchBoxText()

        

        local lvTop := 55
        if (this.DupWarnVisible && IsObject(this.DupWarnBar)) {
            this.DupWarnBar.Move(m, lvTop - 3, cw, 24)
            lvTop += 25
        }

        local bottomH := 205
        local lvH := Height - lvTop - bottomH
        if (lvH < 60)
            lvH := 60

        this.ScriptList.Move(m, lvTop, cw, lvH)
        this.AdjustColumns()

        local y := lvTop + lvH + 5

        this.StatusBg.Move(m, y, cw, 24)
        this.ApplyRoundRgn(this.StatusBg.Hwnd, Round(cw * A_ScreenDPI / 96.0), Round(24 * A_ScreenDPI / 96.0), Round(14 * A_ScreenDPI / 96.0))

        this.StatusLabel.Move(m, y, cw, 24)

        

        y += 29

        this.GroupAll.Move(m, y, cw, 52)

        local bw := (cw - 30) // 3

        this.BtnReloadAll.Move(m + m, y + 19, bw, 26)

        this.BtnSuspendAll.Move(m + m + bw + 5, y + 19, bw, 26)

        this.BtnKillAll.Move(m + m + bw * 2 + 10, y + 19, bw, 26)

        

        y += 57

        this.GroupSingle.Move(m, y, cw, 52)

        bw := (cw - 45) // 6

        this.BtnReload.Move(m + m, y + 19, bw, 26)

        this.BtnSuspend.Move(m + m + (bw + 5), y + 19, bw, 26)

        this.BtnEdit.Move(m + m + (bw + 5) * 2, y + 19, bw, 26)

        this.BtnInfo.Move(m + m + (bw + 5) * 3, y + 19, bw, 26)

        this.BtnOpenGui.Move(m + m + (bw + 5) * 4, y + 19, bw, 26)

        this.BtnKill.Move(m + m + (bw + 5) * 5, y + 19, bw, 26)

        

        y += 57

        this.GroupUtils.Move(m, y, cw, 48)

        local bw3 := (cw - 30) // 3

        this.BtnGuiReload.Move(m + m, y + 17, bw3, 24)

        this.BtnGuiEdit.Move(m + m + bw3 + 5, y + 17, bw3, 24)

        this.BtnQuit.Move(m + m + bw3 * 2 + 10, y + 17, bw3, 24)



        DllCall("SendMessage", "Ptr", GuiObj.Hwnd, "UInt", 0xB, "Ptr", 1, "Ptr", 0)

        DllCall("RedrawWindow", "Ptr", GuiObj.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0185)

    }

    

    RestoreSystemCursor() {
        try {
            ; SPI_SETCURSORS (0x0057) immediately restores all Windows system cursors if Cursor hider.ahk was interrupted mid-hide
            DllCall("user32\SystemParametersInfoW", "UInt", 0x0057, "UInt", 0, "Ptr", 0, "UInt", 0)
            loop 6 {
                if (DllCall("user32\ShowCursor", "Int", 1) >= 0)
                    break
            }
        }
            this.ApplyRoundedLists(this.MainGui)
    }

    GetOpenMonitorMode() {
        global g_mmpAhkDefaultMon
        mode := "cursor"
        try mode := StrLower(Trim(IniRead(this.SettingsFilePath, "General", "OpenMonitorMode", "cursor")))
        if (mode != "cursor" && mode != "screen1" && mode != "screen2")
            mode := "cursor"
        g_mmpAhkDefaultMon := (mode = "screen1") ? 1 : (mode = "screen2" ? 2 : 0)
        return mode
    }

    RefreshOpenMonitorTrayMenu() {
        if (!this.HasProp("OpenMonMenu") || !this.OpenMonMenu)
            return
        mode := this.GetOpenMonitorMode()
        try {
            this.OpenMonMenu.Uncheck("Mouse Cursor Monitor")
            this.OpenMonMenu.Uncheck("Screen 1 (Primary)")
            this.OpenMonMenu.Uncheck("Screen 2 (Secondary)")
            if (mode = "screen1")
                this.OpenMonMenu.Check("Screen 1 (Primary)")
            else if (mode = "screen2")
                this.OpenMonMenu.Check("Screen 2 (Secondary)")
            else
                this.OpenMonMenu.Check("Mouse Cursor Monitor")
        }
    }

    SetOpenMonitorMode(mode) {
        global g_mmpAhkDefaultMon
        g_mmpAhkDefaultMon := (mode = "screen1") ? 1 : (mode = "screen2" ? 2 : 0)
        try IniWrite(mode, this.SettingsFilePath, "General", "OpenMonitorMode")
        this.RefreshOpenMonitorTrayMenu()
        try {
            if (this.MainGui && DllCall("user32\IsWindowVisible", "Ptr", this.MainGui.Hwnd))
                this.ShowMainGuiOnTargetMonitor(1120, 580)
        }
    }

    ShowMainGuiOnTargetMonitor(w := 1120, h := 580) {
        mode := this.GetOpenMonitorMode()
        monCount := MonitorGetCount()
        primaryIdx := MonitorGetPrimary()
        targetIdx := primaryIdx

        if (mode = "screen2") {
            loop monCount {
                if (A_Index != primaryIdx) {
                    targetIdx := A_Index
                    break
                }
            }
        } else if (mode = "cursor") {
            pt := Buffer(8, 0)
            if (DllCall("user32\GetCursorPos", "Ptr", pt)) {
                mx := NumGet(pt, 0, "Int")
                my := NumGet(pt, 4, "Int")
                loop monCount {
                    MonitorGet(A_Index, &l, &t, &r, &b)
                    if (mx >= l && mx < r && my >= t && my < b) {
                        targetIdx := A_Index
                        break
                    }
                }
            }
        }

        try {
            MonitorGetWorkArea(targetIdx, &mL, &mT, &mR, &mB)
            dpi := DllCall("user32\GetDpiForWindow", "Ptr", this.MainGui.Hwnd, "UInt")
            scale := (dpi > 0) ? (dpi / 96.0) : (A_ScreenDPI / 96.0)
            physW := Round(w * scale)
            physH := Round(h * scale)
            gx := mL + ((mR - mL) - physW) // 2
            gy := mT + ((mB - mT) - physH) // 2
            this.MainGui.Show("x" gx " y" gy " w" w " h" h)
            return
        }
        this.MainGui.Show("w" w " h" h " Center")
    }

    ; ==============================================================================
    ; LOCK MODE ENGINE (Custom Password + Read-Only Lockdown + Anti-Close/End-Task)
    ; ==============================================================================

    GuardLockMode(silent := false) {
        if (!this.LockModeActive)
            return false
        if (!silent)
            this.ShowStatus("Lock Mode is active — Enter password to unlock", 2500, "kill")
        return true
    }

    RequestExit() {
        if (this.GuardLockMode())
            return
        ExitApp()
    }

    RequestReloadManager() {
        if (this.GuardLockMode())
            return
        Reload()
    }

    OnAppExit(ExitReason, ExitCode) {
        if (this.LockModeActive && ExitReason != "Logoff" && ExitReason != "Shutdown") {
            try this.ShowStatus("Lock Mode is active — Enter password to exit", 2500, "kill")
            return 1 ; Block exit
        }
        return 0
    }

    OnWmClose(wParam, lParam, msg, hwnd) {
        if (hwnd == A_ScriptHwnd) {
            try MMP_UnhookAllWinEvents()
            return
        }
        if (this.LockModeActive && IsObject(this.MainGui) && hwnd == this.MainGui.Hwnd) {
            this.MainGui.Minimize()
            return 0
        }
    }

    OnWmSysCommand(wParam, lParam, msg, hwnd) {
        if (this.LockModeActive && IsObject(this.MainGui) && hwnd == this.MainGui.Hwnd && ((wParam & 0xFFF0) == 0xF060)) {
            this.MainGui.Minimize()
            return 0
        }
    }






    ApplyTaskMgrLock(enable) {
        try {
            if (enable) {
                RegWrite(1, "REG_DWORD", "HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\System", "DisableTaskMgr")
                RegWrite(1, "REG_DWORD", "HKCU\Software\AHKManagerPro", "LockActive")
                this.BlockLockBypassTools()
            } else {
                try RegDelete("HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\System", "DisableTaskMgr")
                try RegWrite(0, "REG_DWORD", "HKCU\Software\AHKManagerPro", "LockActive")
            }
        }
    }

    BlockLockBypassTools() {
        ; 1) Always terminate Task Manager & Process Explorers
        for blkProc in ["Taskmgr.exe", "ProcessHacker.exe", "SystemInformer.exe", "procexp.exe", "procexp64.exe"] {
            if (ProcessExist(blkProc))
                try ProcessClose(blkProc)
        }
        ; 2) Close VISIBLE interactive bypass tools (CMD, PowerShell, Terminal, Regedit, MSConfig, Services MMC)
        ;    without killing hidden background commands (like icacls or ipconfig)!
        static interactiveTools := Map(
            "windowsterminal.exe", 1, "cmd.exe", 1, "powershell.exe", 1, "pwsh.exe", 1,
            "regedit.exe", 1, "msconfig.exe", 1, "mmc.exe", 1
        )
        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(false)
        try {
            for hwnd in WinGetList() {
                local exe := ""
                try exe := StrLower(WinGetProcessName("ahk_id " hwnd))
                if (exe != "" && interactiveTools.Has(exe)) {
                    try PostMessage(0x0010, 0, 0, , "ahk_id " hwnd) ; WM_CLOSE
                    try {
                        local pid := WinGetPID("ahk_id " hwnd)
                        if (pid && (exe = "regedit.exe" || exe = "msconfig.exe" || exe = "mmc.exe" || exe = "windowsterminal.exe"))
                            ProcessClose(pid)
                    }
                }
            }
        } finally {
            DetectHiddenWindows(prevDHW)
        }
    }











    ShowGui() {
        this.RestoreSystemCursor()

        this.ShowMainGuiOnTargetMonitor(1120, 580)
        try this.ScriptList.Focus()
        this.SetSearchFocusState(false)

        this.RefreshScripts()

        if (this.IsSettingsOpen && this.SettingsGui) {

            this.SettingsGui.Show()

            this.UpdateAllGlass()

            try WinActivate("ahk_id " this.SettingsGui.Hwnd)

        } else if (this.IsHelpOpen && this.HelpGui) {

            this.HelpGui.Show()

            this.UpdateAllGlass()

            try WinActivate("ahk_id " this.HelpGui.Hwnd)

        } else if (this.IsEditorOpen && this.ScriptEditorGui) {

            this.ScriptEditorGui.Show()

            this.ApplySolidDarkTheme(this.ScriptEditorGui)

            try WinActivate("ahk_id " this.ScriptEditorGui.Hwnd)

        } else if (this.IsMasterAddOpen && this.MasterAddGui) {

            this.MasterAddGui.Show()

            this.ApplySolidDarkTheme(this.MasterAddGui)

            try WinActivate("ahk_id " this.MasterAddGui.Hwnd)

        } else {

            this.UpdateAllGlass()

            try WinActivate("ahk_id " this.MainGui.Hwnd)

        }

    }

    

    OnMmpTrayOpenRequest(wParam, lParam, msg, hwnd) {
        ; Runs with FULL Admin privileges (bypasses Explorer UIPI!) to wake Admin/Minimized-to-Tray apps (Anki, TickTick, AHK scripts)
        SetTimer(() => this._ExecMmpTrayOpenRequest(), -1)
        return 1
    }

    _ExecMmpTrayOpenRequest() {
        local reqPath := EnvGet("LOCALAPPDATA") "\MultiMonitorPro\tray_open_req.ini"
        if (!FileExist(reqPath))
            return
        local pid := 0, exe := "", exePath := "", hWnd := 0, guiHwnd := 0, trayOwner := 0, trayUid := 0, trayCbMsg := 0
        try {
            pid := Integer(IniRead(reqPath, "Req", "Pid", "0"))
            exe := StrLower(Trim(IniRead(reqPath, "Req", "Exe", "")))
            exePath := Trim(IniRead(reqPath, "Req", "ExePath", ""))
            hWnd := Integer(IniRead(reqPath, "Req", "Hwnd", "0"))
            guiHwnd := Integer(IniRead(reqPath, "Req", "GuiHwnd", "0"))
            trayOwner := Integer(IniRead(reqPath, "Req", "TrayOwner", "0"))
            trayUid := Integer(IniRead(reqPath, "Req", "TrayUid", "0"))
            trayCbMsg := Integer(IniRead(reqPath, "Req", "TrayCbMsg", "0"))
        }
        try FileDelete(reqPath)
        DllCall("user32\AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)

        local prevDHW := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        try {
            ; Case A: AHK script
            if (InStr(exe, "autohotkey")) {
                if (guiHwnd && DllCall("user32\IsWindow", "Ptr", guiHwnd)) {
                    DllCall("user32\ShowWindow", "Ptr", guiHwnd, "Int", 9) ; SW_RESTORE
                    try WinActivate("ahk_id " guiHwnd)
                    return
                }
                local targetH := (trayOwner && DllCall("user32\IsWindow", "Ptr", trayOwner)) ? trayOwner : hWnd
                local cbM := (trayCbMsg != 0) ? trayCbMsg : 0x0404
                local uId := (trayCbMsg != 0) ? trayUid : 1028
                if (targetH && DllCall("user32\IsWindow", "Ptr", targetH)) {
                    PostMessage(cbM, uId, 0x0201,, "ahk_id " targetH) ; WM_LBUTTONDOWN
                    PostMessage(cbM, uId, 0x0202,, "ahk_id " targetH) ; WM_LBUTTONUP
                }
                return
            }

            ; Case B: Non-AHK apps (Anki, TickTick, Notion, Discord, etc.) — search ALL windows (including hidden!)
            local visBest := 0, qtTray := 0, hidBest := 0, hidScore := -1
            if (exe != "") {
                for cand in WinGetList("ahk_exe " exe) {
                    local cls := "", ttl := "", st := 0, ex := 0
                    try cls := WinGetClass("ahk_id " cand)
                    try ttl := WinGetTitle("ahk_id " cand)
                    try st := WinGetStyle("ahk_id " cand)
                    try ex := WinGetExStyle("ahk_id " cand)
                    if (!qtTray && cls = "QTrayIconMessageWindowClass") {
                        qtTray := cand
                        continue
                    }
                    local isVis := DllCall("user32\IsWindowVisible", "Ptr", cand, "Int")
                    local isMin := DllCall("user32\IsIconic", "Ptr", cand, "Int")
                    if ((isVis || isMin) && !(ex & 0x80) && ttl != "") {
                        if (!visBest)
                            visBest := cand
                        continue
                    }
                    if (ttl != "" && ((st & 0x00C00000) || InStr(cls, "Qt") || InStr(cls, "Chrome_WidgetWin"))) {
                        local sc := 0
                        if (st & 0x00C00000) ; WS_CAPTION
                            sc += 50
                        if (st & 0x00080000) ; WS_SYSMENU
                            sc += 30
                        if (!(ex & 0x80))    ; !WS_EX_TOOLWINDOW
                            sc += 20
                        if (InStr(ttl, " - "))
                            sc += 40
                        local wx := 0, wy := 0, ww := 0, wh := 0
                        try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " cand)
                        if (ww >= 240 && wh >= 160)
                            sc += 40
                        if (sc > hidScore) {
                            hidScore := sc
                            hidBest := cand
                        }
                    }
                }
            }

            if (visBest && DllCall("user32\IsWindow", "Ptr", visBest)) {
                if (DllCall("user32\IsIconic", "Ptr", visBest, "Int"))
                    DllCall("user32\ShowWindow", "Ptr", visBest, "Int", 9)
                try WinActivate("ahk_id " visBest)
                return
            }
            if (trayOwner && DllCall("user32\IsWindow", "Ptr", trayOwner) && trayCbMsg != 0) {
                PostMessage(trayCbMsg, trayUid, 0x0201,, "ahk_id " trayOwner)
                PostMessage(trayCbMsg, trayUid, 0x0202,, "ahk_id " trayOwner)
                return
            }
            if (qtTray && DllCall("user32\IsWindow", "Ptr", qtTray)) {
                ; Qt5/Qt6 QSystemTrayIcon native click (WM_APP + 101 = 0x8065) with Admin privileges -> restores exact Anki profile!
                PostMessage(0x8065, 0, 0x0202,, "ahk_id " qtTray)
                if (hidBest && DllCall("user32\IsWindow", "Ptr", hidBest)) {
                    Sleep(60)
                    if (!DllCall("user32\IsWindowVisible", "Ptr", hidBest, "Int")) {
                        DllCall("user32\ShowWindow", "Ptr", hidBest, "Int", 5) ; SW_SHOW
                        DllCall("user32\ShowWindow", "Ptr", hidBest, "Int", 9) ; SW_RESTORE
                    }
                    try WinActivate("ahk_id " hidBest)
                }
                return
            }
            if (hidBest && DllCall("user32\IsWindow", "Ptr", hidBest)) {
                DllCall("user32\ShowWindow", "Ptr", hidBest, "Int", 5) ; SW_SHOW
                DllCall("user32\ShowWindow", "Ptr", hidBest, "Int", 9) ; SW_RESTORE
                try WinActivate("ahk_id " hidBest)
                return
            }
            if (exePath != "" && exe != "anki.exe") {
                try Run('"' exePath '"')
            }
        } finally {
            DetectHiddenWindows(prevDHW)
        }
    }

    OnTrayClick(wParam, lParam, *) {

        if (lParam = 0x201)

            this.ShowGui()

    }

}

class AHK_RoundedCard {
    __New(outer, inner, lbl, owner) {
        this.outer := outer
        this.inner := inner
        this.lbl := lbl
        this.owner := owner
    }

    ApplyCorners(w, h) {
        local scale := A_ScreenDPI / 96.0
        local pw := Round(w * scale)
        local ph := Round(h * scale)
        local dOut := Round(18 * scale)
        local dIn  := Round(16 * scale)
        this.owner.ApplyRoundRgn(this.outer.Hwnd, pw, ph, dOut)
        this.owner.ApplyRoundRgn(this.inner.Hwnd, Max(4, pw - 2), Max(4, ph - 2), dIn)
    }

    Move(x, y, w, h) {
        this.outer.Move(x, y, w, h)
        this.inner.Move(x + 1, y + 1, Max(4, w - 2), Max(4, h - 2))
        this.lbl.Move(x + 12, y + 3, Max(40, w - 24), 15)
        this.ApplyCorners(w, h)
    }

    Visible {
        get => this.outer.Visible
        set {
            this.outer.Visible := value
            this.inner.Visible := value
            this.lbl.Visible := value
        }
    }
}


; ==============================================================================
; MULTIMONITOR PRO 0ms ADMIN RULE ENFORCER (ZERO FLASH ON SCREEN 1!)
; Reads %LOCALAPPDATA%\MultiMonitorPro\app_rules_v1.ini + OpenMonitorMode
; Uses native Admin SetWinEventHook (EVENT_OBJECT_SHOW + EVENT_SYSTEM_FOREGROUND)
; so EVERY locked app & EVERY AHK script opens directly on Screen 2 with 0ms flash!
; ==============================================================================
global g_mmpAhkDefaultMon := 0
global g_mmpRulesCache := Map()
global g_mmpLaunchStatesCache := Map()
global g_mmpAutoSeen := Map()
try {
    for _initHw in WinGetList()
        g_mmpAutoSeen[_initHw] := 1
}
global g_mmpLaunchApplied := Map()
global g_mmpShowCb := CallbackCreate(MMP_AdminWinEventCb, "Fast", 7)
global g_mmpCreateHook := 0, g_mmpShowHook := 0, g_mmpMinEndHook := 0, g_mmpFgHook := 0
global g_mmpLocHook := 0, g_mmpUncloakHook := 0, g_mmpNameHook := 0
global g_mmpJumpListHwnd := 0
global g_mmpJlLockUntil := 0, g_mmpJlTargetX := 0, g_mmpJlTargetY := 0
global g_mmpJlMonL := 0, g_mmpJlMonT := 0, g_mmpJlMonR := 0, g_mmpJlMonB := 0
global g_mmpJlInSelf := false
MMP_StartAdminHooks() {
    global g_mmpShowCb, g_mmpCreateHook, g_mmpShowHook, g_mmpMinEndHook, g_mmpFgHook
    global g_mmpLocHook, g_mmpUncloakHook, g_mmpNameHook
    if (g_mmpShowHook)
        return
    g_mmpCreateHook  := DllCall("user32\SetWinEventHook", "UInt", 0x8000, "UInt", 0x8000, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    g_mmpShowHook    := DllCall("user32\SetWinEventHook", "UInt", 0x8002, "UInt", 0x8002, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    g_mmpMinEndHook  := DllCall("user32\SetWinEventHook", "UInt", 0x0017, "UInt", 0x0017, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    g_mmpFgHook      := DllCall("user32\SetWinEventHook", "UInt", 0x0003, "UInt", 0x0003, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    g_mmpLocHook     := DllCall("user32\SetWinEventHook", "UInt", 0x800B, "UInt", 0x800B, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    g_mmpUncloakHook := DllCall("user32\SetWinEventHook", "UInt", 0x8018, "UInt", 0x8018, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    g_mmpNameHook    := DllCall("user32\SetWinEventHook", "UInt", 0x800C, "UInt", 0x800C, "Ptr", 0, "Ptr", g_mmpShowCb, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    SetTimer(MMP_AdminEnforceRules, 220)
}
MMP_UnhookAllWinEvents(*) {
    global g_mmpCreateHook, g_mmpShowHook, g_mmpMinEndHook, g_mmpFgHook, g_mmpLocHook, g_mmpUncloakHook, g_mmpNameHook
    try SetTimer(MMP_StartAdminHooks, 0)
    try SetTimer(MMP_AdminEnforceRules, 0)
    for h in [g_mmpCreateHook, g_mmpShowHook, g_mmpMinEndHook, g_mmpFgHook, g_mmpLocHook, g_mmpUncloakHook, g_mmpNameHook] {
        if (h)
            try DllCall("user32\UnhookWinEvent", "Ptr", h)
    }
    g_mmpCreateHook := g_mmpShowHook := g_mmpMinEndHook := g_mmpFgHook := g_mmpLocHook := g_mmpUncloakHook := g_mmpNameHook := 0
}
OnExit(MMP_UnhookAllWinEvents)
; Defer hook installation by 350ms so AHK Manager GUI finishes booting at 100% full speed!
SetTimer(MMP_StartAdminHooks, -350)

MMP_AdminLoadRules(&rulesMap) {
    static lastMod := "", lastChkTick := 0
    if ((A_TickCount - lastChkTick) < 800 && rulesMap.Count > 0)
        return
    lastChkTick := A_TickCount
    iniPath := EnvGet("LOCALAPPDATA") "\MultiMonitorPro\app_rules_v1.ini"
    if (!FileExist(iniPath))
        return
    modTime := ""
    try modTime := FileGetTime(iniPath, "M")
    if (modTime = lastMod && rulesMap.Count > 0)
        return
    lastMod := modTime
    rulesMap := Map()
    try {
        txt := FileRead(iniPath, "UTF-8")
        Loop Parse, txt, "`n", "`r" {
            ln := Trim(A_LoopField)
            if (ln = "" || !InStr(ln, "="))
                continue
            eq := InStr(ln, "=")
            k := StrLower(Trim(SubStr(ln, 1, eq - 1)))
            v := Integer(Trim(SubStr(ln, eq + 1)))
            if (k != "" && (v = 1 || v = 2 || v = 3))
                rulesMap[k] := v
        }
    }
}

MMP_AdminLoadLaunchStates(&stateMap) {
    static lastMod := "", lastChkTick := 0
    if ((A_TickCount - lastChkTick) < 800 && stateMap.Count > 0)
        return
    lastChkTick := A_TickCount
    iniPath := EnvGet("LOCALAPPDATA") "\MultiMonitorPro\app_launch_states_v1.ini"
    if (!FileExist(iniPath))
        return
    modTime := ""
    try modTime := FileGetTime(iniPath, "M")
    if (modTime = lastMod && stateMap.Count > 0)
        return
    lastMod := modTime
    stateMap := Map()
    try {
        txt := FileRead(iniPath, "UTF-8")
        Loop Parse, txt, "`n", "`r" {
            ln := Trim(A_LoopField)
            if (ln = "" || !InStr(ln, "="))
                continue
            eq := InStr(ln, "=")
            k := StrLower(Trim(SubStr(ln, 1, eq - 1)))
            v := Integer(Trim(SubStr(ln, eq + 1)))
            if (k != "" && (v = 1 || v = 2))
                stateMap[k] := v
        }
    }
}

MMP_AdminGetMouseMonNum() {
    monCount := MonitorGetCount()
    if (monCount < 2)
        return 1
    pt := Buffer(8, 0)
    mx := 0, my := 0
    if (DllCall("user32\GetCursorPos", "Ptr", pt)) {
        mx := NumGet(pt, 0, "Int")
        my := NumGet(pt, 4, "Int")
    }
    prim := MonitorGetPrimary()
    Loop monCount {
        MonitorGet(A_Index, &l, &t, &r, &b)
        if (mx >= l && mx < r && my >= t && my < b)
            return (A_Index = prim) ? 1 : 2
    }
    return 1
}

MMP_AdminPruneAutoSeen() {
    global g_mmpAutoSeen, g_mmpLaunchApplied
    toDel := []
    for h, _ in g_mmpAutoSeen {
        if (!DllCall("user32\IsWindow", "Ptr", h) || !DllCall("user32\IsWindowVisible", "Ptr", h) || DllCall("user32\IsIconic", "Ptr", h))
            toDel.Push(h)
    }
    for h in toDel {
        g_mmpAutoSeen.Delete(h)
        if (g_mmpLaunchApplied.Has(h))
            g_mmpLaunchApplied.Delete(h)
    }
}

MMP_AdminApplyLaunchStateOnce(hwnd) {
    global g_mmpLaunchStatesCache, g_mmpLaunchApplied
    if (g_mmpLaunchApplied.Has(hwnd))
        return
    MMP_AdminLoadLaunchStates(&g_mmpLaunchStatesCache)
    if (g_mmpLaunchStatesCache.Count = 0)
        return
    try {
        exe := StrLower(WinGetProcessName("ahk_id " hwnd))
        st := g_mmpLaunchStatesCache.Has(exe) ? g_mmpLaunchStatesCache[exe] : 0
        if (st = 0 && InStr(exe, "autohotkey")) {
            ahk := MMP_AdminGetAhkScriptForPid(WinGetPID("ahk_id " hwnd))
            if (ahk != "" && g_mmpLaunchStatesCache.Has(ahk))
                st := g_mmpLaunchStatesCache[ahk]
        }
        if (st = 1) {
            g_mmpLaunchApplied[hwnd] := true
            if (WinGetMinMax("ahk_id " hwnd) != 1)
                WinMaximize("ahk_id " hwnd)
        } else if (st = 2) {
            g_mmpLaunchApplied[hwnd] := true
            PostMessage(0x0112, 0xF020, 0, , "ahk_id " hwnd) ; WM_SYSCOMMAND SC_MINIMIZE (triggers Minimize-to-Tray!)
        }
    }
}

MMP_AdminGetAhkScriptForPid(pid) {
    prev := DetectHiddenWindows(true)
    found := ""
    try {
        for h in WinGetList("ahk_class AutoHotkey ahk_pid " pid) {
            ttl := StrLower(WinGetTitle("ahk_id " h))
            p := InStr(ttl, ".ahk")
            if (p) {
                part := SubStr(ttl, 1, p + 3)
                sl := InStr(part, "\", , -1)
                found := sl ? SubStr(part, sl + 1) : part
                break
            }
        }
    }
    DetectHiddenWindows(prev)
    return found
}

MMP_AdminResolveTargetMon(hwnd) {
    global g_mmpRulesCache, g_mmpAhkDefaultMon
    MMP_AdminLoadRules(&g_mmpRulesCache)
    local prevDHW_res := DetectHiddenWindows(true)
    try {
        exe := StrLower(WinGetProcessName("ahk_id " hwnd))
        if (exe = "")
            return 0
        ; For explorer.exe, ONLY apply monitor rules to real File Explorer windows (NEVER taskbar JumpLists / End Task menus / tray popups!)
        if (exe = "explorer.exe") {
            clsEx := ""
            try clsEx := WinGetClass("ahk_id " hwnd)
            if (clsEx != "CabinetWClass" && clsEx != "ExploreWClass")
                return 0
        }
        if (g_mmpRulesCache.Has(exe))
            return g_mmpRulesCache[exe]
        if (InStr(exe, "autohotkey")) {
            ; Never hijack/center AHK floating overlays, OSDs, or media popups (+ToolWindow / WS_EX_NOACTIVATE)!
            local exStAhk := 0
            try exStAhk := DllCall("user32\GetWindowLongPtrW", "Ptr", hwnd, "Int", -20, "Ptr")
            if (exStAhk & 0x08000080)
                return 0
            pid := WinGetPID("ahk_id " hwnd)
            ahk := MMP_AdminGetAhkScriptForPid(pid)
            ; Never move System_Hub_Pro taskbar pills/overlays!
            if (ahk = "system_hub_pro.ahk")
                return 0
            if (ahk != "" && g_mmpRulesCache.Has(ahk))
                return g_mmpRulesCache[ahk]
            ; Inherit Master script monitor rule (e.g. master.ahk / gaming master.ahk -> Screen 2) for all sub-scripts inside that Master!
            if (ahk != "" && IsSet(ManagerApp) && IsObject(ManagerApp) && ManagerApp.HasOwnProp("AllScripts")) {
                for mItem in ManagerApp.AllScripts {
                    if (!IsObject(mItem) || !mItem.Has("children") || !mItem.Has("path"))
                        continue
                    SplitPath(mItem["path"], &mFile)
                    mKey := StrLower(mFile)
                    if (!g_mmpRulesCache.Has(mKey))
                        continue
                    mRule := g_mmpRulesCache[mKey]
                    if (mRule != 1 && mRule != 2)
                        continue
                    for chItem in mItem["children"] {
                        if (IsObject(chItem) && chItem.Has("path")) {
                            SplitPath(chItem["path"], &chFile)
                            if (StrLower(chFile) = ahk)
                                return mRule
                        }
                    }
                }
            }
            ; Fallback for ALL other AHK script GUIs -> follow AHK Manager's OpenMonitorMode (Screen 1 / Screen 2)!
            if (g_mmpAhkDefaultMon = 1 || g_mmpAhkDefaultMon = 2) {
                cls := ""
                try cls := WinGetClass("ahk_id " hwnd)
                if (cls = "AutoHotkeyGUI")
                    return g_mmpAhkDefaultMon
            }
        }
        ; Parent-PID Master Inheritance (0.05ms NtQueryInformationProcess): any app/script launched by master.ahk / gaming master.ahk inherits its Screen 1/2 rule!
        curPid := 0
        try curPid := WinGetPID("ahk_id " hwnd)
        Loop 2 {
            if (!curPid)
                break
            hProc := DllCall("kernel32\OpenProcess", "UInt", 0x1000, "Int", 0, "UInt", curPid, "Ptr")
            if (!hProc)
                break
            pbi := Buffer(48, 0)
            stQ := DllCall("ntdll\NtQueryInformationProcess", "Ptr", hProc, "Int", 0, "Ptr", pbi, "UInt", 48, "UInt*", 0, "Int")
            DllCall("kernel32\CloseHandle", "Ptr", hProc)
            if (stQ != 0)
                break
            parentPid := NumGet(pbi, 40, "UPtr")
            if (!parentPid || parentPid = curPid)
                break
            pAhk := MMP_AdminGetAhkScriptForPid(parentPid)
            if (pAhk != "" && g_mmpRulesCache.Has(pAhk)) {
                pRule := g_mmpRulesCache[pAhk]
                if (pRule = 1 || pRule = 2)
                    return pRule
            }
            curPid := parentPid
        }
    } finally {
        DetectHiddenWindows(prevDHW_res)
    }
    return 0
}

global g_mmpLastFsGameHwnd := 0
global g_mmpScreen2Guard := Map()
global g_mmpLastFsGameTick := 0
global g_mmpCloakedHwnds := Map()

MMP_IsPrimaryFullscreenWindow(hwnd) {
    if (!hwnd || !DllCall("user32\IsWindow", "Ptr", hwnd) || !DllCall("user32\IsWindowVisible", "Ptr", hwnd))
        return false
    try {
        if (WinGetMinMax("ahk_id " hwnd) = -1)
            return false
        local cls := WinGetClass("ahk_id " hwnd)
        if (cls = "Progman" || cls = "WorkerW" || cls = "Shell_TrayWnd" || cls = "Shell_SecondaryTrayWnd" || cls = "AutoHotkeyGUI")
            return false
        local exe := StrLower(WinGetProcessName("ahk_id " hwnd))
        if (exe = "" || exe = "explorer.exe" || InStr(exe, "autohotkey"))
            return false
        local st := 0
        try st := DllCall("user32\GetWindowLongPtrW", "Ptr", hwnd, "Int", -16, "Ptr")
        if (WinGetMinMax("ahk_id " hwnd) = 1 && ((st & 0x00C00000) = 0x00C00000))
            return false
        local prim := MonitorGetPrimary()
        MonitorGet(prim, &pL, &pT, &pR, &pB)
        WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
        if (ww <= 0 || wh <= 0)
            return false
        return (wx <= pL + 4 && wy <= pT + 4 && (wx + ww) >= pR - 4 && (wy + wh) >= pB - 4)
    }
    return false
}

MMP_TrackPrimaryFullscreen(hwnd) {
    global g_mmpLastFsGameHwnd, g_mmpLastFsGameTick
    if (MMP_IsPrimaryFullscreenWindow(hwnd)) {
        g_mmpLastFsGameHwnd := hwnd
        g_mmpLastFsGameTick := A_TickCount
    }
}

MMP_RestoreFullscreenGameFocus(movedHwnd := 0, isRetry := false) {
    global g_mmpLastFsGameHwnd, g_mmpLastFsGameTick
    if (!g_mmpLastFsGameHwnd || g_mmpLastFsGameHwnd = movedHwnd)
        return
    if ((A_TickCount - g_mmpLastFsGameTick) > 4000)
        return
    ; Only protect game focus if the user's mouse is still on Monitor 1 (did NOT intentionally move to Screen 2!)
    if (MMP_AdminGetMouseMonNum() != 1)
        return
    if (!MMP_IsPrimaryFullscreenWindow(g_mmpLastFsGameHwnd))
        return
    local curFg := DllCall("user32\GetForegroundWindow", "Ptr")
    if (curFg = g_mmpLastFsGameHwnd)
        return
    try {
        DllCall("user32\AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)
        DllCall("user32\SetForegroundWindow", "Ptr", g_mmpLastFsGameHwnd)
        if (DllCall("user32\GetForegroundWindow", "Ptr") != g_mmpLastFsGameHwnd) {
            if (DllCall("user32\IsHungAppWindow", "Ptr", g_mmpLastFsGameHwnd) || (curFg && DllCall("user32\IsHungAppWindow", "Ptr", curFg)))
                return
            local fgTid := curFg ? DllCall("user32\GetWindowThreadProcessId", "Ptr", curFg, "UInt*", 0, "UInt") : 0
            local gmTid := DllCall("user32\GetWindowThreadProcessId", "Ptr", g_mmpLastFsGameHwnd, "UInt*", 0, "UInt")
            local myTid := DllCall("kernel32\GetCurrentThreadId", "UInt")
            if (fgTid && fgTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", fgTid, "Int", 1)
            if (gmTid && gmTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", gmTid, "Int", 1)
            DllCall("user32\BringWindowToTop", "Ptr", g_mmpLastFsGameHwnd)
            DllCall("user32\SetForegroundWindow", "Ptr", g_mmpLastFsGameHwnd)
            if (gmTid && gmTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", gmTid, "Int", 0)
            if (fgTid && fgTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", fgTid, "Int", 0)
        }
    }
    if (!isRetry)
        SetTimer(((h, *) => MMP_RestoreFullscreenGameFocus(h, true)).Bind(movedHwnd), -30)
}

MMP_IsInteractiveHotkeyPopup(hwnd) {
    if (!hwnd || !DllCall("user32\IsWindow", "Ptr", hwnd))
        return false
    try {
        local exSt := DllCall("user32\GetWindowLongPtrW", "Ptr", hwnd, "Int", -20, "Ptr")
        ; Passive overlays / click-through toasts have WS_EX_NOACTIVATE (0x08000000) or WS_EX_TRANSPARENT (0x20)
        if ((exSt & 0x08000000) || (exSt & 0x00000020))
            return false
        local exe := ""
        try exe := StrLower(WinGetProcessName("ahk_id " hwnd))
        static interactiveExes := Map(
            "ticktick.exe", 1, "todoist.exe", 1, "notion.exe", 1, "obsidian.exe", 1,
            "everything.exe", 1, "flow.launcher.exe", 1, "powertoys.powerlauncher.exe", 1,
            "listary.exe", 1, "anki.exe", 1
        )
        if (exe != "" && interactiveExes.Has(exe))
            return true
        local modDown := GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P") || GetKeyState("LWin", "P") || GetKeyState("RWin", "P")
        if (modDown)
            return true
        local curFg := DllCall("user32\GetForegroundWindow", "Ptr")
        local wx := 0, wy := 0, ww := 0, wh := 0
        try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
        ; If the popup explicitly took foreground focus or user just triggered a hotkey while not gaming
        if (curFg = hwnd && ww > 120 && ww <= 760 && wh > 40 && wh <= 560)
            return true
        if (A_TimeIdleKeyboard < 750 && ww > 120 && ww <= 760 && wh > 40 && wh <= 560)
            return true
    }
    return false
}

MMP_EnsurePopupFocus(hwnd) {
    if (!hwnd || !DllCall("user32\IsWindow", "Ptr", hwnd) || !DllCall("user32\IsWindowVisible", "Ptr", hwnd))
        return
    try {
        if (DllCall("user32\IsHungAppWindow", "Ptr", hwnd))
            return
        local curFg := DllCall("user32\GetForegroundWindow", "Ptr")
        if (curFg = hwnd)
            return
        DllCall("user32\AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)
        DllCall("user32\BringWindowToTop", "Ptr", hwnd)
        DllCall("user32\SetForegroundWindow", "Ptr", hwnd)
        if (DllCall("user32\GetForegroundWindow", "Ptr") != hwnd) {
            if (curFg && DllCall("user32\IsHungAppWindow", "Ptr", curFg))
                return
            local fgTid := curFg ? DllCall("user32\GetWindowThreadProcessId", "Ptr", curFg, "UInt*", 0, "UInt") : 0
            local dstTid := DllCall("user32\GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", 0, "UInt")
            local myTid := DllCall("kernel32\GetCurrentThreadId", "UInt")
            if (fgTid && fgTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", fgTid, "Int", 1)
            if (dstTid && dstTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", dstTid, "Int", 1)
            DllCall("user32\BringWindowToTop", "Ptr", hwnd)
            DllCall("user32\SetForegroundWindow", "Ptr", hwnd)
            if (dstTid && dstTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", dstTid, "Int", 0)
            if (fgTid && fgTid != myTid)
                DllCall("user32\AttachThreadInput", "UInt", myTid, "UInt", fgTid, "Int", 0)
        }
    }
}

MMP_UncloakSafe(hwnd, *) {
    global g_mmpCloakedHwnds
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 13, "Int*", 0, "Int", 4)
    try g_mmpCloakedHwnds.Delete(hwnd)
}

MMP_CloakUntilMoved(hwnd, durationMs := 90) {
    global g_mmpCloakedHwnds
    if (!hwnd)
        return
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 13, "Int*", 1, "Int", 4)
    g_mmpCloakedHwnds[hwnd] := A_TickCount
    SetTimer(MMP_UncloakSafe.Bind(hwnd), -durationMs)
}

MMP_AdminMoveToMon(hwnd, targetMonNum, allowHidden := false) {
    if (!hwnd)
        return
    monCount := MonitorGetCount()
    if (monCount < 2)
        return
    prevDHW := DetectHiddenWindows(allowHidden)
    try {
        if (!allowHidden && !DllCall("user32\IsWindowVisible", "Ptr", hwnd))
            return
        prim := MonitorGetPrimary()
        dstMon := prim
        if (targetMonNum = 2) {
            Loop monCount {
                if (A_Index != prim) {
                    dstMon := A_Index
                    break
                }
            }
        }
        MonitorGetWorkArea(dstMon, &dL, &dT, &dR, &dB)
        wx := 0, wy := 0, ww := 0, wh := 0
        try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
        if (ww < 120 || wh < 60) {
            ; Pre-paint (EVENT_OBJECT_CREATE): cloak for 650ms & pre-park on Screen 2 BEFORE first ShowWindow frame!
            if (allowHidden && targetMonNum = 2) {
                MMP_CloakUntilMoved(hwnd, 650)
                preX := Round(dL + (dR - dL) / 3)
                preY := Round(dT + (dB - dT) / 3)
                DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", preX, "Int", preY, "Int", 0, "Int", 0, "UInt", 0x0015) ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE
            }
            return
        }
        cx := wx + ww / 2, cy := wy + wh / 2
        if (cx >= dL && cx <= dR && cy >= dT && cy <= dB) {
            if (targetMonNum = 2) {
                local isInteractive2 := MMP_IsInteractiveHotkeyPopup(hwnd)
                if (!allowHidden && g_mmpCloakedHwnds.Has(hwnd))
                    SetTimer(MMP_UncloakSafe.Bind(hwnd), -15)
                if (isInteractive2) {
                    if (!allowHidden)
                        SetTimer(MMP_EnsurePopupFocus.Bind(hwnd), -25)
                } else {
                    MMP_RestoreFullscreenGameFocus(hwnd)
                }
            }
            return
        }
        ; Cloak BEFORE moving off Screen 1 so ZERO frames flash on Screen 1!
        if (targetMonNum = 2)
            MMP_CloakUntilMoved(hwnd, allowHidden ? 650 : 85)
        wasMax := (WinGetMinMax("ahk_id " hwnd) = 1)
        if (wasMax)
            WinRestore("ahk_id " hwnd)
        dstW := dR - dL, dstH := dB - dT
        if (ww > dstW)
            ww := dstW - 40
        if (wh > dstH)
            wh := dstH - 40
        nx := Round(dL + (dstW - ww) / 2)
        ny := Round(dT + (dstH - wh) / 2)
        DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", nx, "Int", ny, "Int", ww, "Int", wh, "UInt", 0x0014) ; SWP_NOZORDER | SWP_NOACTIVATE
        if (wasMax)
            WinMaximize("ahk_id " hwnd)
        if (targetMonNum = 2) {
            global g_mmpScreen2Guard
            g_mmpScreen2Guard[hwnd] := A_TickCount
            local isInteractive2b := MMP_IsInteractiveHotkeyPopup(hwnd)
            if (!isInteractive2b)
                MMP_RestoreFullscreenGameFocus(hwnd)
            if (!allowHidden) {
                SetTimer(MMP_UncloakSafe.Bind(hwnd), -28)
                if (isInteractive2b)
                    SetTimer(MMP_EnsurePopupFocus.Bind(hwnd), -40)
            }
        }
    } finally {
        DetectHiddenWindows(prevDHW)
    }
}

MMP_AdminEnforceWindow(hwnd, allowPrePaint := false) {
    global ManagerApp
    if (!hwnd)
        return
    root := DllCall("user32\GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
    if (root)
        hwnd := root
    if (!allowPrePaint && !DllCall("user32\IsWindowVisible", "Ptr", hwnd))
        return
    local prevDHW_enf := A_DetectHiddenWindows
    if (allowPrePaint)
        DetectHiddenWindows(true)
    try {
    ; Never move Windows shell menus, taskbar right-click JumpLists ("End task"), tooltips, or tray flyouts!
    try {
        static shellSkipCls := Map(
            "#32768", 1, "Xaml_WindowedPopupClass", 1, "Windows.UI.Core.CoreWindow", 1,
            "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1, "TaskListThumbnailWnd", 1,
            "NotifyIconOverflowWindow", 1, "Progman", 1, "WorkerW", 1,
            "TopLevelWindowForOverflowXamlIsland", 1, "XamlExplorerHostIslandWindow", 1,
            "MultitaskingViewFrame", 1, "JumpViewWindow", 1, "tooltips_class32", 1,
            "Shell_InputSwitchTopLevelWindow", 1
        )
        local wCls := WinGetClass("ahk_id " hwnd)
        if (wCls != "" && shellSkipCls.Has(wCls))
            return
    }
    try {
        if (DllCall("user32\IsIconic", "Ptr", hwnd))
            return
        MMP_AdminPruneAutoSeen()
        targetMon := MMP_AdminResolveTargetMon(hwnd)
        if (targetMon = 1 || targetMon = 2) {
            MMP_AdminMoveToMon(hwnd, targetMon, allowPrePaint)
            if (!allowPrePaint)
                MMP_AdminApplyLaunchStateOnce(hwnd)
        } else if (targetMon = 3) {
            if (!g_mmpAutoSeen.Has(hwnd)) {
                prevDHW := DetectHiddenWindows(allowPrePaint)
                ww := 0, wh := 0
                try WinGetPos(, , &ww, &wh, "ahk_id " hwnd)
                DetectHiddenWindows(prevDHW)
                if (ww >= 120 && wh >= 60) {
                    mouseMon := MMP_AdminGetMouseMonNum()
                    if (!allowPrePaint)
                        g_mmpAutoSeen[hwnd] := mouseMon
                    MMP_AdminMoveToMon(hwnd, mouseMon, allowPrePaint)
                    if (!allowPrePaint) {
                        SetTimer(((h, m, *) => MMP_AdminMoveToMon(h, m, false)).Bind(hwnd, mouseMon), -45)
                        SetTimer(((h, m, *) => MMP_AdminMoveToMon(h, m, false)).Bind(hwnd, mouseMon), -150)
                        MMP_AdminApplyLaunchStateOnce(hwnd)
                    }
                }
            }
        } else if (targetMon = 0) {
            ; Default = Auto: any brand-new normal app window (including Admin PowerShell/CMD/TaskMgr) opens on the cursor's monitor unless Screen 1 or 2 is explicitly set!
            if (!g_mmpAutoSeen.Has(hwnd)) {
                local dExe := "", dCls := ""
                try dExe := StrLower(WinGetProcessName("ahk_id " hwnd))
                try dCls := WinGetClass("ahk_id " hwnd)
                static defaultSkipExes := Map(
                    "startmenuexperiencehost.exe", 1, "shellexperiencehost.exe", 1, "shellhost.exe", 1,
                    "searchhost.exe", 1, "textinputhost.exe", 1, "screenclippinghost.exe", 1,
                    "snippingtool.exe", 1, "lockapp.exe", 1, "dwm.exe", 1, "csrss.exe", 1
                )
                local skipDefault := (dExe = "" || defaultSkipExes.Has(dExe))
                if (!skipDefault && dExe = "explorer.exe" && dCls != "CabinetWClass" && dCls != "ExploreWClass")
                    skipDefault := true
                if (!skipDefault && InStr(dExe, "autohotkey")) {
                    local dAhk := ""
                    try dAhk := MMP_AdminGetAhkScriptForPid(WinGetPID("ahk_id " hwnd))
                    if (dAhk = "system_hub_pro.ahk" || dAhk = "sound_media_controller.ahk")
                        skipDefault := true
                }
                if (!skipDefault) {
                    local exSt := 0, ownerHw := 0
                    try exSt := DllCall("user32\GetWindowLongPtrW", "Ptr", hwnd, "Int", -20, "Ptr")
                    try ownerHw := DllCall("user32\GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr") ; GW_OWNER
                    if ((exSt & 0x80) || (exSt & 0x08000000) || ownerHw != 0)
                        skipDefault := true
                }
                if (!skipDefault) {
                    prevDHW := DetectHiddenWindows(allowPrePaint)
                    ww := 0, wh := 0
                    try WinGetPos(, , &ww, &wh, "ahk_id " hwnd)
                    DetectHiddenWindows(prevDHW)
                    if (ww >= 200 && wh >= 120) {
                        mouseMon := MMP_AdminGetMouseMonNum()
                        if (!allowPrePaint)
                            g_mmpAutoSeen[hwnd] := mouseMon
                        MMP_AdminMoveToMon(hwnd, mouseMon, allowPrePaint)
                        if (!allowPrePaint) {
                            SetTimer(((h, m, *) => MMP_AdminMoveToMon(h, m, false)).Bind(hwnd, mouseMon), -45)
                            SetTimer(((h, m, *) => MMP_AdminMoveToMon(h, m, false)).Bind(hwnd, mouseMon), -150)
                            MMP_AdminApplyLaunchStateOnce(hwnd)
                        }
                    }
                } else if (!allowPrePaint) {
                    g_mmpAutoSeen[hwnd] := 0
                    MMP_AdminApplyLaunchStateOnce(hwnd)
                }
            } else if (!allowPrePaint) {
                MMP_AdminApplyLaunchStateOnce(hwnd)
            }
        }
    }
    } finally {
        if (allowPrePaint)
            DetectHiddenWindows(prevDHW_enf)
    }
}

; (Popup & AppLocker globals initialized before ManagerApp := AhkManager())

MMP_SyncPopupAndLockConfig(mgr) {
    global g_popupAppsSet, g_popupMonMode, g_popupCornerMode, g_lockedAppsSet, g_popupMovedHwnds, g_popupMovedMon
    global g_popupAllApps, g_popupOnlyInGame, g_popupAutoDetectFs, g_popupGameAppsSet, g_popupLastInGameState
    g_popupAppsSet := Map()
    g_popupGameAppsSet := Map()
    g_popupMonMode := "Mouse Monitor"
    g_popupCornerMode := "Off"
    g_popupAllApps := false
    g_popupOnlyInGame := false
    g_popupAutoDetectFs := false
    g_popupLastInGameState := -1
    g_popupMovedHwnds := Map()
    g_popupMovedMon := Map()
    g_lockedAppsSet := Map()
}





MMP_GetTargetWorkArea(monMode) {
    if (monMode = "Screen 1") {
        prim := MonitorGetPrimary()
        MonitorGetWorkArea(prim, &wl, &wt, &wr, &wb)
        return {l: wl, t: wt, r: wr, b: wb}
    }
    if (monMode = "Screen 2" && MonitorGetCount() >= 2) {
        prim := MonitorGetPrimary()
        Loop MonitorGetCount() {
            if (A_Index != prim) {
                MonitorGetWorkArea(A_Index, &wl, &wt, &wr, &wb)
                return {l: wl, t: wt, r: wr, b: wb}
            }
        }
    }
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    cx := NumGet(pt, 0, "Int"), cy := NumGet(pt, 4, "Int")
    hMon := DllCall("MonitorFromPoint", "Int64", (cx & 0xFFFFFFFF) | (cy << 32), "UInt", 2, "Ptr")
    mi := Buffer(40, 0), NumPut("UInt", 40, mi, 0)
    if (hMon && DllCall("GetMonitorInfoW", "Ptr", hMon, "Ptr", mi)) {
        return {l: NumGet(mi, 20, "Int"), t: NumGet(mi, 24, "Int"), r: NumGet(mi, 28, "Int"), b: NumGet(mi, 32, "Int")}
    }
    MonitorGetWorkArea(MonitorGetPrimary(), &wl, &wt, &wr, &wb)
    return {l: wl, t: wt, r: wr, b: wb}
}





MMP_AdminSnapJumpList(hwnd, nx, ny, mL, mT, mR, mB) {
    global g_mmpJlInSelf
    if (g_mmpJlInSelf || !hwnd || !DllCall("user32\IsWindow", "Ptr", hwnd))
        return
    rc := Buffer(16, 0)
    if (!DllCall("user32\GetWindowRect", "Ptr", hwnd, "Ptr", rc))
        return
    wx := NumGet(rc, 0, "Int"), wy := NumGet(rc, 4, "Int")
    ww := NumGet(rc, 8, "Int") - wx, wh := NumGet(rc, 12, "Int") - wy
    if (ww < 100 || wh < 36)
        return
    cx := wx + (ww // 2), cy := wy + (wh // 2)
    if (cx < mL || cx >= mR || cy < mT || cy >= mB || Abs(wx - nx) > 4 || Abs(wy - ny) > 4) {
        g_mmpJlInSelf := true
        DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", 0x0415)
        g_mmpJlInSelf := false
    }
}

MMP_AdminFixJumpListMonitor(hwnd) {
    global g_mmpJumpListHwnd, g_mmpJlLockUntil, g_mmpJlTargetX, g_mmpJlTargetY, g_mmpJlInSelf
    global g_mmpJlMonL, g_mmpJlMonT, g_mmpJlMonR, g_mmpJlMonB
    if (!hwnd || g_mmpJlInSelf)
        return false
    local cBuf := Buffer(128, 0)
    local cLen := DllCall("user32\GetClassNameW", "Ptr", hwnd, "Ptr", cBuf, "Int", 64, "Int")
    local cls := (cLen > 0) ? StrGet(cBuf, "UTF-16") : ""
    if (cls != "Xaml_WindowedPopupClass" && cls != "Windows.UI.Core.CoreWindow" && cls != "XamlExplorerHostIslandWindow" && cls != "JumpViewWindow" && cls != "#32768")
        return false

    local tBuf := Buffer(128, 0)
    local tLen := DllCall("user32\GetWindowTextW", "Ptr", hwnd, "Ptr", tBuf, "Int", 64, "Int")
    local ttl := (tLen > 0) ? StrGet(tBuf, "UTF-16") : ""
    if (ttl = "Start" || ttl = "Search" || ttl = "Quick settings" || ttl = "Notification Center" || InStr(ttl, "Notification"))
        return false

    local isJl := (SubStr(ttl, 1, 9) = "Jump List" || InStr(ttl, "Jump List") || InStr(ttl, "قائمة الانتقال"))
    if (!isJl) {
        local exeLow := ""
        try exeLow := StrLower(WinGetProcessName("ahk_id " hwnd))
        if (exeLow != "explorer.exe" && exeLow != "shellexperiencehost.exe" && exeLow != "startmenuexperiencehost.exe" && exeLow != "shellhost.exe")
            return false
    }

    local pt := Buffer(8, 0)
    if (!DllCall("user32\GetCursorPos", "Ptr", pt))
        return true
    local ptX := NumGet(pt, 0, "Int"), ptY := NumGet(pt, 4, "Int")

    ; Find monitor under mouse cursor (where user right-clicked on the taskbar)
    local monCnt := MonitorGetCount()
    local cIdx := 0, mL := 0, mT := 0, mR := 0, mB := 0, wL := 0, wT := 0, wR := 0, wB := 0
    Loop monCnt {
        MonitorGet(A_Index, &l, &t, &r, &b)
        if (ptX >= l && ptX < r && ptY >= t && ptY < b) {
            cIdx := A_Index
            mL := l, mT := t, mR := r, mB := b
            MonitorGetWorkArea(A_Index, &wL, &wT, &wR, &wB)
            break
        }
    }
    if (cIdx = 0 || ptY < mB - 180)
        return true

    local rc := Buffer(16, 0)
    if (!DllCall("user32\GetWindowRect", "Ptr", hwnd, "Ptr", rc))
        return true
    local wx := NumGet(rc, 0, "Int"), wy := NumGet(rc, 4, "Int")
    local ww := NumGet(rc, 8, "Int") - wx, wh := NumGet(rc, 12, "Int") - wy
    if (ww < 100 || wh < 36 || ww > 560 || wh > 720)
        return true

    local cx := wx + (ww // 2), cy := wy + (wh // 2)
    ; Already on the cursor's monitor -> leave untouched (zero flash!)
    if (cx >= mL && cx < mR && cy >= mT && cy < mB)
        return true

    local safeBottom := Min(wB, mB - 52)
    local nx := ptX - (ww // 2)
    if (nx < wL + 8)
        nx := wL + 8
    if (nx + ww > wR - 8)
        nx := wR - ww - 8
    local ny := safeBottom - wh - 8
    if (ny < wT + 8)
        ny := wT + 8

    g_mmpJlInSelf := true
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 13, "Int*", 1, "UInt", 4)
    DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", 0x0415)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 13, "Int*", 0, "UInt", 4)
    g_mmpJlInSelf := false

    g_mmpJumpListHwnd := hwnd
    g_mmpJlTargetX := nx
    g_mmpJlTargetY := ny
    g_mmpJlMonL := mL
    g_mmpJlMonT := mT
    g_mmpJlMonR := mR
    g_mmpJlMonB := mB
    g_mmpJlLockUntil := A_TickCount + 700
    SetTimer(((h, x, y, l0, t0, r0, b0, *) => MMP_AdminSnapJumpList(h, x, y, l0, t0, r0, b0)).Bind(hwnd, nx, ny, mL, mT, mR, mB), -40)
    return true
}

MMP_AdminWinEventCb(hHook, ev, hwnd, idObject, idChild, dwThread, dwTime) {
    global g_popupMovedHwnds, g_mmpJumpListHwnd, g_mmpJlLockUntil, g_mmpJlTargetX, g_mmpJlTargetY, g_mmpJlInSelf, g_mmpJlMonL, g_mmpJlMonT, g_mmpJlMonR, g_mmpJlMonB
    static inWinEv := false
    if (!hwnd || inWinEv)
        return
    ; Never process WS_CHILD windows (e.g. Folder Properties tabs #32770) — prevents blank dialogs & hangs!
    if (DllCall("user32\GetWindowLongPtrW", "Ptr", hwnd, "Int", -16, "Ptr") & 0x40000000)
        return
    inWinEv := true
    try { ; Anti-reentrancy guard
    if (hwnd = g_mmpJumpListHwnd && !g_mmpJlInSelf && A_TickCount < g_mmpJlLockUntil && (ev = 0x800B || ev = 0x8018 || ev = 0x0003)) {
        ; Only re-snap if JumpList actually jumped OUTSIDE its target monitor (never fight XAML height animation!)
        local jrc := Buffer(16, 0)
        if (DllCall("user32\GetWindowRect", "Ptr", hwnd, "Ptr", jrc)) {
            local jcx := (NumGet(jrc, 0, "Int") + NumGet(jrc, 8, "Int")) // 2
            local jcy := (NumGet(jrc, 4, "Int") + NumGet(jrc, 12, "Int")) // 2
            if (jcx < g_mmpJlMonL || jcx >= g_mmpJlMonR || jcy < g_mmpJlMonT || jcy >= g_mmpJlMonB) {
                g_mmpJlInSelf := true
                DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", g_mmpJlTargetX, "Int", g_mmpJlTargetY, "Int", 0, "Int", 0, "UInt", 0x0415)
                g_mmpJlInSelf := false
            }
        }
        return
    }
    if ((ev = 0x8000 || ev = 0x8002 || ev = 0x800B || ev = 0x8018 || ev = 0x800C) && (idObject != 0 || idChild != 0)) ; OBJID_WINDOW=0, CHILDID_SELF=0 (ignore scrollbar/child moves!)
        return
    try {
        if (ev = 0x800B || ev = 0x8018 || ev = 0x800C || ev = 0x8002 || ev = 0x0003) {
            if (MMP_AdminFixJumpListMonitor(hwnd))
                return
        }
        if (ev = 0x8018 || ev = 0x800C)
            return
        if (ev = 0x800B) {
            if (IsSet(g_mmpScreen2Guard) && IsObject(g_mmpScreen2Guard) && g_mmpScreen2Guard.Has(hwnd)) {
                if ((A_TickCount - g_mmpScreen2Guard[hwnd]) < 450) {
                    MMP_AdminMoveToMon(hwnd, 2, false)
                } else {
                    try g_mmpScreen2Guard.Delete(hwnd)
                }
            }
            return
        }
        if (ev = 0x0003) {
            MMP_TrackPrimaryFullscreen(hwnd)
        }
        MMP_AdminEnforceWindow(hwnd, ev = 0x8000)
    }
    } finally {
        inWinEv := false
    }
}

MMP_PreParkPidToScreen2(targetPid) {
    if (!targetPid || MonitorGetCount() < 2)
        return
    local prevDHW_pp := DetectHiddenWindows(true)
    try {
        local prim := MonitorGetPrimary()
        local dstMon := prim
        Loop MonitorGetCount() {
            if (A_Index != prim) {
                dstMon := A_Index
                break
            }
        }
        MonitorGetWorkArea(dstMon, &dL, &dT, &dR, &dB)
        local dstW := dR - dL, dstH := dB - dT
        for hw in WinGetList("ahk_class AutoHotkeyGUI ahk_pid " targetPid) {
            if (DllCall("user32\IsWindowVisible", "Ptr", hw))
                continue
            if (MMP_AdminResolveTargetMon(hw) != 2)
                continue
            local wx := 0, wy := 0, ww := 0, wh := 0
            try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hw)
            if (ww < 120 || wh < 60)
                continue
            local cx := wx + ww / 2, cy := wy + wh / 2
            if (cx >= dL && cx <= dR && cy >= dT && cy <= dB)
                continue
            local nx := Round(dL + Max(0, (dstW - ww) / 2))
            local ny := Round(dT + Max(0, (dstH - wh) / 2))
            DllCall("user32\SetWindowPos", "Ptr", hw, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", 0x0015)
        }
    } finally {
        DetectHiddenWindows(prevDHW_pp)
    }
}

MMP_PreParkHiddenScreen2Guis() {
    if (MonitorGetCount() < 2)
        return
    local prevDHW_pp := DetectHiddenWindows(true)
    try {
        local prim := MonitorGetPrimary()
        local dstMon := prim
        Loop MonitorGetCount() {
            if (A_Index != prim) {
                dstMon := A_Index
                break
            }
        }
        MonitorGetWorkArea(dstMon, &dL, &dT, &dR, &dB)
        local dstW := dR - dL, dstH := dB - dT
        for hw in WinGetList("ahk_class AutoHotkeyGUI") {
            if (DllCall("user32\IsWindowVisible", "Ptr", hw))
                continue
            if (MMP_AdminResolveTargetMon(hw) != 2)
                continue
            local wx := 0, wy := 0, ww := 0, wh := 0
            try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hw)
            if (ww < 120 || wh < 60)
                continue
            local cx := wx + ww / 2, cy := wy + wh / 2
            if (cx >= dL && cx <= dR && cy >= dT && cy <= dB)
                continue
            local nx := Round(dL + Max(0, (dstW - ww) / 2))
            local ny := Round(dT + Max(0, (dstH - wh) / 2))
            DllCall("user32\SetWindowPos", "Ptr", hw, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", 0x0015)
        }
    } finally {
        DetectHiddenWindows(prevDHW_pp)
    }
}

MMP_AdminEnforceRules() {
    global g_popupAppsSet, g_popupCornerMode, g_ahkMgrInst, g_lockedAppsSet
    static inPoll := false
    static lastPreParkTick := 0
    if (inPoll)
        return
    inPoll := true
    try {
    hwnd := 0
    try hwnd := WinExist("A")
    if (hwnd) {
        MMP_TrackPrimaryFullscreen(hwnd)
        MMP_AdminEnforceWindow(hwnd)
    }
    if ((A_TickCount - lastPreParkTick) >= 1200) {
        lastPreParkTick := A_TickCount
        MMP_PreParkHiddenScreen2Guis()
    }
    } finally {
        inPoll := false
    }
}


; ==============================================================================
; ADMIN-LEVEL WIN+V & WIN+SHIFT+V BRIDGE -> MULTIMONITOR PRO FLUENT CLIPBOARD
; Intercepts scanCode 0x2F (V in EN & AR) at Admin priority BEFORE Windows
; TextInputHost can ever show the empty "Turn on clipboard history" popup!
; ==============================================================================
#sc02F:: {
    ; Direct UIPI-allowed message to MultiMonitor Pro (0ms, works even if Win is released instantly or over Admin apps!)
    prev := DetectHiddenWindows(true)
    hMmp := WinExist("ahk_class MMP_WorkerMsgClass")
    DetectHiddenWindows(prev)
    if (hMmp)
        DllCall("user32\PostMessageW", "Ptr", hMmp, "UInt", 0x8070, "UPtr", 0, "Ptr", 0)
    else
        Send("#+{sc02F}")
}

; ==============================================================================
; CLEAN CTRL+BACKSPACE IN ALL AHK MANAGER EDIT & PASSWORD BOXES (NO 0x7F BOX!)
; ==============================================================================
IsAhkMgrEditFocused() {
    try {
        hF := DllCall("GetFocus", "Ptr")
        if (!hF)
            return 0
        cls := WinGetClass("ahk_id " hF)
        if (cls != "Edit")
            return 0
        pid := 0
        DllCall("GetWindowThreadProcessId", "Ptr", hF, "UInt*", &pid)
        return (pid = ProcessExist()) ? hF : 0
    }
    return 0
}

#HotIf IsAhkMgrEditFocused()
^Backspace:: {
    hEd := IsAhkMgrEditFocused()
    if (!hEd)
        return
    st := DllCall("GetWindowLongPtrW", "Ptr", hEd, "Int", -16, "Ptr")
    if (st & 0x20) { ; ES_PASSWORD -> clear entire password cleanly
        ControlSetText("", hEd)
        return
    }
    ; Standard Edit -> delete previous word cleanly
    sPos := 0, ePos := 0
    DllCall("user32\SendMessageW", "Ptr", hEd, "UInt", 0x00B0, "UInt*", &sPos, "UInt*", &ePos) ; EM_GETSEL
    txt := ControlGetText(hEd)
    if (ePos > sPos) {
        SendMessage(0x00C2, 1, StrPtr(""), hEd) ; EM_REPLACESEL
        return
    }
    if (sPos <= 0)
        return
    leftStr := SubStr(txt, 1, sPos)
    newLeft := RegExReplace(leftStr, "\S+\s*$|\s+$", "")
    newTxt := newLeft SubStr(txt, sPos + 1)
    ControlSetText(newTxt, hEd)
    newPos := StrLen(newLeft)
    SendMessage(0x00B1, newPos, newPos, hEd) ; EM_SETSEL
}
#HotIf

