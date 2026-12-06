# Google Play Data safety form: answers for Pixel Hunt 1.2.0 (versionCode 13)

Basis (audited in code, Dec 5 2026): the Android store build (`STORE=1`, `data-store="1"`) now includes the
**Google Mobile Ads SDK** (`@capacitor-community/admob` 8.5.1, Google UMP consent) and **Google Play Billing**
(`@capgo/native-purchases` 8.11.2, Play Billing Library 9.1). There is still **no analytics SDK, no crash reporter
of our own, no account system, and no server of ours**. The online leaderboard is a disabled stub. Progress,
settings, Top 10 names, and purchase records are stored only in the WebView's local storage on the device.
Merged permissions: `INTERNET`, `ACCESS_NETWORK_STATE`, `com.android.vending.BILLING`,
`com.google.android.gms.permission.AD_ID` (+ AdMob's `ACCESS_ADSERVICES_*` attribution permissions).

The data below is collected by **Google SDKs inside the app** (Google Mobile Ads, Play Billing), which Play counts as
collection by the app. Cache Brands receives none of it directly (AdMob reports are aggregated).

## Overview answers

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (Google SDKs use HTTPS/TLS) |
| Do you provide a way for users to request that their data is deleted? | **Yes / see policy**: on-device data is deleted by clearing app storage or uninstalling. Ad data held by Google is managed via advertising-ID reset/delete and My Ad Center; this is linked in privacy.html. Purchases stay on the Google account (Google Play's own deletion process). |
| Committed to Play Families Policy | No (not designed for children; see target-audience.md) |
| Independent security review | No |

## Data types

| Category → type | Collected | Shared | Ephemeral? | Required or optional | Purposes |
|---|---|---|---|---|---|
| **Device or other IDs** (advertising ID, app-set ID) | Yes | **Yes** (Google AdMob) | No | Required for ads (user can reset/delete the ad ID; consent-gated personalization) | Advertising or marketing, Analytics, Fraud prevention, security, and compliance |
| **App activity → App interactions** (ad views, taps, rewarded completion) | Yes | **Yes** (Google AdMob) | No | Required | Advertising or marketing, Analytics, Fraud prevention |
| **App info and performance → Diagnostics** (ad SDK performance) | Yes | **Yes** (Google AdMob) | No | Required | Analytics, Fraud prevention, App functionality |
| **App info and performance → Crash logs** (Google Mobile Ads SDK crash info) | Yes | Yes (Google) | No | Required | Analytics, App functionality |
| **Location → Approximate location** (derived from IP by AdMob) | Yes | **Yes** (Google AdMob) | No | Required | Advertising or marketing, Fraud prevention |
| **Financial info → Purchase history** (Play Billing order ID / token / product) | Yes | No | No | Optional (only if you buy) | App functionality |

Not collected: name, email, contacts, precise location, photos, messages, health, payment card data (Google Play
processes payments; the app never sees card details), web history, installed apps.

Sharing note: data sent to Google as a **service provider/processor** for ads and billing. If you declare AdMob as a
processor, Play allows "not shared"; the conservative answer above marks the AdMob data types as **shared**, which
matches Google's own AdMob Data safety guidance for the advertising ID.

## Result on the store page (expected)

"This app may share these data types with third parties: Device or other IDs, App activity, App info and performance,
Location" · "This app may collect: Financial info (purchase history), ..." · "Data is encrypted in transit" ·
"You can request that data be deleted".

Keep these answers in sync with privacy.html and the AdMob/Play Billing SDK versions in package.json.
