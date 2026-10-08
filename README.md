# SafeDox mobile (Flutter)

Compatible with the SafeDox web app and backend: same keys, same encryption, same account.

## Run it
1. Install Flutter (https://docs.flutter.dev/get-started/install).
2. In this folder generate the Android/iOS projects once:
   `flutter create --org com.safedox --project-name safedox_app .`
3. Android only: open `android/app/src/main/AndroidManifest.xml` and add, above `<application`:
   `<uses-permission android:name="android.permission.INTERNET"/>`
4. `flutter pub get`
5. Run on a phone/emulator: `flutter run --dart-define=SERVER=https://YOUR-APP.onrender.com`
6. Build an installable file: `flutter build apk --release --dart-define=SERVER=https://YOUR-APP.onrender.com`
   (find it in `build/app/outputs/flutter-apk/app-release.apk`)

## What works
Log in (key restored from your password), inbox with view counts and live countdowns, open once or
download to the app, offline Downloads tab with delete, PDF viewer with watermark.

## Not built yet
Registering and sending from the phone, Word (.docx) viewing, screenshot blocking (Android FLAG_SECURE).
