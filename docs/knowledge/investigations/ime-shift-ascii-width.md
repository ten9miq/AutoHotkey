---
type: investigation
status: superseded
summary: "Shift中のIMEモード自動補正を撤回し、無変換と半角／全角の基本操作を修正した"
tags: "ime, shift, ascii, fullwidth, halfwidth, muhenkan, composition, tsf, sakura, input-context"
paths: "無変換・半角全角キーIME制御.ahk, GoogleIME風入力モード表示.ahk, experiments/ime-shift-preflight/, experiments/sakura-tsf/"
last_verified: "2026-11-26"
verified_commit: "41df01d"
freshness: version-sensitive
---

# 新しいMicrosoft IMEのShift英字幅と補正の限界

2026-11-23にShift入力の自動補正と常時監視、表示連携を撤回した。無変換キーの現行動作は `無変換・半角全角キーIME制御.ahk` の `HandleMuhanKey` を参照。メモ帳ではトップレベルウィンドウと編集欄のIME状態が食い違ったため、編集欄の状態を確認し、1回目にF10、連続する2回目にIMEオフを実行するようにした。

同日、半角／全角キーでも、取り消しは編集欄に届く一方でIMEの切り替え先がトップレベルウィンドウだったため、候補が消えたあとも日本語入力が続く現象をメモ帳で再現した。切り替えと打鍵追跡のIME状態の参照先を編集欄にそろえ、メモ帳とBraveで取り消し後に半角、次の押下で日本語へ戻ることを実入力で確認した。

無変換は、既存の打鍵追跡で未確定入力が見込まれる場合は初回にF10を送り、それ以外は初回にIMEをオフにする。打鍵追跡は文字数ではなくキー数を使うため、`ka` の「か」をBackspace 1回で全消しするとカウントが残っていた。Backspace後は同じ編集欄に無変換を送り、現在のMicrosoft IMEの「無変換＝IMEオフ」割り当てでオフになったら完了とする。未確定文字が残りIMEがオンなら、同じ編集欄にF10を送る。メモ帳とBraveで、全消去後の1回でオフ、一部削除後の1回で半角英数の未確定、2回で確定・オフ、半角／全角で取り消しとオン／オフを確認した。BraveのUI Automationは全消去後も古い範囲を返した。

2026-11-26、コミット `8807489` 後にRDP先のRocky Linuxで無変換が効かないとの報告を調べた。RDP除外の `#HotIf` は半角／全角キーまでで、`$sc07B` は条件の外だった。改修前の無変換1回目はローカルIME状態の照会より前にキーを再送し、改修後はローカルIMEがオフまたは照会不可なら再送前に終了していた。Windowsの試験欄でも無変換だけが届かず、変換は届いた。ユーザーの再確認でも変換キーは正常だった。

無変換のホットキーは、前面が既知のRDPクライアント以外で、フォーカス中のWindows IMEがオンと確認できたときに限って有効にする。RDP判定のキャッシュは前面ウィンドウ単位とする。IMEオフ、状態取得不可、IMEオンの模擬 `mstsc.exe` で無変換の押下・解放が届き、メモ帳とBraveで1回の半角変換、2回の確定・IMEオフ、Backspaceで全消去後のIMEオフを確認した。Rocky Linuxへの実接続は未検証。[AutoHotkeyの条件付きホットキーの仕様](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/_HotIf.htm)

## 撤回前の動作と調査結果

当時は、F9・スペース・変換キー等をトリガーにせず、実IMEモードが緑の全角英数8/24へ変わったことを検出し、黒いあの半角英数0/16へ切り替える方式を試した。
`無変換・半角全角キーIME制御.ahk`は常時の実モード監視へ変更した。補正開始はキーに依存せず、Shift追跡は解放後に日本語へ戻すために残す。
実入力ログでIME ONの8→0と9への復帰を確認した。以前のShift入力トリガー版ではユーザーが黒いあの吹き出しを確認している。
文字列の置換、Unicode送信、Shift中のF9/F10自動送信、入力コンテキスト交換はこの制御では行わない。
切替前に生成された先頭の全角文字が残ることと、切替後のモードが0であることを区別する。ユーザーの`ＴＥＳＴＡBCか`という結果を、モード変更失敗と同一視しない。

以下は、それ以前の「全文字の半角化と未確定維持」を調べた経過である。
新しいMicrosoft IMEを維持し、サクラの専用コピー内で入力コンテキストを新規作成する方式により、全角を確定した後のShift英字を先頭から半角・全体未確定にできた。
Shift解放後のひらがな復帰と、Enterを挟まないABC→kaによるABCかも確認した。ただしF9変換後、確定せず次のShift英字を入力する境界は未解決で、全体判定はPARTIAL。
文字幅補正を行う外部AHK実験を一度撤去したあと、当時の常駐スクリプトにはモード制御だけを追加した。このモード制御も2026-11-23に撤回した。
未確定文字列の補正やモード値の成功ログだけで、入力文字の幅と変換対象の一体性を確認済みにしない。

追加調査では、サクラエディタ32bit 2.4.3.7173の専用新規タブで現象を自動再現した。
新IMEの「入力の精度を高めるために、入力履歴を使用する」を一時オフにしても、F9全角確定後のShift入力は全角になった。
調査した公開設定・外部AHKのAPI操作では、先頭から半角と未確定状態の維持を保証できる方法を確認できていない。
専用サクラのアプリ内DLLでは、TSF/IMMによる文字列書換えとモード設定の試行は失敗したが、未確定文字列が空のときのHIMC新規作成は前述の条件で成功した。
これは公開APIすべてやアプリ内実装も不可能という結論ではない。

## 撤回したShift入力モード制御と表示

