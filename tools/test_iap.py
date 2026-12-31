# In-app purchases + store UI (1.2.0). usage: python3 tools/test_iap.py URL TAG
# Web default: store hidden, no real charges (Remove Ads = no-charge test sheet).
# Mock store (PH.iapMock, no Google, no money): cash packs, Remove Ads, Starter Bundle, Auto Reload Forever (Auto Reload is not sold for coins),
# cancel / pending / error toasts, idempotent restore, phone + tablet layout with no overlaps.
import json, sys
from playwright.sync_api import sync_playwright

URL = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8799/'
TAG = sys.argv[2] if len(sys.argv) > 2 else 'local'
OUT = '/tmp/qa/'
fails = []

def check(name, ok, info=None):
    print(('PASS ' if ok else 'FAIL ') + name + ('' if info is None else '  ' + json.dumps(info)))
    if not ok: fails.append(name)

LAYOUT_JS = """(() => {
  const vw = innerWidth, vh = innerHeight, bad = [];
  const panel = document.querySelector('#ov-store .panel').getBoundingClientRect();
  if (panel.left < -1 || panel.right > vw + 1 || panel.top < -1 || panel.bottom > vh + 1) bad.push('panel off-screen');
  document.querySelectorAll('#store-list .store-card').forEach(c => {
    const r = c.getBoundingClientRect(), b = c.querySelector('button').getBoundingClientRect();
    const top = c.querySelector('.item-top').getBoundingClientRect();
    if (r.right > panel.right + 1 || r.left < panel.left - 1) bad.push(c.dataset.id + ' card overflow');
    if (top.bottom > b.top + 1) bad.push(c.dataset.id + ' text overlaps button');
    if (b.width < 60 || b.height < 40) bad.push(c.dataset.id + ' button too small');
    if (b.right > r.right + 1) bad.push(c.dataset.id + ' button overflow');
    if (c.scrollWidth > c.clientWidth + 2) bad.push(c.dataset.id + ' h-scroll');
  });
  const x = document.getElementById('btn-store-close').getBoundingClientRect();
  return { bad, cards: document.querySelectorAll('#store-list .store-card').length, w: vw, h: vh, x: [x.left, x.top] };
})()"""

