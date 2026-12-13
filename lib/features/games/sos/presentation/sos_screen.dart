import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/shared/presentation/local_match_recorder.dart';
import 'package:the_notebook_club/features/games/sos/domain/sos_engine.dart';

class SosBoard extends StatelessWidget {
  const SosBoard({
    super.key,
    required this.state,
    required this.selectedLetter,
    required this.onSelectLetter,
    required this.canInteract,
    required this.onCellTap,
  });

  final SosState state;
  final String selectedLetter;
  final ValueChanged<String> onSelectLetter;
  final bool canInteract;
  final ValueChanged<int> onCellTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final n = state.gridSize;

    return Column(
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'S', label: Text('Write "S"')),
            ButtonSegment(value: 'O', label: Text('Write "O"')),
          ],
          selected: {selectedLetter},
          onSelectionChanged:
              canInteract ? (v) => onSelectLetter(v.first) : null,
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SketchCard(
                  padding: const EdgeInsets.all(10),
                  child: Stack(
                    children: [
                      GridView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: n * n,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: n,
                          crossAxisSpacing: 5,
                          mainAxisSpacing: 5,
                        ),
                        itemBuilder: (context, idx) {
                          final val = state.board[idx];
                          final isLast = state.lastMoveIndex == idx;
                          return Semantics(
                            label: 'SOS cell ${idx + 1}: ${val ?? "empty"}',
                            button: true,
                            child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: (!canInteract || val != null || state.isGameOver)
                                ? null
                                : () => onCellTap(idx),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isLast
                                    ? colors.accentAmber.withValues(alpha: 0.16)
                                    : colors.paperAlt.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: colors.borderSketch.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  val ?? '',
                                  style: NotebookTheme.handwritten(
                                    fontSize: n <= 4 ? 32 : 24,
                                    color: colors.ink,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                        },
                      ),
                      if (state.segments.isNotEmpty)
                        IgnorePointer(
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _SosSegmentsPainter(
                              gridSize: n,
                              segments: state.segments,
                              p0Color: colors.accentBlue,
                              p1Color: colors.accentCoral,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SosSegmentsPainter extends CustomPainter {
  _SosSegmentsPainter({
    required this.gridSize,
    required this.segments,
    required this.p0Color,
    required this.p1Color,
  });

  final int gridSize;
  final List<SosSegment> segments;
  final Color p0Color;
  final Color p1Color;

  Offset _center(int idx, Size size) {
    final r = idx ~/ gridSize;
    final c = idx % gridSize;
    final w = size.width / gridSize;
    final h = size.height / gridSize;
    return Offset(c * w + w / 2, r * h + h / 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final seg in segments) {
      if (seg.cells.length < 3) continue;
      final paint = Paint()
        ..color = (seg.ownerIndex == 0 ? p0Color : p1Color).withValues(alpha: 0.55)
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        _center(seg.cells.first, size),
        _center(seg.cells.last, size),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SosSegmentsPainter old) =>
      old.segments.length != segments.length || old.gridSize != gridSize;
}

class SosLocalScreen extends ConsumerStatefulWidget {
  const SosLocalScreen({
    super.key,
    required this.mode,
    this.gridSize = 4,
    this.extraTurnOnScore = true,
  });

  final GameMode mode;
  final int gridSize;
  final bool extraTurnOnScore;

  @override
  ConsumerState<SosLocalScreen> createState() => _SosLocalScreenState();
}

class _SosLocalScreenState extends ConsumerState<SosLocalScreen>
    with LocalMatchRecorderMixin {
  late SosState _state;
  String _selectedLetter = 'S';
  bool _aiThinking = false;

  bool get _vsAi => widget.mode == GameMode.soloAi;

  @override
  void initState() {
    super.initState();
    _state = SosState.initial(
      gridSize: widget.gridSize,
      extraTurnOnScore: widget.extraTurnOnScore,
    );
  }

  void _recordIfFinished() {
    if (!_state.isGameOver) return;
    final isDraw = _state.isDraw;
    final isWin = !isDraw && _state.winnerIndex == 0;
    unawaited(
      recordCompletedMatchOnce(
        gameType: GameType.sos,
        mode: widget.mode,
        opponentName: _vsAi ? 'Old School AI' : 'Player 2',
        isWin: isWin,
        isDraw: isDraw,
        myScore: _state.scores[0],
        opponentScore: _state.scores[1],
      ),
    );
  }

  void _handleCellTap(int idx) {
    if (_aiThinking) return;
    final move = SosMove(index: idx, letter: _selectedLetter);
    if (!SosEngine.isValidMove(_state, move)) return;

    ref.read(feedbackServiceProvider).playTap();
    setState(() {
      _state = SosEngine.applyMove(_state, move);
    });
    if (_state.isGameOver) {
      ref.read(feedbackServiceProvider).playWin();
      _recordIfFinished();
      return;
    }
    if (_vsAi && _state.currentPlayerIndex == 1) {
      _runAi();
    }
  }

  Future<void> _runAi() async {
    setState(() => _aiThinking = true);
    while (mounted && !_state.isGameOver && _state.currentPlayerIndex == 1) {
      await Future.delayed(const Duration(milliseconds: 380));
      if (!mounted || _state.isGameOver) break;
      final move = SosEngine.pickAiMove(_state);
      ref.read(feedbackServiceProvider).playTap();
      setState(() {
        _state = SosEngine.applyMove(_state, move);
      });
    }
    if (mounted) {
      setState(() => _aiThinking = false);
      if (_state.isGameOver) {
        ref.read(feedbackServiceProvider).playWin();
        _recordIfFinished();
      }
    }
  }

  void _rematch() {
    ref.read(feedbackServiceProvider).playFlip();
    resetMatchRecording();
    setState(() {
      _aiThinking = false;
      _state = SosState.initial(
        gridSize: widget.gridSize,
        extraTurnOnScore: widget.extraTurnOnScore,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final p1 = _vsAi ? 'You' : 'Player 1';
    final p2 = _vsAi ? 'Old School AI' : 'Player 2';

    final turnLabel = _state.isGameOver
        ? (_state.isDraw
            ? 'Draw! ${_state.scores[0]} – ${_state.scores[1]}'
            : '${_state.winnerIndex == 0 ? p1 : p2} Wins!')
        : (_aiThinking
            ? 'Old School AI is scanning for SOS...'
            : "${_state.currentPlayerIndex == 0 ? p1 : p2}'s Turn");

    final accent = _state.isGameOver
        ? colors.accentGreen
        : (_state.currentPlayerIndex == 0
            ? colors.accentBlue
            : colors.accentCoral);

    return GamePlayShell(
      gameType: GameType.sos,
      modeLabel: '${widget.mode.label} • ${widget.gridSize}×${widget.gridSize}',
      turnLabel: turnLabel,
      turnAccent: accent,
      isGameOver: _state.isGameOver,
      onRestart: _rematch,
      onRules: () => context.push('/games/${GameType.sos.id}/rules'),
      scorePill: NotebookBadge(
        label: '$p1: ${_state.scores[0]}  •  $p2: ${_state.scores[1]}',
        color: colors.ink,
      ),
      body: Column(
        children: [
          Expanded(
            child: SosBoard(
              state: _state,
              selectedLetter: _selectedLetter,
              onSelectLetter: (l) => setState(() => _selectedLetter = l),
              canInteract:
                  !_aiThinking && (!_vsAi || _state.currentPlayerIndex == 0),
              onCellTap: _handleCellTap,
            ),
          ),
          if (_state.isGameOver) ...[
            const SizedBox(height: 12),
            MatchResultCard(
              title: _state.isDraw
                  ? 'Tie Game!'
                  : '${_state.winnerIndex == 0 ? p1 : p2} Wins!',
              subtitle:
                  'Final Score — $p1: ${_state.scores[0]} vs $p2: ${_state.scores[1]}',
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
