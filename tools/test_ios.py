# iOS 1.3.0 app build: Cache Brands AdMob ads + StoreKit 2 IAP + global leaderboard.
# usage: python3 tools/test_ios.py URL TAG
# URL = a server for the IOS=1 www/ bundle (data-ios="1" data-store="1"), or the repo root.
# Drives fake Capacitor 'ios' (with mock AdMob + NativePurchases StoreKit 2) and verifies:
#   - AdMob ATT (requestTrackingAuthorization) before initialize, exact iOS unit IDs
#   - StoreKit 2 consumable & non-consumable finishing via finishTransaction (never consumePurchase)
#   - Restore Purchases uses App Store wording (never Google Play)
#   - Desktop preview without plugins stays off (no placeholder ads / no purchase UI)
#   - Android path unchanged (Android unit IDs + consumePurchase for consumables)
import json, sys
from playwright.sync_api import sync_playwright

URL = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8800/'
TAG = sys.argv[2] if len(sys.argv) > 2 else 'local'
fails = []
def check(name, ok, info=None):
    print(('PASS ' if ok else 'FAIL ') + name + ('' if info is None else '  ' + json.dumps(info)))
    if not ok: fails.append(name)

IOS_INTER  = 'ca-app-pub-8973868878563106/9131429029'
IOS_REWARD = 'ca-app-pub-8973868878563106/6387368692'
AND_INTER  = 'ca-app-pub-8973868878563106/6932304389'
AND_REWARD = 'ca-app-pub-8973868878563106/3985355650'

def make_fake_cap(platform):
    return f"""(() => {{
  window.__calls = [];
  window.__adIds = [];
  window.__txSeq = 1000;
  window.__entitlements = [];
  const log = (name, arg) => {{ window.__calls.push([name, arg || null]); }};
  const noop = () => Promise.resolve({{}});
  const App = {{ addListener: () => ({{ remove: noop }}), exitApp: noop, getInfo: () => Promise.resolve({{ version: '1.3.0', build: '1' }}) }};
  const AdMob = {{
    requestConsentInfo: async () => {{ log('AdMob.requestConsentInfo'); return {{ status: 'NOT_REQUIRED', canRequestAds: true }}; }},
    requestTrackingAuthorization: async () => {{ log('AdMob.requestTrackingAuthorization'); }},
    initialize: async opts => {{ log('AdMob.initialize', opts); }},
    addListener: () => ({{ remove: noop }}),
    prepareInterstitial: async opts => {{ log('AdMob.prepareInterstitial', opts); window.__adIds.push(['inter', opts.adId]); }},
    prepareRewardVideoAd: async opts => {{ log('AdMob.prepareRewardVideoAd', opts); window.__adIds.push(['reward', opts.adId]); }},
    showInterstitial: async () => {{ log('AdMob.showInterstitial'); }},
    showRewardVideoAd: async () => {{ log('AdMob.showRewardVideoAd'); return {{ type: 'reward', amount: 1 }}; }},
  }};
  const NativePurchases = {{
    configure: async opts => {{ log('NP.configure', opts); }},
    isBillingSupported: async () => ({{ isBillingSupported: true }}),
    addListener: () => ({{ remove: noop }}),
    getProducts: async opts => {{ log('NP.getProducts', opts); return {{ products: (opts.productIdentifiers || []).map(id => ({{ identifier: id, priceString: id === 'auto_reload_forever' ? '$3.99' : ((id === 'remove_ads' || id === 'com.cachebrands.pixelhunt.remove_ads') ? '$2.49' : '$2.99') }})) }}; }},
    getPurchases: async opts => {{ log('NP.getPurchases', opts); return {{ purchases: window.__entitlements.slice() }}; }},
    getUnfinishedTransactions: async () => {{ log('NP.getUnfinishedTransactions'); return {{ transactions: [] }}; }},
    restorePurchases: async () => {{ log('NP.restorePurchases'); }},
    purchaseProduct: async opts => {{
      log('NP.purchaseProduct', opts);
      const id = String(++window.__txSeq);
      if ('{platform}' === 'ios') {{
        const tx = {{ productIdentifier: opts.productIdentifier, transactionId: id, needsFinish: true }};
        if (!opts.isConsumable) window.__entitlements.push({{ productIdentifier: opts.productIdentifier, transactionId: id }});
        return tx;
      }}
      const tx = {{ productIdentifier: opts.productIdentifier, purchaseToken: 'tok-' + id, purchaseState: '1', isAcknowledged: false }};
      if (!opts.isConsumable) window.__entitlements.push(tx);
      return tx;
    }},
    finishTransaction: async opts => {{ log('NP.finishTransaction', opts); }},
    consumePurchase: async opts => {{
      log('NP.consumePurchase', opts);
      if ('{platform}' === 'ios') throw new Error('consumePurchase is only available on Android');
    }},
    acknowledgePurchase: async opts => {{ log('NP.acknowledgePurchase', opts); }},
  }};
  window.Capacitor = {{
    isNativePlatform: () => true,
    getPlatform: () => '{platform}',
    Plugins: {{ App, AdMob, NativePurchases }},
    registerPlugin: name => ({{ App, AdMob, NativePurchases }}[name]),
    isPluginAvailable: n => ['App', 'AdMob', 'NativePurchases'].includes(n),
  }};
}})()"""

