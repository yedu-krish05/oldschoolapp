import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notebookColors;
    final user = ref.watch(authStateProvider).valueOrNull;
    final cloudRepo = ref.watch(profileRepositoryProvider);
    final useCloud = user != null && cloudRepo != null;
    final profileAsync = ref.watch(currentProfileProvider);
    final allLocalProfiles =
        ref.watch(allLocalProfilesProvider).valueOrNull ?? const [];
    final unlocked = ref.watch(unlockedAchievementsProvider).valueOrNull ?? {};
    final matches = ref.watch(userMatchesProvider).valueOrNull ?? const [];

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: const Text('Notebook Profile'),
          actions: [
            if (!useCloud)
              IconButton(
                tooltip: 'New Local Profile',
                icon: const Icon(Icons.person_add_alt_1_outlined),
                onPressed: () => _openCreateDialog(context, ref),
              ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => context.push('/settings'),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          sliver: SliverList.list(
            children: [
              profileAsync.when(
                loading: () => const LoadingNotebook(),
                error: (e, _) => SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Could not load local profile: $e'),
                      const SizedBox(height: 10),
                      InkButton(
                        label: 'Retry',
                        onPressed: () => ref.invalidate(currentProfileProvider),
                      ),
                    ],
                  ),
                ),
                data: (profile) {
                  if (profile == null) {
                    return EmptyNotebookState(
                      icon: Icons.person_outline_rounded,
                      title: 'No Profile Selected',
                      subtitle: 'Create a local notebook profile to save stats.',
                      action: InkButton(
                        label: 'Create Profile',
                        icon: Icons.person_add_alt_1_rounded,
                        onPressed: () => _openCreateDialog(context, ref),
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ProfileHeaderCard(
                        profile: profile,
                        onEdit: () => _openEditDialog(
                          context,
                          ref,
                          profile,
                          useCloud: useCloud,
                        ),
                      ),
                      if (!useCloud) ...[
                        const SizedBox(height: 14),
                        SketchCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Local Profiles (${allLocalProfiles.length})',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TextButton.icon(
                                          onPressed: () =>
                                              _openCreateDialog(context, ref),
                                          icon: const Icon(Icons.add_rounded,
                                              size: 18),
                                          label: const Text('New'),
                                        ),
                                        TextButton.icon(
                                          onPressed: () =>
                                              _confirmDeleteProfile(
                                            context,
                                            ref,
                                            profile,
                                          ),
                                          icon: Icon(
                                              Icons.delete_outline_rounded,
                                              size: 18,
                                              color: colors.accentCoral),
                                          label: Text(
                                            'Delete',
                                            style: TextStyle(
                                                color: colors.accentCoral),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (allLocalProfiles.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: allLocalProfiles.map((p) {
                                    final selected = p.uid == profile.uid;
                                    return ChoiceChip(
                                      avatar: NotebookAvatar(
                                        avatarId: p.avatarId,
                                        size: 24,
                                      ),
                                      label: Text(p.username),
                                      selected: selected,
                                      onSelected: selected
                                          ? null
                                          : (_) async {
                                              try {
                                                await ref
                                                    .read(
                                                        localProfileRepositoryProvider)
                                                    .switchProfile(p.uid);
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                        content: Text('$e')),
                                                  );
                                                }
                                              }
                                            },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              const NotebookSectionHeader(title: 'Player Statistics'),
              const SizedBox(height: 12),
              profileAsync.maybeWhen(
                data: (profile) => _StatsGrid(
                  stats: profile?.stats ?? const PlayerStats(),
                ),
                orElse: () => const SizedBox.shrink(),
              ),
              const SizedBox(height: 22),
              const NotebookSectionHeader(title: 'Achievements'),
              const SizedBox(height: 12),
              _AchievementsWrap(unlockedIds: unlocked),
              const SizedBox(height: 22),
              const NotebookSectionHeader(title: 'Match History'),
              const SizedBox(height: 12),
              if (matches.isEmpty)
                const EmptyNotebookState(
                  icon: Icons.history_edu_rounded,
                  title: 'No matches recorded yet',
                  subtitle:
                      'Complete solo, pass-and-play, or LAN Wi-Fi matches to save your results, opponents, and scores here.',
                )
              else
                ...matches.map((m) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MatchHistoryTile(
                        match: m,
                        myUid: profileAsync.valueOrNull?.uid ?? '',
                      ),
                    )),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openCreateDialog(BuildContext context, WidgetRef ref) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _CreateProfileDialog(),
    );
  }

  Future<void> _confirmDeleteProfile(
    BuildContext context,
    WidgetRef ref,
    PlayerProfile profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Local Profile?'),
        content: Text(
          'Delete "${profile.username}" and its local stats/match history? If no profiles remain, a fresh Scholar profile will be created.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await ref
            .read(localProfileRepositoryProvider)
            .deleteProfile(profile.uid);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('$e')));
        }
      }
    }
  }

  Future<void> _openEditDialog(
    BuildContext context,
    WidgetRef ref,
    PlayerProfile profile, {
    required bool useCloud,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EditProfileDialog(
        profile: profile,
        useCloud: useCloud,
      ),
    );
  }
}

class _CreateProfileDialog extends ConsumerStatefulWidget {
  const _CreateProfileDialog();

  @override
  ConsumerState<_CreateProfileDialog> createState() =>
      _CreateProfileDialogState();
}

class _CreateProfileDialogState extends ConsumerState<_CreateProfileDialog> {
  final _nameCtrl = TextEditingController();
  String _selectedAvatar = AvatarPreset.all.first.id;
  String? _errorText;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Local Profile'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              maxLength: 24,
              decoration: InputDecoration(
                labelText: 'Player Name',
                hintText: 'e.g. Alex',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Choose Sketch Avatar',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AvatarPreset.all.map((preset) {
                final selected = _selectedAvatar == preset.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => setState(() => _selectedAvatar = preset.id),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: NotebookAvatar(avatarId: preset.id, size: 44),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await ref.read(localProfileRepositoryProvider).createProfile(
                    username: _nameCtrl.text,
                    avatarId: _selectedAvatar,
                  );
              if (context.mounted) Navigator.pop(context);
            } catch (e) {
              if (mounted) setState(() => _errorText = e.toString());
            }
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _EditProfileDialog extends ConsumerStatefulWidget {
  const _EditProfileDialog({
    required this.profile,
    required this.useCloud,
  });

  final PlayerProfile profile;
  final bool useCloud;

  @override
  ConsumerState<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends ConsumerState<_EditProfileDialog> {
  late final TextEditingController _nameCtrl;
  late String _selectedAvatar;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.profile.username);
    _selectedAvatar = widget.profile.avatarId;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Notebook Profile'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              maxLength: 24,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 10),
            const Text(
              'Choose Sketch Avatar',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AvatarPreset.all.map((preset) {
                final selected = _selectedAvatar == preset.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => setState(() => _selectedAvatar = preset.id),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: NotebookAvatar(avatarId: preset.id, size: 44),
                  ),
                );
              }).toList(),
            ),
            if (widget.useCloud) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _uploading
                    ? null
                    : () async {
                        final picker = ImagePicker();
                        final picked = await picker.pickImage(
                          source: ImageSource.gallery,
                          maxWidth: 512,
                          imageQuality: 80,
                        );
                        if (picked == null) return;
                        setState(() => _uploading = true);
                        try {
                          final bytes = await picked.readAsBytes();
                          await ref
                              .read(profileRepositoryProvider)
                              ?.uploadAvatarBytes(widget.profile.uid, bytes);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Profile photo uploaded!')),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Upload failed: $e')),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _uploading = false);
                        }
                      },
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_rounded),
                label: const Text('Upload Custom Avatar'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              if (widget.useCloud) {
                await ref.read(profileRepositoryProvider)?.updateProfile(
                      uid: widget.profile.uid,
                      username: _nameCtrl.text,
                      avatarId: _selectedAvatar,
                    );
              } else {
                await ref.read(localProfileRepositoryProvider).updateProfile(
                      uid: widget.profile.uid,
                      username: _nameCtrl.text,
                      avatarId: _selectedAvatar,
                    );
              }
              if (context.mounted) Navigator.pop(context);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('$e')),
                );
              }
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({required this.profile, required this.onEdit});

  final PlayerProfile profile;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            children: [
              NotebookAvatar(
                avatarId: profile.avatarId,
                avatarUrl: profile.avatarUrl,
                size: 68,
                online: profile.online,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            profile.username,
                            style: NotebookTheme.handwritten(
                              fontSize: 28,
                              color: colors.ink,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (profile.isGuest) ...[
                          const SizedBox(width: 8),
                          const NotebookBadge(label: 'Guest'),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: profile.friendCode));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content:
                                Text('Copied friend code: ${profile.friendCode}'),
                          ),
                        );
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              profile.friendCode,
                              overflow: TextOverflow.ellipsis,
                              style: NotebookTheme.mono(
                                fontSize: 13,
                                color: colors.accentBlue,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.copy_rounded,
                              size: 14, color: colors.accentBlue),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit profile',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_note_rounded, size: 28),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                NotebookBadge(
                  label: 'Level ${profile.level}',
                  icon: Icons.star_rounded,
                  color: colors.accentAmber,
                ),
                Text(
                  '${profile.xp} / ${profile.xpForNextLevel} XP',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: profile.levelProgress,
              minHeight: 10,
              backgroundColor: colors.paperAlt,
              color: colors.accentAmber,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.stats});
  final PlayerStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _StatPill('Played', '${stats.gamesPlayed}', colors.accentBlue),
        _StatPill('Wins', '${stats.wins}', colors.accentGreen),
        _StatPill('Losses', '${stats.losses}', colors.accentCoral),
        _StatPill('Draws', '${stats.draws}', colors.accentAmber),
        _StatPill(
          'Win Rate',
          '${stats.winRate.toStringAsFixed(0)}%',
          colors.accentPurple,
        ),
      ],
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: SketchCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          children: [
            Text(
              value,
              style: NotebookTheme.handwritten(fontSize: 26, color: color),
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _AchievementsWrap extends StatelessWidget {
  const _AchievementsWrap({required this.unlockedIds});
  final Set<String> unlockedIds;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: AchievementDefinition.catalog.map((ach) {
        final isUnlocked = unlockedIds.contains(ach.id);
        return SizedBox(
          width: 240,
          child: SketchCard(
            backgroundColor:
                isUnlocked ? colors.paperCard : colors.paperAlt.withValues(alpha: 0.6),
            borderColor:
                isUnlocked ? colors.accentAmber : colors.borderSketch.withValues(alpha: 0.4),
            child: Row(
              children: [
                Icon(
                  isUnlocked
                      ? Icons.workspace_premium_rounded
                      : Icons.lock_outline_rounded,
                  color: isUnlocked ? colors.accentAmber : colors.inkMuted,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ach.title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        ach.description,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _MatchHistoryTile extends StatelessWidget {
  const _MatchHistoryTile({required this.match, required this.myUid});

  final MatchSummary match;
  final String myUid;

  static String _formatModeLabel(String mode) {
    switch (mode.trim()) {
      case 'pass_and_play':
      case 'local_pass_play':
        return 'Pass & Play';
      case 'solo_ai':
      case 'local_ai':
        return 'Solo vs AI';
      case 'lan_host':
        return 'LAN Host';
      case 'lan_client':
        return 'LAN Client';
      case 'online_private':
        return 'Private Room';
      case 'online_public':
        return 'Public Match';
      default:
        return 'Local Match';
    }
  }

  static String _resolveOpponentName(MatchSummary match, String myUid) {
    final direct = match.playerNames['opponent']?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final others = match.playerNames.entries
        .where((e) => e.key != myUid && e.value.trim().isNotEmpty)
        .map((e) => e.value.trim())
        .toList();
    if (others.isNotEmpty) return others.join(', ');
    return 'Opponent';
  }

  static String? _resolveScoreText(MatchSummary match, String myUid) {
    if (match.scores.isEmpty) return null;
    int? myScore = myUid.isNotEmpty ? match.scores[myUid] : null;
    int? oppScore = match.scores['opponent'];

    if (myScore == null) {
      for (final e in match.scores.entries) {
        if (e.key != 'opponent') {
          myScore = e.value;
          break;
        }
      }
    }
    if (oppScore == null) {
      for (final e in match.scores.entries) {
        if (e.key != myUid) {
          oppScore = e.value;
          break;
        }
      }
    }
    if (myScore == null || oppScore == null) return null;

    const scoredGames = {'sos', 'dots_and_boxes', 'npat'};
    final supportsNumericScore =
        scoredGames.contains(match.gameType) || myScore > 1 || oppScore > 1;
    if (!supportsNumericScore) return null;

    return 'Score: $myScore – $oppScore';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(GameType.fromId(match.gameType));
    final won = myUid.isNotEmpty && match.winnerUid == myUid;
    final outcomeLabel = match.status == 'active'
        ? 'In Progress'
        : match.isDraw
            ? 'Draw'
            : won
                ? 'Victory'
                : 'Defeat';
    final outcomeColor = match.status == 'active'
        ? colors.accentBlue
        : match.isDraw
            ? colors.accentAmber
            : won
                ? colors.accentGreen
                : colors.accentCoral;

    final opponentName = _resolveOpponentName(match, myUid);
    final modeLabel = _formatModeLabel(match.mode);
    final scoreText = _resolveScoreText(match, myUid);
    final timestamp = match.completedAt ?? match.createdAt;
    final dateText = timestamp != null
        ? DateFormat.yMMMd().add_jm().format(timestamp)
        : 'Recent match';

    return SketchCard(
      onTap: match.status == 'active' && match.roomId.isNotEmpty
          ? () => context.push('/room/${match.roomId}')
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: entry.accentColor.withValues(alpha: 0.16),
            child: Icon(entry.icon, color: entry.accentColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.shortTitle,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  'vs $opponentName • $modeLabel',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                if (scoreText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    scoreText,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  dateText,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          NotebookBadge(label: outcomeLabel, color: outcomeColor),
        ],
      ),
    );
  }
}
