# iOS app build: NO ads, NO in-app purchases (iOS 1.2.0). usage: python3 tools/test_ios.py URL TAG
# URL = a server for the IOS=1 www/ bundle (STORE unset), or the repo root (then platform detection via a fake Capacitor 'ios' is the guard).
# Runs each page with a fake window.Capacitor {isNativePlatform: true, getPlatform: 'ios'} that records every plugin the game touches
# and fails the test if AdMob or NativePurchases are ever requested. Also checks the Android build path is unchanged (no iOS flag).
import json, sys
from playwright.sync_api import sync_playwright

URL = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8800/'
TAG = sys.argv[2] if len(sys.argv) > 2 else 'local'
fails = []
def check(name, ok, info=None):
    print(('PASS ' if ok else 'FAIL ') + name + ('' if info is None else '  ' + json.dumps(info)))
    if not ok: fails.append(name)

FAKE_CAP = """(() => {
  window.__plugins = [];
  const noop = () => Promise.resolve({});
  const App = { addListener: () => ({ remove: noop }), exitApp: noop, getInfo: () => Promise.resolve({ version: '1.2.0', build: '1' }) };
  window.Capacitor = {
    isNativePlatform: () => true,
    getPlatform: () => 'ios',
    Plugins: { App },
    registerPlugin: name => { window.__plugins.push(name); return new Proxy({}, { get: (t, k) => (k === 'then' ? undefined : noop) }); },
    isPluginAvailable: n => n === 'App',
  };
})()"""

with sync_playwright() as p:
    b = p.chromium.launch()
    c = b.new_context(viewport={'width': 430, 'height': 932}, device_scale_factor=2, is_mobile=True, has_touch=True)
    c.add_init_script(FAKE_CAP)
    reqs = []
    c.on('request', lambda r: reqs.append(r.url))
    pg = c.new_page(); errs = []
    pg.on('pageerror', lambda e: errs.append(str(e)))
    ev = pg.evaluate
    pg.goto(URL, wait_until='networkidle'); ev("localStorage.clear()")
    pg.reload(wait_until='networkidle'); pg.wait_for_timeout(800)
    ev("document.getElementById('ov-daily').classList.add('hidden')")

    d = ev("""({
      mode: IAP.mode, live: IAP.live(), noAds: Ads.noAds, free: Ads.free(), isNative: Ads.isNative, adFree: PH.isAdFree(),
      storeBtns: [...document.querySelectorAll('.store-btn')].map(b => !b.classList.contains('hidden')),
      adfreeBtns: [...document.querySelectorAll('.adfree-buy')].map(b => !b.classList.contains('hidden')),
      privacyChoices: !!document.getElementById('btn-privacy-choices') && !document.getElementById('btn-privacy-choices').classList.contains('hidden'),
      plugins: window.__plugins, adOverlay: !document.getElementById('ov-ad').classList.contains('hidden')
    })""")
    check('IAP off, ads off, nothing marked ad-free', d['mode'] == 'off' and not d['live'] and d['noAds'] and d['free'] and not d['isNative'] and not d['adFree'], d)
    check('no store button and no REMOVE ADS button visible anywhere', not any(d['storeBtns']) and not any(d['adfreeBtns']), d)
    check('no Privacy choices (Google consent) link', not d['privacyChoices'])
    check('AdMob / NativePurchases never requested via registerPlugin', not any(n in ('AdMob', 'NativePurchases') for n in d['plugins']), d['plugins'])
    r = ev("Promise.all([Ads.showInterstitial(), Ads.showRewarded()]).then(r => ({r, ad: !document.getElementById('ov-ad').classList.contains('hidden')}))")
    check('interstitial/rewarded resolve instantly, no ad overlay (rewards granted free)', r['r'] == [True, True] and not r['ad'], r)
    boost = ev("document.getElementById('btn-auto-boost-t').textContent")
    check('boost button has no "AD:" wording', 'AD:' not in boost, boost)
    ev("PH.toTitle && PH.toTitle()")
    check('no AdMob / Google ad network requests', not [u for u in reqs if any(k in u for k in ('googleads', 'admob', 'doubleclick', 'googlesyndication', 'gstatic.com/admob'))], [u for u in reqs if 'google' in u][:5])
    check('no page errors', not errs, errs)

    # Android path unchanged: same page without the iOS markers (no data-ios, platform android) must not be forced off.
    c2 = b.new_context(viewport={'width': 430, 'height': 932}, is_mobile=True, has_touch=True)
    c2.add_init_script(FAKE_CAP.replace("'ios'", "'android'").replace("Plugins: { App }", "Plugins: { App, AdMob: {}, NativePurchases: {} }"))
    pg2 = c2.new_page()
    pg2.goto(URL, wait_until='networkidle')
    has_ios_attr = pg2.evaluate("document.documentElement.hasAttribute('data-ios')")
    if not has_ios_attr:  # repo-root web page: with fake Android plugins, IAP goes native exactly as before
        m = pg2.evaluate("({mode: IAP.mode, native: Ads.isNative})")
        check('platform android keeps native IAP + AdMob paths (Android unchanged)', m['mode'] == 'native' and m['native'], m)
    b.close()
print('RESULT', 'ALL PASS' if not fails else f'{len(fails)} FAILED')
sys.exit(1 if fails else 0)
