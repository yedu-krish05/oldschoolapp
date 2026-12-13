import 'package:flutter/material.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

class InteractiveTutorialScreen extends StatefulWidget {
  const InteractiveTutorialScreen({super.key, required this.gameType});

  final GameType gameType;

  @override
  State<InteractiveTutorialScreen> createState() =>
      _InteractiveTutorialScreenState();
}

class _InteractiveTutorialScreenState extends State<InteractiveTutorialScreen> {
  // Tic-Tac-Toe tutorial state
  List<String?> _tttBoard = ['X', 'X', null, 'O', 'O', null, null, null, null];
  // SOS tutorial state
  List<String?> _sosBoard = ['S', null, 'S', null, null, null, null, null, null];
  String _sosLetter = 'O';
  // Dots tutorial state
  bool _dotsClosed = false;
  // Hangman tutorial state
  final Set<String> _hangmanGuessed = {'N', 'O'};
  // NPAT tutorial state
  final _npatCtrl = TextEditingController();
  bool _npatChecked = false;
  // Battleship tutorial state
  int? _shipTapped;

  bool _stepComplete = false;
  String _feedback = '';

  @override
  void initState() {
    super.initState();
    _feedback = _initialInstruction();
  }

  @override
  void dispose() {
    _npatCtrl.dispose();
    super.dispose();
  }

  String _initialInstruction() {
    switch (widget.gameType) {
      case GameType.ticTacToe:
        return 'Tap the top-right square to complete three X marks in a row!';
      case GameType.sos:
        return 'Select "O" and tap the middle square between the two S letters to score an SOS!';
      case GameType.dotsAndBoxes:
        return 'Three sides of the box are drawn. Tap the dashed right edge to close the box!';
      case GameType.hangman:
        return 'Guess the remaining letters to uncover the word: _ _ T E (Hint: N O T E).';
      case GameType.npat:
        return 'Round letter is "B". Type an Animal starting with B (e.g. Bear) and tap Check!';
      case GameType.battleship:
        return 'Intelligence reports an enemy ship at row 2, col 2 (B2). Tap B2 to fire!';
    }
  }

