import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server_interface.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

class _ClientConnection {
  _ClientConnection(this.socket);

  final WebSocket socket;
  StreamSubscription<dynamic>? subscription;
  String? roomId;
  String? playerId;
  bool closed = false;
}

/// Authoritative local-network (LAN) host server built on `dart:io`
/// `HttpServer` and `WebSocket`s. Zero Firebase or internet dependency.
class LanHostServer implements LanHostServerContract {
  LanHostServer({
    LanRoomManager? roomManager,
    this.cleanupInterval = defaultCleanupInterval,
    this.reconnectGracePeriod = LanRoomManager.defaultReconnectGracePeriod,
    this.idleRoomTimeout = LanRoomManager.defaultIdleRoomTimeout,
  }) : roomManager = roomManager ?? LanRoomManager();

  static const int defaultPort = kDefaultLanPort;
  static const Duration defaultCleanupInterval = Duration(seconds: 15);

  @override
  final LanRoomManager roomManager;
  @override
  final Duration cleanupInterval;
  @override
  final Duration reconnectGracePeriod;
  @override
  final Duration idleRoomTimeout;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _requestSub;
  Timer? _cleanupTimer;
  Timer? _npatDeadlineTimer;
  int _cleanupTimerCreations = 0;
  DateTime? _startedAt;
  List<String> _hostAddresses = const [];

  final Set<_ClientConnection> _connections = {};
  final Map<String, Map<String, _ClientConnection>> _roomSockets = {};
  final StreamController<String> _roomChangesController =
      StreamController<String>.broadcast();

  @override
  Stream<String> get roomChanges => _roomChangesController.stream;

  void _notifyRoomChanged(String roomId) {
    if (!_roomChangesController.isClosed) {
      _roomChangesController.add(roomId);
    }
  }

  @override
  bool get isRunning => _server != null;
  @override
  int? get port => _server?.port;
  @override
  List<String> get hostAddresses => List.unmodifiable(_hostAddresses);
  @override
  int get connectedClientCount => _connections.length;
  @override
  bool get isCleanupScheduled => _cleanupTimer?.isActive ?? false;

  @override
  @visibleForTesting
  int get cleanupTimerCreationCount => _cleanupTimerCreations;

  InternetAddress _resolveBindAddress(Object? bindAddress) {
    if (bindAddress == null) return InternetAddress.anyIPv4;
    if (bindAddress is InternetAddress) return bindAddress;
    if (bindAddress is String && bindAddress.trim().isNotEmpty) {
      final parsed = InternetAddress.tryParse(bindAddress.trim());
      if (parsed != null) return parsed;
    }
    throw LanServerException(
      'invalid_bind_address',
      'Invalid LAN bind address: $bindAddress',
    );
  }

  /// Starts the HTTP + WebSocket server on [bindAddress] and [port].
  /// If [allowPortFallback] is true and [port] is busy, retries with port `0`.
  @override
  Future<int> start({
    Object? bindAddress,
    int port = defaultPort,
    bool allowPortFallback = false,
  }) async {
    if (_server != null) {
      throw const LanServerException(
        'already_running',
        'LAN host server is already running.',
      );
    }
    if (port < 0 || port > 65535) {
      throw LanServerException(
        'invalid_port',
        'Port must be between 0 and 65535 (got $port).',
      );
    }

    final addr = _resolveBindAddress(bindAddress);
    try {
      _server = await _bindServer(
        address: addr,
        port: port,
        allowPortFallback: allowPortFallback,
      );
    } on SocketException catch (e) {
      throw LanServerException(
        'startup_failed',
        'Could not bind LAN host server on ${addr.address}:$port.',
        e,
      );
    }

    _startedAt = DateTime.now();
    _hostAddresses = await discoverLocalIpv4Addresses();
    _requestSub = _server!.listen(
      _handleHttpRequest,
      onError: (_) {},
    );
    _startCleanupTimer();
    _scheduleNpatDeadlineTimer();
    return _server!.port;
  }

