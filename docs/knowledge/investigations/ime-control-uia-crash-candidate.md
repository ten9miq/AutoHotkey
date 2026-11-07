---
type: investigation
status: provisional
summary: "IME制御のUIA経路を削除し診断ログと遅延操作ガードを追加したが、過去のDLLクラッシュとの対応は未確定"
tags: "ime, uia, crash, exit, windows-error-reporting"
paths: "無変換・半角全角キーIME制御.ahk, lib/UIAv2.ahk"
last_verified: "2026-11-07"
verified_commit: "7c3b594"
freshness: version-sensitive
---

# IME制御の不定期終了とUI Automationの切り分け

## 結論

WindowsのApplicationログにAutoHotkey64.exeのUI Automation関連クラッシュがある。
ただし障害レポートに実行対象の`.ahk`名がなく、対象スクリプトとの対応は未確定。
UIA呼出しを原因と断定したり、修正済みと扱ったりしない。

## 確認した事実

- Application Error、イベントID 1000、2026-10-26 22:49:56（日本時間）。
- 実行ファイルはユーザーの`AppData/Local/Programs/AutoHotkey/v2/AutoHotkey64.exe`、バージョン2.0.28.0。
- 障害モジュールは`uiautomationcore.dll` 7.2.26100.9549。
- 例外コードは`0xc0000005`、オフセットは`0x104943`、当時のPIDは`0x1E68`。
- Report IDは`7b1bcb53-f261-45ed-a9ca-9a9d7bc35619`。
- WER ReportArchive内の対応する`Report.wer`にもスクリプト名・コマンドラインは見つからなかった。
- リポジトリ内にはUIAv2を使う別スクリプトもあるため、DLL名だけで対象を特定できない。

## コードとの関係

変更前の`無変換・半角全角キーIME制御.ahk`の半角／全角ホットキーは、IMEが開いており、
IMMでのキャンセル失敗またはChromiumウィンドウで、打鍵追跡情報がない場合に
`GetImeCompositionState()`へ進む。同関数は`UIA.GetFocusedElement()`、
`TextEditPattern.GetConversionTarget()`、`GetActiveComposition()`、`GetText()`、
親要素の走査を同期的に実行する。

ここがクラッシュ候補だが、AHK例外を捕捉する`try`があることだけで、
DLL内で発生するあらゆるプロセスクラッシュを防げるとは判断しない。
現時点で呼出し単位の再現やダンプ解析は行っていない。

## 現在の対処と副作用

2026-11-07にUIAv2のIncludeと`GetImeCompositionState()`を削除した。
IMMでの`CPS_CANCEL`と、打鍵追跡に基づく最大3回のEsc送信、IMEのON/OFFは残す。
このスクリプトからUIAへ問い合わせる経路はなくなったが、元のクラッシュ原因が
確定したわけではなく、長期の再発停止も未確認。

UIAを外すことで変わるのは、打鍵追跡情報のない状態での半角／全角キー操作。
クリックによる追跡リセット、スクリプト起動前からの未確定入力、物理キー監視が
捉えない方法での入力などでは、変換文字列が残っていてもEscを送らなくなる。
IMMによる取消が効かないアプリでは未確定文字列を取り消しきれず、IMEをOFFにした際に
確定される可能性がある。これはコード上の差分からの推測であり、アプリ別の実入力試験は未実施。
無情報時にEscを固定回数送る代替は、ダイアログやメニューを閉じる副作用があるため採用しない。

無変換の遅延処理は、予約時のHWNDと`MuhanActionId`をBindする。
`ClearMuhanPending()`と次の無変換操作で旧操作番号を無効化し、実行時に対象が前面かを確認する。
F10処理はブロックするIME状態照会の後にも再確認する。
フォーカスが移った場合は操作を中止するため、その操作を再度行う必要がある。
半角／全角のEscループも送信前に対象が前面かを確認する。

`logs/無変換・半角全角キーIME制御.log`に時刻とPID付きでSTART、ERROR、EXITを記録する。
STARTはバージョン・スクリプトパス・UIA無効化、ERRORはモード・型とErrorオブジェクトの
詳細・スタック、EXITは終了理由・終了コードを含む。既定のエラー表示と終了動作は変えない。
ログ書込み失敗は捕捉し、OutputDebugへ通知する。キー入力内容の定常記録は行わない。
強制終了やDLL内クラッシュでは終了ログを残せない場合があるため、Windows障害ログも併用する。

## 検証範囲

- AutoHotkey v2.0.28の`AutoHotkey64.exe`で、100msで終了する一時Includeラッパーを
  `/ErrorStdOut`付きで実行し、終了コード0。一時ファイルは削除。
- 変更した関数を抽出し、キー送信・IME・ウィンドウ・タイマーをスタブ化した一時ハーネスで
  17項目を確認。正常な対象固定、別ウィンドウへの移動、照会中の移動、後続入力、
  2回目の無変換での旧F10無効化、IME OFF、追跡情報あり／なしを含み、終了コード0。
- 同ハーネスで実際のタイマー例外とOnError/OnExitを発火し、ログの詳細・スタック・終了理由を確認。
  ログ出力失敗が未処理エラーにならないことも確認。一時ハーネス・出力は削除。
- スタブ検証は実アプリでのIME・ホットキー動作や、クラッシュ解消の証明ではない。

## 再調査手順

1. `Win32_Process.CommandLine`で対象スクリプトのPIDを確認する。
2. 不調時にプロセスが消えたか、残って応答しないか、キーだけ効かないかを分ける。
3. Applicationログのイベント1000/1001/1002を確認し、PIDと時刻を照合する。
4. 診断ログの`START`、`ERROR`、`EXIT`をPID・時刻で照合する。
   プロセス強制終了などでは記録できないため、Windows障害ログも併用する。
5. 現行のUIA無効版で再発するか比較する。変換取消の副作用が許容できなければ、
   UIA照会の別プロセス化を検討する。

## 根拠

- Repository: 変更前はコミット`7c3b594`の半角／全角ホットキーと`GetImeCompositionState()`。
- Repository: 現行の`IsMuhanActionCurrent()`、遅延コールバック、`LogImeControlError()`、`LogImeControlExit()`。
- Repository: `lib/UIAv2.ahk`の`GetFocusedElement()`と`IUIAutomationTextEditPattern`（現在は対象からIncludeしない）。
- Windows: 上記Applicationログと対応するWERレポート。生ログ全文は保存しない。
- [AutoHotkey公式 OnError仕様ソース](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/OnError.htm)（確認日2026-11-07）。通常のエラーとプログラム終了を伴う重大エラーを区別する。
- [AutoHotkey公式 OnExit仕様ソース](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/OnExit.htm)（確認日2026-11-07）。終了理由の記録と強制終了時の限界。
- [Microsoft ImmNotifyIME](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immnotifyime)（確認日2026-11-07）。CPS_CANCELの取消動作と失敗時の戻り値。

## 未解決・再確認条件

対象PIDと障害PIDの一致、再現時の対象アプリ、クラッシュスタックが必要。
OS、UIAライブラリ、AutoHotkeyの更新後は現在のログ・コードで再検証する。