  void _reset() {
    setState(() {
      _stepComplete = false;
      _tttBoard = ['X', 'X', null, 'O', 'O', null, null, null, null];
      _sosBoard = ['S', null, 'S', null, null, null, null, null, null];
      _sosLetter = 'O';
      _dotsClosed = false;
      _hangmanGuessed
        ..clear()
        ..addAll(['N', 'O']);
      _npatCtrl.clear();
      _npatChecked = false;
      _shipTapped = null;
      _feedback = _initialInstruction();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(widget.gameType);

    return Scaffold(
      appBar: AppBar(title: Text('${entry.shortTitle} Tutorial')),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SketchCard(
                  borderColor:
                      _stepComplete ? colors.accentGreen : entry.accentColor,
                  backgroundColor: _stepComplete
                      ? colors.accentGreen.withValues(alpha: 0.12)
                      : colors.paperCard,
                  child: Row(
                    children: [
                      Icon(
                        _stepComplete
                            ? Icons.check_circle_rounded
                            : Icons.touch_app_rounded,
                        color:
                            _stepComplete ? colors.accentGreen : entry.accentColor,
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _feedback,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SketchCard(
                  padding: const EdgeInsets.all(20),
                  child: _buildInteractiveExercise(colors, entry),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    InkButton(
                      label: 'Try Again',
                      icon: Icons.refresh_rounded,
                      outlined: true,
                      onPressed: _reset,
                    ),
                    const SizedBox(width: 12),
                    InkButton(
                      label: 'Done',
                      icon: Icons.check_rounded,
                      color: entry.accentColor,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInteractiveExercise(
      NotebookColors colors, GameCatalogEntry entry) {
    switch (widget.gameType) {
      case GameType.ticTacToe:
        return Center(
          child: SizedBox(
            width: 240,
            height: 240,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 9,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemBuilder: (context, idx) {
                final val = _tttBoard[idx];
                return InkWell(
                  onTap: _stepComplete || val != null
                      ? null
                      : () {
                          setState(() {
                            _tttBoard[idx] = 'X';
                            if (idx == 2) {
                              _stepComplete = true;
                              _feedback =
                                  'Great move! 3 X marks in a row wins the match!';
                            } else {
                              _feedback =
                                  'Good tap, though square #3 (top-right) wins immediately. Try Reset or tap #3!';
                            }
                          });
                        },
                  child: Container(
                    decoration: BoxDecoration(
                      color: idx == 2 && !_stepComplete
                          ? colors.accentAmber.withValues(alpha: 0.16)
                          : colors.paperAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colors.borderSketch, width: 1.5),
                    ),
                    child: Center(
                      child: Text(
                        val ?? '',
                        style: NotebookTheme.handwritten(
                          fontSize: 34,
                          color: val == 'X'
                              ? colors.accentBlue
                              : colors.accentCoral,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );

      case GameType.sos:
        return Column(
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'S', label: Text('Place S')),
                ButtonSegment(value: 'O', label: Text('Place O')),
              ],
              selected: {_sosLetter},
              onSelectionChanged: (v) => setState(() => _sosLetter = v.first),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 210,
              height: 210,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 9,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemBuilder: (context, idx) {
                  final val = _sosBoard[idx];
                  return InkWell(
                    onTap: _stepComplete || val != null
                        ? null
                        : () {
                            setState(() {
                              _sosBoard[idx] = _sosLetter;
                              if (idx == 1 && _sosLetter == 'O') {
                                _stepComplete = true;
                                _feedback =
                                    'S-O-S scored! You earned +1 point and a bonus turn!';
                              } else {
                                _feedback =
                                    'Try placing "O" in the top-middle cell (between S and S).';
                              }
                            });
                          },
                    child: Container(
                      decoration: BoxDecoration(
                        color: idx == 1 && !_stepComplete
                            ? colors.accentAmber.withValues(alpha: 0.2)
                            : colors.paperAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colors.borderSketch),
                      ),
                      child: Center(
                        child: Text(
                          val ?? '',
                          style: NotebookTheme.handwritten(
                            fontSize: 30,
                            color: colors.ink,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );

      case GameType.dotsAndBoxes:
        return Column(
          children: [
            SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(
                      margin: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _dotsClosed
                            ? colors.accentGreen.withValues(alpha: 0.22)
                            : Colors.transparent,
                        border: Border(
                          top: BorderSide(color: colors.accentBlue, width: 5),
                          left: BorderSide(color: colors.accentBlue, width: 5),
                          bottom: BorderSide(color: colors.accentCoral, width: 5),
                          right: BorderSide(
                            color: _dotsClosed
                                ? colors.accentBlue
                                : colors.inkMuted.withValues(alpha: 0.35),
                            width: 5,
                          ),
                        ),
                      ),
                      child: _dotsClosed
                          ? Center(
                              child: Text(
                                'YOU',
                                style: NotebookTheme.handwritten(
                                  fontSize: 24,
                                  color: colors.accentGreen,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      onTap: _dotsClosed
                          ? null
                          : () {
                              setState(() {
                                _dotsClosed = true;
                                _stepComplete = true;
                                _feedback =
                                    'Box claimed! Closing a box scores 1 point and gives another turn.';
                              });
                            },
                      child: Container(
                        width: 34,
                        height: 120,
                        alignment: Alignment.center,
                        child: const Icon(Icons.touch_app_rounded),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

      case GameType.hangman:
        const word = 'NOTE';
        return Column(
          children: [
            Text(
              word
                  .split('')
                  .map((c) => _hangmanGuessed.contains(c) ? c : '_')
                  .join('  '),
              style: NotebookTheme.mono(fontSize: 30, color: colors.ink),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: ['T', 'E', 'A', 'Z', 'R'].map((ch) {
                final used = _hangmanGuessed.contains(ch);
                return ActionChip(
                  label: Text(ch),
                  onPressed: used || _stepComplete
                      ? null
                      : () {
                          setState(() {
                            _hangmanGuessed.add(ch);
                            if (_hangmanGuessed.contains('T') &&
                                _hangmanGuessed.contains('E')) {
                              _stepComplete = true;
                              _feedback =
                                  'Word solved: NOTE! That’s how Hangman works.';
                            } else if (!word.contains(ch)) {
                              _feedback =
                                  '"$ch" is not in the word (that costs 1 attempt). Try T and E!';
                            }
                          });
                        },
                );
              }).toList(),
            ),
          ],
        );

      case GameType.npat:
        return Column(
          children: [
            const NotebookBadge(label: 'Round Letter: B'),
            const SizedBox(height: 12),
            TextField(
              controller: _npatCtrl,
              decoration: const InputDecoration(
                labelText: 'Animal starting with B',
                hintText: 'e.g. Bear, Badger, Buffalo',
              ),
            ),
            const SizedBox(height: 12),
            InkButton(
              label: 'Check Answer',
              color: entry.accentColor,
              onPressed: () {
                final text = _npatCtrl.text.trim();
                setState(() {
                  _npatChecked = true;
                  if (text.length >= 2 && text.toUpperCase().startsWith('B')) {
                    _stepComplete = true;
                    _feedback =
                        '"$text" starts with B! Unique valid answers score +10 pts.';
                  } else {
                    _feedback =
                        'Answer must be at least 2 letters and start with B.';
                  }
                });
              },
            ),
            if (_npatChecked && !_stepComplete)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Try typing "Bear"!',
                  style: TextStyle(color: colors.accentCoral),
                ),
              ),
          ],
        );

      case GameType.battleship:
        return Center(
          child: SizedBox(
            width: 220,
            height: 220,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 16,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemBuilder: (context, idx) {
                final isTarget = idx == 5; // row 1 col 1 (B2)
                final tapped = _shipTapped == idx;
                return InkWell(
                  onTap: _stepComplete
                      ? null
                      : () {
                          setState(() {
                            _shipTapped = idx;
                            if (isTarget) {
                              _stepComplete = true;
                              _feedback =
                                  'Direct Hit on B2! Keep firing nearby to sink the ship.';
                            } else {
                              _feedback =
                                  'Splash — miss! Tap row 2, column 2 (cell B2).';
                            }
                          });
                        },
                  child: Container(
                    decoration: BoxDecoration(
                      color: tapped
                          ? (isTarget
                              ? colors.accentCoral.withValues(alpha: 0.28)
                              : colors.accentBlue.withValues(alpha: 0.14))
                          : (isTarget
                              ? colors.accentAmber.withValues(alpha: 0.2)
                              : colors.paperAlt),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.borderSketch),
                    ),
                    child: Center(
                      child: tapped
                          ? Icon(
                              isTarget
                                  ? Icons.local_fire_department_rounded
                                  : Icons.water_drop_outlined,
                              color: isTarget
                                  ? colors.accentCoral
                                  : colors.accentBlue,
                            )
                          : Text(
                              '${String.fromCharCode(65 + idx ~/ 4)}${(idx % 4) + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.inkMuted,
                              ),
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
    }
  }
}
