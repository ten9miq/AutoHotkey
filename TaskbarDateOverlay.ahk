#Requires AutoHotkey v2.0
#SingleInstance Force
#Include "lib\UIAv2.ahk"
Persistent

A_IconTip := "タスクバーの日付表示"
try TraySetIcon(A_ScriptDir "\tray-icons\taskbar-date.ico")
A_TrayMenu.Add("日付画像を再送", ResendDateImages)

; ===== 設定 =====
DATE_FORMAT := "yy/MM/dd(ddd)"
OUTLINE_PIXELS := 0   ; 文字の周囲に付ける反対色の縁取り（物理ピクセル）
MAX_FONT_SIZE := 10    ; 拡大率100%時のポイント数。領域に合わせて縮小する。
MIN_FONT_SIZE := 8     ; 読めないほど小さくしない。
DATE_WIDTH := 120     ; 拡大率100%時の表示幅
CLOCK_GAP := 4        ; 時計の左隣との間隔
DATE_X_OFFSET := 36   ; 現在の左隣位置から右へずらす距離（拡大率100%時）

; 既定のシステムDPI対応では、DPIが異なるモニターの座標が仮想化され、
; 画面からの色の取得位置とずれる。GUI作成前に物理ピクセル座標へ統一する。
if !DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
    && !DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr")
    throw OSError(A_LastError, -1, "SetThreadDpiAwarenessContext")

StartGdiplus()
DateOverlays := Map()
DisplayChangeGeneration := 0
Thread "Interrupt", 0
OnMessage(0x007E, ScheduleDisplayRefresh) ; WM_DISPLAYCHANGE
OnMessage(0x0219, OnDeviceChange) ; WM_DEVICECHANGE
SetTimer(RefreshDateOverlays, -1)

ScheduleDisplayRefresh(*) {
    global DisplayChangeGeneration

    DisplayChangeGeneration += 1
    SetTimer(RefreshDateOverlays, -150)
}

OnDeviceChange(event, *) {
    ; DBT_DEVNODES_CHANGED / DBT_CONFIGCHANGED。解像度が同じ再接続にも対応する。
    if (event = 0x0007 || event = 0x0018)
        ScheduleDisplayRefresh()
}

ResendDateImages(*) {
    global DateOverlays
    for , overlay in DateOverlays
        overlay.RenderKey := ""
}

RefreshDateOverlays() {
    global DateOverlays, DisplayChangeGeneration
    static previousGeneration := 0, previousLayout := ""

    generation := DisplayChangeGeneration
    try {
        layout := ""
        ; 構成変更中はモニターの列挙が途中で失敗し得る。次の更新で再取得する。
        try layout := GetDisplayLayout()
        displayChanged := generation != previousGeneration || (layout != "" && layout != previousLayout)
        if displayChanged {
            for , overlay in DateOverlays
                overlay.Clock := 0
        }
        previousGeneration := generation
        if layout != ""
            previousLayout := layout

        UpdateDate(displayChanged)
    } finally {
        ; 更新中に来た通知は処理済みにせず、終了後に短い間隔で再試行する。
        SetTimer(RefreshDateOverlays, -1000)
        if DisplayChangeGeneration != generation
            SetTimer(RefreshDateOverlays, -150)
    }
}

GetDisplayLayout() {
    layout := MonitorGetPrimary()
    Loop MonitorGetCount() {
        MonitorGet(A_Index, &left, &top, &right, &bottom)
        layout .= "|" MonitorGetName(A_Index) ":" left "," top "," right "," bottom
    }
    return layout
}

