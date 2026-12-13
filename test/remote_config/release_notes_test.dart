import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/remote_config/data/installed_version_source.dart';
import 'package:the_notebook_club/features/remote_config/data/remote_config_repository.dart';
import 'package:the_notebook_club/features/remote_config/domain/release_note.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';
import 'package:the_notebook_club/features/remote_config/presentation/release_notes_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/main.dart';

// ignore: subtype_of_sealed_class
class _FakeQueryDoc extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDoc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;

  @override
  Map<String, dynamic> data() => _data;
}

// ignore: subtype_of_sealed_class
class _FakeQuerySnap extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnap(this.docs);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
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

  @override
  Query<Map<String, dynamic>> orderBy(
    Object fieldOrPath, {
    bool descending = false,
  }) => this;

  @override
  Query<Map<String, dynamic>> limit(int limit) => this;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    db.getCount++;
    if (db.gate != null) await db.gate!.future;
    final error = db.errorToThrow;
    if (error != null) throw error;
    return _FakeQuerySnap(db.queryDocs);
  }
}

// ignore: subtype_of_sealed_class
class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this.db);
  final _FakeFirestore db;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollection(db);
  }
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  List<QueryDocumentSnapshot<Map<String, dynamic>>> queryDocs = const [];
  int getCount = 0;
  Completer<void>? gate;
  Object? errorToThrow;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    return _FakeCollection(this);
  }
}

class _FakeVersions implements InstalledVersionSource {
  @override
  Future<int?> loadVersionCode() async => 20;

  @override
  Future<String?> loadVersionName() async => '2.0.0';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });
  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  Map<String, dynamic> noteDoc({
    required String versionCode,
    required String versionName,
    required DateTime releaseDate,
    List<String> notes = const ['A note'],
    String? title,
  }) => {
    'versionCode': versionCode,
    'versionName': versionName,
    'releaseDate': releaseDate.millisecondsSinceEpoch,
    'notes': notes,
    if (title != null) 'title': title,
  };

  ReleaseNote note({
    String versionCode = '120',
    String versionName = '1.2.0',
    DateTime? releaseDate,
    List<String> notes = const ['A note'],
  }) {
    return ReleaseNote(
      versionCode: versionCode,
      versionName: versionName,
      releaseDate: releaseDate ?? DateTime.utc(2026, 12, 1),
      notes: notes,
    );
  }

  group('RemoteConfigRepository.fetchReleaseNotes', () {
    test('parses valid documents, skips malformed, newest first', () async {
      final firestore = _FakeFirestore()
        ..queryDocs = [
          _FakeQueryDoc(
            '100',
            noteDoc(
              versionCode: '100',
              versionName: '1.0.0',
              releaseDate: DateTime.utc(2026, 11, 1),
            ),
          ),
          _FakeQueryDoc('999', {'bogus': true}),
          _FakeQueryDoc(
            '120',
            noteDoc(
              versionCode: '120',
              versionName: '1.2.0',
              releaseDate: DateTime.utc(2026, 12, 1),
              title: 'Shiny',
            ),
          ),
          // Document-ID mismatch must be skipped.
          _FakeQueryDoc(
            '130',
            noteDoc(
              versionCode: '120',
              versionName: '1.3.0',
              releaseDate: DateTime.utc(2027, 1, 1),
            ),
          ),
        ];

      final repo = RemoteConfigRepository(firestore: firestore);
      final notes = await repo.fetchReleaseNotes();

      expect(notes.map((n) => n.versionCode), ['120', '100']);
      expect(notes.first.title, 'Shiny');
      expect(firestore.getCount, 1);
    });

    test('throws when Firebase is disabled', () async {
      final repo = RemoteConfigRepository(firestore: null);
      await expectLater(repo.fetchReleaseNotes(), throwsStateError);
    });

    test('propagates network errors to the caller', () async {
      final firestore = _FakeFirestore()
        ..errorToThrow = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
        );
      final repo = RemoteConfigRepository(firestore: firestore);
      await expectLater(
        repo.fetchReleaseNotes(),
        throwsA(isA<FirebaseException>()),
      );
    });
  });

  group('ReleaseNotesScreen states', () {
    Future<void> pumpScreen(
      WidgetTester tester,
      Future<List<ReleaseNote>> Function() fetch,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [releaseNotesProvider.overrideWith((ref) => fetch())],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const ReleaseNotesScreen(),
          ),
        ),
      );
    }

    testWidgets('loading state shows the loading indicator', (tester) async {
      final gate = Completer<List<ReleaseNote>>();
      await pumpScreen(tester, () => gate.future);
      await tester.pump();
      expect(find.byType(LoadingNotebook), findsOneWidget);
      gate.complete(const []);
      await tester.pump();
    });

    testWidgets('success shows version, date, and notes', (tester) async {
      await pumpScreen(
        tester,
        () async => [
          note(
            versionCode: '120',
            versionName: '1.2.0',
            releaseDate: DateTime.utc(2026, 12, 1),
            notes: const ['Faster LAN joins', 'New hints'],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('1.2.0'), findsOneWidget);
      expect(find.textContaining('Dec 1, 2026'), findsOneWidget);
      expect(find.textContaining('Faster LAN joins'), findsOneWidget);
      expect(find.textContaining('New hints'), findsOneWidget);
    });

    testWidgets('empty state is shown when no notes are published', (
      tester,
    ) async {
      await pumpScreen(tester, () async => const <ReleaseNote>[]);
      await tester.pumpAndSettle();
      expect(find.text('No release notes yet'), findsOneWidget);
    });

    testWidgets('error state offers retry that can succeed', (tester) async {
      var calls = 0;
      await pumpScreen(tester, () async {
        calls++;
        if (calls == 1) throw StateError('offline');
        return [note()];
      });
      await tester.pumpAndSettle();

      expect(find.text('Release notes unavailable'), findsOneWidget);

      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('1.2.0'), findsOneWidget);
      expect(calls, 2);
    });
  });

  testWidgets('release notes route is reachable from the app router', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = RemoteConfigRepository(firestore: null, prefs: prefs);
    final controller = RemotePolicyController(
      repository: repo,
      versionSource: _FakeVersions(),
      clock: () => DateTime.utc(2026, 12, 13),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localProfileStoreProvider.overrideWithValue(PrefsProfileStore(prefs)),
          remotePolicyControllerProvider.overrideWith((_) => controller),
          releaseNotesProvider.overrideWith(
            (ref) async => [note(versionName: '9.9.9')],
          ),
        ],
        child: const NotebookClubApp(allowFontFetching: false),
      ),
    );
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(NotebookClubApp));
    final router = ProviderScope.containerOf(context).read(appRouterProvider);
    router.go('/updates/release-notes');
    await tester.pumpAndSettle();

    expect(find.text('Release Notes'), findsWidgets);
    expect(find.text('9.9.9'), findsOneWidget);
  });
}
