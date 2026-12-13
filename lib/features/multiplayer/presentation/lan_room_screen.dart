import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/battleship/presentation/battleship_screen.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/domain/dots_and_boxes_engine.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/hangman/domain/hangman_engine.dart';
import 'package:the_notebook_club/features/games/hangman/presentation/hangman_screen.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';
import 'package:the_notebook_club/features/games/npat/presentation/npat_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/sos/domain/sos_engine.dart';
import 'package:the_notebook_club/features/games/sos/presentation/sos_screen.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/domain/tic_tac_toe_engine.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';

class LanRoomScreen extends ConsumerStatefulWidget {
  const LanRoomScreen({super.key});

  @override
  ConsumerState<LanRoomScreen> createState() => _LanRoomScreenState();
}

class _LanRoomScreenState extends ConsumerState<LanRoomScreen> {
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
  LanRoomSnapshot? _lastNpatSnapshot;

  @override
  void dispose() {
    _npatTimer?.cancel();
    _hmWordCtrl.dispose();
    _hmHintCtrl.dispose();
    for (final c in _npatCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncNpatTimer(NpatState state, LanRoomSnapshot snap) {
    if (state.phase != NpatPhase.answering) {
      _npatTimer?.cancel();
      _npatTimer = null;
      _lastNpatSnapshot = snap;
      return;
    }

    final remaining =
        (snap.gameState['remainingSeconds'] as num?)?.toInt() ??
            state.config.roundSeconds;
    final roundChanged = _lastNpatRound != state.currentRound;
    final snapshotChanged = !identical(snap, _lastNpatSnapshot);

    if (roundChanged) {
      for (final c in _npatCtrls.values) {
        c.clear();
      }
    }
    _lastNpatRound = state.currentRound;
    _lastNpatSnapshot = snap;

    // The countdown is display-only. Only a fresh authoritative snapshot may
    // reset it, so local ticks cannot be overwritten by an older snapshot.
    if (roundChanged || snapshotChanged) {
      _npatSecondsLeft = remaining.clamp(0, state.config.roundSeconds);
    }

    if (_npatTimer == null && _npatSecondsLeft > 0) {
      _npatTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        if (_npatSecondsLeft <= 0) {
          t.cancel();
          _npatTimer = null;
          setState(() => _npatSecondsLeft = 0);
        } else {
          setState(() => _npatSecondsLeft--);
        }
      });
    }
  }

