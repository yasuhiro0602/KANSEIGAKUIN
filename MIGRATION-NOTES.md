# master22 — Capacitor 8 + SPM 移行ノート（関学生のミカタ）

Capacitor 7.6.11 + CocoaPods（認証プラグイン 7.5.0）から、上智の実機確定
世代（Capacitor 8.6.3 + SPM、認証プラグイン 8.7.0）へ移行するパッケージ。
認証プラグイン v8 は SPM では GoogleSignIn を標準で含むため、v7 の
「Google サブスペック未指定で Google ログインが無反応」問題は
構成そのものから消える。

## 変更ファイル（repo ルート相対）

- `package.json` / `package-lock.json` — @capacitor/core・cli・ios を
  ^8.6.3（lock は上智と同じ解決版数 8.6.3 に固定）、
  @capacitor-firebase/authentication ^8.7.0、splash-screen ^8.0.2、
  local-notifications ^8.3.1。下記「意図的な差分 6」参照。
- `ios/App/App.xcodeproj/project.pbxproj` — 上智の pbxproj を構造の型に
  変換: Pods 参照・[CP] フェーズを全除去、CapApp-SPM パッケージ参照を
  追加、debug.xcconfig を base config に、deployment target 15.0、
  developmentRegion ja。関学の識別子は保持: bundle com.kwansei.mikata、
  MARKETING_VERSION 1.0、Release = Manual + "Kwansei Mikata App Store"
  + "Apple Distribution" + DEVELOPMENT_TEAM 58RP7QNSTN、
  CampusFencePlugin.swift / BridgeViewController.swift の登録（従来の
  オブジェクト ID のまま）。
- `ios/App/App/AppDelegate.swift` — 上智の構造に合わせて
  configurationForConnecting（SceneDelegate 返却）を追加。URL 転送は維持。
- `ios/App/App/Info.plist` — UIApplicationSceneManifest を追加
  （上智と同一値）。他の関学の値（ja、カメラ・位置情報文言、URL
  スキーム、UIBackgroundModes location）は不変。
- `ios/App/App/capacitor.config.json` — cap sync 再生成
  （skipNativeAuth: true、backgroundColor #002D72 を確認済み）。
- `check-native-prereqs.sh` — CocoaPods 前提の Google サブスペック検査を
  廃止し、「Podfile が無いこと」「CapApp-SPM/Package.swift に
  CapacitorFirebaseAuthentication が含まれること」の検査に置換。
- `.github/workflows/build-ios.yml` — `pod install` ステップを削除、
  Archive を `-workspace App.xcworkspace` から `-project App.xcodeproj` に変更。
- `README.md` — SPM 前提の記述に更新。

## 追加ファイル

- `ios/App/CapApp-SPM/`（Package.swift は cap sync 生成・iOS 15 /
  capacitor-swift-pm exact 8.6.3、.gitignore、README.md、
  Sources/CapApp-SPM/CapApp-SPM.swift）
- `ios/App/App/SceneDelegate.swift`（新規）
- `ios/App/App/ja.lproj/InfoPlist.strings`、
  `ios/App/App/en.lproj/InfoPlist.strings`（新規。下記 8）
- `ios/debug.xcconfig`、`ios/App/App.xcodeproj/project.xcworkspace/`
  （IDEWorkspaceChecks.plist）

## 削除が必要なファイル（zip では消えないので貼り付け式側で削除する）

- `ios/App/Podfile`
- `ios/App/App.xcworkspace/`（フォルダごと）
- `ios/capacitor-cordova-ios-plugins/CordovaPlugins.podspec`
- `ios/capacitor-cordova-ios-plugins/CordovaPluginsStatic.podspec`
  （残り2つは cap sync が CI 実行時に自動で消すが、先に消してよい）

## 意図的な差分（上智と揃えなかった点と理由）

1. **CampusFence の配線**: 上智は SPM パッケージ（plugins/campus-fence）、
   関学は従来どおり App ターゲット内の Swift ファイル＋
   BridgeViewController 登録を維持。そのため SceneDelegate の root は
   `CAPBridgeViewController()` ではなく `BridgeViewController()`。
2. **プラグイン構成**: プッシュ全廃の方針により push-notifications と
   background-geolocation は入れない（関学は従来も未使用）。よって
   CapApp-SPM のプラグインは3つ（上智は6つ）、AppDelegate に APNs 転送
   メソッドは無く、UIBackgroundModes は location のみ。
3. **Deployment target 14.0 → 15.0**: Capacitor 8 / CapApp-SPM が
   iOS 15 を要求するため必須の変更（上智も 15.0）。
4. **MARKETING_VERSION は 1.0 のまま**（関学の現行ストア版数。上智の
   1.0.3 は上智固有の値）。
5. **テーマ色**: backgroundColor・SceneDelegate の窓背景は関学ブルー
   #002D72、スプラッシュ画像セット名は "Splash"（上智は "SplashArt"）。
6. **`firebase` JS 依存を package.json から削除**: 認証プラグイン v8 が
   optional peer として firebase@^12.6.0 を要求し、従来の ^11.10.0 と
   競合して `npm install` が ERESOLVE で失敗したため。実害なしの根拠:
   シェル内コードは firebase パッケージを import しておらず、Web 側は
   index.html が gstatic CDN の Firebase 10.12.2 を直接読み込む。
   上智の package.json にも firebase 依存は無い。
7. **typescript は ^5.9.3 のまま**（上智は ^7.0.2。dev 専用でビルド
   結果に影響しないため変更を最小化）。
8. **InfoPlist.strings（ja/en）を新規追加**: 上智の構造に合わせ、
   関学自身の文言で作成。Info.plist 本体の文言は不変（フォールバック
   として残る）。

## ローカルで確認済み（根拠）

- `npm install` 成功。解決版数は上智の lock と一致（core/cli/ios
  8.6.3、authentication 8.7.0、splash-screen 8.0.2、
  local-notifications 8.3.1）。
- `npx cap sync ios` が SPM モードで成功（2回実行して安定）。
  Package.swift は iOS 15 / capacitor-swift-pm exact 8.6.3 で生成。
- `audit_native_vs_sophia.py`: hard な食い違いなし（exit 0）。警告は
  CampusFencePlugin.swift のコード層差分のみ（従前からある関学固有
  実装の差分。設定監査ではクラッシュを否定できない、という警告）。
- `typecheck/run-typecheck.sh`: OK（対象は CampusFencePlugin.swift と
  BridgeViewController.swift。SceneDelegate / AppDelegate はスタブ
  ハーネスの対象外）。
- `check-native-prereqs.sh`: Linux 上で OK。

## 未検証（CI と実機でしか証明できない）

- SPM パッケージ解決と xcodebuild Archive が通るか（変換した pbxproj
  の実ビルド）。
- `-project` 指定での App スキーム解決（共有スキームは従来も未コミット
  で、-workspace 運用で動いていた。同条件だが未証明）。
- Google ログインの完走、SceneDelegate 化後の起動・スプラッシュ順序、
  自動出席 — すべて実機確認が完了条件。
