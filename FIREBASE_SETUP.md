# FIREBASE_SETUP.md — Old School

Guide to optionally enabling **Firebase Authentication** and **Spark-plan Cloud Firestore backup/synchronization** in **Old School**.

> **Default Behavior**: Firebase is **disabled by default** (`ENABLE_FIREBASE=false`). All six games, local profiles (SQLite on Android with a SharedPreferences fallback), match history, and Android LAN multiplayer run completely offline without Firebase.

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
   - **Google** (Optional — set support email; requires SHA-1/SHA-256 fingerprints for Android)
3. **Cloud Firestore**: Create database in **Production mode** in your chosen region.
4. **App Check** *(optional for production, Android-only)*:
   - Register Android with **Play Integrity** (Debug provider in debug builds).
   - Firebase is Android-only: there is no Web Firebase configuration (the app targets Android only).

---

## 3. Platform Registration (Android only — Firebase is not configured for Web)

If re-configuring Firebase for your own project with FlutterFire CLI:
```bash
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --platforms=android --project=<YOUR_FIREBASE_PROJECT_ID>
```
- **Android**: Keep `android/app/google-services.json` private (already gitignored). Add SHA-1/SHA-256 fingerprints if using Google Sign-In.
- **Web**: Not supported. The app targets Android only; no Web Firebase configuration is generated.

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
  ```
- **Firebase Auth + Spark Firestore Sync Enabled**:
  ```bash
  flutter run --dart-define=ENABLE_FIREBASE=true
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

- Local SQLite (`sync_queue` table in DB v2 on Android, with a SharedPreferences fallback queue) queues profile edits, completed matches, and achievement unlocks when offline or deferred, syncing automatically upon sign-in, session restoration, local mutations, app resume, or tapping **Sync Now** in Settings/Profile.
- **Limitations**:
  - Without trusted Cloud Functions, client-computed stats and XP under `users/{uid}` are personal backups only and should not be treated as anti-cheat global leaderboards.
  - Club Social and global leaderboards are disabled in Spark builds (their providers require Cloud Functions mode, which is off by default); their screens show an unavailable state instead of querying rule-denied collections. Profile sync, LAN, and offline play are unaffected.
  - Daily challenge reward claims (`Cloud Functions`) and custom photo uploads (`Firebase Storage`) are stubbed out in this architecture: `ProfileRepository.claimDailyChallenge` and `ProfileRepository.uploadAvatarBytes` throw `UnsupportedError`, and `supportsDailyChallengeClaim` is `false`, so the dashboard hides the claim button (showing the XP badge) instead of surfacing that error.

---

## 7. Remote App Management (Phase 17.1 — PENDING DEPLOYMENT)

> ⚠️ **PENDING — NOT YET DEPLOYED.** The `appConfig/remote`, `releaseNotes`, and `admins` rules below exist only in the local `firestore.rules` until an operator deploys them with `firebase deploy --only firestore:rules`. Do not rely on remote maintenance/update behavior until deployment is confirmed.

The app will read public, non-sensitive remote configuration from `appConfig/remote` (maintenance mode/message/return time, latest/minsupported version codes, policy expiry, HTTPS APK URL, optional update message) and release notes from `appConfig/remote/releaseNotes/{versionCode}` (where the `versionCode` field is a string equal to the document ID). Writes are restricted to administrators; deletion of the config document is denied.

**Administrator provisioning (console-only, no app code path):**

1. Firebase console → Authentication → Add user. Create a dedicated administrator account you control; never share it and never embed its credentials in the app or repo.
2. Note the new user's UID from the console user list (do not invent or guess UIDs).
3. Firestore console → create collection `admins` → document ID = that exact UID, with fields such as `email` (record only) and `grantedAt` (timestamp). Console writes bypass security rules; the rules deny **all** client writes to `admins`, so users can never self-grant admin.
4. Optional sanity check: sign in to the Android app with that account (proves the account works; the app has no admin UI and never writes `appConfig` itself).
5. Publish configuration by editing `appConfig/remote` in the Firestore console. Console writes bypass security rules, so validate every field manually before saving: `schemaVersion` number `1`; `maintenanceEnabled` boolean; `maintenanceMessage` string ≤300 chars; `maintenanceReturnAt` timestamp or null; `latestVersionName` string 1–32 matching the built APK; `latestVersionCode`/`minSupportedVersionCode` numbers ≥1 with min ≤ latest (use the APK's actual version code from `pubspec.yaml`); `policyExpiresAt` a future timestamp; `apkUrl` a real HTTPS URL to the hosted APK (never a placeholder/example URL); `updateMessage` optional string ≤300; `updatedBy` set to the exact admin UID string; `updatedAt` set to a timestamp at publish time.
6. Publish release notes (optional): under `appConfig/remote`, create subcollection `releaseNotes` with one document per version whose document ID is the version code as a string (e.g. `1`). Fields: `versionCode` string equal to the document ID, `versionName` string 1–32, `releaseDate` timestamp, `notes` array of ≤20 strings (each ≤200 chars), optional `title` string ≤80.
7. To revoke access, delete the `admins/{uid}` document in the console — effective immediately for SDK writes. Disable or delete the Auth user as well when retiring the account.
8. Deploy updated rules only with operator approval: `firebase deploy --only firestore:rules,firestore:indexes --project old-school-games-8177e`.
