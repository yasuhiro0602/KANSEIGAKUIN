import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.kwansei.mikata',
  appName: '関学生のミカタ',
  webDir: 'www',
  // WebView の背景色（テーマ色）。無いとスプラッシュと初回描画の間に
  // 既定色の画面が挟まる（上智で確定した対策を関学テーマ色で適用）。
  backgroundColor: '#002D72',
  plugins: {
    SplashScreen: {
      // Web 側の確定描画後に Web コードが hide() する（保持方式）。
      // 自動で消すとイラスト→単色画面→時間割の隙間ができるため false。
      launchAutoHide: false,
      // master47：launchShowDuration は絶対に 0 にしないこと。
      // @capacitor/splash-screen iOS の showOnLaunch は
      // launchShowDuration == 0 のとき showSplash を呼ばずに return
      // するため、0 だとプラグイン保持そのものが無効になり、iOS が
      // 起動イラストを落とした瞬間から Web の初回描画まで素地の
      // WebView（backgroundColor の単色）が露出する（実機：イラスト
      // →真っ青→イラスト、2026-12-21 ビルド33）。既定値 500 のまま
      // にすれば保持が有効になり、launchAutoHide:false なので 500ms
      // は表示下限ではなく Web の hide() まで保持される（上智
      // round47 と同形・同実機症状の修正）。master43 で 0 を入れた
      // のがこの欠陥の混入経路。
      // 保持中の背景色をテーマ色に固定し、スピナーを出さない。
      backgroundColor: '#002D72',
      showSpinner: false,
    },
    FirebaseAuthentication: {
      // プラグインは資格情報の取得だけを行い、サインインは Firebase JS
      // SDK の signInWithCredential で行う（上智の実機確定形）。
      // false だとプラグイン側でもネイティブサインインが走り、同じ資格
      // 情報が二重に使われて auth/missing-or-invalid-nonce
      // (Duplicate credential) でログインが失敗する（2026-12-16 実機）。
      skipNativeAuth: true,
      providers: ['google.com', 'apple.com'],
    },
    // CapacitorHttp は絶対に有効化しない（enabled: true の全画面
    // fetch/XHR パッチで Firebase Auth の signInWithCredential が壊れた
    // 前例あり）。iCal 取得はプラグイン API の直接利用のみで、
    // プラグイン設定が無くても API 自体は使える。
  },
};

export default config;
