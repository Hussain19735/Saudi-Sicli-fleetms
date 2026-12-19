# Saudi Sicli Fleet — Android / iOS store builds

Capacitor wrapper (`com.saudisicli.fleet`, «سيكلي السعودية») around the production
web app at https://saudi-sicli-fleet-preview.onrender.com. Design and data are the
same as the web/PWA version; `www/` is only an offline fallback shell.

## Build
Prerequisites: Node 20+, Android Studio (Android), macOS + Xcode (iOS).

```bash
cd mobile
npm install
npx cap add android
npx cap add ios        # macOS only
npm run assets         # decode icon/splash and generate all sizes
npm run sync
npm run android        # opens Android Studio
npm run ios            # opens Xcode (macOS only)
```

Native `android/` and `ios/` folders are generated locally and git-ignored;
regenerate them with the commands above. Icons/splash live in `resources/`
as base64 text (`icon-1024.png.b64`, `splash-2732.png.b64`) and are decoded
by `scripts/decode-assets.mjs`.

## Signing & store blockers (owner action, fees apply)
- Google Play: Play Console developer account (one-time registration fee),
  create app `com.saudisicli.fleet`, generate an upload keystore
  (`keytool -genkeypair`), keep it and `key.properties` out of git,
  build a signed AAB in Android Studio, complete Data safety form,
  content rating, and provide a demo account for review.
- Apple App Store: Apple Developer Program membership (annual fee),
  App ID `com.saudisicli.fleet`, distribution certificate + provisioning
  profile (Xcode automatic signing), archive in Xcode, upload via
  Transporter/Xcode, complete App Privacy questionnaire, and provide a
  demo account in App Review notes. iOS builds require a Mac.
- Both stores: privacy policy URL
  https://saudi-sicli-fleet-preview.onrender.com/privacy,
  listing text in `store/`, screenshots per `store/screenshots-checklist.md`.
- Note: Apple guideline 4.2 — a pure web wrapper can be rejected as
  "minimum functionality"; the native splash/status-bar and store assets
  help, but be ready to highlight native-feeling workflows or add a native
  feature (e.g. push notifications) if review pushes back.

No store account was created, no fee paid, and nothing uploaded as part of
preparing this folder.
