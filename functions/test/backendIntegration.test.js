const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "../..");
const functionsIndex = require("../lib/index");

test("Cloud Functions export all required authoritative endpoints", () => {
  const expectedExports = [
    "createRoom",
    "joinRoom",
    "joinMatchmaking",
    "cancelMatchmaking",
    "setReady",
    "submitSecret",
    "submitMove",
    "toggleNpatDispute",
    "finalizeNpatRound",
    "requestRematch",
    "leaveOrForfeitRoom",
    "claimDisconnectTimeout",
    "sendChatMessage",
    "sendFriendRequest",
    "respondFriendRequest",
    "removeFriend",
    "inviteFriendToRoom",
    "reportContent",
    "blockUser",
    "claimDailyChallenge",
    "cleanupExpiredRooms",
  ];
  for (const name of expectedExports) {
    assert.ok(functionsIndex[name], `Missing Cloud Function export: ${name}`);
  }
});

test("Security rules files exist, parse cleanly, and enforce least privilege", () => {
  const rtdbRules = JSON.parse(
    fs.readFileSync(path.join(rootDir, "database.rules.json"), "utf8")
  );
  assert.equal(rtdbRules.rules.rooms.$roomId.meta[".write"], false);
  assert.equal(rtdbRules.rules.rooms.$roomId.gameState[".write"], false);
  assert.equal(rtdbRules.rules.rooms.$roomId.chat[".write"], false);
  assert.equal(rtdbRules.rules.matchmakingQueue[".write"], false);
  assert.equal(
    rtdbRules.rules.roomSecrets.$roomId.$uid[".read"],
    "auth != null && auth.uid === $uid"
  );
  assert.equal(rtdbRules.rules.roomSecrets.$roomId.$uid[".write"], false);
  assert.ok(rtdbRules.rules.rooms[".indexOn"].includes("meta/roomCode"));

  const firestoreRules = fs.readFileSync(
    path.join(rootDir, "firestore.rules"),
    "utf8"
  );
  assert.match(firestoreRules, /match \/matches\/\{matchId\}/);
  assert.match(firestoreRules, /match \/leaderboardEntries\/\{entryId\}/);
  assert.match(firestoreRules, /request\.resource\.data\.xp == resource\.data\.xp/);
  assert.match(firestoreRules, /request\.resource\.data\.stats == resource\.data\.stats/);

  const storageRules = fs.readFileSync(
    path.join(rootDir, "storage.rules"),
    "utf8"
  );
  assert.match(storageRules, /match \/avatars\/\{uid\}\/\{fileName\}/);
  assert.match(storageRules, /2 \* 1024 \* 1024/);
});
