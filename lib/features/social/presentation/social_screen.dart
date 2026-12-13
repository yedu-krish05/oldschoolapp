import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';

class SocialScreen extends ConsumerStatefulWidget {
  const SocialScreen({super.key});

  @override
  ConsumerState<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends ConsumerState<SocialScreen> {
  final _searchCtrl = TextEditingController();
  List<PlayerProfile> _searchResults = const [];
  bool _searching = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final repo = ref.read(socialRepositoryProvider);
    if (repo == null) return;
    setState(() => _searching = true);
    try {
      final res = await repo.searchUsers(_searchCtrl.text);
      if (mounted) setState(() => _searchResults = res);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _challengeFriend(PlayerProfile friend) async {
    final mp = ref.read(multiplayerRepositoryProvider);
    final social = ref.read(socialRepositoryProvider);
    if (mp == null || social == null) return;

    final chosen = await showDialog<GameType>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Challenge ${friend.username}'),
        children: GameCatalog.all
            .map(
              (g) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, g.type),
                child: Row(
                  children: [
                    Icon(g.icon, color: g.accentColor),
                    const SizedBox(width: 12),
                    Expanded(child: Text(g.shortTitle)),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (chosen == null || !mounted) return;

    try {
      final created = await mp.createRoom(
        gameType: chosen,
        isPrivate: true,
        config: const {},
      );
      await social.inviteFriendToRoom(
        friendUid: friend.uid,
        roomId: created.roomId,
        roomCode: created.roomCode,
        gameType: chosen.id,
      );
      if (mounted) context.push('/room/${created.roomId}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send challenge: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final user = ref.watch(authStateProvider).valueOrNull;
    final social = ref.watch(socialRepositoryProvider);

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Old School Social')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: EmptyNotebookState(
              icon: Icons.people_outline_rounded,
              title: 'Sign in for Old School Social',
              subtitle:
                  'Add friends, view online status, send room invites, and chat.',
              action: InkButton(
                label: 'Sign In',
                icon: Icons.login_rounded,
                onPressed: () {
                  ref.read(localOnlyModeProvider.notifier).state = false;
                  context.go('/auth');
                },
              ),
            ),
          ),
        ),
      );
    }

    if (social == null) {
      // Signed in, but social features are disabled in this build (Spark:
      // Cloud Functions off). Show an unavailable state instead of
      // force-unwrapping the provider or querying denied collections.
      return Scaffold(
        appBar: AppBar(title: const Text('Old School Social')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: EmptyNotebookState(
              icon: Icons.people_outline_rounded,
              title: 'Old School Social Unavailable',
              subtitle:
                  'Online friends, invites, and chat are disabled in this '
                  'offline-first Spark build. Play Solo vs AI, Pass & Play, '
                  'or Local Wi-Fi (LAN) instead.',
            ),
          ),
        ),
      );
    }

    final friends = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final incoming =
        ref.watch(incomingFriendRequestsProvider).valueOrNull ?? const [];
    final outgoing =
        ref.watch(outgoingFriendRequestsProvider).valueOrNull ?? const [];
    final notifications =
        ref.watch(notificationsProvider).valueOrNull ?? const [];
    final privData = ref.watch(currentPrivateDataProvider).valueOrNull ?? const {};
    final blockedUids = Set<String>.from(privData['blockedUids'] ?? const []);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Old School Social'),
          bottom: TabBar(
            tabs: [
              Tab(text: 'Friends (${friends.length})'),
              Tab(text: 'Requests (${incoming.length})'),
              const Tab(text: 'Find & Invites'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Friends
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (friends.isEmpty)
                  const EmptyNotebookState(
                    icon: Icons.group_add_outlined,
                    title: 'No friends yet',
                    subtitle:
                        'Use "Find & Invites" to search by username or NB-code.',
                  )
                else
                  ...friends.map((f) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SketchCard(
                          child: Row(
                            children: [
                              NotebookAvatar(
                                avatarId: f.avatarId,
                                avatarUrl: f.avatarUrl,
                                online: f.online,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      f.username,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      '${f.online ? "Online" : "Offline"} • Lvl ${f.level}',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _challengeFriend(f),
                                icon: const Icon(Icons.sports_esports_outlined,
                                    size: 18),
                                label: const Text('Challenge'),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (val) async {
                                  if (val == 'remove') {
                                    await social.removeFriend(f.uid);
                                  } else if (val == 'block') {
                                    await social.blockUser(f.uid);
                                    await social.removeFriend(f.uid);
                                  } else if (val == 'report') {
                                    await social.reportUser(
                                      reportedUid: f.uid,
                                      reason: 'profile_or_conduct',
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                            content: Text('User reported.')),
                                      );
                                    }
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                      value: 'remove',
                                      child: Text('Remove Friend')),
                                  PopupMenuItem(
                                      value: 'block', child: Text('Block User')),
                                  PopupMenuItem(
                                      value: 'report',
                                      child: Text('Report User')),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )),
              ],
            ),

            // Tab 2: Incoming & Outgoing Friend Requests
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const NotebookSectionHeader(title: 'Incoming Requests'),
                const SizedBox(height: 10),
                if (incoming.isEmpty)
                  const EmptyNotebookState(
                    icon: Icons.mark_email_read_outlined,
                    title: 'No incoming requests',
                    subtitle: 'Friend requests from other players appear here.',
                  )
                else
                  ...incoming.map((req) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SketchCard(
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      req.fromUsername,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800),
                                    ),
                                    const Text('Wants to add you as a friend'),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Decline',
                                icon: Icon(Icons.close_rounded,
                                    color: colors.accentCoral),
                                onPressed: () => social.respondFriendRequest(
                                  requestId: req.id,
                                  accept: false,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Accept',
                                icon: Icon(Icons.check_circle_rounded,
                                    color: colors.accentGreen),
                                onPressed: () => social.respondFriendRequest(
                                  requestId: req.id,
                                  accept: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )),
                if (outgoing.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const NotebookSectionHeader(title: 'Sent Requests'),
                  const SizedBox(height: 10),
                  ...outgoing.map((req) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SketchCard(
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Pending: ${req.toUsername}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                              TextButton(
                                onPressed: () => social.respondFriendRequest(
                                  requestId: req.id,
                                  accept: false,
                                ),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ),
                      )),
                ],
              ],
            ),

            // Tab 3: Find Users, Room Invites & Privacy Controls
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Find Players',
                        style: NotebookTheme.handwritten(
                            fontSize: 22, color: colors.ink),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Username or NB-XXXXXX code',
                              ),
                              onSubmitted: (_) => _search(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            onPressed: _searching ? null : _search,
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ..._searchResults
                          .where((p) =>
                              p.uid != user.uid && !blockedUids.contains(p.uid))
                          .map((p) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: NotebookAvatar(
                                  avatarId: p.avatarId,
                                  avatarUrl: p.avatarUrl,
                                  size: 38,
                                ),
                                title: Text(p.username),
                                subtitle: Text(p.friendCode),
                                trailing: TextButton(
                                  onPressed: () async {
                                    try {
                                      await social.sendFriendRequest(p.uid);
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                              content: Text(
                                                  'Request sent to ${p.username}!')),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(content: Text('$e')),
                                        );
                                      }
                                    }
                                  },
                                  child: const Text('Add'),
                                ),
                              )),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const NotebookSectionHeader(title: 'Notifications & Invites'),
                const SizedBox(height: 10),
                if (notifications.isEmpty)
                  const EmptyNotebookState(
                    icon: Icons.notifications_none_rounded,
                    title: 'All caught up',
                    subtitle: 'Room invites and match alerts will appear here.',
                  )
                else
                  ...notifications.map((n) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SketchCard(
                          backgroundColor: n.read
                              ? colors.paperCard
                              : colors.accentBlue.withValues(alpha: 0.08),
                          onTap: () async {
                            await social.markNotificationRead(user.uid, n.id);
                            if (n.type == 'room_invite' ||
                                n.type == 'match_found') {
                              final roomId = n.data['roomId'] as String?;
                              if (roomId != null && context.mounted) {
                                context.push('/room/$roomId');
                              }
                            }
                          },
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              n.type == 'room_invite'
                                  ? Icons.sports_esports_rounded
                                  : Icons.notifications_active_outlined,
                              color: colors.accentBlue,
                            ),
                            title: Text(n.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                            subtitle: Text(n.body),
                            trailing: (n.type == 'room_invite' ||
                                    n.type == 'match_found')
                                ? const Text('Join →')
                                : null,
                          ),
                        ),
                      )),
                if (blockedUids.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const NotebookSectionHeader(title: 'Blocked Players'),
                  const SizedBox(height: 10),
                  ...blockedUids.map((bUid) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SketchCard(
                          child: Row(
                            children: [
                              const Icon(Icons.block_rounded, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Blocked account ($bUid)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    social.blockUser(bUid, block: false),
                                child: const Text('Unblock'),
                              ),
                            ],
                          ),
                        ),
                      )),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
