import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/battleship/presentation/battleship_screen.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/domain/dots_and_boxes_engine.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/hangman/domain/hangman_engine.dart';
import 'package:the_notebook_club/features/games/hangman/presentation/hangman_screen.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';
import 'package:the_notebook_club/features/games/npat/presentation/npat_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/sos/domain/sos_engine.dart';
import 'package:the_notebook_club/features/games/sos/presentation/sos_screen.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/domain/tic_tac_toe_engine.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/multiplayer/domain/online_room.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';

class OnlineRoomScreen extends ConsumerStatefulWidget {
  const OnlineRoomScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<OnlineRoomScreen> createState() => _OnlineRoomScreenState();
}

class _OnlineRoomScreenState extends ConsumerState<OnlineRoomScreen> {
  StreamSubscription<DatabaseEvent>? _presenceSub;
  String _sosLetter = 'S';
  bool _submitting = false;

  // Hangman challenge setup controllers
  final _hmWordCtrl = TextEditingController();
  final _hmHintCtrl = TextEditingController();

  // NPAT controllers & timer
  final Map<String, TextEditingController> _npatCtrls = {
    for (final c in NpatCategory.values) c.key: TextEditingController(),
  };
  int _npatSecondsLeft = 60;
  int _lastNpatRound = 0;
  Timer? _npatTimer;

