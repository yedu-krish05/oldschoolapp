import 'package:equatable/equatable.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

class RoomPlayer extends Equatable {
  const RoomPlayer({
    required this.uid,
    required this.username,
    required this.avatarId,
    this.avatarUrl,
    required this.ready,
    required this.connected,
    required this.seatIndex,
  });

  final String uid;
  final String username;
  final String avatarId;
  final String? avatarUrl;
  final bool ready;
  final bool connected;
  final int seatIndex;

  factory RoomPlayer.fromMap(String uid, Map<dynamic, dynamic> map) {
    return RoomPlayer(
      uid: uid,
      username: (map['username'] as String?) ?? 'Player',
      avatarId: (map['avatarId'] as String?) ?? 'pen',
      avatarUrl: map['avatarUrl'] as String?,
      ready: (map['ready'] as bool?) ?? false,
      connected: (map['connected'] as bool?) ?? false,
      seatIndex: (map['seatIndex'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props =>
      [uid, username, avatarId, avatarUrl, ready, connected, seatIndex];
}

class ChatMessage extends Equatable {
  const ChatMessage({
    required this.id,
    required this.senderUid,
    required this.senderUsername,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String senderUid;
  final String senderUsername;
  final String text;
  final int createdAt;

  factory ChatMessage.fromMap(String id, Map<dynamic, dynamic> map) {
    return ChatMessage(
      id: id,
      senderUid: (map['senderUid'] as String?) ?? '',
      senderUsername: (map['senderUsername'] as String?) ?? 'Player',
      text: (map['text'] as String?) ?? '',
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props => [id, senderUid, senderUsername, text, createdAt];
}

class OnlineRoom extends Equatable {
  const OnlineRoom({
    required this.roomId,
    required this.matchId,
    required this.roomCode,
    required this.gameType,
    required this.visibility,
    required this.hostUid,
    required this.status,
    required this.playerOrder,
    required this.players,
    required this.config,
    required this.gameState,
    required this.chat,
    this.rematchRoomId,
    this.expiresAt = 0,
  });

  final String roomId;
  final String matchId;
  final String roomCode;
  final GameType gameType;
  final String visibility;
  final String hostUid;
  final String status; // waiting | setup | playing | finished | expired
  final List<String> playerOrder;
  final Map<String, RoomPlayer> players;
  final Map<String, dynamic> config;
  final Map<String, dynamic> gameState;
  final List<ChatMessage> chat;
  final String? rematchRoomId;
  final int expiresAt;

  factory OnlineRoom.fromSnapshotValue(String roomId, Map<dynamic, dynamic> root) {
    final meta = Map<String, dynamic>.from(root['meta'] as Map? ?? const {});
    final rawPlayers = root['players'] as Map? ?? const {};
    final parsedPlayers = <String, RoomPlayer>{};
    for (final entry in rawPlayers.entries) {
      if (entry.value is Map) {
        parsedPlayers[entry.key.toString()] =
            RoomPlayer.fromMap(entry.key.toString(), entry.value as Map);
      }
    }

    final rawChat = root['chat'] as Map? ?? const {};
    final parsedChat = <ChatMessage>[];
    for (final entry in rawChat.entries) {
      if (entry.value is Map) {
        parsedChat.add(
          ChatMessage.fromMap(entry.key.toString(), entry.value as Map),
        );
      }
    }
    parsedChat.sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return OnlineRoom(
      roomId: roomId,
      matchId: (meta['matchId'] as String?) ?? '',
      roomCode: (meta['roomCode'] as String?) ?? '',
      gameType: GameType.fromId((meta['gameType'] as String?) ?? 'tic_tac_toe'),
      visibility: (meta['visibility'] as String?) ?? 'private',
      hostUid: (meta['hostUid'] as String?) ?? '',
      status: (meta['status'] as String?) ?? 'waiting',
      playerOrder: List<String>.from(meta['playerOrder'] ?? const []),
      players: parsedPlayers,
      config: Map<String, dynamic>.from(meta['config'] as Map? ?? const {}),
      gameState:
          _deepStringMap(root['gameState'] as Map? ?? const {}),
      chat: parsedChat,
      rematchRoomId: meta['rematchRoomId'] as String?,
      expiresAt: (meta['expiresAt'] as num?)?.toInt() ?? 0,
    );
  }

  static Map<String, dynamic> _deepStringMap(Map<dynamic, dynamic> input) {
    final out = <String, dynamic>{};
    for (final entry in input.entries) {
      final k = entry.key.toString();
      final v = entry.value;
      if (v is Map) {
        out[k] = _deepStringMap(v);
      } else if (v is List) {
        out[k] = v.map((item) => item is Map ? _deepStringMap(item) : item).toList();
      } else {
        out[k] = v;
      }
    }
    return out;
  }

  @override
  List<Object?> get props => [
        roomId,
        matchId,
        roomCode,
        gameType,
        status,
        playerOrder,
        players,
        gameState,
        chat,
        rematchRoomId,
      ];
}
