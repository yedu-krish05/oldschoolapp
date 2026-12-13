# Migration Plan: Offline-First & Local-Network (LAN) Multiplayer Architecture

## 1. Objective
Transition **The Notebook Club** from a cloud-dependent Firebase architecture to an **offline-first, local-network (Wi-Fi & mobile hotspot) multiplayer architecture** with zero paid services, zero cloud server requirements, and zero mandatory authentication. Existing UI screens, the Notebook design system, and all 6 game engines are preserved, while Firebase code remains modular/dormant behind opt-in configuration (`ENABLE_FIREBASE=true`) until verified replacements are complete.

---

## 2. Inventory of Existing Firebase Dependencies & Affected Files

### Dependencies (`pubspec.yaml`)
Currently declared:
- `firebase_core`, `firebase_auth`, `cloud_firestore`, `firebase_database`, `cloud_functions`, `firebase_storage`, `firebase_app_check`, `google_sign_in`
- Supporting Firebase files: `lib/firebase_options.dart`, `android/app/google-services.json`, `android/app/build.gradle.kts` (`com.google.gms.google-services`), `functions/`

### Affected Dart Files (21 files inspected)
1. **Bootstrap & Config**:
   - `lib/main.dart` — calls `FirebaseBootstrap.initialize()` on startup and binds RTDB/Firestore presence.
   - `lib/core/config/app_config.dart` — Firebase emulator/functions flags.
   - `lib/core/config/firebase_bootstrap.dart` — initializes `Firebase.initializeApp` & `FirebaseAppCheck`.
   - `lib/firebase_options.dart` — generated `DefaultFirebaseOptions`.
2. **Routing & Auth**:
   - `lib/core/routing/app_router.dart` — redirects unauthenticated users to `/auth` unless `localOnlyModeProvider` is true; routes `/online/launch/:gameId`, `/room/:roomId`, `/join-room`.
   - `lib/features/auth/data/firebase_auth_repository.dart` — `FirebaseAuth` + `GoogleSignIn` + Firestore user doc provisioning.
   - `lib/features/auth/presentation/auth_controller.dart` & `auth_screen.dart` — sign-in gate.
3. **Profiles, Stats, Match History, Achievements**:
   - `lib/features/profile/domain/player_profile.dart` — uses Firestore `DocumentSnapshot` / `Timestamp` imports.
   - `lib/features/profile/data/profile_repository.dart` — reads/writes Firestore `usersPublic`, `usersPrivate`, `achievements`, `matches`, and Firebase Storage avatars.
   - `lib/features/profile/presentation/profile_providers.dart` & `profile_screen.dart`.
4. **Dashboard, Social & Leaderboards**:
   - `lib/features/dashboard/presentation/dashboard_screen.dart` — reads Firebase status chip, cloud notifications, friends online, leaderboard preview.
   - `lib/features/social/data/social_repository.dart` & `social_screen.dart` — Firestore friend requests, friendships, notifications, reporting, blocking.
   - `lib/features/leaderboards/data/leaderboard_repository.dart` & `leaderboards_screen.dart` — Firestore `leaderboardEntries`.
5. **Multiplayer**:
   - `lib/features/multiplayer/data/multiplayer_repository.dart` & `spark_firestore_multiplayer_repository.dart` — RTDB/Firestore + Cloud Functions room sync.
   - `lib/features/multiplayer/presentation/online_launch_screen.dart`, `join_room_screen.dart`, `online_room_screen.dart`.
   - `lib/features/games/shared/presentation/game_lobby_screen.dart` — online create/join/matchmaking triggers.

---

## 3. Target Offline-First + LAN Multiplayer Architecture

### Phase A — Local Persistence (SQLite + Cross-Platform Store)
- Add `sqflite` + `path` (for Android SQLite persistence) with a clean `LocalDatabase` abstraction (and `SharedPreferences` JSON backing for Web / headless widget tests).
- Store **local profiles** (no online login required), **per-game stats** (wins, losses, draws, XP, level), **local match history**, and **unlocked achievements**.
- Replace mandatory `/auth` redirect with automatic entry into `/home` using the active local profile (with profile switcher/editor in `/profile`).

### Phase B — Authoritative LAN Host (`dart:io` `HttpServer` + `WebSocket`) & Client
- Add `web_socket_channel`, `qr_flutter`, `mobile_scanner`.
- **Android Host (`LanHostServer` via conditional `dart:io` import)**:
  - Binds `HttpServer` on `0.0.0.0:<port>` (default `4567`, auto-fallback if occupied).
  - Discovers local Wi-Fi / hotspot IPv4 addresses (`NetworkInterface.list`), detects missing Wi-Fi or hotspot interfaces, and surfaces clear router/AP-isolation diagnostics.
  - Authoritative game engine execution for all 6 games (`TicTacToeEngine`, `SosEngine`, `DotsAndBoxesEngine`, `HangmanEngine`, `NpatEngine`, `BattleshipEngine`).
  - Secret state isolation: Battleship `ships` and Hangman `targetWord` stay strictly in host memory (`_secretsByPlayer`); clients never receive opponent secrets.
  - Synchronized NPAT round timer, answer collection, dispute phase, and host-computed scoring.
  - Disconnect detection, 90s reconnect grace state, rematch support, and clean server teardown.
- **LAN WebSocket Protocol (`LanMessage`)**:
  - Client → Host: `join_room`, `player_ready`, `submit_secret`, `submit_move`, `npat_dispute`, `npat_finalize`, `chat_message`, `request_rematch`, `leave_room`, `reconnect`, `ping`.
  - Host → Client: `room_snapshot`, `private_secret`, `player_disconnected`, `player_reconnected`, `error`, `room_closed`, `pong`.

### Phase C — UI & Android Platform Integration
- Add **Local Multiplayer** section directly on the Home Dashboard (**Create Room** & **Join Room**).
- Build **Create LAN Room** screen (game & rules picker → Waiting Room with IP, Port, Room Code, **QR Code**, connected players, Start/End match).
- Build **Join LAN Room** screen (**Scan QR Code** via `mobile_scanner` + **Manual IP / Port / Room Code** entry + Connection Status + Reconnection Screen).
- Connect all 6 games (`Tic-Tac-Toe`, `SOS`, `Dots & Boxes`, `Hangman`, `Name Place Animal Thing`, `Battleship`) to live LAN WebSocket rooms.
- Configure Android permissions (`INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `CAMERA`, `usesCleartextTraffic="true"`).
- Document Web browser limitations clearly (browsers cannot host `dart:io` `HttpServer` and can only act as WebSocket clients where mixed-content rules permit).

### Phase D — Verification & Removal of Mandatory Firebase Coupling
- Update `main.dart` and `app_router.dart` so Firebase is NOT initialized at startup (`ENABLE_FIREBASE=false` default) and no network/Firebase calls run in offline/LAN mode.
- Remove `firebase_*` / `google_sign_in` runtime dependencies from `pubspec.yaml` and `com.google.gms.google-services` from `android/app/build.gradle.kts` **only after** all local SQLite + LAN WebSocket replacements are implemented and verified by automated unit, widget, and real-socket loopback integration tests.
- Run `flutter analyze`, `flutter test`, `flutter build apk --debug`, and `flutter build web`.
- Check `adb devices` for physical Android device availability; report exact device test scope without fabricating physical device runs if no devices are attached.
