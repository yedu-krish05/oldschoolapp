import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/remote_config/data/app_update_launcher.dart';
import 'package:the_notebook_club/features/remote_config/data/installed_version_source.dart';
import 'package:the_notebook_club/features/remote_config/data/remote_config_repository.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';
import 'package:the_notebook_club/features/remote_config/presentation/maintenance_screen.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';
import 'package:the_notebook_club/features/remote_config/presentation/update_required_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/main.dart';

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
  _FakeVersionSource({this.code = 20});

  int? code;
  Completer<void>? gate;

  @override
  Future<int?> loadVersionCode() async {
    if (gate != null) await gate!.future;
    return code;
  }

  @override
  Future<String?> loadVersionName() async => '2.0.0';
}

class _FakeLauncher implements AppUpdateLauncher {
  final List<String> openedUrls = [];

  @override
  Future<bool> openHttpsUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });
  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  final now = DateTime.utc(2026, 12, 13, 12);
  final expires = DateTime.utc(2027, 1, 1);
  final futureReturn = DateTime.utc(2026, 12, 20, 8);
  final seededAt = DateTime.utc(2026, 12, 10, 9);

  Map<String, dynamic> remoteDoc({
    bool maintenanceEnabled = false,
    DateTime? maintenanceReturnAt,
    int latestVersionCode = 120,
    int minSupportedVersionCode = 100,
    String apkUrl = 'https://example.com/app-release.apk',
  }) => {
    'schemaVersion': 1,
    'maintenanceEnabled': maintenanceEnabled,
    'maintenanceMessage': 'Down for maintenance',
    'maintenanceReturnAt': maintenanceReturnAt?.millisecondsSinceEpoch,
    'latestVersionName': '1.2.0',
    'latestVersionCode': latestVersionCode,
    'minSupportedVersionCode': minSupportedVersionCode,
    'policyExpiresAt': expires.millisecondsSinceEpoch,
    'apkUrl': apkUrl,
    'updatedAt': DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
  };

  RemoteAppConfig buildConfig({
    bool maintenanceEnabled = false,
    DateTime? maintenanceReturnAt,
    String apkUrl = 'https://example.com/app-release.apk',
  }) {
    return RemoteAppConfig(
      schemaVersion: 1,
      maintenanceEnabled: maintenanceEnabled,
      maintenanceMessage: 'Down for maintenance',
      maintenanceReturnAt: maintenanceReturnAt,
      latestVersionName: '1.2.0',
      latestVersionCode: 120,
      minSupportedVersionCode: 100,
      policyExpiresAt: expires,
      apkUrl: apkUrl,
      updatedAt: DateTime.utc(2026, 12, 1),
    );
  }

  Future<SharedPreferences> seededPrefs(Map<String, dynamic> config) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      RemoteConfigRepository.cacheKey,
      jsonEncode({
        'config': config,
        'fetchedAtMs': seededAt.millisecondsSinceEpoch,
        'schemaVersion': 1,
      }),
    );
    return prefs;
  }

  Future<SharedPreferences> emptyPrefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
  }

  Future<RemotePolicyController> pumpApp(
    WidgetTester tester, {
    required RemoteConfigRepository repo,
    required _FakeVersionSource versions,
    required _FakeLauncher launcher,
    required SharedPreferences prefs,
  }) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = RemotePolicyController(
      repository: repo,
      versionSource: versions,
      clock: () => now,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localProfileStoreProvider.overrideWithValue(PrefsProfileStore(prefs)),
          remotePolicyControllerProvider.overrideWith((_) => controller),
          appUpdateLauncherProvider.overrideWithValue(launcher),
        ],
        child: const NotebookClubApp(allowFontFetching: false),
      ),
    );
    return controller;
  }

  group('MaintenanceScreen (direct)', () {
    testWidgets('shows message and return time when available', (tester) async {
      var continueCount = 0;
      var checkCount = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: MaintenanceScreen(
              config: buildConfig(
                maintenanceEnabled: true,
                maintenanceReturnAt: futureReturn,
              ),
              onCheckAgain: () => checkCount++,
              onContinueOffline: () => continueCount++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Scheduled Maintenance'), findsOneWidget);
      expect(find.text('Down for maintenance'), findsOneWidget);
      expect(find.textContaining('temporarily unavailable'), findsOneWidget);
      expect(find.textContaining('Expected back by'), findsOneWidget);
      expect(find.textContaining('2026'), findsOneWidget);

      await tester.tap(find.text('Continue offline'));
      await tester.pump();
      expect(continueCount, 1);

      await tester.tap(find.text('Check again'));
      await tester.pump();
      expect(checkCount, 1);
    });

    testWidgets('omits return time when not scheduled', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: MaintenanceScreen(
              config: buildConfig(maintenanceEnabled: true),
              onCheckAgain: () {},
              onContinueOffline: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Expected back by'), findsNothing);
    });
  });

  group('UpdateRequiredScreen (direct)', () {
    testWidgets('shows versions and opens update only with a valid URL', (
      tester,
    ) async {
      var updates = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: UpdateRequiredScreen(
              config: buildConfig(),
              installedVersionCode: 50,
              installedVersionName: '1.0.0',
              onUpdatePressed: () => updates++,
              onCheckAgain: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update Required'), findsOneWidget);
      expect(
        find.textContaining('Installed version: 1.0.0 (build 50)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Latest version: 1.2.0 (build 120)'),
        findsOneWidget,
      );

      await tester.tap(find.text('Update now'));
      await tester.pump();
      expect(updates, 1);
    });

    testWidgets('invalid URL hides the update action with a clear message', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: UpdateRequiredScreen(
              config: buildConfig(apkUrl: ''),
              installedVersionCode: 50,
              installedVersionName: '1.0.0',
              onUpdatePressed: () {},
              onCheckAgain: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update now'), findsNothing);
      expect(
        find.textContaining('download link is not available'),
        findsOneWidget,
      );
    });
  });

  group('Startup gate integration', () {
    testWidgets('loading state passes through to the existing app', (
      tester,
    ) async {
      final gate = Completer<void>();
      final versions = _FakeVersionSource(code: 50)..gate = gate;
      final firestore = _FakeFirestore()..documentData = remoteDoc();
      await pumpApp(
        tester,
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: await emptyPrefs(),
          clock: () => now,
        ),
        versions: versions,
        launcher: _FakeLauncher(),
        prefs: await emptyPrefs(),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Dashboard (normal app) is visible while policy is still loading.
      expect(find.text('Create Room'), findsOneWidget);
      expect(find.text('Update Required'), findsNothing);
      expect(find.text('Scheduled Maintenance'), findsNothing);

      gate.complete();
      await flush(tester);
    });

    testWidgets(
      'maintenance gate appears and Continue offline reveals the app',
      (tester) async {
        final prefs = await seededPrefs(
          remoteDoc(
            maintenanceEnabled: true,
            maintenanceReturnAt: futureReturn,
          ),
        );
        final controller = await pumpApp(
          tester,
          repo: RemoteConfigRepository(
            firestore: null,
            prefs: prefs,
            clock: () => now,
          ),
          versions: _FakeVersionSource(code: 50),
          launcher: _FakeLauncher(),
          prefs: prefs,
        );
        await tester.pumpAndSettle();

        expect(controller.state.status, RemotePolicyStatus.maintenance);
        expect(find.text('Scheduled Maintenance'), findsOneWidget);
        expect(find.text('Create Room'), findsNothing);

        await tester.tap(find.text('Continue offline'));
        await tester.pumpAndSettle();
        expect(find.text('Create Room'), findsOneWidget);
      },
    );

    testWidgets('mandatory gate appears and valid URL opens via launcher', (
      tester,
    ) async {
      final prefs = await seededPrefs(remoteDoc());
      final launcher = _FakeLauncher();
      await pumpApp(
        tester,
        repo: RemoteConfigRepository(
          firestore: null,
          prefs: prefs,
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 50),
        launcher: launcher,
        prefs: prefs,
      );
      await tester.pumpAndSettle();

      expect(find.text('Update Required'), findsOneWidget);
      await tester.tap(find.text('Update now'));
      await tester.pump();
      expect(launcher.openedUrls, ['https://example.com/app-release.apk']);
    });

    testWidgets('mandatory gate with invalid URL shows no update action', (
      tester,
    ) async {
      final prefs = await seededPrefs(remoteDoc(apkUrl: ''));
      await pumpApp(
        tester,
        repo: RemoteConfigRepository(
          firestore: null,
          prefs: prefs,
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 50),
        launcher: _FakeLauncher(),
        prefs: prefs,
      );
      await tester.pumpAndSettle();

      expect(find.text('Update Required'), findsOneWidget);
      expect(find.text('Update now'), findsNothing);
      expect(
        find.textContaining('download link is not available'),
        findsOneWidget,
      );
    });

    testWidgets(
      'optional update leaves Home accessible with dismissible banner',
      (tester) async {
        final prefs = await seededPrefs(remoteDoc());
        final launcher = _FakeLauncher();
        await pumpApp(
          tester,
          repo: RemoteConfigRepository(
            firestore: null,
            prefs: prefs,
            clock: () => now,
          ),
          versions: _FakeVersionSource(code: 110),
          launcher: launcher,
          prefs: prefs,
        );
        await tester.pumpAndSettle();

        // Home remains accessible and the banner is shown.
        expect(find.text('Create Room'), findsOneWidget);
        expect(find.text('Version 1.2.0 is available'), findsOneWidget);

        await tester.ensureVisible(
          find.byTooltip('Dismiss update notification'),
        );
        await tester.tap(find.byTooltip('Dismiss update notification'));
        await tester.pumpAndSettle();
        expect(find.text('Version 1.2.0 is available'), findsNothing);
        expect(find.text('Create Room'), findsOneWidget);

        // Still dismissed after a rebuild within the same session.
        await tester.pump();
        expect(find.text('Version 1.2.0 is available'), findsNothing);
      },
    );

    testWidgets('Check again transitions maintenance back to normal app', (
      tester,
    ) async {
      final prefs = await seededPrefs(
        remoteDoc(maintenanceEnabled: true, maintenanceReturnAt: futureReturn),
      );
      final gate = Completer<void>();
      final firestore = _FakeFirestore()
        ..gate = gate
        ..documentData = remoteDoc(
          latestVersionCode: 20,
          minSupportedVersionCode: 10,
        );
      final controller = await pumpApp(
        tester,
        repo: RemoteConfigRepository(
          firestore: firestore,
          prefs: prefs,
          clock: () => now,
        ),
        versions: _FakeVersionSource(code: 20),
        launcher: _FakeLauncher(),
        prefs: prefs,
      );
      await flush(tester);

      // Maintenance from cache while the refresh is gated.
      expect(controller.state.status, RemotePolicyStatus.maintenance);
      expect(find.text('Scheduled Maintenance'), findsOneWidget);

      await tester.tap(find.text('Check again'));
      gate.complete();
      await flush(tester);
      await tester.pumpAndSettle();

      expect(controller.state.status, RemotePolicyStatus.allow);
      expect(find.text('Scheduled Maintenance'), findsNothing);
      expect(find.text('Create Room'), findsOneWidget);
    });

    testWidgets(
      'existing Home navigation remains functional under allow policy',
      (tester) async {
        await pumpApp(
          tester,
          repo: RemoteConfigRepository(
            firestore: null,
            prefs: await emptyPrefs(),
            clock: () => now,
          ),
          versions: _FakeVersionSource(code: 20),
          launcher: _FakeLauncher(),
          prefs: await emptyPrefs(),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Join Room'));
        await tester.tap(find.text('Join Room'));
        await tester.pumpAndSettle();
        expect(find.text('Join Local Wi-Fi Room'), findsOneWidget);
      },
    );
  });
}
