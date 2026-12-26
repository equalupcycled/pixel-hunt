// Pixel Hunt - ad abstraction.
// Web: shows placeholder ads (interstitial with 5s countdown, rewarded "continue").
// Native (Capacitor + @capacitor-community/admob): uses real AdMob ads automatically on Android and iOS.
// >>> Put your real AdMob IDs in AD_CONFIG below (see README "Ads / AdMob"). <<<
'use strict';
// Web (pixel-hunt-o4vw.onrender.com, home-screen PWA): placeholder ads only, never real ads, never real charges.
// Android & iOS apps (Capacitor + @capacitor-community/admob 8.x): real AdMob ads after Google UMP consent (plus ATT on iOS).
//   Release build (tools/build-release.sh / tools/ios-sync.sh): html data-store="1" -> real ad units, testing OFF.
//   Debug test APK (tools/build-apk.sh):                        data-ads-test="1"  -> Google test ads (isTesting) on the real units.
// Remove Ads / Starter Bundle (Meta.isAdFree) hides interstitials and makes every rewarded benefit free.

// Remove Ads price label; js/iap.js replaces it with the store's localized price when billing answers.
window.ADFREE_CONFIG = {
  priceLabel: '$2.99',
  mode: 'simulated', // web only: confirm sheet, no charge. Native apps use Google Play Billing / App Store (js/iap.js).
};

window.AD_CONFIG = {
  testing: document.documentElement.getAttribute('data-ads-test') === '1', // test ads only in the debug APK
  interstitialSeconds: 5,      // web placeholder countdown before "close" appears
  rewardedSeconds: 5,          // web placeholder rewarded length
  showTimeoutMs: 120000,       // safety net: never leave the game waiting forever on a native ad
  admob: {
    // Android App ID lives in android/app/src/main/res/values/strings.xml (admob_app_id) + AndroidManifest meta-data.
    // iOS App ID lives in ios/App/App/Info.plist (GADApplicationIdentifier).
    appId: 'ca-app-pub-8973868878563106~9562337152',
    android: {
      interstitial: 'ca-app-pub-8973868878563106/6932304389', // game over
      rewarded:     'ca-app-pub-8973868878563106/3985355650', // continue, 2X earnings, daily 2X, Auto Reload 15 min
    },
    ios: {
      appId:        'ca-app-pub-8973868878563106~1594207015',
      interstitial: 'ca-app-pub-8973868878563106/9131429029', // game over
      rewarded:     'ca-app-pub-8973868878563106/6387368692', // continue, 2X earnings, daily 2X, Auto Reload 15 min
    },
  },
};