- `WatchImeConversionMode()`を10ms指定のタイマーで常時実行し、アクティブな入力先のopen/modeを確認する。実際のタイマー周期・問い合わせ遅延を含めて「必ず10ms以内」とは保証しない。
- IME ONで8/24を検出した場合だけ、全角フラグを外して0/16へ変更する。9/25を入力前に0/16へ強制しない。F9・スペース・変換キー専用の補正処理は追加していない。
- `StartShiftInputMode()`と`MaintainShiftInputMode()`はShift解放後の日本語復帰・表示用。8/24→0/16の書込みはこのキー処理から除去した。
- 補正したモード0/16のままShiftが押されていなければ、確定前に9/25へ戻す。モード0が確定時まで残ると、新IMEがその時点でOFFになる例を確認したため。
- 補正直後35msの確認でOFFになった場合だけ、フォーカスと操作世代が変わっていなければ日本語ONへ戻す。それ以降のOFFを無条件でONへ戻す処理は、明示OFFと区別できないため採用しない。
- 半角/全角・無変換・Esc等の明示操作、修飾キー、マウス操作で補正の復帰世代を無効化する。RDPは除外し、入力先切替時はRDP判定のキャッシュを更新する。
- `GetImeModeDisplay()`の対応は、IME OFF=青A、8/24=緑Ａ、0/16=黒あ、9/25=赤あ。黒はdefault分岐でもあるため、実モード値と合わせて判断する。
- 制御側の通知では表示側も実モードを再取得する。通知先は隠しAHKウィンドウのスクリプト名を部分一致で探す。表示色を黒へ固定する実装ではない。
- 表示側の`ResizeIndicatorWindow()`は、旧0x15がNOSIZEを指定してNOMOVEを欠いていたため、x=0/y=0への移動とサイズ変更の抑止を行っていた。0x16(NOMOVE|NOZORDER|NOACTIVATE)へ修正した。DPI変更時の位置・サイズに影響する静的に確認済みの誤りである。
- 非表示の原因をこのフラグ一箇所だけと断定しない。表示ログのSHOWとユーザーが実際に見えたかを別々に確認する。今回、最終的にユーザーが黒いあを確認した。

検証: AutoHotkey v2.0.31の`C:/Users/ruin_/AppData/Local/Programs/AutoHotkey/v2/AutoHotkey64.exe`を使用し、変更した2ファイルを各100ms終了の絶対Includeラッパーで`/ErrorStdOut`検証、両方終了コード0、一時ファイル削除、`git diff --check`成功。
モード監視への更新では制御スクリプトだけを`/restart`し、制御PID43816と既存表示PID30020の各1プロセス・応答中を確認した。
実入力ログでは`SHIFT_MODE_SET from=8 target=0 open=1 mode=0`、`SHIFT_MODE_RESTORE target=9 open=1 mode=9`、表示ログでは`SHOW open=1 mode=0 color=000000`を記録。
以前のShift入力トリガー版はComputer Useの自動送信で物理Shift判定を再現できなかった。常時監視版は自動送信でも8→0の補正を確認でき、`source=watch`を記録した。
日本語の`ka`がU+304Bの未確定「か」になること、補正後にShift非押下なら9へ戻ること、通常のOFF操作後のOFFが維持されることを自動確認した。物理Shift連続保持については以前のユーザー確認と分ける。
`InputHook I1`だけを外部の自動入力が対象外になった原因と断定しない。AutoHotkey公式仕様では、AutoHotkey以外の入力はMinSendLevelによって無視されない。

常時監視版の構文検証ラッパーは、`#Include`より前に`global ImeControlValidationOnly := true`を指定する。これにより、構文検証中にキー監視・モード変更タイマーを開始しない。100ms終了タイマーと`/ErrorStdOut`の条件はそのまま使う。

### 全角変換とモード8へ変わる時点

専用サクラPID20032で、補正を無効にした外部監視とアプリ内IMM/TSF読取りを合わせて確認した。

| 時点 | 記録された状態 |
|---|---|
| Shift+ABCの後にF9 | 文字列先頭FF21・長さ3・変換済みだがモード9 |
| 確定し、Shiftだけを押した後 | 文字列なし・モード9 |
| 次のShift+A | 最初に先頭FF21・長さ1・モード9、その後モード8 |

`tick=172471500`で全角Ａが既に生成されたmode9の記録があり、`tick=172471515`でmode8を記録した。
従って、このケースで「F9の時点で必ず緑へ変わり、次の文字より前に直せる」とは言えない。10ms監視に現れなかった極短時間の遷移まで存在しないと断定もしない。
スペース2回で全角文字を含む変換結果になった場合も、取得時点ではモード9だった。変換キー2回の試行では半角候補になったため、全角化を再現した試験としては扱わない。
文字列が全角であることと、現在の入力モードが8であることを同一視しない。監視方式をキー非依存にしても、既に生成された先頭の全角文字は遡って変更されない。

`EVENT_OBJECT_IME_CHANGE`(0x8029)はMicrosoft仕様ではIMEウィンドウのサイズ・位置変更であり、変換モード変更の専用通知ではない。その名称だけを根拠に、モード変更の即時通知として使わない。
再現とチェック結果は`experiments/ime-shift-preflight/mode-watch-results-2026-11-18.json`。

## 再現条件と確認した事実

- ユーザーが「IME ONで英字入力→F9やスペース／変換キーで全角へ変換→確定→次のShift英字」で全角化する条件を見つけた。
- 従来の詳細設定で英字は「前回の変換結果に従う」と表示された。前回の英字幅の引継ぎと整合するが、内部学習データの仕組みまで確定したわけではない。
- 補正なしのネイティブShift入力は、ある状態ではIME ONの9→0を保持し、全角化する状態ではONの9→8と8の継続を記録した。
- 入力後に8→0を指定すると、後続入力はON・0、解放後はON・9へ戻った。しかしユーザーは「ＡBC」のように先頭だけ全角が残ることを確認した。
- 過去の「半角ABCと『か』」「ABC全体をF9で変換できる」という確認だけでは、全角文字の混在まで検証できていなかった。成功判定を拡大しない。

### 上段のShift＋数字は英字と幅の決まり方が異なる

2026-11-22に新しいMicrosoft IMEと専用サクラで実測した。ひらがなモード9でShift＋1を入れると、IME ON・モード9のままU+FF01（全角の感嘆符）が未確定で生成された。半角英字幅の状態から記号と英字を続けて入力したときは「！A」、全角の感嘆符を単独で確定してから入力したときも次のShift＋Aは半角だった。「A！”B」も観測した。試験はShift＋各キーを個別送信したもので、物理Shiftの連続保持は未検証。

先にShift英字をF9で全角へ変換して確定すると、その後に記号だけをF10で半角へ変換して確定しても次のShift＋Aは全角だった。記号の初期幅と、英字の全角履歴による引継ぎを分けて扱う。モード9から生成される記号に、当時の8/24→0/16監視は反応しなかった。

