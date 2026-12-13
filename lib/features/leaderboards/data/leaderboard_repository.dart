import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';

class LeaderboardEntry extends Equatable {
  const LeaderboardEntry({
    required this.uid,
    required this.username,
    required this.avatarId,
    this.avatarUrl,
    required this.gameType,
    required this.xp,
    required this.level,
    required this.wins,
    required this.losses,
    required this.draws,
    required this.gamesPlayed,
    required this.winRate,
  });

  final String uid;
  final String username;
  final String avatarId;
  final String? avatarUrl;
  final String gameType;
  final int xp;
  final int level;
  final int wins;
  final int losses;
  final int draws;
  final int gamesPlayed;
  final double winRate;

  factory LeaderboardEntry.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return LeaderboardEntry(
      uid: (data['uid'] as String?) ?? doc.id,
      username: (data['username'] as String?) ?? 'Scholar',
      avatarId: (data['avatarId'] as String?) ?? 'pen',
      avatarUrl: data['avatarUrl'] as String?,
      gameType: (data['gameType'] as String?) ?? 'overall',
      xp: (data['xp'] as num?)?.toInt() ?? 0,
      level: (data['level'] as num?)?.toInt() ?? 1,
      wins: (data['wins'] as num?)?.toInt() ?? 0,
      losses: (data['losses'] as num?)?.toInt() ?? 0,
      draws: (data['draws'] as num?)?.toInt() ?? 0,
      gamesPlayed: (data['gamesPlayed'] as num?)?.toInt() ?? 0,
      winRate: (data['winRate'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  List<Object?> get props =>
      [uid, username, avatarId, gameType, xp, level, wins, losses, draws];
}

class LeaderboardRepository {
  LeaderboardRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<List<LeaderboardEntry>> watchTopEntries({
    String gameType = 'overall',
    int limit = 50,
  }) {
    return _firestore
        .collection('leaderboardEntries')
        .where('gameType', isEqualTo: gameType)
        .orderBy('xp', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map(LeaderboardEntry.fromFirestore).toList());
  }
}

final leaderboardRepositoryProvider = Provider<LeaderboardRepository?>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  if (!fb.initialized || !AppConfig.useCloudFunctions) return null;
  return LeaderboardRepository();
});

final leaderboardPreviewProvider = StreamProvider<List<LeaderboardEntry>>((ref) {
  final repo = ref.watch(leaderboardRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchTopEntries(gameType: 'overall', limit: 5);
});
