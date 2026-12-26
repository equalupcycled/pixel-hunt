// Pixel Hunt - leaderboard abstraction.
// Local provider: top-100 per board in localStorage, with a free-text player name (max 12 chars). Works offline.
// Online provider: global leaderboard on Supabase (pressbound-ai project, table pixel_hunt_scores, RPC pixel_hunt_submit_score).
//   Read:   GET  {url}/rest/v1/pixel_hunt_scores?board=eq.<board>&select=name,score,round,weapon,map,infinity,ts&order=score.desc,ts.asc&limit=<N>
//   Submit: POST {url}/rest/v1/rpc/pixel_hunt_submit_score  body {p_board, p_map, p_name, p_score, p_round, p_weapon, p_infinity, p_ts} -> {rank, id, ts}
// Classic uses one shared key 'classic'. Infinity boards use per-map keys like 'meadow:inf'.
// Every online call falls back to the local board on error, timeout or when offline.
'use strict';
window.LEADERBOARD_CONFIG = {
  size: 100,               // max tracked entries per board (global Top 100)
  tiers: [10, 50, 100],    // leaderboard views
  nameMax: 12,
  online: { enabled: true, url: 'https://tiyvnmbqjoxpuvxekyya.supabase.co', key: 'sb_publishable_tYLEN3aWDuVDcEVTaS5iWg_qXaDTFs8', timeoutMs: 4500 },
};

