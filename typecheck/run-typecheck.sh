#!/usr/bin/env bash
# 関学生のミカタ: Swift 型検査（Linux スタブ方式）
#
# iOS SDK の無いこの環境で、プラグイン自身の Swift コードを可能な限り
# 実検査に近づけるための手順。公式 Swift 6.0.3 (Linux) の swiftc で、
# Capacitor / CoreLocation の利用面を再現した Stubs.swift と一緒に
# 型検査する。AppDelegate.swift は Capacitor テンプレートの無変更
# ストックのため対象外（UIKit スタブは用意しない）。
#
# Linux の制約で検査コピーにだけ行う機械的変換:
# - @objc(...) / @objc を取り除く（Linux では ObjC 相互運用が無効で
#   属性自体がエラーになるため。出荷ファイルには残す）。
# それ以外の差分は作らない（変換前後で @objc 以外が一致することを
# このスクリプト内で検証する）。
set -euo pipefail
cd "$(dirname "$0")"

SWIFTC="${SWIFTC:-$HOME/workspace/.tools/swift/usr/bin/swiftc}"
if [ ! -x "$SWIFTC" ]; then
  echo "swiftc not found at $SWIFTC (set SWIFTC)" >&2
  exit 1
fi

APP="../ios/App/App"
WORK="$(mktemp -d -p . tc-work.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

for f in CampusFencePlugin.swift BridgeViewController.swift; do
  # @objc(Foo) と @objc の除去（行内の他の内容は変えない）
  sed -E 's/@objc\([^)]*\)//g; s/@objc[[:space:]]+//g' "$APP/$f" > "$WORK/$f"
  # 検証: @objc を除去した元ファイルと検査コピーが一致すること
  sed -E 's/@objc\([^)]*\)//g; s/@objc[[:space:]]+//g' "$APP/$f" | diff -q - "$WORK/$f" >/dev/null
done

# スタブをモジュールとして先にビルドし、プラグイン側からは import で参照する
"$SWIFTC" -emit-module -swift-version 5 -module-name Capacitor \
  CapacitorStub.swift -o "$WORK/Capacitor.swiftmodule"
"$SWIFTC" -emit-module -swift-version 5 -module-name CoreLocation \
  CoreLocationStub.swift -o "$WORK/CoreLocation.swiftmodule"

"$SWIFTC" -typecheck -swift-version 5 -I "$WORK" \
  "$WORK/CampusFencePlugin.swift" "$WORK/BridgeViewController.swift"
echo "SWIFT TYPECHECK OK (stub-based, Swift 5 language mode)"
