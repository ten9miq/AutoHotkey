#Requires AutoHotkey v2.0+
#SingleInstance Force
#UseHook

A_IconTip := "IME キー操作（無変換・半角/全角）"
try TraySetIcon(A_ScriptDir "\tray-icons\ime-keys.ico")

global ImeControlLogPath := A_ScriptDir "\logs\無変換・半角全角キーIME制御.log"
OnError LogImeControlError
OnExit LogImeControlExit
WriteImeControlLog("START", "ahk=" A_AhkVersion " bits=" (A_PtrSize * 8) " script=" A_ScriptFullPath " uia=disabled")

global MuhanPending := false
global MuhanPendingFocus := 0
global MuhanActionId := 0
global ImeTextInputCount := 0
global ImeTextInputHwnd := 0
global ImeBackspaceFocus := 0
global ImeCancelDepth := 0
global ImeStatusCacheHwnd := 0
global ImeStatusCacheValue := 0
global ImeStatusCacheTick := 0
global LastKeyDownVk := 0
global RdpActiveCacheHwnd := 0
global RdpActiveCacheValue := false
global RdpActiveCacheTick := 0

physicalKeyMonitor := InputHook("V I1 L0")
physicalKeyMonitor.KeyOpt("{All}", "N")
physicalKeyMonitor.OnKeyDown := OnPhysicalKeyDown
physicalKeyMonitor.OnKeyUp := OnPhysicalKeyUp
physicalKeyMonitor.Start()

#HotIf !IsRemoteDesktopActive()
*sc029::{
    ClearMuhanPending()
    hwnd := WinExist("A")
    if !hwnd
        return
    focus := GetFocusedHwnd(hwnd)
    imeOpen := IME_GetOpenStatus(focus)
    if !IsImeInputTargetCurrent(hwnd, focus)
        return

    if imeOpen {
        cancelled := CancelImeComposition(focus)
        if !cancelled || IsChromiumWindow(hwnd) {
            ; UIAは使用しない。追跡情報がない場合はEscを送らず、IMMでの取消とIME OFFに任せる。
            compositionState := GetImeCancelDepth(hwnd)
            Loop compositionState {
                if !IsImeInputTargetCurrent(hwnd, focus)
                    return
                SendEvent "{Esc}"
                Sleep 20
            }
        }
    }
    ClearImeTextInput()
    if IsImeInputTargetCurrent(hwnd, focus)
        IME_SetOpenStatus(focus, !imeOpen)
}
#HotIf CanHandleMuhanKey()
$sc07B::HandleMuhanKey()
#HotIf

~*LButton::ClearInputPending()
~*RButton::ClearInputPending()

ClearInputPending() {
    ClearMuhanPending()
    ClearImeTextInput()
}

ClearMuhanPending() {
    global MuhanPending := false
    global MuhanPendingFocus := 0
    global MuhanActionId
    ; IMEの応答を待っている無変換操作も無効にする。
    MuhanActionId++
}

OnPhysicalKeyDown(inputHook, virtualKey, scanCode) {
    global LastKeyDownVk
    if virtualKey = 0x1D && scanCode = 0x7B
        return
    isRepeat := (virtualKey = LastKeyDownVk)
    LastKeyDownVk := virtualKey
    ClearMuhanPending()

    if virtualKey = 0x0D {
        ClearImeTextInput()
        return
    }

    if virtualKey = 0x09 {
        hwnd := WinExist("A")
        if HasLikelyImeText(hwnd)
            MarkImeConversion(hwnd)
        else
            ClearImeTextInput()
    } else if virtualKey = 0x08 {
        DecrementImeTextInput(WinExist("A"))
    } else if virtualKey = 0x20 || virtualKey = 0x1C {
        hwnd := WinExist("A")
        if HasLikelyImeText(hwnd)
            AdvanceImeCancelDepth(hwnd)
    } else if IsTextInputKey(virtualKey) && !IsCommandModifierDown()
        TrackImeTextInput(WinExist("A"), virtualKey, isRepeat)
}

OnPhysicalKeyUp(inputHook, virtualKey, scanCode) {
    global LastKeyDownVk
    if virtualKey = LastKeyDownVk
        LastKeyDownVk := 0
}

TrackImeTextInput(hwnd, virtualKey, isRepeat) {
    global ImeTextInputCount, ImeTextInputHwnd, ImeCancelDepth, ImeBackspaceFocus
    ; リピート中は同一ウィンドウのIME状態が不変なのでクロスプロセス問い合わせを省く
    if !(isRepeat && ImeTextInputHwnd = hwnd && ImeTextInputCount > 0) {
        isDigit := (virtualKey >= 0x30 && virtualKey <= 0x39 && !GetKeyState("Shift", "P"))
            || (virtualKey >= 0x60 && virtualKey <= 0x69)
        if !IME_GetOpenStatusCached(GetFocusedHwnd(hwnd), isDigit)
            return
    }
    if ImeTextInputHwnd != hwnd {
        ImeTextInputCount := 0
        ImeTextInputHwnd := hwnd
    }
    ImeTextInputCount++
    ImeCancelDepth := 1
    ImeBackspaceFocus := 0
}

