#Requires AutoHotkey v2.0
#SingleInstance Force

A_IconTip := "REALFORCE WBT2 キー割り当て"
try TraySetIcon(A_ScriptDir "\tray-icons\realforce-keys.ico")

bravePath := '"C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe"'

; RealForce Fn+F1: ブラウザ
>+F1:: Run(bravePath)

; RealForce Fn+F2: メール
>+F2::Run "mailto:"
; RealForce Fn+F3: 電卓
>+F3::LaunchCalculator()
; 戻る
$>!Left::Click "X1"
; 進む
$>!Right::Click "X2"

; ブラウザと表計算アプリではHID-RemapperのCtrl+PageUp/Downをそのまま通す。
; それ以外ではCtrl+PageDown -> Ctrl+Tab、Ctrl+PageUp -> Ctrl+Shift+Tabに変換する。
global gTabPageNavigationExecutables := Map(
    "chrome.exe", true,
    "brave.exe", true,
    "msedge.exe", true,
    "firefox.exe", true,
    "vivaldi.exe", true,
    "opera.exe", true,
    "floorp.exe", true,
    "librewolf.exe", true,
    "waterfox.exe", true,
    "zen.exe", true,
    "excel.exe", true,          ; Microsoft Excel
    "et.exe", true,             ; WPS Spreadsheets
    "desktopeditors.exe", true, ; ONLYOFFICE Desktop Editors
    "planmaker.exe", true,      ; SoftMaker / FreeOffice PlanMaker
    "scalc.exe", true           ; LibreOffice Calc launcher
)

#HotIf !IsTabPageNavigationTarget()
$^PgDn::SendInput "^{Tab}"
$^+PgDn::SendInput "^{Tab}"
$^PgUp::SendInput "^+{Tab}"
$^+PgUp::SendInput "^+{Tab}"
#HotIf

; Googleスプレッドシートのシート移動はAlt+Up/Downに変わり、ブラウザは
; Ctrl+Shift+PageUp/Downをタブ移動に使う。スプレッドシート表示中だけシート移動へ変換する。
#HotIf IsGoogleSheetsActive()
$^+PgUp::SendInput "!{Up}"
$^+PgDn::SendInput "!{Down}"
#HotIf

IsTabPageNavigationTarget() {
    global gTabPageNavigationExecutables

    try exe := StrLower(WinGetProcessName("A"))
    catch
        return false

    if (gTabPageNavigationExecutables.Has(exe))
        return true

    ; LibreOffice / Apache OpenOffice は複数アプリでプロセスを共有するため、
    ; Calcのウィンドウタイトルの場合だけ対象にする。
    if (exe = "soffice.bin" || exe = "soffice.exe") {
        try title := WinGetTitle("A")
        catch
            return false

        return RegExMatch(title, "i)(LibreOffice|OpenOffice).*Calc|Calc.*(LibreOffice|OpenOffice)") != 0
    }

    return false
}

IsGoogleSheetsActive(winTitle := "A") {
    global gTabPageNavigationExecutables

    try {
        exe := StrLower(WinGetProcessName(winTitle))
        title := WinGetTitle(winTitle)
    } catch {
        return false
    }

    if (!gTabPageNavigationExecutables.Has(exe))
        return false

    ; 例: "名前 - Google スプレッドシート - Google Chrome"
    return RegExMatch(title, "i)\s-\sGoogle (スプレッドシート|Sheets)(\s-\s|$)") != 0
}

LaunchCalculator() {
    Run "calc.exe"

    ; 電卓のウィンドウが作られてから前面に出す。
    if hwnd := WinWait("ahk_exe CalculatorApp.exe",, 5)
        WinActivate(hwnd)
}
