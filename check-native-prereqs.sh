#!/usr/bin/env bash
# ネイティブビルドの前提チェック（MIKATA flight checklist B）。
# 1つでも欠けたら非0で終了し、xcodebuild には進ませない。
# 特に GoogleService-Info.plist の「仮ファイルのまま push」は過去に
# 起動クラッシュ事故になっているため、ここで必ず止める。
set -uo pipefail
cd "$(dirname "$0")"
fail=0
err() { echo "PREREQ FAIL: $1" >&2; fail=1; }

PLIST="ios/App/App/GoogleService-Info.plist"
INFO="ios/App/App/Info.plist"

# plist から値を読む（macOS は PlistBuddy、無ければ python3 にフォールバック）
plist_get() {
  if [ -x /usr/libexec/PlistBuddy ]; then
    /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true
  else
    python3 - "$1" "$2" 2>/dev/null <<'PYEOF' || true
import plistlib, sys
try:
    with open(sys.argv[1], "rb") as f:
        print(plistlib.load(f).get(sys.argv[2], ""))
except Exception:
    pass
PYEOF
  fi
}

if [ ! -f "${PLIST}" ]; then
  err "${PLIST} がありません。Firebase コンソールで iOS アプリ（com.kwansei.mikata）を登録し、本物を配置してください"
else
  if grep -q "REPLACE-ME\|YOUR_\|example\|Example" "${PLIST}"; then
    err "${PLIST} にプレースホルダが残っています（仮ファイルは禁止）"
  fi
  REV=$(plist_get "${PLIST}" REVERSED_CLIENT_ID)
  if [ -z "${REV}" ]; then
    err "${PLIST} から REVERSED_CLIENT_ID が読めません"
  elif ! grep -q "${REV}" "${INFO}"; then
    err "Info.plist の URL スキームに REVERSED_CLIENT_ID (${REV}) がありません。CFBundleURLTypes へ追加してください"
  fi
  BUNDLE=$(plist_get "${PLIST}" BUNDLE_ID)
  if [ "${BUNDLE}" != "com.kwansei.mikata" ]; then
    err "GoogleService-Info.plist の BUNDLE_ID が com.kwansei.mikata ではありません（実際: ${BUNDLE}）"
  fi
fi

for k in NSLocationWhenInUseUsageDescription NSLocationAlwaysAndWhenInUseUsageDescription; do
  grep -q "${k}" "${INFO}" || err "Info.plist に ${k} がありません"
done
grep -q "com.apple.developer.applesignin" ios/App/App/App.entitlements \
  || err "App.entitlements に Sign in with Apple がありません"
grep -q "CampusFencePlugin.swift" ios/App/App.xcodeproj/project.pbxproj \
  || err "project.pbxproj に CampusFencePlugin.swift が登録されていません"
# コメント行（// 以降）を除いた実設定だけを見る。config 内の警告コメントに
# 「enabled: true」という文字列が含まれるため、素の grep では誤検知する。
if sed 's://.*$::' capacitor.config.ts | grep -A3 "CapacitorHttp" | grep -q "enabled: *true"; then
  err "CapacitorHttp が有効化されています（ログイン破壊のため禁止）"
fi
# SPM 構成（Capacitor 8 / 上智と同世代）であることの確認。
# CocoaPods 構成（Podfile 有り）への後退と、CapApp-SPM から認証
# プラグインが落ちる事故をここで止める。認証プラグイン v8 は SPM では
# GoogleSignIn を標準で含むため、CocoaPods 時代の 'Google' サブスペック
# 検査は不要（2026-12-16 master22 で置き換え）。
if [ -f "ios/App/Podfile" ]; then
  err "ios/App/Podfile があります（SPM 構成のはず。CocoaPods への後退は禁止）"
fi
grep -q "CapacitorFirebaseAuthentication" ios/App/CapApp-SPM/Package.swift \
  || err "CapApp-SPM/Package.swift に CapacitorFirebaseAuthentication がありません（cap sync で再生成してください）"

if [ "${fail}" -ne 0 ]; then
  echo "check-native-prereqs: FAILED" >&2
  exit 1
fi
echo "check-native-prereqs: OK"
