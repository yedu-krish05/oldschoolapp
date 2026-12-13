# The Notebook Club — Implementation Checklist

## Phase 1: Project Foundation & Design System
- [x] Inspect Flutter, Dart, Java, Node.js, and Firebase CLI environment
- [x] Scaffold cross-platform Flutter project (`android`, `web`)
- [x] Configure dependencies (`flutter_riverpod`, `go_router`, `google_fonts`, Firebase SDKs, `google_sign_in`, `shared_preferences`, `audioplayers`, `image_picker`, `intl`, `uuid`, `equatable`, `mocktail`)
- [x] Establish Clean Architecture & feature-based folder structure (`lib/core/`, `lib/features/`)
- [x] Implement Nostalgic Notebook Design System (`NotebookColors` light/dark, `NotebookTheme`, `RuledPaperBackground`, `SketchCard`, `InkButton`, `NotebookAvatar`, `ResponsiveScaffold`)
- [x] Configure `GoRouter` navigation (`app_router.dart`), Riverpod state management, and Firebase bootstrap + Emulator Suite toggles (`app_config.dart`, `firebase_bootstrap.dart`, `firebase_options.dart`)
- [x] Generate pen-and-paper SFX assets (`assets/sounds/`) and `FeedbackService`

## Phase 2: Authentication, Profiles & Dashboard
- [x] Implement Firebase Auth repository (Email/Password, Password Reset, Google Sign-In, Guest/Anonymous, Unconfigured local-play fallback)
- [x] Implement Profile, Preset + Custom Storage Avatar upload, Achievements, Match History, and Settings (Theme, Sound, Haptics, Reduced Motion)
- [x] Build Dashboard (Greeting, Search, Categories, Featured Game, 6 Game Cards, Continue Playing, Friends Online, Daily Challenges, Recent Matches, Leaderboard Preview)

## Phase 3: Six Game Engines, Rules, Tutorials & Local Modes
- [x] Shared Game Lobby, Rules, Interactive Tutorials, and Match Shell
- [x] Tic-Tac-Toe (Engine, Minimax AI, Pass & Play, Unit Tests)
- [x] SOS (Configurable 3×3–6×6, multi-SOS detection, extra-turn rule, AI, Unit Tests)
- [x] Dots & Boxes (Configurable 3×3–5×5, box claiming, extra turns, AI, Unit Tests)
- [x] Hangman (6 categories, physical/on-screen keyboard, custom Friend Challenge, Unit Tests)
- [x] Name, Place, Animal, Thing (Timed rounds, letter picker, dispute review, AI, Unit Tests)
- [x] Battleship (Fleet setup, rotation/randomize, hidden ships, Hunt/Target AI, Unit Tests)

## Phase 4: Firebase Backend, Security & Multiplayer
- [x] Documented database schemas & composite indexes (`docs/DATABASE_SCHEMA.md`, `firestore.indexes.json`)
- [x] Least-privilege security rules (`firestore.rules`, `database.rules.json`, `storage.rules`)
- [x] Authoritative TypeScript Cloud Functions & server-side validators (`functions/src/`)
- [x] Live RTDB waiting room, room codes, matchmaking queue, reconnect recovery, in-game chat, reporting/blocking, Social hub, and Global/Friends Leaderboards

## Phase 5: Verification & Documentation
- [x] `flutter analyze` (0 issues)
- [x] Flutter unit & widget tests (`flutter test` — 24/24 passing)
- [x] Cloud Functions TypeScript build & validator tests (`npm test` — 7/7 passing)
- [x] Web production build (`flutter build web`)
- [x] README, Database Schema, Implementation Checklist, and Setup/Deploy docs
