import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

/// Pure-Dart reconciliation and deterministic stats/XP derivation helpers.
///
/// Security note: On the Firebase Spark plan (without Cloud Functions or
/// trusted server validation), client-derived statistics and XP are a personal
/// cloud backup convenience only and are not cheat-proof against deliberate
/// modification by an authenticated user. Do not expose them as authoritative
/// competitive global leaderboards.
class SyncConflictResolver {
  const SyncConflictResolver._();

  static final Set<String> _validAchievementIds =
      AchievementDefinition.catalog.map((a) => a.id).toSet();

  static final Map<String, int> _achievementXpById = {
    for (final a in AchievementDefinition.catalog) a.id: a.xpBonus,
  };

  /// Merges immutable completed matches from local storage and Firestore,
  /// deduplicating exclusively by stable unique [MatchSummary.matchId] while
  /// preserving original timestamps. Separate matches sharing a [roomId]
  /// (e.g. rematches or reused room codes) are never collapsed.
  static List<MatchSummary> mergeMatches({
    required List<MatchSummary> localMatches,
    required List<MatchSummary> cloudMatches,
  }) {
    final byId = <String, MatchSummary>{};

    void addAll(List<MatchSummary> source) {
      for (final m in source) {
        if (m.status != 'completed' ||
            m.matchId.trim().isEmpty ||
            m.gameType.trim().isEmpty) {
          continue;
        }
        if (byId.containsKey(m.matchId)) continue;
        byId[m.matchId] = m;
      }
    }

    // Preserve local matches first, then fill missing cloud matches.
    addAll(localMatches);
    addAll(cloudMatches);

    final merged = byId.values.toList()
      ..sort((a, b) {
        final aMs = (a.completedAt ?? a.createdAt)?.millisecondsSinceEpoch ?? 0;
        final bMs = (b.completedAt ?? b.createdAt)?.millisecondsSinceEpoch ?? 0;
        return bMs.compareTo(aMs);
      });
    return merged;
  }

  /// Union semantics for unlocked achievements: an unlocked achievement is never
  /// removed, and the earliest unlock timestamp is preserved.
  static Map<String, DateTime> mergeAchievements({
    required Map<String, DateTime> localAchievements,
    required Map<String, DateTime> cloudAchievements,
  }) {
    final merged = <String, DateTime>{};

    void addEntry(String id, DateTime ts) {
      if (!_validAchievementIds.contains(id)) return;
      final existing = merged[id];
      if (existing == null || ts.isBefore(existing)) {
        merged[id] = ts;
      }
    }

    localAchievements.forEach(addEntry);
    cloudAchievements.forEach(addEntry);
    return merged;
  }

  static List<MatchSummary> _uniqueValidCompletedMatches(
    List<MatchSummary> matches,
  ) {
    final seen = <String>{};
    final valid = <MatchSummary>[];
    for (final m in matches) {
      if (m.status != 'completed' ||
          m.matchId.trim().isEmpty ||
          m.gameType.trim().isEmpty) {
        continue;
      }
      if (!seen.add(m.matchId)) continue;
      valid.add(m);
    }
    return valid;
  }

  /// Derives overall and per-game statistics deterministically from unique
  /// completed matches so retried uploads never double-count totals and
  /// `wins + losses + draws == gamesPlayed` always holds.
  static PlayerStats deriveStats({
    required List<MatchSummary> uniqueCompletedMatches,
    required String localProfileId,
    String? cloudUid,
  }) {
    final validMatches = _uniqueValidCompletedMatches(uniqueCompletedMatches);
    var wins = 0;
    var losses = 0;
    var draws = 0;
    final perGameCounts = <String, ({int w, int l, int d, int g})>{};

    for (final m in validMatches) {
      final isDraw = m.isDraw;
      final isWin = !isDraw &&
          (m.winnerUid == localProfileId ||
              (cloudUid != null && m.winnerUid == cloudUid));
      final isLoss = !isDraw && !isWin;

      if (isWin) wins++;
      if (isLoss) losses++;
      if (isDraw) draws++;

      final prev = perGameCounts[m.gameType] ?? (w: 0, l: 0, d: 0, g: 0);
      perGameCounts[m.gameType] = (
        w: prev.w + (isWin ? 1 : 0),
        l: prev.l + (isLoss ? 1 : 0),
        d: prev.d + (isDraw ? 1 : 0),
        g: prev.g + 1,
      );
    }

    return PlayerStats(
      wins: wins,
      losses: losses,
      draws: draws,
      gamesPlayed: validMatches.length,
      perGame: perGameCounts.map(
        (gameType, c) => MapEntry(
          gameType,
          GameStatBreakdown(
            wins: c.w,
            losses: c.l,
            draws: c.d,
            gamesPlayed: c.g,
          ),
        ),
      ),
    );
  }

