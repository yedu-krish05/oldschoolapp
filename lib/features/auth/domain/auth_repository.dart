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
