import 'dart:async';
import 'dart:math';

import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';
import 'package:uuid/uuid.dart';

class LocalProfileRepository {
  LocalProfileRepository(
    this._store, {
    bool? enableCloudSyncQueue,
  }) : _enableCloudSyncQueue = enableCloudSyncQueue ?? AppConfig.enableFirebase;

  final LocalProfileStore _store;
  final bool _enableCloudSyncQueue;
  static const _activeProfilePrefKey = 'active_profile_uid';
  static const _uuid = Uuid();

  static const Set<String> eligibleCloudMatchModes = {
    'solo_ai',
    'pass_and_play',
    'lan_host',
    'lan_client',
  };

  final _profileController = StreamController<PlayerProfile?>.broadcast();
  final _allProfilesController =
      StreamController<List<PlayerProfile>>.broadcast();
  final _matchesController =
      StreamController<List<MatchSummary>>.broadcast();
  final _achievementsController = StreamController<Set<String>>.broadcast();
  final _syncMutationController = StreamController<String>.broadcast();

  Stream<String> get onLocalMutation => _syncMutationController.stream;

  bool _initialized = false;
  Future<PlayerProfile>? _inFlightEnsure;
  final Set<String> _inFlightRoomMatches = {};

  Future<PlayerProfile> ensureActiveProfile() {
    final existing = _inFlightEnsure;
    if (existing != null) return existing;
    final future = _ensureActiveProfileImpl();
    _inFlightEnsure = future;
    future.whenComplete(() {
      if (identical(_inFlightEnsure, future)) {
        _inFlightEnsure = null;
      }
    });
    return future;
  }

  Future<PlayerProfile> _ensureActiveProfileImpl() async {
    final profiles = await _store.listProfiles();
    final savedUid = await _store.getPref(_activeProfilePrefKey);

    PlayerProfile? active;
    if (savedUid != null) {
      for (final p in profiles) {
        if (p.uid == savedUid) {
          active = p;
          break;
        }
      }
    }

    if (active == null && profiles.isNotEmpty) {
      active = profiles.first;
      await _store.setPref(_activeProfilePrefKey, active.uid);
    }

    if (active == null) {
      active = await _createInternal(
        username: 'Scholar',
        avatarId: 'pen',
        makeActive: true,
        isAutoDefault: true,
      );
    } else if (!_initialized) {
      _initialized = true;
      await _emitAll(active.uid);
    }

    return active;
  }

  Future<List<PlayerProfile>> listProfiles() => _store.listProfiles();

  Future<List<MatchSummary>> getMatchesForProfile(
    String uid, {
    int limit = 50,
  }) =>
      _store.getMatchesForProfile(uid, limit: limit);

  Future<PlayerProfile?> getActiveProfile() async {
    final uid = await _store.getPref(_activeProfilePrefKey);
    if (uid == null) return null;
    return _store.getProfile(uid);
  }

  Stream<PlayerProfile?> watchActiveProfile() async* {
    final current = await ensureActiveProfile();
    yield current;
    yield* _profileController.stream;
  }

  Stream<List<PlayerProfile>> watchAllProfiles() async* {
    await ensureActiveProfile();
    yield await _store.listProfiles();
    yield* _allProfilesController.stream;
  }

  Stream<List<MatchSummary>> watchMatchesForActiveProfile() async* {
    final current = await ensureActiveProfile();
    yield await _store.getMatchesForProfile(current.uid);
    yield* _matchesController.stream;
  }

  Stream<Set<String>> watchUnlockedAchievements() async* {
    final current = await ensureActiveProfile();
    yield await _store.getUnlockedAchievements(current.uid);
    yield* _achievementsController.stream;
  }

  Future<PlayerProfile> createProfile({
    required String username,
    String avatarId = 'pen',
    bool makeActive = true,
  }) async {
    final validated = _validateUsername(username);
    return _createInternal(
      username: validated,
      avatarId: avatarId,
      makeActive: makeActive,
    );
  }

