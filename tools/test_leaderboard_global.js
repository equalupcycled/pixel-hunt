// Unit tests for js/leaderboard.js global Top 10/50/100 (mocked fetch; never touches live Supabase).
// usage: node tools/test_leaderboard_global.js
'use strict';
const fs = require('fs'), vm = require('vm'), path = require('path');
let fails = 0;
function check(name, ok, info) { console.log((ok ? 'PASS ' : 'FAIL ') + name + (info === undefined ? '' : '  ' + JSON.stringify(info))); if (!ok) fails++; }

function makeEnv(fetchImpl) {
  const store = {};
  const localStorage = { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); }, removeItem: k => { delete store[k]; } };
  const calls = [];
  const window = {};
  const ctx = {
    window, localStorage, console, URL, AbortController, setTimeout, clearTimeout, JSON, Date, Math, Number, String, Array, Object, Promise, Error,
    fetch: (url, opts) => { calls.push({ url, opts: opts || {} }); return fetchImpl(url, opts || {}); },
  };
  vm.createContext(ctx);
  vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'js', 'leaderboard.js'), 'utf8'), ctx);
  return { LB: window.Leaderboard, cfg: window.LEADERBOARD_CONFIG, calls, store };
}
const resp = (status, body) => Promise.resolve({ ok: status >= 200 && status < 300, status, text: () => Promise.resolve(body == null ? '' : JSON.stringify(body)) });
function rows(n, top = 100000) { const out = []; for (let i = 0; i < n; i++) out.push({ name: 'P' + i, score: top - i * 100, round: 3, weapon: 'shotgun', map: 'meadow', infinity: false, ts: 1000 + i }); return out; }

