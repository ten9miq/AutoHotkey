#Requires AutoHotkey v2.0+
#SingleInstance Force

; 明示起動時の専用 Edit でだけ自動打鍵する。構文確認用ラッパーはこの前に終了する。
SetTimer(RunProbe, -250)

RunProbe() {
    probe := ImeWidthCommitProbe()
    try {
        report := probe.Run()
        code := 0
    } catch Error as err {
        report := "失敗: " err.Message
        code := 1
    } finally {
        probe.Close()
    }
    FileAppend(report Chr(10), "*", "UTF-8")
    if !A_Args.Length || A_Args[1] != "--check"
        MsgBox(report, "IME英字幅の試験結果")
    ExitApp(code)
}

class ImeWidthCommitProbe {
    __New() {
        this.window := Gui(, "IME 英字幅の専用試験欄")
        this.edit := this.window.AddEdit("w480 r5")
        this.context := 0
        this.interrupted := false
        this.keyboard := InputHook("V I1 L0")
        this.keyboard.KeyOpt("{All}", "N")
        this.keyboard.OnKeyDown := (*) => this.interrupted := true
        this.window.OnEvent("Close", (*) => ExitApp(2))
    }

    Run() {
        SetKeyDelay(20, 20)
        this.window.Show()
        this.edit.Focus()
        Sleep(300)
        this.RequireCurrent()
        this.context := DllCall("imm32\ImmGetContext", "Ptr", this.edit.Hwnd, "Ptr")
        if !this.context
            throw Error("専用欄のIMEコンテキストが取得できません。")
        this.keyboard.Start()
        DllCall("imm32\ImmSetOpenStatus", "Ptr", this.context, "Int", 1)
        DllCall("imm32\ImmSetConversionStatus", "Ptr", this.context, "UInt", 9, "UInt", 0)
        Sleep(100)

        baseline := this.CheckWord(false)
        adjusted := this.CheckWord(true)
        return "IME ON・未確定の観測結果" Chr(10)
            . "補正なし　" baseline Chr(10) . "仮確定と削除あり　" adjusted
    }

    CheckWord(prime) {
        this.RequireCurrent()
        this.edit.Value := ""
        this.Tap("+a")
        this.Tap("{F9}")
        if this.ReadComposition() != "Ａ"
            throw Error("F9後の未確定文字が全角Ａではありません。")
        this.Tap("{Enter}")
        this.RequireState("Ａ", "", "全角Ａの確定")
        if prime
            this.PrimeFromFullwidthCommit()

        this.Tap("+w")
        first := this.ReadComposition()
        this.RequireState("Ａ", prime ? "W" : "Ｗ", "次のShift＋W")
        this.Tap("ord")
        word := this.ReadComposition()
        this.RequireState("Ａ", prime ? "Word" : "Ｗｏｒｄ", "次の単語")
        this.Tap("{Enter}")
        this.RequireState("Ａ" word, "", "最終確定")
        return first " → " word " → " this.edit.Value
    }

    PrimeFromFullwidthCommit() {
        saved := this.edit.Value
        caret := this.EndOfSelection()
        if !(saved ~= "^[Ａ-Ｚａ-ｚ]+$") || caret != StrLen(saved) || this.ReadComposition() != ""
            throw Error("仮入力の前に専用欄の全角確定を照合できません。")
        this.Tap("+x")
        this.Tap("{F10}")
        this.RequireState(saved, "X", "仮の半角X")

        ; 入力欄と同じスレッドで、観測した半角未確定だけを確定する。
        this.RequireCurrent()
        if !DllCall("imm32\ImmNotifyIME", "Ptr", this.context, "UInt", 0x15
            , "UInt", 1, "UInt", 0, "Int")  ; NI_COMPOSITIONSTR, CPS_COMPLETE
            throw Error("IMEが仮文字の確定を受け付けませんでした。")
        Sleep(140)
        this.RequireState(saved "X", "", "仮文字の確定")
        if this.EndOfSelection() != caret + 1
            throw Error("仮文字の位置が変わりました。")
        this.RequireCurrent()
        SendMessage(0xB1, caret, caret + 1, this.edit.Hwnd)  ; EM_SETSEL
        DllCall("user32\SendMessageW", "Ptr", this.edit.Hwnd, "UInt", 0xC2, "Ptr", 0
            , "Str", "", "Ptr")  ; EM_REPLACESEL
        this.RequireState(saved, "", "仮文字の削除")
    }

    Tap(keys) {
        this.RequireCurrent()
        SendEvent(keys)
        Sleep(140)
        this.RequireCurrent()
    }

    RequireCurrent() {
        target := "ahk_id " this.window.Hwnd
        if this.interrupted || !WinActive(target) || ControlGetFocus(target) != this.edit.Hwnd
            throw Error("試験中に実入力またはフォーカス移動がありました。")
    }

    RequireState(text, composition, step) {
        this.RequireCurrent()
        imeOn := DllCall("imm32\ImmGetOpenStatus", "Ptr", this.context, "Int")
        if !imeOn || this.edit.Value !== text || this.ReadComposition() !== composition
            throw Error(step "で期待した本文・未確定文字・IME状態を取得できません。")
    }

    ReadComposition() {
        contents := Buffer(128)
        size := DllCall("imm32\ImmGetCompositionStringW", "Ptr", this.context, "UInt", 8
            , "Ptr", contents, "UInt", contents.Size, "Int")  ; GCS_COMPSTR
        return size > 0 ? StrGet(contents, size // 2, "UTF-16") : ""
    }

    EndOfSelection() {
        positions := Buffer(8)
        DllCall("user32\SendMessageW", "Ptr", this.edit.Hwnd, "UInt", 0xB0, "Ptr", positions.Ptr
            , "Ptr", positions.Ptr + 4, "Ptr")  ; EM_GETSEL
        start := NumGet(positions, 0, "UInt")
        end := NumGet(positions, 4, "UInt")
        return start = end ? end : -1
    }

    Close() {
        this.keyboard.Stop()
        if this.context
            DllCall("imm32\ImmReleaseContext", "Ptr", this.edit.Hwnd, "Ptr", this.context)
        this.window.Destroy()
    }
}
