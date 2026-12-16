# 関学生のミカタ — ネイティブ土台（master14）

Capacitor 7 / iOS。MIKATA flight checklist に沿って新規構築した土台
（他大学のファイルのコピーではない）。Web 本体は `../master14/` が正本で、
`sync-www.sh` が www/ へ同期する（除外は sw.js と manifest.webmanifest のみ）。

**GitHub リポジトリ（push 先）: https://github.com/yasuhiro0602/KANSEIGAKUIN.git**
このフォルダ（zip を展開した `native/` の中身）が、そのままリポジトリの
ルートになる構成（package.json / ios/ / .github/ がルートに来る）。
push は従来どおり康裕が行う。

master14 の内容は同梱の `PACKAGE-CONTENTS.md` に項目ごとに書いてある。
要点：自動出席の確定仕様（開始時刻基準の出席・欠席の自動記録）、
管理画面の2改善（新しいユーザーのタップ詳細・集計期間切替）、
科目追加の「登録方法」フィルタ、共有仕様（共有OFFでも管理者には
見える）、課題編集画面のカラー欄削除、管理ダッシュボードの使用時間
指標（計測込み）に、master13 で四大学仕様との照合で不足していた3件
（退域なし60分キャップ／粗い測位の再取得／管理詳細への時間割グリッド
直接表示＋空状態の理由区別）を加え、CLMonitor を四大学のクラッシュ
回避形（新規名 v2・既存レコードを消さない・初回はベースラインのみ）
に統一し、master14 でポータル集計（stats/summary）へ usersList
（名前・@ID・ロール・登録日のみ）／teamCount／testCount を追加した
もの。ログイン経路は無変更。
あわせて Firebase iOS アプリ登録が完了し、本物の
`GoogleService-Info.plist` を配置済み（Info.plist の URL スキームに
REVERSED_CLIENT_ID を追加し、pbxproj にも登録済み。
`check-native-prereqs.sh` は OK を確認済み）。

**旧パッケージは do-not-use（使わないこと）:**
- kwansei-native-master9.zip — 入域イベントの保存と入域時刻基準の
  判定のみ。滞在・開始時刻基準の判定、退域保存、CLMonitor 遡及、
  SLC 併用、requestState、共有仕様が入っていない。
- kwansei-native-master10.zip — master9＋管理画面2改善＋登録方法
  フィルタ。自動出席の確定仕様と共有仕様が入っていない。
- kwansei-native-master11.zip — master12 の2件（課題カラー欄の
  削除・使用時間指標）が入っていない。
- kwansei-native-master12.zip — master13 の3件（60分キャップ／
  粗い測位の再取得／管理詳細グリッド＋理由区別）と CLMonitor の
  クラッシュ回避形、本物の GoogleService-Info.plist が入っていない。
- kwansei-native-master13.zip — master14 のポータル集計拡張
  （stats/summary の usersList／teamCount／testCount）が入っていない。

- Bundle ID: `com.kwansei.mikata`
- Firebase プロジェクト: `kwansei-no-mikata`（Web 設定は index.html 内の実 config）
- CapacitorHttp は無効のまま（有効化すると Firebase Auth が壊れる前例あり。
  capacitor.config.ts に設定自体を入れていない）

## 閉じている間の自動出席（master11 設計）

判定の確定仕様：**各授業の開始時刻の時点でキャンパス内にいたら出席、
いなかったら欠席**（自動記録）。材料はネイティブが時刻付きで保存する
入域・退域イベントで、Web 側が滞在（入域〜退域）と証跡の時系列に
再構成して判定する（judgeAttendanceRetro、過去15日を走査）。
退域未記録の滞在（継続中）の有効終端は「最後にキャンパス内と実測
できた時刻 + 60分」（master13 で四大学の確定規則に統一。それ以上は
推測で延ばさない）。粗い測位（精度250m超）は捨てず、少し置いて
ワンショット測位を取り直す（master13）。
欠席は「開始時刻にいなかった」ことが証跡から証明できる場合だけ付け、
材料が無い場合は何も記録しない。開始後入域は欠席（自動の遅刻は
付けない：遅刻閾値が既存仕様に無いため）。

