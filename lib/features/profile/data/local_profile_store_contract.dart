import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';

class LocalStorageException implements Exception {
  const LocalStorageException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => cause == null ? message : '$message ($cause)';
}

/// Persistence contract for local profiles, match history, achievements,
/// and player preferences without any cloud or internet dependency.
abstract class LocalProfileStore {
  Future<List<PlayerProfile>> listProfiles();
  Future<PlayerProfile?> getProfile(String uid);
  Future<void> upsertProfile(PlayerProfile profile);
  Future<void> deleteProfile(String uid);

  Future<List<MatchSummary>> getMatchesForProfile(String uid, {int limit = 50});
  Future<void> insertMatch(String profileId, MatchSummary match);

  Future<Set<String>> getUnlockedAchievements(String uid);
  Future<Map<String, DateTime>> getAchievementTimestamps(String uid);
  Future<void> unlockAchievement(
    String uid,
    String achievementId, {
    DateTime? unlockedAt,
  });

  Future<String?> getPref(String key);
  Future<void> setPref(String key, String? value);

  Future<List<SyncQueueItem>> getPendingSyncItems({
    String? profileId,
    int limit = 100,
  });
  Future<void> enqueueSyncItem(SyncQueueItem item);
  Future<void> markSyncItemFailed(
    String opId, {
    required int retryCount,
    int? nextRetryAtMs,
    String? error,
  });
  Future<void> removeSyncItem(String opId);
}

/// SharedPreferences / in-memory store used on Web (where sqflite is unavailable)
/// and in headless unit/widget tests.
class PrefsProfileStore implements LocalProfileStore {
  PrefsProfileStore([SharedPreferences? prefs]) : _prefs = prefs;

  final SharedPreferences? _prefs;
  final Map<String, String> _memory = {};

  static const _kProfiles = 'nb_local_profiles_v1';
  static const _kMatchesPrefix = 'nb_local_matches_v1_';
  static const _kAchPrefix = 'nb_local_ach_v1_';
  static const _kAchTsPrefix = 'nb_local_ach_ts_v1_';
  static const _kPrefPrefix = 'nb_local_pref_v1_';
  static const _kSyncQueue = 'nb_sync_queue_v1';

  String? _readRaw(String key) =>
      _prefs != null ? _prefs.getString(key) : _memory[key];

  Future<void> _writeRaw(String key, String? value) async {
    if (_prefs != null) {
      if (value == null) {
        await _prefs.remove(key);
      } else {
        await _prefs.setString(key, value);
      }
    } else {
      if (value == null) {
        _memory.remove(key);
      } else {
        _memory[key] = value;
      }
    }
  }

