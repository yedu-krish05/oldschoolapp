import 'package:equatable/equatable.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

enum LanRoomStatus {
  waiting('waiting'),
  setup('setup'),
  playing('playing'),
  finished('finished'),
  closed('closed');

  const LanRoomStatus(this.id);
  final String id;

  static LanRoomStatus fromId(String id) {
    return LanRoomStatus.values.firstWhere(
      (s) => s.id == id,
      orElse: () => LanRoomStatus.waiting,
    );
  }
}

class LanPlayer extends Equatable {
  const LanPlayer({
    required this.playerId,
    required this.username,
    this.avatarId = 'pen',
    required this.seatIndex,
    this.ready = false,
    this.connected = true,
    this.isHost = false,
    required this.joinedAt,
    required this.lastSeenAt,
  });

  final String playerId;
  final String username;
  final String avatarId;
  final int seatIndex;
  final bool ready;
  final bool connected;
  final bool isHost;
  final int joinedAt;
  final int lastSeenAt;

  LanPlayer copyWith({
    String? username,
    String? avatarId,
    int? seatIndex,
    bool? ready,
    bool? connected,
    int? lastSeenAt,
  }) {
    return LanPlayer(
      playerId: playerId,
      username: username ?? this.username,
      avatarId: avatarId ?? this.avatarId,
      seatIndex: seatIndex ?? this.seatIndex,
      ready: ready ?? this.ready,
      connected: connected ?? this.connected,
      isHost: isHost,
      joinedAt: joinedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }

  factory LanPlayer.fromJson(Map<String, dynamic> json) {
    return LanPlayer(
      playerId: json['playerId'] as String,
      username: (json['username'] as String?) ?? 'Player',
      avatarId: (json['avatarId'] as String?) ?? 'pen',
      seatIndex: (json['seatIndex'] as num?)?.toInt() ?? 0,
      ready: (json['ready'] as bool?) ?? false,
      connected: (json['connected'] as bool?) ?? false,
      isHost: (json['isHost'] as bool?) ?? false,
      joinedAt: (json['joinedAt'] as num?)?.toInt() ?? 0,
      lastSeenAt: (json['lastSeenAt'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'playerId': playerId,
        'username': username,
        'avatarId': avatarId,
        'seatIndex': seatIndex,
        'ready': ready,
        'connected': connected,
        'isHost': isHost,
        'joinedAt': joinedAt,
        'lastSeenAt': lastSeenAt,
      };

  @override
  List<Object?> get props => [
        playerId,
        username,
        avatarId,
        seatIndex,
        ready,
        connected,
        isHost,
        joinedAt,
        lastSeenAt,
      ];
}

/// Sanitized, authoritative LAN room projection sent to a specific recipient.
/// Opponent secrets (Battleship ships, Hangman unrevealed word) are never included.
class LanRoomSnapshot extends Equatable {
  const LanRoomSnapshot({
    required this.roomId,
    required this.roomCode,
    required this.gameType,
    required this.hostPlayerId,
    required this.status,
    required this.maxPlayers,
    required this.playerOrder,
    required this.players,
    required this.config,
    required this.gameState,
    this.matchId = '',
    this.matchNumber = 1,
    this.winnerId,
    this.isDraw = false,
    this.scores = const {},
    this.myFleet,
  });

  final String roomId;
  final String roomCode;
  final GameType gameType;
  final String hostPlayerId;
  final LanRoomStatus status;
  final int maxPlayers;
  final List<String> playerOrder;
  final Map<String, LanPlayer> players;
  final Map<String, dynamic> config;
  final Map<String, dynamic> gameState;
  final String matchId;
  final int matchNumber;
  final String? winnerId;
  final bool isDraw;
  final Map<String, int> scores;

  /// Only populated for the recipient's own fleet in Battleship.
  final List<PlacedShip>? myFleet;

  factory LanRoomSnapshot.fromJson(Map<String, dynamic> json) {
    final rawPlayers = json['players'] as Map<String, dynamic>? ?? const {};
    final parsedPlayers = <String, LanPlayer>{};
    for (final entry in rawPlayers.entries) {
      if (entry.value is Map) {
        parsedPlayers[entry.key] = LanPlayer.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    final rawScores = json['scores'] as Map<String, dynamic>? ?? const {};
    final rawFleet = json['myFleet'] as List<dynamic>?;
    return LanRoomSnapshot(
      roomId: json['roomId'] as String,
      roomCode: json['roomCode'] as String,
      gameType: GameType.fromId((json['gameType'] as String?) ?? 'tic_tac_toe'),
      hostPlayerId: json['hostPlayerId'] as String,
      status: LanRoomStatus.fromId((json['status'] as String?) ?? 'waiting'),
      maxPlayers: (json['maxPlayers'] as num?)?.toInt() ?? 2,
      playerOrder: List<String>.from(json['playerOrder'] ?? const []),
      players: parsedPlayers,
      config: Map<String, dynamic>.from(json['config'] as Map? ?? const {}),
      gameState: Map<String, dynamic>.from(json['gameState'] as Map? ?? const {}),
      matchId: (json['matchId'] as String?) ?? '',
      matchNumber: (json['matchNumber'] as num?)?.toInt() ?? 1,
      winnerId: json['winnerId'] as String?,
      isDraw: (json['isDraw'] as bool?) ?? false,
      scores: rawScores.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
      myFleet: rawFleet
          ?.whereType<Map>()
          .map((m) => PlacedShip.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'roomId': roomId,
        'roomCode': roomCode,
        'gameType': gameType.id,
        'hostPlayerId': hostPlayerId,
        'status': status.id,
        'maxPlayers': maxPlayers,
        'playerOrder': playerOrder,
        'players': players.map((k, v) => MapEntry(k, v.toJson())),
        'config': config,
        'gameState': gameState,
        'matchId': matchId,
        'matchNumber': matchNumber,
        'winnerId': winnerId,
        'isDraw': isDraw,
        'scores': scores,
        if (myFleet != null)
          'myFleet': myFleet!.map((s) => s.toJson()).toList(),
      };

  @override
  List<Object?> get props => [
        roomId,
        roomCode,
        gameType,
        hostPlayerId,
        status,
        maxPlayers,
        playerOrder,
        players,
        config,
        gameState,
        matchId,
        matchNumber,
        winnerId,
        isDraw,
        scores,
        myFleet,
      ];
}
