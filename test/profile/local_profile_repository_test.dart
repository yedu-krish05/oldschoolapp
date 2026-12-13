import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store_io.dart'
    show SqfliteProfileStore;
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_screen.dart';

class _MockDatabaseFactory extends Mock implements DatabaseFactory {}

class _MockDatabase extends Mock implements Database {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalProfileRepository persistence', () {
    test('creates default profile, persists across restarts, and records matches/stats',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final store1 = PrefsProfileStore(prefs);
      final repo1 = LocalProfileRepository(store1);

      final initial = await repo1.ensureActiveProfile();
      expect(initial.username, 'Scholar');
      expect(initial.uid, isNotEmpty);
      expect(initial.friendCode, startsWith('NB-'));

      // Create second profile and switch
      final second = await repo1.createProfile(
        username: 'Alex',
        avatarId: 'owl',
      );
      expect(second.username, 'Alex');
      expect(second.avatarId, 'owl');

      // Record win + draw + loss across games
      await repo1.recordMatch(
        profileId: second.uid,
        gameType: 'tic_tac_toe',
        mode: 'local_ai',
        opponentName: 'Notebook AI',
        isWin: true,
        isDraw: false,
        myScore: 1,
        opponentScore: 0,
      );
      await repo1.recordMatch(
        profileId: second.uid,
        gameType: 'sos',
        mode: 'local_pass_play',
        opponentName: 'Player 2',
        isWin: false,
        isDraw: true,
        myScore: 3,
        opponentScore: 3,
      );
      await repo1.recordMatch(
        profileId: second.uid,
        gameType: 'battleship',
        mode: 'lan_host',
        opponentName: 'Friend',
        isWin: true,
        isDraw: false,
        myScore: 1,
        opponentScore: 0,
      );

      repo1.dispose();

      // Simulate cold app restart with a brand new repository instance
      final store2 = PrefsProfileStore(prefs);
      final repo2 = LocalProfileRepository(store2);
      final restored = await repo2.ensureActiveProfile();

      expect(restored.uid, second.uid);
      expect(restored.username, 'Alex');
      expect(restored.avatarId, 'owl');
      expect(restored.stats.gamesPlayed, 3);
      expect(restored.stats.wins, 2);
      expect(restored.stats.draws, 1);
      expect(restored.stats.losses, 0);
      expect(restored.stats.perGame['tic_tac_toe']?.wins, 1);
      expect(restored.stats.perGame['battleship']?.wins, 1);
      // 50+30+50 match XP + 50 (first_ink) + 100 (admiral) + 60 (club_member) = 340 XP -> Level 2
      expect(restored.xp, 340);
      expect(restored.level, 2);

      final matches = await store2.getMatchesForProfile(restored.uid);
      expect(matches.length, 3);
      final achievements = await store2.getUnlockedAchievements(restored.uid);
      expect(achievements, containsAll(['first_ink', 'admiral', 'club_member']));
      repo2.dispose();
    });

    test('validates usernames, handles missing profiles, and deletes cleanly',
        () async {
      final repo = LocalProfileRepository(PrefsProfileStore());
      final p1 = await repo.ensureActiveProfile();

      await expectLater(
        repo.createProfile(username: 'A'),
        throwsArgumentError,
      );
      await expectLater(
        repo.switchProfile('non-existent'),
        throwsA(isA<LocalStorageException>()),
      );
      await expectLater(
        repo.deleteProfile('non-existent'),
        throwsA(isA<LocalStorageException>()),
      );

      final p2 = await repo.createProfile(username: 'Maya', avatarId: 'rocket');
      final edited = await repo.updateProfile(
        uid: p2.uid,
        username: 'MayaUpdated',
        avatarId: 'crown',
      );
      expect(edited.username, 'MayaUpdated');
      expect(edited.avatarId, 'crown');

      await repo.deleteProfile(p2.uid);
      final activeAfterDelete = await repo.getActiveProfile();
      expect(activeAfterDelete?.uid, p1.uid);

      // Deleting last remaining profile recreates a clean default profile
      await repo.deleteProfile(p1.uid);
      final fallback = await repo.getActiveProfile();
      expect(fallback, isNotNull);
      expect(fallback!.username, 'Scholar');
      repo.dispose();
    });
  });

  group('SqfliteProfileStore.upsertProfile created_at preservation', () {
    setUpAll(() {
      registerFallbackValue(OpenDatabaseOptions(version: 1));
    });

    test('inserts created_at for new profile and updates in place without overwriting created_at',
        () async {
      final factory = _MockDatabaseFactory();
      final db = _MockDatabase();
      final rows = <String, Map<String, Object?>>{};

      when(() => factory.getDatabasesPath()).thenAnswer((_) async => '/tmp/db');
      when(() => factory.openDatabase(any(), options: any(named: 'options')))
          .thenAnswer((_) async => db);
      when(() => db.isOpen).thenReturn(true);

      when(
        () => db.query(
          'profiles',
          columns: any(named: 'columns'),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((inv) async {
        final args = inv.namedArguments[#whereArgs] as List<Object?>?;
        final uid = args?.first as String?;
        final row = uid != null ? rows[uid] : null;
        return row == null ? [] : [{'created_at': row['created_at']}];
      });

      when(() => db.insert('profiles', any())).thenAnswer((inv) async {
        final values =
            Map<String, Object?>.from(inv.positionalArguments[1] as Map);
        rows[values['uid'] as String] = values;
        return 1;
      });

      when(
        () => db.update(
          'profiles',
          any(),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
        ),
      ).thenAnswer((inv) async {
        final values =
            Map<String, Object?>.from(inv.positionalArguments[1] as Map);
        final args = inv.namedArguments[#whereArgs] as List<Object?>;
        final uid = args.first as String;
        final existing = rows[uid]!;
        rows[uid] = {...existing, ...values};
        return 1;
      });

      final store = SqfliteProfileStore(factory: factory);
      const profile = PlayerProfile(
        uid: 'u-1',
        username: 'Scholar',
        friendCode: 'NB-123456',
      );

      await store.upsertProfile(profile);
      final originalCreatedAt = rows['u-1']!['created_at'] as int;
      expect(originalCreatedAt, isPositive);

      // Force a distinct timestamp on update
      rows['u-1']!['created_at'] = 1000000;

      await store.upsertProfile(
        profile.copyWith(username: 'ScholarUpdated', xp: 100, level: 1),
      );

      // created_at must remain 1000000 and db.update (not insert/replace) must be used
      expect(rows['u-1']!['created_at'], 1000000);
      expect(rows['u-1']!['username'], 'ScholarUpdated');
      expect(rows['u-1']!['xp'], 100);
      verify(() => db.insert('profiles', any())).called(1);
      verify(
        () => db.update(
          'profiles',
          any(that: isNot(contains('created_at'))),
          where: 'uid = ?',
          whereArgs: ['u-1'],
        ),
      ).called(1);
    });
  });

  group('ProfileScreen local persistence UI', () {
    testWidgets('displays local profile, creates profile, edits, and shows stats',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);
      final repo = LocalProfileRepository(store);
      final p = await repo.ensureActiveProfile();
      await repo.recordMatch(
        profileId: p.uid,
        gameType: 'tic_tac_toe',
        mode: 'local_ai',
        opponentName: 'Notebook AI',
        isWin: true,
        isDraw: false,
        myScore: 1,
        opponentScore: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localProfileStoreProvider.overrideWithValue(store),
          ],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const Scaffold(body: ProfileScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Scholar'), findsAtLeastNWidgets(1));
      await tester.scrollUntilVisible(
        find.text('Tic-Tac-Toe'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tic-Tac-Toe'), findsOneWidget);
      expect(find.text('Victory'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 800));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('New'));
      await tester.pumpAndSettle();
      // Create a new local profile via UI dialog
      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Jordan');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(find.text('Jordan'), findsAtLeastNWidgets(1));
      await tester.scrollUntilVisible(
        find.text('No matches recorded yet'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('No matches recorded yet'), findsOneWidget);
    });
  });
}
