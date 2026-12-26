#!/usr/bin/env bash
# Prepare the web bundle for iOS and sync it into the Xcode project (works on Linux and on the Codemagic Mac).
# iOS 1.3.0: Cache Brands AdMob ads + StoreKit 2 IAP (@capacitor/app, @capacitor-community/admob, @capgo/native-purchases).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
IOS=1 STORE=1 bash tools/prepare-native.sh
npx cap sync ios
python3 - <<'PY'
import json
from pathlib import Path
p = Path('ios/App/App/capacitor.config.json')
c = json.loads(p.read_text())
c.pop('android', None)
c.get('ios', {}).pop('note', None)
p.write_text(json.dumps(c, indent=2) + '\n')
print('iOS capacitor.config.json: plugins =', sorted(c.get('plugins', {})), 'packageClassList =', c.get('packageClassList'))
PY
python3 tools/check-ios.py
