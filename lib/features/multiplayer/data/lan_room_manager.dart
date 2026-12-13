import 'dart:math';

import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/domain/dots_and_boxes_engine.dart';
import 'package:the_notebook_club/features/games/hangman/domain/hangman_engine.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/sos/domain/sos_engine.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/domain/tic_tac_toe_engine.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:uuid/uuid.dart';

class LanRoomException implements Exception {
  const LanRoomException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LanRoomException($code): $message';
}

class JoinRoomOutcome {
  const JoinRoomOutcome({
    required this.roomId,
    required this.player,
    required this.reconnected,
  });

  final String roomId;
  final LanPlayer player;
  final bool reconnected;
}

class MoveOutcome {
  const MoveOutcome({
    required this.roomId,
    required this.becamePlaying,
    required this.finished,
  });

  final String roomId;
  final bool becamePlaying;
  final bool finished;
}

class LeaveRoomOutcome {
  const LeaveRoomOutcome({
    required this.roomId,
    required this.playerId,
    required this.roomClosed,
    required this.forfeitedMatch,
  });

  final String roomId;
  final String playerId;
  final bool roomClosed;
  final bool forfeitedMatch;
}

class ExpiredSeatEvent {
  const ExpiredSeatEvent({
    required this.roomId,
    required this.playerId,
    required this.roomClosed,
    required this.forfeitedMatch,
  });

  final String roomId;
  final String playerId;
  final bool roomClosed;
  final bool forfeitedMatch;
}

class RoomCleanupReport {
  const RoomCleanupReport({
    this.expiredSeats = const [],
    this.closedRoomIds = const [],
  });

  final List<ExpiredSeatEvent> expiredSeats;
  final List<String> closedRoomIds;

  bool get hasChanges => expiredSeats.isNotEmpty || closedRoomIds.isNotEmpty;

  Set<String> get affectedRoomIds => {
        for (final e in expiredSeats) e.roomId,
        ...closedRoomIds,
      };
}

/// Emitted when the host automatically finalizes an NPAT round because its
/// authoritative deadline elapsed.
class NpatDeadlineEvent {
  const NpatDeadlineEvent({
    required this.roomId,
    required this.finished,
  });

  final String roomId;
  final bool finished;
}

typedef ClockFn = DateTime Function();

class _HostedRoom {
  _HostedRoom({
    required this.roomId,
    required this.roomCode,
    required this.gameType,
    required this.hostPlayerId,
    required this.maxPlayers,
    required this.config,
    required this.autoStartWhenAllReady,
    required this.matchId,
    required this.createdAt,
  }) : updatedAt = createdAt;

  final String roomId;
  final String roomCode;
  final GameType gameType;
  final String hostPlayerId;
  final int maxPlayers;
  final Map<String, dynamic> config;
  final bool autoStartWhenAllReady;
  final int createdAt;
  int updatedAt;

  String matchId;
  int matchNumber = 1;
  LanRoomStatus status = LanRoomStatus.waiting;
  final List<String> playerOrder = [];
  final Map<String, LanPlayer> players = {};
  final Map<String, int> disconnectedAtByPlayer = {};
  final Set<String> expiredPlayerIds = {};
  final Map<String, String> seatTokens = {};

  String? winnerId;
  bool isDraw = false;
  Map<String, int> scores = {};

  // Authoritative in-memory game states (secrets never leave host memory).
  TicTacToeState? ticTacToe;
  SosState? sos;
  DotsAndBoxesState? dotsAndBoxes;
  HangmanState? hangman;
  NpatState? npat;
  BattleshipLocalState? battleship;
  final Set<String> battleshipReadyPlayers = {};

  // Authoritative NPAT timing. Only the host writes these values; clients
  // receive them read-only in sanitized snapshots.
  int npatRoundStartedAtMs = 0;
  int npatRoundDeadlineMs = 0;
}

/// Authoritative host-side manager for LAN game rooms, membership, turns,
/// secret isolation, and cleanup.
class LanRoomManager {
  LanRoomManager({
    Random? rng,
    ClockFn? clock,
    this.defaultReconnectGrace = defaultReconnectGracePeriod,
    this.defaultIdleTimeout = defaultIdleRoomTimeout,
  })  : _rng = rng ?? Random(),
        _clock = clock ?? DateTime.now;

