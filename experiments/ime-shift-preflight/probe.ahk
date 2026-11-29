#Requires AutoHotkey v2.0+
#SingleInstance Force
#UseHook
global ProbeWatchEnabled := false
global ProbeRepairEnabled := false
global ProbeLastState := ""
SetTimer ProbeWatchMode, 10

; Research-only keys; never handles the user's normal Sakura window.
#HotIf WinActive("ahk_exe sakura_tsf_probe.exe")
$F2::ProbeNativeHalfShape()
$F3::ProbeConvertTwice()
$F4::ProbeToggleRepair()
$F5::ProbeToggleWatch()
$F6::ProbeNativeWidthSwitch()
$F7::ProbeTwoStageMode()
$F8::ProbeRestoreJapanese()
#HotIf

ProbeToggleWatch() {
    global ProbeWatchEnabled := !ProbeWatchEnabled
    global ProbeLastState := ""
    FileAppend "WATCH enabled=" ProbeWatchEnabled "`n", A_ScriptDir "\probe.log", "UTF-8"
}

ProbeToggleRepair() {
    global ProbeRepairEnabled := !ProbeRepairEnabled
    FileAppend "REPAIR enabled=" ProbeRepairEnabled "`n", A_ScriptDir "\probe.log", "UTF-8"
}

ProbeConvertTwice() {
    SendEvent "{vk1Csc079}{vk1Csc079}"
}

ProbeWatchMode() {
    global ProbeWatchEnabled, ProbeRepairEnabled, ProbeLastState
    static busy := false
    if !ProbeWatchEnabled || busy || !WinActive("ahk_exe sakura_tsf_probe.exe")
        return
    busy := true
    try {
        context := ProbeContext()
        if !context
            return
        open := ProbeControl(context, 5)
        mode := ProbeControl(context, 1)
        signature := context.hwnd "|" open "|" mode
        if signature != ProbeLastState {
            ProbeLastState := signature
            ProbeLog(context, "WATCH_CHANGE")
        }
        if ProbeRepairEnabled && open && (mode = 8 || mode = 24) {
            ProbeControl(context, 2, mode & ~8)
            Sleep 35
            status := ProbeLog(context, "WATCH_REPAIR")
            if !status.open {
                ProbeControl(context, 2, 9 | (mode & 16))
                ProbeControl(context, 6, 1)
                Sleep 35
                ProbeLog(context, "WATCH_ROLLBACK_JAPANESE")
            }
        }
    } catch Error as failure {
        FileAppend "WATCH_ERROR " failure.Message "`n", A_ScriptDir "\probe.log", "UTF-8"
    } finally {
        busy := false
    }
}

ProbeContext() {
    hwnd := WinExist("A")
    info := Buffer(24 + 6 * A_PtrSize, 0)
    NumPut "UInt", info.Size, info
    if !DllCall("user32\GetGUIThreadInfo", "UInt", 0, "Ptr", info, "Int")
        return false
    focus := NumGet(info, 8 + A_PtrSize, "Ptr")
    ime := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", focus, "Ptr")
    return ime ? {hwnd: hwnd, ime: ime} : false
}

ProbeControl(context, command, value := 0) {
    result := 0
    if !WinActive("ahk_id " context.hwnd)
        throw Error("Probe focus changed")
    if !DllCall("user32\SendMessageTimeoutW", "Ptr", context.ime, "UInt", 0x0283
        , "Ptr", command, "Ptr", value, "UInt", 3, "UInt", 100, "Ptr*", &result, "Ptr")
        throw Error("Probe IME query failed")
    return result
}

ProbeLog(context, stage) {
    open := ProbeControl(context, 5)
    mode := ProbeControl(context, 1)
    FileAppend FormatTime(, "yyyy-MM-dd HH:mm:ss") " " stage " open=" open " mode=" mode "`n"
        , A_ScriptDir "\probe.log", "UTF-8"
    return {open: open, mode: mode}
}

ProbeNativeWidthSwitch() {
    context := ProbeContext()
    if !context
        return
    ProbeLog(context, "NATIVE_BEFORE")
    SendEvent "{Shift down}{vk1Dsc07B}{Shift up}"
    Sleep 80
    ProbeLog(context, "NATIVE_AFTER")
}

ProbeTwoStageMode() {
    context := ProbeContext()
    if !context
        return
    ProbeLog(context, "TWO_STAGE_BEFORE")
    ProbeControl(context, 2, 8)
    Sleep 40
    status := ProbeLog(context, "TWO_STAGE_FULL")
    if !status.open
        return
    ProbeControl(context, 2, 0)
    Sleep 80
    ProbeLog(context, "TWO_STAGE_HALF")
}

ProbeNativeHalfShape() {
    context := ProbeContext()
    if !context
        return
    before := ProbeLog(context, "NATIVE_HALF_BEFORE")
    if !before.open || (before.mode != 9 && before.mode != 25)
        return
    ProbeControl(context, 2, before.mode & ~8)
    Sleep 80
    ProbeLog(context, "NATIVE_HALF_AFTER")
}

ProbeRestoreJapanese() {
    context := ProbeContext()
    if !context
        return
    ProbeControl(context, 2, 9)
    ProbeControl(context, 6, 1)
    Sleep 80
    ProbeLog(context, "RESTORED")
}