  void _startCleanupTimer() {
    if (cleanupInterval <= Duration.zero) return;
    if (_cleanupTimer != null && _cleanupTimer!.isActive) return;
    _cleanupTimer?.cancel();
    _cleanupTimerCreations += 1;
    _cleanupTimer = Timer.periodic(cleanupInterval, (_) {
      if (!isRunning) return;
      runCleanupCycle();
    });
  }

  /// Runs a single maintenance pass to expire disconnected seats past the
  /// reconnection grace window and remove idle/expired rooms.
  @override
  RoomCleanupReport runCleanupCycle({int? nowMs}) {
    final now = nowMs ?? roomManager.currentTimeMs;
    final report = roomManager.cleanupExpiredAndIdleRooms(
      reconnectGracePeriod: reconnectGracePeriod,
      idleRoomTimeout: idleRoomTimeout,
      nowMs: now,
    );

    for (final event in report.expiredSeats) {
      if (event.roomClosed) continue;
      _broadcastToRoom(
        event.roomId,
        buildMessage: (_) => LanMessage.now(
          type: LanMessageType.playerLeft,
          payload: {
            'roomId': event.roomId,
            'playerId': event.playerId,
            'reason': event.forfeitedMatch ? 'forfeit' : 'timeout',
          },
        ),
      );
      _broadcastRoomState(event.roomId);
      if (event.forfeitedMatch) {
        _broadcastGameFinished(event.roomId);
      }
    }

    for (final roomId in report.closedRoomIds) {
      unawaited(
        _closeRoomSockets(
          roomId,
          message: 'Room closed due to inactivity.',
        ),
      );
    }

    for (final roomId in report.affectedRoomIds) {
      _notifyRoomChanged(roomId);
    }

    // Also sweep NPAT deadlines from the maintenance pass so an exhausted
    // round still finalizes if its dedicated timer was cancelled or delayed.
    _processNpatDeadlines(nowMs: now);
    _scheduleNpatDeadlineTimer();

    return report;
  }

  /// Processes any NPAT rounds whose authoritative deadline has elapsed and
  /// broadcasts the resulting state to connected clients.
  @override
  @visibleForTesting
  void runNpatDeadlineCycle({int? nowMs}) {
    _processNpatDeadlines(nowMs: nowMs);
    _scheduleNpatDeadlineTimer();
  }

  void _processNpatDeadlines({int? nowMs}) {
    final events = roomManager.processNpatDeadlines(nowMs: nowMs);
    for (final event in events) {
      _broadcastGameUpdate(event.roomId);
      if (event.finished) {
        _broadcastGameFinished(event.roomId);
      }
      _notifyRoomChanged(event.roomId);
    }
  }

  void _scheduleNpatDeadlineTimer() {
    _npatDeadlineTimer?.cancel();
    _npatDeadlineTimer = null;
    if (!isRunning) return;

    final nextDeadline = roomManager.nextNpatDeadlineMs();
    if (nextDeadline == null) return;

    final delayMs = nextDeadline - roomManager.currentTimeMs;
    _npatDeadlineTimer = Timer(
      Duration(milliseconds: delayMs < 0 ? 0 : delayMs + 20),
      () {
        if (!isRunning) return;
        runNpatDeadlineCycle();
      },
    );
  }

  Future<HttpServer> _bindServer({
    required InternetAddress address,
    required int port,
    required bool allowPortFallback,
  }) async {
    try {
      return await HttpServer.bind(address, port);
    } on SocketException {
      if (allowPortFallback && port != 0) {
        return await HttpServer.bind(address, 0);
      }
      rethrow;
    }
  }

  /// Gracefully closes cleanup timers, client WebSockets, rooms, and the HTTP server.
  @override
  Future<void> stop() async {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _npatDeadlineTimer?.cancel();
    _npatDeadlineTimer = null;

    final server = _server;
    if (server == null) return;
    _server = null;

    await _requestSub?.cancel();
    _requestSub = null;

    final snapshotConnections = _connections.toList();
    _connections.clear();
    _roomSockets.clear();

    for (final conn in snapshotConnections) {
      conn.closed = true;
      await conn.subscription?.cancel();
      try {
        await conn.socket.close(
          WebSocketStatus.goingAway,
          'Host server shutting down',
        );
      } catch (_) {}
    }

    for (final id in roomManager.activeRoomIds.toList()) {
      roomManager.closeRoom(id);
    }

    _startedAt = null;
    _hostAddresses = const [];
    await server.close(force: true);
  }

