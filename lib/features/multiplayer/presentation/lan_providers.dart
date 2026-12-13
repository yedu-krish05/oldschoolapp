import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_player_identity.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

class LanSessionState extends Equatable {
  const LanSessionState({
    this.isHost = false,
    this.myPlayerId,
    this.connectionStatus = LanConnectionStatus.disconnected,
    this.snapshot,
    this.hostAddresses = const [],
    this.port,
    this.errorCode,
    this.errorMessage,
  });

  final bool isHost;
  final String? myPlayerId;
  final LanConnectionStatus connectionStatus;
  final LanRoomSnapshot? snapshot;
  final List<String> hostAddresses;
  final int? port;
  final String? errorCode;
  final String? errorMessage;

  String? get primaryHostIp =>
      hostAddresses.isNotEmpty ? hostAddresses.first : null;

  LanQrPayload? get qrPayload {
    final snap = snapshot;
    final p = port;
    final ip = primaryHostIp;
    if (!isHost || snap == null || p == null || ip == null) return null;
    return LanQrPayload(
      host: ip,
      port: p,
      roomCode: snap.roomCode,
      gameType: snap.gameType,
    );
  }

  LanSessionState copyWith({
    bool? isHost,
    String? myPlayerId,
    bool clearPlayerId = false,
    LanConnectionStatus? connectionStatus,
    LanRoomSnapshot? snapshot,
    bool clearSnapshot = false,
    List<String>? hostAddresses,
    int? port,
    bool clearPort = false,
    String? errorCode,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LanSessionState(
      isHost: isHost ?? this.isHost,
      myPlayerId: clearPlayerId ? null : (myPlayerId ?? this.myPlayerId),
      connectionStatus: connectionStatus ?? this.connectionStatus,
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      hostAddresses: hostAddresses ?? this.hostAddresses,
      port: clearPort ? null : (port ?? this.port),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        isHost,
        myPlayerId,
        connectionStatus,
        snapshot,
        hostAddresses,
        port,
        errorCode,
        errorMessage,
      ];
}

typedef LanHostServerFactory = LanHostServerContract Function();
typedef LanClientFactory = LanClient Function();

class LanSessionController extends StateNotifier<LanSessionState> {
  LanSessionController({
    LanHostServerFactory? hostServerFactory,
    LanClientFactory? clientFactory,
    LocalProfileRepository? profileRepository,
    SharedPreferences? prefs,
    LanPlayerIdentityStore? identityStore,
    LanHostIdentityStore? hostIdentityStore,
    bool? isWebOverride,
    Uri? pageUriOverride,
  })  : _hostServerFactory = hostServerFactory ?? (() => LanHostServer()),
        _clientFactory = clientFactory ??
            (() => LanClient(
                  isWebOverride: isWebOverride,
                  pageUriOverride: pageUriOverride,
                )),
        _profileRepository = profileRepository,
        _identityStore = identityStore ?? LanPlayerIdentityStore(prefs),
        _hostIdentityStore = hostIdentityStore ?? LanHostIdentityStore(prefs),
        _isWeb = isWebOverride ?? kIsWeb,
        super(const LanSessionState());

  final LanHostServerFactory _hostServerFactory;
  final LanClientFactory _clientFactory;
  final LocalProfileRepository? _profileRepository;
  final LanPlayerIdentityStore _identityStore;
  final LanHostIdentityStore _hostIdentityStore;
  final bool _isWeb;
  final Set<String> _recordedMatchKeys = {};

  Future<String> getOrCreatePlayerId() => _identityStore.getOrCreatePlayerId();

  LanHostServerContract? _server;
  StreamSubscription<String>? _serverRoomSub;
  LanClient? _client;
  StreamSubscription<LanClientState>? _clientStateSub;

  Future<LanRoomSnapshot> createAndHostRoom({
    required GameType gameType,
    required String hostUsername,
    String avatarId = 'pen',
    Map<String, dynamic> config = const {},
    int port = kDefaultLanPort,
    Object? bindAddress,
  }) async {
    if (_isWeb) {
      throw const LanServerException(
        'unsupported_platform',
        'Hosting a local Wi-Fi server requires the Android application and is not supported in web browsers.',
      );
    }
    final cleanName = hostUsername.trim();
    if (cleanName.length < 2 || cleanName.length > 24) {
      throw const LanClientException(
        'invalid_username',
        'Player name must be 2–24 characters.',
      );
    }

    await _teardownAll();

    final hostIdentity = await _hostIdentityStore.getOrCreateIdentity();
    final hostPlayerId = hostIdentity.playerId;
    final server = _hostServerFactory();
    _server = server;

    final boundPort = await server.start(
      bindAddress: bindAddress,
      port: port,
      allowPortFallback: true,
    );

    final snap = server.createHostedRoom(
      gameType: gameType,
      hostPlayerId: hostPlayerId,
      hostUsername: cleanName,
      hostAvatarId: avatarId,
      hostClientToken: hostIdentity.clientSecret,
      maxPlayers: gameType == GameType.npat ? 4 : 2,
      config: config,
      autoStartWhenAllReady: false,
    );

    _serverRoomSub = server.roomChanges.listen((changedRoomId) {
      if (changedRoomId != snap.roomId || !mounted) return;
      final latest = server.roomManager.snapshotForPlayer(
        snap.roomId,
        hostPlayerId,
      );
      if (latest == null) {
        state = state.copyWith(
          connectionStatus: LanConnectionStatus.closed,
          errorCode: 'room_closed',
          errorMessage: 'Room was closed.',
        );
      } else {
        state = state.copyWith(snapshot: latest, clearError: true);
        _maybeRecordFinishedMatch(
          latest,
          myPlayerId: hostPlayerId,
          isHost: true,
        );
      }
    });

    state = LanSessionState(
      isHost: true,
      myPlayerId: hostPlayerId,
      connectionStatus: LanConnectionStatus.connected,
      snapshot: snap,
      hostAddresses: server.hostAddresses,
      port: boundPort,
    );
    return snap;
  }

  Future<LanRoomSnapshot> joinRoom({
    required String host,
    required int port,
    required String roomCode,
    required String username,
    String avatarId = 'pen',
    String? playerId,
    String? clientToken,
  }) async {
    await _teardownAll();

    String? resolvedPlayerId =
        (playerId != null && playerId.trim().isNotEmpty) ? playerId.trim() : null;
    String? resolvedToken =
        (clientToken != null && clientToken.trim().isNotEmpty)
            ? clientToken.trim()
            : null;
    if (resolvedPlayerId == null) {
      final identity = await _identityStore.getOrCreateIdentity();
      resolvedPlayerId = identity.playerId;
      resolvedToken ??= identity.clientSecret;
    }

    final client = _clientFactory();
    _client = client;
    _clientStateSub = client.stateStream.listen((cs) {
      if (!mounted) return;
      state = state.copyWith(
        isHost: false,
        myPlayerId: cs.myPlayerId,
        connectionStatus: cs.status,
        snapshot: cs.snapshot,
        hostAddresses: cs.host != null ? [cs.host!] : const [],
        port: cs.port,
        errorCode: cs.lastErrorCode,
        errorMessage: cs.lastErrorMessage,
        clearError: cs.lastErrorMessage == null,
      );
      if (cs.snapshot != null && cs.myPlayerId != null) {
        _maybeRecordFinishedMatch(
          cs.snapshot!,
          myPlayerId: cs.myPlayerId!,
          isHost: false,
        );
      }
    });

    final snap = await client.connectAndJoin(
      host: host,
      port: port,
      roomCode: roomCode,
      username: username,
      avatarId: avatarId,
      playerId: resolvedPlayerId,
      clientToken: resolvedToken,
    );

    if (mounted) {
      state = LanSessionState(
        isHost: false,
        myPlayerId: client.currentState.myPlayerId,
        connectionStatus: client.currentState.status,
        snapshot: snap,
        hostAddresses: [host.trim()],
        port: port,
      );
      final myId = client.currentState.myPlayerId;
      if (myId != null) {
        _maybeRecordFinishedMatch(snap, myPlayerId: myId, isHost: false);
      }
    }
    return snap;
  }

  Future<void> setReady(bool ready) async {
    final snap = state.snapshot;
    final myId = state.myPlayerId;
    if (snap == null || myId == null) return;

    if (state.isHost && _server != null) {
      _server!.setHostReady(
        roomId: snap.roomId,
        hostPlayerId: myId,
        ready: ready,
      );
    } else if (_client != null) {
      await _client!.setReady(ready);
    }
  }

  Future<void> startGame() async {
    final snap = state.snapshot;
    final myId = state.myPlayerId;
    if (!state.isHost || _server == null || snap == null || myId == null) {
      throw const LanClientException(
        'not_authorized',
        'Only the room host can start the game.',
      );
    }
    _server!.startHostedGame(roomId: snap.roomId, hostPlayerId: myId);
  }

  Future<void> requestRematch() async {
    final snap = state.snapshot;
    final myId = state.myPlayerId;
    if (!state.isHost || _server == null || snap == null || myId == null) {
      throw const LanClientException(
        'not_authorized',
        'Only the room host can initiate a rematch.',
      );
    }
    _server!.startRematch(roomId: snap.roomId, hostPlayerId: myId);
  }

  Future<void> refreshHostAddresses() async {
    if (!state.isHost || _server == null) return;
    final addrs = await _server!.refreshHostAddresses();
    if (mounted) {
      state = state.copyWith(hostAddresses: addrs);
    }
  }

  Future<void> submitMove(Map<String, dynamic> move) async {
    final snap = state.snapshot;
    final myId = state.myPlayerId;
    if (snap == null || myId == null) return;

    if (state.isHost && _server != null) {
      _server!.submitHostMove(
        roomId: snap.roomId,
        hostPlayerId: myId,
        move: move,
      );
    } else if (_client != null) {
      await _client!.submitMove(move);
    }
  }

  Future<void> reconnect() async {
    if (state.isHost || _client == null) return;
    await _client!.reconnect();
  }

  Future<void> leaveOrClose() async {
    await _teardownAll();
    if (mounted) {
      state = const LanSessionState();
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void _maybeRecordFinishedMatch(
    LanRoomSnapshot snap, {
    required String myPlayerId,
    required bool isHost,
  }) {
    if (snap.status != LanRoomStatus.finished) return;
    final repo = _profileRepository;
    if (repo == null) return;

    final matchKey = snap.matchId.isNotEmpty
        ? '${snap.roomId}:${snap.matchId}'
        : '${snap.roomId}:${snap.matchNumber}';
    if (!_recordedMatchKeys.add(matchKey)) return;

    unawaited(_persistMatchRecord(repo, snap, myPlayerId, isHost, matchKey));
  }

  Future<void> _persistMatchRecord(
    LocalProfileRepository repo,
    LanRoomSnapshot snap,
    String myPlayerId,
    bool isHost,
    String matchKey,
  ) async {
    try {
      final active = await repo.ensureActiveProfile();
      final existing = await repo.getMatchesForProfile(active.uid, limit: 100);
      if (existing.any((m) => m.roomId == matchKey)) {
        return;
      }

      final opponentIds =
          snap.playerOrder.where((id) => id != myPlayerId).toList();
      final opponentName = opponentIds.isEmpty
          ? 'Opponent'
          : opponentIds
              .map((id) => snap.players[id]?.username ?? 'Player')
              .join(', ');
      final isDraw = snap.isDraw;
      final isWin = !isDraw && snap.winnerId == myPlayerId;
      final myScore = snap.scores[myPlayerId] ?? (isWin ? 1 : 0);
      final opponentScore = opponentIds.isEmpty
          ? 0
          : opponentIds
              .map((id) => snap.scores[id] ?? 0)
              .reduce((a, b) => a > b ? a : b);

      await repo.recordMatch(
        profileId: active.uid,
        gameType: snap.gameType.id,
        mode: isHost ? 'lan_host' : 'lan_client',
        opponentName: opponentName,
        isWin: isWin,
        isDraw: isDraw,
        myScore: myScore,
        opponentScore: opponentScore,
        roomId: matchKey,
      );
    } catch (e, st) {
      debugPrint('Failed to record LAN match ($matchKey): $e\n$st');
    }
  }

  Future<void> _teardownAll() async {
    final wasHost = mounted ? state.isHost : false;
    final currentSnap = mounted ? state.snapshot : null;

    await _serverRoomSub?.cancel();
    _serverRoomSub = null;
    if (_server != null) {
      if (wasHost && currentSnap != null) {
        await _server!.closeHostedRoom(currentSnap.roomId);
      }
      await _server!.stop();
      _server = null;
    }

    await _clientStateSub?.cancel();
    _clientStateSub = null;
    if (_client != null) {
      await _client!.leaveRoom();
      await _client!.dispose();
      _client = null;
    }
  }

  @override
  void dispose() {
    if (!mounted) return;
    unawaited(_teardownAll());
    super.dispose();
  }
}

/// Whether the current platform is running inside a Web browser.
final isWebPlatformProvider = Provider<bool>((ref) => kIsWeb);

/// Optional page URI override for deterministic Web diagnostics testing.
final webPageUriProvider = Provider<Uri?>(
  (ref) => ref.watch(isWebPlatformProvider) ? Uri.base : null,
);

final lanPlayerIdentityProvider = Provider<LanPlayerIdentityStore>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return LanPlayerIdentityStore(prefs);
});

final lanHostIdentityProvider = Provider<LanHostIdentityStore>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return LanHostIdentityStore(prefs);
});

final lanSessionProvider =
    StateNotifierProvider<LanSessionController, LanSessionState>((ref) {
  final localProfileRepo = ref.watch(localProfileRepositoryProvider);
  final identityStore = ref.watch(lanPlayerIdentityProvider);
  final hostIdentityStore = ref.watch(lanHostIdentityProvider);
  final isWeb = ref.watch(isWebPlatformProvider);
  final pageUri = ref.watch(webPageUriProvider);
  return LanSessionController(
    profileRepository: localProfileRepo,
    identityStore: identityStore,
    hostIdentityStore: hostIdentityStore,
    isWebOverride: isWeb,
    pageUriOverride: pageUri,
  );
});
