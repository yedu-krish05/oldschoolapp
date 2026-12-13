import 'package:the_notebook_club/features/auth/domain/auth_user.dart';

abstract class AuthRepository {
  Stream<AppUser?> authStateChanges();
  AppUser? get currentUser;

  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  });

  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
    required String username,
  });

  Future<void> sendPasswordReset(String email);

  /// Sends a verification email to the currently signed-in user.
  /// Throws when there is no signed-in user.
  Future<void> sendEmailVerification();

  /// Reloads the current Firebase user so [AppUser.emailVerified] reflects
  /// server state, emits the refreshed user on [authStateChanges], and
  /// returns it. Returns null when nobody is signed in.
  Future<AppUser?> refreshCurrentUser();

  Future<AppUser> signInWithGoogle();

  Future<AppUser> signInAsGuest({String? username});

  /// Links an active anonymous/guest user to an email/password credential
  /// while preserving the exact same Firebase UID.
  Future<AppUser> linkGuestWithEmail({
    required String email,
    required String password,
    String? username,
  });

  Future<void> signOut();
}
