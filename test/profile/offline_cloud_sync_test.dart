import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/data/cloud_sync_repository.dart';
import 'package:the_notebook_club/features/profile/data/cloud_sync_service.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/sync_conflict_resolver.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/sync_status_card.dart';
import 'package:the_notebook_club/main.dart';

class _MockFirebaseAuth extends Mock implements FirebaseAuth {}

class _MockFirebaseUser extends Mock implements User {}

class _MockDatabaseFactory extends Mock implements DatabaseFactory {}

class _MockDatabase extends Mock implements Database {}

class _InMemoryFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  final List<String> writtenPaths = [];
  bool throwUnavailableOnWrite = false;
  bool throwUnavailableOnRead = false;
  bool throwPermissionDeniedOnWrite = false;
  Completer<void>? readGate;
  VoidCallback? onFirstRead;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    return _InMemoryCollectionRef(this, path);
  }
}

// ignore: subtype_of_sealed_class
class _InMemoryCollectionRef extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _InMemoryCollectionRef(this.db, this.path);
  final _InMemoryFirestore db;
  @override
  final String path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? docPath]) {
    final id = docPath ?? 'auto_${db.docs.length}';
    return _InMemoryDocRef(db, '$path/$id', id);
  }

  @override
  Query<Map<String, dynamic>> orderBy(Object field, {bool descending = false}) {
    return _InMemoryQuery(db, path);
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    return _InMemoryQuery(db, path).get(options);
  }
}

// ignore: subtype_of_sealed_class
class _InMemoryQuery extends Fake implements Query<Map<String, dynamic>> {
  _InMemoryQuery(this.db, this.collectionPath);
  final _InMemoryFirestore db;
  final String collectionPath;

  @override
  Query<Map<String, dynamic>> limit(int limit) => this;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    db.onFirstRead?.call();
    if (db.readGate != null) {
      await db.readGate!.future;
    }
    if (db.throwUnavailableOnRead) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    final prefix = '$collectionPath/';
    final matching = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (final entry in db.docs.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final rest = entry.key.substring(prefix.length);
      if (rest.contains('/')) continue;
      matching.add(
        _InMemoryQueryDocSnap(rest, Map<String, dynamic>.from(entry.value)),
      );
    }
    return _InMemoryQuerySnap(matching);
  }
}

// ignore: subtype_of_sealed_class
class _InMemoryDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _InMemoryDocRef(this.db, this.path, this.id);
  final _InMemoryFirestore db;
  @override
  final String path;
  @override
  final String id;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _InMemoryCollectionRef(db, '$path/$collectionPath');
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    db.onFirstRead?.call();
    if (db.readGate != null) {
      await db.readGate!.future;
    }
    if (db.throwUnavailableOnRead) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    final data = db.docs[path];
    return _InMemoryDocSnap(
      id,
      data == null ? null : Map<String, dynamic>.from(data),
    );
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    if (db.throwPermissionDeniedOnWrite) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    if (db.throwUnavailableOnWrite) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    db.writtenPaths.add(path);
    db.docs[path] = Map<String, dynamic>.from(data);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    if (db.throwPermissionDeniedOnWrite) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    if (db.throwUnavailableOnWrite) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    db.writtenPaths.add(path);
    final existing = db.docs[path] ?? <String, dynamic>{};
    data.forEach((k, v) {
      existing[k.toString()] = v;
    });
    db.docs[path] = existing;
  }
}

// ignore: subtype_of_sealed_class
class _InMemoryDocSnap extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _InMemoryDocSnap(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic>? _data;

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() => _data;
}

// ignore: subtype_of_sealed_class
class _InMemoryQueryDocSnap extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _InMemoryQueryDocSnap(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;

  @override
  bool get exists => true;

  @override
  Map<String, dynamic> data() => _data;
}

