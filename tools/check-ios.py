#!/usr/bin/env python3
"""Static checks for the iOS 1.4.0 project (runs on Linux, no Xcode needed). Exit 1 on any failure."""
import json, plistlib, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / 'ios'
APP = IOS / 'App' / 'App'
fails = []
def check(name, ok, info=''):
    print(('PASS ' if ok else 'FAIL ') + name + (f'  {info}' if info and not ok else ''))
    if not ok: fails.append(name)

IOS_APP_ID = 'ca-app-pub-8973868878563106~1594207015'
IOS_INTER  = 'ca-app-pub-8973868878563106/9131429029'
IOS_REWARD = 'ca-app-pub-8973868878563106/6387368692'
RETIRED_PUB = '4049928022565768'

# Info.plist
pl = plistlib.loads((APP / 'Info.plist').read_bytes())
check('Info.plist parses', isinstance(pl, dict))
check('ITSAppUsesNonExemptEncryption = false', pl.get('ITSAppUsesNonExemptEncryption') is False)
check('GADApplicationIdentifier matches Cache Brands iOS App ID', pl.get('GADApplicationIdentifier') == IOS_APP_ID, pl.get('GADApplicationIdentifier'))
check('NSUserTrackingUsageDescription present', isinstance(pl.get('NSUserTrackingUsageDescription'), str) and len(pl['NSUserTrackingUsageDescription'].strip()) > 10)
skads = [d.get('SKAdNetworkIdentifier') for d in (pl.get('SKAdNetworkItems') or []) if isinstance(d, dict)]
check('SKAdNetworkItems present with Google AdMob IDs', len(skads) >= 40 and 'cstr6suwn9.skadnetwork' in skads, f'count={len(skads)}')
check('Info.plist has no GADIsAdManagerApp', 'GADIsAdManagerApp' not in pl)
check('display name Pixel Hunt', pl.get('CFBundleDisplayName') == 'Pixel Hunt')
check('portrait only', pl.get('UISupportedInterfaceOrientations') == ['UIInterfaceOrientationPortrait'] and 'UISupportedInterfaceOrientations~ipad' not in pl)
check('version from build settings', pl.get('CFBundleShortVersionString') == '$(MARKETING_VERSION)' and pl.get('CFBundleVersion') == '$(CURRENT_PROJECT_VERSION)')

