import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/features/profile/data/cloud_sync_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/sync_conflict_resolver.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';

class CloudSyncService {
  CloudSyncService({
    required LocalProfileRepository localRepo,
    required CloudSyncRepository? cloudRepo,
    required bool firebaseEnabled,
    Future<bool> Function()? isOnline,
    DateTime Function()? clock,
  })  : _localRepo = localRepo,
        _cloudRepo = cloudRepo,
        _firebaseEnabled = firebaseEnabled,
        _isOnline = isOnline ?? (() async => true),
        _clock = clock ?? DateTime.now;

  final LocalProfileRepository _localRepo;
  final CloudSyncRepository? _cloudRepo;
  final bool _firebaseEnabled;
  final Future<bool> Function() _isOnline;
  final DateTime Function() _clock;

  Future<SyncResult>? _inFlightSync;
  bool _rerunRequested = false;
  bool _rerunIgnoreBackoff = false;

  static const int maxBackoffSeconds = 60;

  Future<SyncResult> syncNow({bool ignoreBackoff = true}) {
    final active = _inFlightSync;
    if (active != null) {
      _rerunRequested = true;
      if (ignoreBackoff) _rerunIgnoreBackoff = true;
      return active;
    }

    late final Future<SyncResult> run;
    run = () async {
      try {
        var result = await _performSync(ignoreBackoff: ignoreBackoff);
        while (_rerunRequested) {
          final forceBackoffOverride = _rerunIgnoreBackoff;
          _rerunRequested = false;
          _rerunIgnoreBackoff = false;
          result = await _performSync(ignoreBackoff: forceBackoffOverride);
        }
        return result;
      } finally {
        if (identical(_inFlightSync, run)) {
          _inFlightSync = null;
        }
      }
    }();
    _inFlightSync = run;
    return run;
  }

  Future<SyncResult> inspectPendingState() async {
    if (!_firebaseEnabled || _cloudRepo == null) {
      return const SyncResult(status: SyncStatus.disabled);
    }
    final pending = await _localRepo.getPendingSyncItems(limit: 200);
    final authUid = _cloudRepo.authenticatedUid;
    if (authUid == null) {
      return SyncResult(
        status: pending.isEmpty ? SyncStatus.idle : SyncStatus.pendingChanges,
        pendingCount: pending.length,
      );
    }
    if (!await _isOnline()) {
      return SyncResult(
        status: SyncStatus.offline,
        pendingCount: pending.length,
      );
    }
    return SyncResult(
      status: pending.isEmpty ? SyncStatus.idle : SyncStatus.pendingChanges,
      pendingCount: pending.length,
    );
  }

  bool _isStillSameUser(String expectedUid) =>
      _cloudRepo?.authenticatedUid == expectedUid;

