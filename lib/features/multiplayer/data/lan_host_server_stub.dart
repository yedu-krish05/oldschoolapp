import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server_interface.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

/// Web-safe stub for `LanHostServer`.
///
/// Web browsers cannot bind a `dart:io` `HttpServer` to accept incoming LAN
/// connections, so hosting operations fail gracefully with
/// `LanServerException('unsupported_platform', ...)` without importing `dart:io`.
class LanHostServer implements LanHostServerContract {
  LanHostServer({
    LanRoomManager? roomManager,
    this.cleanupInterval = defaultCleanupInterval,
    this.reconnectGracePeriod = LanRoomManager.defaultReconnectGracePeriod,
    this.idleRoomTimeout = LanRoomManager.defaultIdleRoomTimeout,
  }) : roomManager = roomManager ?? LanRoomManager();

  static const int defaultPort = kDefaultLanPort;
  static const Duration defaultCleanupInterval = Duration(seconds: 15);

  static const LanServerException _unsupportedError = LanServerException(
    'unsupported_platform',
    'Hosting a local Wi-Fi server is not supported in web browsers.',
  );

  @override
  final LanRoomManager roomManager;
  @override
  final Duration cleanupInterval;
  @override
  final Duration reconnectGracePeriod;
  @override
  final Duration idleRoomTimeout;

  @override
  Stream<String> get roomChanges => const Stream<String>.empty();

  @override
  bool get isRunning => false;

  @override
  int? get port => null;

  @override
  List<String> get hostAddresses => const [];

  @override
  int get connectedClientCount => 0;

  @override
  bool get isCleanupScheduled => false;

  @override
  @visibleForTesting
  int get cleanupTimerCreationCount => 0;

  static Future<List<String>> discoverLocalIpv4Addresses() async => const [];

  @override
  Future<int> start({
    Object? bindAddress,
    int port = defaultPort,
    bool allowPortFallback = false,
  }) async {
    throw _unsupportedError;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<List<String>> refreshHostAddresses() async => const [];

  @override
  RoomCleanupReport runCleanupCycle({int? nowMs}) => const RoomCleanupReport();

  @override
  @visibleForTesting
  void runNpatDeadlineCycle({int? nowMs}) {}

  @override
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
  }) {
    throw _unsupportedError;
  }

  @override
  bool setHostReady({
    required String roomId,
    required String hostPlayerId,
    required bool ready,
  }) {
    throw _unsupportedError;
  }

  @override
  void startHostedGame({
    required String roomId,
    required String hostPlayerId,
  }) {
    throw _unsupportedError;
  }

  @override
  void startRematch({
    required String roomId,
    required String hostPlayerId,
  }) {
    throw _unsupportedError;
  }

  @override
  MoveOutcome submitHostMove({
    required String roomId,
    required String hostPlayerId,
    required Map<String, dynamic> move,
  }) {
    throw _unsupportedError;
  }

  @override
  Future<void> closeHostedRoom(String roomId) async {}
}
