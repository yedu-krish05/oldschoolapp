# FIREBASE_SETUP.md — The Notebook Club

Guide to optionally enabling **Firebase Authentication** and **Spark-plan Cloud Firestore backup/synchronization** in **The Notebook Club**.

> **Default Behavior**: Firebase is **disabled by default** (`ENABLE_FIREBASE=false`). All six games, local profiles (`SqfliteProfileStore` on Android, `PrefsProfileStore` on Web), match history, and Android LAN multiplayer run completely offline without Firebase.

---

## 1. Firebase Spark Plan Scope

The Phase 16 Firebase architecture is built strictly for the **Firebase Spark (no-cost) plan**:
- **Used**:
  - **Firebase Authentication** (Email/Password, Anonymous Guest + Email account linking, and optional Google Sign-In)
  - **Cloud Firestore** (`users/{uid}` and owner-only subcollections `profiles`, `matches`, `statistics`, `achievements`)
- **Excluded (not required / not enabled on Spark)**:
  - **No Blaze plan** and no billing account required
  - **No Cloud Functions** deployment (`USE_CLOUD_FUNCTIONS` defaults to `false` outside emulator mode)
  - **No Phone/SMS Authentication**
  - **No Firebase Storage** avatar photo uploads (sketch avatar presets are used instead)
  - **No Realtime Database / internet multiplayer** (multiplayer remains Pass-and-Play and Android LAN WebSockets)

Spark daily quotas apply to Firestore (50,000 reads/day, 20,000 writes/day, 20,000 deletes/day, 1 GiB storage) and Auth emails (150 password reset emails/day). If initialization fails or Firestore is unavailable offline, the app remains playable locally and retries sync later.

---

## 2. Enable Required Firebase Services (Firebase Console)

1. Open your project in the [Firebase Console](https://console.firebase.google.com/) (stay on the **Spark** plan).
2. **Authentication** → *Sign-in method*:
   - **Email/Password** (Enable)
   - **Anonymous** (Optional — enable if using Firebase guest sessions before email upgrade)
   - **Google** (Optional — set support email; requires SHA-1/SHA-256 for Android and Web OAuth client ID for Web)
3. **Cloud Firestore**: Create database in **Production mode** in your chosen region.
4. **App Check** *(optional for production)*:
   - Register Android with **Play Integrity** (Debug provider in debug builds).
   - Register Web with **reCAPTCHA v3** and pass `--dart-define=APP_CHECK_WEB_KEY=<SITE_KEY>` when building.

---

## 3. Platform Registration (Android & Web)

If re-configuring Firebase for your own project with FlutterFire CLI:
```bash
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --platforms=android,web --project=<YOUR_FIREBASE_PROJECT_ID>
```
- **Android**: Keep `android/app/google-services.json` private (already gitignored). Add SHA-1/SHA-256 fingerprints if using Google Sign-In.
- **Web Google Sign-In** *(if enabled)*: Add your Web OAuth Client ID meta tag inside `web/index.html` `<head>`:
  ```html
  <meta name="google-signin-client_id" content="<YOUR_WEB_CLIENT_ID>.apps.googleusercontent.com">
  ```

---

## 4. Firestore Security Rules

`firestore.rules` enforces strict owner-only access under `users/{uid}` (`request.auth != null && request.auth.uid == uid`), validates ownership and field types, makes completed match and achievement records immutable (`allow update, delete: if false`), blocks privileged fields, and explicitly denies legacy online-multiplayer collections (`rooms`, `matchmakingQueue`, `friendRequests`, `friendships`, `notifications`, `reports`, `leaderboardEntries`, `usersPublic`, `usersPrivate`, plus top-level `matches` and `achievements` — the owner-scoped `users/{uid}/matches` and `users/{uid}/achievements` subcollections remain allowed).

Deploy rules explicitly only when ready:
```bash
firebase deploy --only firestore:rules
```

---

## 5. Opt-In Build & Run Flags

Firebase stays disabled unless `ENABLE_FIREBASE=true` is passed at compile time:

- **Default Offline-First Build (Firebase disabled)**:
  ```bash
  flutter run
  flutter run -d chrome
  ```
- **Firebase Auth + Spark Firestore Sync Enabled**:
  ```bash
  flutter run --dart-define=ENABLE_FIREBASE=true
  flutter run -d chrome --dart-define=ENABLE_FIREBASE=true
  ```
- **Local Firebase Emulator Suite** *(only if testing locally with emulators installed)*:
  ```bash
  flutter run --dart-define=ENABLE_FIREBASE=true --dart-define=USE_FIREBASE_EMULATOR=true
  # On Android emulator:
  flutter run -d android --dart-define=ENABLE_FIREBASE=true --dart-define=USE_FIREBASE_EMULATOR=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
  ```
  Note: emulator bootstrap also points Realtime Database, Cloud Functions, and Storage at their local emulators, and `USE_CLOUD_FUNCTIONS` defaults to `true` in emulator mode, so legacy online-multiplayer code paths may activate against the emulators. Spark live builds keep those paths off.

---

## 6. Offline-First Sync Behavior & Limitations

- Local SQLite (`sync_queue` table in DB v2 on Android) and `SharedPreferences` (`nb_sync_queue_v1` on Web) queue profile edits, completed matches, and achievement unlocks when offline or deferred, syncing automatically upon sign-in, session restoration, local mutations, app resume, or tapping **Sync Now** in Settings/Profile.
- **Limitations**:
  - Without trusted Cloud Functions, client-computed stats and XP under `users/{uid}` are personal backups only and should not be treated as anti-cheat global leaderboards.
  - Daily challenge reward claims (`Cloud Functions`) and custom photo uploads (`Firebase Storage`) are stubbed out in this architecture: `ProfileRepository.claimDailyChallenge` and `ProfileRepository.uploadAvatarBytes` throw `UnsupportedError`, and `supportsDailyChallengeClaim` is `false`, so the dashboard hides the claim button (showing the XP badge) instead of surfacing that error.