  static const Duration defaultReconnectGracePeriod = Duration(seconds: 90);
  static const Duration defaultIdleRoomTimeout = Duration(minutes: 30);

  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const _uuid = Uuid();
  static const Set<String> _forbiddenClientResultKeys = {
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

  final Random _rng;
  final ClockFn _clock;
  final Duration defaultReconnectGrace;
  final Duration defaultIdleTimeout;
  final Map<String, _HostedRoom> _roomsById = {};
  final Map<String, String> _roomIdByCode = {};

  int _nowMs() => _clock().millisecondsSinceEpoch;

  /// Current host time in epoch milliseconds. Exposed so the server can align
  /// its deadline timer with the same clock the manager uses.
  int get currentTimeMs => _nowMs();

  int get activeRoomCount => _roomsById.length;

  List<String> get activeRoomIds => List.unmodifiable(_roomsById.keys);

  bool hasRoom(String roomId) => _roomsById.containsKey(roomId);

  bool hasRoomCode(String roomCode) =>
      _roomIdByCode.containsKey(_normalizeCode(roomCode));

  /// Creates a new LAN room and registers the host as Seat 0.
  LanRoomSnapshot createRoom({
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
    final cleanHostId = _validatePlayerId(hostPlayerId);
    final cleanName = _validateUsername(hostUsername);
    _validateCapacity(gameType, maxPlayers);

    final code = roomCode != null ? _normalizeCode(roomCode) : _generateUniqueCode();
    if (code.length < 4 || code.length > 8) {
      throw const LanRoomException(
        'invalid_room_code',
        'Room code must be 4–8 characters.',
      );
    }
    if (_roomIdByCode.containsKey(code)) {
      throw LanRoomException(
        'duplicate_room_code',
        'Room code $code is already in use.',
      );
    }

    final now = _nowMs();
    final roomId = _uuid.v4();
    final room = _HostedRoom(
      roomId: roomId,
      roomCode: code,
      gameType: gameType,
      hostPlayerId: cleanHostId,
      maxPlayers: maxPlayers,
      config: Map<String, dynamic>.from(config),
      autoStartWhenAllReady: autoStartWhenAllReady,
      matchId: _uuid.v4(),
      createdAt: now,
    );

    room.playerOrder.add(cleanHostId);
    room.players[cleanHostId] = LanPlayer(
      playerId: cleanHostId,
      username: cleanName,
      avatarId: hostAvatarId,
      seatIndex: 0,
      ready: false,
      connected: true,
      isHost: true,
      joinedAt: now,
      lastSeenAt: now,
    );

    // Every host seat is bound to a secret credential. Remote clients only see
    // the public playerId/username, so they cannot claim this seat without the
    // token registered here.
    room.seatTokens[cleanHostId] = _resolveSeatToken(hostClientToken);

    _roomsById[roomId] = room;
    _roomIdByCode[code] = roomId;
    return snapshotForPlayer(roomId, cleanHostId)!;
  }

  /// Joins an existing room by code (or reconnects an existing member).
  JoinRoomOutcome joinRoom({
    required String roomCode,
    required String playerId,
    required String username,
    String avatarId = 'pen',
    String? clientToken,
  }) {
    final code = _normalizeCode(roomCode);
    final roomId = _roomIdByCode[code];
    if (roomId == null) {
      throw const LanRoomException('room_not_found', 'Room code not found.');
    }
    final room = _roomsById[roomId]!;
    if (room.status == LanRoomStatus.closed) {
      throw const LanRoomException('room_closed', 'Room has closed.');
    }

    final cleanPid = _validatePlayerId(playerId);
    final cleanName = _validateUsername(username);
    final cleanToken = (clientToken != null && clientToken.trim().isNotEmpty)
        ? clientToken.trim()
        : null;
    final now = _nowMs();

    // Expire any disconnected seats whose 90s grace window has elapsed before
    // resolving reconnect eligibility.
    _expireDisconnectedSeatsInRoom(
      room,
      nowMs: now,
      gracePeriod: defaultReconnectGrace,
    );
    if (room.status == LanRoomStatus.closed || !_roomsById.containsKey(roomId)) {
      throw const LanRoomException('room_closed', 'Room has closed.');
    }
    if (room.expiredPlayerIds.contains(cleanPid)) {
      throw const LanRoomException(
        'seat_expired',
        'Your 90-second reconnect grace period has expired, so your previous seat can no longer be reclaimed.',
      );
    }

    room.updatedAt = now;

    // Existing member reconnecting within the grace window. Seats are bound to
    // a secret token at creation; playerId/username alone is never sufficient
    // to reclaim a seat, so a visible host identity cannot be hijacked.
    final existing = room.players[cleanPid];
    if (existing != null) {
      final registeredToken = room.seatTokens[cleanPid];
      if (registeredToken == null) {
        throw const LanRoomException(
          'not_authorized',
          'This seat cannot be reclaimed without a valid client secret.',
        );
      }
      if (cleanToken == null || cleanToken != registeredToken) {
        throw const LanRoomException(
          'not_authorized',
          'Invalid client secret for this seat.',
        );
      }
      room.disconnectedAtByPlayer.remove(cleanPid);
      final updated = existing.copyWith(
        username: cleanName,
        avatarId: avatarId,
        connected: true,
        lastSeenAt: now,
      );
      room.players[cleanPid] = updated;
      return JoinRoomOutcome(
        roomId: roomId,
        player: updated,
        reconnected: true,
      );
    }

    if (room.status != LanRoomStatus.waiting) {
      throw const LanRoomException(
        'match_already_started',
        'Cannot join a match that has already started.',
      );
    }
    if (room.players.length >= room.maxPlayers) {
      throw const LanRoomException('room_full', 'Room is full.');
    }

    final seat = room.playerOrder.length;
    final player = LanPlayer(
      playerId: cleanPid,
      username: cleanName,
      avatarId: avatarId,
      seatIndex: seat,
      ready: false,
      connected: true,
      isHost: false,
      joinedAt: now,
      lastSeenAt: now,
    );
    room.playerOrder.add(cleanPid);
    room.players[cleanPid] = player;
    // Bind the new seat to its credential so every seat is authenticated and
    // can only be reclaimed by the client that created it. Callers that do not
    // supply a token still receive an unguessable one, so the seat can never be
    // reclaimed with a playerId/username alone.
    room.seatTokens[cleanPid] = _resolveSeatToken(cleanToken);

    return JoinRoomOutcome(
      roomId: roomId,
      player: player,
      reconnected: false,
    );
  }

  /// Whether at least two players are present and every player in the
  /// room order is both connected and explicitly Ready. This is the
  /// single server-side readiness predicate used by both the auto-start
  /// path in [setPlayerReady] and the explicit [startGame] transition.
  bool _everyoneReady(_HostedRoom room) =>
      room.playerOrder.length >= 2 &&
      room.playerOrder.every(
        (id) =>
            room.players[id]?.ready == true &&
            room.players[id]?.connected == true,
      );

  /// Marks a member ready/unready while in `waiting`. Transitions to `setup`
  /// or `playing` automatically once >= 2 players are present and all are ready.
  bool setPlayerReady({
    required String roomId,
    required String playerId,
    required bool ready,
  }) {
    final room = _requireRoom(roomId);
    final player = _requireMember(room, playerId);
    if (room.status != LanRoomStatus.waiting) {
      throw const LanRoomException(
        'invalid_phase',
        'Ready status can only change in the waiting room.',
      );
    }

    final now = _nowMs();
    room.updatedAt = now;
    room.players[playerId] = player.copyWith(ready: ready, lastSeenAt: now);

    if (!room.autoStartWhenAllReady) {
      return false;
    }

    final everyoneReady = _everyoneReady(room);
    if (everyoneReady) {
      _initializeMatchState(room);
      return true;
    }
    return false;
  }

  /// Explicitly starts a waiting room match; only the host may invoke this
  /// and at least 2 connected players must be present.
  void startGame({
    required String roomId,
    required String hostPlayerId,
  }) {
    final room = _requireRoom(roomId);
    _requireMember(room, hostPlayerId);
    if (hostPlayerId != room.hostPlayerId) {
      throw const LanRoomException(
        'not_authorized',
        'Only the room host can start the game.',
      );
    }
    if (room.status != LanRoomStatus.waiting) {
      throw const LanRoomException(
        'invalid_phase',
        'Game has already started or closed.',
      );
    }
    final connectedCount =
        room.players.values.where((p) => p.connected).length;
    if (connectedCount < 2) {
      throw const LanRoomException(
        'not_enough_players',
        'At least 2 connected players are required to start.',
      );
    }
    if (!_everyoneReady(room)) {
      throw const LanRoomException(
        'players_not_ready',
        'All players must be Ready before the host can start the game.',
      );
    }
    room.updatedAt = _nowMs();
    _initializeMatchState(room);
  }

  /// Starts a clean rematch in the existing room, preserving connected players
  /// and resetting all engine state so previous match data cannot leak.
  void requestRematch({
    required String roomId,
    required String hostPlayerId,
  }) {
    final room = _requireRoom(roomId);
    _requireMember(room, hostPlayerId);
    if (hostPlayerId != room.hostPlayerId) {
      throw const LanRoomException(
        'not_authorized',
        'Only the room host can initiate a rematch.',
      );
    }
    if (room.status != LanRoomStatus.finished) {
      throw const LanRoomException(
        'invalid_phase',
        'Rematch is only available after the current match finishes.',
      );
    }
    final connectedCount =
        room.players.values.where((p) => p.connected).length;
    if (connectedCount < 2) {
      throw const LanRoomException(
        'not_enough_players',
        'At least 2 connected players are required for a rematch.',
      );
    }
    room.updatedAt = _nowMs();
    room.matchNumber += 1;
    _initializeMatchState(room);
  }

  /// Applies an authoritative move or secret-setup action for [playerId].
  /// Never trusts client-submitted results or spoofed player IDs.
  MoveOutcome applyMove({
    required String roomId,
    required String playerId,
    required Map<String, dynamic> move,
  }) {
    final room = _requireRoom(roomId);
    final player = _requireMember(room, playerId);

    for (final key in move.keys) {
      if (_forbiddenClientResultKeys.contains(key)) {
        throw LanRoomException(
          'unauthorized_payload',
          'Clients cannot submit authoritative result field "$key".',
        );
      }
    }

    if (room.status != LanRoomStatus.setup &&
        room.status != LanRoomStatus.playing) {
      throw const LanRoomException(
        'match_not_active',
        'Match is not currently accepting moves.',
      );
    }

    room.updatedAt = _nowMs();
    room.players[playerId] = player.copyWith(lastSeenAt: room.updatedAt);

    switch (room.gameType) {
      case GameType.ticTacToe:
        return _applyTicTacToeMove(room, player, move);
      case GameType.sos:
        return _applySosMove(room, player, move);
      case GameType.dotsAndBoxes:
        return _applyDotsMove(room, player, move);
      case GameType.hangman:
        return _applyHangmanMove(room, player, move);
      case GameType.npat:
        return _applyNpatMove(room, player, move);
      case GameType.battleship:
        return _applyBattleshipMove(room, player, move);
    }
  }

  /// Marks a player as disconnected without removing their seat, starting
  /// the reconnection grace timer for [playerId].
  bool markDisconnected({
    required String roomId,
    required String playerId,
  }) {
    final room = _roomsById[roomId];
    if (room == null) return false;
    final player = room.players[playerId];
    if (player == null) return false;
    final now = _nowMs();
    room.updatedAt = now;
    // Preserve original disconnect timestamp if already disconnected.
    room.disconnectedAtByPlayer.putIfAbsent(playerId, () => now);
    room.players[playerId] = player.copyWith(
      connected: false,
      ready: room.status == LanRoomStatus.waiting ? false : player.ready,
      lastSeenAt: now,
    );
    return true;
  }

  /// Handles explicit player departure or forfeit.
  LeaveRoomOutcome leavePlayer({
    required String roomId,
    required String playerId,
  }) {
    final room = _requireRoom(roomId);
    _requireMember(room, playerId);
    final now = _nowMs();
    room.updatedAt = now;
    room.disconnectedAtByPlayer.remove(playerId);

    if (room.status == LanRoomStatus.waiting) {
      if (playerId == room.hostPlayerId) {
        closeRoom(roomId);
        return LeaveRoomOutcome(
          roomId: roomId,
          playerId: playerId,
          roomClosed: true,
          forfeitedMatch: false,
        );
      }
      _removeWaitingPlayer(room, playerId);
      return LeaveRoomOutcome(
        roomId: roomId,
        playerId: playerId,
        roomClosed: false,
        forfeitedMatch: false,
      );
    }

    if (room.status == LanRoomStatus.setup ||
        room.status == LanRoomStatus.playing) {
      final leaving = room.players[playerId]!;
      room.players[playerId] =
          leaving.copyWith(connected: false, lastSeenAt: now);
      if (playerId == room.hostPlayerId) {
        closeRoom(roomId);
        return LeaveRoomOutcome(
          roomId: roomId,
          playerId: playerId,
          roomClosed: true,
          forfeitedMatch: false,
        );
      }
      final forfeited = _forfeitIfSinglePlayerRemains(room);
      return LeaveRoomOutcome(
        roomId: roomId,
        playerId: playerId,
        roomClosed: false,
        forfeitedMatch: forfeited,
      );
    }

    // Finished or closed
    if (playerId == room.hostPlayerId) {
      closeRoom(roomId);
      return LeaveRoomOutcome(
        roomId: roomId,
        playerId: playerId,
        roomClosed: true,
        forfeitedMatch: false,
      );
    }
    room.players[playerId] =
        room.players[playerId]!.copyWith(connected: false, lastSeenAt: now);
    return LeaveRoomOutcome(
      roomId: roomId,
      playerId: playerId,
      roomClosed: false,
      forfeitedMatch: false,
    );
  }

  /// Closes and removes a room and all in-memory secrets.
  bool closeRoom(String roomId) {
    final room = _roomsById.remove(roomId);
    if (room == null) return false;
    room.status = LanRoomStatus.closed;
    _roomIdByCode.remove(room.roomCode);
    room.disconnectedAtByPlayer.clear();
    room.expiredPlayerIds.clear();
    room.seatTokens.clear();
    room.ticTacToe = null;
    room.sos = null;
    room.dotsAndBoxes = null;
    room.hangman = null;
    room.npat = null;
    room.battleship = null;
    room.battleshipReadyPlayers.clear();
    room.npatRoundStartedAtMs = 0;
    room.npatRoundDeadlineMs = 0;
    return true;
  }

  /// Removes rooms where no players remain connected (or idle past [maxIdle]).
  List<String> cleanupDisconnectedRooms({Duration? maxIdle, int? nowMs}) {
    final now = nowMs ?? _nowMs();
    final toRemove = <String>[];
    for (final entry in _roomsById.entries) {
      final room = entry.value;
      final anyConnected = room.players.values.any((p) => p.connected);
      final idleExpired =
          maxIdle != null && (now - room.updatedAt) >= maxIdle.inMilliseconds;
      if (!anyConnected && (maxIdle == null || idleExpired)) {
        toRemove.add(entry.key);
      } else if (room.status == LanRoomStatus.closed) {
        toRemove.add(entry.key);
      }
    }
    for (final id in toRemove) {
      closeRoom(id);
    }
    return toRemove;
  }

  /// Runs automatic room maintenance:
  /// 1. Expires disconnected seats whose [reconnectGracePeriod] (default 90s)
  ///    has elapsed and updates room lifecycle accordingly.
  /// 2. Cleans up closed rooms, rooms where all players disconnected past grace,
  ///    and idle `waiting` / `finished` rooms past [idleRoomTimeout].
  /// 3. Protects active (`setup` / `playing`) rooms from idle deletion while
  ///    at least one player remains connected.
  RoomCleanupReport cleanupExpiredAndIdleRooms({
    Duration? reconnectGracePeriod,
    Duration? idleRoomTimeout,
    int? nowMs,
  }) {
    final now = nowMs ?? _nowMs();
    final grace = reconnectGracePeriod ?? defaultReconnectGrace;
    final idleTimeout = idleRoomTimeout ?? defaultIdleTimeout;

    final expiredSeats = <ExpiredSeatEvent>[];
    final closedRoomIds = <String>[];

    for (final roomId in _roomsById.keys.toList()) {
      final room = _roomsById[roomId];
      if (room == null) continue;

      final events = _expireDisconnectedSeatsInRoom(
        room,
        nowMs: now,
        gracePeriod: grace,
      );
      expiredSeats.addAll(events);
      if (!_roomsById.containsKey(roomId)) {
        closedRoomIds.add(roomId);
        continue;
      }

      final anyConnected = room.players.values.any((p) => p.connected);
      final idleElapsedMs = now - room.updatedAt;
      final isActiveMatch = room.status == LanRoomStatus.setup ||
          room.status == LanRoomStatus.playing;

      final shouldCloseNoPlayers = !anyConnected &&
          room.disconnectedAtByPlayer.isEmpty &&
          idleElapsedMs >= grace.inMilliseconds;
      final shouldCloseIdleNonActive = !isActiveMatch &&
          room.disconnectedAtByPlayer.isEmpty &&
          idleElapsedMs >= idleTimeout.inMilliseconds;

      if (room.status == LanRoomStatus.closed ||
          shouldCloseNoPlayers ||
          shouldCloseIdleNonActive) {
        if (closeRoom(roomId)) {
          closedRoomIds.add(roomId);
        }
      }
    }

    return RoomCleanupReport(
      expiredSeats: expiredSeats,
      closedRoomIds: closedRoomIds,
    );
  }

  /// Earliest authoritative NPAT round deadline among active rounds, or null
  /// when no NPAT round is awaiting a deadline.
  int? nextNpatDeadlineMs() {
    int? earliest;
    for (final room in _roomsById.values) {
      if (!_isNpatRoundAwaitingDeadline(room)) continue;
      final deadline = room.npatRoundDeadlineMs;
      if (earliest == null || deadline < earliest) {
        earliest = deadline;
      }
    }
    return earliest;
  }

  /// Finalizes any NPAT rounds whose authoritative answer deadline elapsed.
  ///
  /// Missing submissions (including disconnected or expired seats) are locked
  /// in as blank answers first, then the round is scored using the existing
  /// NPAT rules. A non-final round starts a fresh authoritative countdown.
  /// Rounds where everyone submitted before the deadline stay in host-driven
  /// dispute review, preserving the existing review rules.
  List<NpatDeadlineEvent> processNpatDeadlines({int? nowMs}) {
    final now = nowMs ?? _nowMs();
    final events = <NpatDeadlineEvent>[];

    for (final roomId in _roomsById.keys.toList()) {
      final room = _roomsById[roomId];
      if (room == null || !_isNpatRoundAwaitingDeadline(room)) continue;
      if (now < room.npatRoundDeadlineMs) continue;

      final event = _autoFinalizeNpatRound(room, now);
      if (event != null) {
        events.add(event);
      }
    }
    return events;
  }

  bool _isNpatRoundAwaitingDeadline(_HostedRoom room) {
    final state = room.npat;
    if (room.gameType != GameType.npat ||
        room.status != LanRoomStatus.playing ||
        state == null ||
        room.npatRoundDeadlineMs <= 0) {
      return false;
    }
    // Only the answering phase is timed. Dispute review keeps its existing
    // host-driven flow once every player has submitted in time.
    return state.phase == NpatPhase.answering;
  }

  NpatDeadlineEvent? _autoFinalizeNpatRound(_HostedRoom room, int now) {
    var state = room.npat;
    if (state == null) return null;

    if (state.phase == NpatPhase.disputeReview) {
      // Everyone submitted before the deadline; lock and score normally.
    } else if (state.phase == NpatPhase.answering) {
      // Lock in blanks for anyone who did not submit (disconnected, expired
      // seat, or simply ran out of time). Using the existing engine means the
      // standard scoring rules are applied unchanged.
      for (final pid in room.playerOrder) {
        if (state!.submittedPlayers.contains(pid)) continue;
        state = NpatEngine.submitAnswers(
          state,
          playerId: pid,
          answers: const {},
          allPlayerIds: room.playerOrder,
        );
      }
      room.npat = state;
    } else {
      return null;
    }

    if (room.npat!.phase != NpatPhase.disputeReview) return null;

    final next = NpatEngine.finalizeRound(room.npat!, rng: _rng);
    room.npat = next;
    room.scores = Map<String, int>.from(next.totalScores);
    room.updatedAt = now;

    if (next.isGameOver) {
      room.status = LanRoomStatus.finished;
      room.isDraw = next.winnerIds.length > 1;
      room.winnerId = !room.isDraw && next.winnerIds.isNotEmpty
          ? next.winnerIds.first
          : null;
      room.npatRoundStartedAtMs = 0;
      room.npatRoundDeadlineMs = 0;
      return NpatDeadlineEvent(roomId: room.roomId, finished: true);
    }

    _startNpatRoundClock(room, now, next);
    return NpatDeadlineEvent(roomId: room.roomId, finished: false);
  }

  void _startNpatRoundClock(
    _HostedRoom room,
    int nowMs,
    NpatState state,
  ) {
    room.npatRoundStartedAtMs = nowMs;
    room.npatRoundDeadlineMs =
        nowMs + (state.config.roundSeconds * 1000);
  }

  List<ExpiredSeatEvent> _expireDisconnectedSeatsInRoom(
    _HostedRoom room, {
    required int nowMs,
    required Duration gracePeriod,
  }) {
    if (room.disconnectedAtByPlayer.isEmpty) return const [];
    final graceMs = gracePeriod.inMilliseconds;
    final expiredIds = room.disconnectedAtByPlayer.entries
        .where((e) => (nowMs - e.value) >= graceMs)
        .map((e) => e.key)
        .toList();
    if (expiredIds.isEmpty) return const [];

    final events = <ExpiredSeatEvent>[];
    for (final pid in expiredIds) {
      room.disconnectedAtByPlayer.remove(pid);
      if (!_roomsById.containsKey(room.roomId)) break;

      if (pid == room.hostPlayerId) {
        closeRoom(room.roomId);
        events.add(
          ExpiredSeatEvent(
            roomId: room.roomId,
            playerId: pid,
            roomClosed: true,
            forfeitedMatch: false,
          ),
        );
        break;
      }

      if (room.status == LanRoomStatus.waiting) {
        _removeWaitingPlayer(room, pid);
        room.updatedAt = nowMs;
        events.add(
          ExpiredSeatEvent(
            roomId: room.roomId,
            playerId: pid,
            roomClosed: false,
            forfeitedMatch: false,
          ),
        );
        continue;
      }

      if (room.status == LanRoomStatus.setup ||
          room.status == LanRoomStatus.playing) {
        room.expiredPlayerIds.add(pid);
        room.updatedAt = nowMs;
        final anyConnected = room.players.values.any((p) => p.connected);
        if (!anyConnected) {
          closeRoom(room.roomId);
          events.add(
            ExpiredSeatEvent(
              roomId: room.roomId,
              playerId: pid,
              roomClosed: true,
              forfeitedMatch: false,
            ),
          );
          break;
        }
        final forfeited = _forfeitIfSinglePlayerRemains(room);
        events.add(
          ExpiredSeatEvent(
            roomId: room.roomId,
            playerId: pid,
            roomClosed: false,
            forfeitedMatch: forfeited,
          ),
        );
        continue;
      }

      // Finished room: mark seat expired; keep scoreboard until idle cleanup or close.
      room.expiredPlayerIds.add(pid);
      final anyConnected = room.players.values.any((p) => p.connected);
      if (!anyConnected) {
        closeRoom(room.roomId);
        events.add(
          ExpiredSeatEvent(
            roomId: room.roomId,
            playerId: pid,
            roomClosed: true,
            forfeitedMatch: false,
          ),
        );
        break;
      }
      events.add(
        ExpiredSeatEvent(
          roomId: room.roomId,
          playerId: pid,
          roomClosed: false,
          forfeitedMatch: false,
        ),
      );
    }
    return events;
  }

  void _removeWaitingPlayer(_HostedRoom room, String playerId) {
    room.players.remove(playerId);
    room.playerOrder.remove(playerId);
    room.seatTokens.remove(playerId);
    for (var i = 0; i < room.playerOrder.length; i++) {
      final pid = room.playerOrder[i];
      final p = room.players[pid]!;
      room.players[pid] = p.copyWith(seatIndex: i, ready: false);
    }
  }

  bool _forfeitIfSinglePlayerRemains(_HostedRoom room) {
    final remaining = room.playerOrder
        .where((id) => room.players[id]?.connected == true)
        .toList();
    if (remaining.length == 1) {
      final winner = remaining.first;
      room.status = LanRoomStatus.finished;
      room.winnerId = winner;
      room.isDraw = false;
      room.scores = {
        for (final id in room.playerOrder) id: id == winner ? 1 : 0,
      };
      room.npatRoundStartedAtMs = 0;
      room.npatRoundDeadlineMs = 0;
      return true;
    }
    return false;
  }

  /// Returns a sanitized room snapshot tailored for [recipientPlayerId].
  /// Opponent ship positions and unrevealed Hangman words are never exposed.
  LanRoomSnapshot? snapshotForPlayer(String roomId, String recipientPlayerId) {
    final room = _roomsById[roomId];
    if (room == null) return null;
    final recipient = room.players[recipientPlayerId];
    if (recipient == null) return null;

    List<PlacedShip>? myFleet;
    if (room.gameType == GameType.battleship && room.battleship != null) {
      final fleet = room.battleship!.fleets[recipient.seatIndex];
      if (fleet.isNotEmpty) {
        myFleet = List<PlacedShip>.unmodifiable(fleet);
      }
    }

    return LanRoomSnapshot(
      roomId: room.roomId,
      roomCode: room.roomCode,
      gameType: room.gameType,
      hostPlayerId: room.hostPlayerId,
      status: room.status,
      maxPlayers: room.maxPlayers,
      playerOrder: List<String>.unmodifiable(room.playerOrder),
      players: Map<String, LanPlayer>.unmodifiable(room.players),
      config: Map<String, dynamic>.unmodifiable(room.config),
      gameState: _buildPublicGameState(room, recipientPlayerId),
      matchId: room.matchId,
      matchNumber: room.matchNumber,
      winnerId: room.winnerId,
      isDraw: room.isDraw,
      scores: Map<String, int>.unmodifiable(room.scores),
      myFleet: myFleet,
    );
  }

  List<String> roomMemberIds(String roomId) {
    final room = _roomsById[roomId];
    if (room == null) return const [];
    return List<String>.unmodifiable(room.playerOrder);
  }

  void _initializeMatchState(_HostedRoom room) {
    room.matchId = _uuid.v4();
    room.winnerId = null;
    room.isDraw = false;
    room.scores = {for (final id in room.playerOrder) id: 0};
    room.disconnectedAtByPlayer.clear();
    room.expiredPlayerIds.clear();
    room.ticTacToe = null;
    room.sos = null;
    room.dotsAndBoxes = null;
    room.hangman = null;
    room.npat = null;
    room.battleship = null;
    room.battleshipReadyPlayers.clear();
    room.npatRoundStartedAtMs = 0;
    room.npatRoundDeadlineMs = 0;

    switch (room.gameType) {
      case GameType.ticTacToe:
        room.ticTacToe = TicTacToeState.initial();
        room.status = LanRoomStatus.playing;
        break;
      case GameType.sos:
        final gridSize = (room.config['gridSize'] as num?)?.toInt() ?? 4;
        final extraTurn = (room.config['extraTurnOnScore'] as bool?) ?? true;
        room.sos = SosState.initial(
          gridSize: gridSize.clamp(3, 6),
          extraTurnOnScore: extraTurn,
        );
        room.status = LanRoomStatus.playing;
        break;
      case GameType.dotsAndBoxes:
        final gridBoxes = (room.config['gridBoxes'] as num?)?.toInt() ?? 4;
        room.dotsAndBoxes =
            DotsAndBoxesState.initial(gridBoxes: gridBoxes.clamp(2, 5));
        room.status = LanRoomStatus.playing;
        break;
      case GameType.hangman:
        room.hangman = null;
        room.status = LanRoomStatus.setup;
        break;
      case GameType.npat:
        final totalRounds = (room.config['totalRounds'] as num?)?.toInt() ?? 3;
        final roundSeconds =
            (room.config['roundSeconds'] as num?)?.toInt() ?? 60;
        room.npat = NpatState.initial(
          playerIds: room.playerOrder,
          config: NpatConfig(
            totalRounds: totalRounds.clamp(1, 10),
            roundSeconds: roundSeconds.clamp(15, 180),
          ),
          rng: _rng,
        );
        _startNpatRoundClock(room, _nowMs(), room.npat!);
        room.status = LanRoomStatus.playing;
        break;
      case GameType.battleship:
        final boardSize = (room.config['boardSize'] as num?)?.toInt() ?? 8;
        room.battleshipReadyPlayers.clear();
        room.battleship = BattleshipLocalState.initial(
          boardSize: boardSize >= 10 ? 10 : 8,
        );
        room.status = LanRoomStatus.setup;
        break;
    }
  }

  Map<String, dynamic> _buildPublicGameState(
    _HostedRoom room,
    String recipientPlayerId,
  ) {
    if (room.status == LanRoomStatus.waiting) {
      return const {'pending': true};
    }

    switch (room.gameType) {
      case GameType.ticTacToe:
        return room.ticTacToe?.toJson() ?? const {'pending': true};
      case GameType.sos:
        return room.sos?.toJson() ?? const {'pending': true};
      case GameType.dotsAndBoxes:
        return room.dotsAndBoxes?.toJson() ?? const {'pending': true};
      case GameType.hangman:
        final challengerUid = room.playerOrder.first;
        final guesserUid =
            room.playerOrder.length > 1 ? room.playerOrder[1] : room.playerOrder[0];
        if (room.hangman == null) {
          return {
            'challengerUid': challengerUid,
            'guesserUid': guesserUid,
            'category': 'Friend Challenge',
            'maskedLetters': const <String?>[],
            'wordLength': 0,
            'guessedLetters': const <String>[],
            'wrongGuesses': 0,
            'maxWrongGuesses': 6,
            'hint': null,
            'revealedAnswer': null,
            'isWon': false,
            'isLost': false,
          };
        }
        return {
          ...room.hangman!.toPublicJson(),
          'challengerUid': challengerUid,
          'guesserUid': guesserUid,
        };
      case GameType.npat:
        final state = room.npat;
        if (state == null) return const {'pending': true};
        final now = _nowMs();
        final deadline = room.npatRoundDeadlineMs;
        final remaining = deadline <= 0
            ? 0
            : ((deadline - now) / 1000).ceil().clamp(0, state.config.roundSeconds);
        final json = state.toJson();
        if (state.phase == NpatPhase.answering) {
          // Never reveal another player's in-progress answers. Once the round
          // reaches dispute review the answers are intentionally public.
          final own = state.currentAnswers[recipientPlayerId];
          json['currentAnswers'] = own == null
              ? const <String, dynamic>{}
              : {recipientPlayerId: own};
        }
        json['roundStartedAtMs'] = room.npatRoundStartedAtMs;
        json['roundDeadlineMs'] = deadline;
        json['serverNowMs'] = now;
        json['remainingSeconds'] = remaining;
        return json;
      case GameType.battleship:
        final bs = room.battleship;
        if (bs == null) return const {'pending': true};
        final shotsByUid = <String, List<Map<String, dynamic>>>{};
        for (var i = 0; i < room.playerOrder.length && i < 2; i++) {
          shotsByUid[room.playerOrder[i]] =
              bs.shotsByPlayer[i].map((s) => s.toJson()).toList();
        }
        // Explicitly omit `fleets` so enemy ship locations are never sent.
        return {
          'boardSize': bs.boardSize,
          'phase': bs.phase.name,
          'currentPlayerIndex': bs.currentPlayerIndex,
          'readyPlayers': room.battleshipReadyPlayers.toList(),
          'shotsByPlayer': shotsByUid,
          'winnerIndex': bs.winnerIndex,
          'lastAnnouncement': bs.lastAnnouncement,
        };
    }
  }

  MoveOutcome _applyTicTacToeMove(
    _HostedRoom room,
    LanPlayer player,
    Map<String, dynamic> move,
  ) {
    if (room.status != LanRoomStatus.playing || room.ticTacToe == null) {
      throw const LanRoomException('invalid_phase', 'Tic-Tac-Toe is not playing.');
    }
    final state = room.ticTacToe!;
    if (player.seatIndex != state.currentPlayerIndex) {
      throw const LanRoomException('not_your_turn', 'It is not your turn.');
    }
    final rawIdx = move['cellIndex'];
    if (rawIdx is! int) {
      throw const LanRoomException('invalid_move', 'cellIndex must be an integer.');
    }
    if (!TicTacToeEngine.isValidMove(state, rawIdx)) {
      throw const LanRoomException('invalid_move', 'Cell is invalid or occupied.');
    }

    final next = TicTacToeEngine.applyMove(state, rawIdx);
    room.ticTacToe = next;
    if (next.isGameOver) {
      room.status = LanRoomStatus.finished;
      room.isDraw = next.isDraw;
      room.winnerId =
          next.winnerIndex != null ? room.playerOrder[next.winnerIndex!] : null;
      room.scores = {
        for (var i = 0; i < room.playerOrder.length; i++)
          room.playerOrder[i]: next.winnerIndex == i ? 1 : 0,
      };
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: true);
    }
    return MoveOutcome(
        roomId: room.roomId, becamePlaying: false, finished: false);
  }

  MoveOutcome _applySosMove(
    _HostedRoom room,
    LanPlayer player,
    Map<String, dynamic> move,
  ) {
    if (room.status != LanRoomStatus.playing || room.sos == null) {
      throw const LanRoomException('invalid_phase', 'SOS is not playing.');
    }
    final state = room.sos!;
    if (player.seatIndex != state.currentPlayerIndex) {
      throw const LanRoomException('not_your_turn', 'It is not your turn.');
    }
    final rawIdx = move['index'];
    final rawLetter = move['letter'];
    if (rawIdx is! int || rawLetter is! String) {
      throw const LanRoomException(
        'invalid_move',
        'SOS move requires integer index and letter ("S" or "O").',
      );
    }
    final sosMove = SosMove(index: rawIdx, letter: rawLetter.toUpperCase());
    if (!SosEngine.isValidMove(state, sosMove)) {
      throw const LanRoomException('invalid_move', 'Invalid SOS move.');
    }

    final next = SosEngine.applyMove(state, sosMove);
    room.sos = next;
    room.scores = {
      for (var i = 0; i < room.playerOrder.length && i < 2; i++)
        room.playerOrder[i]: next.scores[i],
    };
    if (next.isGameOver) {
      room.status = LanRoomStatus.finished;
      room.isDraw = next.isDraw;
      room.winnerId =
          next.winnerIndex != null ? room.playerOrder[next.winnerIndex!] : null;
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: true);
    }
    return MoveOutcome(
        roomId: room.roomId, becamePlaying: false, finished: false);
  }

