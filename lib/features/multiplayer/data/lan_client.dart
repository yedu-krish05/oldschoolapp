import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

enum LanConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
  closed,
}

class LanClientException implements Exception {
  const LanClientException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LanClientException($code): $message';
}

class LanClientState extends Equatable {
  const LanClientState({
    this.status = LanConnectionStatus.disconnected,
    this.snapshot,
    this.myPlayerId,
    this.host,
    this.port,
    this.roomCode,
    this.lastErrorCode,
    this.lastErrorMessage,
    this.reconnectAttempt = 0,
    this.lastPongAt,
  });

  final LanConnectionStatus status;
  final LanRoomSnapshot? snapshot;
  final String? myPlayerId;
  final String? host;
  final int? port;
  final String? roomCode;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final int reconnectAttempt;
  final int? lastPongAt;

  LanClientState copyWith({
    LanConnectionStatus? status,
    LanRoomSnapshot? snapshot,
    bool clearSnapshot = false,
    String? myPlayerId,
    String? host,
    int? port,
    String? roomCode,
    String? lastErrorCode,
    String? lastErrorMessage,
    bool clearError = false,
    int? reconnectAttempt,
    int? lastPongAt,
  }) {
    return LanClientState(
      status: status ?? this.status,
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      myPlayerId: myPlayerId ?? this.myPlayerId,
      host: host ?? this.host,
      port: port ?? this.port,
      roomCode: roomCode ?? this.roomCode,
      lastErrorCode: clearError ? null : (lastErrorCode ?? this.lastErrorCode),
      lastErrorMessage:
          clearError ? null : (lastErrorMessage ?? this.lastErrorMessage),
      reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
      lastPongAt: lastPongAt ?? this.lastPongAt,
    );
  }

  @override
  List<Object?> get props => [
        status,
        snapshot,
        myPlayerId,
        host,
        port,
        roomCode,
        lastErrorCode,
        lastErrorMessage,
        reconnectAttempt,
        lastPongAt,
      ];
}

typedef LanWebSocketFactory = WebSocketChannel Function(Uri uri);

/// WebSocket client for joining and playing on an authoritative `LanHostServer`.
class LanClient {
  LanClient({
    LanWebSocketFactory? channelFactory,
    this.connectTimeout = const Duration(seconds: 6),
    this.joinTimeout = const Duration(seconds: 5),
    this.pingInterval = const Duration(seconds: 12),
    this.maxReconnectAttempts = 3,
    this.reconnectBaseDelay = const Duration(milliseconds: 600),
    this.autoReconnect = true,
    bool? isWebOverride,
    Uri? pageUriOverride,
  })  : _channelFactory = channelFactory ?? WebSocketChannel.connect,
        _isWeb = isWebOverride ?? kIsWeb,
        _pageUriOverride = pageUriOverride;

  static const _uuid = Uuid();
  static const Set<String> _forbiddenMoveKeys = {
    'playerId',
    'winner',
    'winnerId',
    'winnerIndex',
    'scores',
    'isGameOver',
    'isWon',
    'isLost',
    'status',
    'fleets',
    'revealedAnswer',
  };

  final LanWebSocketFactory _channelFactory;
  final Duration connectTimeout;
  final Duration joinTimeout;
  final Duration pingInterval;
  final int maxReconnectAttempts;
  final Duration reconnectBaseDelay;
  final bool autoReconnect;
  final bool _isWeb;
  final Uri? _pageUriOverride;

  static bool isLoopbackHost(String host) {
    final normalized = host.trim().toLowerCase();
    return normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '::1' ||
        normalized == '[::1]';
  }

  /// Returns an actionable [LanClientException] when a browser context cannot
  /// open an insecure `ws://` connection due to HTTPS mixed-content policy,
  /// or `null` when no pre-flight browser block applies.
  static LanClientException? browserMixedContentDiagnostic({
    required bool isWeb,
    required Uri? pageUri,
    required String targetHost,
    required int targetPort,
  }) {
    if (!isWeb || pageUri == null) return null;
    if (pageUri.scheme.toLowerCase() != 'https') return null;
    if (isLoopbackHost(targetHost)) return null;
    return LanClientException(
      'browser_mixed_content',
      'Browser blocked ws://$targetHost:$targetPort because this page is served over HTTPS (mixed-content restriction). Switching to wss:// requires a TLS certificate that Android LAN hosts do not provide. Open the Web app over HTTP (or http://localhost for local testing), or use the Android app to join.',
    );
  }

  final _stateController = StreamController<LanClientState>.broadcast();
  final _roomController = StreamController<LanRoomSnapshot?>.broadcast();

  LanClientState _state = const LanClientState();
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  Completer<LanRoomSnapshot>? _pendingJoin;

