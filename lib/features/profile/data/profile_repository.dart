import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

class ProfileRepository {
  ProfileRepository({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final Map<String, Future<void>> _inFlightBootstrap = {};

  /// Never trust a client-provided UID for authorization: always bind reads
  /// and writes to the currently authenticated Firebase user's UID.
  String _requireAuthenticatedUid([String? expectedUid]) {
    final currentUid = _auth.currentUser?.uid;
    if (currentUid == null || currentUid.isEmpty) {
      throw StateError(
        'Authentication required: sign in before accessing cloud data.',
      );
    }
    if (expectedUid != null && expectedUid != currentUid) {
      throw ArgumentError(
        'Access denied: requested UID does not match the signed-in account.',
      );
    }
    return currentUid;
  }

  DocumentReference<Map<String, dynamic>> _userDoc(String authUid) =>
      _firestore.collection('users').doc(authUid);

  /// Idempotently initializes `users/{authUid}` for the currently authenticated
  /// user without overwriting existing profile fields (XP, level, username,
  /// friendCode, stats). Concurrent calls for the same UID are coalesced.
  Future<void> ensureUserProfileInitialized({
    String? preferredUsername,
    String? email,
    bool? isGuest,
  }) {
    final authUid = _requireAuthenticatedUid();
    final existingFuture = _inFlightBootstrap[authUid];
    if (existingFuture != null) return existingFuture;

    late final Future<void> tracked;
    tracked = () async {
      try {
        await _ensureUserProfileImpl(
          authUid: authUid,
          preferredUsername: preferredUsername,
          email: email,
          isGuest: isGuest,
        );
      } finally {
        if (identical(_inFlightBootstrap[authUid], tracked)) {
          _inFlightBootstrap.remove(authUid);
        }
      }
    }();
    _inFlightBootstrap[authUid] = tracked;
    return tracked;
  }

  Future<void> _ensureUserProfileImpl({
    required String authUid,
    String? preferredUsername,
    String? email,
    bool? isGuest,
  }) async {
    final currentUser = _auth.currentUser;
    final userRef = _userDoc(authUid);
    final existing = await userRef.get();
    final now = FieldValue.serverTimestamp();
    final effectiveGuest = isGuest ?? currentUser?.isAnonymous ?? false;
    final effectiveEmail = email ?? currentUser?.email;

    if (!existing.exists) {
      final rawName = (preferredUsername?.trim().isNotEmpty ?? false)
          ? preferredUsername!.trim()
          : (currentUser?.displayName?.trim().isNotEmpty ?? false)
          ? currentUser!.displayName!.trim()
          : 'Scholar_${authUid.substring(0, authUid.length < 5 ? authUid.length : 5)}';
      final baseName = rawName.length < 2
          ? 'Scholar'
          : (rawName.length > 24 ? rawName.substring(0, 24) : rawName);

      await userRef.set({
        'uid': authUid,
        'displayName': baseName,
        'username': baseName,
        'friendCode': _generateFriendCode(authUid),
        'avatarId': 'pen',
        if (effectiveEmail != null && effectiveEmail.isNotEmpty)
          'email': effectiveEmail,
        'xp': 0,
        'level': 1,
        'isGuest': effectiveGuest,
        'schemaVersion': 1,
        'createdAt': now,
        'updatedAt': now,
      });
      return;
    }

    // Never overwrite existing profile data on normal restarts. Only update
    // guest->permanent metadata when an anonymous account was linked.
    final data = existing.data() ?? const <String, dynamic>{};
    final wasGuest = data['isGuest'] == true;
    if (wasGuest && !effectiveGuest) {
      final updates = <String, dynamic>{'isGuest': false, 'updatedAt': now};
      if (effectiveEmail != null && effectiveEmail.isNotEmpty) {
        updates['email'] = effectiveEmail;
      }
      if (preferredUsername != null &&
          preferredUsername.trim().length >= 2 &&
          preferredUsername.trim().length <= 24) {
        final trimmed = preferredUsername.trim();
        updates['displayName'] = trimmed;
        updates['username'] = trimmed;
      }
      await userRef.update(updates);
    }
  }

  String _generateFriendCode(String seed) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random(seed.hashCode ^ DateTime.now().microsecondsSinceEpoch);
    final code = List.generate(
      6,
      (_) => chars[rng.nextInt(chars.length)],
    ).join();
    return 'NB-$code';
  }

  Stream<PlayerProfile?> watchProfile(String uid) {
    final authUid = _requireAuthenticatedUid(uid);
    return _userDoc(authUid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return PlayerProfile.fromFirestore(doc);
    });
  }

  Stream<Map<String, dynamic>> watchPrivateData(String uid) {
    final authUid = _requireAuthenticatedUid(uid);
    return _userDoc(authUid).snapshots().map((doc) {
      return doc.data() ?? const {};
    });
  }

  Stream<Set<String>> watchUnlockedAchievements(String uid) {
    final authUid = _requireAuthenticatedUid(uid);
    return _userDoc(authUid).collection('achievements').snapshots().map((snap) {
      return snap.docs.map((doc) => doc.id).toSet();
    });
  }

