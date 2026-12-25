#!/bin/zsh
# SPDX-License-Identifier: AGPL-3.0-only
# Mac uygulamasının README ve App Store görüntüleri: StoreScreenshotTests uygulamanın kendi ekranlarını koyu temada, örnek
# verilerle birer pencerede açar ve 2x PNG'ye çizer (Ekran Kaydı izni gerekmez). Çıktı: <klasör>/NN-ad-<dil>.png (pencere)
# ve <klasör>/appstore/NN-ad-<dil>.png (tam 2880 × 1800, saydamlık yok). Depoya hiçbir şey yazmaz.
# Kullanım: [VERSION=<uygulamada görünen sürüm>] [SCREENSHOT_LANG=tr|en|all] scripts/mac-screenshots.sh [çıktı klasörü] [DerivedData klasörü]
# CI: gh workflow run screenshots.yml -f platform=mac -f lang=all
set -euo pipefail
ROOT=${0:A:h:h}
OUT=${1:-$ROOT/build/screenshots/mac}
DERIVED=${2:-$ROOT/build/screenshots/derived-mac}
LANGS=(${=SCREENSHOT_LANG:-all})
[[ "$LANGS" == all ]] && LANGS=(tr en)

mkdir -p "$OUT" "$DERIVED" "$ROOT/dist/tv-app"
OUT=${OUT:A}
LOG="$DERIVED/ekran-goruntuleri.log"

run() {
  "$@" > "$LOG" 2>&1 && return
  grep -E "error:|failed|Fatal" "$LOG" | sort -u | head -40
  tail -40 "$LOG"
  exit 1
}

(cd "$ROOT/mac" && xcodegen generate --quiet)
run xcodebuild build-for-testing -project "$ROOT/mac/CouchSubs.xcodeproj" -scheme CouchSubs -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" ${VERSION:+MARKETING_VERSION=$VERSION}
# TEST_RUNNER_ ile başlayan değişken test sürecine öneki atılarak geçer.
export TEST_RUNNER_COUCHSUBS_STORE_SHOTS="$OUT"
for LANGUAGE in $LANGS; do
  REGION=US
  [[ "$LANGUAGE" == tr ]] && REGION=TR
  # Dosya adındaki dil, uygulamanın gerçekten açıldığı dildir.
  run xcodebuild test-without-building -project "$ROOT/mac/CouchSubs.xcodeproj" -scheme CouchSubs -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED" -only-testing:CouchSubsTests/StoreScreenshotTests -testLanguage "$LANGUAGE" -testRegion "$REGION" \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 240
  if [[ -z "$(print -r -- "$OUT"/*-"$LANGUAGE".png(N))" ]]; then
    echo "HATA: $LANGUAGE görüntüsü üretilmedi." >&2
    tail -40 "$LOG"
    exit 1
  fi
done
print -rl -- "$OUT"/*.png "$OUT"/appstore/*.png
