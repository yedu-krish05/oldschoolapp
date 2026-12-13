# Firebase Setup, Configuration & Deployment Guide

## 1. Prerequisites
- Flutter SDK `>= 3.8.1` (tested with Flutter `3.32.8`)
- Node.js `>= 20` (for Cloud Functions)
- Firebase CLI (`npm install -g firebase-tools`)
- FlutterFire CLI (`dart pub global activate flutterfire_cli`)

---

## 2. Configure Your Firebase Project
1. Create a project in the [Firebase Console](https://console.firebase.google.com/).
2. Enable the following Firebase services:
   - **Authentication**: Email/Password, Google, and Anonymous (for Guest mode).
   - **Cloud Firestore**: Create database in production mode.
   - **Realtime Database**: Create RTDB instance.
   - **Cloud Functions**: Upgrade to Blaze plan when deploying Cloud Functions to production.
   - **Firebase Storage**: Initialize default bucket.
   - **App Check** *(recommended for production)*: Register Android (Play Integrity) and Web (reCAPTCHA v3 / Enterprise).
3. Link Flutter using FlutterFire CLI (or supply `--dart-define` values):
   ```bash
   firebase login
   flutterfire configure --platforms=android,web
   ```
   > Note: If using `flutterfire configure`, update `lib/firebase_options.dart` (or keep the `--dart-define` setup in `lib/firebase_options.dart`).

### Alternative: Run Using `--dart-define` Flags
You can pass your Firebase web/android keys at build/run time without committing secrets:
```bash
flutter run -d chrome \
  --dart-define=FIREBASE_PROJECT_ID=your-project-id \
  --dart-define=FIREBASE_WEB_API_KEY=your-web-api-key \
  --dart-define=FIREBASE_WEB_APP_ID=your-web-app-id \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=your-sender-id \
  --dart-define=FIREBASE_DATABASE_URL=https://your-project-id-default-rtdb.firebaseio.com \
  --dart-define=FIREBASE_STORAGE_BUCKET=your-project-id.appspot.com
```
For Web App Check, also pass `--dart-define=APP_CHECK_WEB_KEY=your-recaptcha-site-key`.
For Google Sign-In on Web, add `<meta name="google-signin-client_id" content="YOUR_WEB_CLIENT_ID.apps.googleusercontent.com">` to `web/index.html` and add your SHA-1/SHA-256 fingerprints in Firebase Console for Android.

---

## 3. Running Locally with Firebase Emulator Suite
1. Build Cloud Functions:
   ```bash
   cd functions
   npm install
   npm run build
   cd ..
   ```
2. Start the Firebase Emulators:
   ```bash
   firebase emulators:start
   ```
3. Launch the Flutter app pointing at the emulators:
   - **Web (Chrome)**:
     ```bash
     flutter run -d chrome --dart-define=USE_FIREBASE_EMULATOR=true
     ```
   - **Android Emulator**:
     ```bash
     flutter run -d android --dart-define=USE_FIREBASE_EMULATOR=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
     ```

---

## 4. Deploying Backend Rules & Functions
```bash
firebase deploy --only firestore:rules,firestore:indexes,database,storage,functions
```

---

## 5. Building Production Clients
- **Web**:
  ```bash
  flutter build web --release \
    --dart-define=FIREBASE_PROJECT_ID=... \
    --dart-define=FIREBASE_WEB_API_KEY=... \
    --dart-define=FIREBASE_WEB_APP_ID=... \
    --dart-define=FIREBASE_MESSAGING_SENDER_ID=...
  ```
  Deploy `build/web` to Firebase Hosting (`firebase deploy --only hosting`) or any static host.
- **Android APK / App Bundle**:
  Ensure Android Studio SDK `cmdline-tools` and SDK licenses (`flutter doctor --android-licenses`) are installed, then run:
  ```bash
  flutter build appbundle --release \
    --dart-define=FIREBASE_PROJECT_ID=... \
    --dart-define=FIREBASE_ANDROID_API_KEY=... \
    --dart-define=FIREBASE_ANDROID_APP_ID=... \
    --dart-define=FIREBASE_MESSAGING_SENDER_ID=...
  ```
