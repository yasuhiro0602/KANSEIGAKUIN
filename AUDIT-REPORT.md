# master46 統合レポート（2026-12-21）

master45 の全内容＋起動フリップの真因修正（起動時アカウント先行解決／placed 無し pull ガード補強／Sortable 遅延ロード／初回描画でのスプラッシュ解除）を含む上位互換パッケージ。**これ1個だけ使うこと。master45 以前は使わない。** マイページの版数マーカーは「Web master46-13b5」。

実機動画（2026-12-21 15:09、ビルド32 = master45 で撮影）の症状：
スプラッシュ約3秒（途中に単色ネイビーの画面を含む）→ SET B（6科目）の時間割が出る → 直後にグリッドが完全に空になる。マイページは本人のアカウント（Yasuhiro Aoki / @u_2pchrxsw / yasuhiroaoki92@gmail.com）、マーカー master45-c41d 一致を本人が確認済み。つまり master45 は入っていたが、2つの修正とも実機の経路を通っていなかった。本レポートの再現・修正・検証は全て机上（verify/measure-boot46.js）。実機確認はビルド後。

## 起動時の状態適用の全経路（実コードの追跡結果・実行順）

1. ネイティブ LaunchScreen（イラスト、launchAutoHide:false で保持）
2. WebView が index.html を読む。head の critical-bg（html 背景 #002D72＋::before に splash.jpg）。splash.jpg のデコードが間に合わない最初のフレームが**単色ネイビー**になる（動画フレーム11）
3. スプラッシュ IIFE：解除関数を定義。hide() は __ttBootHold 中は 3800ms まで拒否
4. tt-snap-boot：uid マーカー（kwansei-mikata-auth-uid-v1、無ければ firebase:authUser 走査）→ スナップショット `ttsnap-v1::<uid>` を週・版数（fullstate::<uid> から再計算）・形状で照合し、一致したときだけ描く。**失敗経路は全て __ttBootHold=true を残して return する**
5. **Sortable の CDN スクリプト（旧・本文中段の古典スクリプト）がパースを停止**（後述の欠陥C）
6. 本体スクリプト：IN_TT を**ゲストキー**の intt から先読み（7263行）、COURSES を**ゲストキー**の fullstate の placedRecs から先行構築（7031行）、末尾で __persistRestore() を**ゲストキー**（__fsUid=null）で実行し renderTT() ―― **スナップショットが描かれなかった起動では、初回描画はゲストキーの状態になる**
7. Firebase モジュール（module・CDN import）：onAuthStateChanged → __fsSetAccount(解決 uid) が fullstate::<uid> を復元して再描画 ―― **2回目の描画。初回と中身が違いうる** → マーカー書込 → applyLoggedIn → syncStatePull → __stateImport（3回目の適用）
8. boot-gate-fix（スプラッシュ解除判定）、tt-snap-save（__fsUid のキーへスナップショット保存、未ログイン中は全キー消去）

## 欠陥A：時間割が出てから消える（真因は pull ではなくゲストキー→アカウントキーの切替）

### 再現（修正前・実ブラウザ、measure-boot46 R1）
- ゲスト fullstate = SET B（ログインが壊れていた時期に未ログイン状態で登録された残留と推定）、マーカー = uidG、fullstate::<uidG> = 空、スナップショット無し、で起動 → **初回描画は SET B（6科目）** → 認証が uidG に解決（__fsSetAccount）→ **グリッドが0科目**。pull は一切関与しない。ゲスト保存は配置6のまま、uidG 保存は配置0のまま（＝毎回起動で再生される）。
- 変形 R2（マーカー uidX のスナップショット = SET B が描画 → 認証が uidY（空）に解決 → 0科目）も再現。
- master45 の空 pull ガードが発火しなかった理由：この経路は __stateImport を通らないため。

### 原因（コードで確定）
- 認証解決前の初回復元がゲストキー（`kwansei-mikata-fullstate-v1`、uid 無し）を読む一方、アカウント別状態は `::<uid>` にある。端末に「前回ログインしたアカウント」が存在しても、初回描画はゲストの残留状態になり、認証解決時の切替で本人の（空の）状態に置き換わる。

### 修正（master17/index.html、永続化セクション冒頭＋__fsSetAccount）
- **起動時アカウント先行解決**：tt-snap-boot と同じ根拠（uid マーカー→SDK 永続化の走査）で、アカウント別 fullstate が実在（v:1 として読める）場合に限り、そのアカウントを起動時の保存先として先行解決する。初回復元・初回描画は最初から本人の状態だけになる。ゲスト状態が描かれるのは、端末にログイン済みアカウントが無い場合だけ。
- __fsSetAccount は、先行解決したアカウントと同一 uid の初回確定では従来の切替処理をそのまま通す（同一キーの再読込で冪等。regplan 切替・再描画・通知同期などの副作用を欠かさない）。確定後の同一 uid 呼び出しは従来どおり即戻る。

### 検証（修正後・measure-boot46 R1/R2）
- R1：初回描画は本人の状態（空）で SET B は一切出ない。空でもスプラッシュは初回描画で解除（実測 808ms）。ログイン後もフリップ無し。その後クラウドから本人の SET A が届けばそのまま反映される（自己修復の確認）。
- R2：初回描画はマーカーのアカウント（uidX）のスナップショット＝本人の状態のみ。別アカウント（uidY）への解決は正規のアカウント切替として1回だけ切り替わり、その後安定する。

