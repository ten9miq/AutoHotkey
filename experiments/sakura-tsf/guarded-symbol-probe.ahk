#Requires AutoHotkey v2.0+
#SingleInstance Force

; Dedicated test host only. Mode 0/16 must come from the running IME or its
; normal control script. This helper never sets a mode or opens the IME.
#HotIf WinActive("ahk_exe sakura_tsf_probe.exe")
$+sc002::InsertGuardedSymbol("sc002", 0x21)
$+sc003::InsertGuardedSymbol("sc003", 0x22)
#HotIf

InsertGuardedSymbol(scanCode, symbol) {
    target := WinActive("ahk_exe sakura_tsf_probe.exe")
    if !target
        return
    editor := FocusedWindow()
    previous := A_DetectHiddenWindows
    try {
        DetectHiddenWindows true
        probe := WinExist("ahk_class CodexSakuraTsfProbeWindow ahk_pid " WinGetPID("ahk_id " target))
    } finally {
        DetectHiddenWindows previous
    }

    if !probe || CheckStage(target, editor, probe, symbol, 0) < 0 {
        if WinActive("ahk_id " target) && FocusedWindow() = editor
            SendEvent "+{" scanCode "}"
        LogGuard("BYPASS")
        return
    }

    SetKeyDelay -1
    ; Keep the synthetic modifier separate from the trigger's modifier.
    shift := GetKeyState("RShift") ? "LShift" : "RShift"
    SendEvent "{Blind}{" shift " down}{vk41}"
    try {
        mode := WaitForStage(target, editor, probe, symbol, 1, true)
        if mode < 0 {
            LogGuard("STOP before-symbol")
            return
        }
        SendEvent "{Blind}{" scanCode "}"
    } finally {
        SendEvent "{Blind}{" shift " up}"
    }

    if WaitForStage(target, editor, probe, symbol, 2) < 0 {
        LogGuard("STOP before-cursor-move")
        return
    }
    SendEvent "{Left}"
    if WaitForStage(target, editor, probe, symbol, 3) < 0 {
        LogGuard("STOP before-delete")
        return
    }
    SendEvent "{Backspace}"
    if WaitForStage(target, editor, probe, symbol, 4) < 0 {
        LogGuard("STOP after-delete")
        return
    }
    SendEvent "{Right}"
    finalMode := WaitForStage(target, editor, probe, symbol, 5)
    LogGuard(finalMode < 0 ? "STOP after-cursor-move" : "PASS seed-mode=" mode " final-mode=" finalMode)
}

WaitForStage(target, editor, probe, symbol, stage, halfWidth := false) {
    start := A_TickCount
    loop {
        mode := CheckStage(target, editor, probe, symbol, stage)
        if mode >= 0 && (!halfWidth || mode = 0 || mode = 16)
            return mode
        if A_TickCount - start >= 220
            return -1
        Sleep 1
    }
}

CheckStage(target, editor, probe, symbol, stage) {
    if !editor || !WinActive("ahk_id " target) || FocusedWindow() != editor
        return -1
    result := 0
    ok := DllCall("user32\SendMessageTimeoutW", "Ptr", probe, "UInt", 0x8365
        , "Ptr", (symbol << 8) | stage, "Ptr", editor, "UInt", 0x22, "UInt", 40
        , "Ptr*", &result, "Ptr")
    return ok && result >= 0x100 && result <= 0x1ff
        && WinActive("ahk_id " target) && FocusedWindow() = editor ? result & 0xff : -1
}

FocusedWindow() {
    info := Buffer(24 + 6 * A_PtrSize, 0)
    NumPut "UInt", info.Size, info
    return DllCall("user32\GetGUIThreadInfo", "UInt", 0, "Ptr", info, "Int")
        ? NumGet(info, 8 + A_PtrSize, "Ptr") : 0
}

LogGuard(result) {
    FileAppend A_TickCount " " result Chr(10), A_ScriptDir "\host\guard.log", "UTF-8"
}
