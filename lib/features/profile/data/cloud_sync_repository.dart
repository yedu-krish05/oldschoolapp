import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

class CloudUserBundle {
  const CloudUserBundle({
    this.rootProfile,
    this.primarySubProfile,
    this.rootExists = false,
    this.subProfileExists = false,
    this.rootUpdatedAtMs = 0,
    this.subProfileUpdatedAtMs = 0,
    this.matches = const [],
    this.achievements = const {},
  });

  final PlayerProfile? rootProfile;
  final PlayerProfile? primarySubProfile;
  final bool rootExists;
  final bool subProfileExists;
  final int rootUpdatedAtMs;
  final int subProfileUpdatedAtMs;
  final List<MatchSummary> matches;
  final Map<String, DateTime> achievements;

  PlayerProfile? get preferredCloudProfile => primarySubProfile ?? rootProfile;
  int get preferredUpdatedAtMs => primarySubProfile != null
      ? subProfileUpdatedAtMs
      : rootUpdatedAtMs;
}

class CloudSyncRepository {
  CloudSyncRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  static const Set<String> validGameTypes = {
    'tic_tac_toe',
    'sos',
    'dots_and_boxes',
    'hangman',
    'npat',
    'battleship',
  };

  static const Set<String> validGameModes = {
    'solo_ai',
    'pass_and_play',
    'lan_host',
    'lan_client',
  };

  static final Set<String> validAchievementIds =
      AchievementDefinition.catalog.map((a) => a.id).toSet();

  String? get authenticatedUid {
    final uid = _auth.currentUser?.uid;
    return (uid != null && uid.isNotEmpty) ? uid : null;
  }

  String? get authenticatedEmail => _auth.currentUser?.email;
  bool get isAuthenticatedAnonymous => _auth.currentUser?.isAnonymous ?? false;

  String _requireAuthUid() {
    final uid = authenticatedUid;
    if (uid == null) {
      throw StateError(
        'Cloud sync requires an authenticated Firebase user.',
      );
    }
    return uid;
  }

  DocumentReference<Map<String, dynamic>> _userRoot(String authUid) =>
      _firestore.collection('users').doc(authUid);

  int _readUpdatedAtMs(Map<String, dynamic>? data) {
    if (data == null) return 0;
    final raw = data['updatedAt'];
    if (raw is Timestamp) return raw.millisecondsSinceEpoch;
    if (raw is num) return raw.toInt();
    return 0;
  }

