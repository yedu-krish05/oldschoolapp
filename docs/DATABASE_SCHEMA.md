# The Notebook Club — Database Schemas & Security Model

This document details the Cloud Firestore, Firebase Realtime Database (RTDB), and Firebase Storage data models used by **The Notebook Club**.

---

## 1. Cloud Firestore Collections (Persistent Data)

### `usersPublic/{uid}`
Publicly readable by signed-in users. `xp`, `level`, `stats`, `friendCode`, and `createdAt` are server-managed by Cloud Functions and locked against client writes in `firestore.rules`.
- `uid`: `string`
- `username`: `string` (2–24 chars)
- `usernameLower`: `string` (for prefix search)
- `friendCode`: `string` (e.g. `NB-A7K9P2`, immutable)
- `avatarId`: `string` (`pen`, `plane`, `owl`, `compass`, `bulb`, `rocket`, `music`, `crown`)
- `avatarUrl`: `string | null` (Firebase Storage download URL)
- `xp`: `number` (server-managed)
- `level`: `number` (server-managed; `floor(xp / 200) + 1`)
- `isGuest`: `boolean`
- `online`: `boolean`
- `lastSeen`: `Timestamp`
- `createdAt`: `Timestamp`
- `stats`:
  - `wins`: `number`
  - `losses`: `number`
  - `draws`: `number`
  - `gamesPlayed`: `number`
  - `perGame`: `Record<GameType, { wins, losses, draws, gamesPlayed }>`

### `usersPrivate/{uid}`
Owner-only read (`request.auth.uid == uid`). `dailyChallenges` and `blockedUids` are server-managed via Cloud Functions.
- `email`: `string | null`
- `authProviders`: `string[]`
- `blockedUids`: `string[]`
- `dailyChallenges`: `Record<YYYY-MM-DD, { gamesPlayed, wins, wordGames, claimed_play_2, claimed_win_1, claimed_word_1 }>`
- `settings`: `{ themeMode, soundEnabled, hapticsEnabled, reducedMotion }`
- `updatedAt`: `Timestamp`

### `friendRequests/{requestId}`
Readable only by `fromUid` or `toUid`. Mutated exclusively by Cloud Functions (`sendFriendRequest`, `respondFriendRequest`).
- `fromUid`: `string`
- `toUid`: `string`
- `fromUsername`: `string`
- `toUsername`: `string`
- `status`: `'pending' | 'accepted' | 'declined' | 'cancelled'`
- `createdAt`: `Timestamp`
- `updatedAt`: `Timestamp`

### `friendships/{pairId}`
Deterministic document ID `{minUid}_{maxUid}`. Readable by participants; server-managed.
- `users`: `[uidA, uidB]`
- `createdAt`: `Timestamp`

### `matches/{matchId}`
Readable by participants (`request.auth.uid in resource.data.participants`). Created & updated exclusively by Cloud Functions.
- `matchId`: `string`
- `roomId`: `string`
- `gameType`: `'tic_tac_toe' | 'sos' | 'dots_and_boxes' | 'hangman' | 'npat' | 'battleship'`
- `mode`: `'online_private' | 'online_public'`
- `participants`: `string[]`
- `playerNames`: `Record<uid, string>`
- `status`: `'active' | 'completed' | 'abandoned'`
- `scores`: `Record<uid, number>`
- `winnerUid`: `string | null`
- `isDraw`: `boolean`
- `createdAt`: `Timestamp`
- `completedAt`: `Timestamp | null`

### `leaderboardEntries/{scope}_{uid}`
Document IDs: `overall_{uid}` and `{gameType}_{uid}`. Readable by signed-in users; server-managed.
- `uid`: `string`
- `username`: `string`
- `avatarId`: `string`
- `avatarUrl`: `string | null`
- `gameType`: `'overall' | GameType`
- `xp`: `number`
- `level`: `number`
- `wins`, `losses`, `draws`, `gamesPlayed`: `number`
- `winRate`: `number`
- `updatedAt`: `Timestamp`

### `achievements/{uid}`
Readable by signed-in users; server-managed.
- `unlocked`: `Record<achievementId, Timestamp>`

### `notifications/{uid}/items/{notifId}`
Readable by `{uid}`; owner may only update `read: boolean`; server creates.
- `type`: `'friend_request' | 'room_invite' | 'match_found' | 'system'`
- `title`: `string`
- `body`: `string`
- `data`: `map`
- `read`: `boolean`
- `createdAt`: `Timestamp`

### `reports/{reportId}`
Created via `reportContent` Cloud Function; never client-readable.
- `reporterUid`, `reportedUid`, `roomId`, `messageId`, `reason`, `details`, `status`, `createdAt`

---

## 2. Firestore Composite Indexes (`firestore.indexes.json`)
- `matches`: `participants` (`CONTAINS`) + `createdAt` (`DESC`)
- `friendRequests`: `toUid` (`ASC`) + `status` (`ASC`) + `createdAt` (`DESC`)
- `friendRequests`: `fromUid` (`ASC`) + `status` (`ASC`) + `createdAt` (`DESC`)
- `leaderboardEntries`: `gameType` (`ASC`) + `xp` (`DESC`)

---

## 3. Firebase Realtime Database (Live State)

- `presence/{uid}`: `{ online: boolean, lastChanged: serverTimestamp, currentRoomId?: string }`
  - Managed via RTDB `.info/connected` and `onDisconnect()`.
- `matchmakingQueue/{gameType}/{uid}`: `{ uid, joinedAt }` (server-only via Cloud Functions).
- `rooms/{roomId}`:
  - `meta`: `{ roomId, matchId, roomCode, gameType, visibility, hostUid, status, config, playerOrder, maxPlayers, createdAt, expiresAt, rematchRoomId }`
  - `players/{uid}`: `{ uid, username, avatarId, avatarUrl, ready, connected, lastHeartbeat, joinedAt, seatIndex }`
  - `gameState`: Authoritative public state per game (`board`, `scores`, `currentPlayerIndex`, `shotsByPlayer`, `maskedLetters`, etc.). Written **only** by Cloud Functions.
  - `chat/{msgId}`: `{ id, senderUid, senderUsername, text, createdAt }` (written via rate-limited `sendChatMessage`).
- `roomSecrets/{roomId}/{uid}`:
  - Battleship fleet (`ships`) readable only by `$uid`.
  - `roomSecrets/{roomId}/server`: Hangman `targetWord`, readable only by Cloud Functions Admin SDK until completion.

---

## 4. Firebase Storage (`storage.rules`)
- `avatars/{uid}/{fileName}`: Authenticated read; owner-only write under 2 MB with `image/*` content type.
