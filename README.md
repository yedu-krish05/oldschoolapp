# The Notebook Club

A cross-platform (Android & Responsive Web) multiplayer pen-and-paper gaming application built with **Flutter**, **Riverpod**, **GoRouter**, and **Firebase** (Auth, Cloud Firestore, Realtime Database, Cloud Functions, Storage, and App Check).

---

## Features

### Six Classic Notebook Games
1. **Tic-Tac-Toe** — 3×3 board, win line detection, draw detection, session tally, Minimax AI, Pass & Play, and Online Multiplayer.
2. **SOS** — Configurable grid (3×3 to 6×6), S/O placement, multi-directional SOS detection, configurable extra-turn rule, smart AI, Pass & Play, and Online Multiplayer.
3. **Dots & Boxes** — Configurable grid (3×3 to 5×5 boxes), box claiming, bonus turns, chain-aware AI, Pass & Play, and Online Multiplayer.
4. **Hangman** — Six age-appropriate word categories, custom Friend Challenge mode (word hidden server-side in online play), hand-drawn gallows painter, physical + on-screen keyboard.
5. **Name, Place, Animal, Thing** — Configurable timed rounds, random non-repeating letter selection, validation, unique/shared scoring, manual Dispute Review phase, and Solo AI / Pass & Play / Online Multiplayer.
6. **Battleship** — 8×8 Quick or 10×10 Classic fleet setup, rotate/randomize placement, strictly hidden opponent fleets (`roomSecrets`), hit/miss/sunk detection, Hunt & Target AI, Pass & Play, and Online Multiplayer.

### Platform & Social Features
- **Nostalgic Notebook Design System**: Ruled paper backgrounds, sketch borders, fountain-pen typography, Light ("Loose-Leaf") & Dark ("Midnight") themes, pen/paper SFX, haptics, and Reduced Motion support.
- **Authentication & Profiles**: Email/Password, Password Reset, Google Sign-In, Guest Mode, custom avatar upload via Firebase Storage, XP/Levels, Achievements, Daily Challenges, and Match History.
- **Social & Safety**: Friends list with live online presence, friend search by username or `NB-` code, friend requests, room invites, in-game chat with server-side rate limiting, reporting, and blocking.
- **Authoritative Multiplayer**: Cloud Functions validate turns, move legality, ship placements, Hangman words, and match scoring inside atomic RTDB/Firestore transactions; RTDB `.info/connected` + `onDisconnect()` handle disconnects and reconnects.
- **Leaderboards**: Global and Friends rankings overall and per game.

---

## Architecture

Clean Architecture with feature-based modularization:
- `lib/core/` — Config, Firebase bootstrap, Notebook theme & painters, GoRouter, audio/haptics feedback service, responsive navigation scaffold.
- `lib/features/auth/` — Auth domain, Firebase Auth + Google Sign-In + Guest repository, Auth UI.
- `lib/features/profile/` — Profile, stats, achievements, daily challenges, avatar upload, settings.
- `lib/features/dashboard/` — Home hub, search, category filters, featured game, continue playing, friends online, daily challenges, leaderboard preview.
- `lib/features/games/` — Shared lobby/rules/tutorials/match shell + 6 independent game engines (`domain/`) and UIs (`presentation/`).
- `lib/features/multiplayer/` — RTDB live room sync, presence, matchmaking queue, waiting room, in-game chat.
- `lib/features/social/` & `lib/features/leaderboards/` — Friends, invites, notifications, reporting/blocking, rankings.
- `functions/` — TypeScript Cloud Functions & authoritative validators.

See [docs/DATABASE_SCHEMA.md](docs/DATABASE_SCHEMA.md), [docs/IMPLEMENTATION_CHECKLIST.md](docs/IMPLEMENTATION_CHECKLIST.md), and [docs/FIREBASE_SETUP_AND_DEPLOY.md](docs/FIREBASE_SETUP_AND_DEPLOY.md) for detailed schemas, milestone tracking, and deployment instructions.

---

## Quick Start

### 1. Install Dependencies
```bash
flutter pub get
cd functions && npm install && cd ..
```

### 2. Run Locally (Local & AI Modes Without Firebase Config)
```bash
flutter run -d chrome
```
If Firebase is not configured yet, the Welcome screen allows launching directly into **Local & AI Games** (`Solo vs AI` and `Pass & Play`).

### 3. Run Locally with Firebase Emulator Suite (Full Online Multiplayer)
```bash
# Terminal 1
cd functions && npm run build && cd ..
firebase emulators:start

# Terminal 2 (Web)
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATOR=true
```

---

## Running Tests & Builds

```bash
# Static analysis
flutter analyze

# All Flutter unit & widget tests (game engines, auth, responsive nav, settings, multiplayer)
flutter test

# Cloud Functions TypeScript build & authoritative validator tests
cd functions && npm test

# Production Web build
flutter build web
```

---

## External Configuration Checklist
Before deploying to a live Firebase project, provide/configure:
1. Run `flutterfire configure` (or pass `--dart-define=FIREBASE_*` keys).
2. Enable Email/Password, Google, and Anonymous providers in Firebase Authentication.
3. Add Web Google Sign-In client ID meta tag in `web/index.html` and Android SHA fingerprints in Firebase Console.
4. Optionally provide `--dart-define=APP_CHECK_WEB_KEY=<reCAPTCHA-key>` for Web App Check.
5. For Android release builds on Windows, install Android SDK `cmdline-tools` and accept licenses via `flutter doctor --android-licenses`.
