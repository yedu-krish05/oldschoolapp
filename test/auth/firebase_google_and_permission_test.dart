import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/auth/data/firebase_auth_repository.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';

class _MockFirebaseAuth extends Mock implements FirebaseAuth {}

class _MockFirebaseUser extends Mock implements User {}

class _MockUserCredential extends Mock implements UserCredential {}

class _MockUserInfo extends Mock implements UserInfo {}

class _MockGoogleSignIn extends Mock implements GoogleSignIn {}

class _MockGoogleAccount extends Mock implements GoogleSignInAccount {}

class _MockGoogleAuth extends Mock implements GoogleSignInAuthentication {}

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
    registerFallbackValue(_FakeAuthCredential());
  });

  group('Phase 17.7 Google sign-in and permission handling (mocked)', () {
    late _MockFirebaseAuth mockAuth;
    late _MockFirestore mockFirestore;
    late _MockUsersCollection usersCol;
    late _MockUserDocRef userDocRef;
    late _MockUserDocSnap userDocSnap;
    late StreamController<User?> firebaseUserStream;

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
      when(() => userDocSnap.exists).thenReturn(false);
    });

    tearDown(() async {
      await firebaseUserStream.close();
    });

    test('Google sign-in cancellation raises a typed cancelled error',
        () async {
      final mockGoogle = _MockGoogleSignIn();
      when(() => mockGoogle.signIn()).thenAnswer((_) async => null);

      final repo = FirebaseAuthRepository(
        auth: mockAuth,
        googleSignIn: mockGoogle,
      );

      await expectLater(
        () => repo.signInWithGoogle(),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'cancelled',
          ),
        ),
      );
      verifyNever(() => mockAuth.signInWithCredential(any()));
    });

    test('Google sign-in success maps the provider-verified user', () async {
      final mockGoogle = _MockGoogleSignIn();
      final account = _MockGoogleAccount();
      final googleAuth = _MockGoogleAuth();
      when(() => googleAuth.accessToken).thenReturn('access-token');
      when(() => googleAuth.idToken).thenReturn('id-token');
      when(() => account.authentication).thenAnswer((_) async => googleAuth);
      when(() => mockGoogle.signIn()).thenAnswer((_) async => account);

      final user = buildUser(
        uid: 'uid-google',
        email: 'gina@example.com',
        displayName: 'Gina',
        emailVerified: true,
        providerData: [providerInfo('google.com')],
      );
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(() => mockAuth.signInWithCredential(any()))
          .thenAnswer((_) async => cred);

      final repo = FirebaseAuthRepository(
        auth: mockAuth,
        googleSignIn: mockGoogle,
      );
      final mapped = await repo.signInWithGoogle();

      verify(() => mockAuth.signInWithCredential(any())).called(1);
      expect(mapped.uid, 'uid-google');
      expect(mapped.email, 'gina@example.com');
      expect(mapped.providerIds, contains('google.com'));
      expect(mapped.isAnonymous, isFalse);
      // Provider-verified: never gated by email verification.
      expect(mapped.requiresEmailVerification, isFalse);
    });

    test(
        'permission-denied during profile bootstrap preserves the session '
        'as pendingRetry, then retry succeeds', () async {
      final user = buildUser(
        uid: 'uid-perm-denied',
        email: 'perm@example.com',
        displayName: 'Perm',
        emailVerified: true,
      );
      final cred = _MockUserCredential();
      when(() => cred.user).thenReturn(user);
      when(
        () => mockAuth.signInWithEmailAndPassword(
          email: 'perm@example.com',
          password: 'password123',
        ),
      ).thenAnswer((_) async {
        when(() => mockAuth.currentUser).thenReturn(user);
        firebaseUserStream.add(user);
        return cred;
      });
      when(() => userDocRef.get()).thenThrow(
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        ),
      );

      final authRepo = FirebaseAuthRepository(auth: mockAuth);
      final profileRepo = ProfileRepository(
        firestore: mockFirestore,
        auth: mockAuth,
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
          .signInWithEmail('perm@example.com', 'password123');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ok, isTrue);
      expect(container.read(authControllerProvider).hasError, isFalse);
      verifyNever(() => mockAuth.signOut());
      expect(
        container.read(profileBootstrapProvider).status,
        ProfileBootstrapStatus.pendingRetry,
      );

      // Permissions fixed (e.g. rules deployed): retry initializes cleanly.
      when(() => userDocRef.get()).thenAnswer((_) async => userDocSnap);
      final retried =
          await container.read(profileBootstrapProvider.notifier).retry();
      expect(retried, isTrue);
      expect(
        container.read(profileBootstrapProvider).status,
        ProfileBootstrapStatus.ready,
      );
      verify(() => userDocRef.set(any())).called(1);
    });
  });
}
