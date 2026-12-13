import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:the_notebook_club/features/auth/domain/auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    GoogleSignIn? googleSignIn,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _googleSignIn = googleSignIn ?? GoogleSignIn();

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleSignIn _googleSignIn;

  AppUser? _mapUser(User? user) {
    if (user == null) return null;
    return AppUser(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      isAnonymous: user.isAnonymous,
      providerIds: user.providerData.map((e) => e.providerId).toList(),
    );
  }

  @override
  Stream<AppUser?> authStateChanges() =>
      _auth.authStateChanges().map(_mapUser);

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
    final user = cred.user!;
    await _ensureUserDocuments(user);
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
    final user = cred.user!;
    await user.updateDisplayName(trimmedName);
    await _ensureUserDocuments(user, preferredUsername: trimmedName);
    return _mapUser(user)!;
  }

  @override
  Future<void> sendPasswordReset(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    UserCredential cred;
    if (kIsWeb) {
      final provider = GoogleAuthProvider();
      cred = await _auth.signInWithPopup(provider);
    } else {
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
      cred = await _auth.signInWithCredential(oauthCred);
    }
    final user = cred.user!;
    await _ensureUserDocuments(user, preferredUsername: user.displayName);
    return _mapUser(user)!;
  }

  @override
  Future<AppUser> signInAsGuest({String? username}) async {
    final cred = await _auth.signInAnonymously();
    final user = cred.user!;
    final guestName = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : 'Guest_${user.uid.substring(0, 5).toUpperCase()}';
    await user.updateDisplayName(guestName);
    await _ensureUserDocuments(user, preferredUsername: guestName);
    return _mapUser(user)!;
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await _googleSignIn.signOut();
      } catch (_) {}
    }
    await _auth.signOut();
  }

  Future<void> _ensureUserDocuments(
    User user, {
    String? preferredUsername,
  }) async {
    final pubRef = _firestore.collection('usersPublic').doc(user.uid);
    final privRef = _firestore.collection('usersPrivate').doc(user.uid);

    final existing = await pubRef.get();
    final now = FieldValue.serverTimestamp();

    if (!existing.exists) {
      final baseName = (preferredUsername?.trim().isNotEmpty ?? false)
          ? preferredUsername!.trim()
          : (user.displayName?.trim().isNotEmpty ?? false)
              ? user.displayName!.trim()
              : 'Scholar_${user.uid.substring(0, 5)}';
      final friendCode = _generateFriendCode(user.uid);

      await pubRef.set({
        'uid': user.uid,
        'username': baseName,
        'usernameLower': baseName.toLowerCase(),
        'friendCode': friendCode,
        'avatarId': 'pen',
        'avatarUrl': null,
        'xp': 0,
        'level': 1,
        'isGuest': user.isAnonymous,
        'online': true,
        'lastSeen': now,
        'createdAt': now,
        'stats': {
          'wins': 0,
          'losses': 0,
          'draws': 0,
          'gamesPlayed': 0,
          'perGame': <String, dynamic>{},
        },
      });
    } else {
      await pubRef.update({
        'online': true,
        'lastSeen': now,
      });
    }

    final privSnap = await privRef.get();
    if (!privSnap.exists) {
      await privRef.set({
        'email': user.email,
        'authProviders': user.providerData.map((p) => p.providerId).toList(),
        'blockedUids': <String>[],
        'dailyChallenges': <String, dynamic>{},
        'settings': {
          'themeMode': 'light',
          'soundEnabled': true,
          'hapticsEnabled': true,
          'reducedMotion': false,
        },
        'updatedAt': now,
      });
    }
  }

  String _generateFriendCode(String seed) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random(seed.hashCode ^ DateTime.now().microsecondsSinceEpoch);
    final code = List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'NB-$code';
  }
}

/// Offline / unconfigured fallback AuthRepository when Firebase has not yet
/// been initialized (e.g., before running `flutterfire configure` or emulator).
/// Does NOT pretend to authenticate with a backend; clearly supports local play
/// mode while reporting unconfigured Firebase status.
class UnconfiguredAuthRepository implements AuthRepository {
  @override
  Stream<AppUser?> authStateChanges() => Stream.value(null);

  @override
  AppUser? get currentUser => null;

  Never _unconfigured() {
    throw StateError(
      'Firebase is not configured. Configure Firebase or enable the emulator to use online accounts.',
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
  Future<void> signOut() async {}
}
