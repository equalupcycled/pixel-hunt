// Pixel Hunt - optional account login, Supabase Cloud Saves, durable native backup, and account deletion.
'use strict';
window.Cloud = (() => {
  const SUPABASE_URL = 'https://hnzsxuvsmlsfxjmbewvj.supabase.co';
  const PUBLISHABLE_KEY = 'sb_publishable_HpgReQAequvEm6j_hA7baQ_iFwPeNKr';
  const GAME_ID = 'pixel-hunt';
  const SCHEMA_VERSION = 10;
  const REDIRECT_NATIVE = 'com.cachebrands.pixelhunt://auth/callback';
  const ACCOUNT_DELETION_URL = 'https://cachebrands.com/account-deletion/';
  const DELETE_ACCOUNT_URL = SUPABASE_URL + '/functions/v1/delete-account';
  const SESSION_KEY = 'pixelhunt.cloud.session.v1';
  const PKCE_KEY = 'pixelhunt.cloud.pkce.v1';
  const META_KEY = 'pixelhunt.cloud.meta.v1';
  const SAVE_KEY = 'pixelhunt.save.v1';
  const AUTO_SYNC_MS = 20000;
  const BACKUP_DEBOUNCE_MS = 400;

  const $ = id => document.getElementById(id);
  const fmt = n => Math.round(Number(n) || 0).toLocaleString('en-US');

  const isNative = () => document.documentElement.hasAttribute('data-native')
    || !!(window.Capacitor && window.Capacitor.isNativePlatform && window.Capacitor.isNativePlatform());
  const isIos = () => document.documentElement.hasAttribute('data-ios')
    || !!(window.Capacitor && window.Capacitor.getPlatform && window.Capacitor.getPlatform() === 'ios');
  const isAndroid = () => isNative() && !isIos();
  const deviceLabel = () => isIos() ? 'Pixel Hunt iOS' : (isAndroid() ? 'Pixel Hunt Android' : 'Pixel Hunt Web');
  const getBridge = () => (window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.CloudBridge) || null;
  const getCapApp = () => (window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.App) || null;
  const webRedirectUri = () => window.location.origin + window.location.pathname;

  // ---------- JSON storage helpers ----------
  function readJson(key, fallback) {
    try {
      const raw = localStorage.getItem(key);
      return raw == null ? fallback : JSON.parse(raw);
    } catch (e) { return fallback; }
  }
  function writeJson(key, value) {
    try {
      if (value == null) localStorage.removeItem(key);
      else localStorage.setItem(key, JSON.stringify(value));
    } catch (e) {}
  }

  function readBest() {
    const v = readJson('pixelhunt.best', 0);
    return Math.max(0, Number(v) || 0);
  }
  function readPlayerName() {
    const v = readJson('pixelhunt.playerName', '');
    return typeof v === 'string' ? v : '';
  }

  function buildLocalPayload() {
    const save = window.Meta ? JSON.parse(JSON.stringify(window.Meta.save)) : readJson(SAVE_KEY, null);
    return {
      schemaVersion: SCHEMA_VERSION,
      savedAt: Date.now(),
      save: save || {},
      best: readBest(),
      playerName: readPlayerName(),
    };
  }

  function stableSaveSignature(payload) {
    const p = payload || {};
    try {
      return JSON.stringify({
        save: p.save || {},
        best: Math.max(0, Number(p.best) || 0),
        playerName: typeof p.playerName === 'string' ? p.playerName : '',
      });
    } catch (e) { return ''; }
  }

  // Monotonic progress score used for backup hydration and cloud sync comparison.
  function computeProgressScore(payload) {
    const s = (payload && payload.save && typeof payload.save === 'object') ? payload.save : (payload || {});
    const lvSum = Object.values(s.lv || {}).reduce((acc, v) => acc + Math.max(0, Number(v) || 0), 0);
    let infLvSum = Object.values(s.infLv || {}).reduce((acc, v) => acc + Math.max(0, Number(v) || 0), 0);
    let infBankSum = Math.max(0, Number(s.infBank) || 0);
    if (s.infByMap && typeof s.infByMap === 'object') {
      for (const m of Object.values(s.infByMap)) {
        if (!m || typeof m !== 'object') continue;
        infBankSum += Math.max(0, Number(m.bank) || 0);
        infLvSum += Object.values(m.lv || {}).reduce((acc, v) => acc + Math.max(0, Number(v) || 0), 0);
      }
    }
    const clearedCount = Object.values(s.cleared || {}).filter(Boolean).length;
    const bestClassic = Math.max(0, Number(s.bestClassic) || 0, Number(payload && payload.best) || 0);
    const runs = Math.max(0, Number(s.stats && s.stats.runs) || 0);
    const earned = Math.max(0, Number(s.stats && s.stats.earned) || 0);
    const bank = Math.max(0, Number(s.bank) || 0);
    const mDone = Math.max(0, Number(s.mDone) || 0);
    return Math.round(
      clearedCount * 100000 +
      (lvSum + infLvSum) * 2500 +
      mDone * 1000 +
      runs * 150 +
      Math.floor(bestClassic / 10) +
      Math.floor((bank + earned + infBankSum) / 100)
    );
  }

  function summarizePayload(payload) {
    const s = (payload && payload.save && typeof payload.save === 'object') ? payload.save : (payload || {});
    const lvSum = Object.values(s.lv || {}).reduce((acc, v) => acc + Math.max(0, Number(v) || 0), 0);
    let infLvSum = Object.values(s.infLv || {}).reduce((acc, v) => acc + Math.max(0, Number(v) || 0), 0);
    if (s.infByMap && typeof s.infByMap === 'object') {
      for (const m of Object.values(s.infByMap)) {
        if (m && m.lv) infLvSum += Object.values(m.lv).reduce((acc, v) => acc + Math.max(0, Number(v) || 0), 0);
      }
    }
    const best = Math.max(0, Number(s.bestClassic) || 0, Number(payload && payload.best) || 0);
    const bank = Math.max(0, Number(s.bank) || 0);
    const mapsCleared = Object.values(s.cleared || {}).filter(Boolean).length;
    const runs = Math.max(0, Number(s.stats && s.stats.runs) || 0);
    const mDone = Math.max(0, Number(s.mDone) || 0);
    const playerName = typeof (payload && payload.playerName) === 'string' ? payload.playerName : '';
    return { best, bank, upgrades: lvSum + infLvSum, mapsCleared, runs, mDone, playerName };
  }

  function hasMeaningfulProgress(payload) {
    return computeProgressScore(payload) > 0;
  }

  // ---------- Apply save payload to localStorage + live game ----------
  let applyingExternal = false;
  function applyPayload(payload, sourceLabel) {
    if (!payload || typeof payload !== 'object' || !payload.save) return false;
    applyingExternal = true;
    try {
      const best = Math.max(0, Number(payload.best) || Number(payload.save.bestClassic) || 0);
      writeJson('pixelhunt.best', best);
      if (typeof payload.playerName === 'string' && payload.playerName.trim()) {
        writeJson('pixelhunt.playerName', payload.playerName.trim().slice(0, 12));
      }
      if (window.Meta && window.Meta.replaceSave) {
        window.Meta.replaceSave(payload.save, { fromCloud: true, source: sourceLabel || 'cloud' });
      } else {
        writeJson(SAVE_KEY, payload.save);
      }
      if (window.PH && window.PH.refreshFromStorage) {
        window.PH.refreshFromStorage();
      }
      scheduleNativeBackup(true);
      return true;
    } finally {
      applyingExternal = false;
    }
  }

  // ---------- Durable Native Local Backup ----------
  let backupTimer = null;
  async function writeNativeBackupNow() {
    const bridge = getBridge();
    if (!bridge || !bridge.writeBackup) return false;
    try {
      const payload = buildLocalPayload();
      await bridge.writeBackup({ raw: JSON.stringify(payload) });
      return true;
    } catch (e) {
      return false;
    }
  }

  function scheduleNativeBackup(immediate) {
    if (backupTimer) { clearTimeout(backupTimer); backupTimer = null; }
    if (!getBridge()) return;
    if (immediate) {
      writeNativeBackupNow();
    } else {
      backupTimer = setTimeout(() => {
        backupTimer = null;
        writeNativeBackupNow();
      }, BACKUP_DEBOUNCE_MS);
    }
  }

  async function hydrateFromNativeBackup() {
    const bridge = getBridge();
    if (!bridge || !bridge.readBackup) return false;
    try {
      const hadLocal = localStorage.getItem(SAVE_KEY) != null;
      const res = await bridge.readBackup();
      if (!res || !res.raw) {
        if (hadLocal) writeNativeBackupNow();
        return false;
      }
      const backup = JSON.parse(res.raw);
      if (!backup || !backup.save) return false;
      const local = buildLocalPayload();
      const backupScore = computeProgressScore(backup);
      const localScore = computeProgressScore(local);
      if (!hadLocal || backupScore > localScore) {
        applyPayload(backup, 'native-backup');
        return true;
      }
      if (localScore > backupScore) {
        writeNativeBackupNow();
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // ---------- PKCE + Random Crypto Helpers ----------
  function randomBase64Url(byteLen) {
    const bytes = new Uint8Array(byteLen || 32);
    crypto.getRandomValues(bytes);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
  }

  async function sha256Base64Url(str) {
    const data = new TextEncoder().encode(str);
    const digest = await crypto.subtle.digest('SHA-256', data);
    const bytes = new Uint8Array(digest);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
  }

  // ---------- Session & Supabase Auth REST ----------
  let session = readJson(SESSION_KEY, null);
  let cloudMeta = readJson(META_KEY, { lastSyncedAt: 0, revision: 0, lastSyncedSig: '' });
  let authMode = 'signin'; // 'signin' | 'signup'
  let busy = false;
  let syncing = false;
  let syncTimer = null;
  let pendingConflict = null;
  let deleteConfirmOpen = false;
  let statusMsg = '';
  let statusKind = ''; // '' | 'ok' | 'err'

  function saveSession(next) {
    session = next || null;
    writeJson(SESSION_KEY, session);
    renderCloudUI();
  }

  function saveCloudMeta(patch) {
    cloudMeta = Object.assign({}, cloudMeta, patch || {});
    writeJson(META_KEY, cloudMeta);
    renderCloudUI();
  }

  function normalizeSession(data) {
    if (!data || !data.access_token || !data.user) return null;
    const nowSec = Math.floor(Date.now() / 1000);
    const expiresAt = data.expires_at ? Number(data.expires_at) : (nowSec + (Number(data.expires_in) || 3600));
    return {
      access_token: data.access_token,
      refresh_token: data.refresh_token || (session && session.refresh_token) || '',
      expires_at: expiresAt,
      user: {
        id: data.user.id,
        email: data.user.email || (data.user.user_metadata && data.user.user_metadata.email) || '',
      },
    };
  }

  async function supaFetch(path, opts) {
    const o = opts || {};
    const headers = Object.assign({
      'apikey': PUBLISHABLE_KEY,
      'Content-Type': 'application/json',
    }, o.headers || {});
    const res = await fetch(SUPABASE_URL + path, Object.assign({}, o, { headers }));
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch (e) { data = { message: text }; }
    if (!res.ok) {
      const msg = (data && (data.error_description || data.msg || data.message || data.error)) || ('Request failed (' + res.status + ')');
      const err = new Error(msg);
      err.status = res.status;
      err.data = data;
      throw err;
    }
    return data;
  }

  async function ensureFreshToken() {
    if (!session || !session.access_token) return null;
    const nowSec = Math.floor(Date.now() / 1000);
    if (session.expires_at && session.expires_at - 60 > nowSec) {
      return session.access_token;
    }
    if (!session.refresh_token) {
      saveSession(null);
      return null;
    }
    try {
      const data = await supaFetch('/auth/v1/token?grant_type=refresh_token', {
        method: 'POST',
        body: JSON.stringify({ refresh_token: session.refresh_token }),
      });
      const next = normalizeSession(data);
      if (!next) { saveSession(null); return null; }
      saveSession(next);
      return next.access_token;
    } catch (e) {
      if (e && (e.status === 400 || e.status === 401)) {
        saveSession(null);
      }
      throw e;
    }
  }

  // ---------- Auth Flows ----------
  async function signInWithEmail(email, password) {
    const cleanEmail = String(email || '').trim();
    if (!cleanEmail || !password) throw new Error('Enter your email and password.');
    const data = await supaFetch('/auth/v1/token?grant_type=password', {
      method: 'POST',
      body: JSON.stringify({ email: cleanEmail, password: String(password) }),
    });
    const next = normalizeSession(data);
    if (!next) throw new Error('Could not complete sign in.');
    saveSession(next);
    await sync({ interactive: true });
    return next;
  }

  async function signUpWithEmail(email, password) {
    const cleanEmail = String(email || '').trim();
    if (!cleanEmail || !password) throw new Error('Enter an email and password.');
    if (String(password).length < 6) throw new Error('Password must be at least 6 characters.');
    const redirectTo = isNative() ? REDIRECT_NATIVE : webRedirectUri();
    const data = await supaFetch('/auth/v1/signup', {
      method: 'POST',
      body: JSON.stringify({
        email: cleanEmail,
        password: String(password),
        options: { emailRedirectTo: redirectTo },
      }),
    });
    const next = normalizeSession(data);
    if (next) {
      saveSession(next);
      await sync({ interactive: true });
      return { session: next, needsConfirm: false };
    }
    return { session: null, needsConfirm: true };
  }

  async function forgotPassword(email) {
    const cleanEmail = String(email || '').trim();
    if (!cleanEmail) throw new Error('Enter your email address first.');
    const redirectTo = isNative() ? REDIRECT_NATIVE : webRedirectUri();
    await supaFetch('/auth/v1/recover', {
      method: 'POST',
      body: JSON.stringify({ email: cleanEmail, redirect_to: redirectTo }),
    });
    return true;
  }

  async function exchangePkceCode(code) {
    const stored = readJson(PKCE_KEY, null);
    const verifier = stored && stored.verifier;
    writeJson(PKCE_KEY, null);
    if (!verifier) throw new Error('Sign-in session expired. Please try again.');
    const data = await supaFetch('/auth/v1/token?grant_type=pkce', {
      method: 'POST',
      body: JSON.stringify({ auth_code: code, code_verifier: verifier }),
    });
    const next = normalizeSession(data);
    if (!next) throw new Error('Could not complete Google sign in.');
    saveSession(next);
    await sync({ interactive: true });
    return next;
  }

  async function handleAuthCallbackUrl(rawUrl) {
    if (!rawUrl || typeof rawUrl !== 'string') return false;
    let u;
    try { u = new URL(rawUrl); } catch (e) { return false; }
    const params = u.searchParams;
    const hashParams = new URLSearchParams((u.hash || '').replace(/^#/, ''));
    const errDesc = params.get('error_description') || hashParams.get('error_description') || params.get('error') || hashParams.get('error');
    if (errDesc) {
      setStatus(errDesc, 'err');
      openModal();
      return true;
    }
    const code = params.get('code');
    if (code) {
      setBusy(true, 'Finishing Google sign in...');
      try {
        await exchangePkceCode(code);
        setStatus('Signed in and synced!', 'ok');
        openModal();
      } catch (e) {
        setStatus((e && e.message) || 'Google sign in failed.', 'err');
        openModal();
      } finally {
        setBusy(false);
      }
      return true;
    }
    return false;
  }

  async function signInWithGoogle() {
    const verifier = randomBase64Url(32);
    const challenge = await sha256Base64Url(verifier);
    writeJson(PKCE_KEY, { verifier, createdAt: Date.now() });
    const redirectTo = isNative() ? REDIRECT_NATIVE : webRedirectUri();
    const authUrl = SUPABASE_URL + '/auth/v1/authorize?provider=google'
      + '&redirect_to=' + encodeURIComponent(redirectTo)
      + '&code_challenge=' + encodeURIComponent(challenge)
      + '&code_challenge_method=s256';

    if (isNative()) {
      const bridge = getBridge();
      if (!bridge || !bridge.openAuthUrl) {
        throw new Error('Native browser sign-in is unavailable on this build.');
      }
      const res = await bridge.openAuthUrl({ url: authUrl, callbackScheme: 'com.cachebrands.pixelhunt' });
      if (res && res.canceled) {
        writeJson(PKCE_KEY, null);
        return null;
      }
      if (res && res.url) {
        await handleAuthCallbackUrl(res.url);
      }
      return true;
    }

    // Web: standard PKCE browser redirect
    window.location.assign(authUrl);
    return true;
  }

  async function signInWithApple() {
    if (!isIos()) throw new Error('Sign in with Apple is only available on iOS.');
    const bridge = getBridge();
    if (!bridge || !bridge.signInWithApple) {
      throw new Error('Apple Sign-In bridge is unavailable on this build.');
    }
    const rawNonce = randomBase64Url(32);
    const res = await bridge.signInWithApple({ nonce: rawNonce });
    if (res && res.canceled) return null;
    if (!res || !res.identityToken) throw new Error('Apple did not return an identity token.');
    const data = await supaFetch('/auth/v1/token?grant_type=id_token', {
      method: 'POST',
      body: JSON.stringify({
        provider: 'apple',
        id_token: res.identityToken,
        nonce: rawNonce,
      }),
    });
    const next = normalizeSession(data);
    if (!next) throw new Error('Could not complete Apple sign in.');
    saveSession(next);
    await sync({ interactive: true });
    return next;
  }

  async function signOut() {
    const token = session && session.access_token;
    saveSession(null);
    deleteConfirmOpen = false;
    if (token) {
      try {
        await supaFetch('/auth/v1/logout', {
          method: 'POST',
          headers: { 'Authorization': 'Bearer ' + token },
        });
      } catch (e) {}
    }
    setStatus('Signed out. Your save stays on this device.', 'ok');
  }

  async function deleteAccount() {
    const token = await ensureFreshToken();
    if (!token) throw new Error('Sign in again before deleting your account.');
    const res = await fetch(DELETE_ACCOUNT_URL, {
      method: 'POST',
      headers: {
        'apikey': PUBLISHABLE_KEY,
        'Authorization': 'Bearer ' + token,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({}),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data || !data.ok) {
      throw new Error((data && data.error) || 'Could not delete account.');
    }
    saveSession(null);
    saveCloudMeta({ lastSyncedAt: 0, revision: 0, lastSyncedSig: '' });
    deleteConfirmOpen = false;
    setStatus('Account and cloud saves deleted. Local save kept on this device.', 'ok');
    return true;
  }

  // ---------- Cloud Save Fetch / Upsert / Conflict Resolution ----------
  async function fetchCloudRow(token) {
    const uid = session && session.user && session.user.id;
    if (!uid) return null;
    const rows = await supaFetch(
      '/rest/v1/game_saves?user_id=eq.' + encodeURIComponent(uid) + '&game_id=eq.' + encodeURIComponent(GAME_ID) + '&select=*',
      {
        method: 'GET',
        headers: { 'Authorization': 'Bearer ' + token },
      }
    );
    return Array.isArray(rows) && rows.length ? rows[0] : null;
  }

  async function upsertCloudSave(token, payload, nextRevision) {
    const uid = session && session.user && session.user.id;
    if (!uid) throw new Error('Not signed in.');
    const row = {
      user_id: uid,
      game_id: GAME_ID,
      schema_version: SCHEMA_VERSION,
      revision: Math.max(1, Number(nextRevision) || 1),
      progress_score: computeProgressScore(payload),
      payload: payload,
      device_label: deviceLabel(),
      updated_at: new Date().toISOString(),
    };
    const res = await supaFetch('/rest/v1/game_saves?on_conflict=user_id,game_id', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + token,
        'Prefer': 'resolution=merge-duplicates,return=representation',
      },
      body: JSON.stringify(row),
    });
    const saved = Array.isArray(res) && res.length ? res[0] : row;
    saveCloudMeta({
      lastSyncedAt: Date.now(),
      revision: Number(saved.revision) || row.revision,
      lastSyncedSig: stableSaveSignature(payload),
    });
    return saved;
  }

  async function sync(opts) {
    const interactive = !!(opts && opts.interactive);
    if (!session || !session.user) return { status: 'signed_out' };
    if (syncing) return { status: 'busy' };
    syncing = true;
    renderCloudUI();
    try {
      const token = await ensureFreshToken();
      if (!token) return { status: 'signed_out' };

      const localPayload = buildLocalPayload();
      const localSig = stableSaveSignature(localPayload);
      const localScore = computeProgressScore(localPayload);
      const localHas = hasMeaningfulProgress(localPayload);

      const cloudRow = await fetchCloudRow(token);

      if (!cloudRow || !cloudRow.payload) {
        await upsertCloudSave(token, localPayload, 1);
        if (interactive) setStatus('Local save uploaded to cloud!', 'ok');
        return { status: 'uploaded' };
      }

      const cloudPayload = cloudRow.payload;
      const cloudSig = stableSaveSignature(cloudPayload);
      const cloudScore = computeProgressScore(cloudPayload);
      const cloudHas = hasMeaningfulProgress(cloudPayload);
      const cloudRev = Number(cloudRow.revision) || 1;

      if (localSig === cloudSig) {
        saveCloudMeta({ lastSyncedAt: Date.now(), revision: cloudRev, lastSyncedSig: localSig });
        if (interactive) setStatus('Cloud save is up to date.', 'ok');
        return { status: 'unchanged' };
      }

      if (!localHas && cloudHas) {
        applyPayload(cloudPayload, 'cloud-restore');
        saveCloudMeta({ lastSyncedAt: Date.now(), revision: cloudRev, lastSyncedSig: cloudSig });
        if (interactive) setStatus('Cloud save restored to this device!', 'ok');
        return { status: 'restored' };
      }

      if (localHas && !cloudHas) {
        await upsertCloudSave(token, localPayload, cloudRev + 1);
        if (interactive) setStatus('Local save uploaded to cloud!', 'ok');
        return { status: 'uploaded' };
      }

      // Both local and cloud have meaningful, different progress.
      const localDirty = cloudMeta.lastSyncedSig ? (localSig !== cloudMeta.lastSyncedSig) : true;
      const cloudNewer = cloudRev > (cloudMeta.revision || 0);

      if (!localDirty && cloudNewer) {
        applyPayload(cloudPayload, 'cloud-restore');
        saveCloudMeta({ lastSyncedAt: Date.now(), revision: cloudRev, lastSyncedSig: cloudSig });
        if (interactive) setStatus('Updated from cloud save!', 'ok');
        return { status: 'restored' };
      }

      if (!cloudNewer && localDirty) {
        await upsertCloudSave(token, localPayload, cloudRev + 1);
        if (interactive) setStatus('Progress synced to cloud!', 'ok');
        return { status: 'uploaded' };
      }

      // On sign-in or diverged saves: if both have meaningful different progress, ask the player cleanly.
      if (interactive || (localHas && cloudHas && cloudNewer && localDirty)) {
        openConflictModal({ localPayload, cloudPayload, cloudRow });
        return { status: 'conflict' };
      }

      // Fallback for non-interactive sync: prefer higher score without losing progress.
      if (localScore >= cloudScore) {
        await upsertCloudSave(token, localPayload, cloudRev + 1);
        return { status: 'uploaded' };
      } else {
        applyPayload(cloudPayload, 'cloud-restore');
        saveCloudMeta({ lastSyncedAt: Date.now(), revision: cloudRev, lastSyncedSig: cloudSig });
        return { status: 'restored' };
      }
    } catch (e) {
      if (interactive) setStatus((e && e.message) || 'Sync failed. Try again.', 'err');
      return { status: 'error', error: e };
    } finally {
      syncing = false;
      renderCloudUI();
    }
  }

  function scheduleAutoSync() {
    if (!session || !session.user) return;
    if (syncTimer) clearTimeout(syncTimer);
    syncTimer = setTimeout(() => {
      syncTimer = null;
      sync({ interactive: false });
    }, AUTO_SYNC_MS);
  }

  function onLocalChange() {
    if (applyingExternal) return;
    scheduleNativeBackup(false);
    scheduleAutoSync();
  }

  // ---------- Conflict Modal ----------
  function formatWhen(ts) {
    if (!ts) return 'Unknown';
    try {
      const d = new Date(ts);
      if (isNaN(d.getTime())) return 'Unknown';
      return d.toLocaleString(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
    } catch (e) { return 'Unknown'; }
  }

  function renderStatsHtml(summary, whenStr, deviceStr) {
    return ''
      + '<div>BEST SCORE: <b>' + fmt(summary.best) + '</b></div>'
      + '<div>CASH: <b class="cashc">$' + fmt(summary.bank) + '</b></div>'
      + '<div>UPGRADES: <b>' + fmt(summary.upgrades) + '</b> &middot; MAPS: <b>' + fmt(summary.mapsCleared) + '</b></div>'
      + '<div>RUNS: <b>' + fmt(summary.runs) + '</b> &middot; MISSIONS: <b>' + fmt(summary.mDone) + '</b></div>'
      + (whenStr ? '<div class="cloud-meta">UPDATED: ' + whenStr + (deviceStr ? ' (' + deviceStr + ')' : '') + '</div>' : '');
  }

  function openConflictModal(conflict) {
    pendingConflict = conflict;
    const ov = $('ov-cloud-conflict');
    if (!ov) return;
    const cloudSum = summarizePayload(conflict.cloudPayload);
    const localSum = summarizePayload(conflict.localPayload);
    const cBox = $('cloud-conflict-cloud');
    const lBox = $('cloud-conflict-local');
    if (cBox) cBox.innerHTML = renderStatsHtml(cloudSum, formatWhen(conflict.cloudRow && conflict.cloudRow.updated_at), conflict.cloudRow && conflict.cloudRow.device_label);
    if (lBox) lBox.innerHTML = renderStatsHtml(localSum, formatWhen(conflict.localPayload && conflict.localPayload.savedAt), deviceLabel());
    ov.classList.remove('hidden');
  }

  function closeConflictModal() {
    pendingConflict = null;
    const ov = $('ov-cloud-conflict');
    if (ov) ov.classList.add('hidden');
  }

  async function resolveConflict(choice) {
    if (!pendingConflict) { closeConflictModal(); return; }
    const { localPayload, cloudPayload, cloudRow } = pendingConflict;
    const cloudRev = Number(cloudRow && cloudRow.revision) || 1;
    closeConflictModal();
    setBusy(true, choice === 'cloud' ? 'Restoring cloud save...' : 'Uploading device save...');
    try {
      if (choice === 'cloud') {
        applyPayload(cloudPayload, 'cloud-conflict-keep-cloud');
        saveCloudMeta({ lastSyncedAt: Date.now(), revision: cloudRev, lastSyncedSig: stableSaveSignature(cloudPayload) });
        setStatus('Kept cloud save and restored it to this device.', 'ok');
      } else {
        const token = await ensureFreshToken();
        if (!token) throw new Error('Sign in again to upload your save.');
        await upsertCloudSave(token, localPayload, cloudRev + 1);
        setStatus('Kept this device save and uploaded it to cloud.', 'ok');
      }
    } catch (e) {
      setStatus((e && e.message) || 'Could not resolve save conflict.', 'err');
    } finally {
      setBusy(false);
    }
  }

  // ---------- Modal UI ----------
  function setStatus(msg, kind) {
    statusMsg = msg || '';
    statusKind = kind || '';
    renderCloudUI();
  }

  function setBusy(flag, msg) {
    busy = !!flag;
    if (msg != null) { statusMsg = msg; statusKind = ''; }
    renderCloudUI();
  }

  function openModal() {
    const ov = $('ov-cloud');
    if (!ov) return;
    deleteConfirmOpen = false;
    renderCloudUI();
    ov.classList.remove('hidden');
  }

  function closeModal() {
    const ov = $('ov-cloud');
    if (ov) ov.classList.add('hidden');
    deleteConfirmOpen = false;
  }

  function renderCloudUI() {
    const signedIn = !!(session && session.user);
    // Update title & pause Cloud Save buttons
    ['btn-cloud-t', 'btn-cloud-p'].forEach(id => {
      const btn = $(id);
      if (!btn) return;
      btn.classList.toggle('cloud-on', signedIn);
      btn.textContent = signedIn ? 'CLOUD SAVE ✓' : 'CLOUD SAVE';
    });

    const outBox = $('cloud-signed-out');
    const inBox = $('cloud-signed-in');
    if (outBox) outBox.classList.toggle('hidden', signedIn);
    if (inBox) inBox.classList.toggle('hidden', !signedIn);

    const appleBtn = $('btn-cloud-apple');
    if (appleBtn) appleBtn.classList.toggle('hidden', !isIos());

    const statusEl = $('cloud-status');
    if (statusEl) {
      statusEl.textContent = statusMsg || (syncing ? 'Syncing cloud save...' : '');
      statusEl.className = 'cloud-status' + (statusKind === 'err' ? ' err' : (statusKind === 'ok' ? ' ok' : '')) + (!statusEl.textContent ? ' hidden' : '');
    }

    if (!signedIn) {
      const submitBtn = $('btn-cloud-email-submit');
      const toggleBtn = $('btn-cloud-mode-toggle');
      const forgotBtn = $('btn-cloud-forgot');
      if (submitBtn) {
        submitBtn.textContent = authMode === 'signup' ? 'CREATE ACCOUNT' : 'SIGN IN WITH EMAIL';
        submitBtn.disabled = busy;
      }
      if (toggleBtn) {
        toggleBtn.textContent = authMode === 'signup' ? 'Have an account? Sign in' : 'New player? Create account';
        toggleBtn.disabled = busy;
      }
      if (forgotBtn) {
        forgotBtn.classList.toggle('hidden', authMode === 'signup');
        forgotBtn.disabled = busy;
      }
      ['btn-cloud-google', 'btn-cloud-apple'].forEach(id => {
        const b = $(id); if (b) b.disabled = busy;
      });
    } else {
      const emailEl = $('cloud-account-email');
      if (emailEl) emailEl.textContent = session.user.email || 'Signed-in account';
      const syncedEl = $('cloud-last-synced');
      if (syncedEl) {
        syncedEl.textContent = syncing
          ? 'Syncing...'
          : (cloudMeta.lastSyncedAt ? 'Last synced: ' + formatWhen(cloudMeta.lastSyncedAt) : 'Not synced yet');
      }
      const syncBtn = $('btn-cloud-sync');
      if (syncBtn) {
        syncBtn.disabled = busy || syncing;
        syncBtn.textContent = syncing ? 'SYNCING...' : 'SYNC NOW';
      }
      const outBtn = $('btn-cloud-signout');
      if (outBtn) outBtn.disabled = busy;
      const delBtn = $('btn-cloud-delete-open');
      if (delBtn) {
        delBtn.disabled = busy;
        delBtn.classList.toggle('hidden', deleteConfirmOpen);
      }
      const delConfirm = $('cloud-delete-confirm');
      if (delConfirm) delConfirm.classList.toggle('hidden', !deleteConfirmOpen);
      const delYes = $('btn-cloud-delete-yes');
      if (delYes) delYes.disabled = busy;
      const delNo = $('btn-cloud-delete-no');
      if (delNo) delNo.disabled = busy;
    }
  }

  function wireUI() {
    const clickSfx = () => { if (window.Sfx && window.Sfx.click) { window.Sfx.init && window.Sfx.init(); window.Sfx.click(); } };

    ['btn-cloud-t', 'btn-cloud-p'].forEach(id => {
      const el = $(id);
      if (el) el.addEventListener('click', () => { clickSfx(); setStatus('', ''); openModal(); });
    });

    if ($('btn-cloud-close')) $('btn-cloud-close').addEventListener('click', () => { clickSfx(); closeModal(); });

    if ($('btn-cloud-google')) {
      $('btn-cloud-google').addEventListener('click', async () => {
        clickSfx();
        setBusy(true, 'Opening Google sign in...');
        try {
          await signInWithGoogle();
          if (isAndroid()) setStatus('Complete sign in in your browser to return here.', '');
        } catch (e) {
          setStatus((e && e.message) || 'Google sign in failed.', 'err');
        } finally {
          setBusy(false);
        }
      });
    }

    if ($('btn-cloud-apple')) {
      $('btn-cloud-apple').addEventListener('click', async () => {
        clickSfx();
        setBusy(true, 'Signing in with Apple...');
        try {
          const res = await signInWithApple();
          if (res) setStatus('Signed in with Apple and synced!', 'ok');
          else setStatus('', '');
        } catch (e) {
          setStatus((e && e.message) || 'Apple sign in failed.', 'err');
        } finally {
          setBusy(false);
        }
      });
    }

    const form = $('cloud-email-form');
    if (form) {
      form.addEventListener('submit', async ev => {
        ev.preventDefault();
        clickSfx();
        const email = ($('cloud-email') && $('cloud-email').value) || '';
        const pass = ($('cloud-password') && $('cloud-password').value) || '';
        setBusy(true, authMode === 'signup' ? 'Creating account...' : 'Signing in...');
        try {
          if (authMode === 'signup') {
            const r = await signUpWithEmail(email, pass);
            if (r.needsConfirm) setStatus('Account created! Check your email to confirm, then sign in.', 'ok');
            else setStatus('Account created and save synced!', 'ok');
          } else {
            await signInWithEmail(email, pass);
            setStatus('Signed in and synced!', 'ok');
          }
          if ($('cloud-password')) $('cloud-password').value = '';
        } catch (e) {
          setStatus((e && e.message) || 'Authentication failed.', 'err');
        } finally {
          setBusy(false);
        }
      });
    }

    if ($('btn-cloud-mode-toggle')) {
      $('btn-cloud-mode-toggle').addEventListener('click', () => {
        clickSfx();
        authMode = authMode === 'signup' ? 'signin' : 'signup';
        setStatus('', '');
      });
    }

    if ($('btn-cloud-forgot')) {
      $('btn-cloud-forgot').addEventListener('click', async () => {
        clickSfx();
        const email = ($('cloud-email') && $('cloud-email').value) || '';
        setBusy(true, 'Sending password reset email...');
        try {
          await forgotPassword(email);
          setStatus('Password reset link sent to ' + email.trim() + '.', 'ok');
        } catch (e) {
          setStatus((e && e.message) || 'Could not send reset email.', 'err');
        } finally {
          setBusy(false);
        }
      });
    }

    if ($('btn-cloud-sync')) {
      $('btn-cloud-sync').addEventListener('click', async () => {
        clickSfx();
        setStatus('', '');
        await sync({ interactive: true });
      });
    }

    if ($('btn-cloud-signout')) {
      $('btn-cloud-signout').addEventListener('click', async () => {
        clickSfx();
        await signOut();
      });
    }

    if ($('btn-cloud-delete-open')) {
      $('btn-cloud-delete-open').addEventListener('click', () => {
        clickSfx();
        deleteConfirmOpen = true;
        renderCloudUI();
      });
    }

    if ($('btn-cloud-delete-no')) {
      $('btn-cloud-delete-no').addEventListener('click', () => {
        clickSfx();
        deleteConfirmOpen = false;
        renderCloudUI();
      });
    }

    if ($('btn-cloud-delete-yes')) {
      $('btn-cloud-delete-yes').addEventListener('click', async () => {
        clickSfx();
        setBusy(true, 'Deleting account and cloud saves...');
        try {
          await deleteAccount();
        } catch (e) {
          setStatus((e && e.message) || 'Could not delete account.', 'err');
        } finally {
          setBusy(false);
        }
      });
    }

    if ($('btn-conflict-cloud')) {
      $('btn-conflict-cloud').addEventListener('click', () => { clickSfx(); resolveConflict('cloud'); });
    }
    if ($('btn-conflict-local')) {
      $('btn-conflict-local').addEventListener('click', () => { clickSfx(); resolveConflict('local'); });
    }
  }

  // ---------- Boot ----------
  let booted = false;
  async function init() {
    if (booted) return;
    booted = true;
    wireUI();
    renderCloudUI();

    if (window.Meta && window.Meta.onPersist) {
      window.Meta.onPersist((_save, opts) => {
        if (opts && opts.fromCloud) return;
        onLocalChange();
      });
    }

    // 1. Hydrate from durable native backup if localStorage was cleared or behind.
    await hydrateFromNativeBackup();

    // 2. Web OAuth PKCE callback (?code=...)
    if (!isNative() && window.location && window.location.search) {
      const sp = new URLSearchParams(window.location.search);
      if (sp.has('code') || sp.has('error') || sp.has('error_description')) {
        const cbUrl = window.location.href;
        try {
          window.history.replaceState({}, '', window.location.pathname + window.location.hash);
        } catch (e) {}
        await handleAuthCallbackUrl(cbUrl);
      }
    }

    // 3. Native deep-link listener + cold-start launch URL (Android Custom Tab return)
    const capApp = getCapApp();
    if (capApp) {
      if (capApp.addListener) {
        capApp.addListener('appUrlOpen', ev => {
          if (ev && ev.url) handleAuthCallbackUrl(ev.url);
        });
        capApp.addListener('appStateChange', st => {
          if (st && !st.isActive) {
            writeNativeBackupNow();
            if (session && session.user) sync({ interactive: false });
          }
        });
      }
      if (capApp.getLaunchUrl) {
        try {
          const launch = await capApp.getLaunchUrl();
          if (launch && launch.url) await handleAuthCallbackUrl(launch.url);
        } catch (e) {}
      }
    }

    // 4. Flush native backup & cloud sync on page hide / tab background
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) {
        writeNativeBackupNow();
        if (session && session.user) sync({ interactive: false });
      }
    });
    window.addEventListener('pagehide', () => {
      writeNativeBackupNow();
    });

    // 5. Background sync on boot if already signed in
    if (session && session.user) {
      sync({ interactive: false });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }

  return {
    SUPABASE_URL,
    GAME_ID,
    ACCOUNT_DELETION_URL,
    init,
    openModal,
    closeModal,
    closeConflictModal,
    onLocalChange,
    computeProgressScore,
    summarizePayload,
    hasMeaningfulProgress,
    buildLocalPayload,
    applyPayload,
    hydrateFromNativeBackup,
    writeNativeBackupNow,
    signInWithEmail,
    signUpWithEmail,
    forgotPassword,
    signInWithGoogle,
    signInWithApple,
    signOut,
    deleteAccount,
    sync,
    resolveConflict,
    handleAuthCallbackUrl,
    get session() { return session; },
    get meta() { return cloudMeta; },
  };
})();
