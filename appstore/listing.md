# Pixel Hunt: App Store listing (iOS 1.2.0, build 1: no ads, no in-app purchases)

Drafted Dec 9, 2026. Paste these into App Store Connect > your app > **iOS App > 1.2.0 Prepare for Submission**. Nothing here has been submitted.

## App information

| Field | Value |
|---|---|
| Name (30 max) | **Pixel Hunt** (10) |
| Subtitle (30 max) | **Retro pixel arcade shooter** (26) |
| Bundle ID | `com.cachebrands.pixelhunt` |
| SKU (any unique string, not shown) | `pixelhunt-ios` |
| Primary language | English (U.S.) |
| Primary category | **Games** |
| Game subcategories | **Arcade** (first), **Action** (second) |
| Secondary category | none (optional: Games > Casual is not needed) |
| Price | Free (Tier 0), no in-app purchases to configure |
| Platforms / devices | **iPhone only** (`TARGETED_DEVICE_FAMILY = 1`), portrait. No iPad screenshots needed. |
| Support URL | https://cachebrands.com (Cache Brands LLC; contact hello@cachebrands.com is on the privacy policy). Alternative: https://pixel-hunt-o4vw.onrender.com/home.html |
| Marketing URL (optional) | https://pixel-hunt-o4vw.onrender.com/home.html |
| Privacy policy URL | https://pixel-hunt-o4vw.onrender.com/privacy.html (updated Dec 9, 2026 with an "iPhone app (iOS)" section) |
| Copyright | 2026 Cache Brands LLC |
| Seller / developer | Cache Brands LLC, P.O. Box 425, Ullin, IL 62992 |

## Promotional text (152/170, can be changed any time without a new build)

```
Shoot, reload by hand and don't let 3 get away! Five maps, 15 bosses, six weapons, turrets and endless Infinity mode. Free, no ads, no in-app purchases.
```

## Description (1777/4000)

```
Pixel Hunt is a fast, retro arcade shooter in crisp pixel art. Tap to shoot, reload by hand, and don't let three targets get away!

HUNT ACROSS FIVE MAPS
Start in the Meadow, then push through the Lake, Snowy Forest, Desert and the Night Hunt in one continuous campaign. Your score and cash carry over from map to map. Every new map introduces its animals one at a time, and each newcomer is announced in the round header so you always know what's coming.

15 BOSS FIGHTS
Every 10th round brings a boss: the Giant Eagle, Goose King, Yeti Owl, Frost Wolf, Thunderbird, Pharaoh Jackal, Sun Roc, Bat King, Blood Moon and more. Beat a map's round 30 boss to clear it and unlock its Infinity mode.

SIX WEAPONS, REAL UPGRADES
Shotgun, handgun, rifle, bow, machine gun and laser, each with its own feel. Spend the cash you earn on barrels, faster reloads, tighter chokes, sharper eyes and bigger bounties. Upgrades are permanent, so every run makes you stronger.

TURRETS AND GADGETS
Mount auto-turrets to cover your flanks. Throw flak, use bird calls and duck decoys, and trigger slow-motion FOCUS when the sky gets crowded.

INFINITY MODE
Cleared a map? Take it into Infinity: endless rounds, a separate economy and high score for every map, and harder waves the longer you last.

MORE TO DO
• Missions with cash rewards
• Daily login rewards
• Perfect-round streaks and checkpoints every 5 rounds
• Global Top 10, Top 50 and Top 100 leaderboards for Classic and for each Infinity map, shared by all players
• Hunter outfits and style unlocks
• Sound effects and a chiptune soundtrack (toggle anytime)

PLAY ANYWHERE
Works offline and is built for one-handed portrait play on iPhone. No account and no sign-in. Your progress is saved on your device.

Free to play with optional ads and optional one-time in-app purchases (including Remove Ads, Starter Bundle, Auto Reload Forever, and cash packs).

Made by Cache Brands LLC.
```

## Keywords (97/100, comma separated, no spaces; words already in the name/subtitle are left out on purpose)

```
hunting,8-bit,bird,boss,offline,turret,classic,duck,casual,shoot,sniper,animals,16-bit,bow,reload
```

## What's New in this version (1.3.0)

```
• Global Top 10, Top 50, and Top 100 leaderboards for Classic and every Infinity map — compete with players worldwide!
• Your leaderboard name is saved automatically after the first time (with a Change Name button anytime).
• Added optional ads and optional in-app purchases (Remove Ads, Starter Bundle, Auto Reload Forever, and cash packs) with Restore Purchases.
```

## App Review information

- Sign-in required: **No** (no accounts). Demo account: not needed.
- Contact: John Dowdy / Cache Brands LLC, hello@cachebrands.com (add the phone number in App Store Connect).
- Notes for the reviewer:

```
Pixel Hunt is a free pixel-art arcade shooter. No account required. Tap targets to shoot, tap RELOAD to reload. Version 1.3.0 adds a shared global Top 10/50/100 leaderboard (Classic and every Infinity map), Google AdMob ads (with App Tracking Transparency prompt), and optional StoreKit 2 in-app purchases (Remove Ads, Starter Bundle, Auto Reload Forever, and three cash packs) plus Restore Purchases in the in-game Store. The shooting targets are cartoon pixel-art animals and fantasy bosses with no blood.
```

