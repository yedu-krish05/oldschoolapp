/**
 * Live Firebase Emulator Suite integration test.
 * Run with:
 *   firebase emulators:exec --only auth,firestore,database,functions "node test/emulator.integration.test.js"
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");

const projectId = process.env.GCLOUD_PROJECT || "notebook-club-demo";

test("Emulator Suite environment check", async (t) => {
  if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_DATABASE_EMULATOR_HOST) {
    t.skip("Run via `firebase emulators:exec` to test live Auth/Firestore/RTDB/Functions.");
    return;
  }

  if (admin.apps.length === 0) {
    admin.initializeApp({
      projectId,
      databaseURL: `http://${process.env.FIREBASE_DATABASE_EMULATOR_HOST}?ns=${projectId}-default-rtdb`,
    });
  }

  const db = admin.firestore();
  const rtdb = admin.database();

  await db.collection("usersPublic").doc("emu_u1").set({
    uid: "emu_u1",
    username: "EmulatorOne",
    xp: 0,
    level: 1,
  });
  const snap = await db.collection("usersPublic").doc("emu_u1").get();
  assert.equal(snap.data().username, "EmulatorOne");

  await rtdb.ref("presence/emu_u1").set({ online: true });
  const pres = await rtdb.ref("presence/emu_u1").get();
  assert.equal(pres.val().online, true);
});
