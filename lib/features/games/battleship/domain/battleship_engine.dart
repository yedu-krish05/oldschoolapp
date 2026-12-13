import 'dart:math';

import 'package:equatable/equatable.dart';

class ShipSpec {
  const ShipSpec(this.id, this.name, this.length);
  final String id;
  final String name;
  final int length;

  static const List<ShipSpec> standardFleet = [
    ShipSpec('carrier', 'Carrier', 5),
    ShipSpec('battleship', 'Battleship', 4),
    ShipSpec('cruiser', 'Cruiser', 3),
    ShipSpec('submarine', 'Submarine', 3),
    ShipSpec('destroyer', 'Destroyer', 2),
  ];

  static const List<ShipSpec> quickFleet = [
    ShipSpec('battleship', 'Battleship', 4),
    ShipSpec('cruiser', 'Cruiser', 3),
    ShipSpec('submarine', 'Submarine', 3),
    ShipSpec('destroyer', 'Destroyer', 2),
  ];
}

class PlacedShip extends Equatable {
  const PlacedShip({
    required this.id,
    required this.name,
    required this.cells,
  });

  final String id;
  final String name;
  final List<int> cells;

  factory PlacedShip.fromJson(Map<String, dynamic> json) => PlacedShip(
        id: json['id'] as String,
        name: json['name'] as String,
        cells: List<int>.from(json['cells'] ?? const []),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'cells': cells,
      };

  @override
  List<Object?> get props => [id, name, cells];
}

enum ShotOutcome { unknown, miss, hit, sunk }

enum BattleshipPhase { setup, battle, finished }

class BattleshipShot extends Equatable {
  const BattleshipShot({
    required this.cell,
    required this.hit,
    this.sunkShipName,
  });

  final int cell;
  final bool hit;
  final String? sunkShipName;

  factory BattleshipShot.fromJson(Map<String, dynamic> json) => BattleshipShot(
        cell: (json['cell'] as num).toInt(),
        hit: json['hit'] as bool,
        sunkShipName: json['sunkShipName'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'cell': cell,
        'hit': hit,
        'sunkShipName': sunkShipName,
      };

  @override
  List<Object?> get props => [cell, hit, sunkShipName];
}

class BattleshipLocalState extends Equatable {
  const BattleshipLocalState({
    required this.boardSize,
    required this.phase,
    required this.currentPlayerIndex,
    required this.fleets,
    required this.shotsByPlayer,
    this.winnerIndex,
    this.lastAnnouncement,
  });

  factory BattleshipLocalState.initial({int boardSize = 10}) {
    return BattleshipLocalState(
      boardSize: boardSize,
      phase: BattleshipPhase.setup,
      currentPlayerIndex: 0,
      fleets: const [[], []],
      shotsByPlayer: const [[], []],
    );
  }

  final int boardSize;
  final BattleshipPhase phase;
  final int currentPlayerIndex;
  final List<List<PlacedShip>> fleets; // [p0Fleet, p1Fleet]
  final List<List<BattleshipShot>> shotsByPlayer; // shots fired BY p0, p1
  final int? winnerIndex;
  final String? lastAnnouncement;

  List<ShipSpec> get fleetSpecs =>
      boardSize <= 8 ? ShipSpec.quickFleet : ShipSpec.standardFleet;

  bool get isGameOver => phase == BattleshipPhase.finished;

  Set<int> shotCellsFor(int playerIdx) =>
      shotsByPlayer[playerIdx].map((s) => s.cell).toSet();

  Set<int> hitCellsOn(int targetPlayerIdx) {
    final attacker = 1 - targetPlayerIdx;
    return shotsByPlayer[attacker]
        .where((s) => s.hit)
        .map((s) => s.cell)
        .toSet();
  }

  Set<int> sunkShipCellsOn(int targetPlayerIdx) {
    final hits = hitCellsOn(targetPlayerIdx);
    final sunk = <int>{};
    for (final ship in fleets[targetPlayerIdx]) {
      if (ship.cells.every(hits.contains)) {
        sunk.addAll(ship.cells);
      }
    }
    return sunk;
  }

