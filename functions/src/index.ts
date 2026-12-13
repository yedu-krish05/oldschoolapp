import * as admin from "firebase-admin";
import { onCall, HttpsError, CallableRequest } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import {
  applyBattleshipShot,
  applyDotsMove,
  applyHangmanGuess,
  applySosMove,
  applyTicTacToeMove,
  computeNpatScores,
  createInitialGameState,
  GameType,
  pickRandomNpatLetter,
  PlacedShip,
  validateBattleshipFleet,
} from "./gameValidators";

if (admin.apps.length === 0) {
  if (process.env.FIREBASE_CONFIG) {
    admin.initializeApp();
  } else {
    const projectId = process.env.GCLOUD_PROJECT || "notebook-club-demo";
    admin.initializeApp({
      projectId,
      databaseURL:
        process.env.FIREBASE_DATABASE_URL ||
        `https://${projectId}-default-rtdb.firebaseio.com`,
    });
  }
}

const db = admin.firestore();
const rtdb = admin.database();

const ROOM_EXPIRY_MS = 60 * 60 * 1000; // 60 minutes
const VALID_GAMES: GameType[] = [
  "tic_tac_toe",
  "sos",
  "dots_and_boxes",
  "hangman",
  "npat",
  "battleship",
];

function requireAuth(req: CallableRequest): string {
  if (!req.auth) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }
  return req.auth.uid;
}

function generateRoomCode(): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  let code = "";
  for (let i = 0; i < 6; i++) {
    code += chars[Math.floor(Math.random() * chars.length)];
  }
  return code;
}

async function getUserProfile(uid: string): Promise<{
  username: string;
  avatarId: string;
  avatarUrl: string | null;
}> {
  const snap = await db.collection("usersPublic").doc(uid).get();
  if (!snap.exists) {
    return { username: "Scholar", avatarId: "pen", avatarUrl: null };
  }
  const d = snap.data() ?? {};
  return {
    username: String(d.username ?? "Scholar"),
    avatarId: String(d.avatarId ?? "pen"),
    avatarUrl: (d.avatarUrl as string | null) ?? null,
  };
}

async function getBlockedSet(uid: string): Promise<Set<string>> {
  const snap = await db.collection("usersPrivate").doc(uid).get();
  const list = (snap.data()?.blockedUids as string[] | undefined) ?? [];
  return new Set(list);
}

