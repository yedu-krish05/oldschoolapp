import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/auth/data/firebase_auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  if (!fb.initialized) {
    return UnconfiguredAuthRepository();
  }
  return FirebaseAuthRepository();
});

final authStateProvider = StreamProvider<AppUser?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// Explicit opt-in for offline local play when Firebase is unconfigured or user
/// chooses "Local Play Only" on the welcome page.
final localOnlyModeProvider = StateProvider<bool>((ref) => false);

class AuthController extends StateNotifier<AsyncValue<void>> {
  AuthController(this._repo) : super(const AsyncData(null));

  final AuthRepository _repo;

  Future<bool> signInWithEmail(String email, String password) async {
    state = const AsyncLoading();
    try {
      await _repo.signInWithEmail(email: email, password: password);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> registerWithEmail({
    required String email,
    required String password,
    required String username,
  }) async {
    state = const AsyncLoading();
    try {
      await _repo.registerWithEmail(
        email: email,
        password: password,
        username: username,
      );
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> signInWithGoogle() async {
    state = const AsyncLoading();
    try {
      await _repo.signInWithGoogle();
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> signInAsGuest({String? username}) async {
    state = const AsyncLoading();
    try {
      await _repo.signInAsGuest(username: username);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> sendPasswordReset(String email) async {
    state = const AsyncLoading();
    try {
      await _repo.sendPasswordReset(email);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    await _repo.signOut();
    state = const AsyncData(null);
  }

  static String _friendlyAuthError(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'That email address does not look valid.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Incorrect email or password.';
        case 'email-already-in-use':
          return 'An account already exists with that email.';
        case 'weak-password':
          return 'Choose a stronger password (at least 6 characters).';
        case 'network-request-failed':
          return 'Network error. Check your connection or emulator.';
        case 'cancelled':
          return 'Sign-in cancelled.';
        default:
          return error.message ?? 'Authentication failed (${error.code}).';
      }
    }
    return error.toString();
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AsyncValue<void>>((ref) {
  return AuthController(ref.watch(authRepositoryProvider));
});