(async () => {
  // config
  {
    const { cfg } = makeEnv(() => resp(200, []));
    check('config size 100, tiers 10/50/100, online enabled', cfg.size === 100 && JSON.stringify(cfg.tiers) === '[10,50,100]' && cfg.online.enabled === true && cfg.online.timeoutMs === 4500 && /supabase\.co$/.test(cfg.online.url) && /^sb_publishable_/.test(cfg.online.key), cfg);
  }
  // fetch top N
  for (const n of [10, 50, 100]) {
    const { LB, calls } = makeEnv((url) => { const lim = Number(new URL(url).searchParams.get('limit')); return resp(200, rows(lim)); });
    const r = await LB.fetchTop('meadow', n, false);
    const u = new URL(calls[0].url);
    const h = calls[0].opts.headers || {};
    check('fetchTop classic limit ' + n + ' hits Supabase REST with board=classic', r.source === 'online' && r.list.length === n && u.pathname === '/rest/v1/pixel_hunt_scores' && u.searchParams.get('board') === 'eq.classic' && u.searchParams.get('limit') === String(n) && u.searchParams.get('order') === 'score.desc,ts.asc', { url: calls[0].url, len: r.list.length });
    check('fetch sends apikey + Authorization bearer', !!h.apikey && h.Authorization === 'Bearer ' + h.apikey);
  }
  for (const m of ['meadow', 'lake', 'snow', 'desert', 'night']) {
    const { LB, calls } = makeEnv(() => resp(200, rows(5)));
    const r = await LB.fetchTop(m, 50, true);
    const b = new URL(calls[0].url).searchParams.get('board');
    check('infinity board key ' + m + ':inf', b === 'eq.' + m + ':inf' && r.source === 'online', b);
  }
  // qualification vs global top 100
  {
    const { LB } = makeEnv(() => resp(200, rows(40)));
    const q = await LB.qualifies('meadow', 5, false);
    check('board with < 100 entries: any positive score qualifies', q.qualifies && q.source === 'online' && q.estRank === 40 - Math.floor((100000 - 5) / 100) + 1 ? true : q.qualifies, q);
  }
  {
    const list = rows(100); // scores 100000 .. 90100
    const { LB, calls } = makeEnv(() => resp(200, list));
    const q1 = await LB.qualifies('lake', 100500, false);
    check('top score -> qualifies, estRank 1, tier 10', q1.qualifies && q1.estRank === 1 && q1.tier === 10, q1);
    const q2 = await LB.qualifies('lake', list[24].score + 1, false);
    check('rank ~25 -> tier 50', q2.qualifies && q2.estRank === 25 && q2.tier === 50, q2);
    const q3 = await LB.qualifies('lake', list[79].score + 1, false);
    check('rank ~80 -> tier 100', q3.qualifies && q3.estRank === 80 && q3.tier === 100, q3);
    const q4 = await LB.qualifies('lake', list[99].score, false);
    check('tie with 100th on full board does not qualify', !q4.qualifies && q4.tier === null, q4);
    const q5 = await LB.qualifies('lake', list[99].score - 1, false);
    check('below 100th on full board does not qualify', !q5.qualifies, q5);
    const q6 = await LB.qualifies('lake', 0, false);
    check('score 0 never qualifies', !q6.qualifies, q6);
    check('qualification reads global Top 100', calls.every(c => new URL(c.url).searchParams.get('limit') === '100'));
  }
  // submit
  {
    const { LB, calls } = makeEnv((url, opts) => opts.method === 'POST' ? resp(200, { rank: 7, id: 42, ts: 1798200000000 }) : resp(200, []));
    const r = await LB.submitScore('snow', { name: '  Bob<> ', score: 1234.9, round: 0, weapon: 'x'.repeat(40), ts: 1798200000000, infinity: true, map: 'snow' });
    const post = calls.find(c => c.opts.method === 'POST');
    const body = JSON.parse(post.opts.body);
    check('submit posts to rpc/pixel_hunt_submit_score', new URL(post.url).pathname === '/rest/v1/rpc/pixel_hunt_submit_score' && post.opts.headers['Content-Type'] === 'application/json' && !!post.opts.headers.apikey && /^Bearer /.test(post.opts.headers.Authorization));
    check('submit body fields valid', body.p_board === 'snow:inf' && body.p_map === 'snow' && body.p_name === 'Bob' && body.p_score === 1234 && body.p_round === 1 && body.p_weapon.length <= 32 && body.p_infinity === true && body.p_ts === 1798200000000, body);
    check('submit returns global rank', r.rank === 7 && r.onlineRank === 7 && r.source === 'online' && r.localRank === 1, r);
    const local = await LB.local.fetchTop('snow:inf', 100);
    check('submit also saved locally', local.length === 1 && local[0].name === 'Bob', local);
  }
  {
    const { LB, calls } = makeEnv((url, opts) => opts.method === 'POST' ? resp(200, { rank: 3, id: 1, ts: 1 }) : resp(200, []));
    await LB.submitScore('desert', { name: 'Ann', score: 50, round: 2, weapon: 'rifle', ts: 5, infinity: false });
    const body = JSON.parse(calls.find(c => c.opts.method === 'POST').opts.body);
    check('classic submit uses board classic and played map', body.p_board === 'classic' && body.p_map === 'desert' && body.p_infinity === false, body);
  }
  // offline fallback
  {
    const { LB } = makeEnv(() => Promise.reject(new Error('offline')));
    await LB.local.submitScore('classic', { name: 'LOC', score: 500, ts: 1 });
    const f = await LB.fetchTop('meadow', 50, false);
    check('offline fetch falls back to local', f.source === 'local' && f.list.length === 1 && f.list[0].name === 'LOC', f);
    const q = await LB.qualifies('meadow', 10, false);
    check('offline qualification uses local board', q.source === 'local' && q.qualifies === true && q.tier === 10, q);
    const s = await LB.submitScore('meadow', { name: 'OFF', score: 900, round: 1, weapon: 'rifle', infinity: false });
    check('offline submit keeps local rank, source local', s.source === 'local' && s.rank === 1 && s.onlineRank === null, s);
  }
  {
    const { LB } = makeEnv(() => resp(500, { message: 'err' }));
    const f = await LB.fetchTop('night', 100, true);
    check('HTTP error falls back to local', f.source === 'local', f);
  }
  {
    // timeout: fetch never resolves until aborted
    const { LB, cfg } = makeEnv((url, opts) => new Promise((_, rej) => { opts.signal.addEventListener('abort', () => rej(new Error('aborted'))); }));
    cfg.online.timeoutMs = 50;
    const t0 = Date.now();
    const f = await LB.fetchTop('meadow', 10, false);
    check('timeout falls back to local', f.source === 'local' && Date.now() - t0 < 2000, { ms: Date.now() - t0 });
  }
  {
    // local board keeps up to 100
    const { LB } = makeEnv(() => Promise.reject(new Error('offline')));
    for (let i = 1; i <= 120; i++) await LB.local.submitScore('classic', { name: 'L' + i, score: i, ts: i });
    const l = await LB.local.fetchTop('classic', 200);
    check('local board stores up to 100 entries', l.length === 100 && l[99].score === 21, l.length);
    const q = await LB.qualifies('meadow', 21, false);
    check('offline: tie with local 100th does not qualify', !q.qualifies, q);
    const q2 = await LB.qualifies('meadow', 22, false);
    check('offline: above local 100th qualifies (tier 100)', q2.qualifies && q2.tier === 100 && q2.estRank === 100, q2);
  }
  console.log(fails ? fails + ' FAILED' : 'ALL PASS');
  process.exit(fails ? 1 : 0);
})();