async function buildRoomInternal(params: {
  hostUid: string;
  gameType: GameType;
  visibility: "private" | "public";
  config: Record<string, unknown>;
  secondPlayerUid?: string;
}): Promise<{ roomId: string; roomCode: string; matchId: string }> {
  const { hostUid, gameType, visibility, config, secondPlayerUid } = params;
  const roomRef = rtdb.ref("rooms").push();
  const roomId = roomRef.key!;
  const matchRef = db.collection("matches").doc();
  const matchId = matchRef.id;
  const roomCode = generateRoomCode();
  const now = Date.now();

  const hostProf = await getUserProfile(hostUid);
  const playerOrder = secondPlayerUid ? [hostUid, secondPlayerUid] : [hostUid];
  const players: Record<string, unknown> = {
    [hostUid]: {
      uid: hostUid,
      username: hostProf.username,
      avatarId: hostProf.avatarId,
      avatarUrl: hostProf.avatarUrl,
      ready: Boolean(secondPlayerUid),
      connected: true,
      lastHeartbeat: now,
      joinedAt: now,
      seatIndex: 0,
    },
  };

  const playerNames: Record<string, string> = {
    [hostUid]: hostProf.username,
  };

  if (secondPlayerUid) {
    const p2Prof = await getUserProfile(secondPlayerUid);
    players[secondPlayerUid] = {
      uid: secondPlayerUid,
      username: p2Prof.username,
      avatarId: p2Prof.avatarId,
      avatarUrl: p2Prof.avatarUrl,
      ready: true,
      connected: true,
      lastHeartbeat: now,
      joinedAt: now,
      seatIndex: 1,
    };
    playerNames[secondPlayerUid] = p2Prof.username;
  }

  const init = secondPlayerUid
    ? createInitialGameState(gameType, playerOrder, config)
    : null;

  const status = secondPlayerUid ? init!.initialPhase : "waiting";

  await roomRef.set({
    meta: {
      roomId,
      matchId,
      roomCode,
      gameType,
      visibility,
      hostUid,
      status,
      config,
      playerOrder,
      maxPlayers: 2,
      createdAt: now,
      expiresAt: now + ROOM_EXPIRY_MS,
      rematchRoomId: null,
    },
    players,
    gameState: init ? init.state : { pending: true },
  });

  if (init?.serverSecret) {
    await rtdb.ref(`roomSecrets/${roomId}/server`).set(init.serverSecret);
  }

  await matchRef.set({
    matchId,
    roomId,
    gameType,
    mode: visibility === "private" ? "online_private" : "online_public",
    participants: playerOrder,
    playerNames,
    status: "active",
    scores: {},
    winnerUid: null,
    isDraw: false,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return { roomId, roomCode, matchId };
}

async function finalizeMatchInFirestore(params: {
  roomId: string;
  matchId: string;
  gameType: GameType;
  playerOrder: string[];
  winnerUid: string | null;
  isDraw: boolean;
  scores: Record<string, number>;
}): Promise<void> {
  const { roomId, matchId, gameType, playerOrder, winnerUid, isDraw, scores } = params;
  const matchRef = db.collection("matches").doc(matchId);

  const alreadyDone = await db.runTransaction(async (tx) => {
    const snap = await tx.get(matchRef);
    if (snap.exists && snap.data()?.status === "completed") {
      return true;
    }
    tx.set(
      matchRef,
      {
        status: "completed",
        winnerUid,
        isDraw,
        scores,
        completedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    return false;
  });

  if (alreadyDone) return;

  const todayKey = new Date().toISOString().slice(0, 10);
  const isWordGame = gameType === "hangman" || gameType === "npat";

  for (const uid of playerOrder) {
    const won = !isDraw && winnerUid === uid;
    const lost = !isDraw && winnerUid !== null && winnerUid !== uid;
    const xpGain = won ? 50 : isDraw ? 30 : 20;

    const pubRef = db.collection("usersPublic").doc(uid);
    const privRef = db.collection("usersPrivate").doc(uid);
    const achRef = db.collection("achievements").doc(uid);

    await db.runTransaction(async (tx) => {
      const pubSnap = await tx.get(pubRef);
      const pubData = pubSnap.data() ?? {};
      const curXp = Number(pubData.xp ?? 0) + xpGain;
      const newLevel = Math.floor(curXp / 200) + 1;
      const stats = (pubData.stats as Record<string, unknown>) ?? {};
      const wins = Number(stats.wins ?? 0) + (won ? 1 : 0);
      const losses = Number(stats.losses ?? 0) + (lost ? 1 : 0);
      const draws = Number(stats.draws ?? 0) + (isDraw ? 1 : 0);
      const gamesPlayed = Number(stats.gamesPlayed ?? 0) + 1;

      const perGame = (stats.perGame as Record<string, Record<string, number>>) ?? {};
      const gStat = perGame[gameType] ?? { wins: 0, losses: 0, draws: 0, gamesPlayed: 0 };
      const updatedGameStat = {
        wins: Number(gStat.wins ?? 0) + (won ? 1 : 0),
        losses: Number(gStat.losses ?? 0) + (lost ? 1 : 0),
        draws: Number(gStat.draws ?? 0) + (isDraw ? 1 : 0),
        gamesPlayed: Number(gStat.gamesPlayed ?? 0) + 1,
      };
      perGame[gameType] = updatedGameStat;

      tx.set(
        pubRef,
        {
          xp: curXp,
          level: newLevel,
          stats: { wins, losses, draws, gamesPlayed, perGame },
        },
        { merge: true }
      );

      // Update Overall + Per-Game Leaderboards
      const username = String(pubData.username ?? "Scholar");
      const avatarId = String(pubData.avatarId ?? "pen");
      const avatarUrl = pubData.avatarUrl ?? null;

      tx.set(db.collection("leaderboardEntries").doc(`overall_${uid}`), {
        uid,
        username,
        avatarId,
        avatarUrl,
        gameType: "overall",
        xp: curXp,
        level: newLevel,
        wins,
        losses,
        draws,
        gamesPlayed,
        winRate: gamesPlayed > 0 ? (wins / gamesPlayed) * 100 : 0,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      tx.set(db.collection("leaderboardEntries").doc(`${gameType}_${uid}`), {
        uid,
        username,
        avatarId,
        avatarUrl,
        gameType,
        xp: updatedGameStat.wins * 50 + updatedGameStat.draws * 30 + updatedGameStat.losses * 20,
        level: newLevel,
        ...updatedGameStat,
        winRate:
          updatedGameStat.gamesPlayed > 0
            ? (updatedGameStat.wins / updatedGameStat.gamesPlayed) * 100
            : 0,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      // Daily challenges tracking
      const privSnap = await tx.get(privRef);
      const daily = (privSnap.data()?.dailyChallenges as Record<string, Record<string, unknown>>) ?? {};
      const todayData = daily[todayKey] ?? {};
      tx.set(
        privRef,
        {
          dailyChallenges: {
            ...daily,
            [todayKey]: {
              ...todayData,
              gamesPlayed: Number(todayData.gamesPlayed ?? 0) + 1,
              wins: Number(todayData.wins ?? 0) + (won ? 1 : 0),
              wordGames: Number(todayData.wordGames ?? 0) + (isWordGame ? 1 : 0),
            },
          },
        },
        { merge: true }
      );

      // Achievements unlocking (award bonus XP once per achievement)
      const achSnap = await tx.get(achRef);
      const unlocked = (achSnap.data()?.unlocked as Record<string, unknown>) ?? {};
      const nowServer = admin.firestore.FieldValue.serverTimestamp();
      let achievementXp = 0;
      if (!unlocked.first_ink) {
        unlocked.first_ink = nowServer;
        achievementXp += 50;
      }
      if (wins >= 5 && !unlocked.five_wins) {
        unlocked.five_wins = nowServer;
        achievementXp += 120;
      }
      if (won && isWordGame && !unlocked.wordsmith) {
        unlocked.wordsmith = nowServer;
        achievementXp += 80;
      }
      if (won && gameType === "battleship" && !unlocked.admiral) {
        unlocked.admiral = nowServer;
        achievementXp += 100;
      }
      if (won && (gameType === "dots_and_boxes" || gameType === "sos") && !unlocked.box_master) {
        unlocked.box_master = nowServer;
        achievementXp += 80;
      }
      if (achievementXp > 0) {
        const boostedXp = curXp + achievementXp;
        tx.set(
          pubRef,
          { xp: boostedXp, level: Math.floor(boostedXp / 200) + 1 },
          { merge: true }
        );
        tx.set(
          db.collection("leaderboardEntries").doc(`overall_${uid}`),
          { xp: boostedXp, level: Math.floor(boostedXp / 200) + 1 },
          { merge: true }
        );
      }
      tx.set(achRef, { unlocked }, { merge: true });
    });
  }

  // Reveal server secrets in RTDB now that match is finished (for Hangman review)
  if (gameType === "hangman") {
    await rtdb.ref(`rooms/${roomId}/meta/status`).set("finished");
  }
}

export const createRoom = onCall(async (req) => {
  const uid = requireAuth(req);
  const gameType = req.data?.gameType as GameType;
  if (!VALID_GAMES.includes(gameType)) {
    throw new HttpsError("invalid-argument", "Invalid gameType.");
  }
  const visibility = req.data?.visibility === "public" ? "public" : "private";
  const config = (req.data?.config as Record<string, unknown>) ?? {};
  return buildRoomInternal({ hostUid: uid, gameType, visibility, config });
});

export const joinRoom = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomIdInput = req.data?.roomId as string | undefined;
  const roomCodeInput = (req.data?.roomCode as string | undefined)?.trim().toUpperCase();

  let roomId = roomIdInput;
  if (!roomId && roomCodeInput) {
    const querySnap = await rtdb
      .ref("rooms")
      .orderByChild("meta/roomCode")
      .equalTo(roomCodeInput)
      .limitToFirst(1)
      .get();
    if (!querySnap.exists()) {
      throw new HttpsError("not-found", "No room found with that code.");
    }
    roomId = Object.keys(querySnap.val())[0];
  }
  if (!roomId) {
    throw new HttpsError("invalid-argument", "roomId or roomCode required.");
  }

  const prof = await getUserProfile(uid);
  const myBlocked = await getBlockedSet(uid);
  const roomRef = rtdb.ref(`rooms/${roomId}`);
  const snap = await roomRef.get();
  if (!snap.exists()) {
    throw new HttpsError("not-found", "Room does not exist.");
  }
  const roomVal = snap.val();
  const hostUid = String(roomVal.meta.hostUid);
  const hostBlocked = await getBlockedSet(hostUid);
  if (myBlocked.has(hostUid) || hostBlocked.has(uid)) {
    throw new HttpsError("permission-denied", "Cannot join this room.");
  }

  const txResult = await roomRef.transaction((current) => {
    if (!current) return current;
    const meta = current.meta ?? {};
    const players = current.players ?? {};
    const order: string[] = Array.isArray(meta.playerOrder) ? [...meta.playerOrder] : [];

    // Reconnection: player already in room
    if (players[uid]) {
      players[uid].connected = true;
      players[uid].lastHeartbeat = Date.now();
      return current;
    }

    if (meta.status !== "waiting") {
      return; // abort
    }
    if (Date.now() > Number(meta.expiresAt ?? 0)) {
      meta.status = "expired";
      return current;
    }
    if (order.length >= Number(meta.maxPlayers ?? 2)) {
      return; // abort
    }

    order.push(uid);
    meta.playerOrder = order;
    players[uid] = {
      uid,
      username: prof.username,
      avatarId: prof.avatarId,
      avatarUrl: prof.avatarUrl,
      ready: false,
      connected: true,
      lastHeartbeat: Date.now(),
      joinedAt: Date.now(),
      seatIndex: order.length - 1,
    };
    current.meta = meta;
    current.players = players;
    return current;
  });

  if (!txResult.committed) {
    throw new HttpsError("failed-precondition", "Room is full or already started.");
  }

  const updatedMeta = txResult.snapshot.val().meta;
  if (updatedMeta.status === "expired") {
    throw new HttpsError("failed-precondition", "This room has expired.");
  }
  await db
    .collection("matches")
    .doc(updatedMeta.matchId)
    .set(
      {
        participants: updatedMeta.playerOrder,
        [`playerNames.${uid}`]: prof.username,
      },
      { merge: true }
    );

  return { roomId, roomCode: updatedMeta.roomCode };
});

export const joinMatchmaking = onCall(async (req) => {
  const uid = requireAuth(req);
  const gameType = req.data?.gameType as GameType;
  if (!VALID_GAMES.includes(gameType)) {
    throw new HttpsError("invalid-argument", "Invalid gameType.");
  }
  const config = (req.data?.config as Record<string, unknown>) ?? {};
  const queueRef = rtdb.ref(`matchmakingQueue/${gameType}`);
  const blocked = await getBlockedSet(uid);

  const snap = await queueRef.get();
  const entries = (snap.val() as Record<string, { uid: string; joinedAt: number }>) ?? {};
  const now = Date.now();

  let matchedOpponent: string | null = null;
  for (const [otherUid, entry] of Object.entries(entries)) {
    if (otherUid === uid) continue;
    if (now - Number(entry.joinedAt ?? 0) > 5 * 60 * 1000) continue;
    if (blocked.has(otherUid)) continue;
    const otherBlocked = await getBlockedSet(otherUid);
    if (otherBlocked.has(uid)) continue;
    matchedOpponent = otherUid;
    break;
  }

  if (matchedOpponent) {
    // Atomically claim the queued opponent so concurrent matchmakers cannot double-match
    const claimTx = await queueRef
      .child(matchedOpponent)
      .transaction((current) => (current ? null : undefined));
    if (claimTx.committed) {
      await queueRef.child(uid).remove();
      const created = await buildRoomInternal({
        hostUid: matchedOpponent,
        secondPlayerUid: uid,
        gameType,
        visibility: "public",
        config,
      });
      // Notify opponent via Firestore notification so their listener picks up the matched roomId
      await db
        .collection("notifications")
        .doc(matchedOpponent)
        .collection("items")
        .add({
          type: "match_found",
          title: "Opponent Found!",
          body: `Your ${gameType} match is ready.`,
          data: { roomId: created.roomId, gameType },
          read: false,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      return { matched: true, roomId: created.roomId };
    }
  }

  await queueRef.child(uid).set({ uid, joinedAt: now });
  return { matched: false, queued: true };
});

export const cancelMatchmaking = onCall(async (req) => {
  const uid = requireAuth(req);
  const gameType = req.data?.gameType as GameType;
  if (!VALID_GAMES.includes(gameType)) return { ok: true };
  await rtdb.ref(`matchmakingQueue/${gameType}/${uid}`).remove();
  return { ok: true };
});

export const setReady = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const ready = Boolean(req.data?.ready ?? true);
  if (!roomId) throw new HttpsError("invalid-argument", "roomId required.");

  const roomRef = rtdb.ref(`rooms/${roomId}`);
  let serverSecretToWrite: Record<string, unknown> | undefined;

  const tx = await roomRef.transaction((current) => {
    if (!current || !current.players?.[uid]) return current;
    current.players[uid].ready = ready;
    const meta = current.meta;
    const order: string[] = meta.playerOrder ?? [];
    const allReady =
      order.length >= 2 && order.every((id) => Boolean(current.players[id]?.ready));

    if (meta.status === "waiting" && allReady) {
      const init = createInitialGameState(
        meta.gameType as GameType,
        order,
        meta.config ?? {}
      );
      meta.status = init.initialPhase;
      current.gameState = init.state;
      serverSecretToWrite = init.serverSecret;
    }
    return current;
  });

  if (!tx.committed) {
    throw new HttpsError("failed-precondition", "Unable to update ready state.");
  }
  if (serverSecretToWrite) {
    await rtdb.ref(`roomSecrets/${roomId}/server`).set(serverSecretToWrite);
  }
  return { status: tx.snapshot.val().meta.status };
});

export const submitSecret = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  if (!roomId) throw new HttpsError("invalid-argument", "roomId required.");

  const roomRef = rtdb.ref(`rooms/${roomId}`);
  const roomSnap = await roomRef.get();
  if (!roomSnap.exists()) throw new HttpsError("not-found", "Room not found.");
  const room = roomSnap.val();
  const meta = room.meta;
  const order: string[] = meta.playerOrder ?? [];
  if (!order.includes(uid)) {
    throw new HttpsError("permission-denied", "Not a participant.");
  }

  if (meta.gameType === "battleship") {
    const ships = (req.data?.ships as PlacedShip[]) ?? [];
    const boardSize = Number(room.gameState?.boardSize ?? 8);
    if (!validateBattleshipFleet(ships, boardSize)) {
      throw new HttpsError("invalid-argument", "Invalid ship placement.");
    }
    await rtdb.ref(`roomSecrets/${roomId}/${uid}`).set({ ships });

    await roomRef.transaction((current) => {
      if (!current) return current;
      const gs = current.gameState ?? {};
      const readyPlayers: string[] = Array.isArray(gs.readyPlayers)
        ? [...gs.readyPlayers]
        : [];
      if (!readyPlayers.includes(uid)) readyPlayers.push(uid);
      gs.readyPlayers = readyPlayers;

      if (order.length >= 2 && order.every((id) => readyPlayers.includes(id))) {
        gs.phase = "battle";
        gs.lastAnnouncement = "Both fleets locked! Battle stations!";
        current.meta.status = "playing";
      }
      current.gameState = gs;
      return current;
    });
    return { ok: true };
  }

  if (meta.gameType === "hangman") {
    const rawWord = String(req.data?.word ?? "")
      .trim()
      .toUpperCase()
      .replace(/[^A-Z]/g, "");
    const hint = req.data?.hint ? String(req.data.hint).trim().slice(0, 80) : null;
    if (rawWord.length < 3 || rawWord.length > 18) {
      throw new HttpsError("invalid-argument", "Word must be 3-18 letters A-Z.");
    }
    if (room.gameState?.challengerUid !== uid) {
      throw new HttpsError("permission-denied", "Only the challenger sets the word.");
    }

    await rtdb.ref(`roomSecrets/${roomId}/server`).set({ targetWord: rawWord });
    await roomRef.transaction((current) => {
      if (!current) return current;
      current.meta.status = "playing";
      current.gameState = {
        ...current.gameState,
        wordLength: rawWord.length,
        maskedLetters: Array(rawWord.length).fill(null),
        hint,
      };
      return current;
    });
    return { ok: true };
  }

  throw new HttpsError("failed-precondition", "Secret submission not supported for this game.");
});

export const submitMove = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const move = (req.data?.move as Record<string, unknown>) ?? {};
  if (!roomId) throw new HttpsError("invalid-argument", "roomId required.");

  const roomRef = rtdb.ref(`rooms/${roomId}`);
  const preSnap = await roomRef.get();
  if (!preSnap.exists()) throw new HttpsError("not-found", "Room not found.");
  const preRoom = preSnap.val();
  const meta = preRoom.meta;
  const gameType = meta.gameType as GameType;
  const order: string[] = meta.playerOrder ?? [];
  const playerIdx = order.indexOf(uid);
  if (playerIdx === -1) {
    throw new HttpsError("permission-denied", "You are not in this room.");
  }

  // Pre-load secrets if Battleship or Hangman
  let hangmanSecretWord = "";
  let defenderFleet: PlacedShip[] = [];
  if (gameType === "hangman") {
    const sec = await rtdb.ref(`roomSecrets/${roomId}/server/targetWord`).get();
    hangmanSecretWord = String(sec.val() ?? "");
  } else if (gameType === "battleship") {
    const defenderUid = order[1 - playerIdx];
    const sec = await rtdb.ref(`roomSecrets/${roomId}/${defenderUid}/ships`).get();
    defenderFleet = (sec.val() as PlacedShip[]) ?? [];
  }

  let matchResult: {
    finished: boolean;
    winnerUid: string | null;
    isDraw: boolean;
    scores: Record<string, number>;
  } | null = null;

  try {
    const tx = await roomRef.transaction((current) => {
      if (!current) return current;
      const curMeta = current.meta;
      if (curMeta.status !== "playing") {
        throw new Error("Match is not active.");
      }
      const gs = current.gameState ?? {};

      if (gameType === "tic_tac_toe") {
        const res = applyTicTacToeMove(gs, playerIdx, Number(move.cellIndex));
        current.gameState = res.nextState;
        if (res.finished) {
          curMeta.status = "finished";
          const winnerUid = res.winnerIndex != null ? order[res.winnerIndex] : null;
          matchResult = {
            finished: true,
            winnerUid,
            isDraw: res.isDraw,
            scores: { [order[0]]: res.winnerIndex === 0 ? 1 : 0, [order[1]]: res.winnerIndex === 1 ? 1 : 0 },
          };
        }
      } else if (gameType === "sos") {
        const res = applySosMove(gs, playerIdx, {
          index: Number(move.index),
          letter: String(move.letter),
        });
        current.gameState = res.nextState;
        if (res.finished) {
          curMeta.status = "finished";
          const s = (res.nextState.scores as number[]) ?? [0, 0];
          const winnerUid = res.winnerIndex != null ? order[res.winnerIndex] : null;
          matchResult = {
            finished: true,
            winnerUid,
            isDraw: res.isDraw,
            scores: { [order[0]]: s[0], [order[1]]: s[1] },
          };
        }
      } else if (gameType === "dots_and_boxes") {
        const res = applyDotsMove(gs, playerIdx, {
          isHorizontal: Boolean(move.isHorizontal),
          row: Number(move.row),
          col: Number(move.col),
        });
        current.gameState = res.nextState;
        if (res.finished) {
          curMeta.status = "finished";
          const s = (res.nextState.scores as number[]) ?? [0, 0];
          const winnerUid = res.winnerIndex != null ? order[res.winnerIndex] : null;
          matchResult = {
            finished: true,
            winnerUid,
            isDraw: res.isDraw,
            scores: { [order[0]]: s[0], [order[1]]: s[1] },
          };
        }
      } else if (gameType === "hangman") {
        if (gs.guesserUid && gs.guesserUid !== uid) {
          throw new Error("Only the guesser can guess letters.");
        }
        const res = applyHangmanGuess(gs, hangmanSecretWord, String(move.letter));
        current.gameState = res.nextState;
        if (res.finished) {
          curMeta.status = "finished";
          const guesser = String(gs.guesserUid ?? uid);
          const challenger = order.find((id) => id !== guesser) ?? null;
          const winnerUid = res.isWon ? guesser : challenger;
          matchResult = {
            finished: true,
            winnerUid,
            isDraw: false,
            scores: { [guesser]: res.isWon ? 1 : 0, ...(challenger ? { [challenger]: res.isLost ? 1 : 0 } : {}) },
          };
        }
      } else if (gameType === "battleship") {
        const res = applyBattleshipShot(
          gs,
          order,
          playerIdx,
          defenderFleet,
          Number(move.cell)
        );
        current.gameState = res.nextState;
        if (res.finished) {
          curMeta.status = "finished";
          const winnerUid = res.winnerIndex != null ? order[res.winnerIndex] : null;
          matchResult = {
            finished: true,
            winnerUid,
            isDraw: false,
            scores: { [order[0]]: res.winnerIndex === 0 ? 1 : 0, [order[1]]: res.winnerIndex === 1 ? 1 : 0 },
          };
        }
      } else if (gameType === "npat") {
        if (gs.phase !== "answering") {
          throw new Error("Not accepting answers right now.");
        }
        const answers = (move.answers as Record<string, string>) ?? {};
        const norm: Record<string, string> = {};
        for (const k of ["name", "place", "animal", "thing"]) {
          norm[k] = String(answers[k] ?? "").trim().slice(0, 40);
        }
        const currentAnswers = { ...(gs.currentAnswers ?? {}), [uid]: norm };
        const submitted: string[] = Array.isArray(gs.submittedPlayers)
          ? [...gs.submittedPlayers]
          : [];
        if (!submitted.includes(uid)) submitted.push(uid);
        const allIn = order.every((id) => submitted.includes(id));
        current.gameState = {
          ...gs,
          currentAnswers,
          submittedPlayers: submitted,
          phase: allIn ? "disputeReview" : "answering",
        };
      }

      return current;
    });

    if (!tx.committed) {
      throw new HttpsError("aborted", "Concurrent update conflict, retry.");
    }
  } catch (err: unknown) {
    if (err instanceof HttpsError) throw err;
    throw new HttpsError("failed-precondition", (err as Error).message);
  }

  if (matchResult && (matchResult as { finished: boolean }).finished) {
    const r = matchResult as {
      finished: boolean;
      winnerUid: string | null;
      isDraw: boolean;
      scores: Record<string, number>;
    };
    await finalizeMatchInFirestore({
      roomId,
      matchId: meta.matchId,
      gameType,
      playerOrder: order,
      winnerUid: r.winnerUid,
      isDraw: r.isDraw,
      scores: r.scores,
    });
  }

  return { ok: true };
});

export const toggleNpatDispute = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const targetPlayerId = String(req.data?.targetPlayerId ?? "");
  const categoryKey = String(req.data?.categoryKey ?? "");
  const roomRef = rtdb.ref(`rooms/${roomId}`);

  await roomRef.transaction((current) => {
    if (!current || !current.players?.[uid]) return current;
    const gs = current.gameState ?? {};
    if (gs.phase !== "disputeReview") return current;
    const key = `${targetPlayerId}:${categoryKey}`;
    const list: string[] = Array.isArray(gs.currentDisputes) ? [...gs.currentDisputes] : [];
    const idx = list.indexOf(key);
    if (idx >= 0) list.splice(idx, 1);
    else list.push(key);
    gs.currentDisputes = list;
    current.gameState = gs;
    return current;
  });
  return { ok: true };
});

