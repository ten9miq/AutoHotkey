---
type: investigation
status: current
summary: "日付GUIはAlwaysOnTopでもタスクバーの裏へ回るため、各タスクバーの検出とSetWindowPosによる順序更新が必要"
tags: "taskbar, overlay, z-order, multi-monitor, DPI"
paths: "TaskbarDateOverlay.ahk"
last_verified: "2026-10-26"
verified_commit: ""
freshness: version-sensitive
---

# タスクバーの日付オーバーレイが見えない場合

## 確認した原因と対応

`+AlwaysOnTop` を指定した可視GUIでも、同じ最前面グループにあるタスクバーより後ろに並ぶ場合がある。2026-10-26の実機では、元GUIは日付テキストと正常な座標を持っていたが、`WinGetList()` の順序で `Shell_TrayWnd` より後ろだった。

`TaskbarDateOverlay.ahk` の `UpdateDate()` はGUIの表示後に `SetWindowPos(HWND_TOPMOST, SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)` を呼び、フォーカスを移さず手前へ戻す。位置だけの更新や起動時のAlwaysOnTop指定では、この順序の維持を保証しない。

複数モニターでは、メインの `Shell_TrayWnd` だけでなく `Shell_SecondaryTrayWnd` も列挙し、タスクバーのHWNDごとにGUIを保持する。これらのExplorerウィンドウクラスはOS更新後に再確認する。

現行版は `FindWindowEx` でタスクバーを列挙し、表示中のタスクバーを日付GUIの所有者に設定する。クイック設定を開いた際のタスクバー検出と、所有者より前面の表示順を維持する。GUI作成前に `SetThreadDpiAwarenessContext` でモニター単位のDPI認識を設定し、座標と背景の採取位置を物理ピクセルにそろえる。

## 検証の境界

AutoHotkey v2.0.28、4モニター、各タスクバーDPI 144の実機で、短時間終了するIncludeラッパーと再読み込み後の本体を確認した。左端に配置する初版では、4個のGUIが各タスクバー内にあり、前面順序、180x36のサイズ、日付文字列の存在、WM_NULLへの応答を確認した。反復更新でサイズが変わらないことも確認した。

これは目視による文字の可読性、アイコンとの重なり、クリック透過の実入力テストを証明しない。異なるDPIの混在、モニター切断、Explorer再起動、全画面、自動非表示の実操作は別途確認が必要。

## 時計の検出と文字サイズ

同日の時計上段対応では、専用の時計HWNDはなく、UIAの時計ボタンを利用した。現在の実機ではClassNameが `SystemTray.AccentButton`、AutomationIdが `SystemTrayIcon` だが、両方とも他の通知領域ボタンと共通だった。そのため、ClassNameで候補を絞り、Nameの先頭 `時計` / `Clock` で識別する。その他の表示言語では検出条件の調整が必要。

4台の時計ボタンは110x48ピクセルだった。時刻テキストそのものは子要素もTextPatternも公開していないため、`GetClockRect()` はボタン全体の矩形を取得する。上1/4に配置する前版では高さが12ピクセルとなり、可読性が不足したため、現在は時計の左隣の下半分に配置する。

`FitDateText()` は実際に設定したフォントを `GetTextExtentPoint32W` で測り、幅と高さが収まるまで0.25ポイント刻みで縮小する。DPI・日付・領域が変わった場合だけ再計測する。実機の領域100x12ピクセルでは、日付文字列の実測43x12、5.25ポイントに収まることをIncludeラッパーで確認した。背景色の透過設定も確認した。

- [Microsoft: GetTextExtentPoint32W](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-gettextextentpoint32w): 選択中のフォントによる文字列の幅と高さを取得する。確認日: 2026-10-26。

## 時計左隣の下半分とクリック透過

現在は `DATE_WIDTH` と `CLOCK_GAP` で時計左隣の幅と間隔を定め、タスクバー下半分を使う。縁取り追加前の4台では領域180x24ピクセル、日付の実測73x21ピクセル、8.25ポイントとなった。文字サイズの下限を8ポイントに上げ、以前の4ポイントまでの縮小は行わない。

