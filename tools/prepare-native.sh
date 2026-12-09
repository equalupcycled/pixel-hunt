#!/usr/bin/env bash
# Copy the playable web files into www/ for Capacitor (no SW, no screenshots, no tools).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WWW="$ROOT/www"
rm -rf "$WWW"
mkdir -p "$WWW/css" "$WWW/js" "$WWW/icons" "$WWW/img"
cp "$ROOT/index.html" "$ROOT/home.html" "$ROOT/privacy.html" "$ROOT/terms.html" "$ROOT/manifest.webmanifest" "$WWW/"
cp "$ROOT/css/"*.css "$WWW/css/"
cp "$ROOT/js/"*.js "$WWW/js/"
cp "$ROOT/icons/"*.png "$WWW/icons/"
if ls "$ROOT/img/"*.webp >/dev/null 2>&1; then cp "$ROOT/img/"*.webp "$WWW/img/"; fi
# Mark the bundled copy as native so the service worker never registers, even if
# the WebView user-agent check misses Capacitor (it serves https://localhost).
# IOS=1: iOS app build (no ads, no in-app purchases: sets data-ios="1", never data-store).
# STORE=1: Android app build (real AdMob + Google Play Billing). ADS_TEST=1: Google test ads (debug test APK).
python3 - <<'PY' "$WWW/index.html" "${STORE:-0}" "${ADS_TEST:-0}" "${IOS:-0}"
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text()
t = t.replace('<html lang="en">', '<html lang="en" data-native="1"' + (' data-store="1"' if sys.argv[2] == '1' else '')
              + (' data-ads-test="1"' if sys.argv[3] == '1' else '')
              + (' data-ios="1"' if sys.argv[4] == '1' else '') + '>', 1)
p.write_text(t)
PY
# iOS ships with no ads and no purchases: scrub every AdMob ID from the bundled copy of ads.js (it is inert on iOS anyway).
if [ "${IOS:-0}" = "1" ]; then
  python3 - <<'PY' "$WWW/js/ads.js"
import re, sys
from pathlib import Path
p = Path(sys.argv[1]); t = p.read_text()
t = re.sub(r'ca-app-pub-\d+[~/]\d+', '', t)
t = re.sub(r'pub-\d{10,}', '', t)
p.write_text(t)
PY
fi
echo "Prepared $WWW (store build: ${STORE:-0}, test ads: ${ADS_TEST:-0}, ios: ${IOS:-0})"
