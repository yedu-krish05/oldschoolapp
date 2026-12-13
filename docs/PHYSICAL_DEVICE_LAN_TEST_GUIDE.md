# Physical Device LAN Testing Guide — The Notebook Club

This guide explains how to test local Wi-Fi and mobile hotspot multiplayer between two physical Android devices without Firebase or internet access.

> **Note:** Physical-device execution must be performed on real Android hardware. Do not treat automated loopback tests as a substitute for multi-device Wi-Fi/hotspot testing.

---

## 1. Required Android Permissions & Manifest Configuration

Verify `android/app/src/main/AndroidManifest.xml` includes:

- `android.permission.INTERNET` — required for binding `HttpServer` (`0.0.0.0`) and opening `WebSocket` connections.
- `android.permission.ACCESS_NETWORK_STATE` — allows inspecting network availability.
- `android.permission.ACCESS_WIFI_STATE` — allows `NetworkInterface.list` to discover the device's Wi-Fi / hotspot IPv4 address.
- `android.permission.CHANGE_WIFI_MULTICAST_STATE` — allows local network discovery packets where supported.
- `android.permission.CAMERA` (with `android:required="false"`) — required for scanning the host's QR code via `mobile_scanner`.
- `android:usesCleartextTraffic="true"` on `<application>` — **mandatory on Android 9+ (API 28+)** so `ws://<host-ip>:<port>/ws` cleartext WebSocket connections are permitted on the LAN.

Runtime permissions:
- Grant **Camera** permission on the joining device when prompted by the QR scanner (manual IP/port/code entry works without camera permission).

---

## 2. Build & Install on Two Devices

1. Connect Device A and Device B via USB (or wireless ADB) and verify both appear:
   ```powershell
   adb devices
   ```
2. Install the debug APK on each device:
   ```powershell
   flutter build apk --debug
   adb -s <DEVICE_A_SERIAL> install -r build/app/outputs/flutter-apk/app-debug.apk
   adb -s <DEVICE_B_SERIAL> install -r build/app/outputs/flutter-apk/app-debug.apk
   ```
3. Optional: turn **Mobile Data OFF** on both devices to verify zero internet dependency.

---

## 3. Scenario A — Two Android Devices on the Same Wi-Fi Network

1. Connect both Device A (Host) and Device B (Client) to the **same Wi-Fi SSID**.
2. On **Device A (Host)**:
   - Open **Local Wi-Fi Multiplayer → Create Room** (from Home Dashboard or a game's lobby).
   - Enter a player name, pick a game (e.g., `Tic-Tac-Toe` or `Battleship`), and tap **Create Room**.
   - Confirm the Lobby displays:
     - The **6-character Room Code**
     - A private LAN IPv4 address (typically `192.168.x.x` or `10.x.x.x`) and **Port** (default `4567`)
     - The **QR Code**
     - Device A listed as **Host** and **Connected**
   - *(If you connected to Wi-Fi after opening the room, tap **Refresh Wi-Fi / Hotspot IP**.)*
3. On **Device B (Client)**:
   - Open **Local Wi-Fi Multiplayer → Join Room**.
   - Join via QR or Manual IP (Sections 5 & 6 below).
4. Verify **Device B** appears in the Lobby on both screens, tap **Ready Up** on Device B, then tap **Start Game** on Device A.

### Troubleshooting Corporate / Campus / Guest Wi-Fi
- Public, hotel, or university Wi-Fi networks often enable **AP Isolation (Client Isolation)**, which blocks device-to-device TCP traffic on port `4567`.
- If connection times out or fails even though both phones are on the same Wi-Fi, switch to **Scenario B (Mobile Hotspot)**.

---

## 4. Scenario B — Mobile Hotspot Host + Client Join

1. On **Device A (Host)**:
   - Enable **Portable Wi-Fi Hotspot** in Android Settings.
   - Launch **The Notebook Club → Create Room** and create a room.
   - Verify the displayed IPv4 address matches the Android hotspot gateway subnet (commonly `192.168.43.1` or `192.168.x.x`). If `127.0.0.1` is shown, wait 2 seconds after enabling hotspot and tap **Refresh Wi-Fi / Hotspot IP**.
2. On **Device B (Client)**:
   - Connect Device B's Wi-Fi to Device A's hotspot SSID.
   - Open **The Notebook Club → Join Room** and join via QR code or manual IP (`192.168.43.1`, port `4567`, and the Room Code).
3. Play a full match to verify hotspot stability.

---

## 5. Scenario C — Joining by QR Code

1. On **Device B (Client)**, open **Join Room** and confirm your player name is filled in.
2. Tap **Scan QR Code** and grant camera permission if prompted.
3. Point Device B's camera at the QR code on Device A's Lobby screen.
4. Expected behavior:
   - Valid Notebook Club QR payloads auto-fill **Host IP**, **Port**, and **Room Code** and immediately connect to the Lobby.
   - Non-Notebook-Club QR codes (e.g., a website URL or random text) are rejected immediately with an `"Invalid QR code..."` error message without attempting a network connection.

---

## 6. Scenario D — Joining by Manual IP, Port & Room Code

1. On **Device B (Client)**, open **Join Room**.
2. Enter:
   - **Your Player Name** (2–24 characters)
   - **Host IP Address** shown on Device A (e.g., `192.168.1.42` or `192.168.43.1`)
   - **Port** shown on Device A (default `4567`)
   - **Room Code** shown on Device A (case-insensitive, 4–8 characters)
3. Tap **Join Room**.
4. Negative checks:
   - Entering a wrong Room Code should return `"Room code not found."`
   - Entering an unreachable IP/wrong port should time out or report `"Could not reach host at ..."`.

---

## 7. Scenario E — Disconnect, Reconnect, Host Close & Rematch

1. **Client Disconnect & Reconnect (Mid-Match)**:
   - Start a `Tic-Tac-Toe` or `Battleship` match between Device A and Device B.
   - Briefly toggle Wi-Fi OFF on Device B (or background the app long enough for the socket to drop).
   - Verify Device A displays `"<Guest> disconnected. Waiting for them to reconnect..."` and Device B shows a **Reconnecting / Reconnect** banner.
   - Turn Wi-Fi back ON on Device B (and tap **Reconnect** if auto-reconnect exhausted).
   - Verify Device B rejoins the same seat with intact board state (and intact Battleship fleet without exposing Device A's ships).
2. **Rematch & Match History**:
   - Finish the match on both devices.
   - Verify both devices display the final result card and record the match **once** in **Profile → Match History** (even if Device B reconnects after completion).
   - On Device A (Host), tap **Rematch**. Verify both devices reset cleanly into Match #2 with empty boards/new setups and zero leaked state from Match #1.
3. **Host Shutdown**:
   - On Device A, tap Back / Exit and confirm **Close Room**.
   - Verify Device B immediately transitions to the **Room Closed** screen cleanly.
