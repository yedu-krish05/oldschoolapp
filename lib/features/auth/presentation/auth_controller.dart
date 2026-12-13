import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/auth/data/firebase_auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';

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

enum ProfileBootstrapStatus {
  idle,
  initializing,
  ready,
  pendingRetry,
}

class ProfileBootstrapState extends Equatable {
  const ProfileBootstrapState({
    this.status = ProfileBootstrapStatus.idle,
    this.uid,
    this.preferredUsername,
    this.message,
  });

  final ProfileBootstrapStatus status;
  final String? uid;
  final String? preferredUsername;
  final String? message;

  bool get isPending => status == ProfileBootstrapStatus.pendingRetry;
  bool get isInitializing => status == ProfileBootstrapStatus.initializing;

  @override
  List<Object?> get props => [status, uid, preferredUsername, message];
}

class ProfileBootstrapNotifier extends StateNotifier<ProfileBootstrapState> {
  ProfileBootstrapNotifier(this._ref) : super(const ProfileBootstrapState());

  final Ref _ref;
  AppUser? _activeUser;
  String? _lastPreferredUsername;

  Future<bool> ensureInitializedForUser(
    AppUser? user, {
    String? preferredUsername,
    bool forceRetry = false,
  }) async {
    _activeUser = user;
    if (preferredUsername != null && preferredUsername.trim().isNotEmpty) {
      _lastPreferredUsername = preferredUsername.trim();
    }

    final profileRepo = _ref.read(profileRepositoryProvider);
    if (user == null || profileRepo == null) {
      reset();
      return false;
    }

    if (user.requiresEmailVerification) {
      // Defer cloud profile bootstrap until the email is verified. The
      // auth-state listener re-invokes this once verification succeeds.
      // Deliberately no reset(): keep _activeUser for the later retry.
      return false;
    }

    if (!forceRetry &&
        state.uid == user.uid &&
        (state.status == ProfileBootstrapStatus.ready ||
            state.status == ProfileBootstrapStatus.initializing)) {
      return state.status == ProfileBootstrapStatus.ready;
    }

    state = ProfileBootstrapState(
      status: ProfileBootstrapStatus.initializing,
      uid: user.uid,
      preferredUsername: _lastPreferredUsername ?? user.displayName,
    );

    try {
      await profileRepo.ensureUserProfileInitialized(
        preferredUsername: _lastPreferredUsername ?? user.displayName,
        email: user.email,
        isGuest: user.isAnonymous,
      );
      if (!mounted) return true;
      state = ProfileBootstrapState(
        status: ProfileBootstrapStatus.ready,
        uid: user.uid,
        preferredUsername: _lastPreferredUsername ?? user.displayName,
      );
      return true;
    } catch (e) {
      debugPrint('Cloud profile bootstrap deferred (${user.uid}): $e');
      if (!mounted) return false;
      state = ProfileBootstrapState(
        status: ProfileBootstrapStatus.pendingRetry,
        uid: user.uid,
        preferredUsername: _lastPreferredUsername ?? user.displayName,
        message:
            'Signed in, but cloud profile setup is pending because Firestore is temporarily unavailable. Local games keep working and you can retry setup.',
      );
      return false;
    }
  }

  Future<bool> retry() {
    final user = _activeUser ?? _ref.read(authStateProvider).valueOrNull;
    return ensureInitializedForUser(
      user,
      preferredUsername: _lastPreferredUsername,
      forceRetry: true,
    );
  }

  void reset() {
    _activeUser = null;
    _lastPreferredUsername = null;
    if (mounted) {
      state = const ProfileBootstrapState();
    }
  }
}

