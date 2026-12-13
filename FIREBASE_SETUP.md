# FIREBASE_SETUP.md — The Notebook Club

Complete step-by-step guide to connect **The Notebook Club** to a real Firebase project and run local Emulator Suite integration tests.

---

## 1. Firebase Project Creation
1. Open the [Firebase Console](https://console.firebase.google.com/) and click **Add project**.
2. Name the project (e.g., `the-notebook-club`) and complete project creation.
3. For **Cloud Functions** deployment to production, upgrade the project to the **Blaze (Pay-as-you-go)** billing plan (the Firebase free tier covers low/development usage).

---

## 2. Enable Required Firebase Services
In the Firebase Console for your project, enable:
1. **Authentication** → *Sign-in method*:
   - **Email/Password** (Enable)
   - **Google** (Enable, set support email)
   - **Anonymous** (Enable for Guest Mode)
2. **Cloud Firestore**: Create database in **Production mode**, choose your nearest region (e.g., `us-central`).
3. **Realtime Database**: Create RTDB instance in **Locked mode** (our `database.rules.json` replaces the rules on deploy).
4. **Firebase Storage**: Enable default Storage bucket.
5. **Cloud Functions**: Ensure Cloud Functions & Cloud Build APIs are enabled.
6. **App Check** *(recommended for production)*:
   - Register your **Android** app with **Play Integrity** (use Debug provider during local dev).
   - Register your **Web** app with **reCAPTCHA v3** or **reCAPTCHA Enterprise** and note the site key.

---

## 3. Android & Web App Registration (via FlutterFire CLI)

### Install CLIs
```bash
npm install -g firebase-tools
dart pub global activate flutterfire_cli
```

### Authenticate & Configure Flutter
```bash
firebase login
flutterfire configure --platforms=android,web --project=<YOUR_FIREBASE_PROJECT_ID>
```
`flutterfire configure` automatically:
- Registers Android (`com.thenotebookclub.the_notebook_club`) and Web apps in your Firebase project.
- Downloads `android/app/google-services.json`.
- Generates `lib/firebase_options.dart` with your real platform `FirebaseOptions`.

### Additional Android & Web Steps
- **Android Google Sign-In**: Add your debug/release `SHA-1` and `SHA-256` fingerprints in Firebase Console → *Project Settings → Your Android App*.
  ```bash
  cd android && ./gradlew signingReport
  ```
- **Android Gradle Plugin**: After `google-services.json` is generated, ensure `com.google.gms.google-services` is added in `android/settings.gradle.kts` (`plugins { id("com.google.gms.google-services") version "4.4.2" apply false }`) and `android/app/build.gradle.kts` (`plugins { id("com.google.gms.google-services") }`).
- **Web Google Sign-In**: Add your Web OAuth Client ID meta tag inside `web/index.html` `<head>`:
  ```html
  <meta name="google-signin-client_id" content="<YOUR_WEB_CLIENT_ID>.apps.googleusercontent.com">
  ```

---

## 4. Configuration Commands
Link the Firebase CLI to your project (updates `.firebaserc`):
```bash
firebase use --add <YOUR_FIREBASE_PROJECT_ID>
```

---

## 5. Database Rules, Indexes & Storage Deployment
Deploy Firestore rules, Firestore composite indexes, Realtime Database rules, and Storage rules:
```bash
firebase deploy --only firestore:rules,firestore:indexes,database,storage
```

---

## 6. Cloud Functions Deployment
Build and deploy all TypeScript Cloud Functions (`functions/src/index.ts`):
```bash
cd functions
npm install
npm test
cd ..
firebase deploy --only functions
```
> If deploying functions to a region other than `us-central1`, pass `--dart-define=FIREBASE_FUNCTIONS_REGION=<region>` when building Flutter.

---

## 7. Local Testing (Firebase Emulator Suite)
Run everything locally against real Firebase Auth, Firestore, RTDB, Functions, and Storage emulators without touching production data:

1. Build Cloud Functions:
   ```bash
   cd functions && npm install && npm run build && cd ..
   ```
2. Start the Emulators:
   ```bash
   firebase emulators:start
   ```
3. Run Emulator Integration Tests:
   ```bash
   cd functions
   firebase emulators:exec --only auth,firestore,database,functions "node --test test/*.test.js"
   ```
4. Launch the Flutter App against the Emulators:
   - **Web (Chrome)**:
     ```bash
     flutter run -d chrome --dart-define=USE_FIREBASE_EMULATOR=true
     ```
   - **Android Emulator**:
     ```bash
     flutter run -d android --dart-define=USE_FIREBASE_EMULATOR=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
     ```

---

## 8. Production Configuration & Builds
- **Web Release**:
  ```bash
  flutter build web --release --dart-define=APP_CHECK_WEB_KEY=<YOUR_RECAPTCHA_V3_SITE_KEY>
  firebase deploy --only hosting
  ```
- **Android Release**:
  ```bash
  flutter build appbundle --release
  ```
- **Security Checklist Before Launch**:
  1. Never commit service account JSON keys or private admin credentials in the repository.
  2. Enforce App Check on Firestore, RTDB, Storage, and Cloud Functions in Firebase Console once verified in debug/staging.
  3. Confirm `firestore.rules` and `database.rules.json` are deployed (`firebase deploy --only firestore:rules,database`).
