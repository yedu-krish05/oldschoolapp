import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/auth/data/firebase_auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_screen.dart';
import 'package:the_notebook_club/features/auth/presentation/verify_email_screen.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/main.dart';

class _MockFirebaseAuth extends Mock implements FirebaseAuth {}

class _MockFirebaseUser extends Mock implements User {}

class _MockUserCredential extends Mock implements UserCredential {}

class _MockUserInfo extends Mock implements UserInfo {}

class _FakeAuthCredential extends Fake implements AuthCredential {}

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
    registerFallbackValue(_FakeAuthCredential());
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('Phase 18 email verification', () {
    late _MockFirebaseAuth mockAuth;
    late _MockFirestore mockFirestore;
    late _MockUsersCollection usersCol;
    late _MockUserDocRef userDocRef;
    late _MockUserDocSnap userDocSnap;
    late StreamController<User?> firebaseUserStream;
    late FirebaseAuthRepository authRepo;
    late ProfileRepository profileRepo;

    _MockUserInfo providerInfo(String providerId) {
      final info = _MockUserInfo();
      when(() => info.providerId).thenReturn(providerId);
      return info;
    }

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

    _MockFirebaseUser unverifiedEmailUser({
      String uid = 'uid-unverified',
      String email = 'new@example.com',
    }) {
      return buildUser(
        uid: uid,
        email: email,
        displayName: 'NewUser',
        providerData: [providerInfo('password')],
      );
    }

    setUp(() {
      mockAuth = _MockFirebaseAuth();
      mockFirestore = _MockFirestore();
      usersCol = _MockUsersCollection();
      userDocRef = _MockUserDocRef();
      userDocSnap = _MockUserDocSnap();
      firebaseUserStream = StreamController<User?>.broadcast();

      when(
        () => mockAuth.authStateChanges(),
      ).thenAnswer((_) => firebaseUserStream.stream);
      when(() => mockFirestore.collection('users')).thenReturn(usersCol);
      when(() => usersCol.doc(any())).thenReturn(userDocRef);
      when(
        () => userDocRef.snapshots(),
      ).thenAnswer((_) => const Stream.empty());
      when(() => userDocRef.set(any())).thenAnswer((_) async {});
      when(() => userDocRef.update(any())).thenAnswer((_) async {});
      when(() => userDocSnap.exists).thenReturn(false);
      when(() => userDocRef.get()).thenAnswer((_) async => userDocSnap);

      authRepo = FirebaseAuthRepository(auth: mockAuth);
      profileRepo = ProfileRepository(firestore: mockFirestore, auth: mockAuth);
    });

    tearDown(() async {
      await firebaseUserStream.close();
    });

    ProviderContainer makeContainer() {
      final container = ProviderContainer(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(
              initialized: true,
              usingEmulator: false,
            ),
          ),
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> pumpApp(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);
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
    }

    test('AppUser.requiresEmailVerification predicate matrix', () {
      // Unverified email/password account: gated.
      expect(
        const AppUser(
          uid: 'a',
          email: 'a@example.com',
          providerIds: ['password'],
        ).requiresEmailVerification,
        isTrue,
      );
      // Verified email/password account: passes.
      expect(
        const AppUser(
          uid: 'a',
          email: 'a@example.com',
          providerIds: ['password'],
          emailVerified: true,
        ).requiresEmailVerification,
        isFalse,
      );
      // Guest (anonymous) even with a password provider linked flag absent.
      expect(
        const AppUser(uid: 'g', isAnonymous: true).requiresEmailVerification,
        isFalse,
      );
      // Google sign-in: exempt even if emailVerified reads false.
      expect(
        const AppUser(
          uid: 'go',
          email: 'g@example.com',
          providerIds: ['google.com'],
        ).requiresEmailVerification,
        isFalse,
      );
      // Email present but no password provider (e.g. partial data): exempt.
      expect(
        const AppUser(
          uid: 'x',
          email: 'x@example.com',
        ).requiresEmailVerification,
        isFalse,
      );
    });

    test('registration sends verification email', () async {
      final user = buildUser(
        uid: 'uid-reg',
        email: 'new@example.com',
        displayName: 'NewUser',
        providerData: [providerInfo('password')],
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
        return cred;
      });

      final mapped = await authRepo.registerWithEmail(
        email: 'new@example.com',
        password: 'password123',
        username: 'NewUser',
      );

      verify(() => user.sendEmailVerification()).called(1);
      expect(mapped.uid, 'uid-reg');
      expect(mapped.requiresEmailVerification, isTrue);
    });

    test('registration survives verification-email delivery failure', () async {
      final user = buildUser(
        uid: 'uid-reg-fail',
        email: 'new@example.com',
        displayName: 'NewUser',
        providerData: [providerInfo('password')],
      );
      when(
        () => user.sendEmailVerification(),
      ).thenThrow(FirebaseAuthException(code: 'too-many-requests'));
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(
        () => mockAuth.createUserWithEmailAndPassword(
          email: 'new@example.com',
          password: 'password123',
        ),
      ).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(user);
        return cred;
      });

      // Best-effort: account creation must not fail.
      final mapped = await authRepo.registerWithEmail(
        email: 'new@example.com',
        password: 'password123',
        username: 'NewUser',
      );
      expect(mapped.uid, 'uid-reg-fail');
    });

    test(
      'refreshCurrentUser reload flips emailVerified false to true',
      () async {
        var verified = false;
        final user = unverifiedEmailUser(uid: 'uid-flip');
        when(() => user.emailVerified).thenAnswer((_) => verified);
        when(() => mockAuth.currentUser).thenReturn(user);

        final before = await authRepo.refreshCurrentUser();
        expect(before?.emailVerified, isFalse);
        expect(before?.requiresEmailVerification, isTrue);

        verified = true;
        final emissions = <AppUser?>[];
        final sub = authRepo.authStateChanges().listen(emissions.add);
        addTearDown(sub.cancel);

        final after = await authRepo.refreshCurrentUser();
        expect(after?.emailVerified, isTrue);
        expect(after?.requiresEmailVerification, isFalse);

        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          emissions.any((u) => u?.emailVerified == true),
          isTrue,
          reason: 'refreshed user must be pushed through the refresh channel',
        );
        verify(() => user.reload()).called(2);
      },
    );

    test(
      'guest-to-email linking sends verification and preserves UID',
      () async {
        final guestUser = buildUser(
          uid: 'uid-guest-7',
          displayName: 'Guest_X',
          isAnonymous: true,
        );
        final linkedUser = buildUser(
          uid: 'uid-guest-7',
          email: 'upgraded@example.com',
          displayName: 'Upgraded',
          providerData: [providerInfo('password')],
        );
        final linkedCred = _MockUserCredential();
        when(() => linkedCred.user).thenReturn(linkedUser);
        when(() => mockAuth.currentUser).thenReturn(guestUser);
        when(() => guestUser.linkWithCredential(any())).thenAnswer((_) async {
          when(() => mockAuth.currentUser).thenReturn(linkedUser);
          return linkedCred;
        });

        final mapped = await authRepo.linkGuestWithEmail(
          email: 'upgraded@example.com',
          password: 'password123',
        );

        expect(mapped.uid, 'uid-guest-7');
        verify(() => guestUser.linkWithCredential(any())).called(1);
        verify(() => linkedUser.sendEmailVerification()).called(1);
        expect(mapped.requiresEmailVerification, isTrue);
        verifyNever(
          () => mockAuth.createUserWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        );
      },
    );

    test('unconfigured mode: verification APIs are safe', () async {
      final repo = UnconfiguredAuthRepository();
      expect(await repo.refreshCurrentUser(), isNull);
      await expectLater(() => repo.sendEmailVerification(), throwsStateError);
      expect(repo.currentUser, isNull);
    });

    test('profile bootstrap waits until verification succeeds', () async {
      final container = makeContainer();
      final user = unverifiedEmailUser(uid: 'uid-boot');
      var verified = false;
      when(() => user.emailVerified).thenAnswer((_) => verified);
      when(() => mockAuth.currentUser).thenReturn(user);

      container.read(profileBootstrapProvider);
      firebaseUserStream.add(user);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Gated: no cloud profile write while unverified.
      expect(
        container.read(profileBootstrapProvider).status,
        ProfileBootstrapStatus.idle,
      );
      verifyNever(() => userDocRef.set(any()));

      // User clicks the link; reload now reports verified.
      verified = true;
      await authRepo.refreshCurrentUser();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        container.read(profileBootstrapProvider).status,
        ProfileBootstrapStatus.ready,
      );
      expect(container.read(profileBootstrapProvider).uid, 'uid-boot');
      verify(() => userDocRef.set(any())).called(1);
    });

    testWidgets('unverified email account is gated from the main app', (
      tester,
    ) async {
      final user = unverifiedEmailUser();
      when(() => mockAuth.currentUser).thenReturn(user);

      await pumpApp(tester);
      expect(find.byType(DashboardScreen), findsOneWidget);

      firebaseUserStream.add(user);
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);
      expect(find.textContaining('new@example.com'), findsWidgets);
    });

    testWidgets('verified email account passes the gate', (tester) async {
      final user = buildUser(
        uid: 'uid-verified',
        email: 'ok@example.com',
        displayName: 'Ok',
        emailVerified: true,
        providerData: [providerInfo('password')],
      );
      when(() => mockAuth.currentUser).thenReturn(user);

      await pumpApp(tester);
      firebaseUserStream.add(user);
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });

    testWidgets('guest account is exempt from the gate', (tester) async {
      final guest = buildUser(
        uid: 'uid-guest-ui',
        displayName: 'Guest_X',
        isAnonymous: true,
      );
      when(() => mockAuth.currentUser).thenReturn(guest);

      await pumpApp(tester);
      firebaseUserStream.add(guest);
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });

    testWidgets('Google account is exempt from the gate', (tester) async {
      final googleUser = buildUser(
        uid: 'uid-google',
        email: 'g@example.com',
        displayName: 'Gina',
        providerData: [providerInfo('google.com')],
      );
      when(() => mockAuth.currentUser).thenReturn(googleUser);

      await pumpApp(tester);
      firebaseUserStream.add(googleUser);
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });

    testWidgets('restored unverified session is gated on launch', (
      tester,
    ) async {
      // Single-subscription controller buffers the emission until the
      // app's auth stream subscribes, simulating a restored session.
      final restoredStream = StreamController<User?>(sync: true);
      addTearDown(restoredStream.close);
      when(
        () => mockAuth.authStateChanges(),
      ).thenAnswer((_) => restoredStream.stream);

      final user = unverifiedEmailUser(uid: 'uid-restored-unv');
      when(() => mockAuth.currentUser).thenReturn(user);
      restoredStream.add(user);

      await pumpApp(tester);

      expect(find.byType(VerifyEmailScreen), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);
    });

    testWidgets('signing out from the verification screen reaches /auth', (
      tester,
    ) async {
      final user = unverifiedEmailUser(uid: 'uid-signout');
      when(() => mockAuth.currentUser).thenReturn(user);
      when(() => mockAuth.signOut()).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(null);
        firebaseUserStream.add(null);
      });

      await pumpApp(tester);
      firebaseUserStream.add(user);
      await tester.pumpAndSettle();
      expect(find.byType(VerifyEmailScreen), findsOneWidget);

      await tester.ensureVisible(find.text('Sign Out'));
      await tester.tap(find.text('Sign Out'));
      await tester.pumpAndSettle();

      verify(() => mockAuth.signOut()).called(1);
      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.byType(AuthScreen), findsOneWidget);
    });

    testWidgets('resend enforces a 60-second cooldown', (tester) async {
      final user = unverifiedEmailUser(uid: 'uid-cooldown');
      when(() => mockAuth.currentUser).thenReturn(user);
      firebaseUserStream.add(user);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseStatusProvider.overrideWithValue(
              const FirebaseBootstrapResult(
                initialized: true,
                usingEmulator: false,
              ),
            ),
            authRepositoryProvider.overrideWithValue(authRepo),
            profileRepositoryProvider.overrideWithValue(null),
          ],
          child: const MaterialApp(home: VerifyEmailScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Resend Verification Email'), findsOneWidget);
      await tester.tap(find.text('Resend Verification Email'));
      await tester.pump();
      verify(() => user.sendEmailVerification()).called(1);

      // Cooldown active: countdown label shown, taps are no-ops.
      // (mocktail verify() consumes matched calls, so assert no NEW calls.)
      expect(find.text('Resend in 1:00'), findsOneWidget);
      await tester.tap(find.text('Resend in 1:00'));
      await tester.pump();
      verifyNever(() => user.sendEmailVerification());

      // After 60s the button is usable again.
      await tester.pump(const Duration(seconds: 61));
      expect(find.text('Resend Verification Email'), findsOneWidget);
      await tester.tap(find.text('Resend Verification Email'));
      await tester.pump();
      verify(() => user.sendEmailVerification()).called(1);
    });

    testWidgets('"Check Again" lifts the gate after reload reports verified', (
      tester,
    ) async {
      var verified = false;
      final user = unverifiedEmailUser(uid: 'uid-checkagain');
      when(() => user.emailVerified).thenAnswer((_) => verified);
      when(() => mockAuth.currentUser).thenReturn(user);

      await pumpApp(tester);
      firebaseUserStream.add(user);
      await tester.pumpAndSettle();
      expect(find.byType(VerifyEmailScreen), findsOneWidget);

      // Still unverified: gate stays, friendly hint appears.
      await tester.tap(find.text("I've Verified — Check Again"));
      await tester.pumpAndSettle();
      expect(find.byType(VerifyEmailScreen), findsOneWidget);
      expect(find.textContaining('Not verified yet'), findsOneWidget);

      // Link clicked; reload now reports verified.
      verified = true;
      await tester.tap(find.text("I've Verified — Check Again"));
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });
  });
}