  /// Derives XP and level deterministically from unique completed matches and
  /// unlocked achievements, preventing stale client XP overrides or double-counts.
  static ({int xp, int level}) deriveProgression({
    required List<MatchSummary> uniqueCompletedMatches,
    required Set<String> unlockedAchievementIds,
    required String localProfileId,
    String? cloudUid,
    int cloudExistingXp = 0,
    bool cloudHadNoMatches = false,
  }) {
    final validMatches = _uniqueValidCompletedMatches(uniqueCompletedMatches);
    var matchXp = 0;
    for (final m in validMatches) {
      if (m.isDraw) {
        matchXp += 30;
      } else if (m.winnerUid == localProfileId ||
          (cloudUid != null && m.winnerUid == cloudUid)) {
        matchXp += 50;
      } else {
        matchXp += 20;
      }
    }

    var achievementXp = 0;
    for (final id in unlockedAchievementIds) {
      achievementXp += _achievementXpById[id] ?? 0;
    }

    var totalXp = matchXp + achievementXp;
    if (cloudHadNoMatches && cloudExistingXp > totalXp) {
      totalXp = cloudExistingXp;
    }
    final level = (totalXp ~/ 200) + 1;
    return (xp: totalXp, level: level);
  }

  /// Resolves editable metadata (`username`, `avatarId`) via documented
  /// last-write-wins timestamp comparison while preserving cloud friend codes
  /// and derived stats/progression.
  static PlayerProfile mergeProfile({
    required PlayerProfile localProfile,
    PlayerProfile? cloudProfile,
    required int localUpdatedAtMs,
    required int cloudUpdatedAtMs,
    bool cloudHasHistory = true,
    required PlayerStats derivedStats,
    required int derivedXp,
    required int derivedLevel,
  }) {
    if (cloudProfile == null) {
      return localProfile.copyWith(
        xp: derivedXp,
        level: derivedLevel,
        stats: derivedStats,
      );
    }

    // If cloud only has a freshly created auth bootstrap root (no sub-profile
    // and no synced matches) while the user explicitly customized a local profile
    // before signing in, preserve the local metadata.
    final preferExplicitLocalOverEmptyBootstrap =
        !cloudHasHistory && localUpdatedAtMs > 0;

    final useCloudMetadata = !preferExplicitLocalOverEmptyBootstrap &&
        (cloudUpdatedAtMs > localUpdatedAtMs ||
            (cloudUpdatedAtMs == localUpdatedAtMs &&
                cloudProfile.username.trim().isNotEmpty));

    final resolvedUsername =
        useCloudMetadata ? cloudProfile.username : localProfile.username;
    final resolvedAvatarId =
        useCloudMetadata ? cloudProfile.avatarId : localProfile.avatarId;
    final resolvedFriendCode = cloudProfile.friendCode.trim().length >= 3
        ? cloudProfile.friendCode
        : localProfile.friendCode;

    return localProfile.copyWith(
      username: resolvedUsername,
      avatarId: resolvedAvatarId,
      friendCode: resolvedFriendCode,
      xp: derivedXp,
      level: derivedLevel,
      stats: derivedStats,
    );
  }
}
