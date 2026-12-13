import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
} from 'firebase/firestore';

const ADMIN = 'admin-uid';
const USER = 'user-uid';
const OTHER = 'other-uid';

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-notebook-club',
    firestore: {
      rules: readFileSync('firestore.rules', 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
});

function validRemoteConfig(uid, overrides = {}) {
  return {
    schemaVersion: 1,
    maintenanceEnabled: false,
    maintenanceMessage: 'ok',
    maintenanceReturnAt: null,
    latestVersionName: '1.2.0',
    latestVersionCode: 120,
    minSupportedVersionCode: 100,
    policyExpiresAt: Timestamp.fromDate(new Date('2027-01-01T00:00:00Z')),
    apkUrl: 'https://example.com/app-release.apk',
    updatedAt: serverTimestamp(),
    updatedBy: uid,
    ...overrides,
  };
}

function validReleaseNote(overrides = {}) {
  return {
    versionCode: '120',
    versionName: '1.2.0',
    releaseDate: Timestamp.fromDate(new Date('2026-12-01T00:00:00Z')),
    notes: ['A note'],
    ...overrides,
  };
}

async function seedAdmin() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'admins', ADMIN), {
      email: 'admin@example.com',
    });
  });
}

async function seedRemoteConfig() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(
      doc(context.firestore(), 'appConfig', 'remote'),
      validRemoteConfig(ADMIN),
    );
    await setDoc(
      doc(context.firestore(), 'appConfig', 'remote', 'releaseNotes', '120'),
      validReleaseNote(),
    );
  });
}

const unauthDb = () => testEnv.unauthenticatedContext().firestore();
const userDb = () => testEnv.authenticatedContext(USER).firestore();
const adminDb = () => testEnv.authenticatedContext(ADMIN).firestore();
const remoteRef = (db) => doc(db, 'appConfig', 'remote');
const noteRef = (db, id = '120') =>
  doc(db, 'appConfig', 'remote', 'releaseNotes', id);

describe('Phase 17.1 remote configuration authorization', () => {
  test('unauthenticated users cannot write remote configuration', async () => {
    await assertFails(setDoc(remoteRef(unauthDb()), validRemoteConfig(USER)));
  });

  test('normal authenticated users cannot write remote configuration', async () => {
    await seedAdmin();
    await assertFails(setDoc(remoteRef(userDb()), validRemoteConfig(USER)));
  });

  test('a user cannot create their own admin document', async () => {
    await assertFails(
      setDoc(doc(userDb(), 'admins', USER), { email: 'me@example.com' }),
    );
  });

  test('provisioned admin can create and update valid remote configuration', async () => {
    await seedAdmin();
    await assertSucceeds(setDoc(remoteRef(adminDb()), validRemoteConfig(ADMIN)));

    const snap = await getDoc(remoteRef(adminDb()));
    assert.equal(snap.data().latestVersionCode, 120);
    assert.equal(snap.data().updatedBy, ADMIN);

    await assertSucceeds(
      updateDoc(remoteRef(adminDb()), {
        maintenanceMessage: 'Back soon',
        updatedAt: serverTimestamp(),
        updatedBy: ADMIN,
      }),
    );
  });

  test('admin cannot publish invalid version ranges or schemas', async () => {
    await seedAdmin();
    const invalid = [
      { minSupportedVersionCode: 121 }, // min > latest (120)
      { latestVersionCode: 0 },
      { minSupportedVersionCode: 0 },
      { schemaVersion: 2 },
      { schemaVersion: 0 },
      { latestVersionName: '' },
      { maintenanceMessage: 'x'.repeat(301) },
    ];
    for (const overrides of invalid) {
      await assertFails(
        setDoc(remoteRef(adminDb()), validRemoteConfig(ADMIN, overrides)),
      );
    }
  });

  test('admin cannot publish invalid APK URLs', async () => {
    await seedAdmin();
    const invalidUrls = [
      '',
      'http://example.com/app.apk',
      'https://',
      'https://exa mple.com/app.apk',
      'https://example.com/a b.apk',
      'https://example.com/a\tb.apk',
      'https://exa_mple.com/app.apk',
      'https://-bad.example.com/app.apk',
      `https://${'a'.repeat(500)}`,
    ];
    for (const apkUrl of invalidUrls) {
      await assertFails(
        setDoc(remoteRef(adminDb()), validRemoteConfig(ADMIN, { apkUrl })),
      );
    }
    // Valid edge cases still pass.
    for (const apkUrl of [
      'https://example.com/app.apk',
      'https://example.com:8443/app.apk',
      'https://github.com/owner/repo/releases/download/v1.2.0/app-release.apk',
    ]) {
      await assertSucceeds(
        setDoc(remoteRef(adminDb()), validRemoteConfig(ADMIN, { apkUrl })),
      );
    }
  });

  test('admin cannot spoof updatedBy or updatedAt', async () => {
    await seedAdmin();
    await assertFails(
      setDoc(remoteRef(adminDb()), validRemoteConfig(OTHER)),
    );
    await assertFails(
      setDoc(
        remoteRef(adminDb()),
        validRemoteConfig(ADMIN, {
          updatedAt: Timestamp.fromDate(new Date('2020-01-01T00:00:00Z')),
        }),
      ),
    );
  });

  test('remote configuration deletion is denied even for admins', async () => {
    await seedAdmin();
    await seedRemoteConfig();
    await assertFails(deleteDoc(remoteRef(adminDb())));
  });

  test('public reads work only for remote config and release notes', async () => {
    await seedAdmin();
    await seedRemoteConfig();

    await assertSucceeds(getDoc(remoteRef(unauthDb())));
    await assertSucceeds(getDoc(noteRef(unauthDb())));
    await assertSucceeds(getDoc(remoteRef(userDb())));
    // Arbitrary appConfig documents are not publicly readable/writable.
    await assertFails(getDoc(doc(unauthDb(), 'appConfig', 'other')));
    await assertFails(
      setDoc(doc(adminDb(), 'appConfig', 'other'), validRemoteConfig(ADMIN)),
    );
  });
});

