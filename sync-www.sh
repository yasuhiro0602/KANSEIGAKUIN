#!/usr/bin/env bash
# 関学生のミカタ: Web アセット（master17）を Capacitor の www/ へ同期する。
# repo 内では master17/、ローカル作業ツリーでは ../master17 を使う（2026-12-16 master16 で repo 同梱に変更。旧 ../master14 参照は CI で落ちた）。
# MIKATA flight checklist A3: index.html が読み込む全ファイルをコピーする。
# コピー除外は sw.js と manifest.webmanifest のみ（Capacitor では不使用）。
# 対象ファイルが1つでも欠けたら即停止する（黙って欠けたままビルドしない）。
set -euo pipefail
cd "$(dirname "$0")"
if [ -f "master17/index.html" ]; then SRC="master17"; else SRC="../master17"; fi
DST="www"

FILES=(
  index.html
  courses-light.js
  plan-meta.js
  deferred-i18n.js
  deferred-regplan.js
  map-data.js
  map-illus.js
  campus-map-uegahara.jpg
  campus-map-seiwa.jpg
  campus-map-sanda.jpg
  campus-map-kitaguchi.jpg
  splash.jpg
  favicon.ico
  privacy.html
  terms.html
)
for i in $(seq 1 15); do FILES+=("courses-rich-${i}.js"); done

missing=0
for f in "${FILES[@]}"; do
  if [ ! -f "${SRC}/${f}" ]; then echo "MISSING: ${SRC}/${f}" >&2; missing=1; fi
done
if [ ! -d "${SRC}/icons" ]; then echo "MISSING: ${SRC}/icons/" >&2; missing=1; fi
if [ "${missing}" -ne 0 ]; then
  echo "sync-www: source assets incomplete; aborting" >&2
  exit 1
fi

rm -rf "${DST}"
mkdir -p "${DST}"
for f in "${FILES[@]}"; do cp "${SRC}/${f}" "${DST}/${f}"; done
cp -R "${SRC}/icons" "${DST}/icons"

# sw.js / manifest.webmanifest は Capacitor では使わないため入れない（checklist A3）
if [ -e "${DST}/sw.js" ] || [ -e "${DST}/manifest.webmanifest" ]; then
  echo "sync-www: sw.js/manifest must not be in www" >&2
  exit 1
fi
echo "sync-www: copied ${#FILES[@]} files + icons/ from ${SRC} to ${DST}"
du -sh "${DST}"
