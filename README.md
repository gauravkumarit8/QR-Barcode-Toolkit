# QR & Barcode Toolkit

An offline-first QR and barcode scanner and generator for Android, built with Flutter.
Scanning, generating and history work on the device: no account, no server of ours.

- Package: `qr_barcode_toolkit` · Android id: `com.grv.qr_barcode_toolkit`
- Languages (9): English, Spanish, Portuguese, French, German, Indonesian, Hindi, Arabic, Japanese
- Model: free with ads (Google AdMob: banner, native, rewarded) plus a one-time Pro purchase, no subscription

## What it does

**Scan**
- QR codes and EAN, UPC, Code 128/39/93, Codabar, ITF, Data Matrix, PDF417 and Aztec
- From the camera, the gallery, or images shared from other apps; tap to focus, zoom slider and pinch, flashlight, light-on-dark mode, batch scanning with quantities
- Link check before opening: full address shown, look-alike brand and shortened-link warnings, other scan warnings (open or WEP Wi-Fi, crypto, pre-written SMS, ...)
- Payment checks for UPI, Pix and SEPA, with a "check the sticker" reminder
- Wi-Fi one-tap connect (Android 11+), product lookups (compare prices, regional Amazon, book details, food facts)
- Optional online link check with Google Web Risk (off by default, see below)

**Generate**
- Text, link, Wi-Fi, contact, event, phone, email, SMS, WhatsApp, location, UPI, Pix, SEPA
- Barcodes including Data Matrix, PDF417 and Aztec; styled QR codes with a "SCAN ME" frame; PNG, SVG, PDF
- Printable sheets (with numbered series) and a Wi-Fi sign

**History** on the device: search, favorites, notes, labels, CSV export, text backup and restore.
**Quick access:** home-screen widget, app-icon shortcut, Quick Settings tile.

## Build and test

Flutter is not required on a developer PC: GitHub Actions (`.github/workflows/build.yaml`) analyzes the code,
runs `flutter test`, and builds a debug APK on every push. A release job builds the signed bundle.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

## Configuration

| What | Where |
|---|---|
| AdMob app id and ad units | `android/app/src/main/AndroidManifest.xml`, `lib/services/ad_service.dart` (debug builds always use Google test ads) |
| Release signing | see `RELEASE_SIGNING.md` (keystore secrets in GitHub Actions) |
| Online link check | optional build key: `--dart-define=WEB_RISK_API_KEY=...` (and `ANDROID_CERT_SHA1` for a key restricted to the app). Without the key the setting is hidden. The release workflow reads both from GitHub secrets. |

The online link check uses **Google Web Risk**, not the Safe Browsing API (which Google limits to non-commercial
use). Restrict the key to the Web Risk API and cap the quota; assume any key in an APK can be extracted.

## Code map

| Folder | Contents |
|---|---|
| `lib/screens/` | Scan, Generate, History, Settings, printable sheet, onboarding |
| `lib/services/` | History storage, ads, Pro purchase, online link check, native bridge, backup sharing |
| `lib/utils/` | Link and scan safety rules, payload builders (Wi-Fi, UPI, Pix, SEPA, event, ...), CSV, PDF and SVG export |
| `lib/l10n/` | `strings_<lang>.dart`, one file per language |
| `android/` | Kotlin: Wi-Fi connect, shared images, Quick Settings tile, home-screen widget, launcher shortcut |
| `test/` | Unit tests for the rules above |
| `docs/` | Privacy policy page |
| `store_listing/`, `store_assets/` | Play Store texts (9 languages) and graphics |

## Translations

Use `AppStrings.of(context).t('key', {args})`. Every key must exist in all 7 files with the same `{placeholders}`
and no key may appear twice (`test/translations_test.dart` checks this). Keep `const` away from translated text.
Arabic, Hindi and Portuguese texts should be read by a native speaker before a store release.

## More documents

- `PLAY_CONSOLE_CHECKLIST.md` and `PLAY_CONSOLE_SETUP.md`: Play Console answers and steps
- `PROGRESS.md`: project history
- `docs/privacy-policy.html`: the privacy policy (the live copy is hosted separately; keep both in sync)

## Limits worth knowing

- Link safety checks are on-device rules and, if turned on, a Google Web Risk lookup. They help spot common tricks;
  they cannot guarantee that a link is safe.
- A sticker pasted over a real code cannot be detected from the code alone.
- PDF captions are Latin text only.