```
[ネイティブ] CampusFencePlugin.swift
  ・region monitoring（4キャンパス）: 入域 → ワンショット測位 →
    入域イベント {type:"enter", lat, lon, accuracy, timestamp=入域時刻,
    fenceId, source?} を UserDefaults に保留。退域 → {type:"exit",
    timestamp, fenceId} も保存。監視は起動時に自動復元。
  ・SLC 併用: startMonitoringSignificantLocationChanges を監視開始と
    同時に開始（位置情報「常に許可」が前提）。SLC で起こされた場合、
    フェンス内なら source:"slc" の入域として保存、範囲外なら
    {type:"evidence", inside:false} の証跡として保存。
  ・CLMonitor（iOS 17+）: 起動時に再生成し、自前保存状態と
    record(for:) の lastEvent を比較＋ events イテレーションで、
    終了中に取りこぼした入退域を回収。入域は source:"clmonitor"・
    CLMonitor 記録時刻で保留へ（座標が無いため、起動時のワンショット
    測位で今もフェンス内にいる場合のみ）。iOS 17 未満は従来経路。
    master13: 四大学のクラッシュ回避形に統一 — モニター名は新規名
    "CampusFenceMonitor.v2"（旧名には触らない）、既存の record /
    condition を削除しない（監視停止時も聞き取りを止めるだけ）、
    生成は単一保持＋started フラグで多重起動防止、初回読取は
    ベースラインのみ（保存状態が無いフェンスは発火させず記録だけ）。
  ・requestState: JS から呼べる。在域なら fix（時刻付き）を返す。
[Web: master11] 起動時 nativeGeoSync → fenceStart → registerFences 後に
  getPendingFixes() で保留分を回収（入域・退域・証跡に振り分け、
  全て対になってから判定）＋ requestState で「今いる」場合の証跡登録。
  ライブの fenceEnter / fenceExit も同じ判定に集約される。
```

保証の区別（正直な限界）:
- 強制終了（スワイプ）中のリアルタイム記録は Apple DTS の公式見解
  どおり保証できない（回避方法は未文書化）。ジオフェンス＋SLC 併用は
  再起動の可能性を上げる対策に留まる。
- CLMonitor の lastEvent はアプリが処理したイベントまでしか進まない
  （未処理の変化は反映されない）。終了中の複数回の出入りは record
  からは最後の状態しか分からず、拾い切れない場合がある。
- requestState は「次に開いたとき」に記録が付く代替策で、過去の開始
  時刻にいたことの証明にはならない。
- 強制終了・再起動に関するユーザー向け案内文はアプリ内・ストア文案
  のどこにも入れていない（仕組み側だけで対応する方針）。

プラグイン契約（Web ⇔ Swift で一致させること）:
- メソッド: registerFences({regions:[{id,lat,lon,radiusM}]}) /
  unregisterFences() / requestCurrentFix() -> fix /
  getPendingFixes() -> { fixes: [...] }（返した分はクリア） /
  getAuthorizationStatus() -> { status } / requestAlwaysUpgrade() -> { status } /
  requestState() -> { inside, fenceId?, fix? }
- イベント: fenceEnter（fix）, fenceExit（{type:"exit", timestamp, fenceId}）,
  fenceAuth（{ status }）
- fix: { latitude, longitude, accuracy?（m。無効な測位では省略）,
  timestamp（epoch ミリ秒）, fenceId?, type?（"enter" / "evidence"）, source?
  （"slc" / "clmonitor" / "state"） }
- status: "always" | "whenInUse" | "denied" | "restricted" | "notDetermined"

## 同梱物

- `PACKAGE-CONTENTS.md` — 入れたものの一覧（文章版）
- `capacitor.config.ts` / `package.json`（Capacitor 7.6 系で固定）
- `sync-www.sh` — ../master14 の全アセットを www/ へ（不足があれば停止）
- `typecheck/` — Swift のスタブ型検査（Capacitor / CoreLocation の
  利用面を再現したスタブ＋公式 Swift で swiftc -typecheck を回す
  スクリプト。出荷物ではない）
- `ios/` — cap add ios 生成後に以下をカスタマイズ済み:
  - `App/App/CampusFencePlugin.swift`（自作プラグイン本体）
  - `App/App/BridgeViewController.swift`（プラグイン登録。Main.storyboard の
    初期 VC はこのクラス）
  - `App/App/GoogleService-Info.plist`（本物。Firebase iOS アプリ
    登録済み・2026-12-15 配置。pbxproj の Resources に登録済み）
  - `App/App/Info.plist`（位置情報の日本語説明文2種＋UIBackgroundModes:
    location＋Google サインイン用の URL スキーム）
  - `App/App/App.entitlements`（Sign in with Apple。pbxproj に
    CODE_SIGN_ENTITLEMENTS 設定済み）
  - AppIcon（正式アイコン候補C 1024）/ Splash（時計台イラスト 2732）
  - 依存は SPM（`App/CapApp-SPM/Package.swift`、cap sync が再生成）に
    SplashScreen / LocalNotifications / FirebaseAuthentication
    （@capacitor-firebase/authentication 8.7）を配線済み。v8 では
    GoogleSignIn が標準で含まれる（CocoaPods 時代の Lite 問題は消滅）。
    PushNotifications は入れていない（プッシュ全廃の方針どおり）