  Future<PlayerProfile> _createInternal({
    required String username,
    required String avatarId,
    required bool makeActive,
    bool isAutoDefault = false,
  }) async {
    final uid = _uuid.v4();
    final profile = PlayerProfile(
      uid: uid,
      username: username,
      friendCode: _generateLocalTag(uid),
      avatarId: avatarId,
      xp: 0,
      level: 1,
      isGuest: false,
      online: true,
      stats: const PlayerStats(),
    );
    await _store.upsertProfile(profile);
    if (!isAutoDefault) {
      await _enqueueProfileOp(profile);
    }
    if (makeActive) {
      await _store.setPref(_activeProfilePrefKey, uid);
    }
    final activeUid =
        makeActive ? uid : (await _store.getPref(_activeProfilePrefKey)) ?? uid;
    await _emitAll(activeUid);
    if (_enableCloudSyncQueue && !_syncMutationController.isClosed) {
      _syncMutationController.add(profile.uid);
    }
    return profile;
  }

  Future<void> switchProfile(String uid) async {
    final target = await _store.getProfile(uid);
    if (target == null) {
      throw const LocalStorageException('Profile not found.');
    }
    await _store.setPref(_activeProfilePrefKey, uid);
    await _emitAll(uid);
  }

  Future<PlayerProfile> updateProfile({
    required String uid,
    required String username,
    required String avatarId,
    String? avatarUrl,
  }) async {
    final existing = await _store.getProfile(uid);
    if (existing == null) {
      throw const LocalStorageException('Profile not found.');
    }
    final validated = _validateUsername(username);
    final updated = existing.copyWith(
      username: validated,
      avatarId: avatarId,
      avatarUrl: avatarUrl ?? existing.avatarUrl,
    );
    await _store.upsertProfile(updated);
    await _enqueueProfileOp(updated);
    final activeUid = await _store.getPref(_activeProfilePrefKey);
    await _emitAll(activeUid ?? uid);
    if (_enableCloudSyncQueue && !_syncMutationController.isClosed) {
      _syncMutationController.add(updated.uid);
    }
    return updated;
  }

  Future<void> deleteProfile(String uid) async {
    final existing = await _store.getProfile(uid);
    if (existing == null) {
      throw const LocalStorageException('Profile not found.');
    }
    await _store.deleteProfile(uid);
    final remaining = await _store.listProfiles();
    final activeUid = await _store.getPref(_activeProfilePrefKey);

    if (remaining.isEmpty) {
      await _store.setPref(_activeProfilePrefKey, null);
      await _createInternal(
        username: 'Scholar',
        avatarId: 'pen',
        makeActive: true,
        isAutoDefault: true,
      );
      return;
    }

    if (activeUid == uid || activeUid == null) {
      final next = remaining.first;
      await _store.setPref(_activeProfilePrefKey, next.uid);
      await _emitAll(next.uid);
    } else {
      await _emitAll(activeUid);
    }
  }

