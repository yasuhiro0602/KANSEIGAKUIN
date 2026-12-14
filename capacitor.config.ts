import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.kwansei.mikata',
  appName: '関学生のミカタ',
  webDir: 'www',
  plugins: {
    SplashScreen: {
      // Web 側の確定描画後に Web コードが hide() する（保持方式）。
      // 自動で消すとイラスト→単色画面→時間割の隙間ができるため false。
      launchAutoHide: false,
      launchShowDuration: 0,
    },
    FirebaseAuthentication: {
      skipNativeAuth: false,
      providers: ['google.com', 'apple.com'],
    },
    // CapacitorHttp は絶対に有効化しない（enabled: true の全画面
    // fetch/XHR パッチで Firebase Auth の signInWithCredential が壊れた
    // 前例あり）。iCal 取得はプラグイン API の直接利用のみで、
    // プラグイン設定が無くても API 自体は使える。
  },
};

export default config;
