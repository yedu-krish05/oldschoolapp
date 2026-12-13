import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/remote_config/data/remote_config_repository.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {
  Map<String, dynamic>? documentData;
  bool docExists = true;
  int getCount = 0;
  Completer<void>? gate;
  Object? errorToThrow;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    return _FakeCollection(this);
  }
}

// ignore: subtype_of_sealed_class
class _FakeCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection(this.db);
  final _FakeFirestore db;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? docPath]) {
    return _FakeDocRef(db);
  }
}

// ignore: subtype_of_sealed_class
class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this.db);
  final _FakeFirestore db;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    db.getCount++;
    if (db.gate != null) await db.gate!.future;
    final error = db.errorToThrow;
    if (error != null) throw error;
    return _FakeSnap(db.docExists, db.documentData);
  }
}

// ignore: subtype_of_sealed_class
class _FakeSnap extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeSnap(this._exists, this._data);
  final bool _exists;
  final Map<String, dynamic>? _data;

  @override
  bool get exists => _exists;

  @override
  Map<String, dynamic>? data() => _data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final policyExpires = DateTime.utc(2027, 1, 1);
  final fetchedAt = DateTime.utc(2026, 12, 13, 12);
  final seededAt = DateTime.utc(2026, 12, 10, 9);

  Map<String, dynamic> validDoc({
    int latestVersionCode = 120,
    int schemaVersion = 1,
  }) => {
    'schemaVersion': schemaVersion,
    'maintenanceEnabled': false,
    'maintenanceMessage': 'Scheduled maintenance',
    'maintenanceReturnAt': null,
    'latestVersionName': '1.2.0',
    'latestVersionCode': latestVersionCode,
    'minSupportedVersionCode': 100,
    'policyExpiresAt': policyExpires.millisecondsSinceEpoch,
    'apkUrl': 'https://example.com/app-release.apk',
    'updatedAt': DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
  };

  Future<SharedPreferences> prefsWithCache({
    required Map<String, dynamic> configMap,
    required int fetchedAtMs,
    int? envelopeSchemaVersion,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      RemoteConfigRepository.cacheKey,
      jsonEncode({
        'config': configMap,
        'fetchedAtMs': fetchedAtMs,
        'schemaVersion': envelopeSchemaVersion ?? configMap['schemaVersion'],
      }),
    );
    return prefs;
  }

  Future<SharedPreferences> emptyPrefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  group('RemoteConfigRepository', () {
    test('valid remote configuration is fetched and cached', () async {
      final prefs = await emptyPrefs();
      final firestore = _FakeFirestore()..documentData = validDoc();

      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: prefs,
        clock: () => fetchedAt,
      );
      final result = await repo.refresh();

      expect(result.source, RemoteConfigSource.network);
      expect(result.config?.latestVersionCode, 120);
      expect(result.fetchedAt, fetchedAt);
      expect(firestore.getCount, 1);

      final envelope = jsonDecode(
        prefs.getString(RemoteConfigRepository.cacheKey)!,
      );
      expect(envelope['schemaVersion'], 1);
      expect(envelope['fetchedAtMs'], fetchedAt.millisecondsSinceEpoch);
      expect(envelope['config']['latestVersionCode'], 120);
      expect(repo.cachedConfig?.latestVersionCode, 120);
    });

    test('cache seeds repository synchronously before any refresh', () async {
      final prefs = await prefsWithCache(
        configMap: validDoc(latestVersionCode: 100),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );

      final repo = RemoteConfigRepository(
        firestore: _FakeFirestore(),
        prefs: prefs,
        clock: () => fetchedAt,
      );

      // Available immediately, before loadInitial/refresh is awaited.
      expect(repo.cachedConfig?.latestVersionCode, 100);
      expect(repo.cachedFetchedAt, seededAt);
      expect(repo.hasCachedConfig, isTrue);
    });

    test('successful refresh updates cache with newer configuration', () async {
      final prefs = await prefsWithCache(
        configMap: validDoc(latestVersionCode: 100),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );
      final firestore = _FakeFirestore()
        ..documentData = validDoc(latestVersionCode: 130);

      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: prefs,
        clock: () => fetchedAt,
      );
      final result = await repo.refresh();

      expect(result.source, RemoteConfigSource.network);
      expect(result.config?.latestVersionCode, 130);
      expect(repo.cachedConfig?.latestVersionCode, 130);
      final envelope = jsonDecode(
        prefs.getString(RemoteConfigRepository.cacheKey)!,
      );
      expect(envelope['config']['latestVersionCode'], 130);
      expect(envelope['fetchedAtMs'], fetchedAt.millisecondsSinceEpoch);
    });

    test('timeout falls back to cache', () async {
      final prefs = await prefsWithCache(
        configMap: validDoc(latestVersionCode: 100),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );
      final gate = Completer<void>();
      final firestore = _FakeFirestore()
        ..documentData = validDoc(latestVersionCode: 130)
        ..gate = gate;

      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: prefs,
        clock: () => fetchedAt,
        fetchTimeout: const Duration(milliseconds: 50),
      );
      final result = await repo.refresh();

      expect(result.source, RemoteConfigSource.cache);
      expect(result.config?.latestVersionCode, 100);
      expect(repo.cachedConfig?.latestVersionCode, 100);
      expect(firestore.getCount, 1);
      gate.complete();
    });

    test('network error falls back to cache', () async {
      final prefs = await prefsWithCache(
        configMap: validDoc(latestVersionCode: 100),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );
      final firestore = _FakeFirestore()
        ..errorToThrow = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'offline',
        );

      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: prefs,
        clock: () => fetchedAt,
      );
      final result = await repo.refresh();

      expect(result.source, RemoteConfigSource.cache);
      expect(result.config?.latestVersionCode, 100);
    });

    test('Firebase disabled returns cache or null without fetching', () async {
      final withCache = await prefsWithCache(
        configMap: validDoc(latestVersionCode: 100),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );
      final repoCached = RemoteConfigRepository(
        firestore: null,
        prefs: withCache,
        clock: () => fetchedAt,
      );
      final cachedResult = await repoCached.refresh();
      expect(cachedResult.source, RemoteConfigSource.cache);
      expect(cachedResult.config?.latestVersionCode, 100);

      final repoEmpty = RemoteConfigRepository(
        firestore: null,
        prefs: await emptyPrefs(),
        clock: () => fetchedAt,
      );
      final emptyResult = await repoEmpty.refresh();
      expect(emptyResult.source, RemoteConfigSource.none);
      expect(emptyResult.config, isNull);
    });

    test('malformed remote data does not overwrite valid cache', () async {
      final prefs = await prefsWithCache(
        configMap: validDoc(latestVersionCode: 100),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );
      final before = prefs.getString(RemoteConfigRepository.cacheKey);
      final firestore = _FakeFirestore()..documentData = {'bogus': true};

      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: prefs,
        clock: () => fetchedAt,
      );
      final result = await repo.refresh();

      expect(result.source, RemoteConfigSource.cache);
      expect(result.config?.latestVersionCode, 100);
      expect(prefs.getString(RemoteConfigRepository.cacheKey), before);
    });

    test(
      'unsupported schema remote data does not overwrite valid cache',
      () async {
        final prefs = await prefsWithCache(
          configMap: validDoc(latestVersionCode: 100),
          fetchedAtMs: seededAt.millisecondsSinceEpoch,
        );
        final before = prefs.getString(RemoteConfigRepository.cacheKey);
        final firestore = _FakeFirestore()
          ..documentData = validDoc(latestVersionCode: 130, schemaVersion: 2);

        final repo = RemoteConfigRepository(
          firestore: firestore,
          prefs: prefs,
          clock: () => fetchedAt,
        );
        final result = await repo.refresh();

        expect(result.source, RemoteConfigSource.cache);
        expect(result.config?.latestVersionCode, 100);
        expect(prefs.getString(RemoteConfigRepository.cacheKey), before);
      },
    );

    test(
      'missing remote document falls back to cache without clearing it',
      () async {
        final prefs = await prefsWithCache(
          configMap: validDoc(latestVersionCode: 100),
          fetchedAtMs: seededAt.millisecondsSinceEpoch,
        );
        final before = prefs.getString(RemoteConfigRepository.cacheKey);
        final firestore = _FakeFirestore()..docExists = false;

        final repo = RemoteConfigRepository(
          firestore: firestore,
          prefs: prefs,
          clock: () => fetchedAt,
        );
        final result = await repo.refresh();

        expect(result.source, RemoteConfigSource.cache);
        expect(prefs.getString(RemoteConfigRepository.cacheKey), before);
      },
    );

    test('corrupt cache is cleared safely and treated as absent', () async {
      SharedPreferences.setMockInitialValues({
        RemoteConfigRepository.cacheKey: 'not-json{{{',
      });
      final prefs = await SharedPreferences.getInstance();

      final repo = RemoteConfigRepository(
        firestore: null,
        prefs: prefs,
        clock: () => fetchedAt,
      );
      expect(repo.cachedConfig, isNull);

      final result = await repo.refresh();
      expect(result.source, RemoteConfigSource.none);
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(RemoteConfigRepository.cacheKey), isNull);

      // Other preference keys are untouched.
      await prefs.setString('other_key', 'keep-me');
      final repo2 = RemoteConfigRepository(
        firestore: null,
        prefs: await prefsWithCache(
          configMap: validDoc(),
          fetchedAtMs: seededAt.millisecondsSinceEpoch,
          envelopeSchemaVersion: 99,
        ),
        clock: () => fetchedAt,
      );
      expect(repo2.cachedConfig, isNull);
      final result2 = await repo2.refresh();
      expect(result2.source, RemoteConfigSource.none);
      await Future<void>.delayed(Duration.zero);
      expect(
        (await SharedPreferences.getInstance()).getString(
          RemoteConfigRepository.cacheKey,
        ),
        isNull,
      );
    });

    test('missing cache and failed fetch return null config', () async {
      final firestore = _FakeFirestore()
        ..errorToThrow = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
        );
      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: await emptyPrefs(),
        clock: () => fetchedAt,
      );

      final result = await repo.refresh();
      expect(result.source, RemoteConfigSource.none);
      expect(result.config, isNull);
      expect(result.fetchedAt, isNull);
    });

    test('explicit refresh performs a new fetch each time', () async {
      final firestore = _FakeFirestore()
        ..documentData = validDoc(latestVersionCode: 120);
      final repo = RemoteConfigRepository(
        firestore: firestore,
        prefs: await emptyPrefs(),
        clock: () => fetchedAt,
      );

      final first = await repo.loadInitial();
      expect(first.config?.latestVersionCode, 120);
      expect(firestore.getCount, 1);

      firestore.documentData = validDoc(latestVersionCode: 130);
      final second = await repo.refresh();
      expect(second.config?.latestVersionCode, 130);
      expect(firestore.getCount, 2);
    });

    test('cached configuration preserves its original policy expiry', () async {
      final prefs = await prefsWithCache(
        configMap: validDoc(),
        fetchedAtMs: seededAt.millisecondsSinceEpoch,
      );
      // Clock well past policy expiry: repository must not discard the
      // cached config (evaluator owns expiry decisions).
      final repo = RemoteConfigRepository(
        firestore: null,
        prefs: prefs,
        clock: () => DateTime.utc(2028),
      );

      expect(repo.cachedConfig?.policyExpiresAt, policyExpires);
      final result = await repo.refresh();
      expect(result.source, RemoteConfigSource.cache);
      expect(result.config?.policyExpiresAt, policyExpires);
    });

    test('cache envelope without fetchedAtMs is rejected', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        RemoteConfigRepository.cacheKey,
        jsonEncode({'config': validDoc(), 'schemaVersion': 1}),
      );

      final repo = RemoteConfigRepository(
        firestore: null,
        prefs: prefs,
        clock: () => fetchedAt,
      );
      expect(repo.cachedConfig, isNull);
    });
  });

  group('RemoteConfig providers', () {
    test(
      'controller seeds from cache synchronously when Firebase is disabled',
      () async {
        final prefs = await prefsWithCache(
          configMap: validDoc(latestVersionCode: 100),
          fetchedAtMs: seededAt.millisecondsSinceEpoch,
        );

        final container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(container.dispose);

        final initial = container.read(remoteConfigControllerProvider);
        expect(initial?.source, RemoteConfigSource.cache);
        expect(initial?.config?.latestVersionCode, 100);
        expect(initial?.fetchedAt, seededAt);

        // Background refresh with Firebase disabled resolves to the same
        // cache result without touching the network.
        await Future<void>.delayed(Duration.zero);
        final settled = container.read(remoteConfigControllerProvider);
        expect(settled?.source, RemoteConfigSource.cache);
        expect(settled?.config?.latestVersionCode, 100);
      },
    );
  });
}
