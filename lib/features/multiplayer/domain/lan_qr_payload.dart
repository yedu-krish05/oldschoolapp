import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

class LanQrValidationException implements FormatException {
  const LanQrValidationException(this.message);

  @override
  final String message;

  @override
  int? get offset => null;

  @override
  Object? get source => null;

  @override
  String toString() => 'LanQrValidationException: $message';
}

/// Validated QR payload shared by the LAN Host and scanned by LAN Clients.
class LanQrPayload extends Equatable {
  const LanQrPayload({
    required this.host,
    required this.port,
    required this.roomCode,
    required this.gameType,
  });

  static const String appIdentifier = 'the_notebook_club';
  static const int currentVersion = 1;

  final String host;
  final int port;
  final String roomCode;
  final GameType gameType;

  String encode() => jsonEncode({
        'app': appIdentifier,
        'v': currentVersion,
        'host': host,
        'port': port,
        'code': roomCode,
        'game': gameType.id,
      });

  static bool isValidHost(String host) {
    final trimmed = host.trim();
    if (trimmed.isEmpty || trimmed.length > 253) return false;
    if (RegExp(r'\s').hasMatch(trimmed)) return false;
    // Accept IPv4 or clean local hostname (e.g. 192.168.43.1, 127.0.0.1, localhost)
    final ipv4 = RegExp(
      r'^((25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)$',
    );
    if (ipv4.hasMatch(trimmed)) return true;
    final hostname = RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9\-]*[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]*[a-zA-Z0-9])?)*$');
    return hostname.hasMatch(trimmed);
  }

  static bool isValidPort(int port) => port >= 1 && port <= 65535;

  static bool isValidRoomCode(String code) {
    final normalized = code.trim().toUpperCase();
    return RegExp(r'^[A-Z0-9]{4,8}$').hasMatch(normalized);
  }

  factory LanQrPayload.parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const LanQrValidationException('QR code is empty.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const LanQrValidationException(
        'Invalid QR code format. Expected Notebook Club LAN connection data.',
      );
    }

    if (decoded is! Map) {
      throw const LanQrValidationException('Invalid QR code payload.');
    }

    final map = Map<String, dynamic>.from(decoded);
    if (map['app'] != appIdentifier) {
      throw const LanQrValidationException(
        'This QR code is not a Notebook Club LAN room.',
      );
    }

    final rawHost = map['host'];
    if (rawHost is! String || !isValidHost(rawHost)) {
      throw const LanQrValidationException(
        'QR code contains an invalid host IP address.',
      );
    }

    final rawPort = map['port'];
    final port = rawPort is int ? rawPort : (rawPort is num ? rawPort.toInt() : -1);
    if (!isValidPort(port)) {
      throw const LanQrValidationException('QR code contains an invalid port.');
    }

    final rawCode = map['code'];
    if (rawCode is! String || !isValidRoomCode(rawCode)) {
      throw const LanQrValidationException(
        'QR code contains an invalid room code.',
      );
    }

    final rawGame = map['game'];
    final knownGame = rawGame is String &&
        GameType.values.any((g) => g.id == rawGame);
    if (!knownGame) {
      throw const LanQrValidationException(
        'QR code references an unsupported game.',
      );
    }

    return LanQrPayload(
      host: rawHost.trim(),
      port: port,
      roomCode: rawCode.trim().toUpperCase(),
      gameType: GameType.fromId(rawGame),
    );
  }

  static LanQrPayload? tryParse(String raw) {
    try {
      return LanQrPayload.parse(raw);
    } on LanQrValidationException {
      return null;
    }
  }

  @override
  List<Object?> get props => [host, port, roomCode, gameType];
}