DecrementImeTextInput(hwnd) {
    global ImeTextInputCount, ImeTextInputHwnd, ImeCancelDepth, ImeBackspaceFocus
    if ImeTextInputHwnd = hwnd && ImeTextInputCount > 0 {
        ImeBackspaceFocus := GetFocusedHwnd(hwnd)
        ImeTextInputCount--
        if ImeTextInputCount = 0
            ImeCancelDepth := 0
    }
}

MarkImeConversion(hwnd) {
    global ImeCancelDepth
    if HasLikelyImeText(hwnd)
        ImeCancelDepth := Max(ImeCancelDepth, 2)
}

AdvanceImeCancelDepth(hwnd) {
    global ImeCancelDepth
    if HasLikelyImeText(hwnd)
        ImeCancelDepth := Min(Max(ImeCancelDepth, 1) + 1, 3)
}

HasLikelyImeText(hwnd) {
    global ImeTextInputCount, ImeTextInputHwnd
    return ImeTextInputHwnd = hwnd && ImeTextInputCount > 0
}

GetImeCancelDepth(hwnd) {
    global ImeCancelDepth
    return HasLikelyImeText(hwnd) ? Max(ImeCancelDepth, 1) : 0
}

ClearImeTextInput() {
    global ImeTextInputCount := 0
    global ImeTextInputHwnd := 0
    global ImeBackspaceFocus := 0
    global ImeCancelDepth := 0
}

IsTextInputKey(virtualKey) {
    return virtualKey = 0x20
        || virtualKey >= 0x30 && virtualKey <= 0x5A
        || virtualKey >= 0x60 && virtualKey <= 0x6F
        || virtualKey >= 0xBA && virtualKey <= 0xE2
}

IsCommandModifierDown() {
    return GetKeyState("Ctrl", "P")
        || GetKeyState("Alt", "P")
        || GetKeyState("LWin", "P")
        || GetKeyState("RWin", "P")
}

IsRemoteDesktopActive(hwnd := 0) {
    global RdpActiveCacheHwnd, RdpActiveCacheValue, RdpActiveCacheTick
    hwnd := hwnd || WinExist("A")
    if !hwnd
        return false
    if RdpActiveCacheHwnd = hwnd && (A_TickCount - RdpActiveCacheTick) < 300
        return RdpActiveCacheValue

    active := false
    try {
        processName := WinGetProcessName("ahk_id " hwnd)
        active := processName = "mstsc.exe"
            || processName = "msrdc.exe"
            || processName = "RdClient.Windows.exe"
    }
    RdpActiveCacheHwnd := hwnd
    RdpActiveCacheValue := active
    RdpActiveCacheTick := A_TickCount
    return active
}

    IsChromiumWindow(hwnd) {
        try return WinGetClass("ahk_id " hwnd) ~= "^Chrome_WidgetWin_[01]$"
        catch TargetError
        return false
    }

CancelImeComposition(focusHwnd) {
    himc := DllCall("imm32\ImmGetContext", "Ptr", focusHwnd, "Ptr")
    if !himc
        return false

    try return DllCall("imm32\ImmNotifyIME"
        , "Ptr", himc
        , "UInt", 0x0015  ; NI_COMPOSITIONSTR
        , "UInt", 0x0004  ; CPS_CANCEL
        , "UInt", 0
        , "Int") != 0
    finally DllCall("imm32\ImmReleaseContext", "Ptr", focusHwnd, "Ptr", himc)
}

GetFocusedHwnd(fallbackHwnd) {
    static threadInfo := Buffer(24 + (A_PtrSize * 6))
    NumPut("UInt", threadInfo.Size, threadInfo)
    if DllCall("user32\GetGUIThreadInfo", "UInt", 0, "Ptr", threadInfo, "Int")
        return NumGet(threadInfo, 8 + A_PtrSize, "Ptr") || fallbackHwnd
    return fallbackHwnd
}

IsImeInputTargetCurrent(hwnd, focus) {
    return WinActive("ahk_id " hwnd) && GetFocusedHwnd(hwnd) = focus
}

CanHandleMuhanKey() {
    hwnd := WinExist("A")
    if !hwnd || IsRemoteDesktopActive(hwnd)
        return false
    focus := GetFocusedHwnd(0)
    ; 取得できない場合もホットキーを無効にし、元の無変換キーを通す。
    return focus && IME_GetOpenStatus(focus, 40) && IsImeInputTargetCurrent(hwnd, focus)
}

