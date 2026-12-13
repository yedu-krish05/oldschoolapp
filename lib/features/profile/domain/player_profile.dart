import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

class GameStatBreakdown extends Equatable {
  const GameStatBreakdown({
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.gamesPlayed = 0,
  });

  final int wins;
  final int losses;
  final int draws;
  final int gamesPlayed;

  double get winRate => gamesPlayed == 0 ? 0 : (wins / gamesPlayed) * 100;

  factory GameStatBreakdown.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const GameStatBreakdown();
    return GameStatBreakdown(
      wins: (map['wins'] as num?)?.toInt() ?? 0,
      losses: (map['losses'] as num?)?.toInt() ?? 0,
      draws: (map['draws'] as num?)?.toInt() ?? 0,
      gamesPlayed: (map['gamesPlayed'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'wins': wins,
        'losses': losses,
        'draws': draws,
        'gamesPlayed': gamesPlayed,
      };

  @override
  List<Object?> get props => [wins, losses, draws, gamesPlayed];
}

class PlayerStats extends Equatable {
  const PlayerStats({
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.gamesPlayed = 0,
    this.perGame = const {},
  });

  final int wins;
  final int losses;
  final int draws;
  final int gamesPlayed;
  final Map<String, GameStatBreakdown> perGame;

  double get winRate => gamesPlayed == 0 ? 0 : (wins / gamesPlayed) * 100;

  factory PlayerStats.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const PlayerStats();
    final rawPerGame = map['perGame'] as Map<String, dynamic>? ?? {};
    final parsedPerGame = rawPerGame.map(
      (key, value) => MapEntry(
        key,
        GameStatBreakdown.fromMap(value as Map<String, dynamic>?),
      ),
    );
    return PlayerStats(
      wins: (map['wins'] as num?)?.toInt() ?? 0,
      losses: (map['losses'] as num?)?.toInt() ?? 0,
      draws: (map['draws'] as num?)?.toInt() ?? 0,
      gamesPlayed: (map['gamesPlayed'] as num?)?.toInt() ?? 0,
      perGame: parsedPerGame,
    );
  }

  Map<String, dynamic> toMap() => {
        'wins': wins,
        'losses': losses,
        'draws': draws,
        'gamesPlayed': gamesPlayed,
        'perGame': perGame.map((k, v) => MapEntry(k, v.toMap())),
      };

  @override
  List<Object?> get props => [wins, losses, draws, gamesPlayed, perGame];
}

class PlayerProfile extends Equatable {
  const PlayerProfile({
    required this.uid,
    required this.username,
    required this.friendCode,
    this.avatarId = 'pen',
    this.avatarUrl,
    this.xp = 0,
    this.level = 1,
    this.isGuest = false,
    this.online = false,
    this.stats = const PlayerStats(),
  });

  final String uid;
  final String username;
  final String friendCode;
  final String avatarId;
  final String? avatarUrl;
  final int xp;
  final int level;
  final bool isGuest;
  final bool online;
  final PlayerStats stats;

  int get xpForCurrentLevel => (level - 1) * 200;
  int get xpForNextLevel => level * 200;
  double get levelProgress {
    final span = xpForNextLevel - xpForCurrentLevel;
    if (span <= 0) return 0;
    return ((xp - xpForCurrentLevel) / span).clamp(0.0, 1.0);
  }

  PlayerProfile copyWith({
    String? username,
    String? friendCode,
    String? avatarId,
    String? avatarUrl,
    int? xp,
    int? level,
    bool? isGuest,
    bool? online,
    PlayerStats? stats,
  }) {
    return PlayerProfile(
      uid: uid,
      username: username ?? this.username,
      friendCode: friendCode ?? this.friendCode,
      avatarId: avatarId ?? this.avatarId,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      xp: xp ?? this.xp,
      level: level ?? this.level,
      isGuest: isGuest ?? this.isGuest,
      online: online ?? this.online,
      stats: stats ?? this.stats,
    );
  }

  factory PlayerProfile.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return PlayerProfile.fromMap(doc.id, data);
  }

  factory PlayerProfile.fromMap(String uid, Map<String, dynamic> data) {
    return PlayerProfile(
      uid: uid,
      username: (data['username'] as String?) ?? 'Scholar',
      friendCode: (data['friendCode'] as String?) ?? 'NB-000000',
      avatarId: (data['avatarId'] as String?) ?? 'pen',
      avatarUrl: data['avatarUrl'] as String?,
      xp: (data['xp'] as num?)?.toInt() ?? 0,
      level: (data['level'] as num?)?.toInt() ?? 1,
      isGuest: (data['isGuest'] as bool?) ?? false,
      online: (data['online'] as bool?) ?? false,
      stats: PlayerStats.fromMap(data['stats'] as Map<String, dynamic>?),
    );
  }

  Map<String, dynamic> toMap() => {
        'uid': uid,
        'username': username,
        'friendCode': friendCode,
        'avatarId': avatarId,
        'avatarUrl': avatarUrl,
        'xp': xp,
        'level': level,
        'isGuest': isGuest,
        'online': online,
        'stats': stats.toMap(),
      };

  @override
  List<Object?> get props => [
        uid,
        username,
        friendCode,
        avatarId,
        avatarUrl,
        xp,
        level,
        isGuest,
        online,
        stats,
      ];
}

class AchievementDefinition {
  const AchievementDefinition({
    required this.id,
    required this.title,
    required this.description,
    required this.xpBonus,
  });