  Stream<List<MatchSummary>> watchMatchesForUser(String uid, {int limit = 15}) {
    final authUid = _requireAuthenticatedUid(uid);
    return _userDoc(authUid)
        .collection('matches')
        .orderBy('playedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) =>
              snap.docs.map((doc) => _matchFromOwnerDoc(authUid, doc)).toList(),
        );
  }

  MatchSummary _matchFromOwnerDoc(
    String authUid,
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    if (data.containsKey('scores') && data.containsKey('participants')) {
      return MatchSummary.fromFirestore(doc);
    }
    final opponentName = (data['opponentName'] as String?) ?? 'Opponent';
    final myScore = (data['myScore'] as num?)?.toInt() ?? 0;
    final oppScore = (data['opponentScore'] as num?)?.toInt() ?? 0;
    final isDraw = (data['isDraw'] as bool?) ?? false;
    final isWin = (data['isWin'] as bool?) ?? false;
    final playedAtRaw = data['playedAt'];
    final DateTime? playedAt = playedAtRaw is Timestamp
        ? playedAtRaw.toDate()
        : (playedAtRaw is num
              ? DateTime.fromMillisecondsSinceEpoch(playedAtRaw.toInt())
              : null);

    return MatchSummary(
      matchId: doc.id,
      roomId: (data['roomId'] as String?) ?? '',
      gameType: (data['gameType'] as String?) ?? 'tic_tac_toe',
      mode: (data['mode'] as String?) ?? 'solo_ai',
      participants: [authUid, 'opponent'],
      status: (data['status'] as String?) ?? 'completed',
      scores: {authUid: myScore, 'opponent': oppScore},
      winnerUid: isDraw ? null : (isWin ? authUid : 'opponent'),
      isDraw: isDraw,
      playerNames: {'opponent': opponentName},
      createdAt: playedAt,
      completedAt: playedAt,
    );
  }

  Future<void> updateProfile({
    required String uid,
    required String username,
    required String avatarId,
    String? avatarUrl,
  }) async {
    final authUid = _requireAuthenticatedUid(uid);
    final trimmed = username.trim();
    if (trimmed.length < 2 || trimmed.length > 24) {
      throw ArgumentError('Username must be 2–24 characters.');
    }
    final cleanAvatar = avatarId.trim();
    if (cleanAvatar.isEmpty || cleanAvatar.length > 32) {
      throw ArgumentError('Avatar ID must be 1–32 characters.');
    }
    await _userDoc(authUid).update({
      'uid': authUid,
      'displayName': trimmed,
      'username': trimmed,
      'avatarId': cleanAvatar,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Firebase Storage uploads are excluded from the Spark-only cloud sync
  /// architecture; use preset sketch avatars instead.
  Future<String> uploadAvatarBytes(String uid, Uint8List bytes) async {
    _requireAuthenticatedUid(uid);
    throw UnsupportedError(
      'Custom avatar uploads via Firebase Storage are disabled on the Spark plan architecture.',
    );
  }

  /// Whether daily challenge reward claiming is available in this build.
  /// Claiming requires Cloud Functions (Blaze plan), which are excluded from
  /// the Spark architecture, so this is always `false`; UI must hide the
  /// claim affordance instead of surfacing [UnsupportedError] to the user.
  bool get supportsDailyChallengeClaim => false;

  /// Daily challenge reward claiming previously depended on Cloud Functions
  /// (Blaze plan) and is isolated/disabled in the Spark architecture.
  Future<void> claimDailyChallenge(String challengeId) async {
    _requireAuthenticatedUid();
    throw UnsupportedError(
      'Daily challenges require Cloud Functions, which are disabled on the Firebase Spark plan.',
    );
  }

  List<DailyChallengeItem> parseDailyChallenges(Map<String, dynamic> privData) {
    final now = DateTime.now().toUtc();
    final dateKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final dailyRoot =
        privData['dailyChallenges'] as Map<String, dynamic>? ?? {};
    final today = dailyRoot[dateKey] as Map<String, dynamic>? ?? {};

    int intVal(String k) => (today[k] as num?)?.toInt() ?? 0;
    bool claimedVal(String k) => (today['claimed_$k'] as bool?) ?? false;

    return [
      DailyChallengeItem(
        id: 'play_2',
        title: 'Warm Up the Pen',
        description: 'Play 2 matches today',
        progress: intVal('gamesPlayed'),
        target: 2,
        xpReward: 60,
        claimed: claimedVal('play_2'),
      ),
      DailyChallengeItem(
        id: 'win_1',
        title: 'Gold Star',
        description: 'Win 1 match today',
        progress: intVal('wins'),
        target: 1,
        xpReward: 80,
        claimed: claimedVal('win_1'),
      ),
      DailyChallengeItem(
        id: 'word_1',
        title: 'Vocabulary Boost',
        description: 'Finish 1 Hangman or NPAT match today',
        progress: intVal('wordGames'),
        target: 1,
        xpReward: 70,
        claimed: claimedVal('word_1'),
      ),
    ];
  }
}

final profileRepositoryProvider = Provider<ProfileRepository?>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  if (!fb.initialized) return null;
  return ProfileRepository();
});