window.Ads = (() => {
  const cfg = window.AD_CONFIG;
  const cap = window.Capacitor;
  const native = !!(cap && cap.isNativePlatform && cap.isNativePlatform());
  const iosBuild = document.documentElement.hasAttribute('data-ios')
    || !!(cap && cap.getPlatform && cap.getPlatform() === 'ios');
  const AdMob = native && cap.Plugins && cap.Plugins.AdMob;
  const ids = () => (iosBuild ? cfg.admob.ios : cfg.admob.android);
  const storeBuild = document.documentElement.getAttribute('data-store') === '1';
  // A store/native build without the ad SDK (e.g. www/ store preview in a desktop browser):
  // show no ads at all (not even placeholders) and grant rewards directly.
  const noAds = !!((storeBuild || native) && !AdMob);
  window.ADS_OFF = false; // legacy flag (1.1.x store build); ads are real in 1.2.0+ (Android) and 1.3.0+ (iOS)

  let ready = false, initP = null, canRequest = true, privacyRequired = false, consentStatus = 'UNKNOWN';
  let loaded = { inter: false, reward: false }, loading = { inter: null, reward: null };
  let fs = null; // current fullscreen ad waiter {kind, earned, done}

  const adFree = () => !!(window.Meta && Meta.isAdFree && Meta.isAdFree());
  const notify = (a, b) => { try { if (typeof window.PHToast === 'function') window.PHToast(a, b || '', 0); } catch (e) {} };

  // ---------- consent (Google UMP) + ATT (iOS) + init ----------
  async function consent() {
    let info = await AdMob.requestConsentInfo({});
    if (info && info.isConsentFormAvailable && info.status === 'REQUIRED') info = await AdMob.showConsentForm();
    consentStatus = (info && info.status) || 'UNKNOWN';
    privacyRequired = !!(info && info.privacyOptionsRequirementStatus === 'REQUIRED');
    canRequest = !(info && info.canRequestAds === false);
    document.dispatchEvent(new CustomEvent('ph-privacy-options', { detail: { required: privacyRequired } }));
  }
  function listen() {
    const on = (ev, fn) => { try { AdMob.addListener(ev, fn); } catch (e) {} };
    const end = kind => () => { if (fs && fs.kind === kind) fs.finish(); };
    on('interstitialAdDismissed', end('inter'));
    on('interstitialAdFailedToShow', end('inter'));
    on('onRewardedVideoAdReward', () => { if (fs && fs.kind === 'reward') fs.earned = true; });
    on('onRewardedVideoAdDismissed', end('reward'));
    on('onRewardedVideoAdFailedToShow', end('reward'));
  }
  function init() {
    if (!AdMob) return Promise.resolve();
    if (initP) return initP;
    initP = (async () => {
      try { await consent(); } catch (e) { console.warn('UMP consent failed', e); }
      if (iosBuild && typeof AdMob.requestTrackingAuthorization === 'function') {
        try { await AdMob.requestTrackingAuthorization(); } catch (e) { console.warn('ATT request failed', e); }
      }
      try {
        await AdMob.initialize({ initializeForTesting: cfg.testing });
        listen();
        ready = true;
        if (!adFree()) { preload('inter'); preload('reward'); }
      } catch (e) { console.warn('AdMob init failed', e); }
    })();
    return initP;
  }
  function preload(kind) {
    if (!ready || !canRequest || loaded[kind]) return Promise.resolve(loaded[kind]);
    if (loading[kind]) return loading[kind];
    const opts = { adId: kind === 'inter' ? ids().interstitial : ids().rewarded, isTesting: cfg.testing };
    loading[kind] = (kind === 'inter' ? AdMob.prepareInterstitial(opts) : AdMob.prepareRewardVideoAd(opts))
      .then(() => (loaded[kind] = true), e => { console.warn(kind + ' load failed', e); return (loaded[kind] = false); })
      .finally(() => { loading[kind] = null; });
    return loading[kind];
  }
  // Wait for the ad's Dismissed / FailedToShow event (the plugin's show() resolves when the ad OPENS).
  function waitClose(kind) {
    return new Promise(resolve => {
      const w = { kind, earned: false, done: false };
      w.finish = () => { if (w.done) return; w.done = true; clearTimeout(w.t); fs = null; resolve(w); };
      w.t = setTimeout(w.finish, cfg.showTimeoutMs);
      fs = w;
    });
  }

  // ---------- native (AdMob) ----------
  async function nativeInterstitial() {
    try {
      await init();
      if (!ready || !canRequest || adFree()) return true;
      if (!(await preload('inter'))) return true;
      loaded.inter = false;
      const closed = waitClose('inter');
      await AdMob.showInterstitial();
      await closed;
    } catch (e) { console.warn('interstitial failed', e); if (fs) fs.finish(); }
    preload('inter');
    return true;
  }
  // Resolves true only when the user earned the reward AND closed the ad (back in the game).
  async function nativeRewarded(opts) {
    let w = null;
    try {
      await init();
      if (adFree()) return true;
      if (!ready || !canRequest) return true; // no ad can be requested (consent/SDK): benefit is free
      if (!(await preload('reward'))) {
        if (opts && opts.freeOnFail) return true;
        notify('NO AD AVAILABLE', 'Try again in a moment');
        return false;
      }
      loaded.reward = false;
      const closed = waitClose('reward');
      AdMob.showRewardVideoAd().then(r => { if (r && fs && fs.kind === 'reward') fs.earned = true; }, () => {});
      w = await closed;
    } catch (e) { console.warn('rewarded failed', e); if (fs) fs.finish(); }
    preload('reward');
    return !!(w && w.earned);
  }

  // ---------- web placeholder ----------
  const layer = () => document.getElementById('ov-ad');
  function artCanvas() {
    const c = document.createElement('canvas'); c.width = 16; c.height = 16; c.className = 'ad-art';
    const g = c.getContext('2d');
    const px = ['....KKKK........', '...KYYYYK.......', '..KYYKYYYK......', '..KYYYYYYKOO....', '...KYYYYK.......',
      '..KKYYYYYKK.....', '.KYYYYYYYYYK....', 'KYYWWWYYYYYK....', 'KYYWWWWYYYK.....', '.KYYWWYYYK......',
      '..KKYYYKK.......', '....KKK.........'];
    const pal = { K: '#000', Y: '#ffd23f', W: '#fff6c0', O: '#ff8a00' };
    px.forEach((r, y) => [...r].forEach((ch, x) => { if (pal[ch]) { g.fillStyle = pal[ch]; g.fillRect(x, y + 2, 1, 1); } }));
    return c;
  }
  function webAd({ seconds, rewarded }) {
    return new Promise(resolve => {
      const el = layer();
      el.innerHTML = '';
      const box = document.createElement('div'); box.className = 'ad-box';
      box.innerHTML = `<div class="ad-label">AD</div>
        <button class="pbtn ad-close" disabled>${rewarded ? 'REWARD IN ' : 'SKIP IN '}${seconds}</button>
        <div class="ad-title">${rewarded ? 'REWARDED AD' : 'ADVERTISEMENT'}</div>
        <div class="ad-body">${rewarded ? 'Watch to the end to keep your run going!' : 'Your ad could be here.<br>(Placeholder &mdash; real AdMob ads show in the mobile app.)'}</div>
        <div class="ad-bar"><i></i></div>`;
      box.insertBefore(artCanvas(), box.querySelector('.ad-title'));
      el.appendChild(box);
      el.classList.remove('hidden');
      const btn = box.querySelector('.ad-close'), bar = box.querySelector('.ad-bar i');
      const t0 = performance.now(); let done = false, earned = false;
      const finish = () => { if (done) return; done = true; clearInterval(iv); el.classList.add('hidden'); el.innerHTML = ''; resolve(rewarded ? earned : true); };
      const iv = setInterval(() => {
        const el2 = (performance.now() - t0) / 1000, left = Math.max(0, Math.ceil(seconds - el2));
        bar.style.width = Math.min(100, el2 / seconds * 100) + '%';
        if (left > 0) {
          btn.textContent = (rewarded ? 'REWARD IN ' : 'SKIP IN ') + left;
          if (rewarded) btn.disabled = false; // rewarded can be closed early (no reward)
        } else {
          earned = true; btn.disabled = false;
          btn.textContent = rewarded ? 'CLAIM \u2713' : 'CLOSE \u2715';
        }
      }, 100);
      btn.addEventListener('click', finish);
    });
  }

  return {
    isNative: !!AdMob,
    get noAds() { return noAds; },
    get testing() { return cfg.testing; },
    get consentStatus() { return consentStatus; },
    get privacyOptionsRequired() { return privacyRequired; },
    get unitIds() { return ids(); },
    init,
    /** true when ads are not shown at all here (ad-free purchase, or a store build without the SDK). */
    free: () => noAds || adFree(),
    rewardedAvailable: () => true,
    /** Google UMP "Privacy choices" form (EEA/UK etc.). */
    async showPrivacyOptions() {
      if (!AdMob) return false;
      try { await init(); await AdMob.showPrivacyOptionsForm(); await consent(); return true; }
      catch (e) { console.warn('privacy options failed', e); return false; }
    },
    /** Interstitial between death and game over. Resolves when closed. */
    showInterstitial() {
      if (noAds || adFree()) return Promise.resolve(true);
      return AdMob ? nativeInterstitial() : webAd({ seconds: cfg.interstitialSeconds, rewarded: false });
    },
    /** Rewarded ad. Resolves true if the user earned the reward. opts.freeOnFail: grant if no ad could load. */
    showRewarded(opts) {
      if (noAds || adFree()) return Promise.resolve(true);
      return AdMob ? nativeRewarded(opts) : webAd({ seconds: cfg.rewardedSeconds, rewarded: true });
    },
  };
})();
