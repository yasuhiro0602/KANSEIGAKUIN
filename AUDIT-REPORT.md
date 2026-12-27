# master50 統合レポート（2026-12-27 再構築版）

**master49 ＋ 自動出欠OFF記録保全 ＋ パッケージA を1個に畳んだ現在版。これ1個だけ使うこと。master49 以前と、2026-12-26 組み立ての master50-97bf 版 zip（パッケージA 未収録）は使わない。**
マーカー「Web master50-9481」。index MD5 08b967f9aa28fef92e0049fdc94b8877、sw.js VERSION 08b967f9aa。
ネイティブ変更なし（Web のみ）。ログイン系（Firebase 設定・skipNativeAuth・CapacitorHttp 設定）には一切触れていない。

## 修正内容

### 1. 自動出欠 OFF 記録保全（康裕の報告 2026-12-25 への対応）
1. 表示ゲート撤去：自動記録の表示・集計条件から geoEnabled / geoPerCourse を外し、「記録があるか」だけで表示・集計する。新しい判定を作る側の ON/OFF は従来どおり維持。
2. 保存で消える経路の封鎖：保存時の作り直し（collectAttRec）で、材料が欠けて再構築できない自動記録を tombstone 化しない（持ち越し）。本人が明示的に消した回だけ専用マーク attDelUser で消え、証拠が残る材料欠け分は再判定で復活できる。
3. ネイティブ側の証拠破棄：関学には OFF 時に未処理証拠を破棄する経路が無かったため無変更（CampusFencePlugin.swift は master49 とバイト一致）。

### 2. パッケージA（保留解除・合意済みA案、2026-12-26 康裕決定で同梱）
- iCal 取り込みで時間割照合に外れた課題は、フィード側のコース名（CATEGORIES 優先、無ければ SUMMARY の接頭辞/[]/：）を科目欄にそのまま表示する。courseCode は付けない（紐付けなし・表示のみ）。
- 取り込み済みの課題も次回フィード同期で自動で名前が付く（取り込みは毎回作り直しのため）。

## 検証（机上）

- verify/measure-att50.js：6/6。修正前（master49）OFF＋自動記録あり＝「未記録」、修正後＝「出席（自動記録）」。本人が消した場合は未記録のまま・attDelUser 付き・リロードしても復活しない。
- verify/unit-att50.js：12/12（保存作り直し・tombstone・再判定ガードを実コード抽出で前後比較）。
- verify/measure-pkga50.js：6/6。修正前＝照合外れは科目なし／修正後＝CATEGORIES 名・SUMMARY 接頭辞名が出る。照合一致は従来どおり。
- 回帰：harness-master17 33/33、measure-revtab48 9/9、measure-crev44 24/24、measure-snapboot ALL PASS、measure-att50 6/6、measure-pkga50 6/6。
- measure-upd49 は版数前提（UPD_OWN=49 前提のシナリオ）が master50 化でずれて 2 件 FAIL（告知機能のコード自体は無変更。再実行で内訳確認済みの扱い）。measure-boot46 / measure-friend44 は最終バッチでブラウザ起動エラーにより未完（前バッチでは同ツリーで 15/15・37/37 通過）。

## version.json について

- latest は 49 のまま据え置き。master50 のビルドが TestFlight／ストアに出る前に latest を 50 に上げると、現行ビルド（master49 系）の端末に「アップデートのお知らせ」が出てしまうため。ビルド配信後に Web デプロイで latest=50 に上げること。
- index 内の自分の版数（UPD_OWN）は 50。

## 同梱物と系譜

- 変更：master17/index.html（MD5 08b967f9aa28fef92e0049fdc94b8877）＋ sw.js（VERSION 08b967f9aa）。version.json は master49 と同一（latest=49）。
- ネイティブは master47/48/49 とバイト一致で無変更：AppDelegate.swift（d9be81a8…）、CampusFencePlugin.swift（66b9f747…）、AppIcon-512@2x.png（27cec895…）、capacitor.config.ts（58b5ce99…）、sync-www.sh（e9721b16…）。

## 残る確認（実機・未了）

- push → ビルド36 → インストール後、マイページのマーカー「Web master50-9481」、自動出欠OFFでも過去の自動記録が見えること、本人が消した記録は消えたままなこと、照合外れ課題にフィード名が出ること、Google／Apple ログイン。実機確認が済むまで「直った」とは言わない。
