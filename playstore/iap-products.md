# Pixel Hunt in-app products (Google Play Billing), v1.2.0

Create these in **Play Console → Monetize with Play → Products → In-app products** (one-time products).
**The IDs must match exactly**: the app requests them from Google by these IDs (`js/iap.js`).
The app reads the **localized price from Google** and falls back to the USD labels below only if Google cannot be reached.

Play Console lets you create in-app products only after an app bundle that **declares the BILLING permission**
has been uploaded to a track. The 1.2.0 AAB does (`com.android.vending.BILLING`). Upload it to Internal testing first,
then create the products, then activate them. A merchant/payments profile is required.

| Product ID | Type in app | Price (USD default) | Title (≤55) | Description (≤200) |
|---|---|---|---|---|
| `remove_ads` | Non-consumable (acknowledged, never consumed) | **$2.99** | Remove Ads | No more ads between runs, and every ad bonus (continue, 2X earnings, daily 2X, Auto Reload 15 min) is free. One-time purchase. |
| `starter_bundle` | Non-consumable, one per account | **$4.99** | Starter Bundle | Remove Ads plus a cash pouch worth 4x your next upgrade (at least $20,000), in your Classic wallet. One-time offer; the amount grows with your progress. |
| `auto_reload_forever` | Non-consumable | **$3.99** | Auto Reload Forever | Your gun reloads itself in every mode, forever (Auto Reload, 0.20 s after empty). Auto Reload is not sold for coins; this or the 15-min ad boost are the only ways to get it. One-time purchase. |
| `cash_small` | Consumable (consumed after granting) | **$0.99** | Cash Pouch | In-game cash for your Classic wallet worth about one upgrade (1x your next upgrade, at least $5,000). The amount grows with your progress. |
| `cash_medium` | Consumable | **$4.99** | Cash Sack | In-game cash for your Classic wallet: 6x your next upgrade (at least $30,000), about 20% more per dollar. The amount grows with your progress. |
| `cash_large` | Consumable | **$9.99** | Cash Vault | In-game cash for your Classic wallet: 14x your next upgrade (at least $75,000), about 40% more per dollar. The amount grows with your progress. |

In Play Console every one-time product is created the same way; "consumable" vs "non-consumable" is decided by the
app (`isConsumable` in `purchaseProduct`). Do **not** enable multi-quantity purchases.

## How the app handles them (for review / support)

- **Cash amounts** are N x the price of the cheapest Classic upgrade you can buy next (`ECON` curve; each upgrade is
  ~6 runs of earnings), never below the floor. The exact amount is shown on the button before you buy and lands
  in the **Classic** wallet (the +$ button is hidden in Infinity's separate wallets). Full campaign = 329 upgrades /
  ~196 h, so even the Vault is a few percent of total progression.
- **Grant first, then finish:** consumables are consumed with Google only after the cash is granted; non-consumables
  are acknowledged after granting (auto-finish is off). Unfinished purchases are recovered at launch and on Google's
  purchase-update events (e.g. a pending purchase that completes later).
- **Idempotent:** each purchase token is granted once (stored with the save in local storage).
- **Restore Purchases** (Store sheet) re-grants the non-consumables Google reports for the account.
- **Starter Bundle** is hidden once owned, or once Remove Ads is owned.
- **Ad-free** (Remove Ads or Starter Bundle) skips interstitials; rewarded bonuses are granted without an ad.
- **Web version:** never charges. The Store is hidden; Remove Ads there is a no-charge test sheet.

## Testing

- Add license testers (Play Console → Settings → License testing) and install from the Internal testing track.
- The debug-signed test APK (`PixelHunt-1.2.0-test.apk`) is signed with a different key than Play expects, so real
  purchases fail ("item unavailable") on it; prices fall back to the labels above. It shows Google **test ads**.
- Headless UI test with a mock store (no Google, no money): `python3 tools/test_iap.py http://127.0.0.1:8799/ local`.
