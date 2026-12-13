import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/leaderboards/data/leaderboard_repository.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/remote_config/presentation/optional_update_banner.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  String _searchQuery = '';
  GameCategory _selectedCategory = GameCategory.all;
  bool _updateBannerDismissed = false;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  Future<void> _openOptionalUpdate(String url) async {
    final opened = await ref.read(appUpdateLauncherProvider).openHttpsUrl(url);
    if (!mounted || opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Could not open the update link. Please try again later.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final fb = ref.watch(firebaseStatusProvider);
    final authUser = ref.watch(authStateProvider).valueOrNull;
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final friends = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final matches = ref.watch(userMatchesProvider).valueOrNull ?? const [];
    final challenges = ref.watch(dailyChallengesProvider);
    final leaderboard =
        ref.watch(leaderboardPreviewProvider).valueOrNull ?? const [];
    final notifications =
        ref.watch(notificationsProvider).valueOrNull ?? const [];
    final unreadNotifs = notifications.where((n) => !n.read).length;
    final policy = ref.watch(remotePolicyControllerProvider);

    final displayName =
        profile?.username ?? authUser?.displayName ?? 'Old School Guest';

    final filteredGames = GameCatalog.all.where((g) {
      final matchesCat =
          _selectedCategory == GameCategory.all ||
          g.categories.contains(_selectedCategory);
      final q = _searchQuery.trim().toLowerCase();
      final matchesSearch =
          q.isEmpty ||
          g.shortTitle.toLowerCase().contains(q) ||
          g.subtitle.toLowerCase().contains(q) ||
          g.description.toLowerCase().contains(q);
      return matchesCat && matchesSearch;
    }).toList();

    final activeMatches = matches.where((m) => m.status == 'active').toList();
    final recentMatches = matches
        .where((m) => m.status != 'active')
        .take(3)
        .toList();
    final onlineFriends = friends.where((f) => f.online).toList();

    return CustomScrollView(
      slivers: [
        // The shell Scaffold has no AppBar, so the body extends behind the
        // status bar. Add the system top inset to the 14px design padding
        // so the greeting header clears the status bar / notch on device.
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            16,
            14 + MediaQuery.viewPaddingOf(context).top,
            16,
            32,
          ),
          sliver: SliverList.list(
            children: [
              // Top Greeting + Profile Header
              _DashboardHeader(
                greeting: _greeting(),
                username: displayName,
                profile: profile,
                unreadNotifs: unreadNotifs,
                isLocalMode: authUser == null,
                usingEmulator: fb.usingEmulator,
                onJoinRoom: () => _showJoinByCodeDialog(context),
              ),
              const SizedBox(height: 16),

              // Search & Game Categories
              TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: 'Search games (SOS, Battleship, Hangman...)',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() => _searchQuery = ''),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: GameCategory.values.map((cat) {
                    final selected = _selectedCategory == cat;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(cat.label),
                        selected: selected,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = cat),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 18),

              // Featured Game Hero
              _FeaturedGameBanner(
                game: GameCatalog.byType(GameType.battleship),
                onPlay: () => context.push('/games/${GameType.battleship.id}'),
                onRules: () =>
                    context.push('/games/${GameType.battleship.id}/rules'),
              ),
              const SizedBox(height: 22),

              // Continue Playing (Interrupted / Active Matches)
              if (activeMatches.isNotEmpty) ...[
                NotebookSectionHeader(
                  title: 'Continue Playing',
                  accentColor: colors.accentGreen,
                ),
                const SizedBox(height: 10),
                ...activeMatches.map(
                  (m) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ContinueMatchCard(match: m),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Six Game Cards
              NotebookSectionHeader(
                title: 'Old School Games',
                accentColor: colors.accentBlue,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${filteredGames.length} of 6',
                      style: TextStyle(
                        color: colors.inkMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => context.go('/games'),
                      child: const Text('Library →'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filteredGames.isEmpty)
                const EmptyNotebookState(
                  icon: Icons.search_off_rounded,
                  title: 'No matching games',
                  subtitle: 'Try clearing your search or switching category.',
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 980
                        ? 3
                        : constraints.maxWidth >= 600
                        ? 2
                        : 1;
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filteredGames.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        mainAxisExtent: 196,
                      ),
                      itemBuilder: (context, idx) =>
                          _GameCard(entry: filteredGames[idx]),
                    );
                  },
                ),
              const SizedBox(height: 22),

              // Local Wi-Fi / Hotspot Multiplayer
              SketchCard(
                backgroundColor: colors.accentBlue.withValues(alpha: 0.08),
                borderColor: colors.accentBlue,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.wifi_tethering_rounded,
                          color: colors.accentBlue,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Local Wi-Fi Multiplayer',
                            style: NotebookTheme.handwritten(
                              fontSize: 24,
                              color: colors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Host or join a game over the same Wi-Fi or mobile hotspot — no internet required.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        InkButton(
                          label: 'Create Room',
                          icon: Icons.add_box_outlined,
                          color: colors.accentGreen,
                          onPressed: () => context.push('/lan/create'),
                        ),
                        InkButton(
                          label: 'Join Room',
                          icon: Icons.qr_code_scanner_rounded,
                          outlined: false,
                          color: colors.accentBlue,
                          onPressed: () => context.push('/lan/join'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              if (policy.status == RemotePolicyStatus.optionalUpdate &&
                  !_updateBannerDismissed &&
                  policy.config != null) ...[
                OptionalUpdateBanner(
                  config: policy.config!,
                  onUpdatePressed: () =>
                      _openOptionalUpdate(policy.config!.apkUrl),
                  onDismiss: () =>
                      setState(() => _updateBannerDismissed = true),
                ),
                const SizedBox(height: 24),
              ],

              // Friends Online Strip
              NotebookSectionHeader(
                title: 'Friends Online',
                accentColor: colors.accentGreen,
                trailing: TextButton(
                  onPressed: () => context.go('/social'),
                  child: const Text('All Friends'),
                ),
              ),
              const SizedBox(height: 10),
              if (authUser == null)
                SketchCard(
                  child: Row(
                    children: [
                      Icon(Icons.group_add_rounded, color: colors.accentBlue),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Sign in to add friends, see online status, and send room invites.',
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          ref.read(localOnlyModeProvider.notifier).state =
                              false;
                          context.go('/auth');
                        },
                        child: const Text('Sign In'),
                      ),
                    ],
                  ),
                )
              else if (friends.isEmpty)
                EmptyNotebookState(
                  icon: Icons.people_outline_rounded,
                  title: 'No study buddies yet',
                  subtitle: 'Search by username or NB-code to add friends.',
                  action: InkButton(
                    label: 'Find Friends',
                    icon: Icons.person_add_alt_1_rounded,
                    onPressed: () => context.go('/social'),
                  ),
                )
              else
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount:
                        (onlineFriends.isNotEmpty ? onlineFriends : friends)
                            .length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, idx) {
                      final f = (onlineFriends.isNotEmpty
                          ? onlineFriends
                          : friends)[idx];
                      return SizedBox(
                        width: 112,
                        child: SketchCard(
                          padding: const EdgeInsets.all(10),
                          onTap: () => context.go('/social'),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              NotebookAvatar(
                                avatarId: f.avatarId,
                                avatarUrl: f.avatarUrl,
                                size: 38,
                                online: f.online,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                f.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 24),

              // Daily Challenges + Leaderboard Preview + Recent Matches
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 860;
                  final profileRepo = ref.read(profileRepositoryProvider);
                  final dailyCard = _DailyChallengesCard(
                    challenges: challenges,
                    // Only offer claiming when the repository actually
                    // supports it. In the Spark architecture claiming is
                    // stubbed out, so the button stays hidden (badge shown)
                    // instead of leading to an UnsupportedError.
                    canClaimOnline:
                        authUser != null &&
                        fb.initialized &&
                        AppConfig.useCloudFunctions &&
                        (profileRepo?.supportsDailyChallengeClaim ?? false),
                    onClaim: (id) async {
                      final repo = ref.read(profileRepositoryProvider);
                      if (repo == null || !repo.supportsDailyChallengeClaim) {
                        return;
                      }
                      try {
                        await repo.claimDailyChallenge(id);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Daily challenge XP claimed!'),
                            ),
                          );
                        }
                      } on UnsupportedError {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Daily challenge claims are unavailable right now.',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Could not claim: $e')),
                          );
                        }
                      }
                    },
                  );

                  final leaderboardCard = _LeaderboardPreviewCard(
                    entries: leaderboard,
                    onSeeAll: () => context.go('/leaderboards'),
                  );

                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: dailyCard),
                        const SizedBox(width: 16),
                        Expanded(child: leaderboardCard),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      dailyCard,
                      const SizedBox(height: 16),
                      leaderboardCard,
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),

              NotebookSectionHeader(
                title: 'Recent Matches',
                accentColor: colors.accentPurple,
                trailing: TextButton(
                  onPressed: () => context.go('/profile'),
                  child: const Text('History'),
                ),
              ),
              const SizedBox(height: 10),
              if (recentMatches.isEmpty)
                const EmptyNotebookState(
                  icon: Icons.history_rounded,
                  title: 'Your match log is fresh',
                  subtitle:
                      'Play solo against AI, pass-and-play, or challenge a friend online.',
                )
              else
                ...recentMatches.map(
                  (m) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _RecentMatchPreviewTile(
                      match: m,
                      myUid: profile?.uid ?? authUser?.uid ?? '',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showJoinByCodeDialog(BuildContext context) async {
    final codeCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Join Private Room'),
        content: TextField(
          controller: codeCtrl,
          textCapitalization: TextCapitalization.characters,
          maxLength: 8,
          decoration: const InputDecoration(
            labelText: 'Room Code',
            hintText: 'e.g. AB12CD',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final code = codeCtrl.text.trim().toUpperCase();
              if (code.length < 4) return;
              Navigator.pop(ctx);
              context.push('/join-room?code=$code');
            },
            child: const Text('Join'),
          ),
        ],
      ),
    );
    codeCtrl.dispose();
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({
    required this.greeting,
    required this.username,
    required this.profile,
    required this.unreadNotifs,
    required this.isLocalMode,
    required this.usingEmulator,
    required this.onJoinRoom,
  });

  final String greeting;
  final String username;
  final PlayerProfile? profile;
  final int unreadNotifs;
  final bool isLocalMode;
  final bool usingEmulator;
  final VoidCallback onJoinRoom;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return Row(
      children: [
        GestureDetector(
          onTap: () => context.go('/profile'),
          child: NotebookAvatar(
            avatarId: profile?.avatarId ?? 'pen',
            avatarUrl: profile?.avatarUrl,
            size: 48,
            online: profile != null ? true : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$greeting, $username!',
                style: NotebookTheme.handwritten(
                  fontSize: 27,
                  color: colors.ink,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (profile != null)
                    NotebookBadge(
                      label: 'Lvl ${profile!.level} • ${profile!.xp} XP',
                      color: colors.accentAmber,
                      icon: Icons.star_rounded,
                    ),
                  if (isLocalMode)
                    NotebookBadge(
                      label: 'Local Mode',
                      color: colors.accentGreen,
                    ),
                  if (usingEmulator)
                    NotebookBadge(
                      label: 'Emulator',
                      color: colors.accentPurple,
                    ),
                ],
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Join room by code',
          visualDensity: VisualDensity.compact,
          onPressed: onJoinRoom,
          icon: const Icon(Icons.key_rounded),
        ),
        Stack(
          children: [
            IconButton(
              tooltip: 'Notifications & Social',
              visualDensity: VisualDensity.compact,
              onPressed: () => context.go('/social'),
              icon: const Icon(Icons.notifications_none_rounded),
            ),
            if (unreadNotifs > 0)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: colors.accentCoral,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$unreadNotifs',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
        IconButton(
          tooltip: 'Settings',
          visualDensity: VisualDensity.compact,
          onPressed: () => context.push('/settings'),
          icon: const Icon(Icons.settings_outlined),
        ),
      ],
    );
  }
}

class _FeaturedGameBanner extends StatelessWidget {
  const _FeaturedGameBanner({
    required this.game,
    required this.onPlay,
    required this.onRules,
  });

  final GameCatalogEntry game;
  final VoidCallback onPlay;
  final VoidCallback onRules;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      backgroundColor: game.accentColor.withValues(alpha: 0.11),
      borderColor: game.accentColor,
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NotebookBadge(
                  label: 'Featured Game',
                  color: game.accentColor,
                  icon: Icons.auto_awesome_rounded,
                ),
                const SizedBox(height: 8),
                Text(
                  game.shortTitle,
                  style: NotebookTheme.handwritten(
                    fontSize: 30,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  game.description,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    InkButton(
                      label: 'Play Now',
                      icon: Icons.play_arrow_rounded,
                      color: game.accentColor,
                      onPressed: onPlay,
                    ),
                    InkButton(
                      label: 'Rules & Tutorial',
                      icon: Icons.menu_book_outlined,
                      outlined: true,
                      color: game.accentColor,
                      onPressed: onRules,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (MediaQuery.sizeOf(context).width > 540) ...[
            const SizedBox(width: 16),
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: colors.paperCard,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: game.accentColor, width: 2),
              ),
              child: Icon(game.icon, size: 50, color: game.accentColor),
            ),
          ],
        ],
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.entry});

  final GameCatalogEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      onTap: () => context.push('/games/${entry.type.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: entry.accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: entry.accentColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Icon(entry.icon, color: entry.accentColor, size: 26),
              ),
              const Spacer(),
              NotebookBadge(
                label: entry.estimatedMinutes,
                color: colors.inkMuted,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            entry.shortTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NotebookTheme.handwritten(fontSize: 23, color: colors.ink),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Text(
              entry.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          Row(
            children: [
              Text(
                entry.playersLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.inkMuted,
                ),
              ),
              const Spacer(),
              Text(
                'Open →',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: entry.accentColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ContinueMatchCard extends StatelessWidget {
  const _ContinueMatchCard({required this.match});
  final MatchSummary match;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(GameType.fromId(match.gameType));
    return SketchCard(
      borderColor: colors.accentGreen,
      onTap: () => context.push('/room/${match.roomId}'),
      child: Row(
        children: [
          Icon(entry.icon, color: entry.accentColor, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entry.shortTitle} — Active Match',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  'Tap to reconnect to your game',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          InkButton(
            label: 'Resume',
            color: colors.accentGreen,
            onPressed: () => context.push('/room/${match.roomId}'),
          ),
        ],
      ),
    );
  }
}

class _DailyChallengesCard extends StatelessWidget {
  const _DailyChallengesCard({
    required this.challenges,
    required this.canClaimOnline,
    required this.onClaim,
  });

  final List<DailyChallengeItem> challenges;
  final bool canClaimOnline;
  final Future<void> Function(String id) onClaim;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const NotebookSectionHeader(title: 'Daily Challenges'),
          const SizedBox(height: 12),
          if (challenges.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Sign in with Firebase connected to track and claim today’s daily challenges.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else
            ...challenges.map((c) {
              final pct = (c.progress / c.target).clamp(0.0, 1.0);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.title,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (c.claimed)
                          NotebookBadge(
                            label: 'Claimed',
                            color: colors.accentGreen,
                          )
                        else if (c.completed && canClaimOnline)
                          TextButton(
                            onPressed: () => onClaim(c.id),
                            child: Text('Claim +${c.xpReward} XP'),
                          )
                        else
                          NotebookBadge(
                            label: '+${c.xpReward} XP',
                            color: colors.accentAmber,
                          ),
                      ],
                    ),
                    Text(
                      '${c.description} (${c.progress}/${c.target})',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: pct,
                        minHeight: 7,
                        backgroundColor: colors.paperAlt,
                        color: colors.accentBlue,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _LeaderboardPreviewCard extends StatelessWidget {
  const _LeaderboardPreviewCard({
    required this.entries,
    required this.onSeeAll,
  });

  final List<LeaderboardEntry> entries;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NotebookSectionHeader(
            title: 'Top Scholars',
            accentColor: colors.accentPurple,
            trailing: TextButton(
              onPressed: onSeeAll,
              child: const Text('Full Board'),
            ),
          ),
          const SizedBox(height: 10),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Complete online matches to climb the Old School leaderboard!',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else
            ...entries.asMap().entries.map((item) {
              final rank = item.key + 1;
              final e = item.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text(
                        '#$rank',
                        style: NotebookTheme.handwritten(
                          fontSize: 20,
                          color: rank == 1
                              ? colors.accentAmber
                              : colors.inkMuted,
                        ),
                      ),
                    ),
                    NotebookAvatar(
                      avatarId: e.avatarId,
                      avatarUrl: e.avatarUrl,
                      size: 34,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        e.username,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${e.xp} XP',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.accentBlue,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _RecentMatchPreviewTile extends StatelessWidget {
  const _RecentMatchPreviewTile({required this.match, required this.myUid});
  final MatchSummary match;
  final String myUid;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(GameType.fromId(match.gameType));
    final won = match.winnerUid == myUid;
    final label = match.isDraw ? 'Draw' : (won ? 'Won' : 'Lost');
    final tint = match.isDraw
        ? colors.accentAmber
        : (won ? colors.accentGreen : colors.accentCoral);

    return SketchCard(
      child: Row(
        children: [
          Icon(entry.icon, color: entry.accentColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              entry.shortTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          NotebookBadge(label: label, color: tint),
        ],
      ),
    );
  }
}
