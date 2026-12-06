# Pixel Hunt: Google Play release kit (v1.2.0, versionCode 13)

Everything that can be done without the developer's Google accounts is done: a signed release AAB/APK, store listing
text and graphics, privacy policy, and Data safety / IARC / audience answers. The checklist below is what **John** must do.

## What's built

| Item | Where |
|---|---|
| Signed **AAB** (upload this to Play) | GitHub release **v1.2.0** → `PixelHunt-1.2.0.aab` (box copy: `/workspace/pixel-hunt-releases/1.2.0/`) |
| Signed **APK** (sideload) | GitHub release v1.2.0 → `PixelHunt-1.2.0.apk` (release-signed, real ads) |
| Debug **test APK** | GitHub release v1.2.0 → `PixelHunt-1.2.0-test.apk` (debug-signed, Google **test** ads; Play purchases fail on it) |
| Version | `versionName 1.2.0`, `versionCode 13` (1.1.2 / 11 was the first upload, no ads; 12 was the 1.2.0 build with the old AdMob account, never uploaded) |
| SDK levels | `minSdk 24`, `targetSdk 36`, `compileSdk 36` (meets Play's API 36 target requirement for new apps/updates since Aug 31 2026) |
| Hardening | `debuggable=false`, WebView remote debugging off, no cleartext / mixed content, R8 minify + resource shrinking |
| Permissions | `INTERNET`, `ACCESS_NETWORK_STATE`, `com.android.vending.BILLING`, `com.google.android.gms.permission.AD_ID`, AdMob's `ACCESS_ADSERVICES_*` (all normal, non-dangerous) |
| App | Name "Pixel Hunt", adaptive + round icons, splash, portrait-locked, edge-to-edge |
| Ads / billing in this build | **On.** Google AdMob (app `ca-app-pub-8973868878563106~9562337152`; interstitial at game over, rewarded for continue / 2X / daily 2X / Auto Reload 15 min) after Google UMP consent, test mode off. Google Play Billing for 6 in-app products (`iap-products.md`). Remove Ads / Starter Bundle stop interstitials and make rewarded bonuses free. |
| Privacy policy | https://pixel-hunt-o4vw.onrender.com/privacy.html |
| Listing / graphics | `listing.md`, `icon-512.png`, `feature-graphic-1024x500.png`, `screenshots/{phone,tablet-7in,tablet-10in}/` |
| Policy forms | `data-safety.md`, `content-rating-iarc.md`, `target-audience.md` |
| In-app products | `iap-products.md` (IDs, prices, titles, descriptions) |

### Upload key (Play App Signing "upload key")

- Keystore: `/home/box/secrets/pixelhunt-upload.jks` on the Grok Bot box (PKCS12, alias `pixelhunt-upload`, RSA 4096, valid to 2054).
  Passwords are in `/home/box/secrets/pixelhunt-upload-password.txt` and `pixelhunt-upload.properties` (chmod 600). **Not in git.**
- Certificate: `CN=Cache Brands LLC, O=Cache Brands LLC, C=US`
- SHA-256: `d9:b9:8d:2b:64:66:41:9a:46:fc:e8:e0:d9:af:8e:ee:bd:2d:f3:d3:3d:15:b9:4e:e8:7e:69:8d:2b:33:38:79`
- SHA-1: `5a:2b:c3:17:e0:5e:34:d2:2f:cd:23:bf:85:3a:ba:62:8f:38:1b:ed`
- With Play App Signing (default for new apps), Google holds the real app-signing key. If this upload key is ever lost,
  Play support can reset it, but **back it up anyway** (see checklist).

### Rebuild

```bash
export JAVA_HOME=/home/box/jdk21 ANDROID_HOME=/home/box/android-sdk
bash tools/build-release.sh          # STORE=1 web build → cap sync → signed AAB + APK in dist/, then apksigner verify
```
Bump `versionCode` (+1 every upload) and `versionName` in `android/app/build.gradle` and `package.json` first.

## John's checklist (in order)

1. **Create a Google Play Console developer account**: https://play.google.com/console/signup, **$25 one-time** fee.
   - *Personal* account: government photo ID verification plus a verified phone number.
   - *Organization* account (publishing as **Cache Brands LLC**): needs a **D-U-N-S number** (free from Dun & Bradstreet, can take days), the org's website and phone, and verification. Organization accounts skip the 12-tester rule below.
2. **Verify identity / contact details** when prompted. The developer name and address may be shown publicly.
3. **Create the app** in Play Console: name *Pixel Hunt*, Game, Free, default language English (US). Accept the declarations.
4. **App content** section: fill it from `target-audience.md`, `data-safety.md`, `content-rating-iarc.md`, plus the privacy policy URL. Ads: **Yes** (1.2.0). Advertising ID: **Yes**. App access: no login needed.
5. **Store listing**: paste the texts from `listing.md` and upload `icon-512.png`, `feature-graphic-1024x500.png`, 4–8 phone screenshots, and the 7" and 10" tablet screenshots. Set category **Arcade**, contact email hello@cachebrands.com, and website.
6. **Play App Signing**: keep the default (Google-managed key). The first AAB upload registers the upload key above.
7. **Upload the AAB** to a testing track: `PixelHunt-1.1.2.aab` was the first upload; **`PixelHunt-1.2.0.aab`** (v1.2.0 release) adds ads + purchases. After it is uploaded, create the in-app products from `iap-products.md`.
8. **New *personal* accounts (created after Nov 13 2023): run a closed test with at least 12 testers opted in for 14 continuous days** before you can apply for Production access. Tips: collect 12+ Gmail addresses (friends/family) into an email list, share the opt-in link, and ask them to keep it installed and open it a few times. Then answer the "apply for production" questionnaire.
9. **Countries / pricing**: Free, choose countries (all or US first). Then **send for review → roll out to Production**.
10. **Back up the upload keystore and passwords** off the box (password manager plus an offline copy).

### For 1.2.0 (ads + purchases) in Play Console and AdMob

- **Upload `PixelHunt-1.2.0.aab`** (versionCode 13) to Internal testing *after* 1.1.2's review is settled. It declares
  `com.android.vending.BILLING`, which unlocks **Monetize → Products → In-app products**. Create the 6 products in
  `iap-products.md` with the exact IDs (needs a payments/merchant profile), then activate them.
- **App content:** Ads → **Yes**; Advertising ID → **Yes** (Advertising, Analytics, Fraud prevention);
  **Data safety** → update from `data-safety.md`; **Content rating** → re-answer with Digital purchases **Yes** (`content-rating-iarc.md`).
- **Store listing:** "Contains ads" and "In-app purchases ($0.99–$9.99 per item)" labels; new full description in `listing.md`.
- **AdMob:** link the app to the Play listing once published; set up **Privacy & messaging → GDPR (European regulations)
  and US state regulations** consent messages (the app shows Google UMP before ads); verify payments.
- **app-ads.txt:** the repo now serves `https://pixel-hunt-o4vw.onrender.com/app-ads.txt`
  (`google.com, pub-8973868878563106, DIRECT, f08c47fec0942fa0`). AdMob reads it from the **Website** field of the Play
  listing's domain. If the listing website is changed to cachebrands.com, put the same line at `https://cachebrands.com/app-ads.txt`.
- Test purchases with **License testers** on an Internal testing install (not the debug test APK).

### Later

- **Online leaderboard:** currently a disabled stub (local Top 10 only). It would need a backend and a privacy/Data safety update.

## Notes

- Each new upload needs a higher `versionCode`. Never re-sign with a different upload key without a Play upload-key reset.
- The `screenshots/` sets come from the store build in a desktop browser (no ad SDK there, so no ad UI) with an automated player. Regenerate with `tools/make_store_shots.py`.