  @override
  List<Object?> get props => [
        boardSize,
        phase,
        currentPlayerIndex,
        fleets,
        shotsByPlayer,
        winnerIndex,
        lastAnnouncement,
      ];
}

class BattleshipEngine {
  const BattleshipEngine._();

  static List<int>? buildShipCells({
    required int boardSize,
    required int startCell,
    required int length,
    required bool horizontal,
    required Set<int> occupiedCells,
  }) {
    final r0 = startCell ~/ boardSize;
    final c0 = startCell % boardSize;
    final cells = <int>[];
    for (var i = 0; i < length; i++) {
      final r = horizontal ? r0 : r0 + i;
      final c = horizontal ? c0 + i : c0;
      if (r < 0 || r >= boardSize || c < 0 || c >= boardSize) return null;
      final idx = r * boardSize + c;
      if (occupiedCells.contains(idx)) return null;
      cells.add(idx);
    }
    return cells;
  }

  static bool validateFleet(
    List<PlacedShip> fleet,
    int boardSize,
    List<ShipSpec> expectedSpecs,
  ) {
    if (fleet.length != expectedSpecs.length) return false;
    final occupied = <int>{};
    final seenIds = <String>{};
    for (final ship in fleet) {
      final spec = expectedSpecs.where((s) => s.id == ship.id).firstOrNull;
      if (spec == null || !seenIds.add(ship.id)) return false;
      if (ship.cells.length != spec.length) return false;

      // Verify straight horizontal or vertical contiguous line
      final coords =
          ship.cells.map((c) => (c ~/ boardSize, c % boardSize)).toList();
      final allSameRow = coords.every((p) => p.$1 == coords.first.$1);
      final allSameCol = coords.every((p) => p.$2 == coords.first.$2);
      if (!allSameRow && !allSameCol) return false;

      final sorted = allSameRow
          ? (coords.map((p) => p.$2).toList()..sort())
          : (coords.map((p) => p.$1).toList()..sort());
      for (var i = 1; i < sorted.length; i++) {
        if (sorted[i] != sorted[i - 1] + 1) return false;
      }

      for (final cell in ship.cells) {
        if (cell < 0 || cell >= boardSize * boardSize) return false;
        if (!occupied.add(cell)) return false;
      }
    }
    return true;
  }

  static List<PlacedShip> generateRandomFleet(int boardSize, {Random? rng}) {
    final random = rng ?? Random();
    final specs = boardSize <= 8 ? ShipSpec.quickFleet : ShipSpec.standardFleet;
    final occupied = <int>{};
    final fleet = <PlacedShip>[];

    for (final spec in specs) {
      PlacedShip? placed;
      for (var attempt = 0; attempt < 300; attempt++) {
        final start = random.nextInt(boardSize * boardSize);
        final horizontal = random.nextBool();
        final cells = buildShipCells(
          boardSize: boardSize,
          startCell: start,
          length: spec.length,
          horizontal: horizontal,
          occupiedCells: occupied,
        );
        if (cells != null) {
          occupied.addAll(cells);
          placed = PlacedShip(id: spec.id, name: spec.name, cells: cells);
          break;
        }
      }
      if (placed == null) {
        return generateRandomFleet(boardSize, rng: random);
      }
      fleet.add(placed);
    }
    return fleet;
  }

  static BattleshipLocalState setPlayerFleet(
    BattleshipLocalState state, {
    required int playerIndex,
    required List<PlacedShip> fleet,
  }) {
    if (!validateFleet(fleet, state.boardSize, state.fleetSpecs)) {
      throw ArgumentError('Invalid Battleship fleet placement.');
    }
    final nextFleets = [
      List<PlacedShip>.from(state.fleets[0]),
      List<PlacedShip>.from(state.fleets[1]),
    ];
    nextFleets[playerIndex] = fleet;

    final bothReady =
        nextFleets[0].isNotEmpty && nextFleets[1].isNotEmpty;

    return BattleshipLocalState(
      boardSize: state.boardSize,
      phase: bothReady ? BattleshipPhase.battle : BattleshipPhase.setup,
      currentPlayerIndex: bothReady ? 0 : 1 - playerIndex,
      fleets: nextFleets,
      shotsByPlayer: state.shotsByPlayer,
      lastAnnouncement: bothReady ? 'Battle stations! Player 1 fires first.' : null,
    );
  }