with sync_playwright() as p:
    b = p.chromium.launch()
    for vp_name, vp in (('phone', {'width': 360, 'height': 740}), ('tablet', {'width': 800, 'height': 1280})):
        c = b.new_context(viewport=vp, device_scale_factor=2, is_mobile=True, has_touch=True)
        pg = c.new_page(); errs = []
        pg.on('pageerror', lambda e: errs.append(str(e)))
        ev = pg.evaluate
        def vis(id_): return ev(f"(()=>{{const e=document.getElementById('{id_}');return !!e && !e.classList.contains('hidden');}})()")
        def tap(sel):
            r = ev(f"(()=>{{const e=document.querySelector('{sel}');e.scrollIntoView({{block:'center'}});const r=e.getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]}})()")
            pg.touchscreen.tap(*r); pg.wait_for_timeout(250)
        def bank(): return ev("PH.Meta.withMode('campaign', () => PH.Meta.bank())")
        def toasts(): return ev("window.__toasts.splice(0)")
        def settle(): pg.wait_for_function("!IAP.busy", timeout=4000); pg.wait_for_timeout(150)

        pg.goto(URL, wait_until='networkidle'); ev("localStorage.clear()")
        pg.reload(wait_until='networkidle'); pg.wait_for_timeout(700)
        ev("document.getElementById('ov-daily').classList.add('hidden')")
        ev("(() => { window.__toasts=[]; const o=window.PHToast; window.PHToast=(a,b,c)=>{window.__toasts.push(String(a)); o(a,b,c);}; return 1; })()")

        store = ev("document.documentElement.getAttribute('data-store') === '1'")
        if store and vp_name == 'phone':
            # Store build in a desktop browser = no AdMob, no Play Billing: no ads, no placeholder ads, no purchase UI.
            d = ev("({mode: IAP.mode, storeT: !document.getElementById('btn-store-t').classList.contains('hidden'), adfreeT: !document.getElementById('btn-adfree-t').classList.contains('hidden'), noAds: Ads.noAds, free: Ads.free(), adFree: PH.isAdFree(), boost: document.getElementById('btn-auto-boost-t').textContent})")
            check('store build w/o plugins: mode off, no purchase buttons, no ads, not marked ad-free',
                  d['mode'] == 'off' and not d['storeT'] and not d['adfreeT'] and d['noAds'] and d['free'] and not d['adFree'] and 'AD:' not in d['boost'], d)
            d = ev("Promise.all([Ads.showInterstitial(), Ads.showRewarded()]).then(r=>({r, ad: !document.getElementById('ov-ad').classList.contains('hidden')}))")
            check('store build w/o plugins: rewards granted directly, no placeholder ad', d['r'] == [True, True] and not d['ad'], d)
            check('store build: IAP.buy refuses without billing', ev("IAP.buy('cash_small')") is False and bank() == 0)
        if not store and vp_name == 'phone':
            d = ev("({mode: IAP.mode, storeT: !document.getElementById('btn-store-t').classList.contains('hidden'), adfreeT: !document.getElementById('btn-adfree-t').classList.contains('hidden'), adsOff: window.ADS_OFF, testing: AD_CONFIG.testing, noAds: Ads.noAds})")
            check('web default: simulated mode, store hidden, Remove Ads test sheet available, placeholder ads',
                  d['mode'] == 'simulated' and not d['storeT'] and d['adfreeT'] and d['adsOff'] is False and not d['noAds'], d)
            check('web: IAP.buy refuses outside mock (never charges)', ev("IAP.buy('cash_small')") is False and bank() == 0)

        ev("PH.iapMock(true)")
        check(vp_name + ': mock store shows STORE tab on title', vis('btn-store-t'))
        tap('#btn-store-t')
        check(vp_name + ': store opens', vis('ov-store'))
        ids = ev("[...document.querySelectorAll('#store-list .store-card')].map(c=>c.dataset.id)")
        check(vp_name + ': all 6 products listed on a fresh save', ids == ['starter_bundle', 'remove_ads', 'auto_reload_forever', 'cash_small', 'cash_medium', 'cash_large'], ids)
        L = ev(LAYOUT_JS); check(vp_name + ': store layout fits, no overlaps', not L['bad'], L)
        pg.screenshot(path=OUT + f'iap-store-{vp_name}-{TAG}.png')
        amounts = ev("Object.fromEntries(IAP.products.map(p=>[p.id, IAP.cashFor(p.id)]))")
        print('fresh-save amounts', amounts)

        # cash pack: granted exactly the shown amount, once
        b0 = bank(); shown = ev("IAP.cashFor('cash_small')")
        tap('#store-list [data-buy="cash_small"]'); settle()
        check(vp_name + ': cash_small grants the shown amount', bank() - b0 == shown, {'delta': bank() - b0, 'shown': shown})
        check(vp_name + ': thanks toast', any('CASH POUCH' in t for t in toasts()))

        # cancel / pending / error / product-missing states: nothing granted, toast shown
        for outcome, word in (('cancel', 'CANCELLED'), ('pending', 'PENDING'), ('error', 'UNAVAILABLE')):
            b1 = bank(); ev(f"IAP.setMock(true, {{next: '{outcome}'}})")
            tap('#store-list [data-buy="cash_medium"]'); settle()
            t = toasts()
            check(f'{vp_name}: {outcome} -> no grant + toast', bank() == b1 and any(word in x for x in t), t)

        # starter bundle: Remove Ads + cash, then hidden; Remove Ads card gone too
        b2 = bank(); st = ev("IAP.cashFor('starter_bundle')")
        tap('#store-list [data-buy="starter_bundle"]'); settle()
        d = ev("({adFree: PH.isAdFree(), ids: [...document.querySelectorAll('#store-list .store-card')].map(c=>c.dataset.id), owned: PH.Meta.save.iap.owned})")
        check(vp_name + ': starter bundle = ad-free + cash, bundle & Remove Ads hidden after',
              d['adFree'] and bank() - b2 == st and 'starter_bundle' not in d['ids'] and 'remove_ads' not in d['ids'], d)

        # Auto Reload is no longer sold for coins (perk.auto shop:false); other perks still are
        d = ev("""(() => { document.getElementById('ov-store').classList.add('hidden'); PH.openShop('perks');
          const items = [...document.querySelectorAll('#shop-list .item')].map(e => (e.dataset.id || '') + '|' + ((e.querySelector('.nm') || {}).textContent || ''));
          const r = PH.Meta.withMode('campaign', () => { const t = ECON.TRACKS.find(x => x.id === 'perk.auto');
            PH.Meta.setBank(1e9); return { eligible: PH.Meta.eligible(t), buy: PH.Meta.buy('perk.auto'), lv: PH.Meta.levelOf('perk.auto') }; });
          const inf = PH.Meta.withMode('infinity', () => ({ eligible: PH.Meta.eligible(ECON.TRACKS.find(x => x.id === 'perk.auto')), buy: PH.Meta.buy('perk.auto') }));
          PH.Meta.withMode('campaign', () => PH.Meta.setBank(0));
          return { items, r, inf, total: ECON.TOTAL_LEVELS, delay: PH.autoReloadDelay(),
                   boost: document.getElementById('btn-auto-boost-t').textContent }; })()""")
        check(vp_name + ': coin shop: no Auto Reload perk (Classic + Infinity), other perks listed, ad-boost offer unchanged',
              not any('auto reload' in x.lower() or 'perk.auto' in x for x in d['items']) and any('speed loader' in x.lower() for x in d['items'])
              and not d['r']['eligible'] and not d['r']['buy'] and d['r']['lv'] == 0 and not d['inf']['buy']
              and d['total'] == 324 and d['delay'] < 0 and 'auto reload 15 min' in d['boost'].lower(), d)
        # grandfathered save: perk.auto bought with coins before 1.2.x keeps working
        d = ev("""(() => { PH.Meta.save.lv['perk.auto'] = 2; PH.Meta.persist(); PH.refreshAdFreeUI();
          const r = { delay: PH.autoReloadDelay(), owns: PH.Meta.ownsAutoReload(), boost: document.getElementById('btn-auto-boost-t').textContent,
                      total: PH.Meta.totalBought() };
          PH.Meta.save.lv['perk.auto'] = 0; PH.Meta.persist(); PH.refreshAdFreeUI(); r.after = PH.autoReloadDelay(); return r; })()""")
        check(vp_name + ': grandfathered perk.auto level 2 keeps auto reload (0.12s) and shows owned',
              abs(d['delay'] - 0.12) < 1e-9 and d['owns'] and 'own Auto Reload' in d['boost'] and d['after'] < 0, d)
        ev("PH.toTitle()"); tap('#btn-store-t')

        # auto reload forever (Play purchase) is the paid way to get it
        tap('#store-list [data-buy="auto_reload_forever"]'); settle()
        d = ev("({af: PH.autoForever, delay: PH.autoReloadDelay(), btn: document.querySelector('#store-list [data-buy=auto_reload_forever]').textContent, boost: document.getElementById('btn-auto-boost-t').textContent, inf: PH.Meta.withMode('infinity', () => PH.Meta.ownsAutoReload())})")
        check(vp_name + ': Auto Reload Forever: perk active in every mode, OWNED, boost button says so',
              d['af'] and d['delay'] >= 0 and d['btn'] == 'OWNED' and 'FOREVER' in d['boost'] and d['inf'], d)

        # restore is idempotent (no double cash for the starter bundle)
        b3 = bank(); ev("IAP.restore()"); settle()
        t = toasts()
        check(vp_name + ': restore re-lists owned items without double grants', bank() == b3 and any('RESTORED' in x for x in t), {'toasts': t})
        # reinstall: wipe the save, restore brings non-consumables back
        ev("PH.Meta.save.adFree=false; PH.Meta.save.autoForever=false; PH.Meta.save.iap={owned:{},tokens:[]}; PH.Meta.persist()")
        ev("IAP.restore()"); settle()
        d = ev("({adFree: PH.isAdFree(), af: PH.autoForever})")
        check(vp_name + ': restore after data loss re-grants Remove Ads + Auto Reload Forever', d['adFree'] and d['af'], d)

        # ad-free: no interstitial, rewarded free
        d = ev("Promise.all([Ads.showInterstitial(), Ads.showRewarded()]).then(r=>({r, ad: !document.getElementById('ov-ad').classList.contains('hidden')}))")
        check(vp_name + ': ad-free => interstitial skipped, rewarded free, no ad layer', d['r'] == [True, True] and not d['ad'], d)

        # Store tab in the Upgrades sheet; hidden in Infinity
        tap('#btn-store-close')
        ev("PH.openShop('weapons')"); pg.wait_for_timeout(300)
        check(vp_name + ': STORE tab shown in Classic upgrades', vis('btn-store-s') and pg.locator('#btn-store-s').is_visible())
        tab = ev("""(()=>{const t=document.getElementById('btn-store-s'), s=document.querySelector('#shop-tabs [data-tab=style]'),
          g=document.getElementById('shop-tabs'), a=t.getBoundingClientRect(), b=s.getBoundingClientRect(), r=g.getBoundingClientRect();
          return {inside:t.parentElement===g && a.left>=r.left-1 && a.right<=r.right+1, beside:Math.abs(a.top-b.top)<1 && a.left>=b.right,
                  text:t.querySelector('.tab-lbl').innerText.trim(), wideTile:document.querySelectorAll('#ov-shop .store-tile').length}})()""")
        check(vp_name + ': STORE tab sits beside STYLE in the tab grid', tab['inside'] and tab['beside'] and tab['text']=='STORE' and tab['wideTile']==0, tab)
        pg.screenshot(path=OUT + f'iap-shop-plus-{vp_name}-{TAG}.png')
        tap('#btn-store-s'); pg.wait_for_timeout(400)
        ids = ev("[...document.querySelectorAll('#shop-store-list .store-card')].map(c=>c.dataset.id)")
        check(vp_name + ': STORE tab shows store items inside upgrades', vis('ov-shop') and not vis('ov-store') and pg.locator('#shop-store-list').is_visible()
              and ids == ev("IAP.products.filter(p=>IAP.visible(p.id)||(p.id==='auto_reload_forever'&&PH.autoForever)).map(p=>p.id)") and len(ids)>0, ids)
        layout = ev("""(()=>{const l=document.getElementById('shop-list'), r=l.getBoundingClientRect();
          return [...l.querySelectorAll('.store-card')].every(c=>{const q=c.getBoundingClientRect();return q.left>=r.left-1 && q.right<=r.right+1 && c.scrollWidth<=c.clientWidth+2})})()""")
        check(vp_name + ': embedded store items fit', layout)
        pg.screenshot(path=OUT + f'iap-store-owned-{vp_name}-{TAG}.png')
        before = bank()
        wallet_before = ev("document.getElementById('shop-money').textContent")
        tap('#shop-store-list [data-buy="cash_small"]'); settle(); pg.wait_for_timeout(400)
        check(vp_name + ': purchase inside STORE tab adds cash and stays in upgrades', bank()>before and vis('ov-shop') and not vis('ov-store') and pg.locator('#shop-store-list').is_visible(), [before,bank()])
        check(vp_name + ': embedded store wallet updates', ev("document.getElementById('shop-money').textContent") != wallet_before)
        tap('#shop-tabs [data-tab=weapons]'); pg.wait_for_timeout(400)
        check(vp_name + ': switching tabs leaves embedded store', not pg.locator('#shop-store-list').count() and vis('ov-shop'))
        tap('#btn-store-s'); pg.wait_for_timeout(400)
        ev("PH.iapMock(false)"); pg.wait_for_timeout(200)
        check(vp_name + ': disabling store falls back to GUNS', not vis('btn-store-s') and not pg.locator('#shop-store-list').count()
              and ev("document.querySelector('#shop-tabs [data-tab=weapons]').classList.contains('on')"))
        ev("PH.iapMock(true)"); pg.wait_for_timeout(200)
        tap('#btn-store-s'); pg.wait_for_timeout(400)
        ev("PH.openInfShop()"); pg.wait_for_timeout(300)
        check(vp_name + ': STORE and STYLE tabs hidden in Infinity upgrades', not vis('btn-store-s') and not pg.locator('#shop-tabs [data-tab=style]').is_visible()
              and not pg.locator('#shop-store-list').count() and ev("document.querySelector('#shop-tabs [data-tab=weapons]').classList.contains('on')"))
        ev("PH.iapMock(false)"); ev("PH.toTitle()")
        check(vp_name + ': mock off -> store hidden again', not vis('btn-store-t') and not vis('btn-store-s') and not vis('ov-store'))
        check(vp_name + ': no page errors', not errs, errs)
        c.close()
    b.close()

print('RESULT', 'FAIL ' + ', '.join(fails) if fails else 'ALL PASS')
sys.exit(1 if fails else 0)
