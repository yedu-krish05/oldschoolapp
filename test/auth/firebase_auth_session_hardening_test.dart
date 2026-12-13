import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/auth/data/firebase_auth_repository.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_screen.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/settings_screen.dart';
import 'package:the_notebook_club/main.dart';

class _MockFirebaseAuth extends Mock implements FirebaseAuth {}

class _MockFirebaseUser extends Mock implements User {}

class _MockUserCredential extends Mock implements UserCredential {}

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockUsersCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockUserDocRef extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockUserDocSnap extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _FakeAuthCredential extends Fake implements AuthCredential {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
    registerFallbackValue(_FakeAuthCredential());
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('Phase 16.3 Auth & Session Hardening', () {
    late _MockFirebaseAuth mockAuth;
    late _MockFirestore mockFirestore;
    late _MockUsersCollection usersCol;
    late _MockUserDocRef userDocRef;
    late _MockUserDocSnap userDocSnap;
    late StreamController<User?> firebaseUserStream;
    late FirebaseAuthRepository authRepo;
    late ProfileRepository profileRepo;

    setUp(() {
      mockAuth = _MockFirebaseAuth();
      mockFirestore = _MockFirestore();
      usersCol = _MockUsersCollection();
      userDocRef = _MockUserDocRef();
      userDocSnap = _MockUserDocSnap();
      firebaseUserStream = StreamController<User?>.broadcast();

      when(() => mockAuth.authStateChanges())
          .thenAnswer((_) => firebaseUserStream.stream);
      when(() => mockFirestore.collection('users')).thenReturn(usersCol);
      when(() => usersCol.doc(any())).thenReturn(userDocRef);
      when(() => userDocRef.snapshots())
          .thenAnswer((_) => const Stream.empty());
      when(() => userDocRef.set(any())).thenAnswer((_) async {});
      when(() => userDocRef.update(any())).thenAnswer((_) async {});

      authRepo = FirebaseAuthRepository(auth: mockAuth);
      profileRepo = ProfileRepository(firestore: mockFirestore, auth: mockAuth);
    });

    tearDown(() async {
      await firebaseUserStream.close();
    });

    _MockFirebaseUser buildUser({
      required String uid,
      String? email,
      String? displayName,
      bool isAnonymous = false,
      bool emailVerified = false,
      List<UserInfo> providerData = const [],
    }) {
      final u = _MockFirebaseUser();
      when(() => u.uid).thenReturn(uid);
      when(() => u.email).thenReturn(email);
      when(() => u.displayName).thenReturn(displayName);
      when(() => u.isAnonymous).thenReturn(isAnonymous);
      when(() => u.emailVerified).thenReturn(emailVerified);
      when(() => u.providerData).thenReturn(providerData);
      when(() => u.updateDisplayName(any())).thenAnswer((_) async {});
      when(() => u.sendEmailVerification()).thenAnswer((_) async {});
      when(() => u.reload()).thenAnswer((_) async {});
      return u;
    }

    test('Successful login initializes profile when Firestore is available',
        () async {
      final user = buildUser(
        uid: 'uid-login-ok',
        email: 'alice@example.com',
        displayName: 'Alice',
      );
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(
        () => mockAuth.signInWithEmailAndPassword(
          email: 'alice@example.com',
          password: 'password123',
        ),
      ).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(user);
        firebaseUserStream.add(user);
        return cred;
      });
      when(() => userDocSnap.exists).thenReturn(false);
      when(() => userDocRef.get()).thenAnswer((_) async => userDocSnap);

      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(initialized: true, usingEmulator: false),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(authControllerProvider.notifier)
          .signInWithEmail('alice@example.com', 'password123');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ok, isTrue);
      expect(container.read(profileBootstrapProvider).status,
          ProfileBootstrapStatus.ready);
      expect(container.read(profileBootstrapProvider).uid, 'uid-login-ok');
      verify(() => userDocRef.set(any())).called(1);
    });

    test(
        'Login succeeds and preserves signed-in session when Firestore is unavailable, then retries cleanly',
        () async {
      final user = buildUser(
        uid: 'uid-offline-login',
        email: 'bob@example.com',
        displayName: 'Bob',
      );
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(
        () => mockAuth.signInWithEmailAndPassword(
          email: 'bob@example.com',
          password: 'password123',
        ),
      ).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(user);
        firebaseUserStream.add(user);
        return cred;
      });
      when(() => mockAuth.signOut()).thenAnswer((_) async {});
      when(() => userDocRef.get()).thenThrow(
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'Client is offline',
        ),
      );

      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(initialized: true, usingEmulator: false),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(authControllerProvider.notifier)
          .signInWithEmail('bob@example.com', 'password123');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ok, isTrue);
      expect(container.read(authControllerProvider).hasError, isFalse);
      verifyNever(() => mockAuth.signOut());

      final pending = container.read(profileBootstrapProvider);
      expect(pending.status, ProfileBootstrapStatus.pendingRetry);
      expect(pending.uid, 'uid-offline-login');
      expect(pending.message, contains('cloud profile setup is pending'));

      // Now Firestore recovers and retry initializes the profile cleanly.
      when(() => userDocSnap.exists).thenReturn(false);
      when(() => userDocRef.get()).thenAnswer((_) async => userDocSnap);

      final retried =
          await container.read(profileBootstrapProvider.notifier).retry();
      expect(retried, isTrue);
      expect(container.read(profileBootstrapProvider).status,
          ProfileBootstrapStatus.ready);
      verify(() => userDocRef.set(any())).called(1);
    });

    test('Registration succeeds even when Firestore bootstrap fails', () async {
      final user = buildUser(
        uid: 'uid-reg-offline',
        email: 'new@example.com',
        displayName: 'NewUser',
      );
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(
        () => mockAuth.createUserWithEmailAndPassword(
          email: 'new@example.com',
          password: 'password123',
        ),
      ).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(user);
        firebaseUserStream.add(user);
        return cred;
      });
      when(() => userDocRef.get()).thenThrow(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      );

      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(initialized: true, usingEmulator: false),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(authControllerProvider.notifier)
          .registerWithEmail(
            email: 'new@example.com',
            password: 'password123',
            username: 'NewUser',
          );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ok, isTrue);
      expect(container.read(profileBootstrapProvider).status,
          ProfileBootstrapStatus.pendingRetry);
      verifyNever(() => mockAuth.signOut());
    });

    test(
        'Session restoration runs idempotent bootstrap without overwriting existing profile data or creating duplicates',
        () async {
      final user = buildUser(
        uid: 'uid-restored',
        email: 'restored@example.com',
        displayName: 'Restored',
      );
      when(() => mockAuth.currentUser).thenReturn(user);
      when(() => userDocSnap.exists).thenReturn(true);
      when(() => userDocSnap.data()).thenReturn({
        'uid': 'uid-restored',
        'username': 'CustomName',
        'xp': 420,
        'level': 3,
        'isGuest': false,
      });
      when(() => userDocRef.get()).thenAnswer((_) async => userDocSnap);

      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(initialized: true, usingEmulator: false),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
      addTearDown(container.dispose);

      container.read(profileBootstrapProvider);
      firebaseUserStream.add(user);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Concurrent duplicate checks collapse and never overwrite existing doc.
      await Future.wait([
        profileRepo.ensureUserProfileInitialized(),
        profileRepo.ensureUserProfileInitialized(),
      ]);

      expect(container.read(profileBootstrapProvider).status,
          ProfileBootstrapStatus.ready);
      verifyNever(() => userDocRef.set(any()));
      verifyNever(() => userDocRef.update(any()));
    });

    test(
        'Guest authentication and guest-to-permanent email linking preserve UID and avoid duplicate accounts',
        () async {
      final guestUser = buildUser(
        uid: 'uid-guest-42',
        displayName: 'Guest_UID-G',
        isAnonymous: true,
      );
      final anonCred = _MockUserCredential();
      when(() => anonCred.user).thenReturn(guestUser);
      when(() => mockAuth.signInAnonymously()).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(guestUser);
        firebaseUserStream.add(guestUser);
        return anonCred;
      });

      final linkedUser = buildUser(
        uid: 'uid-guest-42',
        email: 'upgraded@example.com',
        displayName: 'UpgradedScholar',
        isAnonymous: false,
      );
      final linkedCred = _MockUserCredential();
      when(() => linkedCred.user).thenReturn(linkedUser);
      when(() => guestUser.linkWithCredential(any())).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(linkedUser);
        firebaseUserStream.add(linkedUser);
        return linkedCred;
      });

      when(() => userDocSnap.exists).thenReturn(false);
      when(() => userDocRef.get()).thenAnswer((_) async => userDocSnap);

      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(initialized: true, usingEmulator: false),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
      addTearDown(container.dispose);

      final guestOk = await container
          .read(authControllerProvider.notifier)
          .signInAsGuest();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(guestOk, isTrue);

      // Existing Firestore doc now has isGuest: true.
      when(() => userDocSnap.exists).thenReturn(true);
      when(() => userDocSnap.data()).thenReturn({
        'uid': 'uid-guest-42',
        'username': 'Guest_UID-G',
        'xp': 120,
        'level': 1,
        'isGuest': true,
      });

      final upgradeOk = await container
          .read(authControllerProvider.notifier)
          .linkGuestWithEmail(
            email: 'upgraded@example.com',
            password: 'strongPassword1',
            username: 'UpgradedScholar',
          );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(upgradeOk, isTrue);
      verifyNever(() => mockAuth.createUserWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ));
      verify(() => guestUser.linkWithCredential(any())).called(1);

      final updatedFields =
          verify(() => userDocRef.update(captureAny())).captured.single
              as Map<Object?, Object?>;
      expect(updatedFields['isGuest'], isFalse);
      expect(updatedFields['email'], 'upgraded@example.com');
      expect(updatedFields['username'], 'UpgradedScholar');
      expect(updatedFields.containsKey('xp'), isFalse);

      // Linking fails cleanly if email is already registered to another account.
      final nonGuest = buildUser(
        uid: 'uid-guest-42',
        email: 'upgraded@example.com',
        isAnonymous: false,
      );
      when(() => mockAuth.currentUser).thenReturn(nonGuest);
      final failNonGuest = await container
          .read(authControllerProvider.notifier)
          .linkGuestWithEmail(
            email: 'other@example.com',
            password: 'password123',
          );
      expect(failNonGuest, isFalse);
      expect(
        container.read(authControllerProvider).error.toString(),
        contains('guest'),
      );
    });

    test('AuthController distinguishes errors without leaking raw exceptions',
        () async {
      final cases = <String, String>{
        'invalid-credential': 'Incorrect email or password',
        'email-already-in-use': 'already exists',
        'network-request-failed': 'Network unavailable',
        'operation-not-allowed': 'temporarily unavailable|currently unavailable',
      };

      for (final entry in cases.entries) {
        when(
          () => mockAuth.signInWithEmailAndPassword(
            email: 'u@example.com',
            password: 'bad',
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: entry.key,
            message: 'RAW_INTERNAL_STACK_SECRET',
          ),
        );

        final ctrl = AuthController(authRepo);
        final ok = await ctrl.signInWithEmail('u@example.com', 'bad');
        expect(ok, isFalse);
        final errText = ctrl.state.error.toString();
        expect(errText, isNot(contains('RAW_INTERNAL_STACK_SECRET')));
        expect(errText, matches(RegExp(entry.value, caseSensitive: false)));
      }

      // Account linking collision error check
      final guest = buildUser(uid: 'g1', isAnonymous: true);
      when(() => mockAuth.currentUser).thenReturn(guest);
      when(() => guest.linkWithCredential(any())).thenThrow(
        FirebaseAuthException(
          code: 'credential-already-in-use',
          message: 'RAW_INTERNAL_TOKEN',
        ),
      );
      final linkCtrl = AuthController(authRepo);
      final linkOk = await linkCtrl.linkGuestWithEmail(
        email: 'taken@example.com',
        password: 'password123',
      );
      expect(linkOk, isFalse);
      expect(linkCtrl.state.error.toString(), contains('already linked'));
      expect(
        linkCtrl.state.error.toString(),
        isNot(contains('RAW_INTERNAL_TOKEN')),
      );
    });

    test('Firebase-disabled mode works with UnconfiguredAuthRepository', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final repo = container.read(authRepositoryProvider);
      expect(repo, isA<UnconfiguredAuthRepository>());
      expect(repo.currentUser, isNull);
      await expectLater(() => repo.signInWithEmail(email: 'a@b.com', password: 'pw'),
          throwsStateError);
      await expectLater(() => repo.signInAsGuest(), throwsStateError);
      await expectLater(
        () => repo.linkGuestWithEmail(email: 'a@b.com', password: 'password123'),
        throwsStateError,
      );
      await repo.signOut();
    });

    testWidgets(
        'UI handles offline Firestore login navigation and Settings logout + retry cleanly',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);

      final user = buildUser(
        uid: 'uid-ui-1',
        email: 'ui@example.com',
        displayName: 'UIPlayer',
      );
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(
        () => mockAuth.signInWithEmailAndPassword(
          email: 'ui@example.com',
          password: 'password123',
        ),
      ).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(user);
        firebaseUserStream.add(user);
        return cred;
      });
      when(() => mockAuth.signOut()).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(null);
        firebaseUserStream.add(null);
      });
      when(() => userDocRef.get()).thenThrow(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      );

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
            authRepositoryProvider.overrideWithValue(authRepo),
            profileRepositoryProvider.overrideWithValue(profileRepo),
          ],
          child: const NotebookClubApp(allowFontFetching: false),
        ),
      );
      await tester.pumpAndSettle();

      // Open /auth and sign in while Firestore is down -> still reaches Dashboard!
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DashboardScreen)),
      );
      container.read(appRouterProvider).go('/auth');
      await tester.pumpAndSettle();
      expect(find.byType(AuthScreen), findsOneWidget);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'ui@example.com');
      await tester.enterText(fields.at(1), 'password123');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();

      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(
        container.read(profileBootstrapProvider).status,
        ProfileBootstrapStatus.pendingRetry,
      );

      // Settings shows pending retry notice and Log Out clears session -> /auth.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Retry Cloud Profile Setup'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Log Out'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();

      verify(() => mockAuth.signOut()).called(1);
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(
        container.read(profileBootstrapProvider).status,
        ProfileBootstrapStatus.idle,
      );
    });
  });
}
