import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/hangman/domain/hangman_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/shared/presentation/local_match_recorder.dart';

class HangmanBoard extends StatelessWidget {
  const HangmanBoard({
    super.key,
    required this.state,
    required this.canGuess,
    required this.onGuess,
  });

  final HangmanState state;
  final bool canGuess;
  final ValueChanged<String> onGuess;

  static const List<List<String>> _rows = [
    ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'],
    ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'],
    ['Z', 'X', 'C', 'V', 'B', 'N', 'M'],
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final guessedSet = state.guessedLetters.toSet();
    final wrongSet = state.wrongLetters;

    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (!canGuess || state.isGameOver) return KeyEventResult.ignored;
        if (event is KeyDownEvent) {
          final label = event.logicalKey.keyLabel.toUpperCase();
          if (label.length == 1 &&
              RegExp(r'^[A-Z]$').hasMatch(label) &&
              !guessedSet.contains(label)) {
            onGuess(label);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: SingleChildScrollView(
        child: Column(
          children: [
            SketchCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        NotebookBadge(
                          label: state.category,
                          color: colors.accentPurple,
                        ),
                        NotebookBadge(
                          label:
                              'Attempts left: ${state.remainingAttempts}/${state.maxWrongGuesses}',
                          color: state.remainingAttempts <= 2
                              ? colors.accentCoral
                              : colors.accentGreen,
                        ),
                      ],
                    ),
                  ),
                  if (state.hint != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Hint: ${state.hint}',
                      style: TextStyle(
                        color: colors.inkMuted,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: 170,
                    height: 155,
                    child: CustomPaint(
                      painter: _GallowsPainter(
                        wrongCount: state.wrongGuesses,
                        inkColor: colors.ink,
                        dangerColor: colors.accentCoral,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: List.generate(state.wordLength, (i) {
                      final letter = state.maskedLetters[i];
                      final missedReveal = letter == null &&
                          state.isLost &&
                          state.revealedAnswer != null &&
                          i < state.revealedAnswer!.length;
                      final display = missedReveal
                          ? state.revealedAnswer![i]
                          : (letter ?? '');

                      return Container(
                        width: 34,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.paperAlt.withValues(alpha: 0.6),
                          border: Border(
                            bottom: BorderSide(
                              color: missedReveal
                                  ? colors.accentCoral
                                  : colors.ink,
                              width: 2.5,
                            ),
                          ),
                        ),
                        child: Text(
                          display,
                          style: NotebookTheme.handwritten(
                            fontSize: 28,
                            color: missedReveal
                                ? colors.accentCoral
                                : colors.ink,
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SketchCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Column(
                children: _rows.map((row) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      alignment: WrapAlignment.center,
                      children: row.map((letter) {
                        final used = guessedSet.contains(letter);
                        final isWrong = wrongSet.contains(letter);
                        final isCorrect = used && !isWrong;

                        return SizedBox(
                          width: 34,
                          height: 40,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                              backgroundColor: isCorrect
                                  ? colors.accentGreen.withValues(alpha: 0.2)
                                  : isWrong
                                      ? colors.accentCoral.withValues(alpha: 0.16)
                                      : colors.paperCard,
                              side: BorderSide(
                                color: isCorrect
                                    ? colors.accentGreen
                                    : isWrong
                                        ? colors.accentCoral
                                        : colors.borderSketch,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: (!canGuess || used || state.isGameOver)
                                ? null
                                : () => onGuess(letter),
                            child: Text(
                              letter,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: used ? colors.inkMuted : colors.ink,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GallowsPainter extends CustomPainter {
  _GallowsPainter({
    required this.wrongCount,
    required this.inkColor,
    required this.dangerColor,
  });

  final int wrongCount;
  final Color inkColor;
  final Color dangerColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gallowsPaint = Paint()
      ..color = inkColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    // Base, vertical post, top beam, rope
    canvas.drawLine(Offset(18, size.height - 8),
        Offset(size.width * 0.6, size.height - 8), gallowsPaint);
    canvas.drawLine(
        Offset(42, size.height - 8), const Offset(42, 14), gallowsPaint);
    canvas.drawLine(
        const Offset(42, 14), Offset(size.width * 0.68, 14), gallowsPaint);
    canvas.drawLine(Offset(size.width * 0.68, 14),
        Offset(size.width * 0.68, 34), gallowsPaint);

    final bodyPaint = Paint()
      ..color = wrongCount >= 6 ? dangerColor : inkColor
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final cx = size.width * 0.68;
    if (wrongCount >= 1) {
      canvas.drawCircle(Offset(cx, 48), 14, bodyPaint);
    }
    if (wrongCount >= 2) {
      canvas.drawLine(Offset(cx, 62), Offset(cx, 102), bodyPaint);
    }
    if (wrongCount >= 3) {
      canvas.drawLine(Offset(cx, 72), Offset(cx - 20, 90), bodyPaint);
    }
    if (wrongCount >= 4) {
      canvas.drawLine(Offset(cx, 72), Offset(cx + 20, 90), bodyPaint);
    }
    if (wrongCount >= 5) {
      canvas.drawLine(Offset(cx, 102), Offset(cx - 18, 130), bodyPaint);
    }
    if (wrongCount >= 6) {
      canvas.drawLine(Offset(cx, 102), Offset(cx + 18, 130), bodyPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GallowsPainter old) =>
      old.wrongCount != wrongCount;
}

class HangmanLocalScreen extends ConsumerStatefulWidget {
  const HangmanLocalScreen({
    super.key,
    required this.mode,
    this.category = 'Animals',
  });

  final GameMode mode;
  final String category;

  @override
  ConsumerState<HangmanLocalScreen> createState() => _HangmanLocalScreenState();
}

class _HangmanLocalScreenState extends ConsumerState<HangmanLocalScreen>
    with LocalMatchRecorderMixin {
  HangmanState? _state;
  final _wordCtrl = TextEditingController();
  final _hintCtrl = TextEditingController();
  String? _setupError;

  bool get _isFriendChallenge => widget.mode == GameMode.passAndPlay;

  @override
  void initState() {
    super.initState();
    if (!_isFriendChallenge) {
      _startSoloWord();
    }
  }

  @override
  void dispose() {
    _wordCtrl.dispose();
    _hintCtrl.dispose();
    super.dispose();
  }

  void _startSoloWord() {
    resetMatchRecording();
    final word = HangmanWordBank.pickWord(widget.category);
    setState(() {
      _state = HangmanState.createLocal(
        category: widget.category,
        secretWord: word,
      );
    });
  }

  void _startCustomWord() {
    try {
      final s = HangmanState.createLocal(
        category: 'Friend Challenge',
        secretWord: _wordCtrl.text,
        hint: _hintCtrl.text,
      );
      resetMatchRecording();
      _wordCtrl.clear();
      _hintCtrl.clear();
      setState(() {
        _setupError = null;
        _state = s;
      });
    } catch (e) {
      setState(() => _setupError = 'Enter 3–18 letters (A–Z only).');
    }
  }

  void _guess(String letter) {
    final s = _state;
    if (s == null || !HangmanEngine.isValidGuess(s, letter)) return;
    final next = HangmanEngine.applyGuess(s, letter);
    if (next.wrongGuesses > s.wrongGuesses) {
      ref.read(feedbackServiceProvider).playError();
    } else {
      ref.read(feedbackServiceProvider).playTap();
    }
    if (next.isWon) {
      ref.read(feedbackServiceProvider).playWin();
    }
    setState(() => _state = next);
    if (next.isGameOver) {
      unawaited(
        recordCompletedMatchOnce(
          gameType: GameType.hangman,
          mode: widget.mode,
          opponentName: _isFriendChallenge ? 'Challenger' : 'Word Bank',
          isWin: next.isWon,
          isDraw: false,
          myScore: next.isWon ? 1 : 0,
          opponentScore: next.isLost ? 1 : 0,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final s = _state;

    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Hangman — Friend Challenge')),
        body: RuledPaperBackground(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SketchCard(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Challenger Setup',
                        style: NotebookTheme.handwritten(
                          fontSize: 28,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Type a secret word while your friend looks away, then hand over the device!',
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _wordCtrl,
                        obscureText: true,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Secret Word (A–Z)',
                          hintText: 'e.g. TELESCOPE',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _hintCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Optional Hint',
                          hintText: 'e.g. Used to look at stars',
                        ),
                      ),
                      if (_setupError != null) ...[
                        const SizedBox(height: 8),
                        Text(_setupError!,
                            style: TextStyle(color: colors.accentCoral)),
                      ],
                      const SizedBox(height: 16),
                      InkButton(
                        label: 'Lock Word & Start',
                        icon: Icons.lock_rounded,
                        color: colors.accentPurple,
                        onPressed: _startCustomWord,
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

    final turnLabel = s.isWon
        ? 'You solved it! (${s.revealedAnswer})'
        : s.isLost
            ? 'Out of attempts! Word was ${s.revealedAnswer}'
            : 'Guess a letter (${s.remainingAttempts} tries left)';

    final accent = s.isWon
        ? colors.accentGreen
        : (s.isLost ? colors.accentCoral : colors.accentPurple);

    return GamePlayShell(
      gameType: GameType.hangman,
      modeLabel: widget.mode.label,
      turnLabel: turnLabel,
      turnAccent: accent,
      isGameOver: s.isGameOver,
      onRestart: () {
        if (_isFriendChallenge) {
          resetMatchRecording();
          setState(() => _state = null);
        } else {
          _startSoloWord();
        }
      },
      onRules: () => context.push('/games/${GameType.hangman.id}/rules'),
      body: Column(
        children: [
          Expanded(
            child: HangmanBoard(
              state: s,
              canGuess: !s.isGameOver,
              onGuess: _guess,
            ),
          ),
          if (s.isGameOver) ...[
            const SizedBox(height: 12),
            MatchResultCard(
              title: s.isWon ? 'Word Uncovered!' : 'Better Luck Next Page!',
              subtitle: 'Secret word: ${s.revealedAnswer ?? ""}',
              accentColor: accent,
              onRematch: () {
                if (_isFriendChallenge) {
                  resetMatchRecording();
                  setState(() => _state = null);
                } else {
                  _startSoloWord();
                }
              },
              onExit: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    );
  }
}