  static BattleshipLocalState fireShot(
    BattleshipLocalState state,
    int targetCell,
  ) {
    if (state.phase != BattleshipPhase.battle) {
      throw StateError('Cannot fire outside battle phase.');
    }
    final totalCells = state.boardSize * state.boardSize;
    if (targetCell < 0 || targetCell >= totalCells) {
      throw ArgumentError('Shot out of bounds: $targetCell');
    }

    final attacker = state.currentPlayerIndex;
    final defender = 1 - attacker;
    if (state.shotCellsFor(attacker).contains(targetCell)) {
      throw ArgumentError('Already fired at cell $targetCell');
    }

    final defenderFleet = state.fleets[defender];
    PlacedShip? hitShip;
    for (final ship in defenderFleet) {
      if (ship.cells.contains(targetCell)) {
        hitShip = ship;
        break;
      }
    }

    final existingHits = state.shotsByPlayer[attacker]
        .where((s) => s.hit)
        .map((s) => s.cell)
        .toSet();
    final updatedHits = {...existingHits, if (hitShip != null) targetCell};

    String? sunkName;
    if (hitShip != null && hitShip.cells.every(updatedHits.contains)) {
      sunkName = hitShip.name;
    }

    final shot = BattleshipShot(
      cell: targetCell,
      hit: hitShip != null,
      sunkShipName: sunkName,
    );

    final nextShots = [
      List<BattleshipShot>.from(state.shotsByPlayer[0]),
      List<BattleshipShot>.from(state.shotsByPlayer[1]),
    ];
    nextShots[attacker].add(shot);

    final allSunk = defenderFleet
        .every((ship) => ship.cells.every(updatedHits.contains));

    final announcement = allSunk
        ? 'Victory! All enemy ships sunk!'
        : sunkName != null
            ? 'Direct hit! Sunk enemy $sunkName!'
            : (hitShip != null ? 'Hit!' : 'Splash — Miss.');

    return BattleshipLocalState(
      boardSize: state.boardSize,
      phase: allSunk ? BattleshipPhase.finished : BattleshipPhase.battle,
      currentPlayerIndex: allSunk ? attacker : defender,
      fleets: state.fleets,
      shotsByPlayer: nextShots,
      winnerIndex: allSunk ? attacker : null,
      lastAnnouncement: announcement,
    );
  }

  /// Hunt & Target AI: targets orthogonal neighbors of unsunk hits before
  /// hunting in a checkerboard pattern.
  static int pickAiShot(BattleshipLocalState state, {Random? rng}) {
    final random = rng ?? Random();
    final n = state.boardSize;
    final attacker = state.currentPlayerIndex;
    final defender = 1 - attacker;
    final tried = state.shotCellsFor(attacker);
    final sunkCells = state.sunkShipCellsOn(defender);
    final activeHits = state.shotsByPlayer[attacker]
        .where((s) => s.hit && !sunkCells.contains(s.cell))
        .map((s) => s.cell)
        .toList();

    if (activeHits.isNotEmpty) {
      final candidates = <int>[];
      for (final hit in activeHits) {
        final r = hit ~/ n;
        final c = hit % n;
        for (final (dr, dc) in const [(0, 1), (0, -1), (1, 0), (-1, 0)]) {
          final nr = r + dr;
          final nc = c + dc;
          if (nr >= 0 && nr < n && nc >= 0 && nc < n) {
            final idx = nr * n + nc;
            if (!tried.contains(idx)) candidates.add(idx);
          }
        }
      }
      if (candidates.isNotEmpty) {
        return candidates[random.nextInt(candidates.length)];
      }
    }

    final parityCells = <int>[];
    final fallbackCells = <int>[];
    for (var i = 0; i < n * n; i++) {
      if (!tried.contains(i)) {
        final r = i ~/ n;
        final c = i % n;
        if ((r + c) % 2 == 0) {
          parityCells.add(i);
        } else {
          fallbackCells.add(i);
        }
      }
    }
    if (parityCells.isNotEmpty) {
      return parityCells[random.nextInt(parityCells.length)];
    }
    return fallbackCells[random.nextInt(fallbackCells.length)];
  }
}
