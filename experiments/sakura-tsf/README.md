# サクラ内TSF/IMM試作

2026-11-17～18、新しいMicrosoft IMEとサクラ32bit 2.4.3.7173で実入力を自動検証した研究用DLL。
**2026-11-18の追加方式では、全角を確定した後の「先頭から半角・単語全体が未確定・IME ON・Shift解放後の日本語復帰」を確認した。**
F9で全角変換したまま確定せず次を入力する境界は未解決。常用には未導入。

## 確認できた範囲

サクラのDLLプラグインは入力を処理するUIスレッド内で実行できる。
外部AHKで失敗したImmGetContextが成功し、TSFのactive compositionも取得できた。
ただし、APIへのアクセス成功とMicrosoft IMEの未確定状態維持は別問題だった。

| モード | 実際の処理 | 自動実入力の結果 |
|---|---|---|
| 0 | TSF/IMMの読み取りのみ | ASCIIの未確定ABCを1→2→3文字で取得。F9全角確定後は全角の先頭を取得 |
| 1 | async read/write edit session + ITfRange::SetText(TF_ST_CORRECTION) | S_OK、ASCIIへの読戻し成功。しかし直後にIME_RESULTが来て先頭Aが確定。後続BCをF9変換した保存結果は`AＢＣ` |
| 2 | 同じスレッドからImmSetCompositionStringW(SCS_SETSTR) | TRUE。直後の読戻しは不一致、後のTSF/IMMはAのみ。エディタ表示のBCと不一致が残り、まとまったABCを確認できず不採用 |
| 3 | TSF conversion compartmentを0へ、Shift解放で元の値9へ | 英字メッセージ取得時はすでにＡが生成済み。Shift押下時へ前倒しするとIME OFF・compositionなし。9へ戻してもOFF |
| 4 | Shift押下でSetInputScope(IS_ALPHANUMERIC_HALFWIDTH)、解放でIS_DEFAULT | 両APIはS_OK。ただしIME OFF・compositionなし、ASCIIは確定入力。日本語入力にはIMEを明示的にONへ戻す必要があった |
| 5 | 空のひらがなコンテキストでShift押下時にHIMCを新規作成・関連付け。Shift英字の解放後に元のひらがなモードへ戻す | 全角確定後の半角入力、ABC全体のF9変換、IME ON、ABCかを確認。F9変換後に未確定のまま続ける場合は全角が残る |

この結果を、すべてのアプリ内TSF実装が不可能という証明にしない。
サクラ本体にITextStoreACPを実装する方式や、協調する独自テキストサービスは未検証。
既存のIMM互換compositionを別クライアントが書き換えるだけで、新IMEの読み・変換状態まで維持できるという仮説は今回の環境では成立しなかった。
追加方式は文字列を書き換えず、未確定文字列が空の時点で入力コンテキストを交換する。幅の記憶がHIMC内の特定フィールドに保存されているとまでは断定しない。

## 追加方式の使い方と確認結果

専用コピーのエディタ部分で**F11**を押すと、audit(0)と自動コンテキスト更新(5)を切り替える。起動時はaudit。
**F12**またはツールメニューのfresh IMM contextは、auditへ切り替えて手動更新を試みる。
これらのキーは試作内だけの操作であり、通常サクラと常駐AHKには追加していない。

自動更新の条件は、IME ON、ひらがなモード9/25、Ctrl/Alt/Winなし、未確定文字列の長さが正確に0であること。
既存の未確定文字列は確定・削除・書換えせず、その場合は更新しない。
新規HIMCへ開閉状態と変換モードを引き継ぐ。最初のHIMCは保存し、自作HIMCの再交換時は古い自作HIMCのみ破棄、終了時は元へ戻す。

PID44352で自動検証した結果:

