# master47 統合レポート（2026-12-21）

master46 の全内容＋スプラッシュ保持の復旧（capacitor.config.ts の launchShowDuration: 0 を撤去）を含む上位互換パッケージ。**これ1個だけ使うこと。master46 以前は使わない。** マイページの版数マーカーは「Web master47-58b5」。

実機報告（2026-12-21 18:00、ビルド33 = master46）：時間割のフリップ／消失は解消。ただしスプラッシュが「イラスト（ネイティブ起動画面）→ 真っ青（単色ネイビー）→ イラスト（Web スプラッシュ）→ 時間割」の順で、途中に単色の隙間があり、全体に重い・長い。本レポートの調査・計測は全て机上（verify/measure-splash47.js＋実プラグインソースの読解）。実機確認はビルド後。

## 真因：ネイティブのスプラッシュ保持が config の1行で無効化されていた

起動直後の画面遷移は本来、プラグインが LaunchScreen の複製を保持し続ける設計（Web 側 IIFE のコメント・critical-bg のコメントもその前提で書かれている）。しかし実コードはそうなっていなかった：

- @capacitor/splash-screen iOS（v8.0.2、同梱 node_modules の実ソース SplashScreen.swift）：`showOnLaunch()` は `buildViews()` の後、`launchShowDuration == 0` なら **showSplash を呼ばずに return** する。既定値は 500（SplashScreenConfig.swift）。
- 関学の capacitor.config.ts は master43 で `launchShowDuration: 0` を明示していた（「上智と同一形に揃える」つもりの変更だったが、上智はこのキーを**書いていない**＝既定 500 で保持が有効）。このためプラグイン保持は一度も表示されず、iOS が起動イラストを落とした瞬間から Web の初回描画まで、素地の WebView（backgroundColor #002D72）が単色で露出していた。これが動画・実機の「真っ青」局面の正体。
- 上智の capacitor.config.ts のコメントには、まさに同じ症状（illustration -> solid claret -> illustration、実機 builds 42-45）と round47 での修正（保持方式＋Web hide）が記録されている。関学は master41/43 で方式だけを移植し、保持を有効にする既定値の前提を取りこぼしていた。
- ネイティブの画そのものに問題はない：LaunchScreen.storyboard（imageView "Splash"・scaleAspectFill）と Splash.imageset（1170×2532 ほか3サイズ）は Web の splash.jpg と同一原画で、リポジトリ側とも MD5 一致を確認済み（storyboard 11b856ee72c059ae11a6bae4fa38c6a2、splash-1170x2532.jpg b41542bbc2ff8e469a0e643546cafe7f）。**本パッケージでは storyboard／imageset は無変更。**

## 修正（ネイティブ変更は capacitor.config.ts の1点だけ）

- `launchShowDuration: 0` を撤去（既定 500 に戻す）。launchAutoHide:false のため 500 は表示下限ではなく、保持は Web 側の hide()（確定描画後・二重 rAF・フェード無し、既存 IIFE が実装済み）まで続く。あわせて「0 にすると保持自体が無効になる」旨の警告コメントを明記。
- master43 で push 済みの実ファイルとの差分は、この1行の撤去＋コメント差し替えのみ（diff で確認済み）。
- Web 側の変更はマーカーのみ（master46-13b5 → master47-58b5）。index MD5 435759e5543b96617ac286556ed15033、sw stamp 435759e554。
- 同梱ネイティブの系譜確認：AppDelegate.swift（d9be81a85d0fc22ff637228d5bb61959）、CampusFencePlugin.swift（66b9f7474a30cba2ad0247fec778f76b）、AppIcon-512@2x.png（27cec8952a76c504a62e63cb0863c1a7）、sync-www.sh（e9721b160b09dd41931fcdf667a3067c）は master46 パッケージとバイト一致（無変更）。

## 計測（机上・verify/measure-splash47.js、CDP スクリ
...[truncated 2275 chars]