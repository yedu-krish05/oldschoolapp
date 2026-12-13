import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

class LanServerException implements Exception {
  const LanServerException(this.code, this.message, [this.cause]);

  final String code;
  final String message;
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'LanServerException($code): $message'
      : 'LanServerException($code): $message ($cause)';
}

/// Platform-neutral contract for the authoritative LAN host server.
///
/// On IO platforms (Android/desktop/VM), `LanHostServer` is backed by `dart:io`
/// `HttpServer` and `WebSocket`s. On Web, a stub implementation fails gracefully
/// if local hosting is requested.
abstract class LanHostServerContract {
  LanRoomManager get roomManager;
  Duration get cleanupInterval;
  Duration get reconnectGracePeriod;
  Duration get idleRoomTimeout;

  Stream<String> get roomChanges;
  bool get isRunning;
  int? get port;
  List<String> get hostAddresses;
  int get connectedClientCount;
  bool get isCleanupScheduled;

  @visibleForTesting
  int get cleanupTimerCreationCount;

  Future<int> start({
    Object? bindAddress,
    int port = kDefaultLanPort,
    bool allowPortFallback = false,
  });

  Future<void> stop();
  Future<List<String>> refreshHostAddresses();
  RoomCleanupReport runCleanupCycle({int? nowMs});

  @visibleForTesting
  void runNpatDeadlineCycle({int? nowMs});

  LanRoomSnapshot createHostedRoom({
    required GameType gameType,
    required String hostPlayerId,
    required String hostUsername,
    String hostAvatarId = 'pen',
    String? hostClientToken,
    int maxPlayers = 2,
    Map<String, dynamic> config = const {},
    bool autoStartWhenAllReady = true,
    String? roomCode,
  });

  bool setHostReady({
    required String roomId,
    required String hostPlayerId,
    required bool ready,
  });

  void startHostedGame({
    required String roomId,
    required String hostPlayerId,
  });

  void startRematch({
    required String roomId,
    required String hostPlayerId,
  });

  MoveOutcome submitHostMove({
    required String roomId,
    required String hostPlayerId,
    required Map<String, dynamic> move,
  });

  Future<void> closeHostedRoom(String roomId);
}
