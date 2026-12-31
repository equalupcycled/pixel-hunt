# Browser test for the global Top 10/50/100 leaderboard UI. Supabase is mocked via route interception,
# so NO rows are written to the live table. usage: python3 tools/test_leaderboard_ui.py [URL]
import json, sys, re, os
from urllib.parse import urlparse, parse_qs
from playwright.sync_api import sync_playwright

URL = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8811/'
fails = []
def check(name, ok, info=None):
    print(('PASS ' if ok else 'FAIL ') + name + ('' if info is None else '  ' + json.dumps(info)))
    if not ok: fails.append(name)

MAPS = ['meadow', 'lake', 'snow', 'desert', 'night']
def mk(n, base):
    return [{'name': 'GLB%d' % i, 'score': base - i * 10, 'round': 2, 'weapon': 'rifle', 'map': 'meadow', 'infinity': False, 'ts': 100 + i} for i in range(n)]

class Fake:
    def __init__(self):
        self.boards = {'classic': mk(60, 5000)}
        for m in MAPS: self.boards[m + ':inf'] = mk(15, 3000)
        self.offline = False
        self.posts = []
        self.gets = []
    def handle(self, route, req):
        if self.offline:
            route.abort(); return
        u = urlparse(req.url)
        if u.path.endswith('/rpc/pixel_hunt_submit_score'):
            body = json.loads(req.post_data or '{}')
            self.posts.append(body)
            b = self.boards.setdefault(body['p_board'], [])
            row = {'name': body['p_name'], 'score': body['p_score'], 'round': body['p_round'], 'weapon': body['p_weapon'], 'map': body['p_map'], 'infinity': body['p_infinity'], 'ts': body['p_ts']}
            b.append(row); b.sort(key=lambda e: (-e['score'], e['ts']))
            rank = b.index(row) + 1
            route.fulfill(status=200, content_type='application/json', body=json.dumps({'rank': rank, 'id': 999, 'ts': body['p_ts']}), headers={'Access-Control-Allow-Origin': '*'})
            return
        q = parse_qs(u.query)
        board = q.get('board', ['eq.'])[0][3:]
        lim = int(q.get('limit', ['10'])[0])
        self.gets.append((board, lim))
        rows = self.boards.get(board, [])[:lim]
        route.fulfill(status=200, content_type='application/json', body=json.dumps(rows), headers={'Access-Control-Allow-Origin': '*'})

def vis(pg, id_):
    return pg.evaluate("id => { const e = document.getElementById(id); return !!e && !e.classList.contains('hidden'); }", id_)

def txt(pg, id_):
    return pg.evaluate("id => (document.getElementById(id) || {}).textContent || ''", id_)

def dismiss_daily(pg):
    pg.evaluate("document.getElementById('ov-daily').classList.add('hidden')")

def finish_to_end(pg):
    pg.evaluate("PH.setScore(PH.score)")
    pg.evaluate("PH.forceDie()")
    pg.wait_for_function("!document.getElementById('ov-continue').classList.contains('hidden')||!document.getElementById('ov-ad').classList.contains('hidden')||!document.getElementById('ov-over').classList.contains('hidden')||!document.getElementById('ov-name').classList.contains('hidden')", timeout=10000)
    pg.wait_for_timeout(250)
    if vis(pg, 'ov-continue'):
        pg.evaluate("document.getElementById('btn-norevive').click()"); pg.wait_for_timeout(350)
    for _ in range(20):
        if vis(pg, 'ov-ad'):
            pg.evaluate("(() => { const b = document.querySelector('#ov-ad button, #ov-ad .pbtn'); if (b) b.click(); else document.getElementById('ov-ad').classList.add('hidden'); })()")
            pg.wait_for_timeout(300)
        else:
            break
    pg.wait_for_function("!document.getElementById('ov-over').classList.contains('hidden')||!document.getElementById('ov-name').classList.contains('hidden')", timeout=10000)
    pg.wait_for_timeout(300)

def play_and_die(pg, score, infinity=False):
    if infinity:
        pg.evaluate("PH.startInfinity()")
    else:
        pg.evaluate("PH.newGame()")
    pg.wait_for_function("PH.state==='intro'||PH.state==='play'", timeout=8000)
    pg.evaluate("PH.skipIntro()")
    pg.evaluate("s => PH.setScore(s)", score)
    finish_to_end(pg)

