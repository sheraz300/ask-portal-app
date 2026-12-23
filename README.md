# ASK Portal — Android app

The staff portal of **ASK International Consultancy** as an Android app. It opens the live portal (https://askic-portal.web.app), so it has exactly the same features as the website: clients, cases, case flow, Umrah, finance, payments, expenses, documents, tasks, leads, reports, team and settings. Every portal update reaches the app automatically.

## Download

Get the latest APK from **[Releases](../../releases/latest)**:

- `ASK-Portal-v1.0.0.apk` — works on every Android phone (recommended)
- `ASK-Portal-v1.0.0-arm64.apk` — smaller, for modern phones
- `ASK-Portal-v1.0.0-armv7.apk` — smaller, for older phones

Install: open the APK on the phone, allow "Install unknown apps" for your browser or file manager when Android asks, then tap Install. Sign in with your portal email and password.

## What the app adds on top of the website

- Upload files from the phone (PDF, Excel, CSV, images, Word) through the native file picker
- Downloads and CSV/backup exports open or save through Android's Open / Share sheet
- PDFs open in the phone's PDF viewer
- Receipts, statements and Umrah vouchers print or save as PDF through Android printing
- WhatsApp, call, email and social links open in their own apps
- Back button moves through portal pages; asks before exiting
- Offline screen with retry, branded splash and app icon

The client tracking portal is a separate website and is not part of this app.

## Build

Flutter 3.50.0 (pinned in `.fvmrc`), Android SDK 36, JDK 21.

```sh
flutter pub get
flutter analyze
flutter build apk --release
```

Release signing reads `android/key.properties` (not committed). Without it the build is signed with the debug key. Keep the release keystore safe: updates must be signed with the same key.

To test against a local portal and Firebase emulators:

```sh
adb reverse tcp:5179 tcp:5179 && adb reverse tcp:9099 tcp:9099 && adb reverse tcp:8080 tcp:8080
flutter build apk --release --split-per-abi --dart-define=PORTAL_URL=http://localhost:5179/
```

iOS: the `ios/` project is included; building for iPhone needs a Mac with Xcode and an Apple Developer account.
