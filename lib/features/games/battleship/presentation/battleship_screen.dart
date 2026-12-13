import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/shared/presentation/local_match_recorder.dart';

class BattleshipSetupBoard extends StatefulWidget {
  const BattleshipSetupBoard({
    super.key,
    required this.boardSize,
    required this.specs,
    required this.onFleetLocked,
    this.playerLabel = 'Your Fleet',
  });

  final int boardSize;
  final List<ShipSpec> specs;
  final ValueChanged<List<PlacedShip>> onFleetLocked;
  final String playerLabel;

  @override
  State<BattleshipSetupBoard> createState() => _BattleshipSetupBoardState();
}

class _BattleshipSetupBoardState extends State<BattleshipSetupBoard> {
  final List<PlacedShip> _placed = [];
  bool _horizontal = true;

  Set<int> get _occupied => _placed.expand((s) => s.cells).toSet();

  ShipSpec? get _nextShip =>
      _placed.length < widget.specs.length ? widget.specs[_placed.length] : null;

  void _tapCell(int cell) {
    final spec = _nextShip;
    if (spec == null) return;
    final cells = BattleshipEngine.buildShipCells(
      boardSize: widget.boardSize,
      startCell: cell,
      length: spec.length,
      horizontal: _horizontal,
      occupiedCells: _occupied,
    );
    if (cells == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ship does not fit or overlaps there.'),
          duration: Duration(milliseconds: 900),
        ),
      );
      return;
    }
    setState(() {
      _placed.add(PlacedShip(id: spec.id, name: spec.name, cells: cells));
    });
  }

  void _randomize() {
    setState(() {
      _placed
        ..clear()
        ..addAll(BattleshipEngine.generateRandomFleet(widget.boardSize));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final n = widget.boardSize;
    final next = _nextShip;
    final ready = _placed.length == widget.specs.length;

    return SingleChildScrollView(
      child: Column(
        children: [
          SketchCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Arrange ${widget.playerLabel}',
                  style: NotebookTheme.handwritten(fontSize: 24, color: colors.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  next != null
                      ? 'Tap a square to place ${next.name} (${next.length} cells)'
                      : 'All ships positioned! Lock in your fleet.',
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: Icon(
                        _horizontal
                            ? Icons.swap_horiz_rounded
                            : Icons.swap_vert_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _horizontal ? 'Orientation: Horizontal' : 'Orientation: Vertical',
                      ),
                      onPressed: () => setState(() => _horizontal = !_horizontal),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.shuffle_rounded, size: 18),
                      label: const Text('Randomize'),
                      onPressed: _randomize,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.clear_all_rounded, size: 18),
                      label: const Text('Clear'),
                      onPressed: () => setState(() => _placed.clear()),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AspectRatio(
              aspectRatio: 1,
              child: SketchCard(
                padding: const EdgeInsets.all(8),
                child: GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: n * n,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: n,
                    crossAxisSpacing: 3,
                    mainAxisSpacing: 3,
                  ),
                  itemBuilder: (context, idx) {
                    final hasShip = _occupied.contains(idx);
                    return InkWell(
                      onTap: () => _tapCell(idx),
                      child: Container(
                        decoration: BoxDecoration(
                          color: hasShip
                              ? colors.accentBlue.withValues(alpha: 0.78)
                              : colors.paperAlt.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: colors.borderSketch.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          InkButton(
            label: 'Lock Fleet & Ready Up',
            icon: Icons.anchor_rounded,
            color: colors.accentGreen,
            onPressed: ready ? () => widget.onFleetLocked(List.of(_placed)) : null,
          ),
        ],
      ),
    );
  }
}

class BattleshipBattleBoard extends StatelessWidget {
  const BattleshipBattleBoard({
    super.key,
    required this.boardSize,
    required this.myFleet,
    required this.myShots,
    required this.enemyShotsOnMe,
    required this.canFire,
    required this.onFire,
    this.lastAnnouncement,
  });

  final int boardSize;
  final List<PlacedShip> myFleet;
  final List<BattleshipShot> myShots;
  final List<BattleshipShot> enemyShotsOnMe;
  final bool canFire;
  final ValueChanged<int> onFire;
  final String? lastAnnouncement;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final myShotMap = {for (final s in myShots) s.cell: s};
    final enemyShotMap = {for (final s in enemyShotsOnMe) s.cell: s};
    final myShipCells = myFleet.expand((s) => s.cells).toSet();

    return SingleChildScrollView(
      child: Column(
        children: [
          if (lastAnnouncement != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NotebookBadge(
                label: lastAnnouncement!,
                icon: Icons.campaign_rounded,
                color: colors.accentBlue,
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >= 680;
              final radar = _GridPanel(
                title: 'Enemy Waters (Tap to Fire)',
                boardSize: boardSize,
                interactive: canFire,
                cellBuilder: (idx) {
                  final shot = myShotMap[idx];
                  if (shot == null) {
                    return _CellLook(
                      color: colors.paperAlt.withValues(alpha: 0.55),
                    );
                  }
                  return _CellLook(
                    color: shot.hit
                        ? colors.accentCoral.withValues(alpha: 0.3)
                        : colors.accentBlue.withValues(alpha: 0.14),
                    icon: shot.hit
                        ? Icons.local_fire_department_rounded
                        : Icons.close_rounded,
                    iconColor: shot.hit ? colors.accentCoral : colors.inkMuted,
                  );
                },
                onTapCell: (idx) {
                  if (!canFire || myShotMap.containsKey(idx)) return;
                  onFire(idx);
                },
              );

              final home = _GridPanel(
                title: 'Your Fleet',
                boardSize: boardSize,
                interactive: false,
                cellBuilder: (idx) {
                  final hasShip = myShipCells.contains(idx);
                  final hit = enemyShotMap[idx];
                  if (hit != null) {
                    return _CellLook(
                      color: hit.hit
                          ? colors.accentCoral.withValues(alpha: 0.45)
                          : colors.accentBlue.withValues(alpha: 0.15),
                      icon: hit.hit ? Icons.close_rounded : Icons.circle,
                      iconColor: hit.hit ? Colors.white : colors.inkMuted,
                    );
                  }
                  return _CellLook(
                    color: hasShip
                        ? colors.accentBlue.withValues(alpha: 0.7)
                        : colors.paperAlt.withValues(alpha: 0.45),
                  );
                },
                onTapCell: (_) {},
              );

              if (sideBySide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: radar),
                    const SizedBox(width: 14),
                    Expanded(flex: 2, child: home),
                  ],
                );
              }
              return Column(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: radar,
                  ),
                  const SizedBox(height: 14),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: home,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CellLook {
  const _CellLook({required this.color, this.icon, this.iconColor});
  final Color color;
  final IconData? icon;
  final Color? iconColor;
}

class _GridPanel extends StatelessWidget {
  const _GridPanel({
    required this.title,
    required this.boardSize,
    required this.interactive,
    required this.cellBuilder,
    required this.onTapCell,
  });

  final String title;
  final int boardSize;
  final bool interactive;
  final _CellLook Function(int idx) cellBuilder;
  final ValueChanged<int> onTapCell;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: boardSize * boardSize,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: boardSize,
                crossAxisSpacing: 2.5,
                mainAxisSpacing: 2.5,
              ),
              itemBuilder: (context, idx) {
                final look = cellBuilder(idx);
                return InkWell(
                  onTap: interactive ? () => onTapCell(idx) : null,
                  child: Container(
                    decoration: BoxDecoration(
                      color: look.color,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: colors.borderSketch.withValues(alpha: 0.35),
                      ),
                    ),
                    child: look.icon != null
                        ? Icon(look.icon, size: 15, color: look.iconColor)
                        : null,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class BattleshipLocalScreen extends ConsumerStatefulWidget {
  const BattleshipLocalScreen({
    super.key,
    required this.mode,
    this.boardSize = 8,
  });

  final GameMode mode;
  final int boardSize;

  @override
  ConsumerState<BattleshipLocalScreen> createState() =>
      _BattleshipLocalScreenState();
}

class _BattleshipLocalScreenState extends ConsumerState<BattleshipLocalScreen>
    with LocalMatchRecorderMixin {
  late BattleshipLocalState _state;
  bool _aiThinking = false;
  bool _passCurtain = false;

  bool get _vsAi => widget.mode == GameMode.soloAi;

  @override
  void initState() {
    super.initState();
    _state = BattleshipLocalState.initial(boardSize: widget.boardSize);
  }

  void _recordIfFinished(BattleshipLocalState state) {
    if (!state.isGameOver) return;
    final myHits = state.shotsByPlayer[0].where((s) => s.hit).length;
    final oppHits = state.shotsByPlayer[1].where((s) => s.hit).length;
    unawaited(
      recordCompletedMatchOnce(
        gameType: GameType.battleship,
        mode: widget.mode,
        opponentName: _vsAi ? 'Old School AI' : 'Player 2',
        isWin: state.winnerIndex == 0,
        isDraw: false,
        myScore: myHits,
        opponentScore: oppHits,
      ),
    );
  }

  void _onFleetLocked(int playerIndex, List<PlacedShip> fleet) {
    ref.read(feedbackServiceProvider).playFlip();
    var next = BattleshipEngine.setPlayerFleet(
      _state,
      playerIndex: playerIndex,
      fleet: fleet,
    );
    if (_vsAi && playerIndex == 0) {
      final aiFleet = BattleshipEngine.generateRandomFleet(widget.boardSize);
      next = BattleshipEngine.setPlayerFleet(
        next,
        playerIndex: 1,
        fleet: aiFleet,
      );
      setState(() => _state = next);
      return;
    }

    setState(() {
      _state = next;
      _passCurtain = true;
    });
  }

  void _fire(int cell) {
    if (_aiThinking || _state.phase != BattleshipPhase.battle) return;
    final next = BattleshipEngine.fireShot(_state, cell);
    if (next.shotsByPlayer[_state.currentPlayerIndex].last.hit) {
      ref.read(feedbackServiceProvider).playTap();
    } else {
      ref.read(feedbackServiceProvider).playFlip();
    }

    if (next.isGameOver) {
      ref.read(feedbackServiceProvider).playWin();
      setState(() => _state = next);
      _recordIfFinished(next);
      return;
    }

    if (_vsAi) {
      setState(() => _state = next);
      _triggerAi();
    } else {
      setState(() {
        _state = next;
        _passCurtain = true;
      });
    }
  }

  Future<void> _triggerAi() async {
    setState(() => _aiThinking = true);
    await Future.delayed(const Duration(milliseconds: 420));
    if (!mounted || _state.isGameOver) return;
    final target = BattleshipEngine.pickAiShot(_state);
    final next = BattleshipEngine.fireShot(_state, target);
    ref.read(feedbackServiceProvider).playTap();
    setState(() {
      _state = next;
      _aiThinking = false;
    });
    if (next.isGameOver) {
      ref.read(feedbackServiceProvider).playWin();
      _recordIfFinished(next);
    }
  }

  void _rematch() {
    ref.read(feedbackServiceProvider).playFlip();
    resetMatchRecording();
    setState(() {
      _aiThinking = false;
      _passCurtain = false;
      _state = BattleshipLocalState.initial(boardSize: widget.boardSize);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final p1 = _vsAi ? 'You' : 'Player 1';
    final p2 = _vsAi ? 'Old School AI' : 'Player 2';

    if (_passCurtain && !_vsAi) {
      final nextPlayer = _state.currentPlayerIndex == 0 ? p1 : p2;
      return Scaffold(
        appBar: AppBar(title: const Text('Pass Device — Battleship')),
        body: RuledPaperBackground(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SketchCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.security_rounded,
                          size: 46, color: colors.accentBlue),
                      const SizedBox(height: 10),
                      Text(
                        'Hand Device to $nextPlayer',
                        style: NotebookTheme.handwritten(
                          fontSize: 28,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _state.lastAnnouncement ??
                            'Keep your fleet secret! Tap Ready when $nextPlayer is holding the device.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      InkButton(
                        label: "I'm $nextPlayer — Ready",
                        color: colors.accentBlue,
                        onPressed: () => setState(() => _passCurtain = false),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final activeIdx = _state.currentPlayerIndex;
    final turnLabel = _state.phase == BattleshipPhase.setup
        ? 'Fleet Setup — ${activeIdx == 0 ? p1 : p2}'
        : _state.isGameOver
            ? '${_state.winnerIndex == 0 ? p1 : p2} Wins Naval Victory!'
            : (_aiThinking
                ? 'Enemy fleet is aiming...'
                : "${activeIdx == 0 ? p1 : p2}'s Salvo");

    final accent = _state.isGameOver
        ? colors.accentGreen
        : (activeIdx == 0 ? colors.accentBlue : colors.accentCoral);

    return GamePlayShell(
      gameType: GameType.battleship,
      modeLabel: '${widget.mode.label} • ${widget.boardSize}×${widget.boardSize}',
      turnLabel: turnLabel,
      turnAccent: accent,
      isGameOver: _state.isGameOver,
      onRestart: _rematch,
      onRules: () => context.push('/games/${GameType.battleship.id}/rules'),
      body: Column(
        children: [
          Expanded(
            child: _state.phase == BattleshipPhase.setup
                ? BattleshipSetupBoard(
                    key: ValueKey('setup_$activeIdx'),
                    boardSize: widget.boardSize,
                    specs: _state.fleetSpecs,
                    playerLabel: activeIdx == 0 ? "$p1's Fleet" : "$p2's Fleet",
                    onFleetLocked: (fleet) => _onFleetLocked(activeIdx, fleet),
                  )
                : BattleshipBattleBoard(
                    boardSize: widget.boardSize,
                    myFleet: _state.fleets[_vsAi ? 0 : activeIdx],
                    myShots: _state.shotsByPlayer[_vsAi ? 0 : activeIdx],
                    enemyShotsOnMe:
                        _state.shotsByPlayer[_vsAi ? 1 : 1 - activeIdx],
                    canFire: !_aiThinking &&
                        !_state.isGameOver &&
                        (!_vsAi || activeIdx == 0),
                    lastAnnouncement: _state.lastAnnouncement,
                    onFire: _fire,
                  ),
          ),
          if (_state.isGameOver) ...[
            const SizedBox(height: 12),
            MatchResultCard(
              title: '${_state.winnerIndex == 0 ? p1 : p2} Claims Victory!',
              subtitle: _state.lastAnnouncement ?? 'Enemy fleet neutralized.',
              accentColor: accent,
              onRematch: _rematch,
              onExit: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    );
  }
}
