#!/usr/bin/env python3
"""End-to-end Playwright verification for Pixel Hunt 1.4.0 Cloud Save, Auth, Native Backup & Delete Account."""
import http.server, json, socketserver, threading, sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]

class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=str(ROOT), **kw)
    def log_message(self, *a): pass

def start_server():
    httpd = socketserver.TCPServer(('127.0.0.1', 0), QuietHandler)
    port = httpd.server_address[1]
    t = threading.Thread(target=httpd.serve_forever, daemon=True)
    t.start()
    return httpd, port

def main():
    httpd, port = start_server()
    base = f'http://127.0.0.1:{port}'
    fails = []
    def check(name, ok, info=''):
        print(('PASS ' if ok else 'FAIL ') + name + (f'  ({info})' if info and not ok else ''))
        if not ok: fails.append(name)

    try:
        with sync_playwright() as p:
            browser = p.chromium.launch()

            # 1. Web UI + Offline-First + Email Auth + Cloud Sync + Conflict Modal + Delete Account
            ctx = browser.new_context(viewport={'width': 390, 'height': 844})
            page = ctx.new_page()
            console_errs = []
            page.on('pageerror', lambda e: console_errs.append(str(e)))

            cloud_store = {'row': None}
            seen_requests = []

            def handle_supa(route):
                req = route.request
                url = req.url
                seen_requests.append((req.method, url, req.post_data))
                headers = {'content-type': 'application/json', 'access-control-allow-origin': '*'}
                if '/auth/v1/token?grant_type=password' in url:
                    return route.fulfill(status=200, headers=headers, body=json.dumps({
                        'access_token': 'tok_test_123',
                        'refresh_token': 'ref_test_123',
                        'expires_in': 3600,
                        'user': {'id': 'user-1', 'email': 'hunter@cachebrands.com'}
                    }))
                if '/auth/v1/token?grant_type=pkce' in url:
                    return route.fulfill(status=200, headers=headers, body=json.dumps({
                        'access_token': 'tok_google_123',
                        'refresh_token': 'ref_google_123',
                        'expires_in': 3600,
                        'user': {'id': 'user-g', 'email': 'google@cachebrands.com'}
                    }))
                if '/auth/v1/token?grant_type=id_token' in url:
                    return route.fulfill(status=200, headers=headers, body=json.dumps({
                        'access_token': 'tok_apple_123',
                        'refresh_token': 'ref_apple_123',
                        'expires_in': 3600,
                        'user': {'id': 'user-a', 'email': 'apple@privaterelay.appleid.com'}
                    }))
                if '/auth/v1/logout' in url:
                    return route.fulfill(status=204, headers=headers, body='')
                if '/rest/v1/game_saves' in url:
                    if req.method == 'GET':
                        rows = [cloud_store['row']] if cloud_store['row'] else []
                        return route.fulfill(status=200, headers=headers, body=json.dumps(rows))
                    if req.method == 'POST':
                        body = json.loads(req.post_data or '{}')
                        cloud_store['row'] = body
                        return route.fulfill(status=201, headers=headers, body=json.dumps([body]))
                if '/functions/v1/delete-account' in url:
                    cloud_store['row'] = None
                    return route.fulfill(status=200, headers=headers, body=json.dumps({'ok': True}))
                return route.fulfill(status=200, headers=headers, body='{}')

            page.route('https://hnzsxuvsmlsfxjmbewvj.supabase.co/**', handle_supa)

            page.goto(f'{base}/index.html', wait_until='networkidle')
            check('Title screen loads without login prompt', page.locator('#ov-title').is_visible() and not page.locator('#ov-cloud').is_visible())
            check('CLOUD SAVE button visible on title screen', page.locator('#btn-cloud-t').is_visible())

            # Give local player some progress
            page.evaluate("""() => {
              PH.setMoney(1250);
              Meta.save.stats.runs = 3;
              Meta.save.bestClassic = 4200;
              localStorage.setItem('pixelhunt.best', '4200');
              localStorage.setItem('pixelhunt.playerName', JSON.stringify('ACE'));
              Meta.persist();
            }""")

            # Dismiss daily reward popup if shown on fresh launch
            if page.locator('#ov-daily').is_visible(): page.click('#btn-daily-close')
            # Open Cloud Save modal
            page.click('#btn-cloud-t')
            check('Cloud Save modal opens', page.locator('#ov-cloud').is_visible())
            check('Google button visible on web', page.locator('#btn-cloud-google').is_visible())
            check('Apple button hidden on web (iOS only)', not page.locator('#btn-cloud-apple').is_visible())

            # Sign in with Email & Password -> uploads local save
            page.fill('#cloud-email', 'hunter@cachebrands.com')
            page.fill('#cloud-password', 'secret123')
            page.click('#btn-cloud-email-submit')
            page.wait_for_selector('#cloud-signed-in', state='visible')
            check('Signed-in view shows account email', 'hunter@cachebrands.com' in page.locator('#cloud-account-email').inner_text())
            check('Local save uploaded to game_saves with game_id=pixel-hunt',
                  cloud_store['row'] is not None and cloud_store['row'].get('game_id') == 'pixel-hunt'
                  and cloud_store['row'].get('payload', {}).get('best') == 4200
                  and cloud_store['row'].get('payload', {}).get('playerName') == 'ACE'
                  and cloud_store['row'].get('progress_score', 0) > 0)

            # Conflict resolution: mutate both local and cloud so they diverge
            cloud_store['row']['revision'] = 5
            cloud_store['row']['payload']['best'] = 9999
            cloud_store['row']['payload']['save']['bank'] = 7777
            cloud_store['row']['payload']['save']['bestClassic'] = 9999
            page.evaluate("""() => {
              PH.setMoney(3333);
              Meta.save.stats.runs = 4;
              Meta.persist();
            }""")
            page.click('#btn-cloud-sync')
            page.wait_for_selector('#ov-cloud-conflict', state='visible')
            check('Conflict modal appears with both Keep Cloud Save and Keep This Device',
                  page.locator('#btn-conflict-cloud').is_visible() and page.locator('#btn-conflict-local').is_visible()
                  and '9,999' in page.locator('#cloud-conflict-cloud').inner_text()
                  and '3,333' in page.locator('#cloud-conflict-local').inner_text())

            # Choose Keep Cloud Save
            page.click('#btn-conflict-cloud')
            page.wait_for_selector('#ov-cloud-conflict', state='hidden')
            restored_bank = page.evaluate('Meta.save.bank')
            restored_best = page.evaluate("JSON.parse(localStorage.getItem('pixelhunt.best'))")
            check('Keep Cloud Save restores cloud bank & best', restored_bank == 7777 and restored_best == 9999, f'bank={restored_bank}, best={restored_best}')

            # Delete Account (2-step confirmation)
            page.click('#btn-cloud-delete-open')
            check('Delete confirmation box appears', page.locator('#cloud-delete-confirm').is_visible())
            page.click('#btn-cloud-delete-yes')
            page.wait_for_selector('#cloud-signed-out', state='visible')
            check('Delete Account calls /functions/v1/delete-account and signs out',
                  any('/functions/v1/delete-account' in u for _, u, _ in seen_requests) and cloud_store['row'] is None)
            check('Local save preserved after Delete Account', page.evaluate('Meta.save.bank') == 7777)

            # Pause menu CLOUD SAVE button
            page.click('#btn-cloud-close')
            page.click('#btn-play')
            page.wait_for_timeout(150)
            page.click('#btn-pause')
            check('CLOUD SAVE button visible in pause menu', page.locator('#btn-cloud-p').is_visible())

            # 2. Durable Native Backup + iOS Apple Sign-In + Google Native PKCE
            ctx2 = browser.new_context(viewport={'width': 390, 'height': 844})
            page2 = ctx2.new_page()
            page2.route('https://hnzsxuvsmlsfxjmbewvj.supabase.co/**', handle_supa)

            backup_payload = json.dumps({
                'schemaVersion': 10,
                'savedAt': 1766700000000,
                'save': {'v': 10, 'bank': 5432, 'bestClassic': 8888, 'stats': {'runs': 9, 'earned': 12000}},
                'best': 8888,
                'playerName': 'BACKUP'
            })
            page2.add_init_script(f"""(() => {{

              window.__writes = [];
              window.__authUrls = [];
              window.Capacitor = {{
                isNativePlatform: () => true,
                getPlatform: () => 'ios',
                Plugins: {{
                  App: {{ addListener: () => ({{ remove: () => {{}} }}), getLaunchUrl: async () => ({{}}) }},
                  CloudBridge: {{
                    readBackup: async () => ({{ raw: {json.dumps(backup_payload)} }}),
                    writeBackup: async (arg) => {{ window.__writes.push(arg.raw); return {{ ok: true }}; }},
                    openAuthUrl: async (arg) => {{
                      window.__authUrls.push(arg.url);
                      return {{ url: 'com.cachebrands.pixelhunt://auth/callback?code=pkce_code_ok' }};
                    }},
                    signInWithApple: async (arg) => ({{ identityToken: 'apple_jwt_ok', user: 'apple_u1', nonceEcho: arg.nonce }}),
                  }}
                }}
              }};
            }})()""")

            page2.goto(f'{base}/index.html', wait_until='networkidle')
            page2.wait_for_timeout(200)
            hyd_bank = page2.evaluate('Meta.save.bank')
            hyd_best = page2.evaluate("JSON.parse(localStorage.getItem('pixelhunt.best'))")
            hyd_name = page2.evaluate("JSON.parse(localStorage.getItem('pixelhunt.playerName'))")
            check('Durable native backup hydrates cleared localStorage on boot',
                  hyd_bank == 5432 and hyd_best == 8888 and hyd_name == 'BACKUP',
                  f'bank={hyd_bank}, best={hyd_best}, name={hyd_name}')

            if page2.locator('#ov-daily').is_visible(): page2.click('#btn-daily-close')
            page2.click('#btn-cloud-t')
            check('Sign in with Apple button visible on iOS', page2.locator('#btn-cloud-apple').is_visible())

            # Test Google native PKCE flow
            page2.click('#btn-cloud-google')
            page2.wait_for_selector('#cloud-signed-in', state='visible')
            auth_urls = page2.evaluate('window.__authUrls')
            check('Google native PKCE opens system browser with s256 challenge & deep link redirect',
                  len(auth_urls) == 1 and 'code_challenge_method=s256' in auth_urls[0] and 'com.cachebrands.pixelhunt%3A%2F%2Fauth%2Fcallback' in auth_urls[0])
            check('Google native PKCE signs in via grant_type=pkce', 'google@cachebrands.com' in page2.locator('#cloud-account-email').inner_text())

            # Sign out and test Apple native sign-in
            page2.click('#btn-cloud-signout')
            page2.wait_for_selector('#cloud-signed-out', state='visible')
            page2.click('#btn-cloud-apple')
            page2.wait_for_selector('#cloud-signed-in', state='visible')
            check('Sign in with Apple exchanges id_token via Supabase', 'apple@privaterelay.appleid.com' in page2.locator('#cloud-account-email').inner_text())

            # Privacy policy check
            priv_txt = (ROOT / 'privacy.html').read_text()
            check('privacy.html includes Cloud Save and Account Deletion section + link',
                  'Cloud Save and Account Deletion' in priv_txt and 'https://cachebrands.com/account-deletion/' in priv_txt)
            check('Zero console pageerrors', len(console_errs) == 0, console_errs)

            browser.close()
    finally:
        httpd.shutdown()

    print('RESULT', 'ALL PASS' if not fails else f'{len(fails)} FAILED: {fails}')
    sys.exit(1 if fails else 0)

if __name__ == '__main__':
    main()