export const finalizeNpatRound = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const roomRef = rtdb.ref(`rooms/${roomId}`);
  const pre = await roomRef.get();
  if (!pre.exists()) throw new HttpsError("not-found", "Room not found.");
  const meta = pre.val().meta;
  const order: string[] = meta.playerOrder ?? [];
  if (meta.hostUid !== uid) {
    throw new HttpsError("permission-denied", "Only the host can confirm round scores.");
  }

  let finishedScores: Record<string, number> | null = null;
  let winnerUid: string | null = null;
  let isDraw = false;

  await roomRef.transaction((current) => {
    if (!current) return current;
    const gs = current.gameState ?? {};
    if (gs.phase !== "disputeReview") return current;
    const cfg = gs.config ?? {};
    const roundScores = computeNpatScores(
      order,
      gs.currentAnswers ?? {},
      gs.currentDisputes ?? [],
      String(gs.currentLetter ?? "A"),
      Number(cfg.uniquePoints ?? 10),
      Number(cfg.sharedPoints ?? 5)
    );

    const totalScores: Record<string, number> = { ...(gs.totalScores ?? {}) };
    for (const pid of order) {
      totalScores[pid] = Number(totalScores[pid] ?? 0) + Number(roundScores[pid] ?? 0);
    }
    const history = [
      ...(gs.history ?? []),
      {
        roundNumber: gs.currentRound,
        letter: gs.currentLetter,
        answersByPlayer: gs.currentAnswers ?? {},
        disputedKeys: gs.currentDisputes ?? [],
        roundScores,
      },
    ];

    const curRound = Number(gs.currentRound ?? 1);
    const totalRounds = Number(cfg.totalRounds ?? 3);
    if (curRound >= totalRounds) {
      const maxScore = Math.max(...order.map((id) => totalScores[id] ?? 0));
      const winners = order.filter((id) => (totalScores[id] ?? 0) === maxScore);
      isDraw = winners.length > 1;
      winnerUid = isDraw ? null : winners[0];
      finishedScores = totalScores;
      current.meta.status = "finished";
      current.gameState = {
        ...gs,
        phase: "finished",
        totalScores,
        submittedPlayers: [],
        currentAnswers: {},
        currentDisputes: [],
        history,
        winnerIds: winners,
      };
    } else {
      const usedLetters = [...(gs.usedLetters ?? [])];
      const nextLetter = pickRandomNpatLetter(usedLetters);
      usedLetters.push(nextLetter);
      current.gameState = {
        ...gs,
        currentRound: curRound + 1,
        currentLetter: nextLetter,
        usedLetters,
        phase: "answering",
        totalScores,
        submittedPlayers: [],
        currentAnswers: {},
        currentDisputes: [],
        history,
      };
    }
    return current;
  });

  if (finishedScores) {
    await finalizeMatchInFirestore({
      roomId,
      matchId: meta.matchId,
      gameType: "npat",
      playerOrder: order,
      winnerUid,
      isDraw,
      scores: finishedScores,
    });
  }
  return { ok: true };
});

