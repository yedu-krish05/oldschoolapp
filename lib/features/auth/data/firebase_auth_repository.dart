import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:the_notebook_club/features/auth/domain/auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    FirebaseAuth? auth,
    GoogleSignIn? googleSignIn,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _googleSignIn = googleSignIn ?? GoogleSignIn();

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;
  final _userRefreshController = StreamController<AppUser?>.broadcast();

  AppUser? _mapUser(
    User? user, {
    String? fallbackDisplayName,
    String? fallbackEmail,
    bool? fallbackIsAnonymous,
  }) {
    if (user == null) return null;
    final resolvedName =
        (user.displayName != null && user.displayName!.trim().isNotEmpty)
            ? user.displayName!.trim()
            : fallbackDisplayName;
    final resolvedEmail =
        (user.email != null && user.email!.trim().isNotEmpty)
            ? user.email!.trim()
            : fallbackEmail;
    return AppUser(
      uid: user.uid,
      email: resolvedEmail,
      displayName: resolvedName,
      isAnonymous: fallbackIsAnonymous ?? user.isAnonymous,
      providerIds: user.providerData.map((e) => e.providerId).toList(),
      emailVerified: user.emailVerified,
    );
  }

  @override
  Stream<AppUser?> authStateChanges() {
    return Stream<AppUser?>.multi((controller) {
      final authSub = _auth.authStateChanges().listen(
            (u) => controller.add(_mapUser(u)),
            onError: controller.addError,
          );
      final refreshSub = _userRefreshController.stream.listen(
            controller.add,
            onError: controller.addError,
          );
      controller.onCancel = () async {
        await authSub.cancel();
        await refreshSub.cancel();
      };
    });
  }

  @override
  AppUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = cred.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'internal-error',
        message: 'Sign-in did not return an authenticated account.',
      );
    }
    return _mapUser(user)!;
  }

  @override
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
    required String username,
  }) async {
    final trimmedName = username.trim();
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = cred.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'internal-error',
        message: 'Registration did not return an authenticated account.',
      );
    }
    await _trySendVerificationEmail(user);
    if (trimmedName.isNotEmpty) {
      try {
        await user.updateDisplayName(trimmedName);
        await user.reload();
      } catch (_) {
        // Non-fatal: the Firebase account was already created cleanly.
      }
    }
    final mapped = _mapUser(
      _auth.currentUser ?? user,
      fallbackDisplayName: trimmedName.isNotEmpty ? trimmedName : null,
    )!;
    if (!_userRefreshController.isClosed) {
      _userRefreshController.add(mapped);
    }
    return mapped;
  }

  @override
  Future<void> sendPasswordReset(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  @override
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('No signed-in user to send a verification email to.');
    }
    await user.sendEmailVerification();
  }

  @override
  Future<AppUser?> refreshCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    await user.reload();
    final mapped = _mapUser(_auth.currentUser ?? user);
    // authStateChanges() does not emit on reload(); push the refreshed
    // user (notably emailVerified) through the manual refresh channel.
    if (mapped != null && !_userRefreshController.isClosed) {
      _userRefreshController.add(mapped);
    }
    return mapped;
  }

  /// Best-effort verification email: a delivery failure must never destroy
  /// a successfully created/linked account. The user can resend later
  /// from the verification screen.
  Future<void> _trySendVerificationEmail(User user) async {
    try {
      await user.sendEmailVerification();
    } catch (_) {
      // Non-fatal by design (see above).
    }
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    final account = await _googleSignIn.signIn();
    if (account == null) {
      throw FirebaseAuthException(
        code: 'cancelled',
        message: 'Google sign-in was cancelled.',
      );
    }
    final googleAuth = await account.authentication;
    final oauthCred = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    final cred = await _auth.signInWithCredential(oauthCred);
    final user = cred.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'internal-error',
        message: 'Google sign-in did not return an authenticated account.',
      );
    }
    return _mapUser(user)!;
  }

  @override
  Future<AppUser> signInAsGuest({String? username}) async {
    final cred = await _auth.signInAnonymously();
    final user = cred.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'internal-error',
        message: 'Guest sign-in did not return an authenticated account.',
      );
    }
    final shortUid = user.uid.length >= 5
        ? user.uid.substring(0, 5).toUpperCase()
        : user.uid.toUpperCase();
    final guestName = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : 'Guest_$shortUid';
    try {
      await user.updateDisplayName(guestName);
    } catch (_) {
      // Non-fatal: guest auth session remains valid.
    }
    return _mapUser(
      _auth.currentUser ?? user,
      fallbackDisplayName: guestName,
    )!;
  }

  @override
  Future<AppUser> linkGuestWithEmail({
    required String email,
    required String password,
    String? username,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in as a guest before upgrading your account.');
    }
    if (!user.isAnonymous) {
      throw StateError('Only guest accounts can be upgraded with an email.');
    }
    final trimmedEmail = email.trim();
    final trimmedName = username?.trim() ?? '';
    final credential = EmailAuthProvider.credential(
      email: trimmedEmail,
      password: password,
    );
    final linkedCred = await user.linkWithCredential(credential);
    final linkedUser = linkedCred.user ?? user;
    await _trySendVerificationEmail(linkedUser);
    if (trimmedName.isNotEmpty) {
      try {
        await linkedUser.updateDisplayName(trimmedName);
        await linkedUser.reload();
      } catch (_) {}
    }
    final mapped = _mapUser(
      _auth.currentUser ?? linkedUser,
      fallbackDisplayName: trimmedName.isNotEmpty ? trimmedName : null,
      fallbackEmail: trimmedEmail,
      fallbackIsAnonymous: false,
    )!;
    if (!_userRefreshController.isClosed) {
      _userRefreshController.add(mapped);
    }
    return mapped;
  }

  @override
  Future<void> signOut() async {
    final hasGoogle = _auth.currentUser?.providerData
            .any((p) => p.providerId == 'google.com') ??
        false;
    if (hasGoogle) {
      try {
        await _googleSignIn.signOut().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    await _auth.signOut();
  }
}

/// Offline / unconfigured fallback AuthRepository when Firebase has not yet
/// been initialized (e.g., default offline mode or before running setup).
/// Does NOT pretend to authenticate with a backend; clearly supports local play
/// mode while reporting unconfigured Firebase status.
class UnconfiguredAuthRepository implements AuthRepository {
  @override
  Stream<AppUser?> authStateChanges() => Stream.value(null);

  @override
  AppUser? get currentUser => null;

  Never _unconfigured() {
    throw StateError(
      'Firebase authentication is disabled or unavailable in this build.',
    );
  }

  @override
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
    required String username,
  }) async =>
      _unconfigured();

  @override
  Future<void> sendPasswordReset(String email) async => _unconfigured();

  @override
  Future<void> sendEmailVerification() async => _unconfigured();

  @override
  // Nobody is ever signed in in unconfigured mode; null keeps the
  // app-resume refresh hook a safe no-op.
  Future<AppUser?> refreshCurrentUser() async => null;

  @override
  Future<AppUser> signInAsGuest({String? username}) async => _unconfigured();

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async =>
      _unconfigured();

  @override
  Future<AppUser> signInWithGoogle() async => _unconfigured();

  @override
  Future<AppUser> linkGuestWithEmail({
    required String email,
    required String password,
    String? username,
  }) async =>
      _unconfigured();

  @override
  Future<void> signOut() async {}
}