  @override
  Future<List<String>> refreshHostAddresses() async {
    _hostAddresses = await discoverLocalIpv4Addresses();
    return hostAddresses;
  }

  /// Discovers active local IPv4 addresses (prioritizing private LAN/hotspot ranges).
  static Future<List<String>> discoverLocalIpv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final preferred = <String>[];
      final other = <String>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final ip = addr.address;
          if (_isPrivateLanIpv4(ip)) {
            preferred.add(ip);
          } else {
            other.add(ip);
          }
        }
      }
      final combined = [...preferred, ...other];
      return combined.isEmpty ? [InternetAddress.loopbackIPv4.address] : combined;
    } catch (_) {
      return [InternetAddress.loopbackIPv4.address];
    }
  }

  static bool _isPrivateLanIpv4(String ip) {
    if (ip.startsWith('192.168.') || ip.startsWith('10.')) return true;
    final parts = ip.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]) ?? -1;
      return second >= 16 && second <= 31;
    }
    return false;
  }

  // --- Host-side programmatic room helpers (in addition to WebSocket clients) ---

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
    final snap = roomManager.createRoom(
      gameType: gameType,
      hostPlayerId: hostPlayerId,
      hostUsername: hostUsername,
      hostAvatarId: hostAvatarId,
      hostClientToken: hostClientToken,
      maxPlayers: maxPlayers,
      config: config,
      autoStartWhenAllReady: autoStartWhenAllReady,
      roomCode: roomCode,
    );
    _notifyRoomChanged(snap.roomId);
    _scheduleNpatDeadlineTimer();
    return snap;
  }

  @override
  bool setHostReady({
    required String roomId,
    required String hostPlayerId,
    required bool ready,
  }) {
    final started = roomManager.setPlayerReady(
      roomId: roomId,
      playerId: hostPlayerId,
      ready: ready,
    );
    _broadcastRoomState(roomId);
    if (started) {
      _broadcastGameStart(roomId);
    }
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
    return started;
  }

  @override
  void startHostedGame({
    required String roomId,
    required String hostPlayerId,
  }) {
    roomManager.startGame(roomId: roomId, hostPlayerId: hostPlayerId);
    _broadcastRoomState(roomId);
    _broadcastGameStart(roomId);
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
  }

  @override
  void startRematch({
    required String roomId,
    required String hostPlayerId,
  }) {
    roomManager.requestRematch(roomId: roomId, hostPlayerId: hostPlayerId);
    _broadcastRoomState(roomId);
    _broadcastGameStart(roomId);
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
  }

  @override
  MoveOutcome submitHostMove({
    required String roomId,
    required String hostPlayerId,
    required Map<String, dynamic> move,
  }) {
    final outcome = roomManager.applyMove(
      roomId: roomId,
      playerId: hostPlayerId,
      move: move,
    );
    _broadcastGameUpdate(roomId);
    if (outcome.finished) {
      _broadcastGameFinished(roomId);
    }
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
    return outcome;
  }

  @override
  Future<void> closeHostedRoom(String roomId) async {
    await _closeRoomSockets(roomId, message: 'Host closed the room.');
    roomManager.closeRoom(roomId);
    _notifyRoomChanged(roomId);
  }

  Future<void> _closeRoomSockets(
    String roomId, {
    required String message,
  }) async {
    final sockets = _roomSockets.remove(roomId)?.values.toList() ?? const [];
    for (final conn in sockets) {
      _sendMessage(
        conn,
        LanMessage.now(
          type: LanMessageType.error,
          payload: {
            'code': 'room_closed',
            'message': message,
          },
        ),
      );
      conn.roomId = null;
      conn.playerId = null;
      try {
        await conn.socket.close(WebSocketStatus.normalClosure, 'Room closed');
      } catch (_) {}
    }
  }

  // --- HTTP & WebSocket handling ---

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final path = request.uri.path;
    if (WebSocketTransformer.isUpgradeRequest(request) &&
        (path == '/ws' || path == '/')) {
      await _upgradeToWebSocket(request);
      return;
    }

    if (request.method == 'GET' && (path == '/health' || path == '/status')) {
      final uptimeMs = _startedAt == null
          ? 0
          : DateTime.now().difference(_startedAt!).inMilliseconds;
      _writeJsonResponse(request.response, HttpStatus.ok, {
        'status': 'ok',
        'app': 'the_notebook_club',
        'port': _server?.port,
        'activeRooms': roomManager.activeRoomCount,
        'connectedClients': _connections.length,
        'hostAddresses': _hostAddresses,
        'uptimeMs': uptimeMs,
      });
      return;
    }

    _writeJsonResponse(request.response, HttpStatus.notFound, {
      'error': 'not_found',
      'message': 'Unsupported endpoint: ${request.method} $path',
    });
  }

  void _writeJsonResponse(
    HttpResponse response,
    int statusCode,
    Map<String, dynamic> body,
  ) {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    response.close();
  }

  Future<void> _upgradeToWebSocket(HttpRequest request) async {
    final WebSocket ws;
    try {
      ws = await WebSocketTransformer.upgrade(request);
    } catch (_) {
      return;
    }

    final conn = _ClientConnection(ws);
    _connections.add(conn);
    conn.subscription = ws.listen(
      (data) => _handleWebSocketData(conn, data),
      onDone: () => _handleDisconnect(conn),
      onError: (_) => _handleDisconnect(conn),
      cancelOnError: true,
    );
  }

  void _handleWebSocketData(_ClientConnection conn, dynamic raw) {
    if (conn.closed) return;

    final LanMessage msg;
    try {
      msg = LanMessage.parse(raw);
    } on LanProtocolException catch (e) {
      _sendError(conn, e.code, e.message);
      return;
    }

    try {
      switch (msg.type) {
        case LanMessageType.ping:
          _sendMessage(
            conn,
            LanMessage.now(
              type: LanMessageType.pong,
              requestId: msg.requestId,
              payload: {
                'serverTime': DateTime.now().millisecondsSinceEpoch,
              },
            ),
          );
          break;

        case LanMessageType.joinRoom:
          _onJoinRoom(conn, msg);
          break;

        case LanMessageType.playerReady:
          _onPlayerReady(conn, msg);
          break;

        case LanMessageType.gameMove:
          _onGameMove(conn, msg);
          break;

        case LanMessageType.playerLeft:
          _onPlayerLeft(conn, msg);
          break;

        default:
          _sendError(
            conn,
            'unsupported_client_message',
            'Clients cannot send "${msg.type}".',
            requestId: msg.requestId,
          );
          break;
      }
    } on LanRoomException catch (e) {
      _sendError(conn, e.code, e.message, requestId: msg.requestId);
    } catch (e) {
      _sendError(
        conn,
        'internal_error',
        'Unexpected server error: $e',
        requestId: msg.requestId,
      );
    }
  }

  void _onJoinRoom(_ClientConnection conn, LanMessage msg) {
    if (conn.roomId != null) {
      throw const LanRoomException(
        'already_in_room',
        'Connection is already bound to a room.',
      );
    }
    final roomCode = msg.payload['roomCode'];
    final playerId = msg.payload['playerId'];
    final username = msg.payload['username'];
    final avatarId = msg.payload['avatarId'];
    final clientToken = msg.payload['clientToken'];

    if (roomCode is! String || playerId is! String || username is! String) {
      throw const LanRoomException(
        'invalid_join_payload',
        'join_room requires string roomCode, playerId, and username.',
      );
    }
    if (clientToken != null && clientToken is! String) {
      throw const LanRoomException(
        'invalid_join_payload',
        'join_room clientToken must be a string if provided.',
      );
    }

    final outcome = roomManager.joinRoom(
      roomCode: roomCode,
      playerId: playerId,
      username: username,
      avatarId: avatarId is String ? avatarId : 'pen',
      clientToken: clientToken as String?,
    );

    // If reconnecting on a fresh socket, detach previous connection cleanly.
    final roomMap = _roomSockets.putIfAbsent(outcome.roomId, () => {});
    final previous = roomMap[outcome.player.playerId];
    if (previous != null && !identical(previous, conn)) {
      previous.roomId = null;
      previous.playerId = null;
      previous.closed = true;
      previous.subscription?.cancel();
      try {
        previous.socket.close(WebSocketStatus.normalClosure, 'Superseded');
      } catch (_) {}
    }

    conn.roomId = outcome.roomId;
    conn.playerId = outcome.player.playerId;
    roomMap[outcome.player.playerId] = conn;

    // Send full sanitized room state to the joining player first.
    final selfSnap =
        roomManager.snapshotForPlayer(outcome.roomId, outcome.player.playerId);
    if (selfSnap != null) {
      _sendMessage(
        conn,
        LanMessage.now(
          type: LanMessageType.roomState,
          requestId: msg.requestId,
          payload: selfSnap.toJson(),
        ),
      );
    }

    // Notify other connected members in the room.
    _broadcastToRoom(
      outcome.roomId,
      excludePlayerId: outcome.player.playerId,
      buildMessage: (_) => LanMessage.now(
        type: LanMessageType.playerJoined,
        payload: {
          'roomId': outcome.roomId,
          'player': outcome.player.toJson(),
          'reconnected': outcome.reconnected,
        },
      ),
    );
    _broadcastRoomState(outcome.roomId, excludePlayerId: outcome.player.playerId);
    _notifyRoomChanged(outcome.roomId);
  }

  void _onPlayerReady(_ClientConnection conn, LanMessage msg) {
    final (roomId, playerId) = _requireJoinedSession(conn);
    final ready = msg.payload['ready'];
    if (ready is! bool) {
      throw const LanRoomException(
        'invalid_payload',
        'player_ready requires boolean "ready".',
      );
    }

    final started = roomManager.setPlayerReady(
      roomId: roomId,
      playerId: playerId,
      ready: ready,
    );
    _broadcastRoomState(roomId);
    if (started) {
      _broadcastGameStart(roomId);
    }
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
  }

  void _onGameMove(_ClientConnection conn, LanMessage msg) {
    final (roomId, playerId) = _requireJoinedSession(conn);
    final rawMove = msg.payload['move'];
    final Map<String, dynamic> moveMap;
    if (rawMove is Map) {
      moveMap = Map<String, dynamic>.from(rawMove);
    } else if (rawMove == null) {
      // Also allow direct move fields inside payload (excluding spoofed playerId).
      moveMap = Map<String, dynamic>.from(msg.payload)..remove('playerId');
    } else {
      throw const LanRoomException(
        'invalid_move',
        'game_move "move" must be a JSON object.',
      );
    }

    final outcome = roomManager.applyMove(
      roomId: roomId,
      playerId: playerId,
      move: moveMap,
    );
    _broadcastGameUpdate(roomId);
    if (outcome.finished) {
      _broadcastGameFinished(roomId);
    }
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
  }

  void _onPlayerLeft(_ClientConnection conn, LanMessage msg) {
    final (roomId, playerId) = _requireJoinedSession(conn);
    _roomSockets[roomId]?.remove(playerId);
    conn.roomId = null;
    conn.playerId = null;

    final outcome = roomManager.leavePlayer(roomId: roomId, playerId: playerId);
    if (outcome.roomClosed) {
      final remainingSockets =
          _roomSockets.remove(roomId)?.values.toList() ?? const [];
      for (final other in remainingSockets) {
        _sendMessage(
          other,
          LanMessage.now(
            type: LanMessageType.playerLeft,
            payload: {
              'roomId': roomId,
              'playerId': playerId,
              'reason': 'host_closed',
            },
          ),
        );
        other.roomId = null;
        other.playerId = null;
      }
      _notifyRoomChanged(roomId);
      return;
    }

    _broadcastToRoom(
      roomId,
      buildMessage: (_) => LanMessage.now(
        type: LanMessageType.playerLeft,
        payload: {
          'roomId': roomId,
          'playerId': playerId,
          'reason': outcome.forfeitedMatch ? 'forfeit' : 'left',
        },
      ),
    );
    _broadcastRoomState(roomId);
    if (outcome.forfeitedMatch) {
      _broadcastGameFinished(roomId);
    }
    _notifyRoomChanged(roomId);
    _scheduleNpatDeadlineTimer();
  }

  void _handleDisconnect(_ClientConnection conn) {
    if (conn.closed) return;
    conn.closed = true;
    _connections.remove(conn);

    final roomId = conn.roomId;
    final playerId = conn.playerId;
    conn.roomId = null;
    conn.playerId = null;
    if (roomId == null || playerId == null) return;

    final roomMap = _roomSockets[roomId];
    if (roomMap != null && identical(roomMap[playerId], conn)) {
      roomMap.remove(playerId);
    }

    final changed =
        roomManager.markDisconnected(roomId: roomId, playerId: playerId);
    if (!changed) return;

    _broadcastToRoom(
      roomId,
      buildMessage: (_) => LanMessage.now(
        type: LanMessageType.playerLeft,
        payload: {
          'roomId': roomId,
          'playerId': playerId,
          'reason': 'disconnected',
        },
      ),
    );
    _broadcastRoomState(roomId);
    _notifyRoomChanged(roomId);
  }

  (String, String) _requireJoinedSession(_ClientConnection conn) {
    final roomId = conn.roomId;
    final playerId = conn.playerId;
    if (roomId == null || playerId == null) {
      throw const LanRoomException(
        'not_in_room',
        'Join a room before sending room or game actions.',
      );
    }
    return (roomId, playerId);
  }

  void _broadcastRoomState(String roomId, {String? excludePlayerId}) {
    _broadcastToRoom(
      roomId,
      excludePlayerId: excludePlayerId,
      buildMessage: (recipientId) {
        final snap = roomManager.snapshotForPlayer(roomId, recipientId);
        if (snap == null) return null;
        return LanMessage.now(
          type: LanMessageType.roomState,
          payload: snap.toJson(),
        );
      },
    );
  }

  void _broadcastGameStart(String roomId) {
    _broadcastToRoom(
      roomId,
      buildMessage: (recipientId) {
        final snap = roomManager.snapshotForPlayer(roomId, recipientId);
        if (snap == null) return null;
        return LanMessage.now(
          type: LanMessageType.gameStart,
          payload: snap.toJson(),
        );
      },
    );
  }

  void _broadcastGameUpdate(String roomId) {
    _broadcastToRoom(
      roomId,
      buildMessage: (recipientId) {
        final snap = roomManager.snapshotForPlayer(roomId, recipientId);
        if (snap == null) return null;
        return LanMessage.now(
          type: LanMessageType.gameUpdate,
          payload: snap.toJson(),
        );
      },
    );
  }

  void _broadcastGameFinished(String roomId) {
    _broadcastToRoom(
      roomId,
      buildMessage: (recipientId) {
        final snap = roomManager.snapshotForPlayer(roomId, recipientId);
        if (snap == null) return null;
        return LanMessage.now(
          type: LanMessageType.gameFinished,
          payload: snap.toJson(),
        );
      },
    );
  }

  void _broadcastToRoom(
    String roomId, {
    String? excludePlayerId,
    required LanMessage? Function(String recipientId) buildMessage,
  }) {
    final sockets = _roomSockets[roomId];
    if (sockets == null || sockets.isEmpty) return;
    for (final entry in sockets.entries.toList()) {
      final recipientId = entry.key;
      if (recipientId == excludePlayerId) continue;
      final conn = entry.value;
      if (conn.closed) continue;
      final msg = buildMessage(recipientId);
      if (msg != null) {
        _sendMessage(conn, msg);
      }
    }
  }

  void _sendError(
    _ClientConnection conn,
    String code,
    String message, {
    String? requestId,
  }) {
    _sendMessage(
      conn,
      LanMessage.now(
        type: LanMessageType.error,
        requestId: requestId,
        payload: {'code': code, 'message': message},
      ),
    );
  }

  void _sendMessage(_ClientConnection conn, LanMessage message) {
    if (conn.closed) return;
    try {
      conn.socket.add(message.encode());
    } catch (_) {}
  }
}