  MoveOutcome _applyDotsMove(
    _HostedRoom room,
    LanPlayer player,
    Map<String, dynamic> move,
  ) {
    if (room.status != LanRoomStatus.playing || room.dotsAndBoxes == null) {
      throw const LanRoomException(
          'invalid_phase', 'Dots & Boxes is not playing.');
    }
    final state = room.dotsAndBoxes!;
    if (player.seatIndex != state.currentPlayerIndex) {
      throw const LanRoomException('not_your_turn', 'It is not your turn.');
    }
    final isHorizontal = move['isHorizontal'];
    final row = move['row'];
    final col = move['col'];
    if (isHorizontal is! bool || row is! int || col is! int) {
      throw const LanRoomException(
        'invalid_move',
        'Dots & Boxes move requires boolean isHorizontal and integer row/col.',
      );
    }
    final dabMove = DotsMove(isHorizontal: isHorizontal, row: row, col: col);
    if (!DotsAndBoxesEngine.isValidMove(state, dabMove)) {
      throw const LanRoomException('invalid_move', 'Invalid edge.');
    }

    final next = DotsAndBoxesEngine.applyMove(state, dabMove);
    room.dotsAndBoxes = next;
    room.scores = {
      for (var i = 0; i < room.playerOrder.length && i < 2; i++)
        room.playerOrder[i]: next.scores[i],
    };
    if (next.isGameOver) {
      room.status = LanRoomStatus.finished;
      room.isDraw = next.isDraw;
      room.winnerId =
          next.winnerIndex != null ? room.playerOrder[next.winnerIndex!] : null;
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: true);
    }
    return MoveOutcome(
        roomId: room.roomId, becamePlaying: false, finished: false);
  }

  MoveOutcome _applyHangmanMove(
    _HostedRoom room,
    LanPlayer player,
    Map<String, dynamic> move,
  ) {
    final challengerId = room.playerOrder[0];
    final guesserId =
        room.playerOrder.length > 1 ? room.playerOrder[1] : room.playerOrder[0];

    if (room.status == LanRoomStatus.setup) {
      if (player.playerId != challengerId) {
        throw const LanRoomException(
          'not_authorized',
          'Only the challenger can set the secret word.',
        );
      }
      final rawWord = move['word'];
      if (rawWord is! String) {
        throw const LanRoomException('invalid_move', 'Secret word is required.');
      }
      final hint = move['hint'] is String ? move['hint'] as String : null;
      try {
        room.hangman = HangmanState.createLocal(
          category: 'Friend Challenge',
          secretWord: rawWord,
          hint: hint,
        );
      } on ArgumentError catch (e) {
        throw LanRoomException('invalid_move', e.message.toString());
      }
      room.status = LanRoomStatus.playing;
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: true, finished: false);
    }

    if (room.status != LanRoomStatus.playing || room.hangman == null) {
      throw const LanRoomException('invalid_phase', 'Hangman is not playing.');
    }
    if (player.playerId != guesserId) {
      throw const LanRoomException(
        'not_your_turn',
        'Only the guesser can submit letter guesses.',
      );
    }
    final letter = move['letter'];
    if (letter is! String || !HangmanEngine.isValidGuess(room.hangman!, letter)) {
      throw const LanRoomException(
          'invalid_move', 'Invalid or already-guessed letter.');
    }

    final next = HangmanEngine.applyGuess(room.hangman!, letter);
    room.hangman = next;
    if (next.isGameOver) {
      room.status = LanRoomStatus.finished;
      room.isDraw = false;
      room.winnerId = next.isWon ? guesserId : challengerId;
      room.scores = {
        guesserId: next.isWon ? 1 : 0,
        if (challengerId != guesserId) challengerId: next.isLost ? 1 : 0,
      };
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: true);
    }
    return MoveOutcome(
        roomId: room.roomId, becamePlaying: false, finished: false);
  }

  MoveOutcome _applyNpatMove(
    _HostedRoom room,
    LanPlayer player,
    Map<String, dynamic> move,
  ) {
    if (room.status != LanRoomStatus.playing || room.npat == null) {
      throw const LanRoomException('invalid_phase', 'NPAT is not playing.');
    }
    final state = room.npat!;
    final action = move['action'];
    final now = _nowMs();
    final timedOut =
        room.npatRoundDeadlineMs > 0 && now >= room.npatRoundDeadlineMs;

    if (action == 'toggle_dispute') {
      if (state.phase != NpatPhase.disputeReview) {
        throw const LanRoomException(
            'invalid_phase', 'Disputes are only allowed during review.');
      }
      final targetPid = move['targetPlayerId'];
      final catKey = move['categoryKey'];
      if (targetPid is! String ||
          !room.players.containsKey(targetPid) ||
          catKey is! String ||
          !NpatCategory.values.any((c) => c.key == catKey)) {
        throw const LanRoomException(
            'invalid_move', 'Invalid dispute target or category.');
      }
      room.npat = NpatEngine.toggleDispute(
        state,
        targetPlayerId: targetPid,
        categoryKey: catKey,
      );
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: false);
    }

    if (action == 'finalize_round') {
      if (player.playerId != room.hostPlayerId) {
        throw const LanRoomException(
          'not_authorized',
          'Only the host can finalize NPAT round scores.',
        );
      }
      if (state.phase != NpatPhase.disputeReview) {
        throw const LanRoomException(
            'invalid_phase', 'Cannot finalize round outside dispute review.');
      }
      final next = NpatEngine.finalizeRound(state, rng: _rng);
      room.npat = next;
      room.scores = Map<String, int>.from(next.totalScores);
      if (next.isGameOver) {
        room.status = LanRoomStatus.finished;
        room.isDraw = next.winnerIds.length > 1;
        room.winnerId =
            !room.isDraw && next.winnerIds.isNotEmpty ? next.winnerIds.first : null;
        room.npatRoundStartedAtMs = 0;
        room.npatRoundDeadlineMs = 0;
        return MoveOutcome(
            roomId: room.roomId, becamePlaying: false, finished: true);
      }
      _startNpatRoundClock(room, _nowMs(), next);
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: false);
    }

    if (timedOut) {
      throw const LanRoomException(
        'round_expired',
        'The round deadline has passed. Answers are no longer accepted.',
      );
    }
    if (state.phase != NpatPhase.answering) {
      throw const LanRoomException(
          'invalid_phase', 'Not accepting answers right now.');
    }
    if (state.submittedPlayers.contains(player.playerId)) {
      // Duplicate or retried submissions are ignored so they cannot overwrite
      // locked-in answers or change scoring.
      throw const LanRoomException(
        'already_submitted',
        'Answers were already submitted for this round.',
      );
    }
    final rawAnswers = move['answers'];
    if (rawAnswers is! Map) {
      throw const LanRoomException(
          'invalid_move', 'NPAT move requires an answers object.');
    }
    final cleaned = <String, String>{
      for (final c in NpatCategory.values)
        c.key: (rawAnswers[c.key]?.toString() ?? '').trim(),
    };
    room.npat = NpatEngine.submitAnswers(
      state,
      playerId: player.playerId,
      answers: cleaned,
      allPlayerIds: room.playerOrder,
    );
    return MoveOutcome(
        roomId: room.roomId, becamePlaying: false, finished: false);
  }

  MoveOutcome _applyBattleshipMove(
    _HostedRoom room,
    LanPlayer player,
    Map<String, dynamic> move,
  ) {
    final bs = room.battleship;
    if (bs == null) {
      throw const LanRoomException('invalid_phase', 'Battleship not initialized.');
    }

    if (room.status == LanRoomStatus.setup) {
      final rawShips = move['ships'];
      if (rawShips is! List) {
        throw const LanRoomException(
            'invalid_move', 'Fleet setup requires a ships array.');
      }
      final List<PlacedShip> fleet;
      try {
        fleet = rawShips.map((item) {
          if (item is! Map) throw const FormatException('Invalid ship');
          final m = Map<String, dynamic>.from(item);
          return PlacedShip.fromJson(m);
        }).toList();
      } catch (_) {
        throw const LanRoomException('invalid_move', 'Malformed ship placement.');
      }

      if (!BattleshipEngine.validateFleet(fleet, bs.boardSize, bs.fleetSpecs)) {
        throw const LanRoomException(
            'invalid_move', 'Invalid Battleship fleet placement.');
      }

      final next = BattleshipEngine.setPlayerFleet(
        bs,
        playerIndex: player.seatIndex,
        fleet: fleet,
      );
      room.battleship = next;
      room.battleshipReadyPlayers.add(player.playerId);

      if (next.phase == BattleshipPhase.battle) {
        room.status = LanRoomStatus.playing;
        return MoveOutcome(
            roomId: room.roomId, becamePlaying: true, finished: false);
      }
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: false);
    }

    if (room.status != LanRoomStatus.playing ||
        bs.phase != BattleshipPhase.battle) {
      throw const LanRoomException(
          'invalid_phase', 'Battleship is not in battle phase.');
    }
    if (player.seatIndex != bs.currentPlayerIndex) {
      throw const LanRoomException('not_your_turn', 'It is not your turn.');
    }
    final cell = move['cell'];
    if (cell is! int) {
      throw const LanRoomException('invalid_move', 'Shot cell must be an int.');
    }

    final BattleshipLocalState next;
    try {
      next = BattleshipEngine.fireShot(bs, cell);
    } catch (e) {
      throw LanRoomException('invalid_move', e.toString());
    }
    room.battleship = next;
    if (next.isGameOver) {
      room.status = LanRoomStatus.finished;
      room.isDraw = false;
      room.winnerId =
          next.winnerIndex != null ? room.playerOrder[next.winnerIndex!] : null;
      room.scores = {
        for (var i = 0; i < room.playerOrder.length && i < 2; i++)
          room.playerOrder[i]: next.winnerIndex == i ? 1 : 0,
      };
      return MoveOutcome(
          roomId: room.roomId, becamePlaying: false, finished: true);
    }
    return MoveOutcome(
        roomId: room.roomId, becamePlaying: false, finished: false);
  }

  _HostedRoom _requireRoom(String roomId) {
    final room = _roomsById[roomId];
    if (room == null) {
      throw const LanRoomException('room_not_found', 'Room not found.');
    }
    return room;
  }

  LanPlayer _requireMember(_HostedRoom room, String playerId) {
    final p = room.players[playerId];
    if (p == null) {
      throw const LanRoomException(
        'not_a_member',
        'Player is not a member of this room.',
      );
    }
    return p;
  }

  void _validateCapacity(GameType gameType, int maxPlayers) {
    if (maxPlayers < 2) {
      throw const LanRoomException(
        'invalid_capacity',
        'Room capacity must be at least 2 players.',
      );
    }
    if (gameType == GameType.npat) {
      if (maxPlayers > 6) {
        throw const LanRoomException(
          'invalid_capacity',
          'NPAT rooms support at most 6 players.',
        );
      }
    } else if (maxPlayers != 2) {
      throw LanRoomException(
        'invalid_capacity',
        '${gameType.title} only supports 2 players.',
      );
    }
  }

  String _resolveSeatToken(String? token) {
    final clean = token?.trim();
    if (clean != null && clean.isNotEmpty) {
      return clean;
    }
    // Callers that do not supply an explicit credential still get an
    // unguessable token, so the seat is never unauthenticated.
    return _uuid.v4();
  }

  String _validatePlayerId(String playerId) {
    final clean = playerId.trim();
    if (clean.isEmpty || clean.length > 64) {
      throw const LanRoomException('invalid_player', 'Invalid playerId.');
    }
    return clean;
  }

  String _validateUsername(String username) {
    final clean = username.trim();
    if (clean.length < 2 || clean.length > 24) {
      throw const LanRoomException(
        'invalid_player',
        'Username must be 2–24 characters.',
      );
    }
    return clean;
  }

  String _normalizeCode(String code) => code.trim().toUpperCase();

  String _generateUniqueCode() {
    for (var attempt = 0; attempt < 50; attempt++) {
      final code = List.generate(
        6,
        (_) => _codeAlphabet[_rng.nextInt(_codeAlphabet.length)],
      ).join();
      if (!_roomIdByCode.containsKey(code)) {
        return code;
      }
    }
    throw const LanRoomException(
      'code_generation_failed',
      'Unable to allocate a unique room code.',
    );
  }
}