  Future<void> _submitNpat() async {
    // Client-side guard only; the host is the authority and will reject any
    // late submission that races the server deadline.
    if (_npatSecondsLeft <= 0) return;
    await _runAction(
      () => ref.read(lanSessionProvider.notifier).submitMove({
        'answers': {
          for (final c in NpatCategory.values) c.key: _npatCtrls[c.key]!.text,
        },
      }),
    );
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await action();
      ref.read(feedbackServiceProvider).playTap();
    } catch (e) {
      ref.read(feedbackServiceProvider).playError();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmLeave(LanSessionState session) async {
    final snap = session.snapshot;
    if (snap == null ||
        snap.status == LanRoomStatus.finished ||
        snap.status == LanRoomStatus.closed ||
        session.connectionStatus == LanConnectionStatus.closed) {
      await ref.read(lanSessionProvider.notifier).leaveOrClose();
      if (mounted) context.go('/home');
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(session.isHost ? 'Close LAN Room?' : 'Leave LAN Room?'),
        content: Text(
          session.isHost
              ? 'Leaving will stop the local Wi-Fi server and disconnect all players.'
              : (snap.status == LanRoomStatus.waiting
                  ? 'You will leave the waiting room.'
                  : 'Leaving an active match forfeits the game.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(session.isHost ? 'Close Room' : 'Leave'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(lanSessionProvider.notifier).leaveOrClose();
      if (mounted) context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final session = ref.watch(lanSessionProvider);
    final snap = session.snapshot;

    // Reset local input controllers and timers whenever a rematch starts.
    ref.listen<LanSessionState>(lanSessionProvider, (prev, next) {
      final prevMatchId = prev?.snapshot?.matchId;
      final nextMatchId = next.snapshot?.matchId;
      if (prevMatchId != null &&
          nextMatchId != null &&
          prevMatchId != nextMatchId) {
        _npatTimer?.cancel();
        _hmWordCtrl.clear();
        _hmHintCtrl.clear();
        for (final c in _npatCtrls.values) {
          c.clear();
        }
        if (mounted) {
          setState(() {
            _lastNpatRound = 0;
            _sosLetter = 'S';
            _submitting = false;
          });
        }
      }
    });

    if (session.connectionStatus == LanConnectionStatus.closed ||
        (snap != null && snap.status == LanRoomStatus.closed)) {
      return Scaffold(
        appBar: AppBar(title: const Text('LAN Room Closed')),
        body: RuledPaperBackground(
          child: Center(
            child: EmptyNotebookState(
              icon: Icons.wifi_off_rounded,
              title: 'Room Closed',
              subtitle: session.errorMessage ?? 'The LAN room has ended.',
              action: InkButton(
                label: 'Return Home',
                onPressed: () async {
                  await ref.read(lanSessionProvider.notifier).leaveOrClose();
                  if (context.mounted) context.go('/home');
                },
              ),
            ),
          ),
        ),
      );
    }

    if (snap == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('LAN Room')),
        body: RuledPaperBackground(
          child: Center(
            child: EmptyNotebookState(
              icon: Icons.wifi_find_rounded,
              title: 'No Active LAN Room',
              subtitle:
                  session.errorMessage ?? 'Create or join a local Wi-Fi room.',
              action: InkButton(
                label: 'Return Home',
                onPressed: () => context.go('/home'),
              ),
            ),
          ),
        ),
      );
    }

    final myId = session.myPlayerId ?? '';
    final myIdx = snap.playerOrder.indexOf(myId);
    final entry = GameCatalog.byType(snap.gameType);
    final disconnectedOpponents = snap.players.values
        .where((p) => p.playerId != myId && !p.connected)
        .toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave(session);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => _confirmLeave(session),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(entry.shortTitle),
              Text(
                'LAN ${snap.roomCode} • ${snap.status.id.toUpperCase()}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: session.isHost ? 'Close Room' : 'Leave Room',
              icon: const Icon(Icons.exit_to_app_rounded),
              onPressed: () => _confirmLeave(session),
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
                      if (!session.isHost &&
                          (session.connectionStatus ==
                                  LanConnectionStatus.reconnecting ||
                              session.connectionStatus ==
                                  LanConnectionStatus.error ||
                              session.connectionStatus ==
                                  LanConnectionStatus.disconnected))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: SketchCard(
                            borderColor: colors.accentCoral,
                            backgroundColor:
                                colors.accentCoral.withValues(alpha: 0.12),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                Icon(Icons.wifi_off_rounded,
                                    color: colors.accentCoral),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    session.errorMessage ??
                                        'Disconnected from host.',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                if (session.connectionStatus !=
                                    LanConnectionStatus.reconnecting)
                                  TextButton(
                                    onPressed: () => _runAction(
                                      () => ref
                                          .read(lanSessionProvider.notifier)
                                          .reconnect(),
                                    ),
                                    child: const Text('Reconnect'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (disconnectedOpponents.isNotEmpty &&
                          snap.status != LanRoomStatus.waiting &&
                          snap.status != LanRoomStatus.finished)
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
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: snap.status == LanRoomStatus.waiting
                            ? _buildLobby(context, session, snap, myId)
                            : _buildGameBody(context, session, snap, myId, myIdx),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLobby(
    BuildContext context,
    LanSessionState session,
    LanRoomSnapshot snap,
    String myId,
  ) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(snap.gameType);
    final me = snap.players[myId];
    final amReady = me?.ready ?? false;
    final connectedCount =
        snap.players.values.where((p) => p.connected).length;
    final canStart =
        session.isHost &&
        connectedCount >= 2 &&
        snap.players.values.every((p) => p.ready && p.connected);
    final qrPayload = session.qrPayload;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SketchCard(
            backgroundColor: entry.accentColor.withValues(alpha: 0.10),
            borderColor: entry.accentColor,
            child: Row(
              children: [
                Icon(entry.icon, color: entry.accentColor, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.shortTitle,
                        style: NotebookTheme.handwritten(
                          fontSize: 26,
                          color: colors.ink,
                        ),
                      ),
                      Text(entry.subtitle),
                    ],
                  ),
                ),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: snap.roomCode));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copied code: ${snap.roomCode}')),
                    );
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: colors.paperCard,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colors.accentBlue, width: 1.5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snap.roomCode,
                          style: NotebookTheme.mono(
                            fontSize: 18,
                            color: colors.accentBlue,
                            letterSpacing: 3,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.copy_rounded,
                            size: 16, color: colors.accentBlue),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (session.isHost && session.port != null) ...[
            const SizedBox(height: 14),
            SketchCard(
              child: Column(
                children: [
                  Text(
                    'Invite Players on Same Wi-Fi / Hotspot',
                    style: NotebookTheme.handwritten(
                      fontSize: 22,
                      color: colors.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (qrPayload != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.borderSketch),
                      ),
                      child: QrImageView(
                        data: qrPayload.encode(),
                        size: 168,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      NotebookBadge(
                        label:
                            'IP: ${session.primaryHostIp ?? "127.0.0.1"}',
                        icon: Icons.wifi_rounded,
                        color: colors.accentBlue,
                      ),
                      NotebookBadge(
                        label: 'Port: ${session.port}',
                        icon: Icons.settings_ethernet_rounded,
                        color: colors.accentPurple,
                      ),
                      NotebookBadge(
                        label: 'Code: ${snap.roomCode}',
                        icon: Icons.key_rounded,
                        color: colors.accentGreen,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () => ref
                            .read(lanSessionProvider.notifier)
                            .refreshHostAddresses(),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Refresh Wi-Fi / Hotspot IP'),
                      ),
                      if (qrPayload != null)
                        OutlinedButton.icon(
                          onPressed: () async {
                            try {
                              await Clipboard.setData(
                                ClipboardData(text: qrPayload.encode()),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Invite data copied! Share it with players joining without a camera.',
                                      ),
                                    ),
                                  );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Could not copy invite data: $e',
                                      ),
                                    ),
                                  );
                              }
                            }
                          },
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          label: const Text('Copy Invite Data'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          SketchCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Lobby Players (${snap.players.length}/${snap.maxPlayers})',
                        style: NotebookTheme.handwritten(
                          fontSize: 23,
                          color: colors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...snap.playerOrder.map((pid) {
                  final p = snap.players[pid];
                  if (p == null) return const SizedBox.shrink();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: NotebookAvatar(
                      avatarId: p.avatarId,
                      online: p.connected,
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            p.username,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (p.isHost) ...[
                          const SizedBox(width: 8),
                          NotebookBadge(
                            label: 'Host',
                            color: colors.accentAmber,
                          ),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      p.connected ? 'Connected' : 'Disconnected',
                      style: TextStyle(
                        color:
                            p.connected ? colors.accentGreen : colors.accentCoral,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: NotebookBadge(
                      label: p.ready ? 'Ready' : 'Not Ready',
                      color: p.ready ? colors.accentGreen : colors.inkMuted,
                    ),
                  );
                }),
                if (snap.players.length < 2)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Waiting for at least 1 more player to join...',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                const SizedBox(height: 12),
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
                      onPressed: () => _runAction(
                        () => ref
                            .read(lanSessionProvider.notifier)
                            .setReady(!amReady),
                      ),
                    ),
                    if (session.isHost)
                      InkButton(
                        label: 'Start Game',
                        icon: Icons.play_arrow_rounded,
                        color: colors.accentGreen,
                        onPressed: canStart
                            ? () => _runAction(
                                  () => ref
                                      .read(lanSessionProvider.notifier)
                                      .startGame(),
                                )
                            : null,
                      ),
                  ],
                ),
                if (session.isHost && !canStart) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Start Game unlocks once every player is Ready.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGameBody(
    BuildContext context,
    LanSessionState session,
    LanRoomSnapshot snap,
    String myId,
    int myIdx,
  ) {
    final colors = context.notebookColors;
    final notifier = ref.read(lanSessionProvider.notifier);

    if (snap.status == LanRoomStatus.setup) {
      if (snap.gameType == GameType.hangman) {
        final challengerUid = snap.gameState['challengerUid'] as String?;
        if (challengerUid == myId) {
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
                      onPressed: () => _runAction(
                        () => notifier.submitMove({
                          'word': _hmWordCtrl.text,
                          'hint': _hmHintCtrl.text,
                        }),
                      ),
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

      if (snap.gameType == GameType.battleship) {
        final readyPlayers =
            List<String>.from(snap.gameState['readyPlayers'] ?? const []);
        if (readyPlayers.contains(myId)) {
          return const LoadingNotebook(
            message: 'Your fleet is locked! Waiting for opponent fleet...',
          );
        }
        final boardSize = (snap.gameState['boardSize'] as num?)?.toInt() ?? 8;
        final specs =
            boardSize <= 8 ? ShipSpec.quickFleet : ShipSpec.standardFleet;
        return BattleshipSetupBoard(
          boardSize: boardSize,
          specs: specs,
          onFleetLocked: (ships) => _runAction(
            () => notifier.submitMove({
              'ships': ships.map((s) => s.toJson()).toList(),
            }),
          ),
        );
      }
    }

    final playerNames = {
      for (final p in snap.players.values) p.playerId: p.username,
    };

    Widget board;
    switch (snap.gameType) {
      case GameType.ticTacToe:
        final ttt = TicTacToeState.fromJson(snap.gameState);
        final isOver = snap.status == LanRoomStatus.finished || ttt.isGameOver;
        final myTurn = !isOver && ttt.currentPlayerIndex == myIdx;
        board = Column(
          children: [
            _LanTurnBanner(
              snap: snap,
              myIdx: myIdx,
              isOver: isOver,
              currentTurnIdx: ttt.currentPlayerIndex,
              winnerIdx: _winnerIndex(snap, ttt.winnerIndex),
              isDraw: snap.isDraw || ttt.isDraw,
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
                    onCellTap: (idx) => _runAction(
                      () => notifier.submitMove({'cellIndex': idx}),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
        break;

      case GameType.sos:
        final sos = SosState.fromJson(snap.gameState);
        final isOver = snap.status == LanRoomStatus.finished || sos.isGameOver;
        final myTurn = !isOver && sos.currentPlayerIndex == myIdx;
        board = Column(
          children: [
            _LanTurnBanner(
              snap: snap,
              myIdx: myIdx,
              isOver: isOver,
              currentTurnIdx: sos.currentPlayerIndex,
              winnerIdx: _winnerIndex(snap, sos.winnerIndex),
              isDraw: snap.isDraw || sos.isDraw,
              scoreText: '${sos.scores[0]} – ${sos.scores[1]}',
            ),
            const SizedBox(height: 12),
            Expanded(
              child: SosBoard(
                state: sos,
                selectedLetter: _sosLetter,
                onSelectLetter: (l) => setState(() => _sosLetter = l),
                canInteract: myTurn && !_submitting,
                onCellTap: (idx) => _runAction(
                  () => notifier.submitMove({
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
        final dab = DotsAndBoxesState.fromJson(snap.gameState);
        final isOver = snap.status == LanRoomStatus.finished || dab.isGameOver;
        final myTurn = !isOver && dab.currentPlayerIndex == myIdx;
        board = Column(
          children: [
            _LanTurnBanner(
              snap: snap,
              myIdx: myIdx,
              isOver: isOver,
              currentTurnIdx: dab.currentPlayerIndex,
              winnerIdx: _winnerIndex(snap, dab.winnerIndex),
              isDraw: snap.isDraw || dab.isDraw,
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
                    onMove: (m) => _runAction(
                      () => notifier.submitMove({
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
        final hm = HangmanState.fromJson(snap.gameState);
        final guesserUid = snap.gameState['guesserUid'] as String?;
        final amGuesser = guesserUid == null || guesserUid == myId;
        final isOver = snap.status == LanRoomStatus.finished || hm.isGameOver;
        board = Column(
          children: [
            NotebookBadge(
              label: isOver
                  ? 'Match Finished'
                  : (amGuesser
                      ? 'You are guessing!'
                      : 'Watching opponent guess your word'),
              color: colors.accentPurple,
            ),
            const SizedBox(height: 10),
            Expanded(
              child: HangmanBoard(
                state: hm,
                canGuess: amGuesser && !isOver && !_submitting,
                onGuess: (letter) => _runAction(
                  () => notifier.submitMove({'letter': letter}),
                ),
              ),
            ),
          ],
        );
        break;

      case GameType.npat:
        final npat = NpatState.fromJson(snap.gameState);
        _syncNpatTimer(npat, snap);
        board = NpatBoard(
          state: npat,
          myPlayerId: myId,
          playerNames: playerNames,
          secondsLeft: _npatSecondsLeft,
          controllers: _npatCtrls,
          isHostOrLocal: session.isHost,
          onSubmitAnswers: _submitNpat,
          onToggleDispute: (targetPid, catKey) => _runAction(
            () => notifier.submitMove({
              'action': 'toggle_dispute',
              'targetPlayerId': targetPid,
              'categoryKey': catKey,
            }),
          ),
          onFinalizeRound: () => _runAction(
            () => notifier.submitMove({'action': 'finalize_round'}),
          ),
        );
        break;

      case GameType.battleship:
        final boardSize = (snap.gameState['boardSize'] as num?)?.toInt() ?? 8;
        final curIdx =
            (snap.gameState['currentPlayerIndex'] as num?)?.toInt() ?? 0;
        final winnerIdx = _winnerIndex(
          snap,
          (snap.gameState['winnerIndex'] as num?)?.toInt(),
        );
        final shotsMap =
            snap.gameState['shotsByPlayer'] as Map<String, dynamic>? ?? {};
        final enemyUid =
            snap.playerOrder.firstWhere((id) => id != myId, orElse: () => myId);

        List<BattleshipShot> parseShots(String pid) {
          final raw = shotsMap[pid] as List<dynamic>? ?? const [];
          return raw
              .map((e) =>
                  BattleshipShot.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        }

        final isOver = snap.status == LanRoomStatus.finished;
        board = Column(
          children: [
            _LanTurnBanner(
              snap: snap,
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
                myFleet: snap.myFleet ?? const [],
                myShots: parseShots(myId),
                enemyShotsOnMe: parseShots(enemyUid),
                canFire: !isOver && curIdx == myIdx && !_submitting,
                lastAnnouncement:
                    snap.gameState['lastAnnouncement'] as String?,
                onFire: (cell) => _runAction(
                  () => notifier.submitMove({'cell': cell}),
                ),
              ),
            ),
          ],
        );
        break;
    }

    final winnerName = snap.winnerId != null
        ? (snap.players[snap.winnerId!]?.username ?? 'Winner')
        : null;
    final connectedCount =
        snap.players.values.where((p) => p.connected).length;
    final scoreSummary = snap.playerOrder
        .map((id) =>
            '${snap.players[id]?.username ?? "Player"}: ${snap.scores[id] ?? 0}')
        .join('  •  ');

    return Column(
      children: [
        Expanded(child: board),
        if (snap.status == LanRoomStatus.finished) ...[
          const SizedBox(height: 12),
          SketchCard(
            backgroundColor: colors.accentGreen.withValues(alpha: 0.10),
            borderColor: colors.accentGreen,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.emoji_events_rounded,
                    size: 36, color: colors.accentGreen),
                const SizedBox(height: 6),
                Text(
                  snap.isDraw
                      ? 'Tie Game!'
                      : (snap.winnerId == myId
                          ? 'You Won!'
                          : '${winnerName ?? "Opponent"} Won!'),
                  style:
                      NotebookTheme.handwritten(fontSize: 28, color: colors.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  scoreSummary,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Match stats & XP saved to your local notebook profile.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (!session.isHost) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Waiting for host to start a rematch...',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (session.isHost)
                      InkButton(
                        label: 'Rematch',
                        icon: Icons.replay_rounded,
                        color: colors.accentBlue,
                        onPressed: connectedCount >= 2
                            ? () => _runAction(() => notifier.requestRematch())
                            : null,
                      ),
                    InkButton(
                      label: 'Return Home',
                      icon: Icons.home_rounded,
                      outlined: session.isHost,
                      color: colors.accentGreen,
                      onPressed: () async {
                        await notifier.leaveOrClose();
                        if (context.mounted) context.go('/home');
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  int? _winnerIndex(LanRoomSnapshot snap, int? stateWinnerIdx) {
    if (snap.winnerId != null) {
      final idx = snap.playerOrder.indexOf(snap.winnerId!);
      if (idx >= 0) return idx;
    }
    return stateWinnerIdx;
  }
}

class _LanTurnBanner extends StatelessWidget {
  const _LanTurnBanner({
    required this.snap,
    required this.myIdx,
    required this.isOver,
    required this.currentTurnIdx,
    required this.winnerIdx,
    required this.isDraw,
    this.scoreText,
  });

  final LanRoomSnapshot snap;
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
      if (idx < 0 || idx >= snap.playerOrder.length) return 'Player';
      return snap.players[snap.playerOrder[idx]]?.username ?? 'Player';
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
