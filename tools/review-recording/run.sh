#!/usr/bin/env bash
# Codemagic ios-sim-recording: build the IOS=1 app for the simulator (no signing), boot the newest iPhone simulator,
# record the screen with simctl while an XCUITest plays the game. Output: $OUT/pixelhunt-review.mp4 + logs.
# Written for macOS /bin/bash 3.2 (no mapfile, no associative arrays, no process substitution).
set -u
set -o pipefail
set +e   # never abort on a failing command; every failure is logged and handled below

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/review-out"
mkdir -p "$OUT"
cd "$ROOT" || exit 1
LOG="$OUT/run.log"
exec >>"$LOG" 2>&1
say() { echo "[$(date '+%H:%M:%S')] $*"; }

say "== bash $BASH_VERSION"
say "== xcode"; xcodebuild -version

say "== runtimes"; xcrun simctl list runtimes

say "== pick newest standard iOS runtime + newest iPhone"
PICK="$(python3 "$ROOT/tools/review-recording/pick_sim.py")"
PRC=$?
RUNTIME=""; DEVTYPE=""; DEVNAME=""
if [ "$PRC" -eq 0 ] && [ -n "$PICK" ]; then
  printf '%s\n' "$PICK" > "$OUT/pick.txt"
  read -r RUNTIME DEVTYPE DEVNAME < "$OUT/pick.txt"
fi
DEVNAME="${DEVNAME//_/ }"
say "pick rc=$PRC runtime=${RUNTIME:-} devicetype=${DEVTYPE:-} name=${DEVNAME:-}"

UDID=""
if [ -n "$RUNTIME" ] && [ -n "$DEVTYPE" ]; then
  UDID="$(xcrun simctl create "Review $DEVNAME" "$DEVTYPE" "$RUNTIME")"
  say "create rc=$? udid=$UDID"
fi
if [ -z "$UDID" ]; then
  say "!! create failed or no pick; trying an existing available iPhone simulator"
  xcrun simctl list devices available
  UDID="$(python3 "$ROOT/tools/review-recording/pick_sim.py" --fallback-device)"
  say "fallback udid=$UDID"
fi
echo "${DEVNAME:-?} (${RUNTIME:-?}) udid=${UDID:-none}" > "$OUT/device.txt"
if [ -z "$UDID" ]; then
  say "!! no simulator available; stopping"
  exit 1
fi

xcrun simctl boot "$UDID"; say "boot rc=$?"
xcrun simctl bootstatus "$UDID" -b; say "bootstatus rc=$?"
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 || true
say "waiting 20s for SpringBoard"; sleep 20

say "== build for testing (iphonesimulator, no signing)"
xcodebuild build-for-testing \
  -project ios/App/App.xcodeproj -scheme AppReviewRecording -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath "$ROOT/dd" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  > "$OUT/build.log" 2>&1
BRC=$?
say "build-for-testing exit $BRC"
{ grep -E "error:|warning: .*(UITest|Test)" "$OUT/build.log" || true; } | head -40 || true
tail -15 "$OUT/build.log"
if [ "$BRC" -ne 0 ]; then
  say "!! build failed; stopping"
  exit 1
fi

APP="$( (find "$ROOT/dd/Build/Products" -maxdepth 3 -name 'App.app' -path '*iphonesimulator*' -print 2>/dev/null || true) | head -n 1 || true)"
say "app=$APP"
if [ -z "$APP" ]; then say "!! App.app not found"; exit 1; fi
xcrun simctl install "$UDID" "$APP"; say "install app rc=$?"
RUNNER="$( (find "$ROOT/dd/Build/Products" -maxdepth 3 -name 'AppUITests-Runner.app' -print 2>/dev/null || true) | head -n 1 || true)"
if [ -n "$RUNNER" ]; then xcrun simctl install "$UDID" "$RUNNER"; say "install runner rc=$?"; fi
xcrun simctl ui "$UDID" appearance light || true
sleep 3

say "== record + test"
rm -f "$OUT/raw.mp4"
rm -rf "$OUT/test.xcresult"
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mp4" > "$OUT/record.log" 2>&1 &
REC=$!
sleep 4
xcodebuild test-without-building \
  -project ios/App/App.xcodeproj -scheme AppReviewRecording -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath "$ROOT/dd" \
  -resultBundlePath "$OUT/test.xcresult" \
  > "$OUT/test.log" 2>&1
TRC=$?
say "test exit $TRC"
sleep 2
kill -INT "$REC" 2>/dev/null || true
wait "$REC" 2>/dev/null
say "recorder stopped"
{ grep -E "PHREC|error:|failed|passed|\*\* TEST" "$OUT/test.log" || true; } | head -150 || true
tail -5 "$OUT/record.log"
ls -la "$OUT"
exit 0