- `check-native-prereqs.sh` — ビルド前の前提ゲート（下記）
- `.github/workflows/build-ios.yml` — macOS ランナーでの
  Archive → TestFlight アップロード（手動実行）

## ユーザー待ち（これが揃うまで TestFlight には上げられない）

済んだもの:
- **GitHub リポジトリ作成**（2026-12-15）:
  https://github.com/yasuhiro0602/KANSEIGAKUIN.git — このフォルダの
  中身をそのままルートに置く構成。push は康裕が行う（従来運用）。
  push 後は Actions タブで `.github/workflows/build-ios.yml`
  （Archive → TestFlight）を手動実行する。
- **Firebase iOS アプリ登録**（2026-12-15）: iOS アプリ
  （com.kwansei.mikata）登録済み。本物の `GoogleService-Info.plist`
  を配置し、Info.plist の CFBundleURLTypes に REVERSED_CLIENT_ID
  （com.googleusercontent.apps.1092272841899-uisil0ed6hctt84d3k9n4q77o2hhgdf1）
  を追加、pbxproj の Resources にも登録済み
  （`check-native-prereqs.sh` は OK）。
- **Firestore 本番ルール**（2026-12-15 確認）: 2026-12-11 公開版に、
  管理者が他ユーザーの users/{uid}/private/state を get できる規定が
  含まれている（isAdmin() は users 文書の role == "admin" 判定）。
  管理画面の前提はルール側では成立している。

残っているもの:
1. **Apple Developer**: App ID（com.kwansei.mikata、Sign in with Apple
   有効化）、配布用証明書・プロビジョニングプロファイルの作成。
2. **Firebase Authentication の Apple プロバイダ**: Team ID / Key ID /
   秘密鍵（.p8）は全て未入力（2026-12-15 確認。康裕の Apple
   Developer 作業待ち）。Services ID `com.kwansei.mikata.service` は
   作成済みで、パッケージ側は従来どおり Services ID 前提。
3. **App Store Connect**: アプリ作成（輸出コンプライアンスは
   「上から2番目（標準の暗号化）」→ フランス配信 No → 保存）。
4. **GitHub Secrets 登録**（ファイルから直接。貼り付け base64 は事故の元）:
   BUILD_CERTIFICATE_BASE64 / P12_PASSWORD / KEYCHAIN_PASSWORD /
   PROVISIONING_PROFILE_BASE64 / APPLE_TEAM_ID /
   ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_P8_BASE64
5. **管理者ロールの付与**: 現時点で Firestore の users コレクションは
   存在せず、Authentication のユーザーも0件（まだ誰もログインして
   いない）。運営者が一度ログインして users 文書が作られた後に、
   role: "admin" を付与する（付与自体はジュリアン側で可能）。
6. **実機確認**（完了条件）: Google ログイン / Apple ログイン /
   スプラッシュ→時間割 / 位置情報（アプリを閉じた状態で入域→
   開始時刻に在域で出席・開始前に退域で欠席・材料なしの日は無記録、
   を実機で確認するまで自動出席は「完成」ではない）。

## ローカルでの作業手順（macOS）

```sh
npm ci
bash sync-www.sh          # master16（repo 同梱）→ www/
npx cap sync ios
bash check-native-prereqs.sh
open ios/App/App.xcodeproj
```

GitHub へ push する場合（康裕の運用）: このフォルダの中身一式を
https://github.com/yasuhiro0602/KANSEIGAKUIN.git のルートへ置いて
push し、Actions の build-ios ワークフローを手動実行する。

## 未検証（この環境では確認できないもの）

- Swift の実コンパイルと iOS 実機挙動（この作業環境は Linux で
  Xcode が無い）。master13 では従来の静的確認から一歩進め、
  公式 Swift 6.0.3（Linux）＋ Capacitor / CoreLocation の利用面を
  再現したスタブで `swiftc -typecheck`（Swift 5 言語モード）を
  実施し、エラー0件を確認済み（`typecheck/run-typecheck.sh`、
  わざと型エラーを入れた対照実験でも検出できることを確認）。
  ただし実 SDK との完全な一致は GitHub Actions / Mac の初回
  ビルドでしか確認できない。
- ログインの実機確認（GoogleService-Info.plist は本物を配置済み
  だが、関学アプリにはまだ誰もログインしていない）。
- 位置情報の実挙動（ジオフェンス発火・SLC 起動・CLMonitor の保持
  範囲）は実機でのみ確認できる。ハーネスは Web 側判定ロジックと
  ブリッジのモック挙動までの検証。