window.Leaderboard = (() => {
  const cfg = window.LEADERBOARD_CONFIG;
  const KEY = 'pixelhunt.board.v1';
  const CLASSIC_KEY = 'classic';
  const boardKey = (map, infinity) => infinity ? (map + ':inf') : CLASSIC_KEY;
  const MAP_IDS = ['meadow', 'lake', 'snow', 'desert', 'night'];
  const TIERS = cfg.tiers || [10, 50, 100];

  const LocalProvider = {
    _migrate(all) {
      if (!all || all._v >= 2) return all || {};
      const merged = [];
      MAP_IDS.forEach(m => { (all[m] || []).forEach(e => merged.push(Object.assign({}, e, { map: e.map || m }))); });
      (all[CLASSIC_KEY] || []).forEach(e => merged.push(e));
      merged.sort((a, b) => b.score - a.score || (a.ts || 0) - (b.ts || 0));
      all[CLASSIC_KEY] = merged.slice(0, cfg.size);
      all._v = 2;
      return all;
    },
    _all() { try { return this._migrate(JSON.parse(localStorage.getItem(KEY)) || {}); } catch (e) { return { _v: 2 }; } },
    _save(all) { try { all._v = 2; localStorage.setItem(KEY, JSON.stringify(all)); } catch (e) {} },
    async fetchTop(map, limit = cfg.size) { return (this._all()[map] || []).slice(0, limit); },
    async submitScore(map, entry) {
      const all = this._all(), list = all[map] || [];
      list.push(entry); list.sort((a, b) => b.score - a.score || a.ts - b.ts);
      all[map] = list.slice(0, cfg.size); this._save(all);
      const rank = all[map].indexOf(entry);
      return { rank: rank >= 0 ? rank + 1 : null };
    },
    qualifies(map, score) {
      if (score <= 0) return false;
      const list = this._all()[map] || [];
      return list.length < cfg.size || score > list[list.length - 1].score;
    },
  };

  const OnlineProvider = {
    get ready() { return cfg.online.enabled && !!cfg.online.url && !!cfg.online.key; },
    _headers(extra) {
      return Object.assign({ apikey: cfg.online.key, Authorization: 'Bearer ' + cfg.online.key }, extra || {});
    },
    async _fetch(path, opts) {
      const ctl = typeof AbortController !== 'undefined' ? new AbortController() : null;
      const t = setTimeout(() => { if (ctl) ctl.abort(); }, cfg.online.timeoutMs || 4500);
      try {
        const init = Object.assign({}, opts || {});
        init.headers = this._headers(init.headers);
        if (ctl) init.signal = ctl.signal;
        const r = await fetch(cfg.online.url.replace(/\/$/, '') + path, init);
        if (!r.ok) throw new Error('HTTP ' + r.status);
        const txt = await r.text();
        return txt ? JSON.parse(txt) : null;
      } finally { clearTimeout(t); }
    },
    /** Resolves the array of rows, or null when online is unavailable / failed. */
    async fetchTop(board, limit = 10) {
      if (!this.ready) return null;
      const n = Math.max(1, Math.min(cfg.size, parseInt(limit, 10) || 10));
      const q = 'board=eq.' + encodeURIComponent(board) +
        '&select=name,score,round,weapon,map,infinity,ts&order=score.desc,ts.asc&limit=' + n;
      try {
        const rows = await this._fetch('/rest/v1/pixel_hunt_scores?' + q);
        return Array.isArray(rows) ? rows : null;
      } catch (e) { return null; }
    },
    /** Resolves {rank, id, ts} or null on failure. */
    async submitScore(board, entry) {
      if (!this.ready) return null;
      const inf = !!entry.infinity || /:inf$/.test(board);
      let map = String(entry.map || '').toLowerCase();
      if (MAP_IDS.indexOf(map) < 0) map = String(board).split(':')[0];
      if (MAP_IDS.indexOf(map) < 0) map = 'meadow';
      const score = Math.floor(Number(entry.score) || 0);
      if (score <= 0) return null;
      const body = {
        p_board: board,
        p_map: map,
        p_name: cleanName(entry.name),
        p_score: score,
        p_round: Math.max(1, Math.floor(Number(entry.round) || 1)),
        p_weapon: String(entry.weapon || 'handgun').slice(0, 32),
        p_infinity: inf,
        p_ts: Math.floor(Number(entry.ts) || Date.now()),
      };
      try {
        const res = await this._fetch('/rest/v1/rpc/pixel_hunt_submit_score', {
          method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body),
        });
        const o = Array.isArray(res) ? res[0] : res;
        if (!o || typeof o !== 'object') return null;
        const rank = o.rank == null ? null : Number(o.rank);
        return { rank: rank && rank > 0 ? rank : null, id: o.id, ts: o.ts };
      } catch (e) { return null; }
    },
  };

  /** Clean a player name: letters/digits/space and . - _ ' ! only, collapsed spaces, max 12 chars. */
  function cleanName(n) {
    let s = String(n == null ? '' : n).normalize('NFC').replace(/[^\p{L}\p{N} ._'!-]/gu, '').replace(/\s+/g, ' ').trim();
    s = Array.from(s).slice(0, cfg.nameMax).join('').trim();
    return s || 'HUNTER';
  }
  const nameOf = e => e.name || e.initials || 'HUNTER'; // old entries used 3-letter initials

  /** Smallest tier (10, 50, 100) that contains a 1-based rank, or null. */
  function tierForRank(rank) {
    if (!rank || rank < 1) return null;
    for (const t of TIERS) if (rank <= t) return t;
    return null;
  }
  /** 1-based rank a score would take in a sorted list (ties: the new score goes after equal older scores). */
  function estimateRank(list, score) {
    let i = 0;
    while (i < list.length && Number(list[i].score) >= score) i++;
    return i + 1;
  }

  return {
    local: LocalProvider, online: OnlineProvider, cleanName, nameOf, NAME_MAX: cfg.nameMax,
    TIERS: TIERS.slice(), SIZE: cfg.size, tierForRank,
    boardKey, CLASSIC_KEY,
    /**
     * Does this score make the global Top 100? Resolves
     * { qualifies, tier: 10|50|100|null, estRank, source: 'online'|'local' }.
     * Falls back to this device's board when offline.
     */
    async qualifies(map, score, infinity) {
      score = Number(score) || 0;
      const key = boardKey(map, infinity);
      if (score <= 0) return { qualifies: false, tier: null, estRank: null, source: 'local' };
      let list = await OnlineProvider.fetchTop(key, cfg.size), source = 'online';
      if (!list) { list = await LocalProvider.fetchTop(key, cfg.size); source = 'local'; }
      list = list.slice().sort((a, b) => b.score - a.score || (a.ts || 0) - (b.ts || 0));
      const qualifies = list.length < cfg.size || score > Number(list[list.length - 1].score);
      const estRank = qualifies ? estimateRank(list, score) : null;
      return { qualifies, tier: qualifies ? (tierForRank(estRank) || cfg.size) : null, estRank, source };
    },
    /**
     * Save locally (always) and online (if reachable). Resolves
     * { rank, localRank, onlineRank, source, online } where rank is the global rank when online.
     */
    async submitScore(map, entry) {
      const inf = !!entry.infinity;
      const e = Object.assign({ ts: Date.now() }, entry, { name: cleanName(entry.name != null ? entry.name : entry.initials), infinity: inf });
      delete e.initials;
      if (!e.map || MAP_IDS.indexOf(e.map) < 0) e.map = MAP_IDS.indexOf(map) >= 0 ? map : 'meadow';
      const key = boardKey(map, inf);
      const local = await LocalProvider.submitScore(key, e);
      const online = await OnlineProvider.submitScore(key, e);
      const onlineRank = online && online.rank ? online.rank : null;
      return {
        rank: onlineRank || local.rank,
        localRank: local.rank,
        onlineRank,
        source: online ? 'online' : 'local',
        online,
      };
    },
    /** Online top list if available, otherwise local. Resolves {list, source}. */
    async fetchTop(map, limit, infinity) {
      const key = boardKey(map, infinity);
      const n = Math.max(1, parseInt(limit, 10) || 10);
      const o = await OnlineProvider.fetchTop(key, n);
      if (o) return { list: o, source: 'online' };
      return { list: await LocalProvider.fetchTop(key, n), source: 'local' };
    },
  };
})();
