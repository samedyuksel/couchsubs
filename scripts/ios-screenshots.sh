#!/bin/zsh
# SPDX-License-Identifier: AGPL-3.0-only
# iPhone ve iPad uygulamasının mağaza ve site ekran görüntüleri: uygulama simülatörde derlenir, vitrin durumunda
# (COUCHSUBS_SHOWCASE; couchsubs-ios/CouchSubs/Showcase.swift) ekran ekran açılıp çekilir. Türkçe ve İngilizce, koyu tema,
# 9.41 ve dolu pil. Ağa, konsola ve TV'ye bağlanılmaz.
#
# Gerekenler: Xcode, xcodegen, third-party/build/CChiaki.xcframework'te simülatör dilimi
#   (SLICES=iphonesimulator ./scripts/build-chiaki-ios.sh).
# Kullanım: scripts/ios-screenshots.sh [çıktı klasörü]
# Çıktı: <klasör>/{iphone,ipad}/NN-ad-{tr,en}.png (iPhone 1179x2556, altyazı ekranı 2556x1179; iPad 2064x2752)
# Ayarlar: DEVICES="iphone ipad", LANGS="tr en" (ya da SCREENSHOT_LANG=tr|en|all; screenshots.yml), VERSION=<uygulamada görünen sürüm>, DERIVED=<derleme klasörü>,
#   APP=<hazır CouchSubs.app; derleme atlanır>, WAIT=<ekran başına saniye>,
#   CHECK=1: mağazaya girmeyen ayar sayfaları da çekilir (yerleşim denetimi, "kontrol-" önekiyle),
#   CONTENT_SIZE=accessibility-large gibi: büyük yazıyla (dosya adına eklenir).
set -euo pipefail
ROOT=${0:A:h:h}
OUT=${1:-$ROOT/build/ios-screenshots}
DERIVED=${DERIVED:-$ROOT/build/ios-screenshots-dd}
VERSION=${VERSION:-1.0.33}
WAIT=${WAIT:-9}
CONTENT_SIZE=${CONTENT_SIZE:-}
if [[ -z "${LANGS:-}" ]]; then
  [[ ${SCREENSHOT_LANG:-all} == all ]] && LANGS="tr en" || LANGS=$SCREENSHOT_LANG
fi
BUNDLE=com.couchsubs.ios
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p "$OUT"
OUT=${OUT:A}

if [[ -z "${APP:-}" ]]; then
  (cd "$ROOT/couchsubs-ios" && xcodegen generate --quiet)
  LOG=$(mktemp)
  xcodebuild -project "$ROOT/couchsubs-ios/CouchSubs.xcodeproj" -scheme CouchSubs -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" \
    MARKETING_VERSION="$VERSION" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build > "$LOG" 2>&1 \
    || { grep -E "error:" "$LOG" | sort -u; tail -40 "$LOG"; exit 1; }
  rm -f "$LOG"
  APP="$DERIVED/Build/Products/Debug-iphonesimulator/CouchSubs.app"
fi
[[ -d "$APP" ]] || { echo "HATA: uygulama yok: $APP" >&2; exit 1; }

# Ekran | vitrin kipi | ek ortam değişkeni (yoksa boş)
SHOTS=(
  "01-ana|idle|"
  "02-ceviri-suruyor|running|"
  "03-altyazi-ekrani|running|COUCHSUBS_SUBTITLES=1"
  "04-paketler|running|COUCHSUBS_ROUTE=packs"
  "05-ayarlar|running|COUCHSUBS_ROUTE=tab:settings"
  "06-ayarlar-altyazi|running|COUCHSUBS_ROUTE=subtitles COUCHSUBS_SCROLL=look"
  "07-konsol-eslestirme|idle|COUCHSUBS_SETUP_STEP=console"
  "08-altyazi-hedefi|idle|COUCHSUBS_SETUP_STEP=output"
)
if [[ -n "${CHECK:-}" ]]; then
  SHOTS+=(
    "kontrol-ayarlar-ceviri|idle|COUCHSUBS_ROUTE=translation"
    "kontrol-ayarlar-altyazi|idle|COUCHSUBS_ROUTE=subtitles"
    "kontrol-ayarlar-altyazi-alt|idle|COUCHSUBS_ROUTE=subtitles COUCHSUBS_SCROLL=bottom"
    "kontrol-ayarlar-okuma|idle|COUCHSUBS_ROUTE=reading"
    "kontrol-ayarlar-okuma-alt|idle|COUCHSUBS_ROUTE=reading COUCHSUBS_SCROLL=bottom"
    "kontrol-ayarlar-cihazlar|idle|COUCHSUBS_ROUTE=devices"
    "kontrol-ayarlar-cihazlar-alt|idle|COUCHSUBS_ROUTE=devices COUCHSUBS_SCROLL=bottom"
    "kontrol-ayarlar-uygulama|idle|COUCHSUBS_ROUTE=app"
    "kontrol-ayarlar-uygulama-alt|idle|COUCHSUBS_ROUTE=app COUCHSUBS_SCROLL=bottom"
    "kontrol-ayarlar-gelismis|idle|COUCHSUBS_ROUTE=advanced"
    "kontrol-ana-alt|idle|COUCHSUBS_SCROLL=bottom"
    "kontrol-ceviri-baglaniyor|connecting|"
  )