- 全角確定の後、自動モードの5セッションで先頭がU+0041の未変換compositionになることを確認。
- 半角のABC全体をF9でＡＢＣへ変換でき、先頭だけが変換対象から外れないことを確認。
- Shiftを離してEnterを挟まずkaを入力し、保存結果がASCIIのABCと「か」である`ABCか`になることを確認。
- 3文字の未確定ABCがある状態で手動更新を要求すると、`chars_bytes=6`で拒否され、その後のF9全体変換も成功。
- F9で全角へ変換してEnterを挟まず次のShift入力を開始すると、次の先頭はFF21になった。保存結果は`ＡＢＣＡＢＣ`。この境界はFAIL。
- 交換した自作HIMCの破棄、終了時の元HIMC復帰と破棄成功、STOPを確認。

詳細は`results-2026-11-18.json`。受入判定は全体としてPARTIAL、確定後の境界はPASS、未確定の境界はFAIL。
連続Shift保持、左右Shiftの同時操作、CapsLock、別ウィンドウ・別文書へのフォーカス移動、長時間使用は未検証。これらを含む常用向けの実装完了とはしない。

## 再現

PowerShellと既存MinGW (`C:/ProgramData/mingw64/mingw64/bin`) を使用。ダウンロード・システムへのインストール不要。

```powershell
& .\experiments\sakura-tsf\setup-host.ps1
& .\experiments\sakura-tsf\build.ps1
$probeRoot = (Resolve-Path .\experiments\sakura-tsf\host).Path
Start-Process (Join-Path $probeRoot 'sakura_tsf_probe.exe') -ArgumentList '-PROF=TsfProbe20261117', ('"' + (Join-Path $probeRoot 'fixture.txt') + '"')
```

コピーした実行ファイル名だけでは分離できない。サクラの共有メモリ名にはプロファイル名が入るため、`-PROF=TsfProbe20261117`を必ず付ける。
DLLも`sakura_tsf_probe.exe`以外では起動しない。`host/`と`build/`はGit対象外。
setupは既存の設定や試験ファイルを上書きしない。実験用コピーを閉じてからビルドする。
32bitのCRTなしDLLを作るため、既存64bit GCCの`-m32`と、必要なWindows APIだけのi386 import libraryを使用する。

1. 専用fixtureでIMEをONにし、Shift+A/B/Cを入力する。初期状態は通常OFF。Alt+半角/全角相当のキーは実際のON/OFFを確認して使う。
2. F9で全角化、Enterで確定、改行して全角の幅履歴を作る。
3. ツール→TSF composition probeから試験モードを選ぶ。`probe.log`のMODE値で選択を確認する。
4. 再びShift+A/B/Cを入力し、先頭からの幅、compstr/attr/cursor、IME openを確認する。
5. IME ONで未確定文字列が存在する場合のみF9で単語全体が変換対象か確認する。OFF時のF9はエディタ側コマンドに届くため、IME変換試験に数えない。
6. 失敗モードの後は専用ホストを終了し、新規プロセスのauditからやり直す。異常なcompositionを次の成功試験へ持ち越さない。

実行ログは`host/plugins/TsfProbe/probe.log`。入力全体は記録せず、長さ・先頭コードポイント・属性判定・API結果を記録する。
SetTextの`commit_delta=0`は同期呼出し内の値だけであり、その直後の非同期確定を否定しない。
WH_CALLWNDPROCで捕捉できない通知もあるので、IME_RESULTが記録されないこと単独でも確定なしを証明できない。

## 検証条件と片付け

- Windowsの新IMEを維持。常用AHK、インストール先サクラ、通常プロファイルは変更しない。
- 入力はComputer Useのネイティブキー。貼付けやUnicode文字挿入で代用していない。
- 自動送信は`Shift+A`、`Shift+B`、`Shift+C`の各組合せ。Shiftを連続保持した実キーボード入力、左右Shiftの組合せ、高速連打は未検証。
- GCCのコンパイル・リンク終了コード0、PE i386、DLLのEditorStart/Endログと実入力で動作確認。
- 11月17日のモード1～4は受入FAIL。11月18日のモード5は前述の条件付きPASS。
- 最終PID44352は元HIMCの復帰とSTOPを記録して終了。試作プロセス残存0、既存の通常サクラは応答中。
- 試験fixtureは専用ファイル。IME OFF時のF9がアプリ側へ流れた行は、未確定変換の証拠から除外する。

