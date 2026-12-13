import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/sos/domain/sos_engine.dart';

void main() {
  group('SosEngine', () {
    test('awards multiple SOS points on single move and grants extra turn', () {
      var state = SosState.initial(gridSize: 3, extraTurnOnScore: true);
      // Set up:
      // S _ S  (row 0: 0='S', 2='S')
      // _ _ _
      // S _ S  (row 2: 6='S', 8='S')
      // Placing 'O' at center (4) forms TWO diagonal SOS: 0-4-8 and 2-4-6!
      state = SosEngine.applyMove(state, const SosMove(index: 0, letter: 'S')); // P0
      state = SosEngine.applyMove(state, const SosMove(index: 2, letter: 'S')); // P1
      state = SosEngine.applyMove(state, const SosMove(index: 6, letter: 'S')); // P0
      state = SosEngine.applyMove(state, const SosMove(index: 8, letter: 'S')); // P1
      expect(state.currentPlayerIndex, 0);

      state = SosEngine.applyMove(state, const SosMove(index: 4, letter: 'O')); // P0
      expect(state.scores[0], 2);
      expect(state.segments.length, 2);
      expect(state.currentPlayerIndex, 0); // Extra turn granted
    });

    test('switches turns on score when extraTurnOnScore is false', () {
      var state = SosState.initial(gridSize: 3, extraTurnOnScore: false);
      state = SosEngine.applyMove(state, const SosMove(index: 0, letter: 'S')); // P0
      state = SosEngine.applyMove(state, const SosMove(index: 1, letter: 'O')); // P1
      state = SosEngine.applyMove(state, const SosMove(index: 2, letter: 'S')); // P0 scores
      expect(state.scores[0], 1);
      expect(state.currentPlayerIndex, 1);
    });

    test('completes full 3x3 game and determines winner', () {
      var state = SosState.initial(gridSize: 3);
      while (!state.isGameOver) {
        final move = SosEngine.pickAiMove(state);
        state = SosEngine.applyMove(state, move);
      }
      expect(state.board.every((e) => e != null), isTrue);
      expect(state.isGameOver, isTrue);
    });
  });
}