  String? _targetHost;
  int? _targetPort;
  String? _targetRoomCode;
  String? _playerId;
  String? _clientToken;
  String? _username;
  String _avatarId = 'pen';
  bool _manualClose = false;
  bool _disposed = false;
  bool _awaitingPong = false;

  LanClientState get currentState => _state;
  Stream<LanClientState> get stateStream => _stateController.stream;
  Stream<LanRoomSnapshot?> get roomStream => _roomController.stream;

  /// Connects to `ws://[host]:[port]/ws` and joins [roomCode] as [username].
  Future<LanRoomSnapshot> connectAndJoin({
    required String host,
    required int port,
    required String roomCode,
    required String username,
    String avatarId = 'pen',
    String? playerId,
    String? clientToken,
  }) async {
    if (_disposed) {
      throw const LanClientException('disposed', 'LAN client has been disposed.');
    }

    final cleanHost = host.trim();
    if (!LanQrPayload.isValidHost(cleanHost)) {
      throw const LanClientException('invalid_host', 'Enter a valid host IP address.');
    }
    if (!LanQrPayload.isValidPort(port)) {
      throw const LanClientException(
          'invalid_port', 'Port must be between 1 and 65535.');
    }
    final cleanCode = roomCode.trim().toUpperCase();
    if (!LanQrPayload.isValidRoomCode(cleanCode)) {
      throw const LanClientException(
          'invalid_room_code', 'Room code must be 4–8 letters or numbers.');
    }
    final cleanName = username.trim();
    if (cleanName.length < 2 || cleanName.length > 24) {
      throw const LanClientException(
          'invalid_username', 'Player name must be 2–24 characters.');
    }

    await disconnect(clearTarget: false);

    _manualClose = false;
    _targetHost = cleanHost;
    _targetPort = port;
    _targetRoomCode = cleanCode;
    _playerId = (playerId != null && playerId.trim().isNotEmpty)
        ? playerId.trim()
        : (_playerId ?? _uuid.v4());
    _clientToken = (clientToken != null && clientToken.trim().isNotEmpty)
        ? clientToken.trim()
        : _clientToken;
    _username = cleanName;
    _avatarId = avatarId;

    return _openAndJoin(isReconnect: false);
  }

  /// Attempts to reconnect to the last joined room using the same `playerId`.
  Future<LanRoomSnapshot> reconnect() async {
    if (_disposed) {
      throw const LanClientException('disposed', 'LAN client has been disposed.');
    }
    if (_targetHost == null ||
        _targetPort == null ||
        _targetRoomCode == null ||
        _playerId == null ||
        _username == null) {
      throw const LanClientException(
        'no_previous_session',
        'No previous LAN room session to reconnect to.',
      );
    }
    _manualClose = false;
    await _closeSocketOnly();
    return _openAndJoin(isReconnect: true);
  }