export const requestRematch = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const snap = await rtdb.ref(`rooms/${roomId}`).get();
  if (!snap.exists()) throw new HttpsError("not-found", "Room not found.");
  const room = snap.val();
  const meta = room.meta;
  const order: string[] = meta.playerOrder ?? [];
  if (!order.includes(uid)) {
    throw new HttpsError("permission-denied", "Not a participant.");
  }

  if (meta.rematchRoomId) {
    return { roomId: meta.rematchRoomId };
  }

  const created = await buildRoomInternal({
    hostUid: order[0],
    secondPlayerUid: order[1],
    gameType: meta.gameType as GameType,
    visibility: meta.visibility,
    config: meta.config ?? {},
  });

  await rtdb.ref(`rooms/${roomId}/meta/rematchRoomId`).set(created.roomId);
  return { roomId: created.roomId };
});

export const leaveOrForfeitRoom = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const roomRef = rtdb.ref(`rooms/${roomId}`);
  const snap = await roomRef.get();
  if (!snap.exists()) return { ok: true };
  const room = snap.val();
  const meta = room.meta;
  const order: string[] = meta.playerOrder ?? [];
  if (!order.includes(uid)) return { ok: true };

  if (meta.status === "waiting") {
    await roomRef.child("meta/status").set("expired");
    await db.collection("matches").doc(meta.matchId).set({ status: "abandoned" }, { merge: true });
    return { ok: true };
  }

  if (meta.status === "playing" || meta.status === "setup") {
    const winnerUid = order.find((id) => id !== uid) ?? null;
    await roomRef.child("meta/status").set("finished");
    await roomRef.child("gameState/forfeitedBy").set(uid);
    if (winnerUid) {
      await finalizeMatchInFirestore({
        roomId,
        matchId: meta.matchId,
        gameType: meta.gameType as GameType,
        playerOrder: order,
        winnerUid,
        isDraw: false,
        scores: { [winnerUid]: 1, [uid]: 0 },
      });
    }
  }
  return { ok: true };
});