with sync_playwright() as p:
    import os
    _exe = os.environ.get('PW_CHROMIUM')
    b = p.chromium.launch(executable_path=_exe) if _exe else p.chromium.launch()
    fake = Fake()
    c = b.new_context(viewport={'width': 390, 'height': 844}, device_scale_factor=2, is_mobile=True, has_touch=True)
    c.route(re.compile(r'https://tiyvnmbqjoxpuvxekyya\.supabase\.co/.*'), fake.handle)
    pg = c.new_page(); errs = []
    pg.on('pageerror', lambda e: errs.append(str(e)))
    pg.goto(URL, wait_until='load'); pg.evaluate("localStorage.clear()"); pg.reload(wait_until='load'); pg.wait_for_timeout(800)
    dismiss_daily(pg)

    # --- leaderboard overlay: tiers on Classic
    pg.click('#btn-board'); pg.wait_for_timeout(600)
    check('classic board opens', vis(pg, 'ov-board'))
    check('tier buttons present', pg.evaluate("document.querySelectorAll('#board-tiers [data-tier]').length") == 3)
    rows = pg.evaluate("document.querySelectorAll('#board-list .brow').length")
    check('TOP 10 shows 10 rows', rows == 10, rows)
    check('source label GLOBAL TOP 10 · CLASSIC', txt(pg, 'board-src') == 'GLOBAL TOP 10 \u00b7 CLASSIC', txt(pg, 'board-src'))
    pg.click('#board-tiers [data-tier="50"]'); pg.wait_for_timeout(500)
    rows = pg.evaluate("document.querySelectorAll('#board-list .brow').length")
    check('TOP 50 shows all 60 -> 50 rows', rows == 50, rows)
    check('label GLOBAL TOP 50 · CLASSIC', txt(pg, 'board-src') == 'GLOBAL TOP 50 \u00b7 CLASSIC', txt(pg, 'board-src'))
    check('TOP 50 requested limit 50', ('classic', 50) in fake.gets, fake.gets[-3:])
    scroll = pg.evaluate("(() => { const l = document.getElementById('board-list'); return {sh: l.scrollHeight, ch: l.clientHeight, oy: getComputedStyle(l).overflowY}; })()")
    check('list scrolls inside itself', scroll['oy'] == 'auto' and scroll['sh'] > scroll['ch'], scroll)
    lay = pg.evaluate("(() => { const c = document.getElementById('btn-board-close').getBoundingClientRect(); const t = document.getElementById('board-tiers').getBoundingClientRect(); return {closeTop: c.top, tiersTop: t.top, h: innerHeight}; })()")
    check('close button and tier tabs stay on screen with Top 50', lay['closeTop'] >= 0 and lay['tiersTop'] >= 0 and lay['tiersTop'] < lay['h'], lay)
    pg.click('#board-tiers [data-tier="100"]'); pg.wait_for_timeout(500)
    rows = pg.evaluate("document.querySelectorAll('#board-list .brow').length")
    foot = pg.evaluate("(document.querySelector('#board-list .board-foot') || {}).textContent || ''")
    check('TOP 100 shows 60 existing rows (no 40 empty rows)', rows == 60, rows)
    check('footer Showing 60 of 100', foot == 'Showing 60 of 100', foot)
    check('label GLOBAL TOP 100 · CLASSIC', txt(pg, 'board-src') == 'GLOBAL TOP 100 \u00b7 CLASSIC', txt(pg, 'board-src'))

    # --- infinity boards keep tier
    pg.evaluate("['meadow','lake','snow','desert','night'].forEach(m => PH.Meta.save.cleared[m] = 'test'); PH.Meta.persist()")
    pg.click('#btn-board-close')
    pg.evaluate("PH.openBoard('meadow', 'infinity', true)"); pg.wait_for_timeout(600)
    check('infinity keeps selected tier 100', txt(pg, 'board-src').startswith('GLOBAL TOP 100 \u00b7 '), txt(pg, 'board-src'))
    tabs = pg.evaluate("[...document.querySelectorAll('#board-tabs button')].map(b => b.textContent)")
    check('infinity map tabs shown', len(tabs) >= 1, tabs)
    for m in tabs:
        pg.evaluate("n => [...document.querySelectorAll('#board-tabs button')].find(b => b.textContent === n).click()", m)
        pg.wait_for_timeout(400)
        s = txt(pg, 'board-src')
        check('infinity tab %s shows TOP 100 for that map' % m, s == 'GLOBAL TOP 100 \u00b7 %s INFINITY' % m, s)
    pg.click('#board-tiers [data-tier="10"]'); pg.wait_for_timeout(400)
    rows = pg.evaluate("document.querySelectorAll('#board-list .brow').length")
    check('infinity TOP 10 shows 10 rows', rows == 10 and 'GLOBAL TOP 10' in txt(pg, 'board-src'), [rows, txt(pg, 'board-src')])
    pg.click('#btn-board-close')

    # --- first qualifying run asks for a name
    pg.evaluate("PH.toTitle && PH.toTitle()"); pg.wait_for_timeout(300); dismiss_daily(pg)
    play_and_die(pg, 4400)
    check('first time: name entry shown', vis(pg, 'ov-name'), pg.evaluate("[...document.querySelectorAll('.overlay:not(.hidden)')].map(e=>e.id)"))
    title = txt(pg, 'name-title')
    check('name entry title is NEW TOP 10/50/100', title in ('NEW TOP 10!', 'NEW TOP 50!', 'NEW TOP 100!'), title)
    pg.fill('#name-input', 'JohnD')
    pg.click('#btn-name-ok'); pg.wait_for_timeout(800)
    check('after save: game over shown', vis(pg, 'ov-over') and not vis(pg, 'ov-name'))
    gr = txt(pg, 'go-rank')
    check('rank banner says GLOBAL CLASSIC', 'GLOBAL CLASSIC LEADERBOARD' in gr, gr)
    check('score posted with chosen name', len(fake.posts) == 1 and fake.posts[0]['p_name'] == 'JohnD' and fake.posts[0]['p_board'] == 'classic', fake.posts)
    saved = pg.evaluate("localStorage.getItem('pixelhunt.playerName')")
    check('name saved in localStorage', saved and 'JohnD' in saved, saved)

    # open board right after submit -> highlighted row
    if pg.locator('#go-more-body').is_hidden() and pg.locator('#btn-go-more').is_visible():
        pg.click('#btn-go-more')
    pg.click('#btn-go-board'); pg.wait_for_timeout(700)
    me = pg.evaluate("(() => { const m = document.querySelector('#board-list .brow.me'); return m ? m.textContent : null; })()")
    check('submitted row highlighted on board', me is not None and 'JohnD' in me, [me, txt(pg, 'board-src')])
    pg.click('#btn-board-close')

    # --- returning player: auto-submit, no prompt
    pg.evaluate("PH.toTitle && PH.toTitle()"); pg.wait_for_timeout(300); dismiss_daily(pg)
    play_and_die(pg, 4500)
    pg.wait_for_timeout(500)
    check('returning: no name prompt', not vis(pg, 'ov-name'))
    check('returning: game over shown', vis(pg, 'ov-over'))
    check('returning: auto-submitted with saved name', len(fake.posts) == 2 and fake.posts[1]['p_name'] == 'JohnD', fake.posts)
    gr = txt(pg, 'go-rank')
    check('returning: global rank banner', gr.startswith('#') and 'GLOBAL CLASSIC LEADERBOARD' in gr, gr)

    # --- change name from leaderboard
    if pg.locator('#go-more-body').is_hidden() and pg.locator('#btn-go-more').is_visible():
        pg.click('#btn-go-more')
    pg.click('#btn-go-board'); pg.wait_for_timeout(600)
    chip = txt(pg, 'board-name-txt')
    check('name chip shows saved name', 'JohnD' in chip, chip)
    pg.click('#btn-board-rename'); pg.wait_for_timeout(300)
    check('CHANGE NAME opens name overlay', vis(pg, 'ov-name') and txt(pg, 'name-title') == 'CHANGE NAME', txt(pg, 'name-title'))
    top = pg.evaluate("(() => { const el = document.elementFromPoint(innerWidth/2, innerHeight/2); return el && (el.closest('.overlay') || {}).id; })()")
    check('name overlay is on top of leaderboard', top == 'ov-name', top)
    pg.fill('#name-input', 'NewName')
    pg.click('#btn-name-ok'); pg.wait_for_timeout(300)
    check('rename closes overlay, board still open', not vis(pg, 'ov-name') and vis(pg, 'ov-board'))
    check('chip updated', 'NewName' in txt(pg, 'board-name-txt'), txt(pg, 'board-name-txt'))
    check('rename did not submit a score', len(fake.posts) == 2, len(fake.posts))
    pg.click('#btn-board-close')

    # --- infinity auto-submit under new name
    pg.evaluate("PH.toTitle && PH.toTitle()"); pg.wait_for_timeout(300); dismiss_daily(pg)
    pg.evaluate("PH.openInfinity()"); pg.wait_for_timeout(300)
    play_and_die(pg, 2950, infinity=True)
    pg.wait_for_timeout(500)
    last = fake.posts[-1] if fake.posts else {}
    check('infinity run auto-submitted to map infinity board with new name', len(fake.posts) == 3 and last.get('p_name') == 'NewName' and str(last.get('p_board', '')).endswith(':inf') and last.get('p_infinity') is True, fake.posts)
    check('infinity: no name prompt', not vis(pg, 'ov-name'))
    gr = txt(pg, 'go-rank')
    check('infinity banner GLOBAL <MAP> INFINITY', 'GLOBAL' in gr and 'INFINITY LEADERBOARD' in gr, gr)

    # --- offline fallback
    fake.offline = True
    pg.evaluate("PH.toTitle && PH.toTitle()"); pg.wait_for_timeout(300); dismiss_daily(pg)
    pg.click('#btn-board'); pg.wait_for_timeout(800)
    s = txt(pg, 'board-src')
    check('offline label THIS DEVICE TOP 100 · CLASSIC', s == 'THIS DEVICE TOP 100 \u00b7 CLASSIC', s)
    rows = pg.evaluate("document.querySelectorAll('#board-list .brow').length")
    names = pg.evaluate("[...document.querySelectorAll('#board-list .brow b')].map(b => b.firstChild && b.firstChild.textContent)")
    check('offline shows local scores', rows == 10 and any(n in ('JohnD', 'NewName') for n in names), names)
    pg.click('#btn-board-close')
    fake.offline = False

    check('no page errors', not errs, errs)
    pg.screenshot(path='/workspace/ph-lb-shots/classic.png') if False else None
    b.close()
print('RESULT', 'ALL PASS' if not fails else '%d FAILED: %s' % (len(fails), fails))
sys.exit(1 if fails else 0)