  List<Map<String, dynamic>> _readProfileMaps() {
    final raw = _readRaw(_kProfiles);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  @override
  Future<List<PlayerProfile>> listProfiles() async {
    return _readProfileMaps()
        .map((m) => PlayerProfile.fromMap(m['uid'] as String, m))
        .toList();
  }

  @override
  Future<PlayerProfile?> getProfile(String uid) async {
    final all = await listProfiles();
    for (final p in all) {
      if (p.uid == uid) return p;
    }
    return null;
  }

  @override
  Future<void> upsertProfile(PlayerProfile profile) async {
    final list = _readProfileMaps();
    final idx = list.indexWhere((m) => m['uid'] == profile.uid);
    final map = profile.toMap();
    if (idx >= 0) {
      list[idx] = map;
    } else {
      list.add(map);
    }
    await _writeRaw(_kProfiles, jsonEncode(list));
  }

  @override
  Future<void> deleteProfile(String uid) async {
    final list = _readProfileMaps()..removeWhere((m) => m['uid'] == uid);
    await _writeRaw(_kProfiles, jsonEncode(list));
    await _writeRaw('$_kMatchesPrefix$uid', null);
    await _writeRaw('$_kAchPrefix$uid', null);
  }

  @override
  Future<List<MatchSummary>> getMatchesForProfile(
    String uid, {
    int limit = 50,
  }) async {
    final raw = _readRaw('$_kMatchesPrefix$uid');
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    final items = decoded
        .whereType<Map>()
        .map((e) => MatchSummary.fromLocalMap(Map<String, dynamic>.from(e)))
        .toList();
    items.sort((a, b) {
      final aMs = (a.completedAt ?? a.createdAt)?.millisecondsSinceEpoch ?? 0;
      final bMs = (b.completedAt ?? b.createdAt)?.millisecondsSinceEpoch ?? 0;
      return bMs.compareTo(aMs);
    });
    return items.take(limit).toList();
  }

  @override
  Future<void> insertMatch(String profileId, MatchSummary match) async {
    final existing = await getMatchesForProfile(profileId, limit: 200);
    final next = [
      match,
      ...existing.where((m) => m.matchId != match.matchId),
    ];
    await _writeRaw(
      '$_kMatchesPrefix$profileId',
      jsonEncode(next.map((m) => m.toLocalMap()).toList()),
    );
  }

  @override
  Future<Set<String>> getUnlockedAchievements(String uid) async {
    final raw = _readRaw('$_kAchPrefix$uid');
    if (raw == null || raw.isEmpty) return const {};
    return Set<String>.from(jsonDecode(raw) as List<dynamic>);
  }

  @override
  Future<Map<String, DateTime>> getAchievementTimestamps(String uid) async {
    final ids = await getUnlockedAchievements(uid);
    final rawTs = _readRaw('$_kAchTsPrefix$uid');
    final decoded = rawTs != null && rawTs.isNotEmpty
        ? Map<String, dynamic>.from(jsonDecode(rawTs) as Map)
        : const <String, dynamic>{};
    final result = <String, DateTime>{};
    for (final id in ids) {
      final ms = (decoded[id] as num?)?.toInt();
      if (ms != null && ms > 0) {
        result[id] = DateTime.fromMillisecondsSinceEpoch(ms);
      }
    }
    return result;
  }

  @override
  Future<void> unlockAchievement(
    String uid,
    String achievementId, {
    DateTime? unlockedAt,
  }) async {
    final set = Set<String>.from(await getUnlockedAchievements(uid));
    final added = set.add(achievementId);
    if (added) {
      await _writeRaw('$_kAchPrefix$uid', jsonEncode(set.toList()));
    }
    final tsMap = await getAchievementTimestamps(uid);
    if (!tsMap.containsKey(achievementId) ||
        (unlockedAt != null && unlockedAt.isBefore(tsMap[achievementId]!))) {
      tsMap[achievementId] = unlockedAt ?? DateTime.now();
      await _writeRaw(
        '$_kAchTsPrefix$uid',
        jsonEncode(
          tsMap.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch)),
        ),
      );
    }
  }

  @override
  Future<String?> getPref(String key) async => _readRaw('$_kPrefPrefix$key');

  @override
  Future<void> setPref(String key, String? value) =>
      _writeRaw('$_kPrefPrefix$key', value);

  List<SyncQueueItem> _readSyncQueue() {
    final raw = _readRaw(_kSyncQueue);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .whereType<Map>()
        .map((m) => SyncQueueItem.fromMap(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<void> _writeSyncQueue(List<SyncQueueItem> items) =>
      _writeRaw(_kSyncQueue, jsonEncode(items.map((e) => e.toMap()).toList()));

  @override
  Future<List<SyncQueueItem>> getPendingSyncItems({
    String? profileId,
    int limit = 100,
  }) async {
    final all = _readSyncQueue();
    final filtered = profileId == null
        ? all
        : all.where((item) => item.profileId == profileId).toList();
    filtered.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return filtered.take(limit).toList();
  }

  @override
  Future<void> enqueueSyncItem(SyncQueueItem item) async {
    final items = _readSyncQueue();
    final idx = items.indexWhere((existing) => existing.opId == item.opId);
    if (idx >= 0) {
      items[idx] = item;
    } else {
      items.add(item);
    }
    await _writeSyncQueue(items);
  }

  @override
  Future<void> markSyncItemFailed(
    String opId, {
    required int retryCount,
    int? nextRetryAtMs,
    String? error,
  }) async {
    final items = _readSyncQueue();
    final idx = items.indexWhere((existing) => existing.opId == opId);
    if (idx < 0) return;
    items[idx] = items[idx].copyWith(
      retryCount: retryCount,
      nextRetryAtMs: nextRetryAtMs,
      lastError: error,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _writeSyncQueue(items);
  }

  @override
  Future<void> removeSyncItem(String opId) async {
    final items = _readSyncQueue()..removeWhere((e) => e.opId == opId);
    await _writeSyncQueue(items);
  }
}

/// Delegates to [primary] (SQLite) and falls back to [fallback] when the
/// SQLite native factory is unavailable (e.g., Web or headless widget tests).
class ResilientProfileStore implements LocalProfileStore {
  ResilientProfileStore({
    required LocalProfileStore primary,
    required LocalProfileStore fallback,
  })  : _primary = primary,
        _fallback = fallback;

  final LocalProfileStore _primary;
  final LocalProfileStore _fallback;
  bool _useFallback = false;

  Future<T> _run<T>(Future<T> Function(LocalProfileStore store) op) async {
    if (_useFallback) return op(_fallback);
    try {
      return await op(_primary);
    } on LocalStorageException catch (e) {
      final msg = e.toString();
      if (msg.contains('databaseFactory') || msg.contains('MissingPlugin')) {
        _useFallback = true;
        return op(_fallback);
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteProfile(String uid) => _run((s) => s.deleteProfile(uid));

  @override
  Future<List<MatchSummary>> getMatchesForProfile(String uid, {int limit = 50}) =>
      _run((s) => s.getMatchesForProfile(uid, limit: limit));

  @override
  Future<String?> getPref(String key) => _run((s) => s.getPref(key));

  @override
  Future<PlayerProfile?> getProfile(String uid) => _run((s) => s.getProfile(uid));

  @override
  Future<Set<String>> getUnlockedAchievements(String uid) =>
      _run((s) => s.getUnlockedAchievements(uid));

  @override
  Future<Map<String, DateTime>> getAchievementTimestamps(String uid) =>
      _run((s) => s.getAchievementTimestamps(uid));

  @override
  Future<void> insertMatch(String profileId, MatchSummary match) =>
      _run((s) => s.insertMatch(profileId, match));

  @override
  Future<List<PlayerProfile>> listProfiles() => _run((s) => s.listProfiles());

  @override
  Future<void> setPref(String key, String? value) =>
      _run((s) => s.setPref(key, value));

  @override
  Future<void> unlockAchievement(
    String uid,
    String achievementId, {
    DateTime? unlockedAt,
  }) =>
      _run((s) => s.unlockAchievement(uid, achievementId, unlockedAt: unlockedAt));

  @override
  Future<void> upsertProfile(PlayerProfile profile) =>
      _run((s) => s.upsertProfile(profile));

  @override
  Future<List<SyncQueueItem>> getPendingSyncItems({
    String? profileId,
    int limit = 100,
  }) =>
      _run((s) => s.getPendingSyncItems(profileId: profileId, limit: limit));

  @override
  Future<void> enqueueSyncItem(SyncQueueItem item) =>
      _run((s) => s.enqueueSyncItem(item));

  @override
  Future<void> markSyncItemFailed(
    String opId, {
    required int retryCount,
    int? nextRetryAtMs,
    String? error,
  }) =>
      _run((s) => s.markSyncItemFailed(
            opId,
            retryCount: retryCount,
            nextRetryAtMs: nextRetryAtMs,
            error: error,
          ));

  @override
  Future<void> removeSyncItem(String opId) => _run((s) => s.removeSyncItem(opId));
}
