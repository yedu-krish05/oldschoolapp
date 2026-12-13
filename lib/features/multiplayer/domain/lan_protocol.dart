import 'dart:convert';

/// Default TCP port used by Android LAN host servers and client join forms.
const int kDefaultLanPort = 4567;

/// All validated WebSocket JSON message types for LAN multiplayer.
class LanMessageType {
  const LanMessageType._();

  static const String joinRoom = 'join_room';
  static const String playerJoined = 'player_joined';
  static const String playerLeft = 'player_left';
  static const String playerReady = 'player_ready';
  static const String roomState = 'room_state';
  static const String gameStart = 'game_start';
  static const String gameMove = 'game_move';
  static const String gameUpdate = 'game_update';
  static const String gameFinished = 'game_finished';
  static const String ping = 'ping';
  static const String pong = 'pong';
  static const String error = 'error';

  static const Set<String> all = {
    joinRoom,
    playerJoined,
    playerLeft,
    playerReady,
    roomState,
    gameStart,
    gameMove,
    gameUpdate,
    gameFinished,
    ping,
    pong,
    error,
  };
}

class LanProtocolException implements Exception {
  const LanProtocolException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LanProtocolException($code): $message';
}

/// Validated JSON envelope exchanged over LAN WebSockets.
class LanMessage {
  const LanMessage({
    required this.type,
    this.payload = const {},
    this.timestamp = 0,
    this.requestId,
  });

  final String type;
  final Map<String, dynamic> payload;
  final int timestamp;
  final String? requestId;

  static const int maxRawLengthBytes = 65536;

  factory LanMessage.now({
    required String type,
    Map<String, dynamic> payload = const {},
    String? requestId,
  }) {
    if (!LanMessageType.all.contains(type)) {
      throw LanProtocolException('invalid_type', 'Unsupported message type: $type');
    }
    return LanMessage(
      type: type,
      payload: payload,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      requestId: requestId,
    );
  }

  factory LanMessage.parse(dynamic raw) {
    if (raw is! String) {
      throw const LanProtocolException(
        'invalid_frame',
        'WebSocket message must be a UTF-8 JSON text frame.',
      );
    }
    if (raw.length > maxRawLengthBytes) {
      throw const LanProtocolException(
        'payload_too_large',
        'Message exceeds maximum allowed size.',
      );
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const LanProtocolException(
        'invalid_json',
        'Malformed JSON payload.',
      );
    }

    if (decoded is! Map) {
      throw const LanProtocolException(
        'invalid_envelope',
        'Message must be a JSON object.',
      );
    }

    final map = Map<String, dynamic>.from(decoded);
    final rawType = map['type'];
    if (rawType is! String || !LanMessageType.all.contains(rawType)) {
      throw LanProtocolException(
        'invalid_type',
        'Unknown or missing message type: $rawType',
      );
    }

    final rawPayload = map['payload'];
    final Map<String, dynamic> payload;
    if (rawPayload == null) {
      payload = const {};
    } else if (rawPayload is Map) {
      payload = _deepNormalizeMap(rawPayload);
    } else {
      throw const LanProtocolException(
        'invalid_payload',
        'Message payload must be a JSON object.',
      );
    }

    final rawReqId = map['requestId'];
    if (rawReqId != null && rawReqId is! String) {
      throw const LanProtocolException(
        'invalid_request_id',
        'requestId must be a string if provided.',
      );
    }

    final rawTs = map['timestamp'];
    final ts = rawTs is num ? rawTs.toInt() : 0;

    return LanMessage(
      type: rawType,
      payload: payload,
      timestamp: ts,
      requestId: rawReqId as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'payload': payload,
        'timestamp': timestamp,
        if (requestId != null) 'requestId': requestId,
      };

  String encode() => jsonEncode(toJson());

  static Map<String, dynamic> _deepNormalizeMap(Map<dynamic, dynamic> input) {
    final out = <String, dynamic>{};
    for (final entry in input.entries) {
      final k = entry.key.toString();
      final v = entry.value;
      if (v is Map) {
        out[k] = _deepNormalizeMap(v);
      } else if (v is List) {
        out[k] = v
            .map((e) => e is Map ? _deepNormalizeMap(e) : e)
            .toList(growable: false);
      } else {
        out[k] = v;
      }
    }
    return out;
  }
}