export const claimDisconnectTimeout = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const roomRef = rtdb.ref(`rooms/${roomId}`);
  const snap = await roomRef.get();
  if (!snap.exists()) throw new HttpsError("not-found", "Room not found.");

  const room = snap.val();
  const meta = room.meta;
  const order: string[] = meta.playerOrder ?? [];
  if (!order.includes(uid)) {
    throw new HttpsError("permission-denied", "Not a participant.");
  }
  if (meta.status !== "playing" && meta.status !== "setup") {
    throw new HttpsError("failed-precondition", "Match is not active.");
  }

  const opponentUid = order.find((id) => id !== uid);
  if (!opponentUid) {
    throw new HttpsError("failed-precondition", "No opponent in room.");
  }

  const opp = room.players?.[opponentUid];
  const graceMs = 90 * 1000;
  const lastSeen = Number(opp?.lastHeartbeat ?? 0);
  if (opp?.connected === true || Date.now() - lastSeen < graceMs) {
    throw new HttpsError(
      "failed-precondition",
      "Opponent disconnect grace period (90s) has not elapsed."
    );
  }

  await roomRef.child("meta/status").set("finished");
  await roomRef.child("gameState/forfeitedBy").set(opponentUid);
  await finalizeMatchInFirestore({
    roomId,
    matchId: meta.matchId,
    gameType: meta.gameType as GameType,
    playerOrder: order,
    winnerUid: uid,
    isDraw: false,
    scores: { [uid]: 1, [opponentUid]: 0 },
  });
  return { ok: true };
});