final profileBootstrapProvider =
    StateNotifierProvider<ProfileBootstrapNotifier, ProfileBootstrapState>(
  (ref) {
    final notifier = ProfileBootstrapNotifier(ref);

    // Ensure restored authenticated sessions retry/complete idempotent profile setup
    // without blocking navigation or signing out if Firestore is unavailable.
    String? verificationRefreshUid;

    // A restored unverified session carries a stale emailVerified=false.
    // Reload once per uid so a link clicked while the app was closed
    // takes effect without user interaction (and without looping: the
    // refreshed emission is still unverified, but the guard blocks a
    // second reload; the verify screen's button remains available).
    void maybeRefreshVerification(AppUser user) {
      if (!user.requiresEmailVerification) return;
      if (verificationRefreshUid == user.uid) return;
      verificationRefreshUid = user.uid;
      unawaited(
        ref
            .read(authRepositoryProvider)
            .refreshCurrentUser()
            .catchError((_) => null),
      );
    }

    final initialUser = ref.read(authStateProvider).valueOrNull;
    if (initialUser != null) {
      maybeRefreshVerification(initialUser);
      unawaited(Future.microtask(() => notifier.ensureInitializedForUser(initialUser)));
    }
    ref.listen<AsyncValue<AppUser?>>(authStateProvider, (prev, next) {
      final user = next.valueOrNull;
      if (user == null) {
        if (next.hasValue) {
          verificationRefreshUid = null;
          notifier.reset();
        }
        return;
      }
      maybeRefreshVerification(user);
      unawaited(notifier.ensureInitializedForUser(user));
    });

    return notifier;
  },
);

class AuthController extends StateNotifier<AsyncValue<void>> {
  AuthController(this._repo, {ProfileBootstrapNotifier? bootstrap})
      : _bootstrap = bootstrap,
        super(const AsyncData(null));

  final AuthRepository _repo;
  final ProfileBootstrapNotifier? _bootstrap;

