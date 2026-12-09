# Pixel Hunt

Retro pixel hunting high-score game. Mobile-first HTML5 canvas, no build step, no external assets
(all art is drawn in code, all sound is synthesized with WebAudio).

## Run locally
```
python3 -m http.server 8080   # then open http://localhost:8080
```
Any static host works (Render static site, GitHub Pages, Netlify, Cloudflare Pages). Publish dir = repo root, no build command.
Live game: https://pixel-hunt-o4vw.onrender.com/ (Render static site, auto-deploys from `main` of https://github.com/equalupcycled/pixel-hunt).
Landing / download page (does not replace the game): https://pixel-hunt-o4vw.onrender.com/home.html.

## Files
- `index.html` - the game: layout + overlays (title + map select, how-to, upgrades, pause, continue, game over, name entry, leaderboard, credits, ad layer) + Open Graph tags. Title screen links to the landing page.
- `home.html`, `css/home.css`, `img/` - public landing / download page (Play Now, Android APK, iPhone Add to Home Screen). The game stays at `/` and `/index.html` so the installed PWA is unchanged.
- `privacy.html`, `terms.html` - Privacy Policy and Terms of Use (Cache Brands LLC)
- `css/style.css` - pixel UI styling for the game
- `js/game.js` - game loop, sprites, pixel font, maps/backgrounds, weapons, turrets, gadgets, bosses, upgrades UI, input
- `js/economy.js` - weapons, turrets, gear, maps, cosmetics, price formula, difficulty curve, payouts (shared with the simulator)
- `js/meta.js` - persistent save (schema v8: Classic bank/upgrades/equipment, plus a shared Infinity wallet + upgrade tree, missions, achievements, daily calendar, stats, per-map Classic and Infinity bests, map clears); migrates v1–v7 saves
- `js/leaderboard.js` - local top-10 per map for Classic and Infinity (`map:inf`) + stubbed online provider
- `js/share.js` - "Share to Facebook" (Web Share API -> Facebook sharer fallback); `SHARE_CONFIG.GAME_URL`
- `js/audio.js` - Web Audio synth: per-weapon shots, reloads, animal hit cries, boss roar, and quiet looping chiptune (menu and gameplay). Separate Sound and Music toggles are saved in localStorage.
- `js/ads.js` - ad abstraction (web placeholder / AdMob on native)
- `tools/econ-sim.js` - Monte Carlo economy simulator: `node tools/econ-sim.js --table`, `--fit` (refits the price CURVE), `--balance`; also prints an Infinity early-game re-upgrade pace
- `tools/test_playwright.py` - headless test + screenshots (serve the folder on :8799 first)
- `manifest.webmanifest`, `sw.js`, `icons/` - PWA (installable, works offline); `icons/share-banner.png` = 1200x628 og:image

