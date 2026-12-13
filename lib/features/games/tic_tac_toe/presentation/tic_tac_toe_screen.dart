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
import 'package:the_notebook_club/features/games/tic_tac_toe/domain/tic_tac_toe_engine.dart';

class TicTacToeBoard extends StatelessWidget {
  const TicTacToeBoard({
    super.key,
    required this.state,
    required this.canInteract,
    required this.onCellTap,
  });

  final TicTacToeState state;
  final bool canInteract;
  final ValueChanged<int> onCellTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return AspectRatio(
      aspectRatio: 1,
      child: SketchCard(
        padding: const EdgeInsets.all(14),
        child: Stack(
          children: [
            GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 9,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemBuilder: (context, idx) {
                final symbol = state.board[idx];
                final isWinCell = state.winningLine.contains(idx);
                final color = symbol == 'X'
                    ? colors.accentBlue
                    : colors.accentCoral;

                return Semantics(
                  label: 'Cell ${idx + 1}: ${symbol ?? "empty"}',
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: (!canInteract || symbol != null || state.isGameOver)
                        ? null
                        : () => onCellTap(idx),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isWinCell
                            ? colors.accentAmber.withValues(alpha: 0.22)
                            : colors.paperAlt.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isWinCell
                              ? colors.accentAmber
                              : colors.borderSketch.withValues(alpha: 0.45),
                          width: isWinCell ? 2.2 : 1.4,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          symbol ?? '',
                          style: NotebookTheme.handwritten(
                            fontSize: 52,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (state.winningLine.length == 3)
              IgnorePointer(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _WinLinePainter(
                    line: state.winningLine,
                    color: state.winnerIndex == 0
                        ? colors.accentBlue
                        : colors.accentCoral,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WinLinePainter extends CustomPainter {
  _WinLinePainter({required this.line, required this.color});
  final List<int> line;
  final Color color;

  Offset _centerOf(int idx, Size size) {
    final row = idx ~/ 3;
    final col = idx % 3;
    final cellW = size.width / 3;
    final cellH = size.height / 3;
    return Offset(col * cellW + cellW / 2, row * cellH + cellH / 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p1 = _centerOf(line.first, size);
    final p2 = _centerOf(line.last, size);
    final paint = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(p1, p2, paint);
  }

  @override
  bool shouldRepaint(covariant _WinLinePainter old) =>
      old.line != line || old.color != color;
}

class TicTacToeLocalScreen extends ConsumerStatefulWidget {
  const TicTacToeLocalScreen({
    super.key,
    required this.mode,
    this.hardAi = true,
  });

  final GameMode mode;
  final bool hardAi;

  @override
  ConsumerState<TicTacToeLocalScreen> createState() =>
      _TicTacToeLocalScreenState();
}

class _TicTacToeLocalScreenState extends ConsumerState<TicTacToeLocalScreen>
    with LocalMatchRecorderMixin {
  TicTacToeState _state = TicTacToeState.initial();
  bool _aiThinking = false;

  bool get _vsAi => widget.mode == GameMode.soloAi;

  void _recordIfFinished() {
    if (!_state.isGameOver) return;
    final isDraw = _state.isDraw;
    final isWin = !isDraw && _state.winnerIndex == 0;
    unawaited(
      recordCompletedMatchOnce(
        gameType: GameType.ticTacToe,
        mode: widget.mode,
        opponentName: _vsAi ? 'Old School AI' : 'Player 2',
        isWin: isWin,
        isDraw: isDraw,
        myScore: isWin ? 1 : 0,
        opponentScore: (!isDraw && _state.winnerIndex == 1) ? 1 : 0,
      ),
    );
  }

  void _handleTap(int index) {
    if (_aiThinking || !TicTacToeEngine.isValidMove(_state, index)) return;
    ref.read(feedbackServiceProvider).playTap();
    setState(() {
      _state = TicTacToeEngine.applyMove(_state, index);
    });
    if (_state.isGameOver) {
      ref.read(feedbackServiceProvider).playWin();
      _recordIfFinished();
      return;
    }

    if (_vsAi && _state.currentPlayerIndex == 1) {
      _triggerAi();
    }
  }

  Future<void> _triggerAi() async {
    setState(() => _aiThinking = true);
    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final move = TicTacToeEngine.pickAiMove(_state, hard: widget.hardAi);
    if (move >= 0) {
      ref.read(feedbackServiceProvider).playTap();
      setState(() {
        _state = TicTacToeEngine.applyMove(_state, move);
        _aiThinking = false;
      });
      if (_state.isGameOver) {
        ref.read(feedbackServiceProvider).playWin();
        _recordIfFinished();
      }
    } else {
      setState(() => _aiThinking = false);
    }
  }

  void _rematch() {
    ref.read(feedbackServiceProvider).playFlip();
    resetMatchRecording();
    setState(() {
      _aiThinking = false;
      _state = TicTacToeState.initial(
        sessionWins: _state.sessionWins,
        sessionDraws: _state.sessionDraws,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final p1Name = _vsAi ? 'You (X)' : 'Player 1 (X)';
    final p2Name = _vsAi ? 'Old School AI (O)' : 'Player 2 (O)';

    final turnLabel = _state.isGameOver
        ? (_state.isDraw
            ? "It's a Draw!"
            : '${_state.winnerIndex == 0 ? p1Name : p2Name} Wins!')
        : (_aiThinking
            ? 'Old School AI is thinking...'
            : "${_state.currentPlayerIndex == 0 ? p1Name : p2Name}'s Turn");

    final turnAccent = _state.isGameOver
        ? colors.accentGreen
        : (_state.currentPlayerIndex == 0
            ? colors.accentBlue
            : colors.accentCoral);

    return GamePlayShell(
      gameType: GameType.ticTacToe,
      modeLabel: widget.mode.label,
      turnLabel: turnLabel,
      turnAccent: turnAccent,
      isGameOver: _state.isGameOver,
      onRestart: _rematch,
      onRules: () => context.push('/games/${GameType.ticTacToe.id}/rules'),
      scorePill: NotebookBadge(
        label:
            'X: ${_state.sessionWins[0]}  •  O: ${_state.sessionWins[1]}  •  D: ${_state.sessionDraws}',
        color: colors.ink,
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380, maxHeight: 380),
                child: TicTacToeBoard(
                  state: _state,
                  canInteract:
                      !_aiThinking && (!_vsAi || _state.currentPlayerIndex == 0),
                  onCellTap: _handleTap,
                ),
              ),
            ),
          ),
          if (_state.isGameOver) ...[
            const SizedBox(height: 12),
            MatchResultCard(
              title: _state.isDraw
                  ? 'Tie Game!'
                  : '${_state.winnerIndex == 0 ? p1Name : p2Name} Wins!',
              subtitle:
                  'Session tally — X: ${_state.sessionWins[0]}, O: ${_state.sessionWins[1]}, Draws: ${_state.sessionDraws}',
              accentColor: turnAccent,
              onRematch: _rematch,
              onExit: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    );
  }
}
