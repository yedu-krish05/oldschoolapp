import 'dart:math';

import 'package:equatable/equatable.dart';

class DotsMove extends Equatable {
  const DotsMove({
    required this.isHorizontal,
    required this.row,
    required this.col,
  });

  final bool isHorizontal;
  final int row;
  final int col;

  @override
  List<Object?> get props => [isHorizontal, row, col];
}

class DotsAndBoxesState extends Equatable {
  const DotsAndBoxesState({
    required this.gridBoxes,
    required this.horizontalEdges,
    required this.verticalEdges,
    required this.boxes,
    required this.currentPlayerIndex,
    required this.scores,
    this.isGameOver = false,
    this.winnerIndex,
    this.isDraw = false,
    this.lastMove,
  });

  factory DotsAndBoxesState.initial({int gridBoxes = 4}) {
    // horizontalEdges: (gridBoxes + 1) * gridBoxes
    // verticalEdges: gridBoxes * (gridBoxes + 1)
    // boxes: gridBoxes * gridBoxes (null or ownerIndex 0/1)
    return DotsAndBoxesState(
      gridBoxes: gridBoxes,
      horizontalEdges: List<int?>.filled((gridBoxes + 1) * gridBoxes, null),
      verticalEdges: List<int?>.filled(gridBoxes * (gridBoxes + 1), null),
      boxes: List<int?>.filled(gridBoxes * gridBoxes, null),
      currentPlayerIndex: 0,
      scores: const [0, 0],
    );
  }

  /// Number of boxes per side (e.g. 4 means 4x4 boxes = 5x5 dots).
  final int gridBoxes;
  final List<int?> horizontalEdges; // owner index 0/1 or null
  final List<int?> verticalEdges; // owner index 0/1 or null
  final List<int?> boxes; // owner index 0/1 or null
  final int currentPlayerIndex;
  final List<int> scores;
  final bool isGameOver;
  final int? winnerIndex;
  final bool isDraw;
  final DotsMove? lastMove;

  bool hEdgeDrawn(int r, int c) => horizontalEdges[r * gridBoxes + c] != null;
  bool vEdgeDrawn(int r, int c) => verticalEdges[r * (gridBoxes + 1) + c] != null;

  factory DotsAndBoxesState.fromJson(Map<String, dynamic> json) {
    final g = (json['gridBoxes'] as num?)?.toInt() ?? 4;
    DotsMove? lm;
    if (json['lastMove'] is Map) {
      final m = Map<String, dynamic>.from(json['lastMove'] as Map);
      lm = DotsMove(
        isHorizontal: (m['isHorizontal'] as bool?) ?? true,
        row: (m['row'] as num?)?.toInt() ?? 0,
        col: (m['col'] as num?)?.toInt() ?? 0,
      );
    }
    return DotsAndBoxesState(
      gridBoxes: g,
      horizontalEdges: (json['horizontalEdges'] as List<dynamic>)
          .map((e) => (e as num?)?.toInt())
          .toList(),
      verticalEdges: (json['verticalEdges'] as List<dynamic>)
          .map((e) => (e as num?)?.toInt())
          .toList(),
      boxes: (json['boxes'] as List<dynamic>)
          .map((e) => (e as num?)?.toInt())
          .toList(),
      currentPlayerIndex: (json['currentPlayerIndex'] as num?)?.toInt() ?? 0,
      scores: List<int>.from(json['scores'] ?? const [0, 0]),
      isGameOver: (json['isGameOver'] as bool?) ?? false,
      winnerIndex: (json['winnerIndex'] as num?)?.toInt(),
      isDraw: (json['isDraw'] as bool?) ?? false,
      lastMove: lm,
    );
  }

  Map<String, dynamic> toJson() => {
        'gridBoxes': gridBoxes,
        'horizontalEdges': horizontalEdges,
        'verticalEdges': verticalEdges,
        'boxes': boxes,
        'currentPlayerIndex': currentPlayerIndex,
        'scores': scores,
        'isGameOver': isGameOver,
        'winnerIndex': winnerIndex,
        'isDraw': isDraw,
        if (lastMove != null)
          'lastMove': {
            'isHorizontal': lastMove!.isHorizontal,
            'row': lastMove!.row,
            'col': lastMove!.col,
          },
      };

  @override
  List<Object?> get props => [
        gridBoxes,
        horizontalEdges,
        verticalEdges,
        boxes,
        currentPlayerIndex,
        scores,
        isGameOver,
        winnerIndex,
        isDraw,
        lastMove,
      ];
}

class DotsAndBoxesEngine {
  const DotsAndBoxesEngine._();

  static bool isValidMove(DotsAndBoxesState state, DotsMove move) {
    if (state.isGameOver) return false;
    final n = state.gridBoxes;
    if (move.isHorizontal) {
      if (move.row < 0 || move.row > n || move.col < 0 || move.col >= n) {
        return false;
      }
      return state.horizontalEdges[move.row * n + move.col] == null;
    } else {
      if (move.row < 0 || move.row >= n || move.col < 0 || move.col > n) {
        return false;
      }
      return state.verticalEdges[move.row * (n + 1) + move.col] == null;
    }
  }

