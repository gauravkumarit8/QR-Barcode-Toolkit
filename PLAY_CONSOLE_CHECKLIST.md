# Play Console submission — exact answers

Fill these in order. Everything here matches what the app actually does and
what docs/privacy-policy.html discloses — don't improvise different answers
in the console, since a mismatch between your Data Safety form and your
privacy policy is a common rejection reason.

## 1. App access
"All functionality is available without special access" → **Yes**.
No login, no account, nothing gated. Select this and skip the rest of that section.

## 2. Ads
"Does your app contain ads?" -> **Yes**.
The free version shows Google AdMob **banner ads, native ads inside the history
list, and optional rewarded video ads** (watched to use a Pro export once).
Pro users get no ads and the ad SDK is not started for them.
Advertising ID declaration: **Yes**, the app uses the advertising ID for
**Advertising or marketing** (the AdMob SDK adds it).

## 3. Content rating questionnaire
Category: **Utility, Productivity, Communication, or Other** (pick "Utility" or
"Tools" if offered — matches the app's actual function).
Answer every content question (violence, sexual content, gambling, etc.) **No**
— this app has none of that. Expect a rating of "Everyone" / "3+" / "PEGI 3"
depending on region.

## 4. Target audience and content
- Target age group: **select the broad adult/general range, NOT "13 and
  under" or a children-specific range** — this app is not designed for
  or directed at children.
- "Is your app designed to be appealing to children?" → **No**.
- This matters for ads too: it determines whether you must treat ad
  requests as child-directed (you should answer this honestly based on
  who the app is actually for, not who might use it).

## 5. Data Safety form
Answer from what the app does today. These answers follow Google's own list
of what the Google Mobile Ads SDK collects automatically (IP address, user
product interactions, diagnostic information, and device identifiers such as
the advertising ID) and the app's optional online link check. Re-read Google's
AdMob "Play data disclosure" page whenever you update the ads plugin, and
check each answer in the console yourself: you are the one responsible for it.

**Data collected and shared** (all with Google, through the ads SDK; collection
is required for the free version; purposes: Advertising or marketing,
Analytics, Fraud prevention/security/compliance):

| Play category / type | Collected | Shared | Why |
|---|---|---|---|
| Location > Approximate location | Yes | Yes | IP address, which can give a rough location |
| App activity > App interactions | Yes | Yes | Ad taps, video views, app launches |
| App info and performance > Diagnostics | Yes | Yes | SDK performance data |
| Device or other IDs | Yes | Yes | Advertising ID, app set ID |

**Optional feature, declare it too:**

| Play category / type | Collected | Shared | Notes |
|---|---|---|---|
| App activity > Web browsing history | Yes | Yes (Google Web Risk) | Only if the user turns on "Check links online" (off by default). Purpose: Security (fraud prevention) and App functionality. Mark collection as **optional**. Sends only scheme, host and path of a scanned link, not the query or #fragment |

**Not collected (answer No):** personal info, financial info (Play Billing handles
payment), health and fitness, messages, photos and videos (camera frames and
chosen photos are decoded on the device and never stored or sent), audio,
files and docs, calendar, contacts (a scanned contact or event is handed to
the Contacts or Calendar app, not collected), precise location.

**Security practices:** data is encrypted in transit: **Yes**. Users can
request deletion: there is no account and no server-side copy of the user's
data, so say that uninstalling removes everything on the device (and point to
the privacy policy for Google-held ad data).

**Consistency check before you submit:** the Data safety answers, the privacy
policy at the URL in section 8, and the in-app text must all say the same
thing. Do not describe the app as collecting "no data".

## 6. Store listing copy
Ready-made listings for all 8 languages are in `store_listing/LISTINGS.md`
(title, short and full description; lengths already checked against Play's
limits). Have a native speaker read the Arabic, Hindi and Portuguese first.

**Category:** Tools. **Contact email / website:** your real support email.

## 7. Graphics
- **App icon**: `store_assets/play_store_icon_512.png` (512×512, generated — ready to upload)
- **Screenshots**: `store_assets/screenshot_1_scan.png`, `screenshot_2_generate.png`,
  `screenshot_3_history.png` (1080×1920, generated mockups — good enough to
  unblock closed testing; swap in real device screenshots before any public/
  production release, since these are stylized approximations, not actual
  captures)
- **Feature graphic** (1024×500, required for the full store listing, not
  strictly for closed testing): not yet made — ask if you want one.

## 8. Privacy policy URL
The app's Settings screen opens **https://grvthakur.bid/qr-barcode-toolkit/privacy-policy.html**
(the constant `_privacyPolicyUrl` in `lib/screens/settings_screen.dart`). Play needs the
policy URL in the console to be the **same page**, so enter exactly that address, open it
on a phone, and confirm it shows the policy dated December 17, 2026.

Older notes in this repo name two other addresses
(`gauravkumarit8.github.io/qr-barcode-toolkit/...` and, in `docs/HOSTING.md`,
`gauravkumarit8.github.io/QR-Barcode-Toolkit/...`). Decide which one is the real, live copy.
**Whichever site serves the policy, copy `docs/privacy-policy.html` (and `docs/index.html`) there
after every change**, or the live text stays out of date. If the live site is a different repo
from this one, pushing this repo alone does not update it.

## 9. Closed testing track setup
- Create an email list or Google Group of testers (even just your own
  alternate email works to start)
- Upload the signed .aab (not .apk) built after release signing is wired up
- Play review for closed testing is typically much faster than production
  review, but still budget a day or two for the first submission
