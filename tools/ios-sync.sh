#!/usr/bin/env bash
# Prepare the web bundle for iOS and sync it into the Xcode project (works on Linux and on the Codemagic Mac).
# iOS 1.2.0: NO ads, NO in-app purchases. Only @capacitor/app is compiled in (capacitor.config.json ios.includePlugins).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
IOS=1 bash tools/prepare-native.sh
npx cap sync ios
# The shared capacitor.config.json carries the Android-only AdMob block; keep it (and any AdMob ID) out of the iOS app.
python3 - <<'PY'
import json
from pathlib import Path
p = Path('ios/App/App/capacitor.config.json')
c = json.loads(p.read_text())
c.get('plugins', {}).pop('AdMob', None)
c.pop('android', None)
c.get('ios', {}).pop('note', None)
p.write_text(json.dumps(c, indent=2) + '\n')
print('iOS capacitor.config.json: AdMob/android blocks removed; plugins =', sorted(c.get('plugins', {})), 'packageClassList =', c.get('packageClassList'))
PY
python3 tools/check-ios.py