JIS配列の上段でShift＋1〜9を入力すると「！”＃＄％＆’（）」を記録した。引用符はU+201D/U+2019。Shift＋0では文字は増えなかった。記号列をEnterの前にF10で変換するとASCIIの `!"#$%&'()` に、英字込みの例も `A!"B` になった。F10は未確定文字列の半角変換で、入力時の初期幅の設定ではない。新しいMicrosoft IMEの公式資料では、上段Shift記号の変換前の幅を固定する設定を確認できなかった。他IMEでの設定例は [Google日本語入力の入力補助](https://support.google.com/ime/japanese/answer/166767?hl=ja) の「変換前文字列」。

同日の専用サクラと外部AHK v2.0.31による追加試験では、Shift＋1を `SendText "!"` に置き換えると、IMEはONのままだが記号は確定済みになった。未確定の英字の間に送った場合、`A → ! → B → F9 → Enter` の保存結果は `!ＡＢ`。記号を通常キーで入力した直後にF10を自動送信する方式は、U+FF01から変換済みの未確定U+0021へ移ったが、次の英字を入力すると記号が先に確定し、後続のF9の対象外だった。どちらも常用版に採用していない。

Shift押下を保持するキー送信で `A → 1 → B` を試すと、英数モード0で未確定文字列が長さ1→2→3へ伸び、保存結果は `Ａ!B` になった。記号の半角化は英数モード0で入力中ならネイティブの打鍵でも可能。ひらがなモードから記号を先頭に入れる場合の回避策とは区別する。

同日に外部AHKでShift＋1を抑止し、空のひらがなモード9から `WM_IME_CONTROL / IMC_SETCONVERSIONMODE` で0を指定して、Shiftと上段1のスキャンコードSC002を再送した。指定直後はIME ON・0と読めたが、再送前の再取得ではすでにOFFだった。90ms待機後の再送も、OFF後に `IMC_SETOPENSTATUS` で開き直す比較試験も、再送時にはOFFだった。

計測の遅れを外すため、指定と再送の間に待機・モードの読み取り・ログ記録を挟まず `SendInput "+{sc002}"` も試した。再送直後の外部取得ではON・0だったが、入力先のIMM観測では未確定文字列が作られずOFFへ移った。IMEを明示的にONへ戻してBを入力しF9で確定した結果は `!Ｂ`。先頭の半角記号は即確定で、後続英字の変換範囲に入らなかった。記号先頭の条件でこの方式は不成立とし、常用版には反映していない。

### 仮の英字で未確定入力を始め、記号だけ残す方式

2026-11-22に専用サクラと外部AHK v2.0.31で検証した。空の状態でShiftを維持してAと上段1を送ると、IME ON・モード0の2文字の未確定文字列になった。左矢印でカーソル2→1、Backspaceで長さ2→1・先頭U+0021・カーソル0になり、右矢印で末尾へ戻った。この間はIME ON・入力中属性を維持し、確定カウンターは増えなかった。続けてBを入れると先頭U+0021・長さ2・入力中属性になった。F9で先頭U+FF01・長さ2・変換済みの未確定となり、Enterで確定した試験文書には `！Ｂ` が残った。

Shift＋1を外部AHKで受け止めて一連の操作を自動化した場合も再現した。Shiftの解放が送信と重なる初期版では、仮文字が「あ」、記号が全角「１」になった。試験版ではトリガーと別側のShiftを明示的に保持した。全角英字をF9で確定した後は、仮文字の入力でモード0に移っても、記号を送る前に当時の監視がひらがなへ戻す場合があった。仮文字が未確定で生成された後、記号の送信直前にモード0を再指定すると、仮文字が全角でも削除後は半角の感嘆符U+0021と引用符U+0022をそれぞれ残せた。

試験範囲は空の未確定欄と上段Shift＋1/2。既存の未確定文節、選択範囲、フォーカス変更、連続入力、他アプリは未検証。外部AHKからカーソルと未確定文字列の中身を照合できないため、常用版で矢印とBackspaceを無条件に送らない。F9の変換時はONを維持したが、モード0のままEnterで確定した後にOFFになる試行があった。ひらがなへ明示的に戻した比較試行では、確定後の `ka` が「か」になった。

#### 当時の半角モード監視との連携条件

モード0/16の読戻しは記号の入力条件の一つ。仮文字が未確定文字列に残っていること、削除対象の直後にカーソルがあること、入力先・選択範囲が変化していないことは別途確認する必要がある。表示側の黒い「あ」もこれらの確認には使えない。当時の監視はShiftの状態に応じて0/16から9/25へ復帰したため、試作では仮文字の生成後、記号の再送直前に0を再指定した。

2026-11-22に外部AHKからUI Automationの `IsTextEditPatternAvailable` を照会した。専用サクラ（アプリ内IMMでON・モード0・長さ1を同時に観測）と、別プロセスのAHK GUIを使ったWindows標準Editの両方でTextEditが利用できなかった。未確定範囲を取得できない入力欄では、モード監視を併用しても仮文字だけを選別して削除できるとは判定しない。UIA対応状況は入力欄ごとに異なる。[MicrosoftのTextEdit仕様](https://learn.microsoft.com/en-us/windows/win32/winauto/textedit-control-pattern)

2026-11-22の一括試験では、`experiments/sakura-tsf/guarded-symbol-probe.ahk` と専用コピー内の `CheckSymbolStage` を接続した。仮文字の直後に当時の常用AHKがログに `IME_MODE_NORMALIZE from=8 target=0 open=1 mode=0` を記録。試作側はそのモードを確認してから記号を送り、未確定の仮文字＋半角記号とカーソルを照合した後で削除した。Shift＋1/2の両方で半角記号U+0021/U+0022が先頭に未確定で残り、続けたBと一緒にF9変換できた。先に未確定の「か」があったケースでは仮文字の挿入や削除を行わず、元のShift＋2が通った。試作側にIMEモードの書き込みはない。

この結果は専用コピーが未確定文字列と位置を照合した条件で成立する。照合後からキー送信までに外部入力が割り込む場合や、途中中断後の復旧は未検証。任意のアプリから同じ情報を得られたという根拠にはしない。

#### メモ帳とBraveでのDLLなしの照合

2026-11-22、実機のWindowsメモ帳とBrave（製品バージョン157.1.99.57）のローカル試験欄で、AutoHotkey v2.0.31からTextEditを照会した。両方で未確定文字列を取得できた。メモ帳はTextPattern2の `GetCaretRange`、BraveはTextPatternの単一で折り畳まれた選択範囲でカーソル位置を照合した。Braveでは未確定2文字の先頭・中間・末尾を区別した。

Shift＋1の試作は当時のIME監視がモード0/16にするまで待ち、未確定範囲とカーソルを照合してから仮文字だけを削除する。メモ帳ではF9で全角英字を確定した後、先頭に未確定U+0021を残し、次のBとまとめてF9で「！Ｂ」にできた。その確定後、再び空の未確定範囲を識別して半角 `!` を入力できた。Braveも再読み込み直後の空欄で「！Ｂ」への一括変換に成功した。未確定ABがある間は元キーを通した。一方、Braveではページの `compositionend` 後もUIAが以前の範囲を返す例があり、その場合は処理が通常入力へ戻った。範囲の存在だけで未確定の有無を判定せず、Braveへの常用導入には古い範囲の扱いを追加で検証する。

現在の `lib/UIAv2.ahk` の `IUIAutomationTextEditPattern` は `ComCall(3/4)` を使うが、同インターフェイスは `IUIAutomationTextPattern` を継承する。SDKヘッダーの順番では3/4はRangeFromPoint/RangeFromChild、GetActiveComposition/GetConversionTargetは9/10にある。既存ラッパー経由のBraveはOSErrorになり、試験用AHKで9を直接呼ぶと取得できた。共有ライブラリを修正する場合は既存呼出しの影響を検証する。今回の試験で以前のUIA DLLクラッシュの発生元を特定したわけではない。[Microsoftのインターフェイス仕様](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nn-uiautomationclient-iuiautomationtexteditpattern)・[Chromiumの実装](https://chromium.googlesource.com/chromium/src/%2B/52f2425c43f2ca0091b7b28f5aadb2cdffff25a8/ui/accessibility/platform/ax_platform_node_textprovider_win.cc)

### 変換キーと無変換キーの責務

2026-11-18時点のコードでは、変換キー(VK_CONVERT=0x1C)は可視InputHookで取消し深度を記録するだけであり、二度押しで全角化するホットキーはない。
`AdvanceImeCancelDepth()`はカウンターのみを更新し、F9やモード変更APIを送らない。
対して無変換キー(sc07B)は`HandleMuhanKey()`からF10による半角英数字変換を送る。両キーを混同しない。
同日のWindows設定を画面確認すると、キーテンプレートはMicrosoft IME、キー割当はオン、変換=IMEオン、無変換=IMEオフだった。設定変更はしていない。
この設定画面とAHKコードだけでは「変換二回目の候補が全角になる」内部処理や候補順までは特定できない。
全角の候補への変換と、その後の入力に幅が引き継がれる現象を区別する。後者を止めることと、手動の全角変換を禁止することは同じ対策ではない。

## 採用しない方法と検証結果

### 入力前の半角英数モード強制

2026-11-22の追加試験では、先行入力をF9で全角確定した後、空のひらがなモード9から全角フラグだけを外してモード1を指定した。読み戻しはON・1だったが、次のShift+Aで先頭U+FF21を記録した。日本語モードの全角フラグを外すだけでは、Shift英字の幅の引継ぎを解除できない。

同じ専用サクラでアプリ内のコンテキスト再作成を再検証した。Shift単独直後はIME ON・モード9・未確定文字列なし。英字入力後に先頭U+0041が未確定で生成され、モード0を観測した。保存結果の `ABCか` と、3文字全体のF9変換も確認した。Shift押下時に準備を完了して先頭文字を半角にできる一方、押下直後のモード0への変更はこの方式では行わない。

`IMC_SETCONVERSIONMODE`で0／16を入力前に指定すると、読戻し直後のONから、その後OFFへ移る例があった。
40ms周期で設定し直してもOFFと再開が循環した。CapsLock=0かつBlind送信でも再発したので、CapsLockだけを原因と断定しない。

2026-11-18、先頭のＡが残る件で追加試験した。入力前に9→8→0と二段階指定しても、8ではON、0でOFFになった。
IME標準のShift+無変換も、空のひらがな9からはON・8になり、再度押すとOFF・8になった。
また、全角確定後に試験用Shift+AをF10で半角へ変換し、BackSpaceで未確定Aを削除してから入力し直しても、次のShift+ABCは先頭FF21・モード8へ戻った。
したがって、半角変換を取り消すだけの幅準備、入力前の二段階API指定、空の状態の標準幅切替は今回の環境で有効な対策ではなかった。
根拠は`experiments/ime-shift-preflight/README.md`と試験ログ。常用のShift制御にこれらの失敗した処理は追加していない。

### 入力後のモードだけの補正

IME ONと全体の変換対象は保てる例があったが、既に入力された先頭の全角文字を半角へ直す操作にはならなかった。
モードの読戻し0／16は、文字列のすべてが半角である証明ではない。

### 入力途中のF10

F10は未確定文字列の変換であり、将来の文字幅を固定する設定ではない。
先頭文字だけにF10を送ると、その文字だけ後続の変換対象から外れるとのユーザー報告があった。
ログでも8→F10→9、次の文字から0となる遷移があり、文字列の変換状態が後続と異なる可能性がある。
`{Blind}{F10}`には物理Shiftが残りShift＋F10となる別の実装誤りもあった。`{Blind+}`で修飾を除外しても、未確定状態を変更する問題は残るため採用しない。
元の無変換キーの明示操作でF10を送る処理は、このShift自動補正とは別用途として残している。

### アプリ別設定を使わない確定前の半角変換

2026-11-22、IME ONのメモ帳、Braveのローカルtextarea、専用サクラの3箇所で、通常のキー操作による `Ctrl+T` を確認した。未確定の「！Ｂ」が半角 `!B` に変わっても未確定のままで、Enterで確定できた。Braveはページ上のcomposition状態、メモ帳はTextEditによる未確定範囲の照合、サクラはアプリ内IMMログで確認した。文字列を書き換える試作やアプリ別のキー設定は使わなかった。

F10もBraveでは半角化して未確定のまま残ったが、実機のメモ帳では標準押下後に全角が保存された。追加の照会では、未確定の「か！」にAHKからF10を1回送ると未確定範囲が消え、元の全角記号が残った。Ctrl+Tでは、メモ帳・Braveで「か！」全体が未確定の `ka!` になった。半角英数字への変換は記号だけに効く操作ではないため、Shift解放やEnterへの自動送信は採用しない。英数・記号を半角化したい未確定範囲に対してユーザーが明示的に押す回避策とする。[Microsoft IMEのF10仕様](https://support.microsoft.com/ja-jp/windows/hardware/input-devices/microsoft-japanese-ime)・[東京経済大学のCtrl+T操作資料](https://www.tku.ac.jp/iss/guide/classroom/soft/shortcutkey.html)

2026-11-22、Enterで確定した直後から打鍵を追い、IME ONでShift付き英字と上段のShift＋1～9だけを観測し、数字キーを少なくとも1回含むときだけ、次のEnter前に `Ctrl+T` を送るAHK試作を自動検証した。試験窓内でメモ帳とBraveに共通の判定を使用した。両方でShift＋1、Shift＋Bは `!B` で確定し、通常の打鍵で入力した「か！」はそのまま確定した。BraveではEnterの前後でページのcomposition状態も確認した。

Braveの追加試験では、判定開始後に既定のSendLevelの `SendEvent "ka"` で「か」を未確定入力し、続けてShift＋1を押した。試作の `InputHook("V I1 L0")` はこの合成打鍵を追跡しないため、Enter時に `Ctrl+T` を誤送信し、未確定の「か！」が `ka!` で確定した。打鍵だけを条件にする方式では、監視できない経路から混ざった未確定文字を保護できない。この試作は常駐スクリプトへ組み込まなかった。 [AutoHotkey InputHookのMinSendLevel](https://www.autohotkey.com/docs/v2/lib/InputHook.htm#MinSendLevel)

#### Enter直前の未確定範囲の照合

2026-11-23、新しいMicrosoft IMEをONにし、Enterの直前にフォーカス中の要素の `GetActiveComposition` と `GetText` を呼ぶ外部AHK試作を実入力で検証した。全角・半角のASCII相当の英数字と記号だけを許可し、カーソルが未確定範囲内にありフォーカスが一致するときに `Ctrl+T` を送る。処理の選択にアプリ名や入力欄の設定は使わなかった。

- メモ帳とBraveのローカルtextareaでは「！B」が半角の `!B` になって確定し、日本語が混ざった「か！」はそのまま確定した。別プロセスのWindows標準Editは `TextEdit` 非対応だった。試作は `Ctrl+T` を送らず、「！B」をそのまま確定した。
- Braveでは、ページが `compositionend` を報告した後も、`GetActiveComposition` とカーソル位置の照合が通った。入力を追加せずもう一度Enterを押すと `Ctrl+T` がBraveのショートカットとして処理され、新しいタブが開いた。Chromiumソースでは `GetConversionTarget` も `GetActiveComposition` と同じ取得処理を呼ぶため、独立した照合には使えない。[MicrosoftのGetActiveComposition仕様](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationtexteditpattern-getactivecomposition)・[ChromiumのTextEdit実装](https://chromium.googlesource.com/chromium/src/+/refs/heads/main/ui/accessibility/platform/ax_platform_node_textprovider_win.cc)
- Shift＋数字の新しい打鍵を必要条件にすると、確定直後の2回目のEnterでの誤送信は止まった。試験ページがタイマーで入力欄をblurしてすぐ同じ欄にfocusし、Enterを押さずに確定させると、ページの `compositionend` 後も試作ログは送信分岐の `AUTO ELIGIBLE` になった。この打鍵条件で未確定範囲の鮮度は保証できないため、常駐スクリプトへの導入は見送った。

#### Enter直前のTSFとIMMの比較

2026-11-23、新しいMicrosoft IMEを維持してメモ帳、Braveのローカルtextarea、標準Editの試験ウィンドウで、外部AHKからWin32のフォーカスHWNDと入力スレッドを取得した。外部AHKの `CoCreateInstance(CLSID_TF_ThreadMgr)` と `Activate` は成功したが、`GetFocus` は全16回で `S_FALSE` とNULLを返した。Braveのページが記録した未確定中と、Enterおよびタイマーによる確定後で結果は同じだった。`TF_GetThreadMgr` は呼び出したスレッドのマネージャーを取得するAPIであり、フォーカスHWNDから対象アプリのマネージャーを取得する機能はない。[MicrosoftのTF_GetThreadMgr仕様](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-tf_getthreadmgr)・[GetFocus仕様](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-itfthreadmgr-getfocus)

`ImmGetContext(入力欄HWND)` は外部からNULLになった。`ImmEnumInputContext(入力スレッドID)` は各照会でコンテキストを1件列挙したが、そのハンドルで `ImmGetCompositionStringW(GCS_COMPSTR)` を照会しても0バイトだった。同じ標準Editに同じ未確定「！B」があるとき、所有スレッド内ではIMMが4バイトを返し、TSFの `GetFocus → GetTop → EnumCompositions` は1件を返した。確定処理が完了した後は両方とも0。未確定文字列が読めた所有スレッド内の試作では、IMMで英数記号と確認した入力を `!B` で確定し、「か！」は保持した。外部AHKは取得不可のEnterを通常どおり通した。[MicrosoftのImmEnumInputContext仕様](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immenuminputcontext)・[IMMのスレッド制約](https://learn.microsoft.com/en-us/windows/win32/intl/developing-ime-aware-multiple-thread-applications)

公開TSF/IMMのこの経路は、外部AHKからUI Automationの未確定範囲を照合する手段にならなかった。登録型テキストサービスは `Activate` 時に自身を所有するスレッドマネージャーを受け取る別の実装方式。Microsoft IMEとの共存と、IMEの入力を妨げず通常Enterを扱えることは未検証。[MicrosoftのITfTextInputProcessor::Activate仕様](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-itftextinputprocessor-activate)

### Text送信

`{Blind}{Text}`のUnicode入力は通常のIMEキー入力と同じではなく、未確定文字列に参加しない可能性があるため、この問題の解決策として採用しない。

### 未確定文字列をIMM APIで直接書き換える

`ImmGetContext`→`ImmGetCompositionStringW`→`ImmSetCompositionStringW(SCS_SETSTR)`という経路を試した。
保護条件は、自分が送った英字列と一致し、未変換属性でカーソルが末尾にある場合だけ変更すること。日本語、別文字列、変換済み文節、途中カーソルは除外した。
構文検証と21項目のスタブ試験は成功したが、実入力では`SHIFT_COMPOSITION_UNAVAILABLE reason=no-context`が繰り返され、文字列の取得・書換えには到達しなかった。
例: 22:22:14、22:22:20、22:22:28、22:22:46に1回目と3回目のno-contextを記録した。

Microsoftは、IMMがHIMC／HWNDの作成スレッドを確認し、別スレッドの入力コンテキストへアクセスしないよう規定している。
AHKと入力先アプリが別の実行コンテキストであることはこの制約に該当する。実際のGetLastErrorの個別値は記録していないため、エラー番号そのものは断定しない。
このAPI経路を、外部AHKから任意アプリの未確定文字列を書き換える汎用手段として扱わない。実験関数と文字列保持処理は撤去した。

2026-11-22に専用サクラで、アプリ内のコンテキスト再作成を外部AHKから代替できるか追加確認した。AHKの同一スレッド内のウィンドウでは `ImmGetContext` がハンドルを返し、別プロセスのサクラの編集欄ではNULLを返した。同じ編集欄に対する `ImmAssociateContextEx(IACE_DEFAULT)` はFALSE、直後のエラーは5（アクセス拒否）だった。IACE_DEFAULT自体も既定コンテキストを選び直す指定で、新規作成ではない。入力欄の所有スレッド内で動くサクラ試作の結果を、常用AHKのプロセス外処理に転用できたとは扱わない。

### IME標準のShift＋無変換

Microsoftのキー仕様では半角／全角英数字モード切替に相当する。
入力後の全角8を観測して同キーを送る版を実入力で試したが、ユーザーの結果は「ABCになるが変換はできなさそう」だった。
半角化と未確定維持の両立を確認できなかったため、この自動キー送信も撤去した。

### 従来の詳細設定を新IMEの保証として扱う

ユーザーは「英字を常に半角」を希望した後、エンジンの選択では**新しいMicrosoft IMEを維持する**と指定した。
新IMEの全般画面には対応項目がなく、`C:/Windows/System32/IME/IMEJP/IMJPSET.EXE`から従来の詳細設定を開いて英字を「常に半角に変換」に選択、適用・OKした。
しかし新IMEの実入力では全角8が続き、有効な対処と確認できなかった。新旧IMEの切替は行っていない。
NECの公式手順も、この詳細設定には以前のIMEへ戻す必要があるとしている。
「新IMEの標準英字幅を常に半角へ設定済み」と報告しない。

## サクラエディタでの自動検証

ユーザーの許可を受け、既存の更新済み文書とは別の新規タブを作成して検証した。
Computer Useのネイティブキー送信でShift＋A、Shift＋B、Shift＋Cを順に入力した。物理Shiftを押し続けたままのキー入力とは区別する。
文字貼付けやText送信を、IMEの未確定入力試験として代用しない。

| 条件・操作 | 観測結果 | 判定 |
|---|---|---|
| IME ONでShift英字 | 半角ABCが下線付きで表示され、F9で全体が全角へ変化した | 半角の未確定入力そのものは可能 |
| F9で全角を確定した後、次のShift英字 | 全角ＡＢＣが未確定状態で表示された | 幅の引継ぎを自動再現 |
| 単語全体のF10変換と確定で半角の基準を作る | 半角ABCの変換・確定を確認した | 学習設定試験の基準 |
| 入力履歴の利用をオフにし、半角入力→F9全角確定→次のShift英字 | 次の英字が再び全角ＡＢＣになった | このスイッチだけでは引継ぎを止められない |

画面の設定名は「新規学習」ではなく「入力の精度を高めるために、入力履歴を使用する」だった。
したがってこの結果を、IME内部の学習すべてを停止した試験と同一視しない。
既存の入力履歴や辞書は削除せず、試験後は元のオンへ戻した画面を確認した。新旧IMEの切替は行っていない。
常駐AHKは調査開始時の元の版のまま。この追加調査で再度のShift補正は実装していない。
既存タブは編集せず、専用タブに試験文字列を残した。

## 別の公開APIの調査結果

### TSFの変換モードcompartment

`GUID_COMPARTMENT_KEYBOARD_INPUTMODE_CONVERSION`と`GUID_COMPARTMENT_KEYBOARD_OPENCLOSE`は、公式仕様でthread manager固有と定義されている。
`ITfThreadMgr::GetGlobalCompartment()`のglobal managerはプロセス間共有に使えるが、上記の入力スレッド用compartmentと同じ領域ではない。
外部AHKで自分のthread managerを作成したり、global領域に同名GUIDの値を書いたりしても、対象アプリの入力モードを変更した証明にはならない。
`GetCompartment()`は領域がなければ新しく作る仕様なので、Get/Set成功だけで対象へ作用したと誤認しない。

### SetInputScope

`IS_ALPHANUMERIC_HALFWIDTH`等の入力スコープは幅指定の候補だが、`SetInputScope()`は対象HWNDと呼出し側が同じスレッドでなければ`E_INVALIDARG`になる。
外部AHKから別アプリのウィンドウに適用する経路にはならない。
また入力スコープを指定できること自体は、Microsoft IMEの未確定文字列を維持する保証ではない。

### ITfFnConfigure・公開ポリシー

`ITfFnConfigure`の公開メソッドは設定ダイアログを表示する`Show`であり、英字幅の値を直接固定するsetterではない。
調査時点のTextInput Policy CSPには日本語IMEの新旧切替、候補文字・辞書などの項目はあるが、今回のShift英字幅を新IMEで固定する公開項目は見つからなかった。
このカタログで見つからないことから、非公開設定やすべての将来バージョンにも存在しないとは断定しない。
旧IMEのAutoCharWidthのレジストリ値だけを、新IMEへの有効な設定方法として提示しない。

### UI Automation

`IUIAutomationTextEditPattern`が追加するメソッドは`GetActiveComposition()`と`GetConversionTarget()`であり、未確定文字列を書き換えるsetterはない。
通常のValuePatternによる全文置換やキー入力による選択・再入力を、IMEの未確定状態を維持する専用APIと扱わない。

### アプリ内のTSF編集

`ITfContext::RequestEditSession()`のread/write編集セッションと、`ITfRange::SetText(TF_ST_CORRECTION)`は調査対象になりうる。
ただし有効な編集cookie／ロック、文脈とcompositionの所有関係が必要で、`TF_E_NOLOCK`や`TF_E_RANGE_NOT_COVERED`、`TF_E_COMPOSITION_REJECTED`などで拒否される。
`TF_ST_CORRECTION`のテキスト属性保持を、Microsoft IMEが所有する未確定文字列と読みを壊さず変更できる無条件の保証にしない。
対象アプリまたは協調するテキストサービス内部の実装候補であり、現行の外部AHKスクリプトへ関数を追加するだけの解決策ではない。
後続のアプリ内試作では、サクラの正規DLLプラグイン機構からこの経路を検証した。次節を参照。
インストール済み本体の改造、外部プロセスへのDLL注入、独自テキストサービスのインストールは行っていない。

## サクラ内TSF/IMM試作の実入力結果

`experiments/sakura-tsf/`の32bit DLLを、サクラ2.4.3.7173のコピーへロードした。
DLLプラグインのEditorStart/EndとコマンドはUIスレッドから実行でき、同一スレッドのImmGetContextとTSF active compositionの読み取りは成功した。
単なる外部AHKのアクセス制約を取り除いても、未確定状態まで保持できるとは限らない。

| 方式 | 確認した結果 | 採否 |
|---|---|---|
| 読み取りのみ | IMMとTSFでASCIIのcompositionを1→2→3文字と取得。全角確定後の次の先頭はFF21 | 診断として有効 |
| TSF SetText(TF_ST_CORRECTION) | S_OK・ASCIIの読戻し成功直後にIME_RESULT。先頭Aが確定し、後続F9変換の保存結果はAＢＣ | 不採用 |
| 同一スレッドImmSetCompositionStringW | TRUEだが直後の読戻し不一致。後続のTSF/IMMはAの1文字のみで、エディタ表示BCと一致しなかった | 不採用 |
| TSF conversion compartment=0 | 英字メッセージ取得時にはＡ生成済み。Shift押下時へ前倒しするとIME OFF・compositionなし。元の9へ戻してもOFF | 不採用 |
| SetInputScope(IS_ALPHANUMERIC_HALFWIDTH) | 設定・IS_DEFAULT解除ともS_OK。ただしIME OFF、ASCIIは確定入力 | 不採用 |

再現手順と観測結果は [試作用README](../../../experiments/sakura-tsf/README.md) と [試作コード](../../../experiments/sakura-tsf/src/tsf_probe.cpp) を参照。`host/plugins/TsfProbe/probe.log` と専用fixtureは再試験時に生成される。
ログの`commit_delta=0`は同期呼出し内だけであり、直後の非同期確定を否定しない。
通知を一部しか捕捉できないフックの「記録なし」も、確定が起きなかった証明にしない。
IME OFF後のF9はエディタ側コマンドとして動くため、未確定変換の検証から除外する。

自動入力はShift+A/B/Cを各組合せとして送信した。Shiftの連続保持・左右Shift・高速連打は未検証。
これらのモード1～4は受入条件に失敗したため常用へ導入せず、試作プロセスを終了。通常サクラと既存AHKは変更しなかった。
サクラ本体へITextStoreACPを実装する方式、協調する独自テキストサービス、IME内部の幅記憶を直接制御する方式は未検証である。
これらが必要だと断定するのではなく、今回の簡易プラグイン方式の限界と区別する。

### 2026-11-18: 幅の引継ぎを入力前に解除する方式

専用コピー内で`ImmCreateContext()`と`ImmAssociateContext()`を呼び、未確定文字列がないときだけHIMCを交換すると、全角確定後の次のShift英字は先頭からASCIIになった。
これにより、文字列を後から補正する方式とは別に、入力状態の新規作成で幅の引継ぎを解除できることを確認した。
ただしHIMC内の特定フィールドが幅を記憶しているという内部実装までは断定しない。

自動モード5はIME ONかつひらがな(9/25)で、Ctrl/Alt/WinなしのShift押下時に空のHIMCを新規作成する。
英字入力後のShift解放時には、IME ONを確認して元のひらがな変換モードへ戻す。既存の未確定文字列の確定・削除・置換はしない。
最初のHIMCは保存し、再交換時は古い自作HIMCだけを破棄。終了時は元のHIMCへ戻した後で自作HIMCを破棄する。

PID44352の実入力と保存fixtureで確認した範囲:

- 自動モードの5セッションで、先頭U+0041、IME ON、未変換属性を確認。
- ABCの3文字が一つのcompositionで維持され、F9で全体をＡＢＣへ変換できた。
- Shiftを離してEnterなしでkaを入力した保存結果は`ABCか`。ASCIIのABCと日本語のかを区別して確認。
- 未確定ABCのある状態で手動交換を要求すると、長さ6バイトを理由に拒否され、その後もF9全体変換が成功。
- F9全角変換後にEnterを挟まず次のShift入力を開始すると、次の先頭はFF21のまま。保存結果は`ＡＢＣＡＢＣ`。この境界はFAIL。
- 自作HIMCの再交換・破棄、元HIMCへの復帰・破棄成功、STOP、試作残存プロセス0を確認。

再現手順と判定は [試作用README](../../../experiments/sakura-tsf/README.md) と [11月18日の試験結果](../../../experiments/sakura-tsf/results-2026-11-18.json) を参照。
連続Shift保持、フォーカス移動、CapsLock、長時間利用は未検証。常用向け実装完了や、他アプリにも外部AHKで適用可能という結論にはしない。

### 次回の試作を分離する際の注意

サクラの共有メモリ名にはプロファイル名が入る。実行ファイルの場所・名前を変えただけでは常用のサクラと分離できない。
コピーには`-PROF=TsfProbe20261117`など固有名を必ず付ける。DLLのexe名ガードだけでは共有メモリの分離にならない。
インストール済みサクラが32bitならDLLも32bitが必要。既存64bit MinGWでも`-m32`とi386 import libraryでCRTなしDLLを作れた。
バイナリをビルドできたことと、IME実入力の受入成功を区別する。

## 表示コードの注意

`GoogleIME風入力モード表示.ahk`の`GetImeModeDisplay()`は、IME ONの8／24を緑の`Ａ`、9／25を赤い`あ`とする。
黒い`あ`はdefault分岐なので、0／16のほか未知の値でも表示される。色だけで特定モードや文字幅を証明しない。
180～350msのポーリングと60msのデバウンスのため、全打鍵の瞬間の状態を表すものではない。

## 文字幅補正実験を撤去した時点の検証

AutoHotkey v2.0.31の`C:/Users/ruin_/AppData/Local/Programs/AutoHotkey/v2/AutoHotkey64.exe`を使用。
元の対象を絶対パスでIncludeし、100msで終了する一時ラッパーを`/ErrorStdOut`付き実行。終了コード0、一時ファイル削除。
`git diff --check`成功。対象のみ`/restart`でリロードし、対象パスの1プロセス、応答中・起動継続を確認した。
他の常駐AHKや表示スクリプトは再起動していない。元に戻したことは、今回のShift英字問題を解決したという意味ではない。

## 根拠と再調査条件

- Repository: 元の`HandleMuhanKey()`、`ConvertCompositionToHalfwidthAlnum()`、`IME_SetOpenStatus()`、表示側の`GetImeModeDisplay()`。
- Runtime: `logs/無変換・半角全角キーIME制御.log`の`shift_log=2`～`8`の試行と、ユーザーの文字幅・F9変換対象の確認結果。ログに入力文字列自体は記録していない。
- [Microsoft 日本語 IME](https://support.microsoft.com/ja-jp/windows/hardware/input-devices/microsoft-japanese-ime) — 確認日2026-11-17。F9／F10の文字列変換、Shift＋無変換のモード切替。
- [Developing IME-Aware Multiple-thread Applications](https://learn.microsoft.com/en-us/windows/win32/intl/developing-ime-aware-multiple-thread-applications) — 確認日2026-11-17。IMMのスレッド所有チェックと別スレッドの入力コンテキストへのアクセス制限。
- [Input Context](https://learn.microsoft.com/en-us/windows/win32/intl/input-context) — 確認日2026-11-17。スレッドごとの入力コンテキストとライフサイクル。
- [ImmSetCompositionStringW](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immsetcompositionstringw) — 確認日2026-11-17。SCS_SETSTRの文字列設定。別アプリへの汎用アクセスを許可する根拠ではない。
- [AutoHotkey Send仕様](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/Send.htm) — 確認日2026-11-17。Blindによる修飾キー保持、Shift除外、Textとキー入力の違い。
- [NEC: 英字を常に半角変換する方法](https://faq.nec-lavie.jp/fa/qa/web/knowledge21228.html) — 確認日2026-11-17。前回の幅への追従と、設定に旧IMEが必要な条件。
- [TSF Compartments](https://learn.microsoft.com/en-us/windows/win32/tsf/compartments) — 確認日2026-11-17。global／thread／document／contextの区別と、GetCompartmentによる作成。
- [Predefined Compartments](https://learn.microsoft.com/en-us/windows/win32/tsf/predefined-compartments) — 確認日2026-11-17。変換モード・開閉compartmentはthread manager固有。
- [SetInputScope](https://learn.microsoft.com/en-us/windows/win32/api/inputscope/nf-inputscope-setinputscope) — 確認日2026-11-17。同じ入力スレッドから呼ぶ制約。
- [ITfFnConfigure](https://learn.microsoft.com/en-us/windows/win32/api/ctffunc/nn-ctffunc-itffnconfigure) — 確認日2026-11-17。設定ダイアログ表示用のインターフェイス。
- [TextInput Policy CSP](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-textinput) — 確認日2026-11-17。調査した公開設定項目の範囲。
- [IUIAutomationTextEditPattern](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nn-uiautomationclient-iuiautomationtexteditpattern) — 確認日2026-11-17。composition取得とconversion target取得。
- [ITfContext::RequestEditSession](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-itfcontext-requesteditsession) — 確認日2026-11-17。編集権限とロック・実行文脈。
- [ITfRange::SetText](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-itfrange-settext) — 確認日2026-11-17。TF_ST_CORRECTIONと所有composition・ロックによる拒否条件。
- [サクラ CDllPlugin::InvokePlug](https://github.com/sakura-editor/sakura/blob/7378fdffa2778bc9af4cef86f6db88cbd64cf8d7/sakura_core/plugin/CDllPlugin.cpp) — 確認日2026-11-17。DLLコマンドの呼出し。実機版とのABI適合は試作のロードで別途確認。
- [サクラ CShareData](https://github.com/sakura-editor/sakura/blob/7378fdffa2778bc9af4cef86f6db88cbd64cf8d7/sakura_core/env/CShareData.cpp) — 確認日2026-11-17。共有メモリ名とプロファイル名の結合。
- [サクラ オプション](https://sakura-editor.github.io/help/HLP000109.html) — 確認日2026-11-17。-PROFによるプロファイル選択。
- [ImmCreateContext](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immcreatecontext) — 確認日2026-11-18。アプリが独自入力コンテキストを作成するAPI。
- [ImmAssociateContext](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immassociatecontext) — 確認日2026-11-18。以前のHIMCを保存して再関連付けするライフサイクル。
- [ImmDestroyContext](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immdestroycontext) — 確認日2026-11-18。作成したHIMCは関連付け解除後に解放する責任。
- [SetWindowPos](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowpos) — 確認日2026-11-18。NOMOVE=0x0002、NOSIZE=0x0001、NOZORDER=0x0004、NOACTIVATE=0x0010。
- [AutoHotkey InputHook.MinSendLevel](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/InputHook.htm#MinSendLevel) — 確認日2026-11-18。物理入力・外部入力とSendLevelの区別。
- [WinEvent Event Constants](https://learn.microsoft.com/en-us/windows/win32/winauto/event-constants) — 確認日2026-11-18。EVENT_OBJECT_IME_CHANGEはIMEウィンドウのサイズ・位置変更。

現在の「黒いあのモードへ切り替える」要件と、先頭文字を含む全文字幅の補正要件を混同しない。後者を再度求められた場合だけ、HIMC新規作成方式の未確定境界・フォーカス・長時間利用を別途検討する。
同じ外部キー送信やモード値だけのスタブ試験を繰り返して解決済みとしない。今回の失敗から、すべての実装方式で不可能と一般化もしない。
