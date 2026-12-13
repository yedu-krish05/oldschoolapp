import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/features/remote_config/data/installed_version_source.dart';
import 'package:the_notebook_club/features/remote_config/data/remote_config_repository.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {
  Map<String, dynamic>? documentData;
  bool docExists = true;
  int getCount = 0;
  Completer<void>? gate;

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

class _FakeVersionSource implements InstalledVersionSource {
  _FakeVersionSource({this.code = 20, this.error});

  int? code;
  String name = '2.0.0';
  Object? error;
  Completer<void>? gate;
  int codeCalls = 0;

  @override
  Future<int?> loadVersionCode() async {
    codeCalls++;
    if (gate != null) await gate!.future;
    final e = error;
    if (e != null) throw e;
    return code;
  }

  @override
  Future<String?> loadVersionName() async {
    final e = error;
    if (e != null) throw e;
    return name;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.utc(2026, 12, 13, 12);
  final expires = DateTime.utc(2027, 1, 1);
  final futureReturn = DateTime.utc(2026, 12, 20, 8);
  final seededAt = DateTime.utc(2026, 12, 10, 9);

  Map<String, dynamic> validDoc({
    int schemaVersion = 1,
    bool maintenanceEnabled = false,
    DateTime? maintenanceReturnAt,
    int latestVersionCode = 120,
    int minSupportedVersionCode = 100,
  }) => {
    'schemaVersion': schemaVersion,
    'maintenanceEnabled': maintenanceEnabled,
    'maintenanceMessage': 'Scheduled maintenance',
    'maintenanceReturnAt': maintenanceReturnAt?.millisecondsSinceEpoch,
    'latestVersionName': '1.2.0',
    'latestVersionCode': latestVersionCode,
    'minSupportedVersionCode': minSupportedVersionCode,
    'policyExpiresAt': expires.millisecondsSinceEpoch,
    'apkUrl': 'https://example.com/app-release.apk',
    'updatedAt': DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
  };

  Future<SharedPreferences> prefsWithCache(Map<String, dynamic> config) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      RemoteConfigRepository.cacheKey,
      jsonEncode({
        'config': config,
        'fetchedAtMs': seededAt.millisecondsSinceEpoch,
        'schemaVersion': config['schemaVersion'],
      }),
    );
    return prefs;
  }

  Future<SharedPreferences> emptyPrefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  Future<void> flush() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  RemotePolicyController makeController({
    required RemoteConfigRepository repo,
    required _FakeVersionSource versions,
    DateTime Function()? clock,
  }) {
    return RemotePolicyController(
      repository: repo,
      versionSource: versions,
      clock: clock ?? () => now,
    );
  }

  group('RemotePolicyController', () {
    test('cached configuration is evaluated immediately at startup', () async {
      final prefs = await prefsWithCache(validDoc());
      final gate = Completer<void>();
      final firestore = _FakeFirestore()
        ..gate = gate
        // Network doc would ALLOW installed 50 (min 10, latest 20), but
        // the refresh is gated, so startup state must come from cache.
        ..documentData = validDoc(
          latestVersionCode: 20,
          minSupportedVersionCode: 10,
        );

      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: prefs,
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 50),
      );
      addTearDown(controller.dispose);

      await flush();
      expect(controller.state.status, RemotePolicyStatus.mandatoryUpdate);
      expect(controller.state.installedVersionCode, 50);
      expect(controller.state.isBlocking, isTrue);

      gate.complete();
      await flush();
      expect(controller.state.status, RemotePolicyStatus.allow);
      expect(firestore.getCount, 1);
    });

    test('remote refresh changes policy state', () async {
      final firestore = _FakeFirestore()
        ..documentData = validDoc(
          maintenanceEnabled: true,
          maintenanceReturnAt: futureReturn,
          latestVersionCode: 20,
          minSupportedVersionCode: 10,
        );

      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 20),
      );
      addTearDown(controller.dispose);

      await flush();
      expect(controller.state.status, RemotePolicyStatus.maintenance);
      expect(controller.state.installedVersionName, '2.0.0');
    });

    test('app resume triggers an explicit refresh', () async {
      final firestore = _FakeFirestore()
        ..documentData = validDoc(
          latestVersionCode: 20,
          minSupportedVersionCode: 10,
        );
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 20),
      );
      addTearDown(controller.dispose);
      await flush();
      expect(controller.state.status, RemotePolicyStatus.allow);
      expect(firestore.getCount, 1);

      firestore.documentData = validDoc(
        maintenanceEnabled: true,
        maintenanceReturnAt: futureReturn,
        latestVersionCode: 20,
        minSupportedVersionCode: 10,
      );
      final resumed = await controller.onAppResumed();
      expect(resumed.status, RemotePolicyStatus.maintenance);
      expect(controller.state.status, RemotePolicyStatus.maintenance);
      expect(firestore.getCount, 2);
    });

    test('simultaneous resume events share one in-flight fetch', () async {
      final gate = Completer<void>();
      final firestore = _FakeFirestore()
        ..gate = gate
        ..documentData = validDoc(
          latestVersionCode: 20,
          minSupportedVersionCode: 10,
        );
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 20),
      );
      addTearDown(controller.dispose);
      await flush(); // startup refresh is now in flight (gated)
      expect(firestore.getCount, 1);

      final f1 = controller.onAppResumed();
      final f2 = controller.onAppResumed();
      final f3 = controller.refresh();
      expect(identical(f1, f2), isTrue);
      expect(identical(f2, f3), isTrue);

      gate.complete();
      await Future.wait([f1, f2, f3]);
      expect(firestore.getCount, 1);
    });

    test('Firebase-disabled startup allows normal access', () async {
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: null,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 1),
      );
      addTearDown(controller.dispose);

      await flush();
      expect(controller.state.status, RemotePolicyStatus.allow);
      expect(controller.state.config, isNull);
    });

    test('missing remote document and cache fail open', () async {
      final firestore = _FakeFirestore()..docExists = false;
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 1),
      );
      addTearDown(controller.dispose);

      await flush();
      expect(controller.state.status, RemotePolicyStatus.allow);
      expect(controller.state.isBlocking, isFalse);
    });

    test('expired cached mandatory policy fails open to optional', () async {
      final prefs = await prefsWithCache(validDoc());
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: null,
          prefs: prefs,
          clock: () => DateTime.utc(2028),
        ),
        versions: _FakeVersionSource(code: 50),
        clock: () => DateTime.utc(2028),
      );
      addTearDown(controller.dispose);

      await flush();
      // Below latest (120) but policy expired: optional, never mandatory.
      expect(controller.state.status, RemotePolicyStatus.optionalUpdate);
      expect(controller.state.isBlocking, isFalse);
    });

    test('version source failure fails open', () async {
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: _FakeFirestore()..documentData = validDoc(),
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: _FakeVersionSource(error: StateError('no platform channel')),
      );
      addTearDown(controller.dispose);

      await flush();
      expect(controller.state.status, RemotePolicyStatus.allow);
      expect(controller.state.installedVersionCode, isNull);
    });

    test(
      'maintenance ends after refresh delivers disabled maintenance',
      () async {
        final prefs = await prefsWithCache(
          validDoc(maintenanceEnabled: true, maintenanceReturnAt: futureReturn),
        );
        final firestore = _FakeFirestore()
          ..documentData = validDoc(
            latestVersionCode: 20,
            minSupportedVersionCode: 10,
          );
        final controller = makeController(
          repo: RemoteConfigRepository(
            firestore: firestore,
            prefs: prefs,
            clock: () => now,
          ),
          versions: _FakeVersionSource(code: 20),
        );
        addTearDown(controller.dispose);

        await flush();
        expect(controller.state.status, RemotePolicyStatus.allow);
        expect(controller.state.config?.maintenanceEnabled, isFalse);
      },
    );

    test('disposal during startup is safe and stops further fetches', () async {
      final gate = Completer<void>();
      final versions = _FakeVersionSource(code: 20)..gate = gate;
      final firestore = _FakeFirestore()..documentData = validDoc();
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: versions,
      );

      await flush(); // stuck loading the version
      controller.dispose();
      gate.complete();
      await flush();

      // No fetch was issued after disposal, and refresh() is a safe no-op.
      expect(firestore.getCount, 0);
      final afterDispose = await controller.refresh();
      expect(afterDispose.status, RemotePolicyStatus.loading);
      expect(firestore.getCount, 0);
    });

    test('resume re-evaluates expiry with the current clock', () async {
      var current = now;
      final prefs = await prefsWithCache(validDoc());
      final controller = makeController(
        repo: RemoteConfigRepository(
          firestore: null,
          prefs: prefs,
          clock: () => current,
        ),
        versions: _FakeVersionSource(code: 50),
        clock: () => current,
      );
      addTearDown(controller.dispose);
      await flush();
      expect(controller.state.status, RemotePolicyStatus.mandatoryUpdate);

      current = expires.add(const Duration(seconds: 1));
      final resumed = await controller.onAppResumed();
      expect(resumed.status, RemotePolicyStatus.optionalUpdate);
    });
  });
}
