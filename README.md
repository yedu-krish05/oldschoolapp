# The Notebook Club

**The Notebook Club** is a pen-and-paper multiplayer board and word game collection built with Flutter, Riverpod, and GoRouter for **Android** and **Web**.

## Games Included

1. **Tic-Tac-Toe** — Classic 3×3 grid with normal/hard Notebook AI, pass-and-play, and LAN play.
2. **SOS** — Score S-O-S sequences on configurable grids (4×4, 5×5, 6×6) with optional bonus turns.
3. **Dots and Boxes** — Claim edges and complete boxes on 3×3, 4×4, or 5×5 box grids.
4. **Hangman** — Category word guessing (or custom secret words in multiplayer) with strict host privacy for the secret word.
5. **Name, Place, Animal, Thing (NPAT)** — Multi-round timed word game with answer review, disputes, and server-authoritative round timers in LAN mode.
6. **Battleship** — Classic naval strategy on 8×8 or 10×10 grids with secret fleet placement and host-enforced fleet isolation.

## Architecture & Platform Support

### Offline-First Core & Storage
- **No Internet Multiplayer**: Core gameplay, profiles, and match history work completely offline without requiring an internet server or cloud account. Firebase dependencies remain in the repository, disabled by default.
- **Platform-Separated Persistence**:
  - **Android (and IO platforms)**: Local player profiles and match history are stored in SQLite via `SqfliteProfileStore` (`sqflite`).
  - **Web**: SQLite (`sqflite`) is excluded via conditional imports; browser-compatible storage uses `PrefsProfileStore` (`shared_preferences`).
- **Match History**: Completed matches across Solo vs AI, Pass-and-Play, LAN Host, and LAN Client modes record game title, result, opponent names, mode, timestamp, and scores (when applicable) with duplicate-recording prevention.

### Multiplayer & Networking
- **Android LAN Hosting**: Android devices can host authoritative local Wi-Fi / hotspot rooms using `LanHostServer` (`dart:io` `HttpServer` + WebSockets on default port `4567`) and `LanRoomManager`.
  - Features host/client seat-token identity validation, persistent guest IDs for seat recovery, a 90-second disconnect reconnection grace period, automatic cleanup of expired/idle rooms, and privacy-filtered state snapshots for Battleship and Hangman.
  - Hosts share rooms via an in-app QR code, manual IP/port/room-code badges, and **Copy Invite Data** (`LanQrPayload` JSON containing only host IP, port, room code, and game type — no secrets or tokens).
- **Web Support**:
  - Web supports all six games in Solo vs AI and local Pass-and-Play, responsive layouts across narrow mobile and wide desktop viewports, and browser-compatible profiles/match history.
  - Because browsers cannot bind a `dart:io` `HttpServer`, LAN room hosting is hidden/disabled on Web with guidance explaining that hosting requires the Android app.
  - Web clients can attempt WebSocket connections to compatible endpoints using manual entry or **Paste Invite Data**.

## Getting Started

### Prerequisites
- Flutter SDK (with Android SDK for APK builds and Chrome/Web tooling for Web builds)

### Install Dependencies
```bash
flutter pub get
```

### Run on Android
```bash
flutter run
```

### Run on Web
```bash
flutter run -d chrome
```

### Run Static Analysis & Tests
```bash
flutter analyze
flutter test -j 1
```

### Build Releases
```bash
flutter build apk
flutter build web
```

## Current Limitations

- **No Internet Matchmaking**: Multiplayer is local-device (Pass-and-Play) and local-network (Android LAN) only; internet multiplayer is not implemented.
- **No Web Room Hosting**: A browser tab cannot act as an authoritative LAN `HttpServer`; an Android host is required to create a LAN room.
- **Browser WebSocket Mixed-Content Rules**: When the Web app is served over `https://`, browsers block connections to plain `ws://` LAN endpoints. Joining over Web requires either an `http://` (e.g., `http://localhost`) context or a `wss://` proxy/certificate setup trusted by the browser.
- **No Web Camera QR Scanner**: Camera-based QR scanning targets mobile devices; browser users join by typing room details or using **Paste Invite Data**.
