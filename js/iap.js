// Pixel Hunt - in-app purchases (Google Play Billing + Apple StoreKit 2 via @capgo/native-purchases 8.x).
// Android & iOS native apps. On the web there are NO real charges: the store sheet is hidden and Remove Ads keeps the
// old simulated (no-charge) confirm sheet. tools/test_iap.py drives a mock store (IAP.setMock) with no store calls at all.
//
// Products (Play Console & App Store Connect):
//   remove_ads           non-consumable  $2.99  no interstitials, every rewarded bonus free
//   starter_bundle       non-consumable  $4.99  Remove Ads + a cash pouch (4x your next upgrade), one time
//   auto_reload_forever  non-consumable  $3.99  permanent Auto Reload (perk level 1 speed, every mode)
//   cash_small           consumable      $0.99  1x  your next upgrade  (min $5,000)
//   cash_medium          consumable      $4.99  6x  your next upgrade  (min $30,000)  ~20% more per $
//   cash_large           consumable      $9.99  14x your next upgrade  (min $75,000)  ~40% more per $
// Grants are idempotent per purchase token / transactionId (Meta.grantPurchase), saved in localStorage with the rest of the save.
// Android: consumables are consumed (consumePurchase) and non-consumables acknowledged (acknowledgePurchase) after granting.
// iOS (StoreKit 2): both consumables and non-consumables are finished via finishTransaction({ transactionId }) after granting.
'use strict';
window.IAP_PRODUCTS = [
  { id: 'starter_bundle', type: 'non', price: '$4.99', title: 'Starter Bundle', mult: 4, floor: 20000, desc: 'Remove Ads + a cash pouch. One time only.' },
  { id: 'remove_ads', type: 'non', price: '$2.99', title: 'Remove Ads', desc: 'No ads between runs. Every ad bonus is free.', iosId: 'com.cachebrands.pixelhunt.remove_ads' },
  { id: 'auto_reload_forever', type: 'non', price: '$3.99', title: 'Auto Reload Forever', desc: 'Your gun reloads itself. Every mode, forever.' },
  { id: 'cash_small', type: 'cons', price: '$0.99', title: 'Cash Pouch', mult: 1, floor: 5000, desc: 'About one upgrade.' },
  { id: 'cash_medium', type: 'cons', price: '$4.99', title: 'Cash Sack', mult: 6, floor: 30000, desc: '+20% bonus value.', tag: 'POPULAR' },
  { id: 'cash_large', type: 'cons', price: '$9.99', title: 'Cash Vault', mult: 14, floor: 75000, desc: '+40% bonus value.', tag: 'BEST VALUE' },
];