class _InMemoryQuerySnap extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _InMemoryQuerySnap(this.docs);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
    registerFallbackValue(OpenDatabaseOptions(version: 2));
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  _MockFirebaseUser makeUser(String uid, {String? email}) {
    final u = _MockFirebaseUser();
    when(() => u.uid).thenReturn(uid);
    when(() => u.email).thenReturn(email);
    when(() => u.isAnonymous).thenReturn(false);
    return u;
  }

  group('Phase 16.4 Offline-First Cloud Synchronization', () {
    test(
      '1-2. Offline match is queued and uploads cleanly once connectivity returns',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final profile = await localRepo.ensureActiveProfile();
        await localRepo.recordMatch(
          profileId: profile.uid,
          gameType: 'tic_tac_toe',
          mode: 'solo_ai',
          opponentName: 'Notebook AI',
          isWin: true,
          isDraw: false,
          myScore: 1,
          opponentScore: 0,
        );

        final pendingOffline = await localRepo.getPendingSyncItems();
        expect(
          pendingOffline.map((e) => e.entityType),
          containsAll([SyncEntityType.match, SyncEntityType.achievement]),
        );

        final firestore = _InMemoryFirestore();
        final auth = _MockFirebaseAuth();
        final userA = makeUser('uid-user-a', email: 'a@example.com');
        when(() => auth.currentUser).thenReturn(userA);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);

        var online = false;
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
          isOnline: () async => online,
        );

        final offlineResult = await service.syncNow();
        expect(offlineResult.status, SyncStatus.offline);
        expect(offlineResult.pendingCount, greaterThanOrEqualTo(2));

        // Connectivity recovers -> queued match, achievement, profile, and stats upload.
        online = true;
        final syncedResult = await service.syncNow();
        expect(syncedResult.status, SyncStatus.synced);
        expect(syncedResult.uploadedMatches, 1);
        expect(syncedResult.uploadedAchievements, 1);
        expect(syncedResult.pendingCount, 0);
        expect(await localRepo.getPendingSyncItems(), isEmpty);

        // Verify exact Firestore owner-scoped paths & rules-compliant fields.
        final matchPath = firestore.docs.keys.firstWhere(
          (k) => k.startsWith('users/uid-user-a/matches/'),
        );
        final matchDoc = firestore.docs[matchPath]!;
        expect(matchDoc['ownerUid'], 'uid-user-a');
        expect(matchDoc['gameType'], 'tic_tac_toe');
        expect(matchDoc['mode'], 'solo_ai');
        expect(matchDoc['status'], 'completed');
        expect(matchDoc['isWin'], isTrue);
        expect(matchDoc['isDraw'], isFalse);

        expect(
          firestore.docs.containsKey('users/uid-user-a/achievements/first_ink'),
          isTrue,
        );
        expect(
          firestore.docs.containsKey('users/uid-user-a/statistics/overall'),
          isTrue,
        );
        expect(
          firestore.docs['users/uid-user-a/statistics/overall']!['wins'],
          1,
        );
      },
    );

    test(
      '3-4-8. Duplicate/retried match upload does not duplicate records or double-count stats; failed uploads stay queued',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final profile = await localRepo.ensureActiveProfile();
        await localRepo.recordMatch(
          profileId: profile.uid,
          gameType: 'sos',
          mode: 'lan_host',
          opponentName: 'GuestBob',
          isWin: true,
          isDraw: false,
          myScore: 4,
          opponentScore: 2,
          roomId: 'room-abc:1',
        );

        final firestore = _InMemoryFirestore();
        final auth = _MockFirebaseAuth();
        final retryUser = makeUser('uid-retry');
        when(() => auth.currentUser).thenReturn(retryUser);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);

        var clockTime = DateTime(2026, 12, 13, 12, 0, 0);
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
          clock: () => clockTime,
        );

        // Fail upload -> queued items remain with retry_count & backoff.
        firestore.throwUnavailableOnWrite = true;
        final failed = await service.syncNow();
        expect(failed.status, SyncStatus.failed);
        final stillQueued = await localRepo.getPendingSyncItems();
        expect(stillQueued, isNotEmpty);
        expect(stillQueued.any((i) => i.retryCount >= 1), isTrue);

        // Recover and advance clock past backoff -> uploads once.
        firestore.throwUnavailableOnWrite = false;
        clockTime = clockTime.add(const Duration(seconds: 10));
        final firstSync = await service.syncNow(ignoreBackoff: false);
        expect(firstSync.status, SyncStatus.synced);
        expect(firstSync.uploadedMatches, 1);

        // Re-enqueue duplicate match and re-sync -> skips existing immutable doc, no double-count!
        final localMatches = await localRepo.getMatchesForProfile(profile.uid);
        await store.enqueueSyncItem(
          SyncQueueItem(
            opId: 'match:${localMatches.single.matchId}',
            entityType: SyncEntityType.match,
            entityId: localMatches.single.matchId,
            profileId: profile.uid,
            payload: localMatches.single.toLocalMap(),
            createdAtMs: clockTime.millisecondsSinceEpoch,
            updatedAtMs: clockTime.millisecondsSinceEpoch,
          ),
        );
        final secondSync = await service.syncNow();
        expect(secondSync.status, SyncStatus.synced);
        expect(secondSync.uploadedMatches, 0);

        final overall = firestore.docs['users/uid-retry/statistics/overall']!;
        expect(overall['wins'], 1);
        expect(overall['gamesPlayed'], 1);
        final afterMatches = await localRepo.getMatchesForProfile(profile.uid);
        expect(afterMatches.length, 1);
      },
    );

    test(
      '5. App restart preserves pending operations in persistent storage',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs1 = await SharedPreferences.getInstance();
        final store1 = PrefsProfileStore(prefs1);
        final repo1 = LocalProfileRepository(
          store1,
          enableCloudSyncQueue: true,
        );

        final p = await repo1.ensureActiveProfile();
        await repo1.recordMatch(
          profileId: p.uid,
          gameType: 'dots_and_boxes',
          mode: 'pass_and_play',
          opponentName: 'Player 2',
          isWin: false,
          isDraw: true,
          myScore: 2,
          opponentScore: 2,
        );
        final queuedBeforeRestart = await repo1.getPendingSyncItems();
        expect(queuedBeforeRestart, isNotEmpty);
        repo1.dispose();

        // Simulate cold restart reading from the same SharedPreferences backing.
        final prefs2 = await SharedPreferences.getInstance();
        final store2 = PrefsProfileStore(prefs2);
        final repo2 = LocalProfileRepository(
          store2,
          enableCloudSyncQueue: true,
        );
        addTearDown(repo2.dispose);

        final queuedAfterRestart = await repo2.getPendingSyncItems();
        expect(queuedAfterRestart.length, queuedBeforeRestart.length);
        expect(
          queuedAfterRestart.map((e) => e.opId).toSet(),
          queuedBeforeRestart.map((e) => e.opId).toSet(),
        );
      },
    );

    test(
      '6-7. Profile synchronization preserves existing cloud data and merges achievements via union',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final localProfile = await localRepo.ensureActiveProfile();
        // Unlock one achievement locally via a local match (Hangman -> first_ink + wordsmith).
        await localRepo.recordMatch(
          profileId: localProfile.uid,
          gameType: 'hangman',
          mode: 'solo_ai',
          opponentName: 'Notebook AI',
          isWin: true,
          isDraw: false,
          myScore: 1,
          opponentScore: 0,
        );

        final firestore = _InMemoryFirestore();
        final cloudTime = DateTime(2026, 12, 13, 14, 0);
        // Pre-existing richer cloud profile + cloud match + cloud-only achievements.
        firestore.docs['users/uid-merge'] = {
          'uid': 'uid-merge',
          'username': 'CloudChampion',
          'displayName': 'CloudChampion',
          'friendCode': 'NB-CHAMP1',
          'avatarId': 'crown',
          'xp': 600,
          'level': 4,
          'updatedAt': Timestamp.fromDate(cloudTime),
        };
        firestore.docs['users/uid-merge/matches/cloud-match-1'] = {
          'ownerUid': 'uid-merge',
          'matchId': 'cloud-match-1',
          'gameType': 'battleship',
          'mode': 'lan_client',
          'status': 'completed',
          'opponentName': 'CaptainBob',
          'myScore': 5,
          'opponentScore': 1,
          'isWin': true,
          'isDraw': false,
          'playedAt': Timestamp.fromDate(DateTime(2026, 12, 12, 9, 0)),
        };
        firestore.docs['users/uid-merge/achievements/admiral'] = {
          'ownerUid': 'uid-merge',
          'achievementId': 'admiral',
          'unlockedAt': Timestamp.fromDate(DateTime(2026, 12, 12, 9, 0)),
        };
        firestore.docs['users/uid-merge/achievements/five_wins'] = {
          'ownerUid': 'uid-merge',
          'achievementId': 'five_wins',
          'unlockedAt': Timestamp.fromDate(DateTime(2026, 12, 12, 9, 5)),
        };

        final auth = _MockFirebaseAuth();
        final mergeUser = makeUser('uid-merge');
        when(() => auth.currentUser).thenReturn(mergeUser);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
          clock: () => DateTime(2026, 12, 13, 13, 0),
        );

        final res = await service.syncNow();
        expect(res.status, SyncStatus.synced);
        expect(res.downloadedMatches, 1);
        expect(res.downloadedAchievements, 2);

        final updatedLocal = await localRepo.getActiveProfile();
        expect(updatedLocal, isNotNull);
        // Preserved cloud metadata (cloud updatedAt > local default) & cloud friendCode.
        expect(updatedLocal!.username, 'CloudChampion');
        expect(updatedLocal.avatarId, 'crown');
        expect(updatedLocal.friendCode, 'NB-CHAMP1');
        // Derived progression from 2 wins (100) + 4 achievements (50+80+100+120 = 350) = 450 XP, level 3
        // (never double-counted, never reset to stale 0).
        expect(updatedLocal.xp, 450);
        expect(updatedLocal.stats.wins, 2);
        expect(updatedLocal.stats.gamesPlayed, 2);

        // Union of achievements in both local and cloud!
        final localAch = await store.getUnlockedAchievements(localProfile.uid);
        expect(
          localAch,
          containsAll(['first_ink', 'wordsmith', 'admiral', 'five_wins']),
        );
        expect(
          firestore.docs.containsKey('users/uid-merge/achievements/wordsmith'),
          isTrue,
        );
      },
    );

    test(
      '9-10-11. Unauthenticated users cannot sync, User A cannot write to User B path, Firebase-disabled stays local-only',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);

        // 11. Firebase disabled -> no queue items created.
        final disabledRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: false,
        );
        addTearDown(disabledRepo.dispose);
        final p = await disabledRepo.ensureActiveProfile();
        await disabledRepo.recordMatch(
          profileId: p.uid,
          gameType: 'npat',
          mode: 'pass_and_play',
          opponentName: 'Player 2',
          isWin: true,
          isDraw: false,
          myScore: 30,
          opponentScore: 20,
        );
        expect(await disabledRepo.getPendingSyncItems(), isEmpty);

        final disabledService = CloudSyncService(
          localRepo: disabledRepo,
          cloudRepo: null,
          firebaseEnabled: false,
        );
        expect((await disabledService.syncNow()).status, SyncStatus.disabled);

        // 9. Unauthenticated user -> CloudSyncRepository throws StateError, service stops cleanly.
        final firestore = _InMemoryFirestore();
        final auth = _MockFirebaseAuth();
        when(() => auth.currentUser).thenReturn(null);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);
        await expectLater(
          () => cloudRepo.fetchCloudBundle(localProfileId: p.uid),
          throwsStateError,
        );
        final unauthService = CloudSyncService(
          localRepo: disabledRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
        );
        final unauthRes = await unauthService.syncNow();
        expect(unauthRes.status, SyncStatus.idle);
        expect(firestore.writtenPaths, isEmpty);

        // 10. User A signed in with local profile ID `'user-b-local'` still writes ONLY to users/user-a/...
        final userA = makeUser('user-a');
        when(() => auth.currentUser).thenReturn(userA);
        final matches = await disabledRepo.getMatchesForProfile(p.uid);
        await cloudRepo.uploadMatch(
          matches.single,
          localProfileId: 'user-b-spoof',
          knownCloudMatchIds: <String>{},
        );
        expect(
          firestore.writtenPaths.every(
            (path) => path.startsWith('users/user-a/'),
          ),
          isTrue,
        );
        expect(
          firestore.writtenPaths.any((path) => path.contains('user-b')),
          isFalse,
        );
      },
    );

    test(
      '12-14. Concurrent syncs are serialized and sign-out mid-sync prevents cross-account data leaks',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);
        final p = await localRepo.ensureActiveProfile();
        await localRepo.recordMatch(
          profileId: p.uid,
          gameType: 'tic_tac_toe',
          mode: 'solo_ai',
          opponentName: 'Notebook AI',
          isWin: true,
          isDraw: false,
          myScore: 1,
          opponentScore: 0,
        );

        final firestore = _InMemoryFirestore();
        final gate = Completer<void>();
        firestore.readGate = gate;

        final auth = _MockFirebaseAuth();
        final acct1 = makeUser('uid-account-1');
        when(() => auth.currentUser).thenReturn(acct1);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
        );

        // Start two concurrent syncs; sign out while fetch is paused on gate.
        final f1 = service.syncNow();
        final f2 = service.syncNow();
        expect(identical(f1, f2), isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 10));
        when(() => auth.currentUser).thenReturn(null); // Sign out mid-sync!
        gate.complete();

        final res = await f1;
        expect(res.status, anyOf(SyncStatus.idle, SyncStatus.pendingChanges));
        // Zero writes occurred after sign-out; pending ops stayed safely queued!
        expect(firestore.writtenPaths, isEmpty);
        expect(await localRepo.getPendingSyncItems(), isNotEmpty);
      },
    );

    test(
      '13. Platform-neutral sync modules do not import dart:io or sqflite and SQLite v1->v2 migration adds sync_queue non-destructively',
      () async {
        for (final relPath in const [
          'lib/features/profile/domain/sync_models.dart',
          'lib/features/profile/data/sync_conflict_resolver.dart',
          'lib/features/profile/data/cloud_sync_repository.dart',
          'lib/features/profile/data/cloud_sync_service.dart',
          'lib/features/profile/data/local_profile_store_contract.dart',
          'lib/features/profile/presentation/profile_providers.dart',
          'lib/features/profile/presentation/sync_status_card.dart',
        ]) {
          final src = File(relPath).readAsStringSync();
          expect(
            src,
            isNot(contains("import 'dart:io'")),
            reason: '$relPath must remain platform-neutral (no dart:io)',
          );
          expect(
            src,
            isNot(contains("import 'package:sqflite")),
            reason: '$relPath must remain platform-neutral (no sqflite)',
          );
        }

        // Verify SQLite v1 -> v2 upgrade executes CREATE TABLE IF NOT EXISTS sync_queue.
        final factory = _MockDatabaseFactory();
        final db = _MockDatabase();
        OpenDatabaseOptions? capturedOptions;
        final executedSql = <String>[];

        when(
          () => factory.getDatabasesPath(),
        ).thenAnswer((_) async => '/tmp/db');
        when(
          () => factory.openDatabase(any(), options: any(named: 'options')),
        ).thenAnswer((inv) async {
          capturedOptions = inv.namedArguments[#options] as OpenDatabaseOptions;
          return db;
        });
        when(() => db.isOpen).thenReturn(true);
        when(() => db.execute(any())).thenAnswer((inv) async {
          executedSql.add(inv.positionalArguments[0] as String);
        });
        when(
          () => db.query(
            'sync_queue',
            where: any(named: 'where'),
            whereArgs: any(named: 'whereArgs'),
            orderBy: any(named: 'orderBy'),
            limit: any(named: 'limit'),
          ),
        ).thenAnswer((_) async => const []);

        final sqliteStore = SqfliteProfileStore(factory: factory);
        await sqliteStore.getPendingSyncItems();
        expect(capturedOptions?.version, 2);

        executedSql.clear();
        await capturedOptions!.onUpgrade!(db, 1, 2);
        expect(
          executedSql.any(
            (sql) => sql.contains('CREATE TABLE IF NOT EXISTS sync_queue'),
          ),
          isTrue,
        );
        expect(
          executedSql.any((sql) => sql.toUpperCase().contains('DROP TABLE')),
          isFalse,
        );
      },
    );

    testWidgets(
      'CloudSyncStatusCard shows accurate states and triggers manual Sync Now',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'nb_sound_enabled': false,
          'nb_haptics_enabled': false,
        });
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final p = await localRepo.ensureActiveProfile();
        await localRepo.recordMatch(
          profileId: p.uid,
          gameType: 'tic_tac_toe',
          mode: 'solo_ai',
          opponentName: 'Notebook AI',
          isWin: true,
          isDraw: false,
          myScore: 1,
          opponentScore: 0,
        );

        final firestore = _InMemoryFirestore();
        final auth = _MockFirebaseAuth();
        final uiSyncUser = makeUser('uid-ui-sync');
        when(() => auth.currentUser).thenReturn(uiSyncUser);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);

        var isOnline = false;
        final syncService = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
          isOnline: () async => isOnline,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localProfileStoreProvider.overrideWithValue(store),
              localProfileRepositoryProvider.overrideWithValue(localRepo),
              firebaseStatusProvider.overrideWithValue(
                const FirebaseBootstrapResult(
                  initialized: true,
                  usingEmulator: false,
                ),
              ),
              authStateProvider.overrideWith(
                (_) => Stream.value(const AppUser(uid: 'uid-ui-sync')),
              ),
              cloudSyncRepositoryProvider.overrideWithValue(cloudRepo),
              cloudSyncServiceProvider.overrideWithValue(syncService),
            ],
            child: MaterialApp(
              theme: NotebookTheme.light(),
              home: const Scaffold(body: Center(child: CloudSyncStatusCard())),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // Initially offline -> must NOT show fake "Synced"!
        expect(find.text('Offline'), findsOneWidget);
        expect(find.text('Synced'), findsNothing);

        // Connectivity recovers & user taps Sync Now -> shows Synced!
        isOnline = true;
        await tester.tap(find.text('Sync Now'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Synced'), findsOneWidget);
      },
    );

    test(
      'Data Integrity: Distinct matches sharing a roomId are never collapsed and timestamps are preserved',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final localProfile = await localRepo.ensureActiveProfile();
        final localTime = DateTime(2026, 12, 10, 14, 0);
        final localMatch = MatchSummary(
          matchId: 'match-local-shared-room',
          roomId: 'shared-room-code',
          gameType: 'tic_tac_toe',
          mode: 'lan_host',
          participants: [localProfile.uid, 'opponent'],
          status: 'completed',
          scores: {localProfile.uid: 1, 'opponent': 0},
          winnerUid: localProfile.uid,
          isDraw: false,
          playerNames: const {'opponent': 'GuestBob'},
          createdAt: localTime,
          completedAt: localTime,
        );
        await store.insertMatch(localProfile.uid, localMatch);

        final firestore = _InMemoryFirestore();
        final cloudTime = DateTime(2026, 12, 11, 18, 30);
        firestore.docs['users/uid-room-reuse/matches/match-cloud-shared-room'] =
            {
              'ownerUid': 'uid-room-reuse',
              'matchId': 'match-cloud-shared-room',
              'roomId': 'shared-room-code',
              'gameType': 'sos',
              'mode': 'lan_client',
              'status': 'completed',
              'opponentName': 'HostAlice',
              'myScore': 3,
              'opponentScore': 1,
              'isWin': true,
              'isDraw': false,
              'playedAt': Timestamp.fromDate(cloudTime),
            };

        final auth = _MockFirebaseAuth();
        final roomUser = makeUser('uid-room-reuse');
        when(() => auth.currentUser).thenReturn(roomUser);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
        );

        final first = await service.syncNow();
        expect(first.status, SyncStatus.synced);
        expect(first.uploadedMatches, 1);
        expect(first.downloadedMatches, 1);

        // Re-syncing must not duplicate either match or double-count stats.
        final second = await service.syncNow();
        expect(second.status, SyncStatus.synced);
        expect(second.uploadedMatches, 0);
        expect(second.downloadedMatches, 0);

        final allLocal = await localRepo.getMatchesForProfile(localProfile.uid);
        expect(allLocal.length, 2);
        expect(allLocal.map((m) => m.matchId).toSet(), {
          'match-local-shared-room',
          'match-cloud-shared-room',
        });
        expect(
          allLocal
              .firstWhere((m) => m.matchId == 'match-local-shared-room')
              .completedAt,
          localTime,
        );
        expect(
          allLocal
              .firstWhere((m) => m.matchId == 'match-cloud-shared-room')
              .completedAt,
          cloudTime,
        );

        final statsDoc =
            firestore.docs['users/uid-room-reuse/statistics/overall']!;
        expect(statsDoc['gamesPlayed'], 2);
        expect(statsDoc['wins'], 2);
      },
    );

    test(
      'Data Integrity: deriveStats handles all 6 games, excludes incomplete/empty matches, and keeps counts consistent',
      () {
        const localUid = 'p1';
        final validSix = [
          const MatchSummary(
            matchId: 'g1',
            roomId: '',
            gameType: 'tic_tac_toe',
            mode: 'solo_ai',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {localUid: 1, 'opponent': 0},
            winnerUid: localUid,
          ),
          const MatchSummary(
            matchId: 'g2',
            roomId: '',
            gameType: 'sos',
            mode: 'pass_and_play',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {localUid: 2, 'opponent': 2},
            isDraw: true,
          ),
          const MatchSummary(
            matchId: 'g3',
            roomId: '',
            gameType: 'dots_and_boxes',
            mode: 'lan_host',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {localUid: 1, 'opponent': 3},
            winnerUid: 'opponent',
          ),
          const MatchSummary(
            matchId: 'g4',
            roomId: '',
            gameType: 'hangman',
            mode: 'solo_ai',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {localUid: 1, 'opponent': 0},
            winnerUid: localUid,
          ),
          const MatchSummary(
            matchId: 'g5',
            roomId: '',
            gameType: 'npat',
            mode: 'lan_client',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {localUid: 25, 'opponent': 10},
            winnerUid: localUid,
          ),
          const MatchSummary(
            matchId: 'g6',
            roomId: '',
            gameType: 'battleship',
            mode: 'pass_and_play',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {localUid: 0, 'opponent': 4},
            winnerUid: 'opponent',
          ),
        ];

        final invalidAndDuplicate = [
          ...validSix,
          validSix.first, // Duplicate matchId
          const MatchSummary(
            matchId: 'incomplete-1',
            roomId: '',
            gameType: 'tic_tac_toe',
            mode: 'solo_ai',
            participants: [localUid, 'opponent'],
            status: 'active',
            scores: {},
          ),
          const MatchSummary(
            matchId: '',
            roomId: '',
            gameType: 'sos',
            mode: 'solo_ai',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {},
          ),
          const MatchSummary(
            matchId: 'empty-game-type',
            roomId: '',
            gameType: '',
            mode: 'solo_ai',
            participants: [localUid, 'opponent'],
            status: 'completed',
            scores: {},
          ),
        ];

        final merged = SyncConflictResolver.mergeMatches(
          localMatches: invalidAndDuplicate,
          cloudMatches: const [],
        );
        expect(merged.length, 6);

        final stats = SyncConflictResolver.deriveStats(
          uniqueCompletedMatches: invalidAndDuplicate,
          localProfileId: localUid,
        );
        expect(stats.gamesPlayed, 6);
        expect(stats.wins, 3);
        expect(stats.losses, 2);
        expect(stats.draws, 1);
        expect(stats.wins + stats.losses + stats.draws, stats.gamesPlayed);
        expect(stats.perGame.keys, hasLength(6));
      },
    );

    test(
      'Data Integrity: Explicit pre-login local profile survives fresh empty cloud auth bootstrap doc',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        // User explicitly creates custom offline handle BEFORE signing in.
        await localRepo.createProfile(
          username: 'CustomLocalAce',
          avatarId: 'ink',
        );

        final firestore = _InMemoryFirestore();
        // Fresh auth bootstrap root doc created slightly later with default handle & 0 matches.
        firestore.docs['users/uid-fresh-auth'] = {
          'uid': 'uid-fresh-auth',
          'username': 'Scholar_uid-f',
          'displayName': 'Scholar_uid-f',
          'friendCode': 'NB-FRESH1',
          'avatarId': 'pen',
          'xp': 0,
          'level': 1,
          'updatedAt': Timestamp.fromDate(
            DateTime.now().add(const Duration(minutes: 5)),
          ),
        };

        final auth = _MockFirebaseAuth();
        final freshUser = makeUser('uid-fresh-auth');
        when(() => auth.currentUser).thenReturn(freshUser);
        final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
        );

        final res = await service.syncNow();
        expect(res.status, SyncStatus.synced);

        final after = await localRepo.getActiveProfile();
        expect(after?.username, 'CustomLocalAce');
        expect(after?.avatarId, 'ink');
        expect(
          firestore.docs['users/uid-fresh-auth']?['username'],
          'CustomLocalAce',
        );
      },
    );

    testWidgets('App resume triggers queued cloud sync without manual Sync Now', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);
      final localRepo = LocalProfileRepository(
        store,
        enableCloudSyncQueue: true,
      );
      addTearDown(localRepo.dispose);

      final profile = await localRepo.ensureActiveProfile();
      await localRepo.recordMatch(
        profileId: profile.uid,
        gameType: 'tic_tac_toe',
        mode: 'solo_ai',
        opponentName: 'Notebook AI',
        isWin: true,
        isDraw: false,
        myScore: 1,
        opponentScore: 0,
      );
      expect(await localRepo.getPendingSyncItems(), isNotEmpty);

      final firestore = _InMemoryFirestore();
      final auth = _MockFirebaseAuth();
      final resumeUser = makeUser('uid-resume');
      when(() => auth.currentUser).thenReturn(resumeUser);
      final cloudRepo = CloudSyncRepository(firestore: firestore, auth: auth);

      var online = false;
      final syncService = CloudSyncService(
        localRepo: localRepo,
        cloudRepo: cloudRepo,
        firebaseEnabled: true,
        isOnline: () async => online,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localProfileStoreProvider.overrideWithValue(store),
            localProfileRepositoryProvider.overrideWithValue(localRepo),
            firebaseStatusProvider.overrideWithValue(
              const FirebaseBootstrapResult(
                initialized: true,
                usingEmulator: false,
              ),
            ),
            authStateProvider.overrideWith(
              (_) => Stream.value(const AppUser(uid: 'uid-resume')),
            ),
            profileRepositoryProvider.overrideWithValue(null),
            cloudSyncRepositoryProvider.overrideWithValue(cloudRepo),
            cloudSyncServiceProvider.overrideWithValue(syncService),
          ],
          child: const NotebookClubApp(allowFontFetching: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // Initial auth-triggered sync ran offline: queue intact, nothing uploaded.
      expect(await localRepo.getPendingSyncItems(), isNotEmpty);
      expect(firestore.writtenPaths, isEmpty);

      // Connectivity returns and the app resumes: queued changes sync
      // automatically, without tapping Sync Now.
      online = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(await localRepo.getPendingSyncItems(), isEmpty);
      expect(
        firestore.docs.keys.any(
          (k) => k.startsWith('users/uid-resume/matches/'),
        ),
        isTrue,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotebookClubApp)),
      );
      expect(
        container.read(cloudSyncControllerProvider).status,
        SyncStatus.synced,
      );
    });

    test(
      '17.7. Failed upload schedules bounded backoff; item retries after due time',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final profile = await localRepo.ensureActiveProfile();
        await localRepo.recordMatch(
          profileId: profile.uid,
          gameType: 'tic_tac_toe',
          mode: 'solo_ai',
          opponentName: 'Notebook AI',
          isWin: true,
          isDraw: false,
          myScore: 1,
          opponentScore: 0,
        );

        final firestore = _InMemoryFirestore();
        final auth = _MockFirebaseAuth();
        final user = makeUser('uid-backoff', email: 'b@example.com');
        when(() => auth.currentUser).thenReturn(user);
        final cloudRepo = CloudSyncRepository(
          firestore: firestore,
          auth: auth,
        );

        var now = DateTime.utc(2026, 1, 1, 12);
        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
          isOnline: () async => true,
          clock: () => now,
        );

        // First attempt fails (writes unavailable): the match item stays
        // queued with retryCount=1 and a 2s backoff from the injected clock.
        firestore.throwUnavailableOnWrite = true;
        final first = await service.syncNow(ignoreBackoff: false);
        expect(first.status, SyncStatus.failed);

        final afterFirst = await localRepo.getPendingSyncItems();
        final matchItem = afterFirst.firstWhere(
          (i) => i.entityType == SyncEntityType.match,
        );
        expect(matchItem.retryCount, 1);
        expect(matchItem.nextRetryAtMs, now.millisecondsSinceEpoch + 2000);
        expect(matchItem.lastError, contains('Network unavailable'));
        expect(firestore.docs, isEmpty);

        // Writes recover; once the backoff is due the retry drains.
        firestore.throwUnavailableOnWrite = false;
        now = now.add(const Duration(milliseconds: 2001));
        final retried = await service.syncNow(ignoreBackoff: false);
        expect(retried.status, SyncStatus.synced);
        expect(await localRepo.getPendingSyncItems(), isEmpty);
        expect(
          firestore.docs.keys.any(
            (k) => k.startsWith('users/uid-backoff/matches/'),
          ),
          isTrue,
        );
      },
    );

    test(
      '17.7. Permission-denied uploads stay queued with a friendly denial message',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);
        final localRepo = LocalProfileRepository(
          store,
          enableCloudSyncQueue: true,
        );
        addTearDown(localRepo.dispose);

        final profile = await localRepo.ensureActiveProfile();
        await localRepo.recordMatch(
          profileId: profile.uid,
          gameType: 'tic_tac_toe',
          mode: 'solo_ai',
          opponentName: 'Notebook AI',
          isWin: true,
          isDraw: false,
          myScore: 1,
          opponentScore: 0,
        );

        final firestore = _InMemoryFirestore();
        final auth = _MockFirebaseAuth();
        final user = makeUser('uid-denied', email: 'd@example.com');
        when(() => auth.currentUser).thenReturn(user);
        final cloudRepo = CloudSyncRepository(
          firestore: firestore,
          auth: auth,
        );

        final service = CloudSyncService(
          localRepo: localRepo,
          cloudRepo: cloudRepo,
          firebaseEnabled: true,
          isOnline: () async => true,
        );

        firestore.throwPermissionDeniedOnWrite = true;
        final result = await service.syncNow();
        expect(result.status, SyncStatus.failed);
        expect(
          result.errorMessage,
          'Cloud sync denied by account permissions.',
        );

        // Nothing was dropped or written: every item remains queued for
        // a later retry once permissions are fixed.
        final pending = await localRepo.getPendingSyncItems();
        expect(pending, isNotEmpty);
        expect(pending.every((i) => i.retryCount >= 1), isTrue);
        expect(firestore.docs, isEmpty);

        firestore.throwPermissionDeniedOnWrite = false;
        final recovered = await service.syncNow();
        expect(recovered.status, SyncStatus.synced);
        expect(await localRepo.getPendingSyncItems(), isEmpty);
      },
    );
  });
}