  Future<SyncResult> _performSync({required bool ignoreBackoff}) async {
    if (!_firebaseEnabled || _cloudRepo == null) {
      return const SyncResult(status: SyncStatus.disabled);
    }

    final startUid = _cloudRepo.authenticatedUid;
    final pendingAtStart = await _localRepo.getPendingSyncItems(limit: 200);
    if (startUid == null) {
      return SyncResult(
        status: pendingAtStart.isEmpty
            ? SyncStatus.idle
            : SyncStatus.pendingChanges,
        pendingCount: pendingAtStart.length,
      );
    }

    if (!await _isOnline()) {
      return SyncResult(
        status: SyncStatus.offline,
        pendingCount: pendingAtStart.length,
        errorMessage: 'Offline: changes stay queued locally until online.',
      );
    }

    if (!_isStillSameUser(startUid)) {
      return SyncResult(
        status: SyncStatus.idle,
        pendingCount: pendingAtStart.length,
      );
    }

    final localProfile = await _localRepo.ensureActiveProfile();
    final localMatches = await _localRepo.getMatchesForProfile(
      localProfile.uid,
      limit: 500,
    );
    final localAchTimestamps =
        await _localRepo.getAchievementTimestamps(localProfile.uid);

    late final CloudUserBundle bundle;
    try {
      bundle = await _cloudRepo.fetchCloudBundle(
        localProfileId: localProfile.uid,
      );
    } catch (e) {
      debugPrint('Cloud sync fetch failed ($startUid): $e');
      return _handleFetchError(e, pendingAtStart.length);
    }

    if (!_isStillSameUser(startUid)) {
      return SyncResult(
        status: SyncStatus.idle,
        pendingCount: pendingAtStart.length,
      );
    }

    final knownCloudMatchIds = bundle.matches.map((m) => m.matchId).toSet();
    final knownCloudAchIds = bundle.achievements.keys.toSet();

    var uploadedMatches = 0;
    var uploadedAchievements = 0;
    var syncedProfiles = 0;
    var hadQueueFailures = false;
    String? lastErrorMessage;

    final nowMs = _clock().millisecondsSinceEpoch;
    final pendingProfileOps = <String, SyncQueueItem>{};

    // 1. Drain persistent queue first (respecting bounded exponential backoff).
    for (final item in pendingAtStart) {
      if (!_isStillSameUser(startUid)) {
        final remaining = await _localRepo.getPendingSyncItems(limit: 200);
        return SyncResult(
          status: SyncStatus.idle,
          pendingCount: remaining.length,
        );
      }

      if (!ignoreBackoff &&
          item.nextRetryAtMs != null &&
          nowMs < item.nextRetryAtMs!) {
        hadQueueFailures = true;
        continue;
      }

      try {
        switch (item.entityType) {
          case SyncEntityType.match:
            final match = MatchSummary.fromLocalMap(item.payload);
            final created = await _cloudRepo.uploadMatch(
              match,
              localProfileId: item.profileId,
              knownCloudMatchIds: knownCloudMatchIds,
            );
            if (created) uploadedMatches++;
            await _localRepo.removeSyncItem(item.opId);
            break;

          case SyncEntityType.achievement:
            final achId = (item.payload['achievementId'] as String?) ??
                item.entityId;
            final unlockedMs =
                (item.payload['unlockedAtMs'] as num?)?.toInt() ?? nowMs;
            final created = await _cloudRepo.uploadAchievement(
              achId,
              unlockedAt: DateTime.fromMillisecondsSinceEpoch(unlockedMs),
              knownCloudAchievementIds: knownCloudAchIds,
            );
            if (created) uploadedAchievements++;
            await _localRepo.removeSyncItem(item.opId);
            break;

          case SyncEntityType.profile:
            pendingProfileOps[item.profileId] = item;
            break;
        }
      } catch (e) {
        hadQueueFailures = true;
        lastErrorMessage = _friendlySyncError(e);
        final nextRetryCount = item.retryCount + 1;
        final backoffSec = min(
          maxBackoffSeconds,
          2 * (1 << min(nextRetryCount - 1, 5)),
        );
        await _localRepo.markSyncItemFailed(
          item.opId,
          retryCount: nextRetryCount,
          nextRetryAtMs: nowMs + backoffSec * 1000,
          error: lastErrorMessage,
        );
      }
    }

    if (!_isStillSameUser(startUid)) {
      final remaining = await _localRepo.getPendingSyncItems(limit: 200);
      return SyncResult(
        status: SyncStatus.idle,
        pendingCount: remaining.length,
      );
    }

    // 2. Also upload any pre-existing local matches / achievements that predate
    // the queue or came from pre-login offline play.
    for (final localMatch in localMatches) {
      if (!_isStillSameUser(startUid)) break;
      if (knownCloudMatchIds.contains(localMatch.matchId)) continue;
      if (localMatch.status != 'completed' ||
          !LocalProfileRepository.eligibleCloudMatchModes
              .contains(localMatch.mode)) {
        continue;
      }
      try {
        final created = await _cloudRepo.uploadMatch(
          localMatch,
          localProfileId: localProfile.uid,
          knownCloudMatchIds: knownCloudMatchIds,
        );
        if (created) uploadedMatches++;
      } catch (e) {
        hadQueueFailures = true;
        lastErrorMessage = _friendlySyncError(e);
        await _localRepo.enqueueSyncItem(
          SyncQueueItem(
            opId: 'match:${localMatch.matchId}',
            entityType: SyncEntityType.match,
            entityId: localMatch.matchId,
            profileId: localProfile.uid,
            payload: localMatch.toLocalMap(),
            retryCount: 1,
            nextRetryAtMs: nowMs + 2000,
            lastError: lastErrorMessage,
            createdAtMs: nowMs,
            updatedAtMs: nowMs,
          ),
        );
      }
    }

    for (final entry in localAchTimestamps.entries) {
      if (!_isStillSameUser(startUid)) break;
      if (knownCloudAchIds.contains(entry.key)) continue;
      try {
        final created = await _cloudRepo.uploadAchievement(
          entry.key,
          unlockedAt: entry.value,
          knownCloudAchievementIds: knownCloudAchIds,
        );
        if (created) uploadedAchievements++;
      } catch (e) {
        hadQueueFailures = true;
        lastErrorMessage = _friendlySyncError(e);
        await _localRepo.enqueueSyncItem(
          SyncQueueItem(
            opId: 'achievement:${localProfile.uid}:${entry.key}',
            entityType: SyncEntityType.achievement,
            entityId: entry.key,
            profileId: localProfile.uid,
            payload: {
              'achievementId': entry.key,
              'unlockedAtMs': entry.value.millisecondsSinceEpoch,
            },
            retryCount: 1,
            nextRetryAtMs: nowMs + 2000,
            lastError: lastErrorMessage,
            createdAtMs: nowMs,
            updatedAtMs: nowMs,
          ),
        );
      }
    }

    // 3. Merge cloud + local records deterministically via SyncConflictResolver.
    // Deduplicate exclusively by unique matchId so distinct matches sharing
    // a roomId are never collapsed.
    final localMatchIds = localMatches.map((m) => m.matchId).toSet();
    final missingCloudMatches = bundle.matches.where((m) {
      if (m.status != 'completed' ||
          m.matchId.trim().isEmpty ||
          m.gameType.trim().isEmpty) {
        return false;
      }
      return !localMatchIds.contains(m.matchId);
    }).toList();

    final mergedMatches = SyncConflictResolver.mergeMatches(
      localMatches: localMatches,
      cloudMatches: bundle.matches,
    );

    final mergedAchievements = SyncConflictResolver.mergeAchievements(
      localAchievements: localAchTimestamps,
      cloudAchievements: bundle.achievements,
    );
    final missingCloudAchievements = <String, DateTime>{
      for (final e in mergedAchievements.entries)
        if (!localAchTimestamps.containsKey(e.key)) e.key: e.value,
    };

    final derivedStats = SyncConflictResolver.deriveStats(
      uniqueCompletedMatches: mergedMatches,
      localProfileId: localProfile.uid,
      cloudUid: startUid,
    );
    final progression = SyncConflictResolver.deriveProgression(
      uniqueCompletedMatches: mergedMatches,
      unlockedAchievementIds: mergedAchievements.keys.toSet(),
      localProfileId: localProfile.uid,
      cloudUid: startUid,
      cloudExistingXp: bundle.preferredCloudProfile?.xp ?? 0,
      cloudHadNoMatches: bundle.matches.isEmpty,
    );

    var localUpdatedAtMs = 0;
    for (final item in pendingAtStart) {
      if (item.entityType == SyncEntityType.profile &&
          item.profileId == localProfile.uid) {
        localUpdatedAtMs =
            (item.payload['updatedAtMs'] as num?)?.toInt() ?? item.updatedAtMs;
      }
    }

    final mergedProfile = SyncConflictResolver.mergeProfile(
      localProfile: localProfile,
      cloudProfile: bundle.preferredCloudProfile,
      localUpdatedAtMs: localUpdatedAtMs,
      cloudUpdatedAtMs: bundle.preferredUpdatedAtMs,
      cloudHasHistory: bundle.subProfileExists || bundle.matches.isNotEmpty,
      derivedStats: derivedStats,
      derivedXp: progression.xp,
      derivedLevel: progression.level,
    );

    if (!_isStillSameUser(startUid)) {
      final remaining = await _localRepo.getPendingSyncItems(limit: 200);
      return SyncResult(
        status: SyncStatus.idle,
        pendingCount: remaining.length,
      );
    }

    // 4. Persist reconciled cloud profile & derived statistics.
    final pendingProfileOp = pendingProfileOps[localProfile.uid];
    try {
      await _cloudRepo.syncProfileMetadata(
        mergedProfile,
        rootExists: bundle.rootExists,
        subProfileExists: bundle.subProfileExists,
      );
      await _cloudRepo.syncStatistics(derivedStats);
      if (pendingProfileOp != null) {
        await _localRepo.removeSyncItem(pendingProfileOp.opId);
      }
      syncedProfiles++;
    } catch (e) {
      hadQueueFailures = true;
      lastErrorMessage = _friendlySyncError(e);
      if (pendingProfileOp != null) {
        final nextRetry = pendingProfileOp.retryCount + 1;
        final backoffSec = min(
          maxBackoffSeconds,
          2 * (1 << min(nextRetry - 1, 5)),
        );
        await _localRepo.markSyncItemFailed(
          pendingProfileOp.opId,
          retryCount: nextRetry,
          nextRetryAtMs: nowMs + backoffSec * 1000,
          error: lastErrorMessage,
        );
      }
    }

    if (!_isStillSameUser(startUid)) {
      final remaining = await _localRepo.getPendingSyncItems(limit: 200);
      return SyncResult(
        status: SyncStatus.idle,
        pendingCount: remaining.length,
      );
    }

    // 5. Commit merged cloud data into LocalProfileStore (source of truth).
    await _localRepo.applyCloudMerge(
      mergedProfile: mergedProfile,
      missingCloudMatches: missingCloudMatches,
      missingCloudAchievements: missingCloudAchievements,
    );

    final remainingPending = await _localRepo.getPendingSyncItems(limit: 200);
    if (hadQueueFailures || remainingPending.isNotEmpty) {
      return SyncResult(
        status: SyncStatus.failed,
        uploadedMatches: uploadedMatches,
        downloadedMatches: missingCloudMatches.length,
        uploadedAchievements: uploadedAchievements,
        downloadedAchievements: missingCloudAchievements.length,
        syncedProfiles: syncedProfiles,
        pendingCount: remainingPending.length,
        errorMessage:
            lastErrorMessage ?? 'Some items could not sync and remain queued.',
      );
    }

    final syncedAt = _clock();
    await _localRepo.setPref(
      'last_cloud_sync_$startUid',
      syncedAt.millisecondsSinceEpoch.toString(),
    );

    return SyncResult(
      status: SyncStatus.synced,
      uploadedMatches: uploadedMatches,
      downloadedMatches: missingCloudMatches.length,
      uploadedAchievements: uploadedAchievements,
      downloadedAchievements: missingCloudAchievements.length,
      syncedProfiles: syncedProfiles,
      pendingCount: 0,
      syncedAt: syncedAt,
    );
  }

  SyncResult _handleFetchError(Object error, int pendingCount) {
    if (error is FirebaseException && error.code == 'unavailable') {
      return SyncResult(
        status: SyncStatus.offline,
        pendingCount: pendingCount,
        errorMessage: 'Firestore is offline; local changes remain queued.',
      );
    }
    return SyncResult(
      status: SyncStatus.failed,
      pendingCount: pendingCount,
      errorMessage: _friendlySyncError(error),
    );
  }

  String _friendlySyncError(Object error) {
    if (error is FirebaseException) {
      switch (error.code) {
        case 'unavailable':
          return 'Network unavailable. Pending changes will retry automatically.';
        case 'permission-denied':
        case 'unauthenticated':
          return 'Cloud sync denied by account permissions.';
        default:
          return 'Cloud sync failed temporarily (${error.code}).';
      }
    }
    if (error is StateError) {
      return 'Sign in to synchronize data with the cloud.';
    }
    return 'Cloud sync failed temporarily; pending changes remain saved locally.';
  }
}
