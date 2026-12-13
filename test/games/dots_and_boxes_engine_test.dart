import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/domain/dots_and_boxes_engine.dart';

void main() {
  group('DotsAndBoxesEngine', () {
    test('claims completed box and grants extra turn', () {
      var state = DotsAndBoxesState.initial(gridBoxes: 2);
      // Close top-left box (0,0)
      state = DotsAndBoxesEngine.applyMove(
          state, const DotsMove(isHorizontal: true, row: 0, col: 0)); // P0
      state = DotsAndBoxesEngine.applyMove(
          state, const DotsMove(isHorizontal: true, row: 1, col: 0)); // P1
      state = DotsAndBoxesEngine.applyMove(
          state, const DotsMove(isHorizontal: false, row: 0, col: 0)); // P0
      expect(state.currentPlayerIndex, 1);

      state = DotsAndBoxesEngine.applyMove(
          state, const DotsMove(isHorizontal: false, row: 0, col: 1)); // P1 closes!
      expect(state.scores[1], 1);
      expect(state.boxes[0], 1);
      expect(state.currentPlayerIndex, 1); // Bonus turn
    });

    test('completes full 2x2 game with AI and totals equal 4 boxes', () {
      var state = DotsAndBoxesState.initial(gridBoxes: 2);
      while (!state.isGameOver) {
        final move = DotsAndBoxesEngine.pickAiMove(state);
        state = DotsAndBoxesEngine.applyMove(state, move);
      }
      expect(state.scores[0] + state.scores[1], 4);
      expect(state.boxes.every((b) => b != null), isTrue);
    });

    test('claims two adjacent boxes in one shared edge move and roundtrips JSON', () {
      var state = DotsAndBoxesState.initial(gridBoxes: 2);
      // Draw outer 3 sides of box (0,0) and outer 3 sides of box (0,1), leaving shared v(0,1)
      final setupMoves = [
        const DotsMove(isHorizontal: true, row: 0, col: 0),
        const DotsMove(isHorizontal: true, row: 1, col: 0),
        const DotsMove(isHorizontal: false, row: 0, col: 0),
        const DotsMove(isHorizontal: true, row: 0, col: 1),
        const DotsMove(isHorizontal: true, row: 1, col: 1),
        const DotsMove(isHorizontal: false, row: 0, col: 2),
      ];
      for (final m in setupMoves) {
        state = DotsAndBoxesEngine.applyMove(state, m);
      }
      final prevScore = state.scores[state.currentPlayerIndex];
      state = DotsAndBoxesEngine.applyMove(
          state, const DotsMove(isHorizontal: false, row: 0, col: 1));
      expect(state.scores[state.currentPlayerIndex], prevScore + 2);
      expect(DotsAndBoxesState.fromJson(state.toJson()), state);
    });
  });
}
