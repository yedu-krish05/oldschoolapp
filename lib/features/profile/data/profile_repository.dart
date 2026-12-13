import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

class ProfileRepository {
  ProfileRepository({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _storage = storage ?? FirebaseStorage.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: AppConfig.functionsRegion);

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final FirebaseFunctions _functions;

  Stream<PlayerProfile?> watchProfile(String uid) {
    return _firestore.collection('usersPublic').doc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return PlayerProfile.fromFirestore(doc);
    });
  }

  Stream<Map<String, dynamic>> watchPrivateData(String uid) {
    return _firestore.collection('usersPrivate').doc(uid).snapshots().map((doc) {
      return doc.data() ?? {};
    });
  }

  Stream<Set<String>> watchUnlockedAchievements(String uid) {
    return _firestore.collection('achievements').doc(uid).snapshots().map((doc) {
      final data = doc.data() ?? {};
      final unlocked = data['unlocked'] as Map<String, dynamic>? ?? {};
      return unlocked.keys.toSet();
    });
  }

  Stream<List<MatchSummary>> watchMatchesForUser(String uid, {int limit = 15}) {
    return _firestore
        .collection('matches')
        .where('participants', arrayContains: uid)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map(MatchSummary.fromFirestore).toList());
  }

  Future<void> updateProfile({
    required String uid,
    required String username,
    required String avatarId,
    String? avatarUrl,
  }) async {
    final trimmed = username.trim();
    if (trimmed.length < 2 || trimmed.length > 24) {
      throw ArgumentError('Username must be 2–24 characters.');
    }
    await _firestore.collection('usersPublic').doc(uid).update({
      'username': trimmed,
      'usernameLower': trimmed.toLowerCase(),
      'avatarId': avatarId,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
    });
  }

  Future<String> uploadAvatarBytes(String uid, Uint8List bytes) async {
    final ref = _storage.ref('avatars/$uid/avatar.jpg');
    await ref.putData(
      bytes,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    final url = await ref.getDownloadURL();
    await _firestore.collection('usersPublic').doc(uid).update({
      'avatarUrl': url,
    });
    return url;
  }

  Future<void> claimDailyChallenge(String challengeId) async {
    final callable = _functions.httpsCallable('claimDailyChallenge');
    await callable.call({'challengeId': challengeId});
  }

  List<DailyChallengeItem> parseDailyChallenges(Map<String, dynamic> privData) {
    final now = DateTime.now().toUtc();
    final dateKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final dailyRoot = privData['dailyChallenges'] as Map<String, dynamic>? ?? {};
    final today = dailyRoot[dateKey] as Map<String, dynamic>? ?? {};

    int intVal(String k) => (today[k] as num?)?.toInt() ?? 0;
    bool claimedVal(String k) => (today['claimed_$k'] as bool?) ?? false;

    return [
      DailyChallengeItem(
        id: 'play_2',
        title: 'Warm Up the Pen',
        description: 'Play 2 online matches today',
        progress: intVal('gamesPlayed'),
        target: 2,
        xpReward: 60,
        claimed: claimedVal('play_2'),
      ),
      DailyChallengeItem(
        id: 'win_1',
        title: 'Gold Star',
        description: 'Win 1 online match today',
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
