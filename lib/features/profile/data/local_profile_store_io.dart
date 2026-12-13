import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store_contract.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';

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
          version: 2,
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
            await _createSyncQueueTable(db);
          },
          onUpgrade: (db, oldVersion, newVersion) async {
            if (oldVersion < 2) {
              await _createSyncQueueTable(db);
            }
          },
        ),
      );
      return _db!;
    } catch (e) {
      throw LocalStorageException('Failed to open local SQLite database', e);
    }
  }

  Future<void> _createSyncQueueTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue (
        op_id TEXT PRIMARY KEY,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        profile_id TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        next_retry_at_ms INTEGER,
        last_error TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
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
  Future<Map<String, DateTime>> getAchievementTimestamps(String uid) async {
    final db = await _open();
    final rows = await db.query(
      'achievements',
      columns: ['achievement_id', 'unlocked_at'],
      where: 'profile_id = ?',
      whereArgs: [uid],
    );
    return {
      for (final r in rows)
        r['achievement_id'] as String: DateTime.fromMillisecondsSinceEpoch(
          (r['unlocked_at'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
    };
  }

  @override
  Future<void> unlockAchievement(
    String uid,
    String achievementId, {
    DateTime? unlockedAt,
  }) async {
    final db = await _open();
    await db.insert(
      'achievements',
      {
        'profile_id': uid,
        'achievement_id': achievementId,
        'unlocked_at':
            (unlockedAt ?? DateTime.now()).millisecondsSinceEpoch,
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

  @override
  Future<List<SyncQueueItem>> getPendingSyncItems({
    String? profileId,
    int limit = 100,
  }) async {
    final db = await _open();
    final rows = await db.query(
      'sync_queue',
      where: profileId == null ? null : 'profile_id = ?',
      whereArgs: profileId == null ? null : [profileId],
      orderBy: 'created_at ASC',
      limit: limit,
    );
    return rows.map((r) {
      final rawPayload = _decodeJsonMap(r['payload_json'] as String?);
      return SyncQueueItem(
        opId: (r['op_id'] as String?) ?? '',
        entityType: SyncEntityType.fromId((r['entity_type'] as String?) ?? ''),
        entityId: (r['entity_id'] as String?) ?? '',
        profileId: (r['profile_id'] as String?) ?? '',
        payload: rawPayload,
        retryCount: (r['retry_count'] as int?) ?? 0,
        nextRetryAtMs: r['next_retry_at_ms'] as int?,
        lastError: r['last_error'] as String?,
        createdAtMs: (r['created_at'] as int?) ?? 0,
        updatedAtMs: (r['updated_at'] as int?) ?? 0,
      );
    }).toList();
  }

  @override
  Future<void> enqueueSyncItem(SyncQueueItem item) async {
    final db = await _open();
    await db.insert(
      'sync_queue',
      {
        'op_id': item.opId,
        'entity_type': item.entityType.id,
        'entity_id': item.entityId,
        'profile_id': item.profileId,
        'payload_json': jsonEncode(item.payload),
        'retry_count': item.retryCount,
        'next_retry_at_ms': item.nextRetryAtMs,
        'last_error': item.lastError,
        'created_at': item.createdAtMs,
        'updated_at': item.updatedAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> markSyncItemFailed(
    String opId, {
    required int retryCount,
    int? nextRetryAtMs,
    String? error,
  }) async {
    final db = await _open();
    await db.update(
      'sync_queue',
      {
        'retry_count': retryCount,
        'next_retry_at_ms': nextRetryAtMs,
        'last_error': error,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'op_id = ?',
      whereArgs: [opId],
    );
  }

  @override
  Future<void> removeSyncItem(String opId) async {
    final db = await _open();
    await db.delete('sync_queue', where: 'op_id = ?', whereArgs: [opId]);
  }
}

/// Selects real SQLite on Android/iOS with SharedPreferences fallback on desktop/tests.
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
