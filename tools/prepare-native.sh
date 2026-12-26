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
# IOS=1: iOS store build (sets both data-ios="1" and data-store="1": real AdMob + StoreKit 2 IAP, hides Android "Get the app" link).
# STORE=1: Android store build (real AdMob + Google Play Billing). ADS_TEST=1: Google test ads (debug test APK).
STORE_FLAG="${STORE:-0}"
if [ "${IOS:-0}" = "1" ]; then STORE_FLAG=1; fi
python3 - <<'PY' "$WWW/index.html" "$STORE_FLAG" "${ADS_TEST:-0}" "${IOS:-0}"
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text()
t = t.replace('<html lang="en">', '<html lang="en" data-native="1"' + (' data-store="1"' if sys.argv[2] == '1' else '')
              + (' data-ads-test="1"' if sys.argv[3] == '1' else '')
              + (' data-ios="1"' if sys.argv[4] == '1' else '') + '>', 1)
p.write_text(t)
PY
# Guard: retired AdMob publisher ID must never ship in any bundle.
if grep -rn "4049928022565768" "$WWW" >/dev/null 2>&1; then
  echo "ERROR: retired AdMob pub ID 4049928022565768 found in $WWW" >&2
  exit 1
fi
echo "Prepared $WWW (store build: $STORE_FLAG, test ads: ${ADS_TEST:-0}, ios: ${IOS:-0})"
