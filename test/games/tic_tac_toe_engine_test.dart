import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/domain/tic_tac_toe_engine.dart';

void main() {
  group('TicTacToeEngine', () {
    test('detects row win and tracks session wins', () {
      var state = TicTacToeState.initial();
      state = TicTacToeEngine.applyMove(state, 0); // X
      state = TicTacToeEngine.applyMove(state, 3); // O
      state = TicTacToeEngine.applyMove(state, 1); // X
      state = TicTacToeEngine.applyMove(state, 4); // O
      state = TicTacToeEngine.applyMove(state, 2); // X wins

      expect(state.isGameOver, isTrue);
      expect(state.winnerIndex, 0);
      expect(state.winningLine, [0, 1, 2]);
      expect(state.sessionWins, [1, 0]);
    });

    test('detects draw when board is full without winner', () {
      var state = TicTacToeState.initial();
      // X O X / X O O / O X X
      for (final move in [0, 1, 2, 4, 3, 5, 7, 6, 8]) {
        state = TicTacToeEngine.applyMove(state, move);
      }
      expect(state.isGameOver, isTrue);
      expect(state.isDraw, isTrue);
      expect(state.winnerIndex, isNull);
      expect(state.sessionDraws, 1);
    });

    test('rejects invalid or occupied cells', () {
      var state = TicTacToeState.initial();
      state = TicTacToeEngine.applyMove(state, 4);
      expect(TicTacToeEngine.isValidMove(state, 4), isFalse);
      expect(() => TicTacToeEngine.applyMove(state, 4), throwsArgumentError);
      expect(TicTacToeEngine.isValidMove(state, -1), isFalse);
      expect(TicTacToeEngine.isValidMove(state, 9), isFalse);
    });

    test('hard AI never loses against greedy first-available player', () {
      var state = TicTacToeState.initial();
      while (!state.isGameOver) {
        if (state.currentPlayerIndex == 0) {
          final firstFree = state.board.indexWhere((e) => e == null);
          state = TicTacToeEngine.applyMove(state, firstFree);
        } else {
          final aiMove = TicTacToeEngine.pickAiMove(state, hard: true);
          state = TicTacToeEngine.applyMove(state, aiMove);
        }
      }
      expect(state.winnerIndex, isNot(0));
    });
  });
}
