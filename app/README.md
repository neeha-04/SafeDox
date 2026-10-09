# SafeDox Flutter app

Same account, keys and encryption as the web app (verified by `test/crypto_test.dart` against vectors produced
with the web client's exact scheme).

## Features
Create account / log in (key restored from your password) · inbox with search, live countdowns, "view once" or
"download to app" · send documents (PDF/Word) with view limit, expiry and optional offline download · sent list with
revoke and erase · offline downloads · PDF viewer, Word (.docx) text viewer, name watermark · screenshots and
screen recording blocked on Android · change password · log out.

## Look & feel
Dark theme shared with the web app, IBM Plex Sans / Source Serif 4 fonts bundled in `assets/fonts` (SIL OFL), responsive layout
(bottom bar on phones, side rail on tablets/foldables), skeleton loading, status chips, view-counter dots, password-strength meter.

## Build it yourself (optional — the GitHub workflow does this for you)
```bash
cd app
flutter create --org com.safedox --project-name safedox_app --platforms=android .
bash tool/setup_android.sh          # internet permission, app name, icon, screenshot blocking, removes the stock widget test
flutter pub get
flutter test
flutter run --dart-define=SERVER=https://YOUR-APP.onrender.com
flutter build apk --release --dart-define=SERVER=https://YOUR-APP.onrender.com
# -> build/app/outputs/flutter-apk/app-release.apk
```
Written for Flutter 3.27.4 (pinned in the workflow). Every Dart file is syntax-checked before release, but it has not been through a real Flutter compile yet — the first GitHub run is the first compile, see DEPLOY.md. The server address is baked in at build time; users can still change it under
"Server settings" on the sign-in screen.