HandleMuhanKey() {
    global MuhanPending, MuhanPendingFocus, MuhanActionId, ImeBackspaceFocus
    hwnd := WinExist("A")
    focus := GetFocusedHwnd(0)
    isSecondPress := MuhanPending && MuhanPendingFocus = focus
    ClearMuhanPending()
    actionId := MuhanActionId
    if !hwnd || !focus || IsRemoteDesktopActive(hwnd)
        return
    imeOpen := IME_GetOpenStatus(focus, 40)
    ; IME問い合わせの待機中に入力先や操作番号が変わることがある。
    if !IsMuhanActionCurrent(hwnd, focus, actionId)
        return
    if !imeOpen {
        ; ホットキーの判定から実行までにIMEが閉じた場合は、押下済みのキーを届ける。
        SendEvent "{vk1Dsc07B}"
        return
    }

    afterBackspace := ImeBackspaceFocus = focus
    if isSecondPress || (!afterBackspace && !HasLikelyImeText(hwnd)) {
        ClearImeTextInput()
        IME_SetOpenStatus(focus, 0)
        return
    }

    if afterBackspace {
        ; Backspaceは打鍵数と異なる単位で消すため、無変換がIMEをオフにするか確認する。
        SendEvent "{vk1Dsc07B down}"
        Sleep 30
        SendEvent "{vk1Dsc07B up}"
        if !IsMuhanActionCurrent(hwnd, focus, actionId)
            return
        imeOpen := IME_GetOpenStatus(focus)
        if !IsMuhanActionCurrent(hwnd, focus, actionId)
            return
        if !imeOpen {
            ClearImeTextInput()
            return
        }
        ImeBackspaceFocus := 0
    }

    MuhanPending := true
    MuhanPendingFocus := focus
    SendEvent "{F10}"
}

IsMuhanActionCurrent(hwnd, focus, actionId) {
    global MuhanActionId
    return actionId = MuhanActionId && IsImeInputTargetCurrent(hwnd, focus)
}

LogImeControlError(thrown, mode) {
    details := "mode=" mode " type=" Type(thrown)
    if thrown is Error {
        details .= " message=" thrown.Message " file=" thrown.File " line=" thrown.Line
            . " what=" thrown.What " extra=" thrown.Extra "`nstack:`n" thrown.Stack
    }
    WriteImeControlLog("ERROR", details)
    ; ログを追加するだけで、既定のエラー表示・スレッド終了は変更しない。
    return 0
}

LogImeControlExit(reason, code) {
    WriteImeControlLog("EXIT", "reason=" reason " code=" code)
    return 0
}

WriteImeControlLog(event, details) {
    global ImeControlLogPath
    static writing := false
    if writing
        return
    writing := true
    try {
        DirCreate A_ScriptDir "\logs"
        FileAppend FormatTime(, "yyyy-MM-dd HH:mm:ss") "." Format("{:03}", A_MSec)
            . " pid=" DllCall("GetCurrentProcessId", "UInt") " " event " " details "`n"
            , ImeControlLogPath, "UTF-8"
    } catch Error as logError {
        ; ログ先の書込み失敗を、常駐処理の未処理エラーにしない。
        OutputDebug "IME control log failed: " logError.Message
    } finally {
        writing := false
    }
}

IME_GetOpenStatus(hwnd, timeout := 200) {
    imeWindow := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr")
    if !imeWindow
        return 0
    result := 0
    ok := DllCall("user32\SendMessageTimeoutW"
        , "Ptr", imeWindow
        , "UInt", 0x0283  ; WM_IME_CONTROL
        , "Ptr", 0x0005   ; IMC_GETOPENSTATUS
        , "Ptr", 0
        , "UInt", 0x0003  ; SMTO_BLOCK | SMTO_ABORTIFHUNG
        , "UInt", timeout
        , "Ptr*", &result
        , "Ptr")
    return ok ? result : 0
}

; 連打時のクロスプロセス問い合わせを間引くための短時間キャッシュ
IME_GetOpenStatusCached(hwnd, refreshIfClosed) {
    global ImeStatusCacheHwnd, ImeStatusCacheValue, ImeStatusCacheTick
    ; 数字の打鍵では、IMEをオンにした直後に古いOFFで追跡を飛ばすと無変換で全角のまま確定する。
    if ImeStatusCacheHwnd = hwnd && (A_TickCount - ImeStatusCacheTick) < 400
        && (ImeStatusCacheValue || !refreshIfClosed)
        return ImeStatusCacheValue
    ; 追跡目的の非クリティカル問い合わせなので入力スレッドのブロックを短くする
    status := IME_GetOpenStatus(hwnd, 80)
    ImeStatusCacheHwnd := hwnd
    ImeStatusCacheValue := status
    ImeStatusCacheTick := A_TickCount
    return status
}

IME_SetOpenStatus(hwnd, status) {
    global ImeStatusCacheHwnd, ImeStatusCacheValue, ImeStatusCacheTick
    imeWindow := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr")
    result := 0
    ret := DllCall("user32\SendMessageTimeoutW"
        , "Ptr", imeWindow
        , "UInt", 0x0283  ; WM_IME_CONTROL
        , "Ptr", 0x0006   ; IMC_SETOPENSTATUS
        , "Ptr", status ? 1 : 0
        , "UInt", 0x0003  ; SMTO_BLOCK | SMTO_ABORTIFHUNG
        , "UInt", 200
        , "Ptr*", &result
        , "Ptr")
    ImeStatusCacheHwnd := hwnd
    ImeStatusCacheValue := status ? 1 : 0
    ImeStatusCacheTick := A_TickCount
    return ret
}