fi

# En yeni iOS simülatörü ve onda mağazanın istediği piksel boyunu veren cihaz türü: "<runtime> <tür>". iPhone 15 önce gelir:
# Apple Intelligence'ı olmadığından sistem ilk açılışta onun bildirimini göstermez.
simulator() {
  xcrun simctl list runtimes devicetypes -j | python3 -c '
import json, sys
data = json.load(sys.stdin)
runtimes = [r for r in data["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
if not runtimes: sys.exit("HATA: iOS simülatörü kurulu değil")
runtime = max(runtimes, key=lambda r: [int(p) for p in r["version"].split(".")])
types = {d["name"]: d["identifier"] for d in runtime.get("supportedDeviceTypes") or data["devicetypes"]}
wanted = {"iphone": ["iPhone 15", "iPhone 16", "iPhone 15 Pro", "iPhone 14 Pro"],
          "ipad": ["iPad Pro 13-inch (M5)", "iPad Pro 13-inch (M4)"]}[sys.argv[1]]
found = next((types[w] for w in wanted if w in types), None)
if not found: sys.exit("HATA: %s için simülatör türü yok" % sys.argv[1])
print(runtime["identifier"], found)' "$1"
}

# Simülatörü açar: koyu tema, 9.41, dolu pil (durum çubuğu ayarı her açılışta yeniden yazılır).
boot() {
  xcrun simctl boot "$UDID"
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl ui "$UDID" appearance dark
  if [[ -n "$CONTENT_SIZE" ]]; then xcrun simctl ui "$UDID" content_size "$CONTENT_SIZE"; fi
  xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --operatorName "" --batteryState discharging --batteryLevel 100
}

# Görüntünün üst orta parçası (sistem bildirimi buraya iner); iki çekim karşılaştırılır.
top_part() {
  local width=$(sips -g pixelWidth "$1" | awk '/pixelWidth/{print $2}')
  sips -s format bmp --cropOffset 150 $((width * 3 / 10)) -c 240 $((width / 4)) "$1" --out "$2" >/dev/null
}

# Ekranı çeker; üstüne sistem bildirimi binmişse (ardışık iki çekimin üst parçası farklıysa) geçmesini bekleyip yeniden çeker.
capture() {
  local try
  xcrun simctl io "$UDID" screenshot --type=png "$1" >/dev/null 2>&1
  top_part "$1" "$TEMP/once.bmp"
  for try in 1 2 3; do
    sleep 6
    xcrun simctl io "$UDID" screenshot --type=png "$1" >/dev/null 2>&1
    top_part "$1" "$TEMP/sonra.bmp"
    if cmp -s "$TEMP/once.bmp" "$TEMP/sonra.bmp"; then return 0; fi
    mv "$TEMP/sonra.bmp" "$TEMP/once.bmp"
  done
}

TEMP=$(mktemp -d)
UDID=""
cleanup() { if [[ -n "$UDID" ]]; then xcrun simctl shutdown "$UDID" 2>/dev/null || true; xcrun simctl delete "$UDID" 2>/dev/null || true; UDID=""; fi }
trap 'cleanup; rm -rf "$TEMP"' EXIT

for device in ${=DEVICES:-iphone ipad}; do
  found=$(simulator "$device")
  UDID=$(xcrun simctl create "CouchSubs görüntü $device" "${found#* }" "${found% *}")
  boot
  xcrun simctl install "$UDID" "$APP"
  mkdir -p "$OUT/$device"
  for lang in ${=LANGS}; do
    [[ $lang == tr ]] && locale=tr_TR || locale=en_US
    # iPad durum çubuğundaki tarih sistemin dilindedir: simülatörün dili de değişir, yeniden açılınca geçerli olur.
    xcrun simctl spawn "$UDID" defaults write -g AppleLanguages -array "$lang"
    xcrun simctl spawn "$UDID" defaults write -g AppleLocale "$locale"
    xcrun simctl shutdown "$UDID"
    boot
    for shot in $SHOTS; do
      name=${shot%%|*}; rest=${shot#*|}; mode=${rest%%|*}
      extra=()
      for pair in ${=rest#*|}; do extra+=("SIMCTL_CHILD_$pair"); done
      file="$OUT/$device/$name-$lang${CONTENT_SIZE:+-$CONTENT_SIZE}.png"
      env SIMCTL_CHILD_COUCHSUBS_SHOWCASE=$mode $extra xcrun simctl launch --terminate-running-process "$UDID" $BUNDLE \
        -AppleLanguages "($lang)" -AppleLocale $locale -welcomeSeen YES -coachTourDone YES -lastSessionSeconds 6120 >/dev/null
      sleep $WAIT
      capture "$file"
      # iPhone'da altyazı ekranı yataydır; görüntü cihazın dik karesinde gelir.
      if [[ $device == iphone && $name == *altyazi-ekrani ]]; then
        width=$(sips -g pixelWidth "$file" | awk '/pixelWidth/{print $2}')
        height=$(sips -g pixelHeight "$file" | awk '/pixelHeight/{print $2}')
        if (( width < height )); then sips -r 270 "$file" >/dev/null; fi
      fi
      echo "$file $(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/{printf "%s ", $2}')"
    done
  done
  cleanup
done