export const sendChatMessage = onCall(async (req) => {
  const uid = requireAuth(req);
  const roomId = String(req.data?.roomId ?? "");
  const rawText = String(req.data?.text ?? "").trim();
  if (!roomId || !rawText || rawText.length > 300) {
    throw new HttpsError("invalid-argument", "Message must be 1-300 characters.");
  }

  const roomSnap = await rtdb.ref(`rooms/${roomId}`).get();
  if (!roomSnap.exists()) throw new HttpsError("not-found", "Room not found.");
  const room = roomSnap.val();
  if (!room.players?.[uid]) {
    throw new HttpsError("permission-denied", "Only room players can chat.");
  }

  // Simple rate limit: 1 message / 800ms
  const lastChatAt = Number(room.players[uid].lastChatAt ?? 0);
  if (Date.now() - lastChatAt < 800) {
    throw new HttpsError("resource-exhausted", "Slow down! Too many messages.");
  }
  await rtdb.ref(`rooms/${roomId}/players/${uid}/lastChatAt`).set(Date.now());

  const cleanText = rawText.replace(/[\u0000-\u001F\u007F]/g, "");
  const prof = await getUserProfile(uid);
  const msgRef = rtdb.ref(`rooms/${roomId}/chat`).push();
  await msgRef.set({
    id: msgRef.key,
    senderUid: uid,
    senderUsername: prof.username,
    text: cleanText,
    createdAt: Date.now(),
  });
  return { ok: true };
});

