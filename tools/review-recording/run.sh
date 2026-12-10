#!/usr/bin/env bash
# Codemagic ios-sim-recording: build the IOS=1 app for the simulator (no signing), boot the newest iPhone simulator,
# record the screen with simctl while an XCUITest plays the game. Output: $OUT/pixelhunt-review.mp4 + logs.
set -uo pipefail
trap 'echo "!! run.sh line $LINENO: command failed: $BASH_COMMAND"' ERR
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/review-out"; mkdir -p "$OUT"
cd "$ROOT"
exec > >(tee -a "$OUT/run.log") 2>&1 || echo "tee redirect unavailable"
echo "== xcode"; xcodebuild -version
echo "== runtimes"; xcrun simctl list runtimes
echo "== pick newest iOS runtime + newest iPhone"
read -r RUNTIME DEVTYPE DEVNAME < <(python3 - <<'PY'
import json, re, subprocess
rt = json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','-j']))['runtimes']
ios = [r for r in rt if r.get('isAvailable') and r.get('platform','iOS')=='iOS' and 'iOS' in r['name']]
ios.sort(key=lambda r: [int(x) for x in re.findall(r'\d+', r['version'])])
r = ios[-1]
types = r.get('supportedDeviceTypes') or json.loads(subprocess.check_output(['xcrun','simctl','list','devicetypes','-j']))['devicetypes']
iph = [t for t in types if t['name'].startswith('iPhone')]
def key(t):
    n = t['name']; m = re.search(r'iPhone (\d+)', n); gen = int(m.group(1)) if m else 0
    # newest generation; within it prefer "Pro" (6.3") then "Pro Max", then base
    pref = 3 if n.endswith(' Pro') else 2 if 'Pro Max' in n else 1 if re.fullmatch(r'iPhone \d+', n) else 0
    return (gen, pref)
iph.sort(key=key)
t = iph[-1]
print(r['identifier'], t['identifier'], t['name'].replace(' ', '_'))
PY
)
if [ -z "${RUNTIME:-}" ] || [ -z "${DEVTYPE:-}" ]; then
  echo "!! could not pick a simulator; listing again"
  xcrun simctl list runtimes || true; xcrun simctl list devicetypes | grep iPhone || true
fi
DEVNAME="${DEVNAME//_/ }"
echo "runtime=$RUNTIME devicetype=$DEVTYPE name=$DEVNAME"
UDID=$(xcrun simctl create "Review $DEVNAME" "$DEVTYPE" "$RUNTIME" || true)
echo "udid=$UDID"; echo "$DEVNAME ($RUNTIME)" > "$OUT/device.txt"
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 || true
sleep 20   # let SpringBoard settle after first boot

echo "== build for testing (iphonesimulator, no signing)"
xcodebuild build-for-testing \
  -project ios/App/App.xcodeproj -scheme AppReviewRecording -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath "$ROOT/dd" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  > "$OUT/build.log" 2>&1
BRC=$?; echo "build-for-testing exit $BRC"; tail -40 "$OUT/build.log"
[ $BRC -eq 0 ] || exit 0

APP=$(find "$ROOT/dd/Build/Products" -maxdepth 2 -name App.app -path '*iphonesimulator*' | head -1)
echo "app=$APP"
xcrun simctl install "$UDID" "$APP"
# pre-install the test runner too, so its install doesn't happen on camera
RUNNER=$(find "$ROOT/dd/Build/Products" -maxdepth 2 -name 'AppUITests-Runner.app' | head -1)
[ -n "$RUNNER" ] && xcrun simctl install "$UDID" "$RUNNER" || true
xcrun simctl ui "$UDID" appearance light || true
sleep 3

echo "== record + test"
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mp4" > "$OUT/record.log" 2>&1 &
REC=$!
sleep 4
xcodebuild test-without-building \
  -project ios/App/App.xcodeproj -scheme AppReviewRecording -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath "$ROOT/dd" \
  -resultBundlePath "$OUT/test.xcresult" \
  > "$OUT/test.log" 2>&1
TRC=$?; echo "test exit $TRC"
sleep 2
kill -INT $REC; wait $REC
grep -E "PHREC|error|failed|passed" "$OUT/test.log" | head -120
ls -la "$OUT"