  static DotsAndBoxesState applyMove(DotsAndBoxesState state, DotsMove move) {
    if (!isValidMove(state, move)) {
      throw ArgumentError('Invalid Dots & Boxes move: $move');
    }

    final n = state.gridBoxes;
    final nextH = List<int?>.from(state.horizontalEdges);
    final nextV = List<int?>.from(state.verticalEdges);
    final nextBoxes = List<int?>.from(state.boxes);

    if (move.isHorizontal) {
      nextH[move.row * n + move.col] = state.currentPlayerIndex;
    } else {
      nextV[move.row * (n + 1) + move.col] = state.currentPlayerIndex;
    }

    bool isBoxComplete(int br, int bc) {
      final top = nextH[br * n + bc] != null;
      final bottom = nextH[(br + 1) * n + bc] != null;
      final left = nextV[br * (n + 1) + bc] != null;
      final right = nextV[br * (n + 1) + (bc + 1)] != null;
      return top && bottom && left && right;
    }

    var claimedCount = 0;
    final candidateBoxes = <(int, int)>[];
    if (move.isHorizontal) {
      if (move.row > 0) candidateBoxes.add((move.row - 1, move.col));
      if (move.row < n) candidateBoxes.add((move.row, move.col));
    } else {
      if (move.col > 0) candidateBoxes.add((move.row, move.col - 1));
      if (move.col < n) candidateBoxes.add((move.row, move.col));
    }

    for (final (br, bc) in candidateBoxes) {
      final boxIdx = br * n + bc;
      if (nextBoxes[boxIdx] == null && isBoxComplete(br, bc)) {
        nextBoxes[boxIdx] = state.currentPlayerIndex;
        claimedCount++;
      }
    }

    final nextScores = List<int>.from(state.scores);
    nextScores[state.currentPlayerIndex] += claimedCount;

    final allClaimed = nextBoxes.every((b) => b != null);
    if (allClaimed) {
      final p0 = nextScores[0];
      final p1 = nextScores[1];
      return DotsAndBoxesState(
        gridBoxes: n,
        horizontalEdges: nextH,
        verticalEdges: nextV,
        boxes: nextBoxes,
        currentPlayerIndex: state.currentPlayerIndex,
        scores: nextScores,
        isGameOver: true,
        winnerIndex: p0 == p1 ? null : (p0 > p1 ? 0 : 1),
        isDraw: p0 == p1,
        lastMove: move,
      );
    }

    return DotsAndBoxesState(
      gridBoxes: n,
      horizontalEdges: nextH,
      verticalEdges: nextV,
      boxes: nextBoxes,
      currentPlayerIndex:
          claimedCount > 0 ? state.currentPlayerIndex : 1 - state.currentPlayerIndex,
      scores: nextScores,
      lastMove: move,
    );
  }

  static List<DotsMove> availableMoves(DotsAndBoxesState state) {
    final n = state.gridBoxes;
    final moves = <DotsMove>[];
    for (var r = 0; r <= n; r++) {
      for (var c = 0; c < n; c++) {
        if (state.horizontalEdges[r * n + c] == null) {
          moves.add(DotsMove(isHorizontal: true, row: r, col: c));
        }
      }
    }
    for (var r = 0; r < n; r++) {
      for (var c = 0; c <= n; c++) {
        if (state.verticalEdges[r * (n + 1) + c] == null) {
          moves.add(DotsMove(isHorizontal: false, row: r, col: c));
        }
      }
    }
    return moves;
  }

  static int _boxSideCount(DotsAndBoxesState state, int br, int bc) {
    final n = state.gridBoxes;
    var count = 0;
    if (state.horizontalEdges[br * n + bc] != null) count++;
    if (state.horizontalEdges[(br + 1) * n + bc] != null) count++;
    if (state.verticalEdges[br * (n + 1) + bc] != null) count++;
    if (state.verticalEdges[br * (n + 1) + (bc + 1)] != null) count++;
    return count;
  }

  static DotsMove pickAiMove(DotsAndBoxesState state, {Random? rng}) {
    final moves = availableMoves(state);
    if (moves.isEmpty) throw StateError('No Dots & Boxes moves left');
    final random = rng ?? Random();

    // 1. Complete any 3-sided box immediately.
    for (final move in moves) {
      final next = applyMove(state, move);
      if (next.scores[state.currentPlayerIndex] >
          state.scores[state.currentPlayerIndex]) {
        return move;
      }
    }

    // 2. Pick an edge that doesn't create a 3-sided box for the opponent.
    final safeMoves = <DotsMove>[];
    for (final move in moves) {
      final next = applyMove(state, move);
      var createsThreeSided = false;
      for (var br = 0; br < state.gridBoxes; br++) {
        for (var bc = 0; bc < state.gridBoxes; bc++) {
          if (next.boxes[br * state.gridBoxes + bc] == null &&
              _boxSideCount(next, br, bc) == 3) {
            createsThreeSided = true;
            break;
          }
        }
        if (createsThreeSided) break;
      }
      if (!createsThreeSided) safeMoves.add(move);
    }

    if (safeMoves.isNotEmpty) {
      return safeMoves[random.nextInt(safeMoves.length)];
    }

    return moves[random.nextInt(moves.length)];
  }
}