## Rules
- Everything flies/runs **left to right**: enters on the left edge, and if it reaches the right edge unshot it escapes = **1 miss (X)**.
- Lose: **3 escapes TOTAL per run** (birds, ground animals, a hatched boss-egg bird, or a boss that leaves = 1 X each). Hits don't clear X's. Lucky Feather raises the limit to 4, then 5.
- A **PERFECT round** (every target hit) gives one X back.
- **Watch ad to continue** (once per run): restarts the **same round you lost**, **keeps your score** and cash earned this run, and clears all X's. If the run started at round 1 it stays ranked.
- **Checkpoints** at the start of rounds 5, 10, 15... are saved per map (Infinity has its own). Game over also offers *Continue from Round N checkpoint* (X's cleared, score from 0, not ranked) or *Start from Round 1* (ranked).
  Rounds 10, 20... are boss rounds, so their checkpoint puts you right in front of the boss.
- **Clear a map** by defeating its **round 30 boss** (the 3rd boss). That unlocks **Infinity** for that map (endless rounds, a **separate Infinity high score**) and the Classic run **automatically continues** into the **next map** — score and money keep accumulating until you lose, and the end-of-run 2X applies to the full run. Maps cannot be bought; they unlock in order (Meadow → Lake → Snowy Forest → Desert → Night Hunt) only by clearing the previous one. Map select shows clear progress (N/30) or “Clear Meadow to unlock” for the next locked map, and a celebratory “New map unlocked: Lake!” banner after the clear. Players who already bought or played a map keep it (no refunds). Saves that already reached round 30 are granted the clear on load.
- **Infinity progression is shared** across every Infinity map, and is **completely separate** from Classic. Entering Infinity starts you over with the free shotgun (no upgrades) and an Infinity wallet of $0. Classic money, upgrades, and loadout are never spent or changed by Infinity play. In Infinity, upgrades have **no level cap** (except one-time unlocks, maps, and the 3 turret pads): each extra level costs more (×1.22 past the Classic cap) and gains shrink but stay nonzero. The Upgrades screen is labeled Classic or Infinity and shows the matching wallet; it is still only reachable from the title screen and game over.
- Manual reload for every weapon: RELOAD / BOLT / NOCK / VENT button, swipe down (tap weapons) or R / Space.
- Pink decoys (the pink birds with a heart) are protected: shooting one costs cash + points; letting them fly by is free. Turrets never shoot them. Round 3 reminds you: "DON'T SHOOT PINK DECOYS (-$)."
- Meadow is the original hunt: ducks, bluebirds, gold birds, pink decoys, and deer. Each later map keeps every animal from earlier maps and adds its own animals gradually — the map's signature animals first (announced on the round header), then one new animal at a time around rounds 6, 14, and 22 (Lake: kingfisher, frog, beaver; Snowy Forest: ptarmigan, fox, weasel; Desert: hawk, scorpion, jackrabbit; Night: moth, raccoon, skunk). The round intro header reads e.g. `ROUND 14` / `NEW: BEAVER!`.
- Every 10th round is a **boss round** (Classic and Infinity) with a health bar. The boss patrols the upper sky, left to right and back, and periodically drops **eggs**. Smash an egg before it hatches for a few points; a hatched bird flies left-to-right and is **1 X** if it escapes. Drop rate rises with boss tier (round 10 / 20 / 30 / Infinity) and harder maps, and each map's boss drops that map's bird types. A timer still counts down: if it hits zero the boss flies off for **1 X** (this keeps fights from lasting forever and is the same skill check as before, just no longer tied to a single pass).
- The **Upgrades** screen is only available between runs (title screen and game over). There is no shop between rounds or in the pause menu.
- Money, upgrades and equipment **persist** (localStorage `pixelhunt.save.v1`, schema v8). High score overall in `pixelhunt.best`, per-map Classic and Infinity bests in the save.

## Arsenal
| Weapon | Input | Role | Unlock |
|---|---|---|---|
| Shotgun | tap | starter; wide spread, forgiving | free |
| Handgun | tap | fast precise taps, big mag, small hit area, crits pay 2x | 2 upgrades owned |
| Rifle | tap | one round from the hunter through the tap point, pierces a line; ground game pays 1.5x | 12 |
| Bow | hold/release | silent (misses don't break streak), arcing arrows with travel time, full draw = 2 dmg to bosses; gold pays 2x | 24 |
| Machine Gun | hold | sprays a belt, long reload, hits pay 65% | 40 |
| Laser Gun | hold | beam sweep, heat instead of ammo, manual VENT, hits pay 85% | 90 |

Each has 3-5 upgrade tracks (capacity, reload, accuracy/size, special). **Gun Sling** (30 upgrades) adds a 2nd slot and a SWAP button.

Turrets (need **Turret Pads**, up to 3 slots): Pellet Turret (20), Tesla Coil (55, chain lightning), Missile Pod (75, homing splash).
They lock on and fire (shots land; regular animals go down in one hit, bosses take normal turret damage), have a few shots per round, and pay 40% / 50% points. They will not waste a shot on a decoy or a target already leaving the screen.

Gadgets (charges per run): Flak Grenade (tap FLAK, tap the sky), Bird Call (next 3 birds golden), Duck Decoy (birds gather + slow 6 s).
Gear: Hunter's Eye, Focus Scope (slow-mo), Lucky Feather (4-5 misses allowed), Bounty Hunter ($ multiplier), Flashlight (Night map).
Perks (late-game, expensive, in a dedicated shop tab; Infinity levels have no cap): Speed Loader, Reserve Ammo, Combo Keeper, Critical Shot, Egg Sniper, Cash Magnet, Second Chance, Deer Whisperer, Bullet Time.
**Auto Reload** is not sold for coins (`perk.auto` has `shop: false`, so `TOTAL_LEVELS` is 324). Get it with the 15-minute rewarded-ad boost or the `auto_reload_forever` Play purchase (level-1 speed, 0.20 s). Saves that already bought `perk.auto` with coins keep their level and speed (grandfathered); those levels no longer count toward prices or the owned total.
Cosmetics: 5 hunter skins, 6 crosshair colors (fixed prices, no gameplay effect).

## Maps & bosses
| Map | Unlock | $ / pts | Animals | Boss |
|---|---|---|---|---|
| Meadow | always open | 1.0 / 1.0 | ducks, bluebirds, deer | Giant Eagle / Big Buck |
| Lake | clear Meadow (R30 boss) | 1.3 / 1.2 | ducks, geese (2 hits) skimming low, swimming geese | Goose King |
| Snowy Forest | clear Lake | 1.7 / 1.5 | gliding snow owls, hopping rabbits, wolves (2 hits) | Yeti Owl |
| Desert | clear Snowy Forest | 2.2 / 1.8 | circling vultures, roadrunners, coyotes (2 hits) | Thunderbird |
| Night Hunt | clear Desert | 2.8 / 2.3 | bats, owls, glowing eyes in the bushes; dark - only the flashlight shows them | Bat King |

## Economy (tuned with tools/econ-sim.js)
- 329 purchasable levels (including 50 perk levels; maps are not purchasable). Price = 1000 x track weight x (1 + 3% x track level) x CURVE[upgrades owned].
  The CURVE is the higher pre-total-miss set (kept at John's request). Campaign runs end at the round 30 boss, so late-game earnings per campaign run are a bit lower than an endless climb. Infinity uses the same early-game prices (so the first re-upgrades still take about 6 games each) and then an exponential cost past the Classic cap.
- Simulated average player: 6.71 games per purchase (p10 4, median 6, p90 11), ~154 h to max everything (~128 h watching 2x ads). Maps are no longer purchasable, so the late curve stays on Meadow income unless a map has been cleared.
  Examples: Handgun $9,000, Laser Gun $96,000.
- Side income scales with the cheapest next upgrade: missions 10%, daily calendar 8-35%, achievements one-time.

## Leaderboard
`js/leaderboard.js`: `Leaderboard.submitScore(map, {name, score, round, weapon})`, `Leaderboard.fetchTop(map)`, `Leaderboard.qualifies(map, score)`.
Today: local top 10 per map (`pixelhunt.board.v1`), plus a separate Infinity board per map under keys like `meadow:inf`. After a qualifying run the player types a name (free text, up to 12 characters; letters, digits, spaces and . - _ ' ! - cleaned by `Leaderboard.cleanName`, remembered for next time). Old initials entries still display.
Online later: set `LEADERBOARD_CONFIG.online = { enabled: true, url: 'https://<api>' }`. Expected API (e.g. a Render web service + Postgres):
`POST /scores` `{map, name, score, round, weapon, ts}` -> `{rank}`; `GET /scores?map=lake&limit=10` -> `[{name, score, round, weapon, ts}]`. Infinity uses map keys such as `lake:inf`.
Validate scores and names server-side (length, profanity filter) (rate limit, sanity caps per round) before trusting them.

## Share to Facebook
Game over and leaderboard have **SHARE TO FACEBOOK**. `js/share.js`:
1. `navigator.share({title, text, url, files})` when available - on phones this is the system share sheet (Facebook, Messenger, WhatsApp...).
   Text: "I scored 51,550 on Pixel Hunt (Lake, round 14)! Can you beat me?" + game URL; a 1200x628 score-card PNG is attached when the browser can share files.
2. Otherwise opens `https://www.facebook.com/sharer/sharer.php?u=GAME_URL` (and copies the text to the clipboard, since Facebook ignores pre-filled text).
No Facebook SDK or app ID needed. **Once hosted**: set `SHARE_CONFIG.GAME_URL` in `js/share.js` and make `og:url` / `og:image` in `index.html` absolute URLs.
Capacitor: `npm i @capacitor/share` - `share.js` already prefers `Capacitor.Plugins.Share.share({title, text, url})` when present
(to attach the image natively, write it with `@capacitor/filesystem` and pass `files: [uri]`).

## Ads / AdMob
`js/ads.js` exposes `Ads.showInterstitial()` (shown at game over) and `Ads.showRewarded()` (continue once per run,
2X run earnings, daily 2X, Auto Reload 15 min).
- **Web:** clearly labeled placeholder ads only (5 s countdown, "AD" label, close). No ad network, no data.
- **Android app (1.2.0+):** real Google AdMob via `@capacitor-community/admob` 8.5.1. On launch the app requests Google
  **UMP** consent (and shows the form where required), then initializes AdMob and preloads ads. App ID
  `ca-app-pub-8973868878563106~9562337152` (`android/app/src/main/res/values/strings.xml` → manifest meta-data);
  interstitial `ca-app-pub-8973868878563106/6932304389`, rewarded `ca-app-pub-8973868878563106/3985355650`
  (`AD_CONFIG` in `js/ads.js`). The release build has testing **off**; the debug test APK (`data-ads-test="1"`) requests
  Google test ads. Rewards are granted only after the ad is dismissed with the reward earned; if no ad can load,
  Continue is granted anyway. A **Privacy choices** link appears in the title footer where Google requires it.
- **Ad-free** (`Meta.isAdFree()`, from Remove Ads or the Starter Bundle) skips interstitials and grants rewarded bonuses
  without an ad.

## In-app purchases (Google Play Billing)
`js/iap.js` uses `@capgo/native-purchases` 8.11.2 (Play Billing Library 9) in the Android app. Products
(`playstore/iap-products.md`): `remove_ads` $2.99, `starter_bundle` $4.99 (Remove Ads + 4x-next-upgrade cash, one time),
`auto_reload_forever` $3.99, and consumable `cash_small` / `cash_medium` / `cash_large` $0.99 / $4.99 / $9.99, worth
1x / 6x / 14x your next Classic upgrade (min $5,000 / $30,000 / $75,000). Prices come from Google (localized) with
label fallbacks. Purchases are granted once per token (saved in local storage), then consumed or acknowledged; unfinished
ones are recovered at launch. The **STORE** sheet opens from "$ STORE" on the title or "+$" in the Classic Upgrades
wallet and has **Restore Purchases**. Cancelled / pending / failed purchases show toasts.

On the **web** nothing is ever charged: the Store is hidden, and **Remove Ads** opens a no-charge test sheet
("Remove Ads — $2.99 (web test purchase, no charge)") that marks that browser ad-free. `tools/test_iap.py` drives a
mock store (`PH.iapMock(true)`) to test the Store UI with no Google and no money.

## Legal
`privacy.html` and `terms.html` are linked from the title screen footer (also in Credits). Owner: **Cache Brands LLC**, P.O. Box 425, Ullin, IL 62992, hello@cachebrands.com. Last updated Nov 20, 2026. A **© 2026 Cache Brands LLC** line appears on the title screen.

## Debug hooks
`window.PH` (state, targets, weapon, turrets, boss, `jumpRound(n)`, `forceClear()`, `forceDie()`, `setMoney(n)`, `grantAll()`, `makeCard(o)`) for headless tests.

## Android app (Play Store release)
The game ships as a Capacitor Android app that bundles the web files and runs offline (no Render URL). Package id `com.cachebrands.pixelhunt`, version `1.2.0` (versionCode 13), minSdk 24 / targetSdk 36, portrait, full-screen, adaptive Pixel Hunt icon. The hardware back button closes menus, pauses a run (BACK again resumes), and exits the app from the title screen. The service worker is not registered in the native shell so it cannot fight the bundled assets. Audio unlocks on the first tap, same as the PWA.

**Signed release (Play Store):** `STORE=1` marks the bundled `index.html` with `data-store="1"`: real AdMob ads (after UMP consent, testing off) and Google Play Billing. If the store build runs without the native plugins (e.g. `www/` previewed in a desktop browser), it shows no ads and no purchase buttons at all, never placeholders.

    export JAVA_HOME=/home/box/jdk21 ANDROID_HOME=/home/box/android-sdk
    npm install
    bash tools/build-release.sh   # -> dist/PixelHunt-1.2.0.aab + dist/PixelHunt-1.2.0.apk (signed, R8-minified, verified)

The upload key is read from `/home/box/secrets/pixelhunt-upload.properties` (or `PH_UPLOAD_PROPS=/path`). It lives outside the repo and must **never** be committed. Store listing assets, policy-form answers, and the publishing checklist are in [`playstore/`](playstore/README.md). Releases are on GitHub (`v1.2.0`); `dist/` is rebuildable, so release copies are kept in `/workspace/pixel-hunt-releases/<version>/` on the box.

`bash tools/build-apk.sh` builds a debug-signed test APK (`dist/PixelHunt-1.2.0-test.apk`): the store build with Google **test** ads (`STORE=1 ADS_TEST=1`). Play purchases fail on it because it is not installed from Play. Requires JDK 21 (Capacitor 8) and an Android SDK (platforms + build-tools). `www/`, `dist/`, `android/app/build/`, and `android/local.properties` are generated and not committed.

## iPhone app (App Store)
Capacitor 8 iOS project in [`ios/`](ios/), bundle ID `com.cachebrands.pixelhunt`, name Pixel Hunt, version `1.2.0` (build number set by CI = latest TestFlight build + 1), iPhone only, portrait, iOS 15+. **The iOS app has NO ads and NO in-app purchases** (it mirrors Android 1.1.2 monetization-wise):
- `capacitor.config.json` `ios.includePlugins = ["@capacitor/app"]`, so AdMob and native-purchases (StoreKit) are never compiled into the iOS project (`ios/App/CapApp-SPM/Package.swift` lists only `CapacitorApp`); no `GADApplicationIdentifier`, no ATT / `NSUserTrackingUsageDescription`.
- `IOS=1 tools/prepare-native.sh` marks the bundle `data-ios="1"` and scrubs the AdMob IDs from the bundled `ads.js`; `js/ads.js` and `js/iap.js` treat iOS like a store build with no SDK (ads off, rewarded bonuses free, `IAP.mode === 'off'`: no Store button, no REMOVE ADS). The "Get the app" link (Android APK page) is hidden on iOS. Android behavior is unchanged (`tools/test_ios.py` also checks that).
- `bash tools/ios-sync.sh` = prepare web bundle + `npx cap sync ios` + strip the Android-only AdMob block from the iOS config + `tools/check-ios.py` (plist, Xcode project, icons, no AdMob/StoreKit/ATT). `python3 tools/make-ios-assets.py` regenerates the app icon set and launch screen from `icons/icon-512.png`.
- Built in the cloud by Codemagic (`codemagic.yaml`, workflow `ios-release`; no Mac needed). Setup steps, App Store listing text, privacy answers and screenshots: [`appstore/`](appstore/README.md).