  Future<LanRoomSnapshot> _openAndJoin({required bool isReconnect}) async {
    final host = _targetHost!;
    final port = _targetPort!;
    final roomCode = _targetRoomCode!;
    final playerId = _playerId!;
    final username = _username!;

    _emitState(
      _state.copyWith(
        status: isReconnect
            ? LanConnectionStatus.reconnecting
            : LanConnectionStatus.connecting,
        myPlayerId: playerId,
        host: host,
        port: port,
        roomCode: roomCode,
        clearError: true,
      ),
    );

    final effectivePageUri =
        _pageUriOverride ?? (kIsWeb ? Uri.base : null);
    final mixedContentErr = browserMixedContentDiagnostic(
      isWeb: _isWeb,
      pageUri: effectivePageUri,
      targetHost: host,
      targetPort: port,
    );
    if (mixedContentErr != null) {
      _emitState(_state.copyWith(
        status: LanConnectionStatus.error,
        lastErrorCode: mixedContentErr.code,
        lastErrorMessage: mixedContentErr.message,
      ));
      throw mixedContentErr;
    }

    final uri = Uri(scheme: 'ws', host: host, port: port, path: '/ws');
    final WebSocketChannel channel;
    try {
      channel = _channelFactory(uri);
      await channel.ready.timeout(connectTimeout);
    } on TimeoutException {
      final err = LanClientException(
        'connection_timeout',
        'Timed out connecting to $host:$port. Make sure both devices are on the same Wi-Fi or mobile hotspot.',
      );
      _emitState(_state.copyWith(
        status: LanConnectionStatus.error,
        lastErrorCode: err.code,
        lastErrorMessage: err.message,
      ));
      throw err;
    } catch (e) {
      final String errorCode;
      final String errorMessage;
      if (_isWeb && effectivePageUri?.scheme.toLowerCase() == 'https') {
        errorCode = 'browser_mixed_content';
        errorMessage =
            'Browser blocked ws://$host:$port from an HTTPS origin. Secure wss:// requires a TLS certificate on the host, so open this Web app over HTTP (or http://localhost) or join from the Android app.';
      } else if (_isWeb) {
        errorCode = 'connection_failed';
        errorMessage =
            'Browser could not connect to ws://$host:$port. Verify the Android room is open, both devices share the same Wi-Fi or hotspot, and local network WebSockets are allowed.';
      } else {
        errorCode = 'connection_failed';
        errorMessage =
            'Could not reach host at $host:$port. Check that the room is open and both devices share the same Wi-Fi or hotspot.';
      }
      final err = LanClientException(errorCode, errorMessage);
      _emitState(_state.copyWith(
        status: LanConnectionStatus.error,
        lastErrorCode: err.code,
        lastErrorMessage: err.message,
      ));
      throw err;
    }

    _channel = channel;
    final joinCompleter = Completer<LanRoomSnapshot>();
    _pendingJoin = joinCompleter;

    _socketSub = channel.stream.listen(
      _handleIncomingRaw,
      onDone: _handleSocketClosed,
      onError: (Object error) => _handleSocketError(error),
      cancelOnError: true,
    );

    _send(
      LanMessage.now(
        type: LanMessageType.joinRoom,
        payload: {
          'roomCode': roomCode,
          'playerId': playerId,
          'username': username,
          'avatarId': _avatarId,
          if (_clientToken != null) 'clientToken': _clientToken,
        },
      ),
    );

    try {
      final snap = await joinCompleter.future.timeout(joinTimeout);
      _startPingTimer();
      return snap;
    } on TimeoutException {
      _pendingJoin = null;
      await _closeSocketOnly();
      const err = LanClientException(
        'join_timeout',
        'Host did not respond to join request in time.',
      );
      _emitState(_state.copyWith(
        status: LanConnectionStatus.error,
        lastErrorCode: err.code,
        lastErrorMessage: err.message,
      ));
      throw err;
    } catch (e) {
      _pendingJoin = null;
      await _closeSocketOnly();
      rethrow;
    }
  }

  /// Sends `player_ready` for the connected player.
  Future<void> setReady(bool ready) async {
    _requireConnected();
    _send(
      LanMessage.now(
        type: LanMessageType.playerReady,
        payload: {'ready': ready},
      ),
    );
  }

  /// Sends a validated `game_move` action. Result-override or spoofed
  /// `playerId` fields are rejected/stripped client-side and host-side.
  Future<void> submitMove(Map<String, dynamic> move) async {
    _requireConnected();
    final sanitized = <String, dynamic>{};
    for (final entry in move.entries) {
      if (_forbiddenMoveKeys.contains(entry.key)) {
        throw LanClientException(
          'forbidden_move_field',
          'Field "${entry.key}" cannot be supplied by clients.',
        );
      }
      sanitized[entry.key] = entry.value;
    }
    _send(
      LanMessage.now(
        type: LanMessageType.gameMove,
        payload: {'move': sanitized},
      ),
    );
  }

  /// Sends a `ping` frame to verify host reachability.
  void sendPing() {
    if (_state.status != LanConnectionStatus.connected) return;
    _awaitingPong = true;
    _send(LanMessage.now(type: LanMessageType.ping));
  }

  /// Gracefully leaves the room and disconnects without auto-reconnecting.
  Future<void> leaveRoom() async {
    _manualClose = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (_channel != null && _state.status == LanConnectionStatus.connected) {
      try {
        _send(LanMessage.now(type: LanMessageType.playerLeft));
      } catch (_) {}
    }
    await disconnect(clearTarget: true);
  }

