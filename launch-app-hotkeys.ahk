; AutoHotkey v2.0
; Explorer's .lnk hotkey path is intentionally bypassed.

#Requires AutoHotkey v2.0
#SingleInstance Force

A_IconTip := "アプリ起動ショートカット（Brave・サクラエディタ）"
try TraySetIcon(A_ScriptDir "\tray-icons\app-launcher.ico")

bravePath := '"C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe"'
; bravePath := '"C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe" --disable-renderer-accessibility'
;bravePath := '"C:\Program Files\Google\Chrome\Application\chrome.exe"'
sakuraPath := '"C:\Program Files (x86)\sakura\sakura.exe"'

^!+w::Run(bravePath)
^!+q::Run(sakuraPath)