UpdateDate(displayChanged) {
    global DateOverlays, DATE_FORMAT, DATE_WIDTH, CLOCK_GAP, DATE_X_OFFSET

    taskbars := []
    for className in ["Shell_TrayWnd", "Shell_SecondaryTrayWnd"] {
        ; クイック設定を開くと、存在するタスクバーがWinGetListの列挙から外れる。
        hwnd := 0
        while hwnd := DllCall("FindWindowEx", "ptr", 0, "ptr", hwnd, "str", className, "ptr", 0, "ptr") {
            if DllCall("IsWindowVisible", "ptr", hwnd)
                taskbars.Push(hwnd)
        }
    }

    seen := Map()
    date := FormatTime(A_Now, DATE_FORMAT)
    for taskbar in taskbars {
        try {
            WinGetPos(&tx, &ty, &tw, &th, taskbar)
            dpi := DllCall("GetDpiForWindow", "ptr", taskbar, "uint")
            isMainTaskbar := WinGetClass(taskbar) = "Shell_TrayWnd"
        } catch TargetError {
            continue
        }
        if (tw < 200 || th < 18 || !dpi)
            continue

        seen[taskbar] := true
        if !DateOverlays.Has(taskbar)
            DateOverlays[taskbar] := CreateDateOverlay()
        overlay := DateOverlays[taskbar]

        taskbarLayout := tx "," ty "," tw "," th "," dpi
        if overlay.TaskbarLayout != taskbarLayout {
            overlay.Clock := 0
            overlay.TaskbarLayout := taskbarLayout
        }
        clockRect := GetClockRect(taskbar, overlay)
        ; 時計が取得できない場合は誤った場所へ表示せず、次回再検出する。
        if !clockRect || clockRect.w <= 0 || clockRect.h <= 0
            || clockRect.x < tx || clockRect.y < ty
            || clockRect.x + clockRect.w > tx + tw
            || clockRect.y + clockRect.h > ty + th {
            overlay.Clock := 0
            overlay.Window.Hide()
            overlay.Bounds := 0
            continue
        }

        gap := Round(CLOCK_GAP * dpi / 96)
        overlayWidth := Min(Round(DATE_WIDTH * dpi / 96), Floor(clockRect.x - tx) - gap)
        ; 表示領域の高さはタスクバーの下半分に合わせる。
        overlayHeight := th - Floor(th / 2)
        if (overlayWidth < 1 || overlayHeight < 1
            || !FitDateText(overlay, date, overlayWidth, overlayHeight, dpi)) {
            overlay.Window.Hide()
            overlay.Bounds := 0
            continue
        }

        x := Round(clockRect.x) - gap - overlayWidth + Round(DATE_X_OFFSET * dpi / 96)
        x := Max(tx, Min(x, tx + tw - overlayWidth))
        y := isMainTaskbar ? ty + Floor(th / 2)
            : ty + Floor((th - overlay.TextHeight) / 2) - (overlayHeight - overlay.TextHeight)

        inset := Max(2, Round(4 * dpi / 96))
        luminance := MeasureTaskbarLuminance(taskbar, x, overlayWidth,
            ty + inset, Min(ty + 2 * inset, y - 2), overlay.Bounds)
        if (luminance >= 0)
            overlay.SampledTextColor := SelectDateTextColor(luminance, overlay.SampledTextColor)
        textColor := overlay.SampledTextColor = "" ? GetSystemDateTextColor() : overlay.SampledTextColor
        overlay.TextColor := textColor

        renderKey := overlay.LayoutKey "|" textColor
        if (overlay.RenderKey != renderKey) {
            RenderDateOverlay(overlay, overlayWidth, overlayHeight)
            overlay.RenderKey := renderKey
        } else {
            ; Meetの画面共有後などに、表示中の画像が白い矩形へ置き換わり、再送するまで戻らない。
            ; 発生時の通知がないため、保持した画像を毎回送り直す（再描画はしない）。
            ; 失敗しても直前の画像が残るので次回に任せる。
            try PresentDateImage(overlay.Window.Hwnd, overlay.Image)
        }
        bounds := overlay.Bounds
        if displayChanged || !bounds || bounds.left != x || bounds.top != y
            || bounds.right != x + overlayWidth || bounds.bottom != y + overlayHeight
            || !DllCall("IsWindowVisible", "ptr", overlay.Window.Hwnd) {
            overlay.Window.Show("x" x " y" y " w" overlayWidth " h" overlayHeight " NoActivate")
            overlay.Bounds := {left: x, top: y, right: x + overlayWidth, bottom: y + overlayHeight}
        }
        BringOverlayToFrontIfNeeded(overlay.Window.Hwnd, taskbar)
    }

    removed := []
    for taskbar, overlay in DateOverlays {
        if !seen.Has(taskbar) {
            overlay.Window.Destroy()
            ReleaseDateImage(overlay.Image)
            removed.Push(taskbar)
        }
    }
    for taskbar in removed
        DateOverlays.Delete(taskbar)
}