export const sendFriendRequest = onCall(async (req) => {
  const fromUid = requireAuth(req);
  const toUid = String(req.data?.toUid ?? "");
  if (!toUid || toUid === fromUid) {
    throw new HttpsError("invalid-argument", "Invalid recipient.");
  }

  const [myBlocked, theirBlocked] = await Promise.all([
    getBlockedSet(fromUid),
    getBlockedSet(toUid),
  ]);
  if (myBlocked.has(toUid) || theirBlocked.has(fromUid)) {
    throw new HttpsError("permission-denied", "Unable to send friend request.");
  }

  const pairId = [fromUid, toUid].sort().join("_");
  const existingFriend = await db.collection("friendships").doc(pairId).get();
  if (existingFriend.exists) {
    throw new HttpsError("already-exists", "Already friends.");
  }

  const dup = await db
    .collection("friendRequests")
    .where("fromUid", "==", fromUid)
    .where("toUid", "==", toUid)
    .where("status", "==", "pending")
    .limit(1)
    .get();
  if (!dup.empty) {
    return { requestId: dup.docs[0].id };
  }

  const [fromProf, toProf] = await Promise.all([
    getUserProfile(fromUid),
    getUserProfile(toUid),
  ]);

  const ref = await db.collection("friendRequests").add({
    fromUid,
    toUid,
    fromUsername: fromProf.username,
    toUsername: toProf.username,
    status: "pending",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await db
    .collection("notifications")
    .doc(toUid)
    .collection("items")
    .add({
      type: "friend_request",
      title: "New Friend Request",
      body: `${fromProf.username} wants to join your Notebook Club friends.`,
      data: { requestId: ref.id, fromUid },
      read: false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });

  return { requestId: ref.id };
});

export const respondFriendRequest = onCall(async (req) => {
  const uid = requireAuth(req);
  const requestId = String(req.data?.requestId ?? "");
  const accept = Boolean(req.data?.accept);
  const reqRef = db.collection("friendRequests").doc(requestId);
  const snap = await reqRef.get();
  if (!snap.exists) throw new HttpsError("not-found", "Request not found.");

  const data = snap.data()!;
  if (data.toUid !== uid && data.fromUid !== uid) {
    throw new HttpsError("permission-denied", "Not authorized.");
  }
  if (data.status !== "pending") {
    throw new HttpsError("failed-precondition", "Request already resolved.");
  }

  if (accept) {
    if (data.toUid !== uid) {
      throw new HttpsError("permission-denied", "Only recipient can accept.");
    }
    const pairId = [data.fromUid, data.toUid].sort().join("_");
    await db.collection("friendships").doc(pairId).set({
      users: [data.fromUid, data.toUid],
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await reqRef.update({
      status: "accepted",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    // Unlock Social achievement for both (award +60 XP once)
    for (const memberId of [data.fromUid, data.toUid]) {
      const achRef = db.collection("achievements").doc(memberId);
      const pubRef = db.collection("usersPublic").doc(memberId);
      await db.runTransaction(async (tx) => {
        const achSnap = await tx.get(achRef);
        const unlocked = (achSnap.data()?.unlocked as Record<string, unknown>) ?? {};
        if (!unlocked.club_member) {
          unlocked.club_member = admin.firestore.FieldValue.serverTimestamp();
          const pubSnap = await tx.get(pubRef);
          const nextXp = Number(pubSnap.data()?.xp ?? 0) + 60;
          tx.set(
            pubRef,
            { xp: nextXp, level: Math.floor(nextXp / 200) + 1 },
            { merge: true }
          );
          tx.set(achRef, { unlocked }, { merge: true });
        }
      });
    }
  } else {
    await reqRef.update({
      status: data.fromUid === uid ? "cancelled" : "declined",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }

  return { ok: true };
});

export const removeFriend = onCall(async (req) => {
  const uid = requireAuth(req);
  const friendUid = String(req.data?.friendUid ?? "");
  const pairId = [uid, friendUid].sort().join("_");
  await db.collection("friendships").doc(pairId).delete();
  return { ok: true };
});

export const inviteFriendToRoom = onCall(async (req) => {
  const uid = requireAuth(req);
  const friendUid = String(req.data?.friendUid ?? "");
  const roomId = String(req.data?.roomId ?? "");
  const roomCode = String(req.data?.roomCode ?? "");
  const gameType = String(req.data?.gameType ?? "");

  const [blockedByFriend, blockedByMe] = await Promise.all([
    getBlockedSet(friendUid),
    getBlockedSet(uid),
  ]);
  if (blockedByFriend.has(uid) || blockedByMe.has(friendUid)) {
    throw new HttpsError("permission-denied", "Cannot invite this user.");
  }
  const roomSnap = await rtdb.ref(`rooms/${roomId}/players/${uid}`).get();
  if (!roomSnap.exists()) {
    throw new HttpsError("permission-denied", "You must be in the room to invite.");
  }
  const prof = await getUserProfile(uid);

  await db
    .collection("notifications")
    .doc(friendUid)
    .collection("items")
    .add({
      type: "room_invite",
      title: "Game Invite!",
      body: `${prof.username} invited you to play (${roomCode}).`,
      data: { roomId, roomCode, gameType, fromUid: uid },
      read: false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  return { ok: true };
});

export const reportContent = onCall(async (req) => {
  const uid = requireAuth(req);
  const reportedUid = String(req.data?.reportedUid ?? "");
  const reason = String(req.data?.reason ?? "inappropriate_behavior").slice(0, 80);
  if (!reportedUid) throw new HttpsError("invalid-argument", "reportedUid required.");

  await db.collection("reports").add({
    reporterUid: uid,
    reportedUid,
    roomId: req.data?.roomId ?? null,
    messageId: req.data?.messageId ?? null,
    reason,
    details: req.data?.details ? String(req.data.details).slice(0, 400) : null,
    status: "open",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return { ok: true };
});

export const blockUser = onCall(async (req) => {
  const uid = requireAuth(req);
  const targetUid = String(req.data?.targetUid ?? "");
  const block = req.data?.block !== false;
  if (!targetUid || targetUid === uid) {
    throw new HttpsError("invalid-argument", "Invalid targetUid.");
  }
  const privRef = db.collection("usersPrivate").doc(uid);
  await privRef.set(
    {
      blockedUids: block
        ? admin.firestore.FieldValue.arrayUnion(targetUid)
        : admin.firestore.FieldValue.arrayRemove(targetUid),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
  return { ok: true };
});

export const claimDailyChallenge = onCall(async (req) => {
  const uid = requireAuth(req);
  const challengeId = String(req.data?.challengeId ?? "");
  const todayKey = new Date().toISOString().slice(0, 10);

  const specs: Record<string, { field: string; target: number; xp: number }> = {
    play_2: { field: "gamesPlayed", target: 2, xp: 60 },
    win_1: { field: "wins", target: 1, xp: 80 },
    word_1: { field: "wordGames", target: 1, xp: 70 },
  };
  const spec = specs[challengeId];
  if (!spec) throw new HttpsError("invalid-argument", "Unknown challengeId.");

  const privRef = db.collection("usersPrivate").doc(uid);
  const pubRef = db.collection("usersPublic").doc(uid);

  await db.runTransaction(async (tx) => {
    const privSnap = await tx.get(privRef);
    const daily = (privSnap.data()?.dailyChallenges as Record<string, Record<string, unknown>>) ?? {};
    const today = daily[todayKey] ?? {};
    if (today[`claimed_${challengeId}`]) {
      throw new HttpsError("already-exists", "Challenge already claimed today.");
    }
    const progress = Number(today[spec.field] ?? 0);
    if (progress < spec.target) {
      throw new HttpsError("failed-precondition", "Challenge target not yet met.");
    }

    const pubSnap = await tx.get(pubRef);
    const curXp = Number(pubSnap.data()?.xp ?? 0) + spec.xp;
    const newLevel = Math.floor(curXp / 200) + 1;

    tx.set(pubRef, { xp: curXp, level: newLevel }, { merge: true });
    tx.set(
      privRef,
      {
        dailyChallenges: {
          ...daily,
          [todayKey]: { ...today, [`claimed_${challengeId}`]: true },
        },
      },
      { merge: true }
    );
  });

  return { ok: true, xpAwarded: spec.xp };
});

export const cleanupExpiredRooms = onSchedule("every 30 minutes", async () => {
  const now = Date.now();
  const snap = await rtdb.ref("rooms").get();
  if (!snap.exists()) return;
  const rooms = snap.val() as Record<string, { meta?: { expiresAt?: number; status?: string; matchId?: string } }>;

  for (const [roomId, room] of Object.entries(rooms)) {
    const meta = room.meta;
    if (!meta) continue;
    const expired = Number(meta.expiresAt ?? 0) < now;
    if (expired && meta.status !== "finished") {
      await rtdb.ref(`rooms/${roomId}/meta/status`).set("expired");
      if (meta.matchId) {
        await db.collection("matches").doc(meta.matchId).set({ status: "abandoned" }, { merge: true });
      }
    }
  }
});
