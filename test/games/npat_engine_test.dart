import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';

void main() {
  group('NpatEngine', () {
    test('scores unique=10 and shared=5 and handles disputes', () {
      var state = NpatState.initial(
        playerIds: const ['p1', 'p2'],
        config: const NpatConfig(totalRounds: 1),
        rng: Random(1),
      );
      final letter = state.currentLetter;

      state = NpatEngine.submitAnswers(
        state,
        playerId: 'p1',
        allPlayerIds: const ['p1', 'p2'],
        answers: {
          'name': '${letter}lpha',
          'place': '${letter}thens',
          'animal': '${letter}nt',
          'thing': 'WrongLetter',
        },
      );
      expect(state.phase, NpatPhase.answering);

      state = NpatEngine.submitAnswers(
        state,
        playerId: 'p2',
        allPlayerIds: const ['p1', 'p2'],
        answers: {
          'name': '${letter}lpha', // shared -> 5 each
          'place': '${letter}ustin', // unique -> 10
          'animal': '', // blank -> 0
          'thing': '${letter}nchor', // unique -> 10
        },
      );
      expect(state.phase, NpatPhase.disputeReview);

      var scores = NpatEngine.computeRoundScores(state);
      expect(scores['p1'], 5 + 10 + 10 + 0); // 25
      expect(scores['p2'], 5 + 10 + 0 + 10); // 25

      // Dispute p2's place
      state = NpatEngine.toggleDispute(
        state,
        targetPlayerId: 'p2',
        categoryKey: 'place',
      );
      scores = NpatEngine.computeRoundScores(state);
      expect(scores['p2'], 15);

      state = NpatEngine.finalizeRound(state);
      expect(state.isGameOver, isTrue);
      expect(state.winnerIds, ['p1']);
      expect(NpatState.fromJson(state.toJson()), state);
    });

    test('draws distinct letters across multi-round match', () {
      var state = NpatState.initial(
        playerIds: const ['p1', 'p2'],
        config: const NpatConfig(totalRounds: 3),
        rng: Random(7),
      );
      final letters = <String>{state.currentLetter};
      for (var r = 1; r < 3; r++) {
        state = NpatEngine.submitAnswers(
          state,
          playerId: 'p1',
          allPlayerIds: const ['p1', 'p2'],
          answers: {'name': '', 'place': '', 'animal': '', 'thing': ''},
        );
        state = NpatEngine.submitAnswers(
          state,
          playerId: 'p2',
          allPlayerIds: const ['p1', 'p2'],
          answers: {'name': '', 'place': '', 'animal': '', 'thing': ''},
        );
        state = NpatEngine.finalizeRound(state, rng: Random(7 + r));
        letters.add(state.currentLetter);
      }
      expect(letters.length, 3);
      expect(state.currentRound, 3);
    });
  });
}