## 欠陥B：placed 無し・inTT 有りの pull がガードをすり抜けて空にする

### 再現（修正前・measure-boot46 R3）
- アカウント = SET A の状態で、pull 文書が「inTT = A の科目コード有り・placed = {}・updatedAt 新」を返すと、**取り込みが適用され（ガード無発動）、グリッドが0科目になり、light 統合後も復旧しなかった**。ガードの数え方が inTT をフォールバックで数えていたため「配置12件」と誤認していた。

### 修正（__stateImport の空 pull ガード）
- 配置の数え方から inTT フォールバックを削除し、**描画される配置（placed）の数だけで判定**する。「描画がゼロになる取り込み」は inTT の有無によらず弾く。

### 検証（修正後・R3）
- ガード発動・取り込み拒否、light 統合前後とも SET A のまま。

## 欠陥C：スプラッシュ約3秒（パースを止める CDN スクリプト＋解除条件）

### 計測（修正前・measure-boot46 R5、CPU 4倍スロットル＋Sortable 取得を 2500ms 遅延）
- 初回描画 3025ms / スプラッシュ解除 3261ms。bootdiag の内訳：head 157ms → gate 275ms → **firstRender 2883ms**（gate→firstRender の約2.6秒が、古典スクリプトとして本文中段に置かれた Sortable CDN 取得待ちでパースが止まっていた区間と一致）。ネイティブ版は SW が無く、毎回実ネットワーク取得になる。机上ハーネス（高速／遮断で即失敗する回線）では現れなかった。
- 同梱 www の実測：index.html 1.9MB、courses-light.js 7.0MB（遅延ロード済み＝初回描画を塞がない）、courses-rich-*.js 各 6.7MB 前後×15（遅延）、deferred-regplan.js 5.5MB（遅延）、plan-meta.js 1.7MB（遅延）。初回描画を同期で塞いでいたのは Sortable 取得と本体パースだけ。
- 単色ネイビーの局面は WebView 初回フレーム（背景色のみ先行し splash.jpg 未デコード）で、時間への寄与は小さい。

### 修正
- **Sortable を起動経路から外し、初回描画後に遅延ロード**（window.__ensureSortable）。利用側（ドロワー並び替え initDrawerSortable／タブ並び替え）は全て window.Sortable の有無でガード済みのため、ロード完了後に初期化だけやり直す。失敗時は並び替えのみ無効（従来はアプリ全体が止まっていた）。
- **boot-gate の保持経路に「初回描画完了（__ttFirstRenderDone）」での解除を追加**。先行解決により初回描画＝本人の確定した端末内状態になったため、科目ゼロのアカウントでも pull/light 完了や 3500ms 上限を待たない。

### 検証（修正後・R5、同条件）
- 初回描画 1648ms / スプラッシュ解除 2163ms（bootdiag firstRender 1390ms）。2500ms の取得遅延に初回描画が引きずられなくなった。残りは 1.9MB 文書＋本体スクリプトのパース／実行そのもの（4倍スロットル下の実測）。

## 回帰確認（机上）
- measure-boot46：15/15 PASS（R1–R5）
- 基本ハーネス harness-master17：33/33 PASS
- measure-snapboot：ALL PASS（2回連続）。期待値の適応2件（いずれも注記済み）：①起動5（v2 破棄）― 先行解決で実行中ページの保存先が ::u1 になり、テストが裏で書き戻した保存が pagehide 保存で戻されるため、破棄理由が形状不一致→版数不一致に移った（「旧形式は描かれず破棄される」不変条件は維持。実機では保存の書き手はアプリ自身のみで、この操作自体が存在しない）。②起動1–2 の保存先写し替え（measure-snapboot / measure-boot45 の letAppSaveSnapshot）― アプリ自身が ::uid へ保存済みの場合は写し替えをしないようガードを追加（化石化したゲストキーの上書きで版数がずれるのを防止）
- measure-boot45：18/18 PASS（master45 の再現系は全て維持）
- measure-friend44：37/37 PASS / measure-crev44：24/24 PASS
- ネイティブ（AppDelegate.swift / CampusFencePlugin.swift / アイコン）は master45 とバイト同一。CampusFencePlugin.swift MD5 = 66b9f7474a30cba2ad0247fec778f76b

## Web
- index MD5 362e16d52f7527924c015d7f385b1194、sw stamp 362e16d52f、マーカー「Web master46-13b5」。本番＋プレビューへデプロイし、実物 MD5 一致を確認済み。

## 実機で未確認（完了条件）
- 起動の体感速度（スプラッシュの長さ、単色局面の有無）
- 出た時間割が消えない／変わらないこと（本人のアカウントで起動を繰り返して）
- Google ログイン／Apple ログイン
- 友だち時間割の色・寸法、レビュー編集（master44 の机上修正分）
- 正直な未確定点：ゲストキーに SET B が残った経緯と、本人の SET A が端末ローカルのアカウント別 fullstate に無い理由（クラウド文書側の状態）は、端末・コンソール側の記録が無く確定していない。今回の修正は「どの経路でも、本人のアカウント以外の状態が最初に描かれることはない」ことを保証するもので、クラウドに本人の時間割があれば pull でそのまま戻る（R1 で確認）。