初期の白字と1物理ピクセルの黒い縁取りでは、旧版の `WM_DRAWITEM` 描画で8.25ポイント、縁取り込み79x23ピクセルに収まった。現行版はGDI+で文字をアルファ付きビットマップに描き、`UpdateLayeredWindow` で表示する。縁取り幅は既定で0で、幅を指定すると文字と反対の色を周囲8方向に描き、測定値にも余白を含める。`DATE_X_OFFSET` は拡大率100%時の右方向への移動量で、150%では設定値の1.5倍の物理ピクセル数になる。

GUIの `WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE` を明示する。レイヤードウィンドウとTRANSPARENTの組合せは、透過背景だけでなく文字部分を含むマウスイベントを背後へ通す。`WS_EX_TRANSPARENT` の描画順序に関する一般説明だけでクリック透過を判断しない。

短時間終了ラッパーで4台分のサイズ、下半分への配置、時計左隣への配置、文字の収まりを確認した。各GUIの文字中央付近3点で `WindowFromPoint` と `GetAncestor(GA_ROOT)` を使い、対応するタスクバーがヒットテスト先になることを確認した。再読み込み後の本体でも4個のGUIの中央が背後のタスクバーへ通ることを確認した。これは実際にアイコンをクリックして起動した確認とは区別する。

- [Microsoft: Layered Windows](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features#layered-windows): WS_EX_TRANSPARENT付きレイヤードウィンドウのマウスイベントは背後へ渡される。確認日: 2026-10-26。

## タスクバーの背景に応じた文字色

`UpdateDate()` は1秒ごとに、日付の上の細い帯から各タスクバーの背景を測る。`MeasureTaskbarLuminance()` は `WindowFromPoint` と `GetAncestor(GA_ROOT)` でタスクバー以外のウィンドウを除外する。日付GUIはクリックを透過するため、ヒットテストだけでは自分の文字を除外できない。以前表示した日付GUIの矩形も採取対象から外す。

画面の `GetPixel` を点ごとに呼んだ場合は実機で1本あたり約150～170msかかった。細い帯を `BitBlt` で一度だけメモリー上のDIBへ取り込み、そこから各点を読んだ場合、4本での同じ測定は1本あたり約0～16msだった。相対輝度の中央値で白黒を選び、境界付近では直前の色を維持する。測定できないときは直前の測定結果を使い、初回の測定前はWindowsのシステム配色を使う。日付、表示領域、DPI、文字色のいずれかが変わったときに描画用のビットマップを更新する。

2026-11-29に、4台の実機タスクバー（各DPI 144）で背景値の取得と白文字の選択を確認した。一時ウィンドウの背景を暗色から明色に変え、白から黒への選択と、覆われた点や既存の日付GUI矩形の除外を確認した。白黒それぞれの描画はメモリー上のDIBで確認した。Windowsのテーマ変更やタスクバーの自動非表示は実操作していない。

- [Microsoft: BitBlt](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-bitblt): 指定した矩形を別のデバイスコンテキストへ転送する。確認日: 2026-11-29。
- [Microsoft: Windowsの配色設定](https://learn.microsoft.com/en-us/windows/apps/develop/settings/settings-common#personalization---colors): アプリ配色とシステム配色のレジストリ値は別々。確認日: 2026-11-29。
- [W3C: 相対輝度とコントラスト](https://www.w3.org/WAI/WCAG21/Understanding/contrast-minimum.html): sRGBの相対輝度と白黒のコントラストの計算。確認日: 2026-11-29。

2026-12-02に、クイック設定を開いたまま更新しても4台の日付GUIを維持すること、各GUIの所有者とマウスのヒットテスト先が対応するタスクバーであることを確認した。GDI+の描画は透明な背景と半透明の字形の縁を生成した。実機の4台はいずれもDPI 144で、異なるDPIの混在は今回の実機試験に含まれない。

## 再検証

- `WinGetList()` は前面から背面の順なので、GUIが対応タスクバーより先にあることを確認する。
- `WinGetPos()` でGUIが対応タスクバーの矩形内にあることを確認する。
- GUIの可視状態、テキストの存在、応答と、実際にユーザーから見える状態を区別する。

## 外部根拠

確認日: 2026-10-26。

- [Microsoft: SetWindowPos](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowpos): HWND_TOPMOSTとSWP_NOACTIVATEなどの定義。
- [AutoHotkey: WinGetList](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/WinGetList.htm): 前面から背面への列挙順。
