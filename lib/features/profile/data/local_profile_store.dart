import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

class LocalStorageException implements Exception {
  const LocalStorageException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() =>
      cause == null ? message : '$message ($cause)';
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
  Future<void> unlockAchievement(String uid, String achievementId);

  Future<String?> getPref(String key);
  Future<void> setPref(String key, String? value);
}

/// Real SQLite persistence powered by `sqflite` (Android / iOS / desktop).
class SqfliteProfileStore implements LocalProfileStore {
  SqfliteProfileStore({String? dbName, DatabaseFactory? factory})
      : _dbName = dbName ?? 'the_notebook_club.db',
        _factory = factory;

  final String _dbName;
  final DatabaseFactory? _factory;
  Database? _db;

  Future<Database> _open() async {
    if (_db != null && _db!.isOpen) return _db!;
    try {
      final factory = _factory ?? databaseFactory;
      final dir = await factory.getDatabasesPath();
      final dbPath = p.join(dir, _dbName);
      _db = await factory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE profiles (
                uid TEXT PRIMARY KEY,
                username TEXT NOT NULL,
                friend_code TEXT NOT NULL,
                avatar_id TEXT NOT NULL,
                avatar_url TEXT,
                xp INTEGER NOT NULL DEFAULT 0,
                level INTEGER NOT NULL DEFAULT 1,
                wins INTEGER NOT NULL DEFAULT 0,
                losses INTEGER NOT NULL DEFAULT 0,
                draws INTEGER NOT NULL DEFAULT 0,
                games_played INTEGER NOT NULL DEFAULT 0,
                per_game_json TEXT NOT NULL DEFAULT '{}',
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE match_history (
                match_id TEXT PRIMARY KEY,
                profile_id TEXT NOT NULL,
                room_id TEXT NOT NULL,
                game_type TEXT NOT NULL,
                mode TEXT NOT NULL,
                participants_json TEXT NOT NULL,
                player_names_json TEXT NOT NULL,
                scores_json TEXT NOT NULL,
                status TEXT NOT NULL,
                winner_uid TEXT,
                is_draw INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                completed_at INTEGER,
                FOREIGN KEY (profile_id) REFERENCES profiles(uid) ON DELETE CASCADE
              )
            ''');
            await db.execute('''
              CREATE TABLE achievements (
                profile_id TEXT NOT NULL,
                achievement_id TEXT NOT NULL,
                unlocked_at INTEGER NOT NULL,
                PRIMARY KEY (profile_id, achievement_id),
                FOREIGN KEY (profile_id) REFERENCES profiles(uid) ON DELETE CASCADE
              )
            ''');
            await db.execute('''
              CREATE TABLE preferences (
                pref_key TEXT PRIMARY KEY,
                pref_value TEXT NOT NULL
              )
            ''');
          },
        ),
      );
      return _db!;
    } catch (e) {
      throw LocalStorageException('Failed to open local SQLite database', e);
    }
  }

  PlayerProfile _rowToProfile(Map<String, Object?> row) {
    final perGameMap =
        jsonDecode((row['per_game_json'] as String?) ?? '{}') as Map<String, dynamic>;
    return PlayerProfile(
      uid: row['uid'] as String,
      username: row['username'] as String,
      friendCode: row['friend_code'] as String,
      avatarId: (row['avatar_id'] as String?) ?? 'pen',
      avatarUrl: row['avatar_url'] as String?,
      xp: (row['xp'] as int?) ?? 0,
      level: (row['level'] as int?) ?? 1,
      isGuest: false,
      online: true,
      stats: PlayerStats(
        wins: (row['wins'] as int?) ?? 0,
        losses: (row['losses'] as int?) ?? 0,
        draws: (row['draws'] as int?) ?? 0,
        gamesPlayed: (row['games_played'] as int?) ?? 0,
        perGame: perGameMap.map(
          (k, v) => MapEntry(
            k,
            GameStatBreakdown.fromMap(Map<String, dynamic>.from(v as Map)),
          ),
        ),
      ),
    );
  }

  @override
  Future<List<PlayerProfile>> listProfiles() async {
    final db = await _open();
    final rows = await db.query('profiles', orderBy: 'created_at ASC');
    return rows.map(_rowToProfile).toList();
  }

  @override
  Future<PlayerProfile?> getProfile(String uid) async {
    final db = await _open();
    final rows =
        await db.query('profiles', where: 'uid = ?', whereArgs: [uid], limit: 1);
    if (rows.isEmpty) return null;
    return _rowToProfile(rows.first);
  }

  @override
  Future<void> upsertProfile(PlayerProfile profile) async {
    final db = await _open();
    final now = DateTime.now().millisecondsSinceEpoch;
    final existingRows = await db.query(
      'profiles',
      columns: ['created_at'],
      where: 'uid = ?',
      whereArgs: [profile.uid],
      limit: 1,
    );
    final perGameJson = jsonEncode(
      profile.stats.perGame.map((k, v) => MapEntry(k, v.toMap())),
    );
    final values = {
      'username': profile.username,
      'friend_code': profile.friendCode,
      'avatar_id': profile.avatarId,
      'avatar_url': profile.avatarUrl,
      'xp': profile.xp,
      'level': profile.level,
      'wins': profile.stats.wins,
      'losses': profile.stats.losses,
      'draws': profile.stats.draws,
      'games_played': profile.stats.gamesPlayed,
      'per_game_json': perGameJson,
      'updated_at': now,
    };
    if (existingRows.isEmpty) {
      await db.insert('profiles', {
        'uid': profile.uid,
        ...values,
        'created_at': now,
      });
    } else {
      // Update in place instead of INSERT OR REPLACE so original created_at is
      // preserved and ON DELETE CASCADE does not wipe match_history/achievements.
      await db.update(
        'profiles',
        values,
        where: 'uid = ?',
        whereArgs: [profile.uid],
      );
    }
  }

  @override
  Future<void> deleteProfile(String uid) async {
    final db = await _open();
    await db.delete('profiles', where: 'uid = ?', whereArgs: [uid]);
  }

  @override
  Future<List<MatchSummary>> getMatchesForProfile(
    String uid, {
    int limit = 50,
  }) async {
    final db = await _open();
    final rows = await db.query(
      'match_history',
      where: 'profile_id = ?',
      whereArgs: [uid],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map((r) {
      final rawScores = _decodeJsonMap(r['scores_json'] as String?);
      final rawNames = _decodeJsonMap(r['player_names_json'] as String?);
      final participants = _decodeJsonList(r['participants_json'] as String?);
      final createdMs = r['created_at'] as int?;
      final completedMs = r['completed_at'] as int?;
      return MatchSummary(
        matchId: (r['match_id'] as String?) ?? '',
        roomId: (r['room_id'] as String?) ?? '',
        gameType: (r['game_type'] as String?) ?? 'tic_tac_toe',
        mode: (r['mode'] as String?) ?? 'local',
        participants: participants,
        status: (r['status'] as String?) ?? 'completed',
        scores: rawScores.map(
          (k, v) => MapEntry(k, v is num ? v.toInt() : 0),
        ),
        winnerUid: r['winner_uid'] as String?,
        isDraw: ((r['is_draw'] as int?) ?? 0) == 1,
        playerNames: rawNames.map((k, v) => MapEntry(k, v.toString())),
        createdAt: createdMs != null
            ? DateTime.fromMillisecondsSinceEpoch(createdMs)
            : null,
        completedAt: completedMs != null
            ? DateTime.fromMillisecondsSinceEpoch(completedMs)
            : null,
      );
    }).toList();
  }

  Map<String, dynamic> _decodeJsonMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const {};
    } catch (_) {
      return const {};
    }
  }

  List<String> _decodeJsonList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List
          ? decoded.map((e) => e.toString()).toList()
          : const [];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> insertMatch(String profileId, MatchSummary match) async {
    final db = await _open();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert(
      'match_history',
      {
        'match_id': match.matchId,
        'profile_id': profileId,
        'room_id': match.roomId,
        'game_type': match.gameType,
        'mode': match.mode,
        'participants_json': jsonEncode(match.participants),
        'player_names_json': jsonEncode(match.playerNames),
        'scores_json': jsonEncode(match.scores),
        'status': match.status,
        'winner_uid': match.winnerUid,
        'is_draw': match.isDraw ? 1 : 0,
        'created_at': match.createdAt?.millisecondsSinceEpoch ?? now,
        'completed_at': match.completedAt?.millisecondsSinceEpoch ?? now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<Set<String>> getUnlockedAchievements(String uid) async {
    final db = await _open();
    final rows = await db.query(
      'achievements',
      columns: ['achievement_id'],
      where: 'profile_id = ?',
      whereArgs: [uid],
    );
    return rows.map((r) => r['achievement_id'] as String).toSet();
  }

  @override
  Future<void> unlockAchievement(String uid, String achievementId) async {
    final db = await _open();
    await db.insert(
      'achievements',
      {
        'profile_id': uid,
        'achievement_id': achievementId,
        'unlocked_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  @override
  Future<String?> getPref(String key) async {
    final db = await _open();
    final rows = await db.query(
      'preferences',
      where: 'pref_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['pref_value'] as String?;
  }

  @override
  Future<void> setPref(String key, String? value) async {
    final db = await _open();
    if (value == null) {
      await db.delete('preferences', where: 'pref_key = ?', whereArgs: [key]);
    } else {
      await db.insert(
        'preferences',
        {'pref_key': key, 'pref_value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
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
  static const _kPrefPrefix = 'nb_local_pref_v1_';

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
  Future<void> unlockAchievement(String uid, String achievementId) async {
    final set = Set<String>.from(await getUnlockedAchievements(uid));
    if (set.add(achievementId)) {
      await _writeRaw('$_kAchPrefix$uid', jsonEncode(set.toList()));
    }
  }

  @override
  Future<String?> getPref(String key) async => _readRaw('$_kPrefPrefix$key');

  @override
  Future<void> setPref(String key, String? value) =>
      _writeRaw('$_kPrefPrefix$key', value);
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
  Future<void> insertMatch(String profileId, MatchSummary match) =>
      _run((s) => s.insertMatch(profileId, match));

  @override
  Future<List<PlayerProfile>> listProfiles() => _run((s) => s.listProfiles());

  @override
  Future<void> setPref(String key, String? value) =>
      _run((s) => s.setPref(key, value));

  @override
  Future<void> unlockAchievement(String uid, String achievementId) =>
      _run((s) => s.unlockAchievement(uid, achievementId));

  @override
  Future<void> upsertProfile(PlayerProfile profile) =>
      _run((s) => s.upsertProfile(profile));
}

/// Selects real SQLite on Android/iOS with SharedPreferences fallback on Web/tests.
LocalProfileStore createPlatformProfileStore(SharedPreferences? prefs) {
  if (kIsWeb) {
    return PrefsProfileStore(prefs);
  }
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      return ResilientProfileStore(
        primary: SqfliteProfileStore(),
        fallback: PrefsProfileStore(prefs),
      );
    default:
      return PrefsProfileStore(prefs);
  }
}
