import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';

void main() {
  group('BattleshipEngine', () {
    test('validates fleet placement and rejects overlaps', () {
      final fleet = BattleshipEngine.generateRandomFleet(10, rng: Random(42));
      expect(
        BattleshipEngine.validateFleet(fleet, 10, ShipSpec.standardFleet),
        isTrue,
      );

      final overlapping = [
        const PlacedShip(id: 'carrier', name: 'Carrier', cells: [0, 1, 2, 3, 4]),
        const PlacedShip(id: 'battleship', name: 'Battleship', cells: [4, 14, 24, 34]),
        const PlacedShip(id: 'cruiser', name: 'Cruiser', cells: [20, 21, 22]),
        const PlacedShip(id: 'submarine', name: 'Submarine', cells: [30, 31, 32]),
        const PlacedShip(id: 'destroyer', name: 'Destroyer', cells: [40, 41]),
      ];
      expect(
        BattleshipEngine.validateFleet(overlapping, 10, ShipSpec.standardFleet),
        isFalse,
      );
    });

    test('detects hits, sunk ships, and victory', () {
      var state = BattleshipLocalState.initial(boardSize: 8);
      final p0Fleet = const [
        PlacedShip(id: 'battleship', name: 'Battleship', cells: [0, 1, 2, 3]),
        PlacedShip(id: 'cruiser', name: 'Cruiser', cells: [8, 9, 10]),
        PlacedShip(id: 'submarine', name: 'Submarine', cells: [16, 17, 18]),
        PlacedShip(id: 'destroyer', name: 'Destroyer', cells: [24, 25]),
      ];
      final p1Fleet = const [
        PlacedShip(id: 'battleship', name: 'Battleship', cells: [0, 1, 2, 3]),
        PlacedShip(id: 'cruiser', name: 'Cruiser', cells: [8, 9, 10]),
        PlacedShip(id: 'submarine', name: 'Submarine', cells: [16, 17, 18]),
        PlacedShip(id: 'destroyer', name: 'Destroyer', cells: [24, 25]),
      ];

      state = BattleshipEngine.setPlayerFleet(state, playerIndex: 0, fleet: p0Fleet);
      state = BattleshipEngine.setPlayerFleet(state, playerIndex: 1, fleet: p1Fleet);
      expect(state.phase, BattleshipPhase.battle);

      // P0 sinks P1 destroyer (cells 24, 25) while P1 fires misses
      state = BattleshipEngine.fireShot(state, 24); // P0 hit
      state = BattleshipEngine.fireShot(state, 63); // P1 miss
      state = BattleshipEngine.fireShot(state, 25); // P0 sinks destroyer!
      expect(state.shotsByPlayer[0].last.sunkShipName, 'Destroyer');

      // Finish remaining P1 ship cells
      final remainingP1Cells = [0, 1, 2, 3, 8, 9, 10, 16, 17, 18];
      var p1Miss = 62;
      for (final cell in remainingP1Cells) {
        if (state.isGameOver) break;
        state = BattleshipEngine.fireShot(state, p1Miss--);
        if (state.isGameOver) break;
        state = BattleshipEngine.fireShot(state, cell);
      }

      expect(state.isGameOver, isTrue);
      expect(state.winnerIndex, 0);
    });

    test('rejects non-contiguous ships and duplicate shots, AI completes match', () {
      final nonContiguous = [
        const PlacedShip(id: 'battleship', name: 'Battleship', cells: [0, 2, 4, 6]),
        const PlacedShip(id: 'cruiser', name: 'Cruiser', cells: [8, 9, 10]),
        const PlacedShip(id: 'submarine', name: 'Submarine', cells: [16, 17, 18]),
        const PlacedShip(id: 'destroyer', name: 'Destroyer', cells: [24, 25]),
      ];
      expect(
        BattleshipEngine.validateFleet(nonContiguous, 8, ShipSpec.quickFleet),
        isFalse,
      );

      var state = BattleshipLocalState.initial(boardSize: 8);
      state = BattleshipEngine.setPlayerFleet(
        state,
        playerIndex: 0,
        fleet: BattleshipEngine.generateRandomFleet(8, rng: Random(1)),
      );
      state = BattleshipEngine.setPlayerFleet(
        state,
        playerIndex: 1,
        fleet: BattleshipEngine.generateRandomFleet(8, rng: Random(2)),
      );
      state = BattleshipEngine.fireShot(state, 0); // P0
      state = BattleshipEngine.fireShot(state, 1); // P1
      expect(() => BattleshipEngine.fireShot(state, 0), throwsArgumentError);

      while (!state.isGameOver) {
        final target = BattleshipEngine.pickAiShot(state, rng: Random(3));
        state = BattleshipEngine.fireShot(state, target);
      }
      expect(state.isGameOver, isTrue);
      expect(state.winnerIndex, isNotNull);
    });
  });
}
