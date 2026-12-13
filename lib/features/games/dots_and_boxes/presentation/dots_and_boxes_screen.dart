import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/domain/dots_and_boxes_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/shared/presentation/local_match_recorder.dart';

class DotsAndBoxesBoard extends StatelessWidget {
  const DotsAndBoxesBoard({
    super.key,
    required this.state,
    required this.canInteract,
    required this.onMove,
  });

  final DotsAndBoxesState state;
  final bool canInteract;
  final ValueChanged<DotsMove> onMove;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return AspectRatio(
      aspectRatio: 1,
      child: SketchCard(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest.shortestSide;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (!canInteract || state.isGameOver)
                  ? null
                  : (details) {
                      final move = _hitTestMove(details.localPosition, size);
                      if (move != null &&
                          DotsAndBoxesEngine.isValidMove(state, move)) {
                        onMove(move);
                      }
                    },
              child: CustomPaint(
                size: Size(size, size),
                painter: _DotsBoardPainter(
                  state: state,
                  p0Color: colors.accentBlue,
                  p1Color: colors.accentCoral,
                  dotColor: colors.ink,
                  guideColor: colors.inkMuted.withValues(alpha: 0.22),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  DotsMove? _hitTestMove(Offset pos, double size) {
    final n = state.gridBoxes;
    const pad = 12.0;
    final span = size - pad * 2;
    if (span <= 0) return null;
    final step = span / n;

    DotsMove? best;
    double bestDist = step * 0.38;

    for (var r = 0; r <= n; r++) {
      for (var c = 0; c < n; c++) {
        final cx = pad + (c + 0.5) * step;
        final cy = pad + r * step;
        final d = (pos - Offset(cx, cy)).distance;
        if (d < bestDist) {
          bestDist = d;
          best = DotsMove(isHorizontal: true, row: r, col: c);
        }
      }
    }
    for (var r = 0; r < n; r++) {
      for (var c = 0; c <= n; c++) {
        final cx = pad + c * step;
        final cy = pad + (r + 0.5) * step;
        final d = (pos - Offset(cx, cy)).distance;
        if (d < bestDist) {
          bestDist = d;
          best = DotsMove(isHorizontal: false, row: r, col: c);
        }
      }
    }
    return best;
  }
}

class _DotsBoardPainter extends CustomPainter {
  _DotsBoardPainter({
    required this.state,
    required this.p0Color,
    required this.p1Color,
    required this.dotColor,
    required this.guideColor,
  });

  final DotsAndBoxesState state;
  final Color p0Color;
  final Color p1Color;
  final Color dotColor;
  final Color guideColor;

  @override
  void paint(Canvas canvas, Size size) {
    final n = state.gridBoxes;
    const pad = 12.0;
    final span = size.shortestSide - pad * 2;
    final step = span / n;

    Offset dotAt(int r, int c) => Offset(pad + c * step, pad + r * step);

    // 1. Claimed box fills
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final owner = state.boxes[r * n + c];
        if (owner != null) {
          final color = owner == 0 ? p0Color : p1Color;
          final rect = Rect.fromLTWH(
            pad + c * step + 4,
            pad + r * step + 4,
            step - 8,
            step - 8,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(6)),
            Paint()..color = color.withValues(alpha: 0.22),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: owner == 0 ? 'P1' : 'P2',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w900,
                fontSize: (step * 0.28).clamp(12, 22),
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            rect.center - Offset(tp.width / 2, tp.height / 2),
          );
        }
      }
    }

    // 2. Guide lines & drawn edges
    final guidePaint = Paint()
      ..color = guideColor
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    for (var r = 0; r <= n; r++) {
      for (var c = 0; c < n; c++) {
        final owner = state.horizontalEdges[r * n + c];
        final p1 = dotAt(r, c);
        final p2 = dotAt(r, c + 1);
        if (owner == null) {
          canvas.drawLine(p1, p2, guidePaint);
        } else {
          final isLast = state.lastMove ==
              DotsMove(isHorizontal: true, row: r, col: c);
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..color = owner == 0 ? p0Color : p1Color
              ..strokeWidth = isLast ? 7 : 5.5
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    for (var r = 0; r < n; r++) {
      for (var c = 0; c <= n; c++) {
        final owner = state.verticalEdges[r * (n + 1) + c];
        final p1 = dotAt(r, c);
        final p2 = dotAt(r + 1, c);
        if (owner == null) {
          canvas.drawLine(p1, p2, guidePaint);
        } else {
          final isLast = state.lastMove ==
              DotsMove(isHorizontal: false, row: r, col: c);
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..color = owner == 0 ? p0Color : p1Color
              ..strokeWidth = isLast ? 7 : 5.5
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    // 3. Dots
    final dotPaint = Paint()..color = dotColor;
    for (var r = 0; r <= n; r++) {
      for (var c = 0; c <= n; c++) {
        canvas.drawCircle(dotAt(r, c), 5.5, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotsBoardPainter old) => old.state != state;
}

class DotsAndBoxesLocalScreen extends ConsumerStatefulWidget {
  const DotsAndBoxesLocalScreen({
    super.key,
    required this.mode,
    this.gridBoxes = 4,
  });

  final GameMode mode;
  final int gridBoxes;

  @override
  ConsumerState<DotsAndBoxesLocalScreen> createState() =>
      _DotsAndBoxesLocalScreenState();
}

class _DotsAndBoxesLocalScreenState
    extends ConsumerState<DotsAndBoxesLocalScreen>
    with LocalMatchRecorderMixin {
  late DotsAndBoxesState _state;
  bool _aiThinking = false;

  bool get _vsAi => widget.mode == GameMode.soloAi;

  @override
  void initState() {
    super.initState();
    _state = DotsAndBoxesState.initial(gridBoxes: widget.gridBoxes);
  }

  void _recordIfFinished() {
    if (!_state.isGameOver) return;
    final isDraw = _state.isDraw;
    final isWin = !isDraw && _state.winnerIndex == 0;
    unawaited(
      recordCompletedMatchOnce(
        gameType: GameType.dotsAndBoxes,
        mode: widget.mode,
        opponentName: _vsAi ? 'Old School AI' : 'Player 2',
        isWin: isWin,
        isDraw: isDraw,
        myScore: _state.scores[0],
        opponentScore: _state.scores[1],
      ),
    );
  }

  void _handleMove(DotsMove move) {
    if (_aiThinking || !DotsAndBoxesEngine.isValidMove(_state, move)) return;
    ref.read(feedbackServiceProvider).playTap();
    setState(() {
      _state = DotsAndBoxesEngine.applyMove(_state, move);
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
      await Future.delayed(const Duration(milliseconds: 360));
      if (!mounted || _state.isGameOver) break;
      final move = DotsAndBoxesEngine.pickAiMove(_state);
      ref.read(feedbackServiceProvider).playTap();
      setState(() {
        _state = DotsAndBoxesEngine.applyMove(_state, move);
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
      _state = DotsAndBoxesState.initial(gridBoxes: widget.gridBoxes);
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
            ? 'Old School AI is drawing...'
            : "${_state.currentPlayerIndex == 0 ? p1 : p2}'s Turn");

    final accent = _state.isGameOver
        ? colors.accentGreen
        : (_state.currentPlayerIndex == 0
            ? colors.accentBlue
            : colors.accentCoral);

    return GamePlayShell(
      gameType: GameType.dotsAndBoxes,
      modeLabel:
          '${widget.mode.label} • ${widget.gridBoxes}×${widget.gridBoxes}',
      turnLabel: turnLabel,
      turnAccent: accent,
      isGameOver: _state.isGameOver,
      onRestart: _rematch,
      onRules: () => context.push('/games/${GameType.dotsAndBoxes.id}/rules'),
      scorePill: NotebookBadge(
        label: '$p1: ${_state.scores[0]}  •  $p2: ${_state.scores[1]}',
        color: colors.ink,
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
                child: DotsAndBoxesBoard(
                  state: _state,
                  canInteract:
                      !_aiThinking && (!_vsAi || _state.currentPlayerIndex == 0),
                  onMove: _handleMove,
                ),
              ),
            ),
          ),
          if (_state.isGameOver) ...[
            const SizedBox(height: 12),
            MatchResultCard(
              title: _state.isDraw
                  ? 'Tie Game!'
                  : '${_state.winnerIndex == 0 ? p1 : p2} Wins!',
              subtitle:
                  'Boxes claimed — $p1: ${_state.scores[0]}, $p2: ${_state.scores[1]}',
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