describe('Phase 17.1 release notes and admin roster', () => {
  test('release-note writes are admin-only and validated', async () => {
    await seedAdmin();
    await seedRemoteConfig();

    await assertFails(setDoc(noteRef(userDb(), '121'), validReleaseNote({ versionCode: '121' })));
    await assertSucceeds(
      setDoc(noteRef(adminDb(), '121'), validReleaseNote({ versionCode: '121' })),
    );
    // versionCode field must match the document ID.
    await assertFails(
      setDoc(noteRef(adminDb(), '122'), validReleaseNote({ versionCode: '121' })),
    );
    // Oversized note lists / entries are rejected.
    await assertFails(
      setDoc(
        noteRef(adminDb(), '123'),
        validReleaseNote({
          versionCode: '123',
          notes: Array.from({ length: 21 }, () => 'n'),
        }),
      ),
    );
    await assertFails(
      setDoc(
        noteRef(adminDb(), '124'),
        validReleaseNote({
          versionCode: '124',
          notes: ['x'.repeat(201)],
        }),
      ),
    );
  });

  test('admins can delete release notes but not the config document', async () => {
    await seedAdmin();
    await seedRemoteConfig();
    await assertSucceeds(deleteDoc(noteRef(adminDb())));
    await assertFails(deleteDoc(remoteRef(adminDb())));
  });

  test('admin roster: own read allowed, cross-read and all writes denied', async () => {
    await seedAdmin();
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'admins', USER), {
        email: 'user@example.com',
      });
    });

    await assertSucceeds(getDoc(doc(userDb(), 'admins', USER)));
    await assertFails(getDoc(doc(userDb(), 'admins', ADMIN)));
    await assertFails(updateDoc(doc(adminDb(), 'admins', ADMIN), { email: 'x@y.z' }));
    await assertFails(deleteDoc(doc(adminDb(), 'admins', ADMIN)));
    await assertFails(setDoc(doc(unauthDb(), 'admins', OTHER), {}));
  });
});

describe('Existing owner-scoped protections remain intact', () => {
  test('users can only access their own profile document', async () => {
    await assertSucceeds(
      setDoc(doc(userDb(), 'users', USER), {
        uid: USER,
        username: 'Alice',
        avatarId: 'pen',
      }),
    );
    await assertFails(
      setDoc(doc(userDb(), 'users', OTHER), {
        uid: OTHER,
        username: 'Mallory',
        avatarId: 'pen',
      }),
    );
    await assertFails(getDoc(doc(userDb(), 'users', OTHER)));
    await assertFails(getDoc(doc(unauthDb(), 'users', USER)));
  });

  test('matches and achievements remain immutable after creation', async () => {
    const matchData = {
      ownerUid: USER,
      matchId: 'm1',
      gameType: 'sos',
      mode: 'solo_ai',
      status: 'completed',
      opponentName: 'AI',
      myScore: 1,
      opponentScore: 0,
      isWin: true,
      isDraw: false,
      playedAt: Timestamp.fromDate(new Date('2026-12-01T00:00:00Z')),
    };
    await assertSucceeds(
      setDoc(doc(userDb(), 'users', USER, 'matches', 'm1'), matchData),
    );
    await assertFails(
      updateDoc(doc(userDb(), 'users', USER, 'matches', 'm1'), { myScore: 99 }),
    );
    await assertFails(deleteDoc(doc(userDb(), 'users', USER, 'matches', 'm1')));

    await assertSucceeds(
      setDoc(doc(userDb(), 'users', USER, 'achievements', 'first_ink'), {
        ownerUid: USER,
        achievementId: 'first_ink',
        unlockedAt: Timestamp.fromDate(new Date('2026-12-01T00:00:00Z')),
      }),
    );
    await assertFails(
      updateDoc(doc(userDb(), 'users', USER, 'achievements', 'first_ink'), {
        unlockedAt: Timestamp.fromDate(new Date('2026-12-02T00:00:00Z')),
      }),
    );
  });

  test('legacy collections and unmatched paths remain denied', async () => {
    await assertFails(setDoc(doc(userDb(), 'rooms', 'r1'), { x: 1 }));
    await assertFails(setDoc(doc(userDb(), 'usersPublic', USER), { x: 1 }));
    await assertFails(getDoc(doc(userDb(), 'leaderboardEntries', 'e1')));
    await assertFails(setDoc(doc(userDb(), 'somethingElse', 'd1'), { x: 1 }));
  });
});