  // Chat controller
  final _chatCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final uid = ref.read(authStateProvider).valueOrNull?.uid;
      final repo = ref.read(multiplayerRepositoryProvider);
      if (uid != null && repo != null) {
        _presenceSub = repo.bindPresence(uid: uid, roomId: widget.roomId);
      }
    });
  }

  @override
  void dispose() {
    _presenceSub?.cancel();
    _npatTimer?.cancel();
    _hmWordCtrl.dispose();
    _hmHintCtrl.dispose();
    _chatCtrl.dispose();
    for (final c in _npatCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncNpatTimer(NpatState state) {
    if (state.phase != NpatPhase.answering) {
      _npatTimer?.cancel();
      return;
    }
    if (_lastNpatRound != state.currentRound) {
      _lastNpatRound = state.currentRound;
      for (final c in _npatCtrls.values) {
        c.clear();
      }
      _npatSecondsLeft = state.config.roundSeconds;
      _npatTimer?.cancel();
      _npatTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        if (_npatSecondsLeft <= 1) {
          t.cancel();
          _submitNpat();
        } else {
          setState(() => _npatSecondsLeft--);
        }
      });
    }
  }

  Future<void> _submitNpat() async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    final repo = ref.read(multiplayerRepositoryProvider);
    if (uid == null || repo == null || _submitting) return;
    setState(() => _submitting = true);
    try {
      await repo.submitMove(widget.roomId, {
        'answers': {
          for (final c in NpatCategory.values) c.key: _npatCtrls[c.key]!.text,
        },
      });
    } catch (e) {
      _showErr(e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showErr(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(e.toString())),
    );
  }

  Future<void> _runMove(Future<void> Function() action) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await action();
      ref.read(feedbackServiceProvider).playTap();
    } catch (e) {
      ref.read(feedbackServiceProvider).playError();
      _showErr(e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final user = ref.watch(authStateProvider).valueOrNull;
    final roomAsync = ref.watch(roomStreamProvider(widget.roomId));
    final privData = ref.watch(currentPrivateDataProvider).valueOrNull ?? const {};
    final blockedUids = Set<String>.from(privData['blockedUids'] ?? const []);

    // Automatically follow rematchRoomId if created by either player
    ref.listen(roomStreamProvider(widget.roomId), (prev, next) {
      final prevRematch = prev?.valueOrNull?.rematchRoomId;
      final nextRematch = next.valueOrNull?.rematchRoomId;
      if (prevRematch == null && nextRematch != null && mounted) {
        context.go('/room/$nextRematch');
      }
    });

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Online Match')),
        body: const Center(child: Text('Please sign in to access online rooms.')),
      );
    }

    return roomAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Connecting...')),
        body: const RuledPaperBackground(child: LoadingNotebook()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Room Error')),
        body: RuledPaperBackground(child: Center(child: Text('Error: $e'))),
      ),
      data: (room) {
        if (room == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Room Not Found')),
            body: RuledPaperBackground(
              child: Center(
                child: EmptyNotebookState(
                  icon: Icons.sentiment_dissatisfied_rounded,
                  title: 'Room Expired or Missing',
                  subtitle: 'This room may have closed or expired.',
                  action: InkButton(
                    label: 'Return Home',
                    onPressed: () => context.go('/home'),
                  ),
                ),
              ),
            ),
          );
        }

        final myIdx = room.playerOrder.indexOf(user.uid);
        final entry = GameCatalog.byType(room.gameType);
        final disconnectedOpponents = room.players.values
            .where((p) => p.uid != user.uid && !p.connected)
            .toList();

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.shortTitle),
                Text(
                  'Room ${room.roomCode} • ${room.status.toUpperCase()}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'In-game Chat',
                icon: Badge(
                  isLabelVisible: room.chat.isNotEmpty,
                  label: Text('${room.chat.length}'),
                  child: const Icon(Icons.chat_bubble_outline_rounded),
                ),
                onPressed: () =>
                    _openChatSheet(context, room, user.uid, blockedUids),
              ),
              IconButton(
                tooltip: 'Leave / Forfeit',
                icon: const Icon(Icons.exit_to_app_rounded),
                onPressed: () => _confirmLeave(room),
              ),
            ],
          ),
          body: RuledPaperBackground(
            showMargin: false,
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        if (disconnectedOpponents.isNotEmpty &&
                            room.status != 'finished')
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SketchCard(
                              backgroundColor:
                                  colors.accentAmber.withValues(alpha: 0.14),
                              borderColor: colors.accentAmber,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              child: Row(
                                children: [
                                  Icon(Icons.wifi_off_rounded,
                                      color: colors.accentAmber),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${disconnectedOpponents.first.username} disconnected. Waiting for them to reconnect...',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => _runMove(
                                      () => ref
                                          .read(multiplayerRepositoryProvider)!
                                          .claimDisconnectTimeout(room.roomId),
                                    ),
                                    child: const Text('Claim Timeout'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Expanded(
                          child: _buildRoomBody(context, room, user.uid, myIdx),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRoomBody(
    BuildContext context,
    OnlineRoom room,
    String myUid,
    int myIdx,
  ) {
    final colors = context.notebookColors;
    final repo = ref.read(multiplayerRepositoryProvider)!;

    if (room.status == 'waiting') {
      final me = room.players[myUid];
      final amReady = me?.ready ?? false;
      return SingleChildScrollView(
        child: Column(
          children: [
            SketchCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    'Waiting Room',
                    style: NotebookTheme.handwritten(
                        fontSize: 28, color: colors.ink),
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: room.roomCode));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text('Copied code: ${room.roomCode}')),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(
                        color: colors.accentBlue.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.accentBlue, width: 1.6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            room.roomCode,
                            style: NotebookTheme.mono(
                              fontSize: 22,
                              color: colors.accentBlue,
                              letterSpacing: 4,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Icon(Icons.copy_rounded, color: colors.accentBlue),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...room.playerOrder.map((uid) {
                    final p = room.players[uid];
                    if (p == null) return const SizedBox.shrink();
                    return ListTile(
                      leading: NotebookAvatar(
                        avatarId: p.avatarId,
                        avatarUrl: p.avatarUrl,
                        online: p.connected,
                      ),
                      title: Text(p.username,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                          uid == room.hostUid ? 'Room Host' : 'Challenger'),
                      trailing: NotebookBadge(
                        label: p.ready ? 'Ready' : 'Not Ready',
                        color:
                            p.ready ? colors.accentGreen : colors.inkMuted,
                      ),
                    );
                  }),
                  if (room.playerOrder.length < 2)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Waiting for opponent to join with code ${room.roomCode}...',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      InkButton(
                        label: amReady ? 'Unready' : 'Ready Up',
                        icon: amReady
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: amReady ? colors.accentGreen : colors.accentBlue,
                        onPressed: () =>
                            _runMove(() => repo.setReady(room.roomId, !amReady)),
                      ),
                      InkButton(
                        label: 'Invite Friend',
                        icon: Icons.person_add_alt_1_rounded,
                        outlined: true,
                        onPressed: () => _openInviteDialog(room),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (room.status == 'expired') {
      return Center(
        child: EmptyNotebookState(
          icon: Icons.timer_off_rounded,
          title: 'Room Expired',
          subtitle: 'This room timed out or was cancelled.',
          action: InkButton(
            label: 'Back to Home',
            onPressed: () => context.go('/home'),
          ),
        ),
      );
    }

    // Setup phases for Hangman Friend Challenge & Battleship
    if (room.status == 'setup') {
      if (room.gameType == GameType.hangman) {
        final challengerUid = room.gameState['challengerUid'] as String?;
        if (challengerUid == myUid) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SketchCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Set Secret Hangman Word',
                      style: NotebookTheme.handwritten(
                          fontSize: 26, color: colors.ink),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _hmWordCtrl,
                      obscureText: true,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Secret Word (3–18 letters A–Z)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _hmHintCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Optional Hint',
                      ),
                    ),
                    const SizedBox(height: 14),
                    InkButton(
                      label: 'Lock Word & Start Match',
                      loading: _submitting,
                      onPressed: () => _runMove(() => repo.submitHangmanChallenge(
                            roomId: room.roomId,
                            word: _hmWordCtrl.text,
                            hint: _hmHintCtrl.text,
                          )),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return const LoadingNotebook(
          message: 'Waiting for opponent to choose a secret word...',
        );
      }

      if (room.gameType == GameType.battleship) {
        final readyPlayers =
            List<String>.from(room.gameState['readyPlayers'] ?? const []);
        if (readyPlayers.contains(myUid)) {
          return const LoadingNotebook(
            message: 'Your fleet is locked! Waiting for opponent fleet...',
          );
        }
        final boardSize =
            (room.gameState['boardSize'] as num?)?.toInt() ?? 8;
        final specs = boardSize <= 8
            ? ShipSpec.quickFleet
            : ShipSpec.standardFleet;
        return BattleshipSetupBoard(
          boardSize: boardSize,
          specs: specs,
          onFleetLocked: (ships) =>
              _runMove(() => repo.submitBattleshipFleet(room.roomId, ships)),
        );
      }
    }

    // Active or Finished Game Board
    final playerNames = {
      for (final p in room.players.values) p.uid: p.username,
    };

    Widget board;
    switch (room.gameType) {
      case GameType.ticTacToe:
        final ttt = TicTacToeState.fromJson(room.gameState);
        final myTurn = !ttt.isGameOver && ttt.currentPlayerIndex == myIdx;
        board = Column(
          children: [
            _OnlineTurnBanner(
              room: room,
              myIdx: myIdx,
              isOver: ttt.isGameOver,
              currentTurnIdx: ttt.currentPlayerIndex,
              winnerIdx: ttt.winnerIndex,
              isDraw: ttt.isDraw,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 380, maxHeight: 380),
                  child: TicTacToeBoard(
                    state: ttt,
                    canInteract: myTurn && !_submitting,
                    onCellTap: (idx) => _runMove(
                      () => repo.submitMove(room.roomId, {'cellIndex': idx}),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
        break;

      case GameType.sos:
        final sos = SosState.fromJson(room.gameState);
        final myTurn = !sos.isGameOver && sos.currentPlayerIndex == myIdx;
        board = Column(
          children: [
            _OnlineTurnBanner(
              room: room,
              myIdx: myIdx,
              isOver: sos.isGameOver,
              currentTurnIdx: sos.currentPlayerIndex,
              winnerIdx: sos.winnerIndex,
              isDraw: sos.isDraw,
              scoreText: '${sos.scores[0]} – ${sos.scores[1]}',
            ),
            const SizedBox(height: 12),
            Expanded(
              child: SosBoard(
                state: sos,
                selectedLetter: _sosLetter,
                onSelectLetter: (l) => setState(() => _sosLetter = l),
                canInteract: myTurn && !_submitting,
                onCellTap: (idx) => _runMove(
                  () => repo.submitMove(room.roomId, {
                    'index': idx,
                    'letter': _sosLetter,
                  }),
                ),
              ),
            ),
          ],
        );
        break;

      case GameType.dotsAndBoxes:
        final dab = DotsAndBoxesState.fromJson(room.gameState);
        final myTurn = !dab.isGameOver && dab.currentPlayerIndex == myIdx;
        board = Column(
          children: [
            _OnlineTurnBanner(
              room: room,
              myIdx: myIdx,
              isOver: dab.isGameOver,
              currentTurnIdx: dab.currentPlayerIndex,
              winnerIdx: dab.winnerIndex,
              isDraw: dab.isDraw,
              scoreText: '${dab.scores[0]} – ${dab.scores[1]}',
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 420, maxHeight: 420),
                  child: DotsAndBoxesBoard(
                    state: dab,
                    canInteract: myTurn && !_submitting,
                    onMove: (m) => _runMove(
                      () => repo.submitMove(room.roomId, {
                        'isHorizontal': m.isHorizontal,
                        'row': m.row,
                        'col': m.col,
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
        break;

      case GameType.hangman:
        final hm = HangmanState.fromJson(room.gameState);
        final guesserUid = room.gameState['guesserUid'] as String?;
        final amGuesser = guesserUid == null || guesserUid == myUid;
        board = Column(
          children: [
            NotebookBadge(
              label: amGuesser
                  ? (hm.isGameOver ? 'Match Finished' : 'You are guessing!')
                  : 'Watching opponent guess your word',
              color: colors.accentPurple,
            ),
            const SizedBox(height: 10),
            Expanded(
              child: HangmanBoard(
                state: hm,
                canGuess: amGuesser && !hm.isGameOver && !_submitting,
                onGuess: (letter) => _runMove(
                  () => repo.submitMove(room.roomId, {'letter': letter}),
                ),
              ),
            ),
          ],
        );
        break;

      case GameType.npat:
        final npat = NpatState.fromJson(room.gameState);
        _syncNpatTimer(npat);
        board = NpatBoard(
          state: npat,
          myPlayerId: myUid,
          playerNames: playerNames,
          secondsLeft: _npatSecondsLeft,
          controllers: _npatCtrls,
          isHostOrLocal: room.hostUid == myUid,
          onSubmitAnswers: _submitNpat,
          onToggleDispute: (targetPid, catKey) => _runMove(
            () => repo.toggleNpatDispute(
              roomId: room.roomId,
              targetPlayerId: targetPid,
              categoryKey: catKey,
            ),
          ),
          onFinalizeRound: () => _runMove(
            () => repo.finalizeNpatRound(room.roomId),
          ),
        );
        break;

      case GameType.battleship:
        final boardSize =
            (room.gameState['boardSize'] as num?)?.toInt() ?? 8;
        final curIdx =
            (room.gameState['currentPlayerIndex'] as num?)?.toInt() ?? 0;
        final winnerIdx =
            (room.gameState['winnerIndex'] as num?)?.toInt();
        final shotsMap =
            room.gameState['shotsByPlayer'] as Map<String, dynamic>? ?? {};
        final enemyUid =
            room.playerOrder.firstWhere((id) => id != myUid, orElse: () => myUid);

        List<BattleshipShot> parseShots(String uid) {
          final raw = shotsMap[uid] as List<dynamic>? ?? const [];
          return raw
              .map((e) => BattleshipShot.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        }

        board = StreamBuilder<List<PlacedShip>>(
          stream: repo.watchMyBattleshipFleet(room.roomId, myUid),
          builder: (context, fleetSnap) {
            final myFleet = fleetSnap.data ?? const [];
            final isOver = room.status == 'finished';
            return Column(
              children: [
                _OnlineTurnBanner(
                  room: room,
                  myIdx: myIdx,
                  isOver: isOver,
                  currentTurnIdx: curIdx,
                  winnerIdx: winnerIdx,
                  isDraw: false,
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: BattleshipBattleBoard(
                    boardSize: boardSize,
                    myFleet: myFleet,
                    myShots: parseShots(myUid),
                    enemyShotsOnMe: parseShots(enemyUid),
                    canFire: !isOver && curIdx == myIdx && !_submitting,
                    lastAnnouncement:
                        room.gameState['lastAnnouncement'] as String?,
                    onFire: (cell) => _runMove(
                      () => repo.submitMove(room.roomId, {'cell': cell}),
                    ),
                  ),
                ),
              ],
            );
          },
        );
        break;
    }

    return Column(
      children: [
        Expanded(child: board),
        if (room.status == 'finished') ...[
          const SizedBox(height: 12),
          MatchResultCard(
            title: 'Match Complete!',
            subtitle: room.gameState['forfeitedBy'] != null
                ? 'Match ended by forfeit. Stats & XP updated!'
                : 'Your XP, stats & leaderboard rank have been recorded.',
            accentColor: colors.accentGreen,
            onRematch: () => _runMove(() async {
              final nextId = await repo.requestRematch(room.roomId);
              if (context.mounted) context.go('/room/$nextId');
            }),
            onExit: () => context.go('/home'),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmLeave(OnlineRoom room) async {
    if (room.status == 'finished' || room.status == 'expired') {
      context.go('/home');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(room.status == 'waiting' ? 'Leave Room?' : 'Forfeit Match?'),
        content: Text(
          room.status == 'waiting'
              ? 'You will close or leave this waiting room.'
              : 'Leaving an active online match counts as a forfeit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref
          .read(multiplayerRepositoryProvider)
          ?.leaveOrForfeitRoom(room.roomId);
      if (mounted) context.go('/home');
    }
  }

  Future<void> _openInviteDialog(OnlineRoom room) async {
    final friends = ref.read(friendsListProvider).valueOrNull ?? const [];
    final social = ref.read(socialRepositoryProvider);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Invite a Friend'),
        content: SizedBox(
          width: 340,
          child: friends.isEmpty
              ? const Text(
                  'Add friends on the Social tab first, or share room code.')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: friends.length,
                  itemBuilder: (_, i) {
                    final f = friends[i];
                    return ListTile(
                      leading: NotebookAvatar(
                        avatarId: f.avatarId,
                        avatarUrl: f.avatarUrl,
                        size: 36,
                        online: f.online,
                      ),
                      title: Text(f.username),
                      trailing: TextButton(
                        onPressed: () async {
                          await social?.inviteFriendToRoom(
                            friendUid: f.uid,
                            roomId: room.roomId,
                            roomCode: room.roomCode,
                            gameType: room.gameType.id,
                          );
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                  content:
                                      Text('Invited ${f.username}!')),
                            );
                          }
                        },
                        child: const Text('Invite'),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _openChatSheet(
    BuildContext context,
    OnlineRoom room,
    String myUid,
    Set<String> blockedUids,
  ) {
    final repo = ref.read(multiplayerRepositoryProvider);
    final social = ref.read(socialRepositoryProvider);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: SizedBox(
            height: 420,
            child: Consumer(
              builder: (ctx, sheetRef, _) {
                final liveRoom =
                    sheetRef.watch(roomStreamProvider(widget.roomId)).valueOrNull ??
                        room;
                final visibleMessages = liveRoom.chat
                    .where((m) => !blockedUids.contains(m.senderUid))
                    .toList();

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Text(
                            'Notebook Chat',
                            style: NotebookTheme.handwritten(fontSize: 24),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: visibleMessages.isEmpty
                          ? const Center(
                              child: Text('Say hello to your opponent!'))
                          : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: visibleMessages.length,
                              itemBuilder: (_, i) {
                                final m = visibleMessages[i];
                                final isMe = m.senderUid == myUid;
                                return ListTile(
                                  dense: true,
                                  title: Text(
                                    m.senderUsername,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: isMe
                                          ? Theme.of(ctx).colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                  subtitle: Text(m.text),
                                  trailing: isMe
                                      ? null
                                      : PopupMenuButton<String>(
                                          onSelected: (action) async {
                                            if (action == 'report') {
                                              await social?.reportUser(
                                                reportedUid: m.senderUid,
                                                reason: 'chat_abuse',
                                                roomId: room.roomId,
                                                messageId: m.id,
                                                details: m.text,
                                              );
                                              if (ctx.mounted) {
                                                ScaffoldMessenger.of(ctx)
                                                    .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                        'Message reported.'),
                                                  ),
                                                );
                                              }
                                            } else if (action == 'block') {
                                              await social
                                                  ?.blockUser(m.senderUid);
                                              if (ctx.mounted) {
                                                ScaffoldMessenger.of(ctx)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                        'Blocked ${m.senderUsername}.'),
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                                value: 'report',
                                                child: Text('Report Message')),
                                            PopupMenuItem(
                                                value: 'block',
                                                child: Text('Block User')),
                                          ],
                                        ),
                                );
                              },
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _chatCtrl,
                              maxLength: 300,
                              decoration: const InputDecoration(
                                hintText: 'Write a note...',
                                counterText: '',
                              ),
                              onSubmitted: (_) async {
                                final txt = _chatCtrl.text.trim();
                                if (txt.isEmpty) return;
                                _chatCtrl.clear();
                                await repo?.sendChatMessage(room.roomId, txt);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            onPressed: () async {
                              final txt = _chatCtrl.text.trim();
                              if (txt.isEmpty) return;
                              _chatCtrl.clear();
                              try {
                                await repo?.sendChatMessage(room.roomId, txt);
                              } catch (e) {
                                if (ctx.mounted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(content: Text('$e')));
                                }
                              }
                            },
                            icon: const Icon(Icons.send_rounded),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _OnlineTurnBanner extends StatelessWidget {
  const _OnlineTurnBanner({
    required this.room,
    required this.myIdx,
    required this.isOver,
    required this.currentTurnIdx,
    required this.winnerIdx,
    required this.isDraw,
    this.scoreText,
  });

  final OnlineRoom room;
  final int myIdx;
  final bool isOver;
  final int currentTurnIdx;
  final int? winnerIdx;
  final bool isDraw;
  final String? scoreText;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    String nameAt(int idx) {
      if (idx < 0 || idx >= room.playerOrder.length) return 'Player';
      return room.players[room.playerOrder[idx]]?.username ?? 'Player';
    }

    final label = isOver
        ? (isDraw
            ? 'Draw!'
            : (winnerIdx == myIdx
                ? 'You Won!'
                : '${nameAt(winnerIdx ?? 0)} Won!'))
        : (currentTurnIdx == myIdx
            ? 'Your Turn!'
            : "Waiting for ${nameAt(currentTurnIdx)}...");

    final accent = isOver
        ? colors.accentGreen
        : (currentTurnIdx == myIdx ? colors.accentBlue : colors.accentCoral);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent, width: 1.6),
      ),
      child: Row(
        children: [
          Icon(
            currentTurnIdx == myIdx && !isOver
                ? Icons.edit_rounded
                : Icons.hourglass_bottom_rounded,
            color: accent,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (scoreText != null) NotebookBadge(label: scoreText!, color: accent),
        ],
      ),
    );
  }
}
