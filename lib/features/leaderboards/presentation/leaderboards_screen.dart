import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/leaderboards/data/leaderboard_repository.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';

class LeaderboardsScreen extends ConsumerStatefulWidget {
  const LeaderboardsScreen({super.key});

  @override
  ConsumerState<LeaderboardsScreen> createState() => _LeaderboardsScreenState();
}

class _LeaderboardsScreenState extends ConsumerState<LeaderboardsScreen> {
  String _selectedGame = 'overall';
  bool _friendsOnly = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final repo = ref.watch(leaderboardRepositoryProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final friends = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final friendUidSet = {
      ...friends.map((f) => f.uid),
      if (user != null) user.uid,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Old School Leaderboards')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.public_rounded),
                      label: Text('Global'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.people_rounded),
                      label: Text('Friends'),
                    ),
                  ],
                  selected: {_friendsOnly},
                  onSelectionChanged: (v) =>
                      setState(() => _friendsOnly = v.first),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: const Text('Overall'),
                          selected: _selectedGame == 'overall',
                          onSelected: (_) =>
                              setState(() => _selectedGame = 'overall'),
                        ),
                      ),
                      ...GameCatalog.all.map((g) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(g.shortTitle),
                              selected: _selectedGame == g.type.id,
                              onSelected: (_) =>
                                  setState(() => _selectedGame = g.type.id),
                            ),
                          )),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: repo == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: EmptyNotebookState(
                        icon: Icons.cloud_off_rounded,
                        title: 'Firebase Required for Leaderboards',
                        subtitle:
                            'Configure Firebase or run the Emulator Suite to view global and friends rankings.',
                      ),
                    ),
                  )
                : StreamBuilder<List<LeaderboardEntry>>(
                    stream: repo.watchTopEntries(gameType: _selectedGame),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const LoadingNotebook();
                      }
                      var entries = snap.data ?? const [];
                      if (_friendsOnly) {
                        entries = entries
                            .where((e) => friendUidSet.contains(e.uid))
                            .toList();
                      }
                      if (entries.isEmpty) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: EmptyNotebookState(
                              icon: Icons.emoji_events_outlined,
                              title: 'No rankings yet',
                              subtitle:
                                  'Complete online matches to claim the #1 spot!',
                            ),
                          ),
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final e = entries[i];
                          final rank = i + 1;
                          final isMe = e.uid == user?.uid;
                          return SketchCard(
                            borderColor: isMe
                                ? colors.accentBlue
                                : (rank <= 3
                                    ? colors.accentAmber
                                    : colors.borderSketch),
                            backgroundColor: isMe
                                ? colors.accentBlue.withValues(alpha: 0.08)
                                : colors.paperCard,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 34,
                                  child: Text(
                                    '#$rank',
                                    style: NotebookTheme.handwritten(
                                      fontSize: 22,
                                      color: rank == 1
                                          ? colors.accentAmber
                                          : colors.inkMuted,
                                    ),
                                  ),
                                ),
                                NotebookAvatar(
                                  avatarId: e.avatarId,
                                  avatarUrl: e.avatarUrl,
                                  size: 40,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e.username,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800),
                                      ),
                                      Text(
                                        '${e.wins}W • ${e.losses}L • ${e.draws}D (${e.winRate.toStringAsFixed(0)}%)',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${e.xp} XP',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: colors.accentBlue,
                                      ),
                                    ),
                                    Text(
                                      'Lvl ${e.level}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
