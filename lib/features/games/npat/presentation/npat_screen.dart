import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/shared/presentation/local_match_recorder.dart';

class NpatBoard extends StatelessWidget {
  const NpatBoard({
    super.key,
    required this.state,
    required this.myPlayerId,
    required this.playerNames,
    required this.secondsLeft,
    required this.controllers,
    required this.onSubmitAnswers,
    required this.onToggleDispute,
    required this.onFinalizeRound,
    this.isHostOrLocal = true,
  });

  final NpatState state;
  final String myPlayerId;
  final Map<String, String> playerNames;
  final int secondsLeft;
  final Map<String, TextEditingController> controllers;
  final VoidCallback onSubmitAnswers;
  final void Function(String targetPlayerId, String categoryKey) onToggleDispute;
  final VoidCallback onFinalizeRound;
  final bool isHostOrLocal;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final hasSubmitted = state.submittedPlayers.contains(myPlayerId);

    if (state.phase == NpatPhase.answering) {
      return SingleChildScrollView(
        child: Column(
          children: [
            SketchCard(
              backgroundColor: colors.accentAmber.withValues(alpha: 0.12),
              borderColor: colors.accentAmber,
              child: Row(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: colors.paperCard,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.accentAmber, width: 2),
                    ),
                    child: Center(
                      child: Text(
                        state.currentLetter,
                        style: NotebookTheme.handwritten(
                          fontSize: 34,
                          color: colors.accentAmber,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Round ${state.currentRound} of ${state.config.totalRounds}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Start every word with "${state.currentLetter}"',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  NotebookBadge(
                    label: '${secondsLeft}s',
                    icon: Icons.timer_outlined,
                    color: secondsLeft <= 10
                        ? colors.accentCoral
                        : colors.accentBlue,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SketchCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...NpatCategory.values.map((cat) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(
                        controller: controllers[cat.key],
                        enabled: !hasSubmitted,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: '${cat.label} (${state.currentLetter}...)',
                          hintText: 'Enter a ${cat.label.toLowerCase()}',
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                  InkButton(
                    label: hasSubmitted
                        ? 'Answers Locked — Waiting for others...'
                        : 'Submit Round Answers',
                    icon: hasSubmitted
                        ? Icons.hourglass_top_rounded
                        : Icons.check_circle_outline_rounded,
                    color: colors.accentAmber,
                    expanded: true,
                    onPressed: hasSubmitted ? null : onSubmitAnswers,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (state.phase == NpatPhase.disputeReview) {
      final previewScores = NpatEngine.computeRoundScores(state);
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SketchCard(
              backgroundColor: colors.accentBlue.withValues(alpha: 0.1),
              borderColor: colors.accentBlue,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Review & Disputes — Letter "${state.currentLetter}"',
                    style: NotebookTheme.handwritten(
                      fontSize: 24,
                      color: colors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Tap any questionable answer to flag/reject it (0 pts) before finalizing round scores.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ...NpatCategory.values.map((cat) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cat.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...state.totalScores.keys.map((pid) {
                        final ans = state.currentAnswers[pid]?[cat.key] ?? '';
                        final disputed = state.currentDisputes
                            .contains('$pid:${cat.key}');
                        final validFormat = NpatEngine.isBasicValidAnswer(
                          ans,
                          state.currentLetter,
                        );
                        final accepted = !disputed && validFormat;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${playerNames[pid] ?? pid}: ${ans.isEmpty ? "—" : ans}',
                            style: TextStyle(
                              decoration: disputed
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: accepted ? colors.ink : colors.accentCoral,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            !validFormat
                                ? 'Auto-invalid (blank or wrong letter)'
                                : (disputed
                                    ? 'Disputed / Rejected (0 pts)'
                                    : 'Valid'),
                          ),
                          trailing: validFormat
                              ? TextButton(
                                  onPressed: () =>
                                      onToggleDispute(pid, cat.key),
                                  child: Text(disputed ? 'Restore' : 'Dispute'),
                                )
                              : null,
                        );
                      }),
                    ],
                  ),
                ),
              );
            }),
            SketchCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Projected Round Points',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    children: previewScores.entries
                        .map((e) => NotebookBadge(
                              label:
                                  '${playerNames[e.key] ?? e.key}: +${e.value}',
                              color: colors.accentGreen,
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  if (isHostOrLocal)
                    InkButton(
                      label: state.currentRound >= state.config.totalRounds
                          ? 'Finalize Match Scores'
                          : 'Confirm & Next Round',
                      icon: Icons.arrow_forward_rounded,
                      color: colors.accentGreen,
                      expanded: true,
                      onPressed: onFinalizeRound,
                    )
                  else
                    const Text('Waiting for host to confirm round scores...'),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Finished standings
    return SingleChildScrollView(
      child: SketchCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Final Standings',
              style: NotebookTheme.handwritten(fontSize: 26, color: colors.ink),
            ),
            const SizedBox(height: 10),
            ...state.totalScores.entries.map((e) => ListTile(
                  leading: Icon(
                    state.winnerIds.contains(e.key)
                        ? Icons.emoji_events_rounded
                        : Icons.person_outline_rounded,
                    color: state.winnerIds.contains(e.key)
                        ? colors.accentAmber
                        : colors.inkMuted,
                  ),
                  title: Text(playerNames[e.key] ?? e.key),
                  trailing: Text(
                    '${e.value} pts',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }
}

class NpatLocalScreen extends ConsumerStatefulWidget {
  const NpatLocalScreen({
    super.key,
    required this.mode,
    this.totalRounds = 3,
    this.roundSeconds = 60,
  });

  final GameMode mode;
  final int totalRounds;
  final int roundSeconds;

  @override
  ConsumerState<NpatLocalScreen> createState() => _NpatLocalScreenState();
}

class _NpatLocalScreenState extends ConsumerState<NpatLocalScreen>
    with LocalMatchRecorderMixin {
  late NpatState _state;
  late int _secondsLeft;
  Timer? _timer;
  int _activeLocalPlayer = 0;
  bool _passCurtain = false;

  final Map<String, TextEditingController> _controllers = {
    for (final c in NpatCategory.values) c.key: TextEditingController(),
  };

  bool get _vsAi => widget.mode == GameMode.soloAi;
  List<String> get _playerIds => const ['p1', 'p2'];
  Map<String, String> get _playerNames => {
        'p1': _vsAi ? 'You' : 'Player 1',
        'p2': _vsAi ? 'Old School AI' : 'Player 2',
      };

  @override
  void initState() {
    super.initState();
    _initMatch();
  }

  void _initMatch() {
    resetMatchRecording();
    _state = NpatState.initial(
      playerIds: _playerIds,
      config: NpatConfig(
        totalRounds: widget.totalRounds,
        roundSeconds: widget.roundSeconds,
      ),
    );
    _clearInputs();
    _activeLocalPlayer = 0;
    _passCurtain = false;
    _startRoundTimer();
  }

  void _clearInputs() {
    for (final c in _controllers.values) {
      c.clear();
    }
  }

  void _startRoundTimer() {
    _timer?.cancel();
    _secondsLeft = widget.roundSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_state.phase != NpatPhase.answering || _passCurtain) return;
      if (_secondsLeft <= 1) {
        t.cancel();
        _submitCurrentPlayer();
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submitCurrentPlayer() {
    _timer?.cancel();
    ref.read(feedbackServiceProvider).playTap();

    final answers = {
      for (final c in NpatCategory.values) c.key: _controllers[c.key]!.text,
    };
    final pid = _playerIds[_activeLocalPlayer];

    var next = NpatEngine.submitAnswers(
      _state,
      playerId: pid,
      answers: answers,
      allPlayerIds: _playerIds,
    );

    if (_vsAi) {
      final aiAns = NpatEngine.generateAiAnswers(next.currentLetter);
      next = NpatEngine.submitAnswers(
        next,
        playerId: 'p2',
        answers: aiAns,
        allPlayerIds: _playerIds,
      );
      setState(() => _state = next);
      return;
    }

    // Pass-and-Play: hand off to Player 2 before revealing answers
    if (_activeLocalPlayer == 0) {
      _clearInputs();
      setState(() {
        _state = next;
        _activeLocalPlayer = 1;
        _passCurtain = true;
      });
    } else {
      setState(() => _state = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final activePid = _playerIds[_activeLocalPlayer];

    if (_passCurtain) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pass Device')),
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
                      Icon(Icons.swap_horiz_rounded,
                          size: 48, color: colors.accentAmber),
                      const SizedBox(height: 10),
                      Text(
                        'Pass to Player 2',
                        style: NotebookTheme.handwritten(
                          fontSize: 28,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Player 1’s answers are hidden. Tap Ready when Player 2 has the screen.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      InkButton(
                        label: 'Ready — Start Player 2 Timer',
                        color: colors.accentAmber,
                        onPressed: () {
                          setState(() => _passCurtain = false);
                          _startRoundTimer();
                        },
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

    final turnLabel = _state.isGameOver
        ? 'Match Complete!'
        : _state.phase == NpatPhase.disputeReview
            ? 'Review Round ${_state.currentRound} Answers'
            : "${_playerNames[activePid]}'s Round (${_state.currentLetter})";

    return GamePlayShell(
      gameType: GameType.npat,
      modeLabel: widget.mode.label,
      turnLabel: turnLabel,
      turnAccent: _state.isGameOver ? colors.accentGreen : colors.accentAmber,
      isGameOver: _state.isGameOver,
      onRestart: () => setState(_initMatch),
      onRules: () => context.push('/games/${GameType.npat.id}/rules'),
      scorePill: NotebookBadge(
        label:
            '${_playerNames['p1']}: ${_state.totalScores['p1'] ?? 0} • ${_playerNames['p2']}: ${_state.totalScores['p2'] ?? 0}',
        color: colors.ink,
      ),
      body: Column(
        children: [
          Expanded(
            child: NpatBoard(
              state: _state,
              myPlayerId: activePid,
              playerNames: _playerNames,
              secondsLeft: _secondsLeft,
              controllers: _controllers,
              onSubmitAnswers: _submitCurrentPlayer,
              onToggleDispute: (targetPid, catKey) {
                setState(() {
                  _state = NpatEngine.toggleDispute(
                    _state,
                    targetPlayerId: targetPid,
                    categoryKey: catKey,
                  );
                });
              },
              onFinalizeRound: () {
                ref.read(feedbackServiceProvider).playFlip();
                final next = NpatEngine.finalizeRound(_state);
                _clearInputs();
                setState(() {
                  _state = next;
                  _activeLocalPlayer = 0;
                });
                if (next.isGameOver) {
                  ref.read(feedbackServiceProvider).playWin();
                  final p1Score = next.totalScores['p1'] ?? 0;
                  final p2Score = next.totalScores['p2'] ?? 0;
                  final isDraw = next.winnerIds.length > 1;
                  final isWin = !isDraw && next.winnerIds.contains('p1');
                  unawaited(
                    recordCompletedMatchOnce(
                      gameType: GameType.npat,
                      mode: widget.mode,
                      opponentName: _vsAi ? 'Old School AI' : 'Player 2',
                      isWin: isWin,
                      isDraw: isDraw,
                      myScore: p1Score,
                      opponentScore: p2Score,
                    ),
                  );
                } else {
                  _startRoundTimer();
                }
              },
            ),
          ),
          if (_state.isGameOver) ...[
            const SizedBox(height: 12),
            MatchResultCard(
              title: _state.winnerIds.length > 1
                  ? 'Tie Match!'
                  : '${_playerNames[_state.winnerIds.first]} Wins!',
              subtitle:
                  'Final — ${_playerNames['p1']}: ${_state.totalScores['p1']} pts, ${_playerNames['p2']}: ${_state.totalScores['p2']} pts',
              accentColor: colors.accentGreen,
              onRematch: () => setState(_initMatch),
              onExit: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    );
  }
}