window.IAP = (() => {
  const cap = window.Capacitor;
  const native = !!(cap && cap.isNativePlatform && cap.isNativePlatform());
  const iosBuild = document.documentElement.hasAttribute('data-ios')
    || !!(cap && cap.getPlatform && cap.getPlatform() === 'ios');
  const NP = native && ((cap.Plugins && cap.Plugins.NativePurchases) || (cap.registerPlugin && cap.registerPlugin('NativePurchases')));
  const storeBuild = document.documentElement.getAttribute('data-store') === '1';
  const P = Object.fromEntries(window.IAP_PRODUCTS.map(p => [p.id, p]));
  // Store product IDs. Internal IDs stay the same everywhere (IAP.buy('remove_ads'), IAP.price('remove_ads'), Meta grants).
  // Only Remove Ads differs on the App Store: 'remove_ads' was already taken by another app, so iOS uses
  // 'com.cachebrands.pixelhunt.remove_ads'. Android / Google Play keeps 'remove_ads'.
  const storeId = id => { const p = P[id]; return (iosBuild && p && p.iosId) ? p.iosId : id; };
  const internalId = sid => {
    if (sid == null) return sid;
    if (P[sid]) return sid;
    const hit = window.IAP_PRODUCTS.find(p => p.iosId && p.iosId === sid);
    return hit ? hit.id : sid;
  };
  const INAPP = 'inapp';
  const storeName = iosBuild ? 'App Store' : 'Google Play';
  const storeNameUpper = iosBuild ? 'APP STORE' : 'GOOGLE PLAY';
  const storeProvider = iosBuild ? 'Apple' : 'Google';
  // native = Google Play Billing / App Store StoreKit 2; simulated = web (Remove Ads no-charge sheet only); off = store preview w/o billing
  const baseMode = NP ? 'native' : ((storeBuild || native) ? 'off' : 'simulated');
  let mock = null; // tests: { next: 'ok'|'cancel'|'pending'|'error'|'owned', owned: Set, n }
  const prices = {};
  let busy = false, inited = null, supported = null;

  const toast = (a, b, amt) => { try { if (typeof window.PHToast === 'function') window.PHToast(a, b || '', amt || 0); } catch (e) {} };
  const emit = () => document.dispatchEvent(new CustomEvent('ph-iap-change'));
  const nice = n => (window.ECON && ECON.nice) ? ECON.nice(n) : Math.round(n);
  const money = n => '$' + Math.round(n).toLocaleString('en-US');
  const mode = () => (mock ? 'mock' : baseMode);
  const live = () => mode() === 'native' || mode() === 'mock';

  // Cash scales with progress: N x the price of the cheapest upgrade you can buy next in Classic (ECON curve),
  // never below the pack's floor. Shown on the button before buying; granted at delivery.
  function cashFor(id) {
    const p = P[id]; if (!p || !p.mult) return 0;
    let c = 0;
    try { c = (Meta.cheapestNextCampaign() || {}).c || 0; } catch (e) {}
    return Math.max(p.floor || 0, nice(c * p.mult));
  }
  function price(id) { return prices[id] || (P[id] && P[id].price) || ''; }
  function owns(id) { return !!(window.Meta && Meta.iapOwns && Meta.iapOwns(id)) || (id === 'remove_ads' && Meta.isAdFree()); }
  // What the store sheet should list right now.
  function visible(id) {
    if (!live()) return false;
    if (id === 'starter_bundle') return !owns('starter_bundle') && !Meta.isAdFree(); // pointless once ads are removed
    if (id === 'remove_ads') return !Meta.isAdFree();
    if (id === 'auto_reload_forever') return !Meta.save.autoForever;
    return true;
  }

  async function init() {
    if (inited) return inited;
    inited = (async () => {
      if (mode() !== 'native') return;
      try { await NP.configure({ autoFinishTransactions: false }); } catch (e) { console.warn('IAP configure', e); }
      try { supported = !!(await NP.isBillingSupported()).isBillingSupported; } catch (e) { supported = false; }
      if (!supported) { emit(); return; }
      try { NP.addListener('transactionUpdated', tx => { handleTx(tx, {}); }); } catch (e) {}
      await loadPrices();
      await recover();
    })();
    return inited;
  }
  async function loadPrices() {
    try {
      const r = await NP.getProducts({ productIdentifiers: Object.keys(P).map(storeId), productType: INAPP });
      (r && r.products || []).forEach(p => { const id = p && internalId(p.identifier); if (id && P[id] && p.priceString) prices[id] = p.priceString; });
      if (prices.remove_ads && window.ADFREE_CONFIG) window.ADFREE_CONFIG.priceLabel = prices.remove_ads;
    } catch (e) { console.warn('IAP prices', e); }
    emit();
  }
  // Purchases the store still reports (unconsumed/unfinished cash, owned non-consumables, pending ones that completed).
  async function owned() {
    if (mode() === 'mock') return [...mock.owned].map(t => ({ productIdentifier: t.split('|')[0], purchaseToken: t, purchaseState: '1', isAcknowledged: true }));
    if (iosBuild) {
      // On iOS StoreKit 2, getPurchases({ onlyCurrentEntitlements: true }) returns active non-consumables without
      // re-delivering already-finished consumables on reinstall; getUnfinishedTransactions() returns any interrupted
      // consumable or non-consumable still awaiting finishTransaction().
      const out = [], seen = new Set();
      const push = tx => {
        if (!tx || tx.revocationDate || tx.verificationError) return;
        const k = String(tx.transactionId || tx.purchaseToken || '');
        if (k && seen.has(k)) return;
        if (k) seen.add(k);
        out.push(tx);
      };
      try {
        const r = await NP.getPurchases({ productType: INAPP, onlyCurrentEntitlements: true });
        ((r && r.purchases) || []).forEach(push);
      } catch (e) { console.warn('IAP getPurchases', e); }
      if (typeof NP.getUnfinishedTransactions === 'function') {
        try {
          const u = await NP.getUnfinishedTransactions();
          ((u && u.transactions) || []).forEach(push);
        } catch (e) { console.warn('IAP getUnfinishedTransactions', e); }
      }
      return out;
    }
    const r = await NP.getPurchases({ productType: INAPP });
    return (r && r.purchases) || [];
  }
  async function recover() {
    try { for (const tx of await owned()) await handleTx(tx, {}); } catch (e) { console.warn('IAP recover', e); }
  }

  // Grant (idempotent) then finish with Google Play / App Store. o.cash: amount shown when the player tapped.
  async function handleTx(tx, o) {
    const id = tx && internalId(tx.productIdentifier);
    if (!tx || !id || !P[id]) return null;
    if (iosBuild && (tx.revocationDate || tx.verificationError)) return null;
    const def = P[id], st = String(tx.purchaseState == null ? '1' : tx.purchaseState);
    if (st === '2') { if (o.interactive) toast('PURCHASE PENDING', 'You get it as soon as ' + storeProvider + ' confirms payment.'); return null; }
    if (st !== '1') return null;
    const token = tx.purchaseToken || tx.transactionId || '';
    const cash = def.mult ? (o.cash != null ? o.cash : cashFor(id)) : 0;
    let r = Meta.grantPurchase(id, token, cash);
    if (def.type === 'non' && !owns(id)) r = Meta.grantPurchase(id, null, 0); // token seen but entitlement missing
    if (mode() === 'native' && token) {
      try {
        if (iosBuild) {
          // StoreKit 2 (iOS): consumePurchase is Android-only and rejects on iOS.
          // finishTransaction({ transactionId }) finishes both consumables and non-consumables idempotently.
          if (tx.needsFinish || def.type === 'cons' || !tx.isAcknowledged) {
            await NP.finishTransaction({ transactionId: String(token) });
          }
        } else {
          if (def.type === 'cons') await NP.consumePurchase({ purchaseToken: token });
          else if (!tx.isAcknowledged) await NP.acknowledgePurchase({ purchaseToken: token });
        }
      } catch (e) { console.warn('IAP finish ' + id, e); } // retried on next launch; grant stays idempotent
    }
    if (r.granted && !o.quiet) thanks(id, r.cash);
    emit();
    return r;
  }
  function thanks(id, cash) {
    const s = window.Sfx; try { s && s.gold && s.gold(); } catch (e) {}
    if (id === 'remove_ads') toast('THANKS! ADS REMOVED', 'Every ad bonus is free now.', 0);
    else if (id === 'auto_reload_forever') toast('AUTO RELOAD FOREVER', 'Your gun reloads itself in every mode.', 0);
    else if (id === 'starter_bundle') toast('STARTER BUNDLE!', 'Ads removed + ' + money(cash), cash);
    else toast(P[id].title.toUpperCase() + '!', money(cash) + ' added to your Classic wallet', cash);
  }
  function failToast(e) {
    const code = String((e && (e.code || e.errorCode)) || ''), msg = String((e && (e.message || e.errorMessage)) || e || '');
    if (/USER_CANCEL|cancel/i.test(code + ' ' + msg)) { toast('PURCHASE CANCELLED', '', 0); return 'cancel'; }
    if (/PENDING/i.test(code + ' ' + msg)) { toast('PURCHASE PENDING', 'You get it as soon as ' + storeProvider + ' confirms payment.', 0); return 'pending'; }
    if (/ALREADY_OWNED/i.test(code + ' ' + msg)) return 'owned';
    if (/PRODUCT_NOT_FOUND|ITEM_UNAVAILABLE|not found|Cannot find product/i.test(code + ' ' + msg)) { toast('NOT AVAILABLE', 'This item is not on sale right now.', 0); return 'missing'; }
    if (/SERVICE|NETWORK|BILLING_UNAVAILABLE|DISCONNECTED|CLOSED/i.test(code + ' ' + msg)) { toast(storeNameUpper + ' UNAVAILABLE', 'Check your connection and try again.', 0); return 'error'; }
    toast('PURCHASE FAILED', 'Nothing was charged. Try again.', 0); return 'error';
  }

  async function mockPurchase(id) {
    await new Promise(r => setTimeout(r, 30));
    const next = mock.next || 'ok'; mock.next = 'ok';
    if (next === 'cancel') throw { code: 'USER_CANCELED', message: 'User cancelled' };
    if (next === 'pending') throw { code: 'PURCHASE_PENDING', message: 'Purchase is pending' };
    if (next === 'error') throw { code: 'SERVICE_UNAVAILABLE', message: 'Service unavailable' };
    if (next === 'owned') throw { code: 'ITEM_ALREADY_OWNED', message: 'Item already owned' };
    const token = id + '|mock-' + (++mock.n);
    if (P[id].type === 'non') mock.owned.add(token);
    return { productIdentifier: id, purchaseToken: token, purchaseState: '1', isAcknowledged: false };
  }

  async function buy(id) {
    const def = P[id];
    if (!def || busy) return false;
    if (!live()) return false;
    if (def.type === 'non' && owns(id)) { emit(); return false; }
    if (id === 'starter_bundle' && Meta.isAdFree()) { emit(); return false; }
    busy = true; emit();
    const cash = cashFor(id);
    try {
      await init();
      if (mode() === 'native' && supported === false) {
        toast(storeNameUpper + ' UNAVAILABLE', iosBuild ? 'Purchases need the App Store.' : 'Purchases need the Play Store app.', 0);
        return false;
      }
      const tx = mode() === 'mock' ? await mockPurchase(id)
        : await NP.purchaseProduct({ productIdentifier: storeId(id), productType: INAPP, isConsumable: def.type === 'cons', autoAcknowledgePurchases: false });
      const r = await handleTx(tx, { cash, interactive: true });
      return !!(r && r.granted);
    } catch (e) {
      console.warn('IAP buy ' + id, e);
      if (failToast(e) === 'owned') { busy = false; return restore(); }
      return false;
    } finally { busy = false; emit(); }
  }

  // Re-grant non-consumables the store says you own (and deliver any unfinished cash pack).
  async function restore() {
    if (!live() || busy) return false;
    busy = true; emit();
    try {
      await init();
      if (mode() === 'native') { try { await NP.restorePurchases(); } catch (e) { console.warn('IAP restorePurchases', e); } }
      const list = await owned();
      const names = [];
      for (const tx of list) {
        await handleTx(tx, { quiet: true });
        const d = P[internalId(tx.productIdentifier)];
        if (d && d.type === 'non' && String(tx.purchaseState == null ? '1' : tx.purchaseState) === '1' && names.indexOf(d.title) < 0) names.push(d.title);
      }
      if (names.length) toast('PURCHASES RESTORED', names.join(' + '), 0);
      else toast('NOTHING TO RESTORE', 'No ' + storeName + ' purchases found for this account.', 0);
      return names.length > 0;
    } catch (e) {
      console.warn('IAP restore', e); failToast(e); return false;
    } finally { busy = false; emit(); }
  }

  return {
    get mode() { return mode(); }, get busy() { return busy; }, get supported() { return supported; },
    products: window.IAP_PRODUCTS, live, init, buy, restore, price, cashFor, owns, visible, money,
    // test hook: no-charge mock store. opts.next sets the outcome of the next buy (ok|cancel|pending|error|owned).
    setMock(on, opts) { mock = on ? Object.assign(mock || { owned: new Set(), n: 0 }, opts || {}) : null; emit(); return mode(); },
  };
})();