  DateTime _readDateTime(dynamic raw, {DateTime? fallback}) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is num) {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    }
    return fallback ?? DateTime.now();
  }

  Future<CloudUserBundle> fetchCloudBundle({
    required String localProfileId,
  }) async {
    final authUid = _requireAuthUid();
    final rootRef = _userRoot(authUid);

    final rootSnap = await rootRef.get();
    final subProfileSnap =
        await rootRef.collection('profiles').doc(localProfileId).get();
    final matchesSnap = await rootRef
        .collection('matches')
        .orderBy('playedAt', descending: true)
        .limit(500)
        .get();
    final achSnap = await rootRef.collection('achievements').get();

    final rootProfile =
        rootSnap.exists ? PlayerProfile.fromFirestore(rootSnap) : null;
    final subProfile = subProfileSnap.exists
        ? PlayerProfile.fromFirestore(subProfileSnap)
        : null;

    final matches = matchesSnap.docs.map((doc) {
      final data = doc.data();
      final playedAt = _readDateTime(data['playedAt']);
      final isDraw = (data['isDraw'] as bool?) ?? false;
      final isWin = (data['isWin'] as bool?) ?? false;
      final myScore = (data['myScore'] as num?)?.toInt() ?? 0;
      final oppScore = (data['opponentScore'] as num?)?.toInt() ?? 0;
      final oppName = (data['opponentName'] as String?) ?? 'Opponent';

      return MatchSummary(
        matchId: doc.id,
        roomId: (data['roomId'] as String?) ?? '',
        gameType: (data['gameType'] as String?) ?? 'tic_tac_toe',
        mode: (data['mode'] as String?) ?? 'solo_ai',
        participants: [localProfileId, 'opponent'],
        status: (data['status'] as String?) ?? 'completed',
        scores: {localProfileId: myScore, 'opponent': oppScore},
        winnerUid: isDraw ? null : (isWin ? localProfileId : 'opponent'),
        isDraw: isDraw,
        playerNames: {'opponent': oppName},
        createdAt: playedAt,
        completedAt: playedAt,
      );
    }).toList();

    final achievements = <String, DateTime>{};
    for (final doc in achSnap.docs) {
      if (!validAchievementIds.contains(doc.id)) continue;
      final data = doc.data();
      achievements[doc.id] = _readDateTime(data['unlockedAt']);
    }

    return CloudUserBundle(
      rootProfile: rootProfile,
      primarySubProfile: subProfile,
      rootExists: rootSnap.exists,
      subProfileExists: subProfileSnap.exists,
      rootUpdatedAtMs: _readUpdatedAtMs(rootSnap.data()),
      subProfileUpdatedAtMs: _readUpdatedAtMs(subProfileSnap.data()),
      matches: matches,
      achievements: achievements,
    );
  }

  /// Uploads an immutable completed match under `users/{authUid}/matches/{matchId}`.
  /// Returns `true` if a new document was created, or `false` if already present
  /// or ineligible.
  Future<bool> uploadMatch(
    MatchSummary match, {
    required String localProfileId,
    required Set<String> knownCloudMatchIds,
  }) async {
    final authUid = _requireAuthUid();
    if (match.status != 'completed') return false;
    if (!validGameTypes.contains(match.gameType)) return false;
    if (!validGameModes.contains(match.mode)) return false;
    if (match.matchId.isEmpty || match.matchId.length > 100) return false;
    if (knownCloudMatchIds.contains(match.matchId)) return false;

    final docRef =
        _userRoot(authUid).collection('matches').doc(match.matchId);
    final existing = await docRef.get();
    if (existing.exists) {
      knownCloudMatchIds.add(match.matchId);
      return false;
    }

    final rawOpponent = match.playerNames['opponent']?.trim();
    final otherNames = match.playerNames.entries
        .where((e) => e.key != localProfileId && e.value.trim().isNotEmpty)
        .map((e) => e.value.trim())
        .join(', ');
    var cleanOpponent = (rawOpponent != null && rawOpponent.isNotEmpty)
        ? rawOpponent
        : (otherNames.isNotEmpty ? otherNames : 'Opponent');
    if (cleanOpponent.length > 64) {
      cleanOpponent = cleanOpponent.substring(0, 64);
    }

    final myScore = (match.scores[localProfileId] ?? 0) < 0
        ? 0
        : (match.scores[localProfileId] ?? 0);
    final oppScore = (match.scores['opponent'] ?? 0) < 0
        ? 0
        : (match.scores['opponent'] ?? 0);
    final isDraw = match.isDraw;
    final isWin = !isDraw &&
        (match.winnerUid == localProfileId || match.winnerUid == authUid);
    final playedAt = match.completedAt ?? match.createdAt ?? DateTime.now();

    await docRef.set({
      'ownerUid': authUid,
      'matchId': match.matchId,
      'profileId': localProfileId,
      'roomId': match.roomId,
      'gameType': match.gameType,
      'mode': match.mode,
      'status': 'completed',
      'opponentName': cleanOpponent,
      'myScore': myScore,
      'opponentScore': oppScore,
      'isWin': isWin,
      'isDraw': isDraw,
      'playedAt': Timestamp.fromDate(playedAt),
    });
    knownCloudMatchIds.add(match.matchId);
    return true;
  }

  /// Uploads an immutable achievement unlock under
  /// `users/{authUid}/achievements/{achievementId}`.
  Future<bool> uploadAchievement(
    String achievementId, {
    required DateTime unlockedAt,
    required Set<String> knownCloudAchievementIds,
  }) async {
    final authUid = _requireAuthUid();
    if (!validAchievementIds.contains(achievementId)) return false;
    if (knownCloudAchievementIds.contains(achievementId)) return false;

    final docRef =
        _userRoot(authUid).collection('achievements').doc(achievementId);
    final existing = await docRef.get();
    if (existing.exists) {
      knownCloudAchievementIds.add(achievementId);
      return false;
    }

    await docRef.set({
      'ownerUid': authUid,
      'achievementId': achievementId,
      'unlockedAt': Timestamp.fromDate(unlockedAt),
    });
    knownCloudAchievementIds.add(achievementId);
    return true;
  }

  /// Writes reconciled profile metadata and derived progression strictly under
  /// `users/{authUid}` and `users/{authUid}/profiles/{profile.uid}`.
  Future<void> syncProfileMetadata(
    PlayerProfile profile, {
    required bool rootExists,
    required bool subProfileExists,
  }) async {
    final authUid = _requireAuthUid();
    final safeUsername = _clampString(profile.username, 2, 24, 'Scholar');
    final safeAvatar = _clampString(profile.avatarId, 1, 32, 'pen');
    final safeCode = _clampString(profile.friendCode, 3, 20, 'NB-000000');
    final safeProfileId = _clampString(profile.uid, 1, 64, 'primary');
    final safeXp = profile.xp < 0 ? 0 : profile.xp;
    final safeLevel = profile.level < 1 ? 1 : profile.level;
    final now = FieldValue.serverTimestamp();
    final email = authenticatedEmail;

    final subRef = _userRoot(authUid).collection('profiles').doc(safeProfileId);
    final subPayload = <String, dynamic>{
      'ownerUid': authUid,
      'profileId': safeProfileId,
      'username': safeUsername,
      'friendCode': safeCode,
      'avatarId': safeAvatar,
      'xp': safeXp,
      'level': safeLevel,
      'updatedAt': now,
    };
    // Re-check live existence to avoid racing with concurrent auth bootstrap.
    final liveSub = await subRef.get();
    if (liveSub.exists) {
      await subRef.update(subPayload);
    } else {
      await subRef.set(subPayload);
    }

    final rootRef = _userRoot(authUid);
    final rootPayload = <String, dynamic>{
      'uid': authUid,
      'displayName': safeUsername,
      'username': safeUsername,
      'friendCode': safeCode,
      'avatarId': safeAvatar,
      if (email != null && email.isNotEmpty) 'email': email,
      'xp': safeXp,
      'level': safeLevel,
      'isGuest': isAuthenticatedAnonymous,
      'schemaVersion': 1,
      'updatedAt': now,
    };
    final liveRoot = await rootRef.get();
    if (liveRoot.exists) {
      await rootRef.update(rootPayload);
    } else {
      await rootRef.set({
        ...rootPayload,
        'createdAt': now,
      });
    }
  }

  /// Writes derived overall and per-game statistics under
  /// `users/{authUid}/statistics/{statisticsId}`.
  Future<void> syncStatistics(PlayerStats stats) async {
    final authUid = _requireAuthUid();
    final statsCol = _userRoot(authUid).collection('statistics');

    Future<void> writeStat(
      String id, {
      required int wins,
      required int losses,
      required int draws,
      required int gamesPlayed,
    }) async {
      final safeW = wins < 0 ? 0 : wins;
      final safeL = losses < 0 ? 0 : losses;
      final safeD = draws < 0 ? 0 : draws;
      final minTotal = safeW + safeL + safeD;
      final safeGames = gamesPlayed < minTotal ? minTotal : gamesPlayed;
      await statsCol.doc(id).set({
        'ownerUid': authUid,
        'statisticsId': id,
        'wins': safeW,
        'losses': safeL,
        'draws': safeD,
        'gamesPlayed': safeGames,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await writeStat(
      'overall',
      wins: stats.wins,
      losses: stats.losses,
      draws: stats.draws,
      gamesPlayed: stats.gamesPlayed,
    );

    for (final entry in stats.perGame.entries) {
      if (!validGameTypes.contains(entry.key)) continue;
      final b = entry.value;
      await writeStat(
        entry.key,
        wins: b.wins,
        losses: b.losses,
        draws: b.draws,
        gamesPlayed: b.gamesPlayed,
      );
    }
  }

  String _clampString(
    String raw,
    int minLen,
    int maxLen,
    String fallback,
  ) {
    final trimmed = raw.trim();
    if (trimmed.length < minLen) return fallback;
    if (trimmed.length > maxLen) return trimmed.substring(0, maxLen);
    return trimmed;
  }
}
