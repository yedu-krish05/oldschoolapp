import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class LanIdentity {
  const LanIdentity({
    required this.playerId,
    required this.clientSecret,
  });

  final String playerId;
  final String clientSecret;
}

/// Persists a stable local LAN guest player ID and recovery secret across
/// app restarts, screen navigation, and temporary network disconnects.
class LanPlayerIdentityStore {
  LanPlayerIdentityStore([this._prefs]);

  static const String playerIdKey = 'nb_lan_player_id_v1';
  static const String clientSecretKey = 'nb_lan_player_secret_v1';
  static const _uuid = Uuid();

  final SharedPreferences? _prefs;
  LanIdentity? _cached;
  Future<LanIdentity>? _inFlight;

  Future<LanIdentity> getOrCreateIdentity() {
    final cached = _cached;
    if (cached != null) return Future.value(cached);
    final pending = _inFlight;
    if (pending != null) return pending;

    final future = _loadOrCreate();
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
    return future;
  }

  Future<String> getOrCreatePlayerId() async {
    final identity = await getOrCreateIdentity();
    return identity.playerId;
  }

  Future<LanIdentity> _loadOrCreate() async {
    SharedPreferences? prefs = _prefs;
    if (prefs == null) {
      try {
        prefs = await SharedPreferences.getInstance();
      } catch (_) {
        prefs = null;
      }
    }

    String? playerId = prefs?.getString(playerIdKey)?.trim();
    String? secret = prefs?.getString(clientSecretKey)?.trim();

    if (playerId == null || playerId.isEmpty) {
      playerId = _uuid.v4();
      await prefs?.setString(playerIdKey, playerId);
    }
    if (secret == null || secret.isEmpty) {
      secret = _uuid.v4();
      await prefs?.setString(clientSecretKey, secret);
    }

    final identity = LanIdentity(playerId: playerId, clientSecret: secret);
    _cached = identity;
    return identity;
  }
}
