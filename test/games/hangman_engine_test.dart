import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/hangman/domain/hangman_engine.dart';

void main() {
  group('HangmanEngine', () {
    test('hides secret answer in public JSON until game completes', () {
      var state = HangmanState.createLocal(
        category: 'School & Study',
        secretWord: 'NOTE',
      );
      expect(state.toPublicJson()['revealedAnswer'], isNull);

      state = HangmanEngine.applyGuess(state, 'N');
      expect(state.maskedLetters, ['N', null, null, null]);
      expect(state.toPublicJson()['revealedAnswer'], isNull);

      state = HangmanEngine.applyGuess(state, 'O');
      state = HangmanEngine.applyGuess(state, 'T');
      state = HangmanEngine.applyGuess(state, 'E');
      expect(state.isWon, isTrue);
      expect(state.revealedAnswer, 'NOTE');
      expect(state.toPublicJson()['revealedAnswer'], 'NOTE');
    });

    test('loses after 6 wrong guesses and reveals answer', () {
      var state = HangmanState.createLocal(
        category: 'Animals',
        secretWord: 'CAT',
      );
      for (final ch in ['B', 'D', 'E', 'F', 'G', 'H']) {
        state = HangmanEngine.applyGuess(state, ch);
      }
      expect(state.isLost, isTrue);
      expect(state.wrongGuesses, 6);
      expect(state.revealedAnswer, 'CAT');
    });

    test('prevents duplicate guesses', () {
      var state = HangmanState.createLocal(
        category: 'Animals',
        secretWord: 'DOG',
      );
      state = HangmanEngine.applyGuess(state, 'D');
      expect(HangmanEngine.isValidGuess(state, 'd'), isFalse);
    });

    test('validates custom word length and populates all 6 categories', () {
      expect(
        () => HangmanState.createLocal(category: 'Animals', secretWord: 'HI'),
        throwsArgumentError,
      );
      expect(HangmanWordBank.categories.length, 6);
      for (final cat in HangmanWordBank.categories.keys) {
        final w = HangmanWordBank.pickWord(cat);
        expect(w.length, greaterThanOrEqualTo(3));
      }
    });
  });
}