# Xcode project
pbx = (IOS / 'App' / 'App.xcodeproj' / 'project.pbxproj').read_text()
check('bundle id com.cachebrands.pixelhunt', set(re.findall(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);', pbx)) == {'com.cachebrands.pixelhunt'})
check('MARKETING_VERSION 1.4.1 (all configs)', set(re.findall(r'MARKETING_VERSION = ([^;]+);', pbx)) == {'1.4.1'})
check('CURRENT_PROJECT_VERSION is a number', all(v.isdigit() for v in re.findall(r'CURRENT_PROJECT_VERSION = ([^;]+);', pbx)) and 'CURRENT_PROJECT_VERSION' in pbx)
check('iPhone only (TARGETED_DEVICE_FAMILY = 1)', set(re.findall(r'TARGETED_DEVICE_FAMILY = ([^;]+);', pbx)) == {'1'})
check('pbxproj braces balance', pbx.count('{') == pbx.count('}') and pbx.count('(') == pbx.count(')'))


# Cloud Save / Sign in with Apple / Deep Link checks (1.4.0+)
ent_path = APP / 'App.entitlements'
ent_pl = plistlib.loads(ent_path.read_bytes()) if ent_path.exists() else {}
check('App.entitlements has com.apple.developer.applesignin = [Default]', ent_pl.get('com.apple.developer.applesignin') == ['Default'], ent_pl)
check('pbxproj sets CODE_SIGN_ENTITLEMENTS = App/App.entitlements', 'CODE_SIGN_ENTITLEMENTS = App/App.entitlements;' in pbx)
check('pbxproj compiles CloudBridgePlugin.swift', 'CloudBridgePlugin.swift in Sources' in pbx and (APP / 'CloudBridgePlugin.swift').exists())
url_schemes = [s for t in (pl.get('CFBundleURLTypes') or []) if isinstance(t, dict) for s in (t.get('CFBundleURLSchemes') or [])]
check('Info.plist registers URL scheme com.cachebrands.pixelhunt', 'com.cachebrands.pixelhunt' in url_schemes, url_schemes)

# Icons: every file listed exists, opaque PNG, right size
sets = APP / 'Assets.xcassets' / 'AppIcon.appiconset'
cj = json.loads((sets / 'Contents.json').read_text())
try:
    from PIL import Image   # optional (not guaranteed on the CI Mac): then only file presence is checked
except ImportError:
    Image = None
ok = True; info = ''
for im in cj['images']:
    f = sets / im['filename']
    w = int(im['size'].split('x')[0]) * int(im['scale'].rstrip('x'))
    if not f.exists(): ok = False; info = f'missing {f.name}'; break
    if Image:
        i = Image.open(f)
        if i.size != (w, w) or i.mode != 'RGB': ok = False; info = f'{f.name} {i.size} {i.mode}'; break
check('app icon set complete, opaque RGB', ok and any(i['idiom'] == 'ios-marketing' for i in cj['images']), info)
sb = (APP / 'Base.lproj' / 'LaunchScreen.storyboard').read_text()
check('launch storyboard is valid XML', bool(__import__('xml.dom.minidom', fromlist=['x']).parseString(sb)))

# Plugins: AppPlugin + AdMobPlugin + NativePurchasesPlugin
cfg = json.loads((APP / 'capacitor.config.json').read_text())
pcl = set(cfg.get('packageClassList') or [])
expected_plugins = {'AppPlugin', 'AdMobPlugin', 'NativePurchasesPlugin'}
check('packageClassList registers AppPlugin, AdMobPlugin, NativePurchasesPlugin', expected_plugins.issubset(pcl), sorted(pcl))
pkg = (IOS / 'App' / 'CapApp-SPM' / 'Package.swift').read_text()
check('Package.swift includes CapacitorApp, AdMob, and NativePurchases',
      'CapacitorApp' in pkg and 'CapacitorCommunityAdmob' in pkg and 'CapgoNativePurchases' in pkg, pkg)

# Web bundle checks
idx = APP / 'public' / 'index.html'
idx_head = idx.read_text()[:400] if idx.exists() else ''
check('bundled index.html has data-ios="1" and data-store="1" (no data-ads-test)',
      idx.exists() and 'data-ios="1"' in idx_head and 'data-store="1"' in idx_head and 'data-ads-test' not in idx_head, idx_head)

ads_bundled = APP / 'public' / 'js' / 'ads.js'
ads_txt = ads_bundled.read_text() if ads_bundled.exists() else ''
check('bundled ads.js contains Cache Brands iOS AdMob IDs',
      IOS_APP_ID in ads_txt and IOS_INTER in ads_txt and IOS_REWARD in ads_txt)

iap_bundled = APP / 'public' / 'js' / 'iap.js'
iap_txt = iap_bundled.read_text() if iap_bundled.exists() else ''
check('bundled iap.js maps Remove Ads to App Store ID com.cachebrands.pixelhunt.remove_ads on iOS',
      "iosId: 'com.cachebrands.pixelhunt.remove_ads'" in iap_txt and 'productIdentifier: storeId(id)' in iap_txt
      and 'Object.keys(P).map(storeId)' in iap_txt and 'internalId(tx.productIdentifier)' in iap_txt)

bad = []
for f in IOS.rglob('*'):
    if f.is_file() and f.stat().st_size < 3_000_000 and f.suffix.lower() not in ('.png', '.jpg', '.webp', '.mp3', '.ogg', '.wav'):
        if RETIRED_PUB in f.read_text(errors='ignore'):
            bad.append(str(f.relative_to(ROOT)))
check('0 retired AdMob pub-4049928022565768 IDs anywhere under ios/', not bad, bad)

print('RESULT', 'ALL PASS' if not fails else f'{len(fails)} FAILED')
sys.exit(1 if fails else 0)
