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

const String _hostIdentityKeyPrefix = 'nb_lan_host';

/// Persists a stable local LAN identity (player ID and recovery secret) across
/// app restarts, screen navigation, and temporary network disconnects.
///
/// A [keyPrefix] may be supplied so an app can keep independent identities for
/// different roles (for example, guest and host) in the same preferences store.
class LanPlayerIdentityStore {
  LanPlayerIdentityStore([this._prefs, this._keyPrefix = defaultKeyPrefix]);

  static const String defaultKeyPrefix = 'nb_lan_player';
  static const String playerIdKey = '${defaultKeyPrefix}_id_v1';
  static const String clientSecretKey = '${defaultKeyPrefix}_secret_v1';
  static const _uuid = Uuid();

  final SharedPreferences? _prefs;
  final String _keyPrefix;
  LanIdentity? _cached;
  Future<LanIdentity>? _inFlight;

  String get _playerIdStorageKey => '${_keyPrefix}_id_v1';
  String get _clientSecretStorageKey => '${_keyPrefix}_secret_v1';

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

    String? playerId = prefs?.getString(_playerIdStorageKey)?.trim();
    String? secret = prefs?.getString(_clientSecretStorageKey)?.trim();

    if (playerId == null || playerId.isEmpty) {
      playerId = _uuid.v4();
      await prefs?.setString(_playerIdStorageKey, playerId);
    }
    if (secret == null || secret.isEmpty) {
      secret = _uuid.v4();
      await prefs?.setString(_clientSecretStorageKey, secret);
    }

    final identity = LanIdentity(playerId: playerId, clientSecret: secret);
    _cached = identity;
    return identity;
  }
}

/// Dedicated host identity persisted separately from the guest identity.
///
/// The guest secret is disclosed to whichever host a player joins, so it must
/// never be reused to authenticate the player's own hosted room. Keeping a
/// distinct host secret prevents a previous host (or any LAN peer) from
/// replaying the guest credential to take over a host seat.
class LanHostIdentityStore extends LanPlayerIdentityStore {
  LanHostIdentityStore([SharedPreferences? prefs])
      : super(prefs, _hostIdentityKeyPrefix);
}