BringOverlayToFrontIfNeeded(overlayHwnd, taskbar) {
    ; GW_HWNDPREV=3。走査中に順序が変わることがあるため、同じ HWND に戻ったら次回に任せる。
    hwnd := overlayHwnd
    visited := Map(hwnd, true)
    while hwnd := DllCall("GetWindow", "ptr", hwnd, "uint", 3, "ptr") {
        if visited.Has(hwnd)
            return
        if hwnd = taskbar {
            ; HWND_TOPMOST=-1, SWP_NOSIZE|SWP_NOMOVE|SWP_NOACTIVATE=0x13
            if !DllCall("SetWindowPos", "ptr", overlayHwnd, "ptr", -1,
                "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x13)
                throw OSError(A_LastError, -1, "SetWindowPos")
            return
        }
        visited[hwnd] := true
    }
}

MeasureTaskbarLuminance(taskbar, left, width, top, bottom, overlayBounds) {
    if (bottom < top)
        return -1
    screenDC := DllCall("GetDC", "ptr", 0, "ptr")
    if !screenDC
        return -1
    memoryDC := 0, bitmap := 0, oldBitmap := 0
    samples := ""
    count := 0
    try {
        ; 画面の小領域を一度だけコピーし、各点はメモリーから取得する。
        height := bottom - top + 1
        info := Buffer(40, 0)
        NumPut("uint", 40, "int", width, "int", -height, "ushort", 1, "ushort", 32, info)
        memoryDC := DllCall("gdi32\CreateCompatibleDC", "ptr", screenDC, "ptr")
        if !memoryDC
            return -1
        bitmap := DllCall("gdi32\CreateDIBSection", "ptr", screenDC, "ptr", info, "uint", 0,
            "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
        if !bitmap
            return -1
        oldBitmap := DllCall("gdi32\SelectObject", "ptr", memoryDC, "ptr", bitmap, "ptr")
        if !oldBitmap || !DllCall("gdi32\BitBlt", "ptr", memoryDC, "int", 0, "int", 0,
            "int", width, "int", height, "ptr", screenDC, "int", left, "int", top, "uint", 0x00CC0020)
            || !DllCall("gdi32\GdiFlush", "int")
            return -1

        ; 日付より上の2行を採取し、以前の日付位置やタスクバーを覆うウィンドウを除く。
        for y in (top = bottom ? [top] : [top, bottom]) {
            for offset in [1, 3, 5, 7, 9] {
                x := left + Floor(width * offset / 10)
                if overlayBounds && x >= overlayBounds.left && x < overlayBounds.right
                    && y >= overlayBounds.top && y < overlayBounds.bottom
                    continue
                point := (x & 0xFFFFFFFF) | (y << 32)
                hwnd := DllCall("WindowFromPoint", "int64", point, "ptr")
                if !hwnd || DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr") != taskbar
                    continue
                color := NumGet(bits + ((y - top) * width + x - left) * 4, "uint")
                samples .= "`n" RelativeLuminance(color)
                count += 1
            }
        }
    } finally {
        if oldBitmap
            DllCall("gdi32\SelectObject", "ptr", memoryDC, "ptr", oldBitmap)
        if bitmap
            DllCall("gdi32\DeleteObject", "ptr", bitmap)
        if memoryDC
            DllCall("gdi32\DeleteDC", "ptr", memoryDC)
        DllCall("ReleaseDC", "ptr", 0, "ptr", screenDC)
    }
    if (count < 3)
        return -1
    sorted := StrSplit(Sort(SubStr(samples, 2), "N"), "`n")
    return (sorted[(count + 1) // 2] + sorted[count // 2 + 1]) / 2
}

RelativeLuminance(color) {
    ; 32bit DIBのBGRXからsRGBの各成分を直線化して重み付けする。
    return 0.2126 * LinearColorChannel((color >> 16) & 0xFF)
        + 0.7152 * LinearColorChannel((color >> 8) & 0xFF)
        + 0.0722 * LinearColorChannel(color & 0xFF)
}

LinearColorChannel(channel) {
    srgb := channel / 255
    return srgb <= 0.04045 ? srgb / 12.92 : ((srgb + 0.055) / 1.055) ** 2.4
}

SelectDateTextColor(luminance, previous) {
    ; 白と黒のコントラストが等しい輝度は約0.179。境界付近は直前の色を維持する。
    threshold := previous = 0xFFFFFF ? 0.183 : previous = 0x000000 ? 0.175 : 0.179
    return luminance >= threshold ? 0x000000 : 0xFFFFFF
}

GetSystemDateTextColor() {
    light := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
        "SystemUsesLightTheme", 1)
    return light ? 0x000000 : 0xFFFFFF
}

GetClockRect(taskbar, overlay) {
    try {
        if overlay.Clock
            return overlay.Clock.Location
    } catch {
        ; UIA要素が無効になった場合は取得し直す。
        overlay.Clock := 0
    }

    try {
        root := UIA.ElementFromHandle(taskbar)
        for element in root.FindElements({ClassName: "SystemTray.AccentButton"}) {
            ; 実機の時計には専用HWNDがなく、SystemTrayIconも他のボタンと共通。
            ; 現在の日本語環境と英語環境の時計ラベルで識別する。
            if RegExMatch(element.Name, "^(時計|Clock)(?:\s|$)") {
                location := element.Location
                overlay.Clock := element
                return location
            }
        }
    }
    return 0
}

FitDateText(overlay, date, availableWidth, availableHeight, dpi) {
    global MAX_FONT_SIZE, MIN_FONT_SIZE, OUTLINE_PIXELS

    layoutKey := date "|" availableWidth "|" availableHeight "|" dpi
    if (overlay.LayoutKey = layoutKey)
        return overlay.Fits

    overlay.Text.Value := date
    overlay.LayoutKey := layoutKey
    overlay.Fits := false
    pointSize := MAX_FONT_SIZE
    while (pointSize >= MIN_FONT_SIZE) {
        ; AHKのフォントはシステムDPIで換算されるため、対象DPIに補正する。
        overlay.Text.SetFont("s" (pointSize * dpi / A_ScreenDPI) " w400")
        textSize := MeasureDateText(overlay.Text, date)
        textSize.w += OUTLINE_PIXELS * 2
        textSize.h += OUTLINE_PIXELS * 2
        if (textSize.w <= availableWidth && textSize.h <= availableHeight) {
            overlay.FontSize := pointSize
            overlay.TextWidth := textSize.w
            overlay.TextHeight := textSize.h
            overlay.Fits := true
            break
        }
        pointSize -= 0.25
    }
    return overlay.Fits
}

MeasureDateText(control, value) {
    hdc := DllCall("GetDC", "ptr", control.Hwnd, "ptr")
    if !hdc
        throw OSError()
    oldFont := 0
    try {
        font := SendMessage(0x31, 0, 0, , control.Hwnd) ; WM_GETFONT
        oldFont := DllCall("gdi32\SelectObject", "ptr", hdc, "ptr", font, "ptr")
        size := Buffer(8, 0)
        if !DllCall("gdi32\GetTextExtentPoint32W", "ptr", hdc, "str", value,
            "int", StrLen(value), "ptr", size)
            throw OSError()
        return {w: NumGet(size, 0, "int"), h: NumGet(size, 4, "int")}
    } finally {
        if oldFont
            DllCall("gdi32\SelectObject", "ptr", hdc, "ptr", oldFont)
        DllCall("ReleaseDC", "ptr", control.Hwnd, "ptr", hdc)
    }
}

RenderDateOverlay(overlay, width, height) {
    image := CreateDateImage(width, height)
    try {
        PaintDateBitmap(overlay.Text, image.DC, image.Bits, width, height, overlay.TextColor)
        PresentDateImage(overlay.Window.Hwnd, image)
    } catch as e {
        ReleaseDateImage(image)
        throw e
    }
    ; 毎秒の再送で再描画しないよう、表示した画像を次の描画まで保持する。
    ReleaseDateImage(overlay.Image)
    overlay.Image := image
}

CreateDateImage(width, height) {
    image := {DC: 0, Bitmap: 0, OldBitmap: 0, Bits: 0, Width: width, Height: height}
    try {
        image.DC := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
        if !image.DC
            throw OSError()
        info := Buffer(40, 0)
        NumPut("uint", 40, "int", width, "int", -height, "ushort", 1, "ushort", 32, info)
        image.Bitmap := DllCall("gdi32\CreateDIBSection", "ptr", image.DC, "ptr", info, "uint", 0,
            "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
        if !image.Bitmap
            throw OSError()
        image.Bits := bits
        image.OldBitmap := DllCall("gdi32\SelectObject", "ptr", image.DC, "ptr", image.Bitmap, "ptr")
        if !image.OldBitmap
            throw OSError()
    } catch as e {
        ReleaseDateImage(image)
        throw e
    }
    return image
}

ReleaseDateImage(image) {
    if !image
        return
    if image.OldBitmap
        DllCall("gdi32\SelectObject", "ptr", image.DC, "ptr", image.OldBitmap)
    if image.Bitmap
        DllCall("gdi32\DeleteObject", "ptr", image.Bitmap)
    if image.DC
        DllCall("gdi32\DeleteDC", "ptr", image.DC)
}

PresentDateImage(hwnd, image) {
    ; AC_SRC_ALPHAを使い、輪郭も背景に自然に溶け込む半透明画素にする。
    size := Buffer(8, 0), origin := Buffer(8, 0), blend := Buffer(4, 0)
    NumPut("int", image.Width, "int", image.Height, size)
    NumPut("uint", 0x01FF0000, blend)
    if !DllCall("UpdateLayeredWindow", "ptr", hwnd, "ptr", 0,
        "ptr", 0, "ptr", size, "ptr", image.DC, "ptr", origin,
        "uint", 0, "ptr", blend, "uint", 2)
        throw OSError(A_LastError, -1, "UpdateLayeredWindow")
}

PaintDateBitmap(control, hdc, bits, width, height, textColor) {
    global OUTLINE_PIXELS

    ; GDIのヒンティング付き字形は既存時計より太く見える。実画面の時計と照合した結果、
    ; GDI+のアンチエイリアス（ヒンティングなし）と黒の不透明度0xE4が最も近かった。
    bitmap := 0, graphics := 0, font := 0, format := 0
    try {
        ; PixelFormat32bppPARGB=0xE200B。DIBへ直接premultiplied BGRAで描く。
        CheckGdiplus(DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", width, "int", height,
            "int", width * 4, "int", 0xE200B, "ptr", bits, "ptr*", &bitmap, "int"), "GdipCreateBitmapFromScan0")
        CheckGdiplus(DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", bitmap,
            "ptr*", &graphics, "int"), "GdipGetImageGraphicsContext")
        CheckGdiplus(DllCall("gdiplus\GdipGraphicsClear", "ptr", graphics, "uint", 0, "int"),
            "GdipGraphicsClear")
        value := control.Value
        if (value = "")
            return
        CheckGdiplus(DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", graphics, "int", 4, "int"),
            "GdipSetTextRenderingHint") ; TextRenderingHintAntiAlias
        logFont := Buffer(92, 0)
        if !DllCall("gdi32\GetObjectW", "ptr", SendMessage(0x31, 0, 0, , control.Hwnd), ; WM_GETFONT
            "int", logFont.Size, "ptr", logFont)
            throw OSError()
        CheckGdiplus(DllCall("gdiplus\GdipCreateFontFromLogfontW", "ptr", hdc, "ptr", logFont,
            "ptr*", &font, "int"), "GdipCreateFontFromLogfontW")
        ; GenericTypographicは共有オブジェクトのため、複製を使って破棄する。
        CheckGdiplus(DllCall("gdiplus\GdipStringFormatGetGenericTypographic", "ptr*", &generic := 0,
            "int"), "GdipStringFormatGetGenericTypographic")
        CheckGdiplus(DllCall("gdiplus\GdipCloneStringFormat", "ptr", generic, "ptr*", &format, "int"),
            "GdipCloneStringFormat")
        layout := Buffer(16, 0), bounds := Buffer(16, 0)
        CheckGdiplus(DllCall("gdiplus\GdipMeasureString", "ptr", graphics, "str", value, "int", -1,
            "ptr", font, "ptr", layout, "ptr", format, "ptr", bounds, "ptr", 0, "ptr", 0, "int"),
            "GdipMeasureString")
        x := Floor((width - NumGet(bounds, 8, "float")) / 2)
        y := height - Ceil(NumGet(bounds, 12, "float")) - OUTLINE_PIXELS
        if (OUTLINE_PIXELS > 0) {
            outlineColor := 0xFF000000 | (textColor ^ 0xFFFFFF)
            for offset in [[-1,-1], [0,-1], [1,-1], [-1,0], [1,0], [-1,1], [0,1], [1,1]]
                DrawGdiplusString(graphics, value, font, format,
                    x + offset[1] * OUTLINE_PIXELS, y + offset[2] * OUTLINE_PIXELS, outlineColor)
        }
        ; Windows 11の時計文字と同じく、黒は約89%、白は不透明にする。
        DrawGdiplusString(graphics, value, font, format, x, y,
            textColor = 0x000000 ? 0xE4000000 : 0xFF000000 | textColor)
        CheckGdiplus(DllCall("gdiplus\GdipFlush", "ptr", graphics, "int", 1, "int"), "GdipFlush")
    } finally {
        if format
            DllCall("gdiplus\GdipDeleteStringFormat", "ptr", format)
        if font
            DllCall("gdiplus\GdipDeleteFont", "ptr", font)
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "ptr", graphics)
        if bitmap
            DllCall("gdiplus\GdipDisposeImage", "ptr", bitmap)
    }
}

DrawGdiplusString(graphics, value, font, format, x, y, argb) {
    brush := 0
    CheckGdiplus(DllCall("gdiplus\GdipCreateSolidFill", "uint", argb, "ptr*", &brush, "int"),
        "GdipCreateSolidFill")
    try {
        rect := Buffer(16, 0)
        NumPut("float", x, "float", y, rect)
        CheckGdiplus(DllCall("gdiplus\GdipDrawString", "ptr", graphics, "str", value, "int", -1,
            "ptr", font, "ptr", rect, "ptr", format, "ptr", brush, "int"), "GdipDrawString")
    } finally {
        DllCall("gdiplus\GdipDeleteBrush", "ptr", brush)
    }
}

StartGdiplus() {
    ; GDI+の状態を保持するため、終了までDLLを読み込んだままにする。
    if !DllCall("LoadLibrary", "str", "gdiplus", "ptr")
        throw OSError(A_LastError, -1, "LoadLibrary gdiplus")
    input := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
    NumPut("uint", 1, input)
    token := 0
    CheckGdiplus(DllCall("gdiplus\GdiplusStartup", "ptr*", &token, "ptr", input, "ptr", 0, "int"),
        "GdiplusStartup")
    OnExit((*) => (DllCall("gdiplus\GdiplusShutdown", "ptr", token), 0))
}

CheckGdiplus(status, operation) {
    if status
        throw Error(operation " failed with GDI+ status " status, -2)
}

CreateDateOverlay() {
    global MAX_FONT_SIZE

    ; LAYERED + TRANSPARENTで文字部分も含めてクリックを背後へ通す。
    ; WS_EX_LAYERED=0x80000 / WS_EX_TRANSPARENT=0x20 / WS_EX_NOACTIVATE=0x08000000
    ; Explorer を所有者にすると、別プロセスの入力キューが結合してしまう。
    window := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08080020 -DPIScale",
        "TaskbarDateOverlay")
    window.MarginX := 0
    window.MarginY := 0
    window.SetFont("s" MAX_FONT_SIZE " w400", "Segoe UI")
    ; フォントの設定・計測用。表示はアルファ付きビットマップで行う。
    text := window.AddText("Hidden vOutlinedDate x0 y0 w1 h1", "")
    return {Window: window, Text: text, Clock: 0, TaskbarLayout: "", LayoutKey: "", RenderKey: "", Fits: false,
        FontSize: 0, TextWidth: 0, TextHeight: 0, TextColor: 0,
        SampledTextColor: "", Bounds: 0, Image: 0}
}