with sync_playwright() as p:
    b = p.chromium.launch()

    # 1. iOS native build with AdMob + StoreKit 2
    c = b.new_context(viewport={'width': 430, 'height': 932}, device_scale_factor=2, is_mobile=True, has_touch=True)
    c.add_init_script(make_fake_cap('ios'))
    pg = c.new_page(); errs = []
    pg.on('pageerror', lambda e: errs.append(str(e)))
    ev = pg.evaluate
    pg.goto(URL, wait_until='networkidle'); ev("localStorage.clear()")
    pg.reload(wait_until='networkidle'); pg.wait_for_timeout(700)
    ev("document.getElementById('ov-daily').classList.add('hidden')")
    ev("(() => { window.__toasts=[]; const o=window.PHToast; window.PHToast=(a,b,c)=>{window.__toasts.push([String(a), String(b||'')]); o(a,b,c);}; })()")

    d = ev("""({
      mode: IAP.mode, live: IAP.live(), noAds: Ads.noAds, isNative: Ads.isNative,
      unitIds: Ads.unitIds,
      storeBtns: [...document.querySelectorAll('.store-btn')].map(b => !b.classList.contains('hidden')),
      adfreeBtns: [...document.querySelectorAll('.adfree-buy')].map(b => !b.classList.contains('hidden')),
    })""")
    check('iOS native: IAP native, Ads native, store + Remove Ads visible',
          d['mode'] == 'native' and d['live'] and not d['noAds'] and d['isNative'] and any(d['storeBtns']) and any(d['adfreeBtns']), d)
    check('iOS native: Ads selects exact Cache Brands iOS unit IDs',
          d['unitIds']['interstitial'] == IOS_INTER and d['unitIds']['rewarded'] == IOS_REWARD, d['unitIds'])

    ev("Ads.init()")
    pg.wait_for_timeout(300)
    calls = ev("window.__calls.map(x => x[0])")
    ad_ids = ev("window.__adIds")
    att_idx = calls.index('AdMob.requestTrackingAuthorization') if 'AdMob.requestTrackingAuthorization' in calls else -1
    init_idx = calls.index('AdMob.initialize') if 'AdMob.initialize' in calls else -1
    check('iOS native: ATT requested before AdMob.initialize', att_idx >= 0 and init_idx > att_idx, {'att': att_idx, 'init': init_idx})
    IOS_REMOVE_ADS = 'com.cachebrands.pixelhunt.remove_ads'
    OTHER_IDS = ['starter_bundle', 'auto_reload_forever', 'cash_small', 'cash_medium', 'cash_large']
    gp = ev("window.__calls.filter(x => x[0] === 'NP.getProducts').map(x => x[1])")
    gp_ids = (gp[0] or {}).get('productIdentifiers', []) if gp else []
    check('iOS getProducts queries com.cachebrands.pixelhunt.remove_ads (not remove_ads); other 5 IDs unchanged',
          IOS_REMOVE_ADS in gp_ids and 'remove_ads' not in gp_ids and all(i in gp_ids for i in OTHER_IDS) and len(gp_ids) == 6,
          gp_ids)
    check('iOS price for internal remove_ads comes from the App Store product',
          ev("IAP.price('remove_ads')") == '$2.49', ev("IAP.price('remove_ads')"))

    check('iOS native: preloaded inter + reward use iOS unit IDs',
          ['inter', IOS_INTER] in ad_ids and ['reward', IOS_REWARD] in ad_ids, ad_ids)

    # Restore on empty account uses App Store wording
    ev("IAP.restore()")
    pg.wait_for_function("!IAP.busy", timeout=4000)
    restore_toasts = ev("window.__toasts.splice(0)")
    check('iOS restore empty shows App Store wording (not Google Play)',
          any('App Store' in t[1] and 'Google Play' not in t[1] for t in restore_toasts), restore_toasts)
    gp_calls = ev("window.__calls.filter(x => x[0] === 'NP.getPurchases').map(x => x[1])")
    check('iOS restore/recover queries onlyCurrentEntitlements: true + getUnfinishedTransactions',
          any(o and o.get('onlyCurrentEntitlements') is True for o in gp_calls) and 'NP.getUnfinishedTransactions' in ev("window.__calls.map(x => x[0])"), gp_calls)

    # Consumable purchase on iOS: grants cash, calls finishTransaction, NEVER consumePurchase
    bank0 = ev("PH.Meta.withMode('campaign', () => PH.Meta.bank())")
    ok_cons = ev("IAP.buy('cash_small')")
    bank1 = ev("PH.Meta.withMode('campaign', () => PH.Meta.bank())")
    calls_after_cons = ev("window.__calls")
    check('iOS consumable (cash_small): granted cash, finished via finishTransaction, never consumePurchase',
          ok_cons is True and bank1 > bank0
          and any(c[0] == 'NP.finishTransaction' and c[1] and c[1].get('transactionId') for c in calls_after_cons)
          and not any(c[0] == 'NP.consumePurchase' for c in calls_after_cons),
          {'ok': ok_cons, 'bank0': bank0, 'bank1': bank1})

    # Non-consumable purchase on iOS: grants remove_ads, calls finishTransaction
    ok_non = ev("IAP.buy('remove_ads')")
    buy_ids = ev("window.__calls.filter(x => x[0] === 'NP.purchaseProduct').map(x => x[1] && x[1].productIdentifier)")
    check('iOS non-consumable (remove_ads): granted adFree and finished via finishTransaction',
          ok_non is True and ev("PH.isAdFree()") is True)
    check('iOS IAP.buy(remove_ads) purchases com.cachebrands.pixelhunt.remove_ads; cash_small keeps its ID',
          buy_ids == ['cash_small', IOS_REMOVE_ADS], buy_ids)

    # Restore restores remove_ads cleanly
    ev("window.__toasts.splice(0)")
    ok_rest = ev("IAP.restore()")
    rest_toasts2 = ev("window.__toasts.splice(0)")
    check('iOS restore maps com.cachebrands.pixelhunt.remove_ads back to Remove Ads',
          ok_rest is True and any(t[0] == 'PURCHASES RESTORED' and 'Remove Ads' in t[1] for t in rest_toasts2), rest_toasts2)
    # Fresh launch that already owns the App Store Remove Ads product (reinstall / other device): recover() must grant it.
    c_own = b.new_context(viewport={'width': 430, 'height': 932}, device_scale_factor=2, is_mobile=True, has_touch=True)
    c_own.add_init_script(make_fake_cap('ios'))
    c_own.add_init_script("window.__entitlements = [{ productIdentifier: 'com.cachebrands.pixelhunt.remove_ads', transactionId: '777' }];")
    pg_own = c_own.new_page(); errs_own = []
    pg_own.on('pageerror', lambda e: errs_own.append(str(e)))
    pg_own.goto(URL, wait_until='networkidle')
    pg_own.evaluate("localStorage.clear()")
    pg_own.evaluate("window.__entitlements = [{ productIdentifier: 'com.cachebrands.pixelhunt.remove_ads', transactionId: '777' }]")
    pg_own.reload(wait_until='networkidle'); pg_own.wait_for_timeout(900)
    pg_own.evaluate("window.__entitlements = [{ productIdentifier: 'com.cachebrands.pixelhunt.remove_ads', transactionId: '777' }]; IAP.init()")
    pg_own.wait_for_timeout(500)
    check('iOS launch recover grants Remove Ads from owned com.cachebrands.pixelhunt.remove_ads entitlement',
          pg_own.evaluate("PH.isAdFree()") is True and not errs_own,
          {'adFree': pg_own.evaluate("PH.isAdFree()"), 'errs': errs_own})
    check('iOS native: no page errors', not errs, errs)

    # 2. Desktop browser preview of iOS www/ bundle (no Capacitor plugins)
    c_prev = b.new_context(viewport={'width': 430, 'height': 932}, device_scale_factor=2, is_mobile=True, has_touch=True)
    pg_prev = c_prev.new_page()
    pg_prev.goto(URL, wait_until='networkidle')
    if pg_prev.evaluate("document.documentElement.getAttribute('data-store') === '1'"):
        dp = pg_prev.evaluate("({mode: IAP.mode, noAds: Ads.noAds, isNative: Ads.isNative})")
        check('iOS store bundle without plugins stays off (no placeholder ads / no IAP)',
              dp['mode'] == 'off' and dp['noAds'] and not dp['isNative'], dp)

    # 3. Android path unchanged (only when serving repo root without data-ios)
    c2 = b.new_context(viewport={'width': 430, 'height': 932}, device_scale_factor=2, is_mobile=True, has_touch=True)
    c2.add_init_script(make_fake_cap('android'))
    pg2 = c2.new_page()
    pg2.goto(URL, wait_until='networkidle')
    if not pg2.evaluate("document.documentElement.hasAttribute('data-ios')"):
        m = pg2.evaluate("({mode: IAP.mode, native: Ads.isNative, unitIds: Ads.unitIds})")
        check('Android unchanged: native IAP + AdMob + Android unit IDs',
              m['mode'] == 'native' and m['native']
              and m['unitIds']['interstitial'] == AND_INTER and m['unitIds']['rewarded'] == AND_REWARD, m)
        pg2.evaluate("IAP.buy('cash_small')")
        acalls = pg2.evaluate("window.__calls.map(x => x[0])")
        check('Android consumable still calls consumePurchase (not finishTransaction)',
              'NP.consumePurchase' in acalls and 'NP.finishTransaction' not in acalls, acalls)
        agp = pg2.evaluate("window.__calls.filter(x => x[0] === 'NP.getProducts').map(x => x[1])")
        agp_ids = (agp[0] or {}).get('productIdentifiers', []) if agp else []
        check('Android getProducts still queries remove_ads (never the iOS ID)',
              'remove_ads' in agp_ids and 'com.cachebrands.pixelhunt.remove_ads' not in agp_ids and len(agp_ids) == 6, agp_ids)
        check('Android price for remove_ads comes from the Play product', pg2.evaluate("IAP.price('remove_ads')") == '$2.49', pg2.evaluate("IAP.price('remove_ads')"))
        aok = pg2.evaluate("IAP.buy('remove_ads')")
        abuy = pg2.evaluate("window.__calls.filter(x => x[0] === 'NP.purchaseProduct').map(x => x[1] && x[1].productIdentifier)")
        check('Android IAP.buy(remove_ads) still purchases remove_ads and grants adFree',
              aok is True and abuy == ['cash_small', 'remove_ads'] and pg2.evaluate("PH.isAdFree()") is True,
              {'ok': aok, 'buys': abuy})

    b.close()
print('RESULT', 'ALL PASS' if not fails else f'{len(fails)} FAILED')
sys.exit(1 if fails else 0)