  /// Closes the WebSocket connection cleanly.
  Future<void> disconnect({bool clearTarget = true}) async {
    _manualClose = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeSocketOnly();
    if (clearTarget) {
      _targetHost = null;
      _targetPort = null;
      _targetRoomCode = null;
    }
    if (!_disposed) {
      _emitState(
        _state.copyWith(
          status: LanConnectionStatus.disconnected,
          clearSnapshot: clearTarget,
          reconnectAttempt: 0,
        ),
      );
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect(clearTarget: true);
    await _stateController.close();
    await _roomController.close();
  }

  void _handleIncomingRaw(dynamic raw) {
    final LanMessage msg;
    try {
      msg = LanMessage.parse(raw);
    } on LanProtocolException catch (e) {
      _emitState(_state.copyWith(
        lastErrorCode: e.code,
        lastErrorMessage: e.message,
      ));
      return;
    }

    switch (msg.type) {
      case LanMessageType.roomState:
      case LanMessageType.gameStart:
      case LanMessageType.gameUpdate:
      case LanMessageType.gameFinished:
        final snap = LanRoomSnapshot.fromJson(msg.payload);
        _emitState(
          _state.copyWith(
            status: LanConnectionStatus.connected,
            snapshot: snap,
            clearError: true,
            reconnectAttempt: 0,
          ),
        );
        if (_pendingJoin != null && !_pendingJoin!.isCompleted) {
          _pendingJoin!.complete(snap);
          _pendingJoin = null;
        }
        break;

      case LanMessageType.playerJoined:
        // Wait for or merge with room_state; nothing extra needed if room_state follows.
        break;

      case LanMessageType.playerLeft:
        final reason = msg.payload['reason'] as String?;
        if (reason == 'host_closed') {
          _manualClose = true;
          _emitState(_state.copyWith(
            status: LanConnectionStatus.closed,
            lastErrorCode: 'room_closed',
            lastErrorMessage: 'The host closed this room.',
          ));
        }
        break;

      case LanMessageType.pong:
        _awaitingPong = false;
        final ts = (msg.payload['serverTime'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        _emitState(_state.copyWith(lastPongAt: ts));
        break;

      case LanMessageType.error:
        final code = (msg.payload['code'] as String?) ?? 'server_error';
        final message =
            (msg.payload['message'] as String?) ?? 'Host returned an error.';
        if (_pendingJoin != null && !_pendingJoin!.isCompleted) {
          _pendingJoin!.completeError(LanClientException(code, message));
          _pendingJoin = null;
        }
        final closed = code == 'room_closed';
        if (closed) {
          _manualClose = true;
        }
        _emitState(_state.copyWith(
          status: closed ? LanConnectionStatus.closed : _state.status,
          lastErrorCode: code,
          lastErrorMessage: message,
        ));
        break;
    }
  }

  void _handleSocketError(Object error) {
    if (_pendingJoin != null && !_pendingJoin!.isCompleted) {
      _pendingJoin!.completeError(
        LanClientException('socket_error', error.toString()),
      );
      _pendingJoin = null;
    }
    _scheduleReconnectOrDisconnect('Connection error: $error');
  }

  void _handleSocketClosed() {
    if (_pendingJoin != null && !_pendingJoin!.isCompleted) {
      _pendingJoin!.completeError(
        const LanClientException('connection_closed', 'Connection closed by host.'),
      );
      _pendingJoin = null;
    }
    _scheduleReconnectOrDisconnect('Lost connection to host.');
  }

  void _scheduleReconnectOrDisconnect(String reason) {
    _pingTimer?.cancel();
    _pingTimer = null;
    _socketSub?.cancel();
    _socketSub = null;
    _channel = null;

    if (_disposed || _manualClose || _state.status == LanConnectionStatus.closed) {
      return;
    }

    final nextAttempt = _state.reconnectAttempt + 1;
    if (!autoReconnect ||
        nextAttempt > maxReconnectAttempts ||
        _targetHost == null) {
      _emitState(_state.copyWith(
        status: LanConnectionStatus.error,
        lastErrorCode: 'disconnected',
        lastErrorMessage: reason,
      ));
      return;
    }

    _emitState(_state.copyWith(
      status: LanConnectionStatus.reconnecting,
      reconnectAttempt: nextAttempt,
      lastErrorCode: 'reconnecting',
      lastErrorMessage: 'Reconnecting (attempt $nextAttempt/$maxReconnectAttempts)...',
    ));

    final delay = reconnectBaseDelay * nextAttempt;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () async {
      if (_disposed || _manualClose) return;
      try {
        await _openAndJoin(isReconnect: true);
      } catch (_) {
        if (!_disposed && !_manualClose) {
          _scheduleReconnectOrDisconnect(reason);
        }
      }
    });
  }

  void _startPingTimer() {
    _pingTimer?.cancel();
    _awaitingPong = false;
    _pingTimer = Timer.periodic(pingInterval, (_) {
      if (_awaitingPong) {
        // Silent network drop detected; trigger reconnect flow.
        _awaitingPong = false;
        _scheduleReconnectOrDisconnect(
          'Host heartbeat timed out. Check your Wi-Fi or hotspot connection.',
        );
        return;
      }
      sendPing();
    });
  }

  Future<void> _closeSocketOnly() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    _awaitingPong = false;
    await _socketSub?.cancel();
    _socketSub = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  void _requireConnected() {
    if (_channel == null || _state.status != LanConnectionStatus.connected) {
      throw const LanClientException(
        'not_connected',
        'Not connected to a LAN room.',
      );
    }
  }

  void _send(LanMessage message) {
    _channel?.sink.add(message.encode());
  }

  void _emitState(LanClientState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
    if (!_roomController.isClosed) {
      _roomController.add(next.snapshot);
    }
  }
}