11月17日の失敗条件は上のモード別結果に記録した。TSF書き換え後の部分確定、IMM書き換え後の読戻し不一致、モードや入力スコープを変更した後のIMEオフをそれぞれ観測した。

## 一次資料

- [サクラ DLLプラグイン実装](https://github.com/sakura-editor/sakura/blob/7378fdffa2778bc9af4cef86f6db88cbd64cf8d7/sakura_core/plugin/CDllPlugin.cpp): InvokePlugが引数なしの関数を呼ぶ。
- [サクラ IME実装](https://github.com/sakura-editor/sakura/blob/7378fdffa2778bc9af4cef86f6db88cbd64cf8d7/sakura_core/view/CEditView_Ime.cpp): IMM32によるcomposition処理。調査したmasterは実機版と同一コミットとは限らないため、ABIは実機でも確認した。
- [サクラ オプション](https://sakura-editor.github.io/help/HLP000109.html): -PROFによるプロファイル選択。
- [RequestEditSession](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-itfcontext-requesteditsession): async編集セッション。
- [ITfRange::SetText](https://learn.microsoft.com/en-us/windows/win32/api/msctf/nf-msctf-itfrange-settext): TF_ST_CORRECTIONと編集権限。
- [Predefined Compartments](https://learn.microsoft.com/en-us/windows/win32/tsf/predefined-compartments): conversionはthread manager固有。
- [SetInputScope](https://learn.microsoft.com/en-us/windows/win32/api/inputscope/nf-inputscope-setinputscope): 同一スレッドのHWND、IS_DEFAULTで解除。
- [ImmCreateContext](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immcreatecontext): アプリ側の入力コンテキスト作成。
- [ImmAssociateContext](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immassociatecontext): 以前のHIMCを返す関連付け。破棄前に関連付けを解除する必要がある。
- [ImmDestroyContext](https://learn.microsoft.com/en-us/windows/win32/api/imm/nf-imm-immdestroycontext): 作成したHIMCの解放責任。

資料の確認日: 2026-11-17～18。

## 撤回した半角モード監視と仮文字方式の連携試験

2026-11-22に、専用コピーで `guarded-symbol-probe.ahk` を使用した。このスクリプトはShift＋1とShift＋2を受け止め、仮の英字を送った後、当時の常用IME制御が半角英数モード0/16にするまで待った。試験側からモード設定はしない。

同一スレッドのDLLがIME ON、未確定文字列、カーソル位置を照合する。アプリ外へ返す値は照合に成功した場合のモードだけ。文字列と削除位置の照合後に限りBackspaceを送る。入力開始前から未確定文字列がある場合は元のキーだけを送る。入力途中に照合できなくなった場合は処理が止まり、仮文字が残る可能性がある。

当時は、専用コピーで空の試験文書を開き、半角モード監視と試験用AHKを起動した。Shift英字をF9で全角にして確定し、次の行でShift＋1またはShift＋2を打った。結果は `host/guard.log` とDLLのIMEログで照合した。常用版の半角モード監視は2026-11-23に撤回した。今の常用版を起動する手順では当時の連携を再現できない。再試験する場合、半角モード0/16を供給する処理とShift解放後の日本語復帰条件を専用ホストで確認する。外部プローブのF4／F5による補正は代替候補であり、この連携での同等性は未検証。

Shift＋1とShift＋2の成功時は `PASS seed-mode=0 final-mode=9`、未確定の「か」があるときは `BYPASS` を記録した。F9確定後の検証用ファイルには `！Ｂ`、`か”`、`”Ｂ` が残った。専用コピーのアプリ内診断を使った結果で、常用版単体への組み込みや他アプリでの利用は検証範囲外。
