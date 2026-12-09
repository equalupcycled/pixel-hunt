#!/usr/bin/env python3
"""Static checks for the iOS project (runs on Linux, no Xcode needed). Exit 1 on any failure."""
import json, plistlib, re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / 'ios'
APP = IOS / 'App' / 'App'
fails = []
def check(name, ok, info=''):
    print(('PASS ' if ok else 'FAIL ') + name + (f'  {info}' if info and not ok else ''))
    if not ok: fails.append(name)

# Info.plist
pl = plistlib.loads((APP / 'Info.plist').read_bytes())
check('Info.plist parses', isinstance(pl, dict))
check('ITSAppUsesNonExemptEncryption = false', pl.get('ITSAppUsesNonExemptEncryption') is False)
for k in ('NSUserTrackingUsageDescription', 'GADApplicationIdentifier', 'SKAdNetworkItems', 'GADIsAdManagerApp'):
    check(f'Info.plist has no {k}', k not in pl)
check('display name Pixel Hunt', pl.get('CFBundleDisplayName') == 'Pixel Hunt')
check('portrait only', pl.get('UISupportedInterfaceOrientations') == ['UIInterfaceOrientationPortrait'] and 'UISupportedInterfaceOrientations~ipad' not in pl)
check('version from build settings', pl.get('CFBundleShortVersionString') == '$(MARKETING_VERSION)' and pl.get('CFBundleVersion') == '$(CURRENT_PROJECT_VERSION)')

# Xcode project
pbx = (IOS / 'App' / 'App.xcodeproj' / 'project.pbxproj').read_text()
check('bundle id com.cachebrands.pixelhunt', set(re.findall(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);', pbx)) == {'com.cachebrands.pixelhunt'})
check('MARKETING_VERSION 1.2.0 (all configs)', set(re.findall(r'MARKETING_VERSION = ([^;]+);', pbx)) == {'1.2.0'})
check('CURRENT_PROJECT_VERSION is a number', all(v.isdigit() for v in re.findall(r'CURRENT_PROJECT_VERSION = ([^;]+);', pbx)) and 'CURRENT_PROJECT_VERSION' in pbx)
check('iPhone only (TARGETED_DEVICE_FAMILY = 1)', set(re.findall(r'TARGETED_DEVICE_FAMILY = ([^;]+);', pbx)) == {'1'})
check('pbxproj braces balance', pbx.count('{') == pbx.count('}') and pbx.count('(') == pbx.count(')'))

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

# Plugins / ads / IAP exclusion
cfg = json.loads((APP / 'capacitor.config.json').read_text())
check('only AppPlugin in packageClassList', cfg.get('packageClassList') == ['AppPlugin'], cfg.get('packageClassList'))
check('iOS config has no AdMob block', 'AdMob' not in cfg.get('plugins', {}))
pkg = (IOS / 'App' / 'CapApp-SPM' / 'Package.swift').read_text()
check('Package.swift has only CapacitorApp plugin', 'CapacitorApp' in pkg and not re.search(r'admob|native-purchases|NativePurchases', pkg, re.I))
bad = []
for f in IOS.rglob('*'):
    if f.is_file() and f.stat().st_size < 3_000_000 and f.suffix.lower() not in ('.png', '.jpg', '.webp', '.mp3', '.ogg', '.wav'):
        t = f.read_text(errors='ignore')
        in_web = 'public' in f.relative_to(IOS).parts
        # web bundle: no AdMob IDs at all (its js/iap.js only names the plugin and is inert on iOS); native files: no ad/ATT/StoreKit code
        pat = r'ca-app-pub-|pub-\d{10,}' if in_web else r'ca-app-pub-|pub-\d{10,}|GADApplicationIdentifier|NSUserTrackingUsageDescription|GoogleMobileAds|StoreKit|NativePurchases|AdMob'
        if re.search(pat, t):
            bad.append(str(f.relative_to(ROOT)))
check('no AdMob IDs / ATT / StoreKit references anywhere under ios/', not bad, bad)
idx = (APP / 'public' / 'index.html')
check('bundled index.html is the iOS build (data-ios, no data-store/ads-test)', idx.exists() and 'data-ios="1"' in idx.read_text() and 'data-store' not in idx.read_text()[:400] and 'data-ads-test' not in idx.read_text()[:400])
print('RESULT', 'ALL PASS' if not fails else f'{len(fails)} FAILED')
sys.exit(1 if fails else 0)
