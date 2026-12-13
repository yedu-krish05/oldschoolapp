import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/auth/domain/auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/leaderboards/data/leaderboard_repository.dart';
import 'package:the_notebook_club/features/leaderboards/presentation/leaderboards_screen.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';
import 'package:the_notebook_club/features/social/presentation/social_screen.dart';
import 'package:the_notebook_club/main.dart';

class _MockFirebaseAuth extends Mock implements FirebaseAuth {}

class _MockFirebaseUser extends Mock implements User {}

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockUsersCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockSubCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockUserDocRef extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockMultiplayerRepository extends Mock
    implements MultiplayerRepository {}

class _MockProfileRepository extends Mock implements ProfileRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 16.2 Firebase security hardening', () {
    late _MockFirebaseAuth mockAuth;
    late _MockFirebaseUser userA;
    late _MockFirestore mockFirestore;
    late _MockUsersCollection usersCol;
    late _MockUserDocRef userADoc;
    late _MockSubCollection subCol;
    late _MockQuery query;
    late ProfileRepository repo;

    setUp(() {
      mockAuth = _MockFirebaseAuth();
      userA = _MockFirebaseUser();
      mockFirestore = _MockFirestore();
      usersCol = _MockUsersCollection();
      userADoc = _MockUserDocRef();
      subCol = _MockSubCollection();
      query = _MockQuery();

      when(() => userA.uid).thenReturn('user-a');
      when(() => mockAuth.currentUser).thenReturn(userA);
      when(() => mockFirestore.collection('users')).thenReturn(usersCol);
      when(() => usersCol.doc('user-a')).thenReturn(userADoc);
      when(() => userADoc.snapshots()).thenAnswer((_) => const Stream.empty());
      when(() => userADoc.update(any())).thenAnswer((_) async {});
      when(() => userADoc.collection(any())).thenReturn(subCol);
      when(() => subCol.snapshots()).thenAnswer((_) => const Stream.empty());
      when(
        () => subCol.orderBy('playedAt', descending: true),
      ).thenReturn(query);
      when(() => query.limit(any())).thenReturn(query);
      when(() => query.snapshots()).thenAnswer((_) => const Stream.empty());

      repo = ProfileRepository(firestore: mockFirestore, auth: mockAuth);
    });

    test(
      'Authenticated User A can access and update only own owner-scoped path',
      () async {
        repo.watchProfile('user-a');
        repo.watchPrivateData('user-a');
        repo.watchUnlockedAchievements('user-a');
        repo.watchMatchesForUser('user-a');

        await repo.updateProfile(
          uid: 'user-a',
          username: 'Alice',
          avatarId: 'pen',
        );

        verify(() => usersCol.doc('user-a')).called(greaterThanOrEqualTo(5));
        verifyNever(() => usersCol.doc('user-b'));
        verify(() => userADoc.collection('achievements')).called(1);
        verify(() => userADoc.collection('matches')).called(1);

        final captured =
            verify(() => userADoc.update(captureAny())).captured.single
                as Map<Object?, Object?>;
        expect(captured['uid'], 'user-a');
        expect(captured['username'], 'Alice');
        expect(captured['avatarId'], 'pen');
        expect(captured.containsKey('role'), isFalse);
        expect(captured.containsKey('isAdmin'), isFalse);
        expect(captured.containsKey('xp'), isFalse);
      },
    );

    test(
      'User A is denied access to User B data without touching Firestore',
      () async {
        expect(() => repo.watchProfile('user-b'), throwsArgumentError);
        expect(() => repo.watchPrivateData('user-b'), throwsArgumentError);
        expect(
          () => repo.watchUnlockedAchievements('user-b'),
          throwsArgumentError,
        );
        expect(() => repo.watchMatchesForUser('user-b'), throwsArgumentError);

        await expectLater(
          () => repo.updateProfile(
            uid: 'user-b',
            username: 'Hijack',
            avatarId: 'pen',
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => repo.uploadAvatarBytes('user-b', Uint8List(4)),
          throwsArgumentError,
        );

        verifyNever(() => mockFirestore.collection(any()));
      },
    );

    test(
      'Unauthenticated requests are denied without touching Firestore',
      () async {
        when(() => mockAuth.currentUser).thenReturn(null);

        expect(() => repo.watchProfile('user-a'), throwsStateError);
        expect(() => repo.watchPrivateData('user-a'), throwsStateError);
        expect(
          () => repo.watchUnlockedAchievements('user-a'),
          throwsStateError,
        );
        expect(() => repo.watchMatchesForUser('user-a'), throwsStateError);

        await expectLater(
          () => repo.updateProfile(
            uid: 'user-a',
            username: 'Alice',
            avatarId: 'pen',
          ),
          throwsStateError,
        );
        await expectLater(
          () => repo.claimDailyChallenge('play_2'),
          throwsStateError,
        );
        await expectLater(
          () => repo.uploadAvatarBytes('user-a', Uint8List(4)),
          throwsStateError,
        );

        verifyNever(() => mockFirestore.collection(any()));
      },
    );

    test('Blaze-only / Storage methods are isolated on Spark plan', () async {
      await expectLater(
        () => repo.claimDailyChallenge('play_2'),
        throwsUnsupportedError,
      );
      await expectLater(
        () => repo.uploadAvatarBytes('user-a', Uint8List(4)),
        throwsUnsupportedError,
      );

      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(
              initialized: true,
              usingEmulator: false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(multiplayerRepositoryProvider), isNull);

      // Social/leaderboard providers are likewise disabled on Spark so they
      // never query rule-denied collections or call undeployed functions.
      expect(AppConfig.useCloudFunctions, isFalse);
      expect(container.read(socialRepositoryProvider), isNull);
      expect(container.read(leaderboardRepositoryProvider), isNull);
    });

    test(
      'Daily challenge claiming is reported as unsupported by repository',
      () {
        // The dashboard gates its Claim button on this capability, so the
        // stubbed Cloud Functions claim can never surface an UnsupportedError.
        expect(repo.supportsDailyChallengeClaim, isFalse);
      },
    );

    testWidgets(
      'Dashboard hides daily challenge claim button when claiming is unsupported',
      (tester) async {
        NotebookTheme.useGoogleFonts = false;
        addTearDown(() => NotebookTheme.useGoogleFonts = true);
        final mockRepo = _MockProfileRepository();
        when(() => mockRepo.supportsDailyChallengeClaim).thenReturn(false);
        when(() => mockRepo.claimDailyChallenge(any())).thenThrow(
          UnsupportedError(
            'Daily challenges require Cloud Functions, which are disabled '
            'on the Firebase Spark plan.',
          ),
        );
        when(
          () => mockRepo.ensureUserProfileInitialized(
            preferredUsername: any(named: 'preferredUsername'),
            email: any(named: 'email'),
            isGuest: any(named: 'isGuest'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockRepo.watchPrivateData(any()),
        ).thenAnswer((_) => Stream<Map<String, dynamic>>.empty());

        SharedPreferences.setMockInitialValues({
          'nb_sound_enabled': false,
          'nb_haptics_enabled': false,
        });
        final prefs = await SharedPreferences.getInstance();
        final store = PrefsProfileStore(prefs);

        tester.view.physicalSize = const Size(1400, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localProfileStoreProvider.overrideWithValue(store),
              firebaseStatusProvider.overrideWithValue(
                const FirebaseBootstrapResult(
                  initialized: true,
                  usingEmulator: false,
                ),
              ),
              authStateProvider.overrideWith(
                (_) => Stream.value(
                  const AppUser(
                    uid: 'user-a',
                    email: 'a@example.com',
                    displayName: 'A',
                  ),
                ),
              ),
              profileRepositoryProvider.overrideWithValue(mockRepo),
              dailyChallengesProvider.overrideWithValue(const [
                DailyChallengeItem(
                  id: 'play_2',
                  title: 'Warm Up the Pen',
                  description: 'Play 2 matches today',
                  progress: 2,
                  target: 2,
                  xpReward: 60,
                  claimed: false,
                ),
              ]),
            ],
            child: const NotebookClubApp(allowFontFetching: false),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Daily Challenges'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Completed challenge shows the XP badge, never a Claim button, and
        // the stubbed claim endpoint is never invoked (no error snackbar).
        expect(find.textContaining('Claim +'), findsNothing);
        expect(find.text('+60 XP'), findsOneWidget);
        expect(find.textContaining('UnsupportedError'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        verifyNever(() => mockRepo.claimDailyChallenge(any()));
      },
    );

    testWidgets(
      'SocialScreen shows unavailable state when social provider is disabled on Spark',
      (tester) async {
        NotebookTheme.useGoogleFonts = false;
        addTearDown(() => NotebookTheme.useGoogleFonts = true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              firebaseStatusProvider.overrideWithValue(
                const FirebaseBootstrapResult(
                  initialized: true,
                  usingEmulator: false,
                ),
              ),
              authStateProvider.overrideWith(
                (_) => Stream.value(
                  const AppUser(
                    uid: 'user-a',
                    email: 'a@example.com',
                    displayName: 'A',
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: NotebookTheme.light(),
              home: const SocialScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Signed-in on Spark: the social repo is null (Cloud Functions off),
        // so the screen renders its unavailable state instead of
        // force-unwrapping the provider or querying denied collections.
        expect(find.text('Old School Social Unavailable'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LeaderboardsScreen shows unavailable state when leaderboard provider is disabled on Spark',
      (tester) async {
        NotebookTheme.useGoogleFonts = false;
        addTearDown(() => NotebookTheme.useGoogleFonts = true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              firebaseStatusProvider.overrideWithValue(
                const FirebaseBootstrapResult(
                  initialized: true,
                  usingEmulator: false,
                ),
              ),
              authStateProvider.overrideWith(
                (_) => Stream.value(
                  const AppUser(
                    uid: 'user-a',
                    email: 'a@example.com',
                    displayName: 'A',
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: NotebookTheme.light(),
              home: const LeaderboardsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Firebase Required for Leaderboards'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Authentication no longer automatically binds Firebase RTDB presence',
      (tester) async {
        final mockAuthRepo = _MockAuthRepository();
        final mockMultiplayer = _MockMultiplayerRepository();
        final authCtrl = StreamController<AppUser?>.broadcast();
        addTearDown(authCtrl.close);

        when(
          () => mockAuthRepo.authStateChanges(),
        ).thenAnswer((_) => authCtrl.stream);
        when(() => mockAuthRepo.currentUser).thenReturn(
          const AppUser(
            uid: 'user-a',
            email: 'a@example.com',
            displayName: 'A',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              firebaseStatusProvider.overrideWithValue(
                const FirebaseBootstrapResult(
                  initialized: true,
                  usingEmulator: false,
                ),
              ),
              authRepositoryProvider.overrideWithValue(mockAuthRepo),
              multiplayerRepositoryProvider.overrideWithValue(mockMultiplayer),
              profileRepositoryProvider.overrideWithValue(null),
              socialRepositoryProvider.overrideWithValue(null),
              leaderboardRepositoryProvider.overrideWithValue(null),
            ],
            child: const NotebookClubApp(allowFontFetching: false),
          ),
        );

        authCtrl.add(
          const AppUser(
            uid: 'user-a',
            email: 'a@example.com',
            displayName: 'A',
          ),
        );
        await tester.pumpAndSettle();

        verifyNever(
          () => mockMultiplayer.bindPresence(
            uid: any(named: 'uid'),
            roomId: any(named: 'roomId'),
          ),
        );
      },
    );

    test(
      'firestore.rules enforces owner-only access, validation, and denies legacy collections',
      () {
        final rules = File('firestore.rules').readAsStringSync();

        // Strictly owner-scoped paths under users/{uid}
        expect(rules, contains('match /users/{uid}'));
        expect(rules, contains('match /profiles/{profileId}'));
        expect(rules, contains('match /matches/{matchId}'));
        expect(rules, contains('match /statistics/{statisticsId}'));
        expect(rules, contains('match /achievements/{achievementId}'));
        expect(
          rules,
          contains('return isSignedIn() && request.auth.uid == uid;'),
        );

        // Ownership field validation & privileged key protection
        expect(
          rules,
          contains('request.resource.data.uid == request.auth.uid'),
        );
        expect(
          rules,
          contains('request.resource.data.ownerUid == request.auth.uid'),
        );
        expect(rules, contains('request.resource.data.profileId == profileId'));
        expect(rules, contains('request.resource.data.matchId == matchId'));
        expect(
          rules,
          contains('request.resource.data.statisticsId == statisticsId'),
        );
        expect(
          rules,
          contains('request.resource.data.achievementId == achievementId'),
        );
        expect(rules, contains('hasNoPrivilegedKeys'));

        // Legacy online multiplayer & unsafe top-level collections denied
        for (final legacy in [
          'match /rooms/{document=**}',
          'match /matchmakingQueue/{document=**}',
          'match /friendRequests/{document=**}',
          'match /friendships/{document=**}',
          'match /notifications/{document=**}',
          'match /reports/{document=**}',
          'match /leaderboardEntries/{document=**}',
          'match /achievements/{document=**}',
          'match /usersPublic/{document=**}',
          'match /usersPrivate/{document=**}',
          'match /matches/{document=**}',
          'match /{document=**}',
        ]) {
          final idx = rules.indexOf(legacy);
          expect(
            idx,
            isNot(-1),
            reason: 'Missing legacy deny rule for $legacy',
          );
          final snippet = rules.substring(
            idx,
            (idx + 80).clamp(0, rules.length),
          );
          expect(
            snippet,
            contains('allow read, write: if false;'),
            reason: '$legacy must explicitly deny all reads/writes',
          );
        }
      },
    );

    test(
        'Phase 17.1 rules gate remote config writes to validated administrators only',
        () {
      final rules = File('firestore.rules').readAsStringSync();

      String snippetFrom(String marker, int length) {
        final idx = rules.indexOf(marker);
        expect(idx, isNot(-1), reason: 'Missing rule fragment: $marker');
        return rules.substring(idx, (idx + length).clamp(0, rules.length));
      }

      // Administrator authorization derives solely from the admins roster
      // document; no client-supplied boolean is trusted.
      expect(rules, contains('function isAdmin()'));
      expect(
        rules,
        contains(
          r'exists(/databases/$(database)/documents/admins/$(request.auth.uid))',
        ),
      );

      // Public read of the non-sensitive remote config; admin-only,
      // fully validated writes; deletion denied. Unauthenticated and
      // non-admin authenticated writes therefore fail authorization.
      final appConfig = snippetFrom('match /appConfig/remote', 500);
      expect(appConfig, contains('allow read: if true;'));
      expect(appConfig, contains('allow create, update: if isAdmin()'));
      expect(appConfig, contains('allow delete: if false;'));
      expect(rules, contains('data.schemaVersion == 1'));
      expect(rules, contains('data.maintenanceEnabled is bool'));
      expect(rules, contains('data.maintenanceMessage.size() <= 300'));
      expect(rules, contains('data.maintenanceReturnAt == null'));
      expect(rules, contains('data.latestVersionCode is int'));
      expect(
        rules,
        contains('data.minSupportedVersionCode <= data.latestVersionCode'),
      );
      expect(rules, contains('data.policyExpiresAt is timestamp'));
      expect(rules, contains("val.matches('^https://[A-Za-z0-9]"));
      expect(rules, contains('data.apkUrl'));
      expect(rules, contains('data.updatedAt == request.time'));
      expect(rules, contains('data.updatedBy == request.auth.uid'));

      // Release notes: public read, admin-only writes, doc-id binding,
      // bounded note list/strings, admin-only delete.
      final notes = snippetFrom('match /releaseNotes/{versionCode}', 400);
      expect(notes, contains('allow read: if true;'));
      expect(notes, contains('allow create, update: if isAdmin()'));
      expect(notes, contains('allow delete: if isAdmin();'));
      expect(rules, contains('data.versionCode == versionCode'));
      expect(rules, contains('data.notes.size() <= 20'));
      expect(rules, contains('isValidNoteAt(data.notes, 19)'));
      expect(rules, contains('notes[idx].size() <= 200'));
      expect(rules, contains('data.releaseDate is timestamp'));
      expect(rules, contains('data.versionName'));

      // Admin roster: own-document read only; every client write denied.
      final admins = snippetFrom('match /admins/{uid}', 200);
      expect(admins, contains('allow read: if isOwner(uid);'));
      expect(admins, contains('allow write: if false;'));

      // New blocks precede the catch-all deny, and pre-existing owner-scoped
      // protections remain intact.
      final catchAll = rules.indexOf('match /{document=**}');
      expect(rules.indexOf('match /appConfig/remote'), lessThan(catchAll));
      expect(rules.indexOf('match /admins/{uid}'), lessThan(catchAll));
      expect(rules, contains('match /users/{uid}'));
      expect(rules, contains('match /profiles/{profileId}'));
      expect(rules, contains('match /matches/{matchId}'));
      expect(rules, contains('match /statistics/{statisticsId}'));
      expect(rules, contains('match /achievements/{achievementId}'));
      expect(rules, contains("'first_ink'"));
    });
  });
}
