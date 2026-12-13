import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/games/battleship/presentation/battleship_screen.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/hangman/presentation/hangman_screen.dart';
import 'package:the_notebook_club/features/games/npat/presentation/npat_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/interactive_tutorial_screen.dart';
import 'package:the_notebook_club/features/games/sos/presentation/sos_screen.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      theme: NotebookTheme.light(),
      home: child,
    ),
  );
}

void main() {
  testWidgets('TicTacToeLocalScreen plays Pass & Play move', (tester) async {
    await tester.pumpWidget(
      _wrap(const TicTacToeLocalScreen(mode: GameMode.passAndPlay)),
    );
    await tester.pumpAndSettle();
    expect(find.text("Player 1 (X)'s Turn"), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Cell 1: empty'));
    await tester.pumpAndSettle();
    expect(find.text('X'), findsOneWidget);
    expect(find.text("Player 2 (O)'s Turn"), findsOneWidget);
  });

  testWidgets('All six local game screens and tutorials render without error',
      (tester) async {
    for (final screen in [
      const SosLocalScreen(mode: GameMode.passAndPlay, gridSize: 3),
      const DotsAndBoxesLocalScreen(mode: GameMode.passAndPlay, gridBoxes: 3),
      const HangmanLocalScreen(mode: GameMode.soloAi, category: 'Animals'),
      const NpatLocalScreen(
          mode: GameMode.soloAi, totalRounds: 1, roundSeconds: 30),
      const BattleshipLocalScreen(mode: GameMode.soloAi, boardSize: 8),
      const InteractiveTutorialScreen(gameType: GameType.sos),
    ]) {
      await tester.pumpWidget(_wrap(screen));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });
}