  Future<PlayerProfile> recordMatch({
    required String profileId,
    required String gameType,
    required String mode,
    required String opponentName,
    required bool isWin,
    required bool isDraw,
    required int myScore,
    required int opponentScore,
    String? roomId,
  }) async {
    final cleanRoomId = (roomId ?? '').trim();
    final dedupKey = cleanRoomId.isNotEmpty ? '$profileId|$cleanRoomId' : null;
    if (dedupKey != null && !_inFlightRoomMatches.add(dedupKey)) {
      final existingProfile = await _store.getProfile(profileId);
      if (existingProfile != null) return existingProfile;
    }

    try {
      final profile = await _store.getProfile(profileId);
      if (profile == null) {
        throw const LocalStorageException(
            'Cannot record match: profile missing.');
      }

      if (cleanRoomId.isNotEmpty) {
        final existingMatches =
            await _store.getMatchesForProfile(profileId, limit: 500);
        if (existingMatches.any((m) => m.roomId == cleanRoomId)) {
          return profile;
        }
      }

      final cleanOpponent = opponentName.trim().isEmpty
          ? 'Opponent'
          : opponentName.trim();
      final isLoss = !isWin && !isDraw;
      final xpGain = isWin ? 50 : (isDraw ? 30 : 20);

      final prevStats = profile.stats;
      final wins = prevStats.wins + (isWin ? 1 : 0);
      final losses = prevStats.losses + (isLoss ? 1 : 0);
      final draws = prevStats.draws + (isDraw ? 1 : 0);
      final gamesPlayed = prevStats.gamesPlayed + 1;

      final prevGame = prevStats.perGame[gameType] ?? const GameStatBreakdown();
      final nextGame = GameStatBreakdown(
        wins: prevGame.wins + (isWin ? 1 : 0),
        losses: prevGame.losses + (isLoss ? 1 : 0),
        draws: prevGame.draws + (isDraw ? 1 : 0),
        gamesPlayed: prevGame.gamesPlayed + 1,
      );
      final nextPerGame = Map<String, GameStatBreakdown>.from(prevStats.perGame)
        ..[gameType] = nextGame;

      // Check & unlock local achievements
      final unlocked = Set<String>.from(
          await _store.getUnlockedAchievements(profileId));
      final newlyUnlocked = <String, DateTime>{};
      var bonusXp = 0;

      Future<void> tryUnlock(String id, int bonus) async {
        if (!unlocked.contains(id)) {
          final unlockedAt = DateTime.now();
          unlocked.add(id);
          newlyUnlocked[id] = unlockedAt;
          bonusXp += bonus;
          await _store.unlockAchievement(
            profileId,
            id,
            unlockedAt: unlockedAt,
          );
        }
      }

      await tryUnlock('first_ink', 50);
      if (wins >= 5) await tryUnlock('five_wins', 120);
      if (isWin && (gameType == 'hangman' || gameType == 'npat')) {
        await tryUnlock('wordsmith', 80);
      }
      if (isWin && gameType == 'battleship') {
        await tryUnlock('admiral', 100);
      }
      if (isWin && (gameType == 'dots_and_boxes' || gameType == 'sos')) {
        await tryUnlock('box_master', 80);
      }
      if (mode.startsWith('lan')) {
        await tryUnlock('club_member', 60);
      }

      final nextXp = profile.xp + xpGain + bonusXp;
      final nextLevel = (nextXp ~/ 200) + 1;

      final updated = profile.copyWith(
        xp: nextXp,
        level: nextLevel,
        stats: PlayerStats(
          wins: wins,
          losses: losses,
          draws: draws,
          gamesPlayed: gamesPlayed,
          perGame: nextPerGame,
        ),
      );
      await _store.upsertProfile(updated);

      final now = DateTime.now();
      final match = MatchSummary(
        matchId: _uuid.v4(),
        roomId: cleanRoomId,
        gameType: gameType,
        mode: mode,
        participants: [profileId, 'opponent'],
        status: 'completed',
        scores: {profileId: myScore, 'opponent': opponentScore},
        winnerUid: isDraw ? null : (isWin ? profileId : 'opponent'),
        isDraw: isDraw,
        playerNames: {profileId: profile.username, 'opponent': cleanOpponent},
        createdAt: now,
        completedAt: now,
      );
      await _store.insertMatch(profileId, match);
      if (match.status == 'completed' &&
          eligibleCloudMatchModes.contains(match.mode)) {
        await _enqueueMatchOp(profileId, match);
      }
      for (final entry in newlyUnlocked.entries) {
        await _enqueueAchievementOp(profileId, entry.key, entry.value);
      }

      final activeUid = await _store.getPref(_activeProfilePrefKey);
      await _emitAll(activeUid ?? profileId);
      if (_enableCloudSyncQueue && !_syncMutationController.isClosed) {
        _syncMutationController.add(profileId);
      }
      return updated;
    } finally {
      if (dedupKey != null) {
        _inFlightRoomMatches.remove(dedupKey);
      }
    }
  }

  Future<void> _emitAll(String activeUid) async {
    final active = await _store.getProfile(activeUid);
    final all = await _store.listProfiles();
    final matches = await _store.getMatchesForProfile(activeUid);
    final ach = await _store.getUnlockedAchievements(activeUid);

    if (!_profileController.isClosed) _profileController.add(active);
    if (!_allProfilesController.isClosed) _allProfilesController.add(all);
    if (!_matchesController.isClosed) _matchesController.add(matches);
    if (!_achievementsController.isClosed) _achievementsController.add(ach);
  }