  Future<bool> signInWithEmail(String email, String password) async {
    state = const AsyncLoading();
    try {
      final user = await _repo.signInWithEmail(
        email: email,
        password: password,
      );
      if (mounted) state = const AsyncData(null);
      unawaited(_bootstrap?.ensureInitializedForUser(user));
      return true;
    } catch (e, st) {
      if (mounted) state = AsyncError(_friendlyAuthError(e), st);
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
      final user = await _repo.registerWithEmail(
        email: email,
        password: password,
        username: username,
      );
      if (mounted) state = const AsyncData(null);
      unawaited(
        _bootstrap?.ensureInitializedForUser(
          user,
          preferredUsername: username.trim(),
        ),
      );
      return true;
    } catch (e, st) {
      if (mounted) state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> signInWithGoogle() async {
    state = const AsyncLoading();
    try {
      final user = await _repo.signInWithGoogle();
      if (mounted) state = const AsyncData(null);
      unawaited(
        _bootstrap?.ensureInitializedForUser(
          user,
          preferredUsername: user.displayName,
        ),
      );
      return true;
    } catch (e, st) {
      if (mounted) state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> signInAsGuest({String? username}) async {
    state = const AsyncLoading();
    try {
      final user = await _repo.signInAsGuest(username: username);
      if (mounted) state = const AsyncData(null);
      unawaited(
        _bootstrap?.ensureInitializedForUser(
          user,
          preferredUsername: username?.trim().isNotEmpty == true
              ? username!.trim()
              : user.displayName,
        ),
      );
      return true;
    } catch (e, st) {
      if (mounted) state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> linkGuestWithEmail({
    required String email,
    required String password,
    String? username,
  }) async {
    state = const AsyncLoading();
    try {
      final user = await _repo.linkGuestWithEmail(
        email: email,
        password: password,
        username: username,
      );
      if (mounted) state = const AsyncData(null);
      unawaited(
        _bootstrap?.ensureInitializedForUser(
          user,
          preferredUsername: username?.trim().isNotEmpty == true
              ? username!.trim()
              : user.displayName,
          forceRetry: true,
        ),
      );
      return true;
    } catch (e, st) {
      if (mounted) state = AsyncError(_friendlyAuthError(e, isLinking: true), st);
      return false;
    }
  }

  Future<bool> sendPasswordReset(String email) async {
    state = const AsyncLoading();
    try {
      await _repo.sendPasswordReset(email);
      if (mounted) state = const AsyncData(null);
      return true;
    } catch (e, st) {
      if (mounted) state = AsyncError(_friendlyAuthError(e), st);
      return false;
    }
  }

  Future<bool> sendEmailVerification() async {
    state = const AsyncLoading();
    try {
      await _repo.sendEmailVerification();
      if (mounted) state = const AsyncData(null);
      return true;
    } catch (e, st) {
      if (mounted) {
        state = AsyncError(
          _friendlyAuthError(e, isSendingVerification: true),
          st,
        );
      }
      return false;
    }
  }

  /// Reloads the signed-in user so a just-clicked verification link takes
  /// effect, emitting the refreshed user through the auth stream.
  /// Returns true when no verification is required anymore. With
  /// [silent] (app-resume path) failures never surface as errors and
  /// no reload is attempted when verification is not required.
  Future<bool> refreshEmailVerification({bool silent = false}) async {
    final current = _repo.currentUser;
    if (current == null) return true;
    // Silent (resume) path: skip the reload entirely when verification
    // is not required. Explicit "Check Again" always reloads — the
    // cached emailVerified flag is stale until reload() runs.
    if (silent && !current.requiresEmailVerification) return true;
    try {
      final refreshed = await _repo.refreshCurrentUser();
      if (mounted && !silent) state = const AsyncData(null);
      return refreshed != null && !refreshed.requiresEmailVerification;
    } catch (e, st) {
      if (mounted && !silent) {
        state = AsyncError(
          _friendlyAuthError(e, isSendingVerification: true),
          st,
        );
      }
      return false;
    }
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    try {
      await _repo.signOut();
      _bootstrap?.reset();
    } finally {
      if (mounted) state = const AsyncData(null);
    }
  }

  static String _friendlyAuthError(
    Object error, {
    bool isLinking = false,
    bool isSendingVerification = false,
  }) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'That email address does not look valid.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Incorrect email or password.';
        case 'email-already-in-use':
          return isLinking
              ? 'That email is already registered to another account. Use a different email or sign in directly.'
              : 'An account already exists with that email.';
        case 'credential-already-in-use':
          return 'That email is already linked to another account. Use a different email or sign out first.';
        case 'provider-already-linked':
          return 'This guest account already has an email sign-in method linked.';
        case 'requires-recent-login':
          return 'Please sign in again before completing this account update.';
        case 'weak-password':
          return 'Choose a stronger password (at least 6 characters).';
        case 'network-request-failed':
        case 'unavailable':
          return 'Network unavailable. Check your internet connection and try again.';
        case 'too-many-requests':
          return 'Too many authentication attempts. Wait a moment and try again.';
        case 'user-disabled':
          return 'This account has been disabled. Contact support if you believe this is an error.';
        case 'quota-exceeded':
          return 'Verification email limit reached for today. Please try again later.';
        case 'expired-action-code':
          return 'That verification link has expired. Request a new one.';
        case 'invalid-action-code':
          return 'That verification link is invalid. Request a new one.';
        case 'operation-not-allowed':
        case 'internal-error':
        case 'app-not-authorized':
          return 'Authentication service is currently unavailable. Local and LAN games remain playable offline.';
        case 'cancelled':
          return 'Sign-in cancelled.';
        default:
          if (isSendingVerification) {
            return 'Could not send the verification email. Please try again.';
          }
          return isLinking
              ? 'Could not upgrade guest account right now. Please try again.'
              : 'Authentication could not be completed. Please try again.';
      }
    }
    if (error is StateError) {
      final msg = error.message;
      if (msg.contains('disabled') || msg.contains('unavailable')) {
        return 'Authentication service is disabled or unavailable. Local and LAN games work offline.';
      }
      if (msg.contains('guest')) {
        return 'Only active guest accounts can be upgraded here.';
      }
    }
    debugPrint('Unexpected authentication error: $error');
    return isLinking
        ? 'Could not upgrade guest account right now. Please try again.'
        : 'Authentication failed. Please try again or continue with local play.';
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AsyncValue<void>>((ref) {
  return AuthController(
    ref.watch(authRepositoryProvider),
    bootstrap: ref.read(profileBootstrapProvider.notifier),
  );
});