  final String id;
  final String title;
  final String description;
  final int xpBonus;

  static const List<AchievementDefinition> catalog = [
    AchievementDefinition(
      id: 'first_ink',
      title: 'First Ink',
      description: 'Complete your very first match.',
      xpBonus: 50,
    ),
    AchievementDefinition(
      id: 'five_wins',
      title: 'Honor Roll',
      description: 'Win 5 matches across any games.',
      xpBonus: 120,
    ),
    AchievementDefinition(
      id: 'wordsmith',
      title: 'Wordsmith',
      description: 'Win a game of Hangman or Name, Place, Animal, Thing.',
      xpBonus: 80,
    ),
    AchievementDefinition(
      id: 'admiral',
      title: 'Fleet Admiral',
      description: 'Sink an opponent’s entire fleet in Battleship.',
      xpBonus: 100,
    ),
    AchievementDefinition(
      id: 'box_master',
      title: 'Grid Architect',
      description: 'Win a match of Dots & Boxes or SOS.',
      xpBonus: 80,
    ),
    AchievementDefinition(
      id: 'club_member',
      title: 'Study Buddy',
      description: 'Play a multiplayer match with a club buddy.',
      xpBonus: 60,
    ),
  ];
}

class DailyChallengeItem extends Equatable {
  const DailyChallengeItem({
    required this.id,
    required this.title,
    required this.description,
    required this.progress,
    required this.target,
    required this.xpReward,
    required this.claimed,
  });

  final String id;
  final String title;
  final String description;
  final int progress;
  final int target;
  final int xpReward;
  final bool claimed;

  bool get completed => progress >= target;

  @override
  List<Object?> get props =>
      [id, title, description, progress, target, xpReward, claimed];
}

class MatchSummary extends Equatable {
  const MatchSummary({
    required this.matchId,
    required this.roomId,
    required this.gameType,
    required this.mode,
    required this.participants,
    required this.status,
    required this.scores,
    this.winnerUid,
    this.isDraw = false,
    this.playerNames = const {},
    this.createdAt,
    this.completedAt,
  });

  final String matchId;
  final String roomId;
  final String gameType;
  final String mode;
  final List<String> participants;
  final String status;
  final Map<String, int> scores;
  final String? winnerUid;
  final bool isDraw;
  final Map<String, String> playerNames;
  final DateTime? createdAt;
  final DateTime? completedAt;

  factory MatchSummary.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final rawScores = data['scores'] as Map<String, dynamic>? ?? {};
    final rawNames = data['playerNames'] as Map<String, dynamic>? ?? {};
    return MatchSummary(
      matchId: doc.id,
      roomId: (data['roomId'] as String?) ?? '',
      gameType: (data['gameType'] as String?) ?? 'tic_tac_toe',
      mode: (data['mode'] as String?) ?? 'online_private',
      participants: List<String>.from(data['participants'] ?? const []),
      status: (data['status'] as String?) ?? 'active',
      scores: rawScores.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
      winnerUid: data['winnerUid'] as String?,
      isDraw: (data['isDraw'] as bool?) ?? false,
      playerNames: rawNames.map((k, v) => MapEntry(k, v.toString())),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      completedAt: (data['completedAt'] as Timestamp?)?.toDate(),
    );
  }

  factory MatchSummary.fromLocalMap(Map<String, dynamic> data) {
    final rawScores = data['scores'] is Map
        ? Map<String, dynamic>.from(data['scores'] as Map)
        : const <String, dynamic>{};
    final rawNames = data['playerNames'] is Map
        ? Map<String, dynamic>.from(data['playerNames'] as Map)
        : const <String, dynamic>{};
    final rawParticipants = data['participants'] is List
        ? List<dynamic>.from(data['participants'] as List)
        : const <dynamic>[];
    final createdMs = (data['createdAtMs'] as num?)?.toInt();
    final completedMs = (data['completedAtMs'] as num?)?.toInt();
    return MatchSummary(
      matchId: (data['matchId'] as String?) ?? '',
      roomId: (data['roomId'] as String?) ?? '',
      gameType: (data['gameType'] as String?) ?? 'tic_tac_toe',
      mode: (data['mode'] as String?) ?? 'local',
      participants: rawParticipants.map((e) => e.toString()).toList(),
      status: (data['status'] as String?) ?? 'completed',
      scores: rawScores.map(
        (k, v) => MapEntry(k, v is num ? v.toInt() : 0),
      ),
      winnerUid: data['winnerUid'] as String?,
      isDraw: (data['isDraw'] as bool?) ?? false,
      playerNames: rawNames.map((k, v) => MapEntry(k, v.toString())),
      createdAt: createdMs != null
          ? DateTime.fromMillisecondsSinceEpoch(createdMs)
          : null,
      completedAt: completedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(completedMs)
          : null,
    );
  }

  Map<String, dynamic> toLocalMap() => {
        'matchId': matchId,
        'roomId': roomId,
        'gameType': gameType,
        'mode': mode,
        'participants': participants,
        'status': status,
        'scores': scores,
        'winnerUid': winnerUid,
        'isDraw': isDraw,
        'playerNames': playerNames,
        'createdAtMs': createdAt?.millisecondsSinceEpoch,
        'completedAtMs': completedAt?.millisecondsSinceEpoch,
      };

  @override
  List<Object?> get props => [
        matchId,
        roomId,
        gameType,
        mode,
        participants,
        status,
        scores,
        winnerUid,
        isDraw,
      ];
}