  String _validateUsername(String username) {
    final trimmed = username.trim();
    if (trimmed.length < 2 || trimmed.length > 24) {
      throw ArgumentError('Username must be 2–24 characters.');
    }
    return trimmed;
  }

  String _generateLocalTag(String seed) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random(seed.hashCode ^ DateTime.now().microsecondsSinceEpoch);
    final code = List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'NB-$code';
  }

  Future<void> _enqueueProfileOp(PlayerProfile profile) async {
    if (!_enableCloudSyncQueue) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _store.enqueueSyncItem(
      SyncQueueItem(
        opId: 'profile:${profile.uid}',
        entityType: SyncEntityType.profile,
        entityId: profile.uid,
        profileId: profile.uid,
        payload: {
          ...profile.toMap(),
          'updatedAtMs': nowMs,
        },
        createdAtMs: nowMs,
        updatedAtMs: nowMs,
      ),
    );
  }

  Future<void> _enqueueMatchOp(String profileId, MatchSummary match) async {
    if (!_enableCloudSyncQueue) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _store.enqueueSyncItem(
      SyncQueueItem(
        opId: 'match:${match.matchId}',
        entityType: SyncEntityType.match,
        entityId: match.matchId,
        profileId: profileId,
        payload: match.toLocalMap(),
        createdAtMs: nowMs,
        updatedAtMs: nowMs,
      ),
    );
  }

  Future<void> _enqueueAchievementOp(
    String profileId,
    String achievementId,
    DateTime unlockedAt,
  ) async {
    if (!_enableCloudSyncQueue) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _store.enqueueSyncItem(
      SyncQueueItem(
        opId: 'achievement:$profileId:$achievementId',
        entityType: SyncEntityType.achievement,
        entityId: achievementId,
        profileId: profileId,
        payload: {
          'achievementId': achievementId,
          'unlockedAtMs': unlockedAt.millisecondsSinceEpoch,
        },
        createdAtMs: nowMs,
        updatedAtMs: nowMs,
      ),
    );
  }

  Future<List<SyncQueueItem>> getPendingSyncItems({
    String? profileId,
    int limit = 100,
  }) =>
      _store.getPendingSyncItems(profileId: profileId, limit: limit);

  Future<void> markSyncItemFailed(
    String opId, {
    required int retryCount,
    int? nextRetryAtMs,
    String? error,
  }) =>
      _store.markSyncItemFailed(
        opId,
        retryCount: retryCount,
        nextRetryAtMs: nextRetryAtMs,
        error: error,
      );

  Future<void> enqueueSyncItem(SyncQueueItem item) =>
      _store.enqueueSyncItem(item);

  Future<void> removeSyncItem(String opId) => _store.removeSyncItem(opId);

  Future<Map<String, DateTime>> getAchievementTimestamps(String uid) =>
      _store.getAchievementTimestamps(uid);

  Future<String?> getPref(String key) => _store.getPref(key);

  Future<void> setPref(String key, String? value) => _store.setPref(key, value);

  /// Merges reconciled cloud state back into local persistence without
  /// re-queueing outbound sync operations.
  Future<void> applyCloudMerge({
    required PlayerProfile mergedProfile,
    required List<MatchSummary> missingCloudMatches,
    required Map<String, DateTime> missingCloudAchievements,
  }) async {
    for (final match in missingCloudMatches) {
      await _store.insertMatch(mergedProfile.uid, match);
    }
    for (final entry in missingCloudAchievements.entries) {
      await _store.unlockAchievement(
        mergedProfile.uid,
        entry.key,
        unlockedAt: entry.value,
      );
    }
    await _store.upsertProfile(mergedProfile);
    final activeUid = await _store.getPref(_activeProfilePrefKey);
    await _emitAll(activeUid ?? mergedProfile.uid);
  }

  void dispose() {
    _profileController.close();
    _allProfilesController.close();
    _matchesController.close();
    _achievementsController.close();
    _syncMutationController.close();
  }
}
