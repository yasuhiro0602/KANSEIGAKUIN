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
      launchShowDuration: 0,
      // master43：上智の設定と同一形に揃える。保持中の背景色をテーマ色に
      // 固定し、スピナーを出さない（無いと保持の継ぎ目で素地が見える）。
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
