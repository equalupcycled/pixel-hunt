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
  SWIFT_OPTIMIZATION_LEVEL=-O \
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
rm -f /tmp/phrec_ready
# WebKit / app console + GPU/WebContent process messages, to catch canvas purges or web process crashes.
xcrun simctl spawn "$UDID" log stream --style compact --level debug \
  --predicate 'process == "App" OR process CONTAINS "WebContent" OR process CONTAINS "GPU" OR process CONTAINS "Networking" OR process CONTAINS "AppUITests" OR eventMessage CONTAINS[c] "jetsam"' \
  > "$OUT/sim-full.log" 2>&1 &
LOGP=$!
# Start the UI test first. It pre-warms the app (launch + terminate, unrecorded), hides the runner icon and settles on
# the Home Screen page with Pixel Hunt, then prints "PHREC ready" and waits ~3.5 s (recording starts meanwhile); only then does recording start, so the video opens on the Home Screen with no dead air.
# GitHub-hosted Macs: recordVideo can take minutes to start, so start it BEFORE the test and wait for "Recording started".
# The clip is trimmed afterwards to begin at "PHREC ready" (offset written to $OUT/offset.txt).
now() { python3 -c 'import time; print("%.3f" % time.time())'; }
READY_T="$(now)"
echo "$REC_T0 $READY_T" > "$OUT/offset.txt"
say "ready at $READY_T; offset into video: $(python3 -c "print(round($READY_T-$REC_T0,2))")"
j=0
while [ $j -lt 600 ]; do
  if grep -q "Recording started" "$OUT/record.log" 2>/dev/null; then break; fi
  sleep 0.5; j=$((j + 1))
done
REC_T0="$(now)"
say "recorder started after $((j / 2))s (t0=$REC_T0)"
sleep 2
xcodebuild test-without-building \
  -project ios/App/App.xcodeproj -scheme AppReviewRecording -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath "$ROOT/dd" \
  -resultBundlePath "$OUT/test.xcresult" \
  > "$OUT/test.log" 2>&1 &
TP=$!
REC=""
i=0
while [ $i -lt 900 ]; do
  if [ -f /tmp/phrec_ready ] || grep -qE "PHREC [0-9.]+s ready" "$OUT/test.log" "$OUT/sim-full.log" 2>/dev/null; then break; fi
  if ! kill -0 "$TP" 2>/dev/null; then break; fi
  sleep 0.5; i=$((i + 1))
done
if [ -f /tmp/phrec_ready ] || grep -qE "PHREC [0-9.]+s ready" "$OUT/test.log" "$OUT/sim-full.log" 2>/dev/null; then say "test is ready after $((i / 2))s; start recording"; else say "!! no PHREC ready (test pid alive: $(kill -0 "$TP" 2>/dev/null && echo yes || echo no)); recording anyway"; fi
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mp4" > "$OUT/record.log" 2>&1 &
REC=$!
wait "$TP"
TRC=$?
say "test exit $TRC"
sleep 1
kill -INT "$REC" 2>/dev/null || true
wait "$REC" 2>/dev/null
say "recorder stopped"
kill "$LOGP" 2>/dev/null || true
wait "$LOGP" 2>/dev/null
tail -n 20000 "$OUT/sim-full.log" > "$OUT/sim.log" 2>/dev/null || true
rm -f "$OUT/sim-full.log"
{ grep -iE "PixelHunt\]|purged|crash|jetsam|terminated|memory pressure|GPU process|WebContent.*exit" "$OUT/sim.log" || true; } | head -60 || true
{ grep -E "PHREC|error:|failed|passed|\*\* TEST" "$OUT/test.log" || true; } | head -150 || true
tail -5 "$OUT/record.log"
ls -la "$OUT"
# Exit non-zero when there is no usable video or the UI test failed, so Codemagic marks the build failed.
RC=0
if [ ! -s "$OUT/raw.mp4" ]; then say "!! no video: $OUT/raw.mp4 is missing or empty"; RC=1; fi
if [ "$TRC" -ne 0 ]; then say "!! UI test failed (exit $TRC)"; RC=1; fi
if ! grep -q "TEST EXECUTE SUCCEEDED" "$OUT/test.log" 2>/dev/null; then say "!! test.log does not say TEST EXECUTE SUCCEEDED"; RC=1; fi
if [ "$RC" -eq 0 ]; then say "recording OK"; else say "!! recording step FAILED (exit $RC)"; fi
exit $RC