## Age rating questionnaire (new 2025 Apple questionnaire; answer conservatively)

| Question | Answer |
|---|---|
| In-app controls: parental controls, age assurance | None / No |
| Unrestricted web access | **No** (only a few fixed links open in the external browser) |
| User-generated content / chat / messaging | **No** |
| Advertising | **No** (this iOS build has no ads) |
| Gambling (real or simulated), loot boxes, contests | **No / None** |
| Medical or wellness content | None |
| Alcohol, tobacco, drug use or references | None |
| Profanity or crude humor | None |
| Horror / fear themes | None (the Night Hunt map is dark-themed, not horror) |
| Sexual content or nudity (any level) | None |
| Cartoon or fantasy violence | **Frequent**: the core loop is shooting cartoon pixel-art animals and fantasy bosses (no blood, no gore) |
| Realistic violence | **None** |
| Prolonged graphic or sadistic realistic violence | **None** |
| Guns or other weapons | **Frequent / cartoon**: stylized pixel guns, a bow and a sci-fi laser, no realism |

Expected result: roughly **9+ to 13+** depending on how Apple weighs the "frequent cartoon violence" answer (Android's IARC estimate was E10+/PEGI 7). Apple computes the rating from the answers; do not understate violence to get a lower number (the shooting is the whole game and a mismatch causes rejection). Do not set a higher "age rating override" unless you want one.

## App Privacy ("nutrition label") answers

Verified in code on Dec 9, 2026:

- Since the global leaderboard update (Dec 25, 2026), the game contacts the Supabase leaderboard (`tiyvnmbqjoxpuvxekyya.supabase.co`) to read the global Top 10/50/100 and to submit a score that qualifies for the global Top 100. The submitted entry is the display name (up to 12 chars), score, round, weapon, map, Infinity flag and timestamp. No account, email, device identifier or tracking. The iOS 1.2.0 build released Dec 11, 2026 predates this and made no network requests.
- No analytics, crash reporter, ad SDK (AdMob is not compiled in), StoreKit/IAP, account system, or server of ours.
- Saves, scores, settings and the saved leaderboard name (12 chars) live in the WebView local storage on the device; qualifying leaderboard entries are also stored publicly on the global leaderboard.
- No `NSUserTrackingUsageDescription` and no ATT prompt; no IDFA; no tracking domains.

| App Store Connect question | Answer |
|---|---|
| Do you or your third-party partners collect data from this app? | **Needs review before the next iOS submission:** the global leaderboard now sends a user-chosen display name and score details (likely "User Content" / gameplay content, not linked to identity, not used for tracking). The earlier "Data Not Collected" answer applied to iOS 1.2.0. |
| Tracking | **No** |
| Third-party SDKs that collect data | None |

(If an online leaderboard, analytics or ads are ever added, this must be updated first. The Android 1.2.0 answers in `playstore/data-safety.md` are different because Android includes AdMob and Play Billing.)

## Export compliance

`ITSAppUsesNonExemptEncryption = NO` is set in Info.plist, so App Store Connect will not ask on each build. The app uses only the system's standard HTTPS/TLS (no custom or proprietary encryption), which is exempt.

## Other App Store Connect questions

- Content rights: **Does not contain, show or access third-party content.**
- Made for kids: **No** (general audience).
- Advertising Identifier (IDFA): **Yes** (used by Google AdMob with App Tracking Transparency prompt; SKAdNetworkItems included in Info.plist).
- App availability: all territories is fine; the app is iPhone-only. Optionally untick "Make this app available on Apple silicon Macs / Apple Vision" if you do not want it offered there (it is a touch game).
- Game Center / iCloud / Sign in with Apple / push: not used. No special entitlements.

## Screenshots (required: 6.9" iPhone; Apple scales them down for the smaller iPhones)

All **1320 x 2868** (iPhone 6.9"), RGB PNG, captured from the iOS build of the real game with headless Chromium
(`python3 tools/make_store_shots.py URL OUTDIR 440 956 3 iphone`, serving `www/` after `bash tools/ios-sync.sh`).
They show a late-game save (maxed upgrades, all maps cleared), as the Play screenshots do.

| # | File | Shows |
|---|---|---|
| 1 | `appstore/screenshots/iphone-6.9in/01-iphone-6.9in-title.png` | Title screen |
| 2 | `appstore/screenshots/iphone-6.9in/02-iphone-6.9in-meadow-action.png` | Meadow gameplay |
| 3 | `appstore/screenshots/iphone-6.9in/03-iphone-6.9in-boss.png` | Yeti Owl boss, Snowy Forest |
| 4 | `appstore/screenshots/iphone-6.9in/04-iphone-6.9in-desert.png` | Desert gameplay |
| 5 | `appstore/screenshots/iphone-6.9in/05-iphone-6.9in-night.png` | Night Hunt |
| 6 | `appstore/screenshots/iphone-6.9in/06-iphone-6.9in-upgrades.png` | Upgrades shop |

No iPad screenshots (iPhone-only app). App icon: `ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` (1024x1024, opaque; also in the build).
