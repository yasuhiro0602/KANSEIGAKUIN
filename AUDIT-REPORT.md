# 関学生のミカタ 自動出席チェーン全段監査レポート（master24）

位置づけ：ログイン側は master22 v2 で Capacitor 8／SPM 世代ごと解消済み（実機未証明）。本パッケージ（master24）は、その上に自動出席の漏れ修正を全部載せた統合版である。土台は現行 main（= master22 v2 のツリー）。

凡例：= コードの実値で確認した事実、= ハーネス等の机上検証、= 実機・実授業日でしか証明できない。

監査対象：Web = master16/（index.html の判定系、map-data.js のフェンス形状）→ 修正版 master17/。Native = native-cap8/ios/App/App/CampusFencePlugin.swift（812行）。仕様 = 確定仕様（開始時刻基準・滞在区間・60分キャップ・証明できる場合のみ欠席・不明は記録しない・本人記録優先）と上智 round61 の保持モデル（14日遡及・判定した分だけ ack・判定前の証拠を捨てない）。

---

## 段1：証拠の発生段（許可・フェンス登録・SLC・CLMonitor）

### コードで確認した事実
- 許可→登録の経路：設定トグルON（master17/index.html:7412-7416）で geoEnabled=true → nativeGeoSync() → nativeGeoStart() → fenceStart() → plugin.registerFences({regions: CAMPUS_FENCES})（index.html:8040-8060）。起動時も init 末尾の nativeGeoSync()（index.html:19194）で同じ経路に入る。
- Swift 側 registerFences（CampusFencePlugin.swift:342-368）は定義を UserDefaults（CampusFence.regions.v1）へ保存 → restoreMonitoredRegions で監視開始＋全 region の requestState → 未決定なら requestAlwaysAuthorization。
- Always 化：registerFences は未決定時のみ要求。WhenInUse のままの場合はマップタブの説明カード経由でのみ requestAlwaysUpgrade が呼ばれる（index.html:8388-8410、locUpgradeShouldShow は「iOS・ON・whenInUse・未表示」条件、表示は1回だけ＝仕様どおり）。
- SLC 開始条件：startSLCIfNeeded（Swift:195-205）は「フェンス定義が保存済み＋許可あり（Always/WhenInUse）」で、restoreMonitoredRegions と許可変更時のみ呼ばれる。
- CLMonitor 生成条件：startCLMonitorIfAvailable（Swift:229-247）は iOS 17+ のみ、restoreMonitoredRegions からのみ呼ばれる。モニター名 CampusFenceMonitor.v2、初回読取はベースラインのみ、レコード削除なし（四大学のクラッシュ回避形どおり）。
- フェンスはキャンパス単位の固定4件（科目・時間割には依存しない）ため、「授業登録後にフェンスを張り直す」必要自体が無い（登録漏れの概念がない）ことを確認。

### 疑わしいまま残る点
- restoreMonitoredRegions は監視済み region をスキップするため、将来アプリ更新で CAMPUS_FENCES の半径・中心を変えても、既存端末では古い形状の監視が残る（今回は形状変更なしのため実害なし）。
- CLMonitor の events ストリームがエラーで落ちた場合、started フラグは戻るが、再開は次回 restoreMonitoredRegions（次回起動か再登録）まで起きない。
- 許可が WhenInUse のままだと終了状態からの再起動検知は iOS の仕様上弱い。これはコードの欠陥ではなく、Always 化がユーザー操作（説明カード→設定）に依存する構造そのもの。で観察が必要。

### 直した点
- なし（発生段の呼び出し経路に、コードで証明できる欠落は見つからなかった）。

### 実機で見るべき観察点
- 初回ON→許可ダイアログ（日本語）→Always 化の導線が実際に辿れるか。
- アプリを閉じた状態でキャンパスに入り、開始時刻を跨いだとき、次回起動で記録が付くか（発生段の全てが実機依存）。

---

## 段2：保存段（ネイティブ保留・Web スナップショット）

### コードで確認した事実
- ネイティブ保留：UserDefaults キー CampusFence.pendingFixes.v1 に入域・退域・証跡を一括保存（Swift storePendingFix:158-164）。書き込みはイベント発生のたび即時。
- 保留上限が100件で、入域・退域・SLC範囲外証跡が同じキューを共用し、SLC範囲外証跡は未消費の測位更新のたびに無制限に積まれていた（Swift didUpdateLocations の証跡分岐）。通学中の SLC だけで上限を使い切り、removeFirst で未判定の入退域が落ちる経路があった。
- Web 保存：__save（index.html:18738-）が localStorage（アカウント別キー __fsKey）へ同期書き込み＋800ms 間隔の自動保存＋pagehide 保存。geo（autos/open/stays/ev）はスナップショットに含まれる（index.html:18693）。
- __save は localStorage.setItem の「前」に __lastSaved を更新していたため、容量超過等で setItem が失敗すると、その状態は二度と保存もクラウド同期予約もされなかった（失敗が握りつぶされる構造と複合）。

### 直した点
- Swift：maxPending 100 → 500。あわせて SLC範囲外証跡の間引き（最後尾が30分以内の範囲外証跡なら追加しない。欠席判定が使うのは「開始時刻より前で最後の証跡」だけなので判定は変わらない）。
- Swift：SLC 証跡・SLC 入域の時刻を「配信時刻（now）」から「測位そのものの時刻（loc.timestamp）」へ（開始時刻の前後を取り違えないため。鮮度チェックで最大5分のずれは従来から許容済み）。
- Web：__save の順序を是正（setItem 成功後に __lastSaved を更新。ローカル保存の失敗はクラウド同期の予約を止めない）。

---

## 段3：回収段（drain・トリガー）

### コードで確認した事実
- getPendingFixes（Swift:415-420）は read-and-delete。Web 側は registerOpenStay／handleFenceExit が同期的に __save する＋800ms 自動保存があるため、削除→保存の喪失窓は小さいことを確認。
- drain のトリガーは「冷起動（fenceStart）」と「設定トグルON」だけだった。アプリが終了されずバックグラウンドにいた間にネイティブへ貯まった入退域は、前面復帰しても回収されなかった（fenceStart はフェンス登録済みだと早期 return し、drain は登録直後しか走らない。geoRecheck はワンショット測位しかしていなかった）。
- drain の1件処理で例外が出ると残りの fix が処理されないままループを抜け、ネイティブ側は削除済みのため二度と届かなかった（try/catch はプラグイン呼び出し側にしか無かった）。

### 直した点
- geoRecheck（前面復帰・5分間隔タイマーの両方から呼ばれる）に drainPendingFenceFixes を追加。
- drain の per-fix 処理を try/catch で包み、処理後に __save() を明示実行。

---

## 段4：判定段（開始時刻判定とその入力）

### コードで確認した事実
- judgeAttendanceRetro（index.html:7880-）：過去15日（当日含む）を走査、開始時刻を過ぎたコマだけ判定。入力の
...[truncated 6719 chars]