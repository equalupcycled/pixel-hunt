// CI-only demo driver for the App Review screen recording (never part of the release build; injected into the
// simulator bundle by tools/review-recording/demo.sh). It plays Pixel Hunt in real time by clicking the same buttons a
// player would and shooting with the game's own bot logic, then shows the results, the Upgrades shop and Credits.
(function () {
  'use strict';
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const $ = id => document.getElementById(id);
  const vis = id => { const e = $(id); return !!(e && !e.classList.contains('hidden') && e.offsetParent !== null); };
  const click = id => { const e = $(id); if (e) { e.click(); console.log('PHDEMO click ' + id); return true; } console.log('PHDEMO missing ' + id); return false; };
  const log = s => console.log('PHDEMO ' + s);
  let botOn = false;
  function frame() {
    try { if (botOn && window.PH && PH.botStep && PH.canActNow()) PH.botStep({ react: 0.35, jitter: 4 }); } catch (e) {}
    requestAnimationFrame(frame);
  }
  setInterval(() => { // always dismiss the extra prompts a run can show
    if (vis('ov-continue')) click('btn-norevive');
    if (vis('ov-name')) click('btn-name-ok');
  }, 700);
  async function waitUntil(fn, ms) { const t = Date.now(); while (Date.now() - t < ms) { if (fn()) return true; await sleep(200); } return false; }
  async function main() {
    log('start');
    await waitUntil(() => window.PH && vis('ov-title') || vis('ov-daily'), 20000);
    await sleep(3000);
    if (vis('ov-daily')) { await sleep(1200); click('btn-daily-claim'); await sleep(2500); }
    await waitUntil(() => vis('ov-title') && !vis('ov-daily'), 10000);
    await sleep(2500); click('btn-how'); await sleep(4500); click('btn-how-close'); await sleep(1500);
    click('btn-play');
    requestAnimationFrame(frame);
    botOn = true;
    const t0 = Date.now();
    while (Date.now() - t0 < 50000 && !vis('ov-over')) await sleep(250);
    botOn = false;
    if (!vis('ov-over')) { click('btn-pause'); await sleep(1500); click('btn-quit'); await sleep(1500); }
    await waitUntil(() => vis('ov-over'), 10000);
    log('results');
    await sleep(4500);
    click('btn-go-shop'); await sleep(3500);
    const tabs = Array.from(document.querySelectorAll('#shop-tabs button')).slice(0, 4);
    for (const b of tabs) { b.click(); log('shop tab ' + (b.textContent || '').trim()); await sleep(2800); }
    click('btn-next'); await sleep(2000);
    if (vis('ov-over')) { click('btn-menu'); await sleep(2500); }
    click('btn-about'); await sleep(4000); click('btn-about-close'); await sleep(2500);
    log('done');
  }
  main().catch(e => log('error ' + e));
})();
