#!/usr/bin/env bash
# GitHub Actions: build the iOS app (no ads/IAP, no signing) for the iPhone simulator with a CI-only demo driver injected
# into the bundled web files, boot the newest iPhone, record the screen with simctl, launch the app, wait, stop recording.
set -u; set +e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; OUT="$ROOT/review-out"; mkdir -p "$OUT"; cd "$ROOT" || exit 1
LOG="$OUT/run.log"; exec >>"$LOG" 2>&1
say() { echo "[$(date '+%H:%M:%S')] $*"; }
BUNDLE=com.cachebrands.pixelhunt
PUB="$ROOT/ios/App/App/public"
say "== inject demo driver into $PUB"
ls "$PUB" | head
python3 - "$PUB" "$ROOT/tools/review-recording/demo-driver.js" <<'PY'
import sys, pathlib
pub = pathlib.Path(sys.argv[1]); drv = pathlib.Path(sys.argv[2]).read_text()
g = pub / 'js' / 'game.js'; t = g.read_text()
assert 'window.PH = {' in t
g.write_text(t.replace('window.PH = {', 'window.PH = { botStep: o => botStep(o),', 1))
h = pub / 'index.html'; s = h.read_text()
assert '</body>' in s
h.write_text(s.replace('</body>', '<script>' + drv + '</script></body>', 1))
print('patched game.js (PH.botStep) and index.html (demo driver)')
PY
[ $? -eq 0 ] || { say "!! patch failed"; exit 1; }
PICK="$(python3 "$ROOT/tools/review-recording/pick_sim.py")"; echo "$PICK" > "$OUT/pick.txt"
read -r RUNTIME DEVTYPE DEVNAME < "$OUT/pick.txt"; DEVNAME="${DEVNAME//_/ }"
say "pick runtime=$RUNTIME type=$DEVTYPE name=$DEVNAME"
UDID="$(xcrun simctl create "Review $DEVNAME" "$DEVTYPE" "$RUNTIME")"; say "udid=$UDID"
echo "$DEVNAME ($RUNTIME) udid=$UDID" > "$OUT/device.txt"
[ -n "$UDID" ] || exit 1
say "== build (iphonesimulator, no signing)"
xcodebuild build -project ios/App/App.xcodeproj -scheme App -configuration Debug -sdk iphonesimulator -destination "id=$UDID" \
  -derivedDataPath "$ROOT/dd" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" > "$OUT/build.log" 2>&1
BRC=$?; say "build exit $BRC"; tail -5 "$OUT/build.log"; [ $BRC -eq 0 ] || exit 1
APP="$(find "$ROOT/dd/Build/Products" -maxdepth 3 -name 'App.app' -path '*iphonesimulator*' | head -n 1)"; say "app=$APP"
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b; say "booted"
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3
xcrun simctl ui "$UDID" appearance light
xcrun simctl install "$UDID" "$APP"; say "install rc=$?"
sleep 20
rm -f "$OUT/raw.mp4"
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mp4" > "$OUT/record.log" 2>&1 &
REC=$!
j=0; while [ $j -lt 240 ]; do grep -q "Recording started" "$OUT/record.log" && break; sleep 0.5; j=$((j+1)); done
say "recorder started after $((j/2))s"
sleep 4   # Home Screen, then launch
xcrun simctl launch "$UDID" "$BUNDLE"; say "launched rc=$?"
sleep 100
say "stopping recorder"
kill -INT "$REC"; k=0; while kill -0 "$REC" 2>/dev/null && [ $k -lt 120 ]; do sleep 1; k=$((k+1)); done
say "recorder stopped after ${k}s"
xcrun simctl spawn "$UDID" log show --last 6m --style compact --predicate 'process == "App"' 2>/dev/null | grep -i "PHDEMO" | head -60 > "$OUT/demo-console.txt"
cat "$OUT/demo-console.txt" | cut -c1-200
ls -la "$OUT"
[ -s "$OUT/raw.mp4" ] && say "recording OK" || { say "!! no video"; exit 1; }
