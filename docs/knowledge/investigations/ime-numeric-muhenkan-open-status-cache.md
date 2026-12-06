---
type: investigation
status: current
summary: "IMEオン直後の数字は古いOFFキャッシュで追跡から漏れ、無変換で全角のまま確定する"
tags: "ime, muhenkan, digits, fullwidth, halfwidth, cache"
paths: "無変換・半角全角キーIME制御.ahk"
last_verified: "2026-12-06"
freshness: version-sensitive
---

# IMEオン直後の数字と無変換の半角化

同じ編集欄でIMEがオフのときに数字を打ち、400msのキャッシュが失効する前にIMEをオンにして数字を入力すると再現する。修正前は `TrackImeTextInput` がオフのキャッシュを参照し、未確定の数字を追跡しなかった。`HandleMuhanKey` は無変換の押下時にオンを確認したものの、追跡記録がないためIMEをオフにし、「１２３」が全角のまま確定した。

`TrackImeTextInput` では、Shiftなしの上段数字とテンキー数字について、`IME_GetOpenStatusCached` がオフをキャッシュしていても打鍵時に状態を取り直す。オンを確認した数字は追跡に入り、無変換1回で既存のF10経路を使える。F10は入力中の文字列を半角英数字に変換する。2026-12-06確認。[Microsoft 日本語 IMEのキーボードショートカット](https://support.microsoft.com/ja-jp/windows/hardware/input-devices/microsoft-japanese-ime)

Microsoft IMEの専用Edit欄で `ImmSetOpenStatus` で開閉し、上段の `123` と無変換を順に送り、`ImmGetCompositionStringW` と確定値を読んだ。修正後は無変換1回で未確定文字列が `123` になりIMEはオンのまま、Enterで `123` が確定した。上段1桁とテンキー1桁、Backspaceで数字を一部または全て削除した場合、無変換2回も確認した。
