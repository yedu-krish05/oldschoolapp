import 'dart:math';

import 'package:equatable/equatable.dart';

class SosSegment extends Equatable {
  const SosSegment({
    required this.cells,
    required this.ownerIndex,
  });

  final List<int> cells; // 3 cell indices [start, mid, end]
  final int ownerIndex;

  factory SosSegment.fromJson(Map<String, dynamic> json) {
    return SosSegment(
      cells: List<int>.from(json['cells'] ?? const []),
      ownerIndex: (json['ownerIndex'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'cells': cells,
        'ownerIndex': ownerIndex,
      };

  @override
  List<Object?> get props => [cells, ownerIndex];
}

class SosMove extends Equatable {
  const SosMove({required this.index, required this.letter});

  final int index;
  final String letter; // 'S' or 'O'

  @override
  List<Object?> get props => [index, letter];
}

class SosState extends Equatable {
  const SosState({
    required this.gridSize,
    required this.board,
    required this.currentPlayerIndex,
    required this.scores,
    required this.segments,
    this.extraTurnOnScore = true,
    this.isGameOver = false,
    this.winnerIndex,
    this.isDraw = false,
    this.lastMoveIndex,
  });

  factory SosState.initial({
    int gridSize = 4,
    bool extraTurnOnScore = true,
  }) {
    return SosState(
      gridSize: gridSize,
      board: List<String?>.filled(gridSize * gridSize, null),
      currentPlayerIndex: 0,
      scores: const [0, 0],
      segments: const [],
      extraTurnOnScore: extraTurnOnScore,
    );
  }

  final int gridSize;
  final List<String?> board;
  final int currentPlayerIndex;
  final List<int> scores;
  final List<SosSegment> segments;
  final bool extraTurnOnScore;
  final bool isGameOver;
  final int? winnerIndex;
  final bool isDraw;
  final int? lastMoveIndex;

  factory SosState.fromJson(Map<String, dynamic> json) {
    final size = (json['gridSize'] as num?)?.toInt() ?? 4;
    return SosState(
      gridSize: size,
      board: (json['board'] as List<dynamic>? ?? List.filled(size * size, null))
          .map((e) => e as String?)
          .toList(),
      currentPlayerIndex: (json['currentPlayerIndex'] as num?)?.toInt() ?? 0,
      scores: List<int>.from(json['scores'] ?? const [0, 0]),
      segments: (json['segments'] as List<dynamic>? ?? const [])
          .map((e) => SosSegment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      extraTurnOnScore: (json['extraTurnOnScore'] as bool?) ?? true,
      isGameOver: (json['isGameOver'] as bool?) ?? false,
      winnerIndex: (json['winnerIndex'] as num?)?.toInt(),
      isDraw: (json['isDraw'] as bool?) ?? false,
      lastMoveIndex: (json['lastMoveIndex'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'gridSize': gridSize,
        'board': board,
        'currentPlayerIndex': currentPlayerIndex,
        'scores': scores,
        'segments': segments.map((s) => s.toJson()).toList(),
        'extraTurnOnScore': extraTurnOnScore,
        'isGameOver': isGameOver,
        'winnerIndex': winnerIndex,
        'isDraw': isDraw,
        'lastMoveIndex': lastMoveIndex,
      };

  @override
  List<Object?> get props => [
        gridSize,
        board,
        currentPlayerIndex,
        scores,
        segments,
        extraTurnOnScore,
        isGameOver,
        winnerIndex,
        isDraw,
        lastMoveIndex,
      ];
}

class SosEngine {
  const SosEngine._();

  static const List<List<int>> _axes = [
    [0, 1], // horizontal
    [1, 0], // vertical
    [1, 1], // diag down-right
    [1, -1], // diag down-left
  ];

  static const List<List<int>> _dirs = [
    [0, 1],
    [0, -1],
    [1, 0],
    [-1, 0],
    [1, 1],
    [-1, -1],
    [1, -1],
    [-1, 1],
  ];

  static bool isValidMove(SosState state, SosMove move) {
    if (state.isGameOver) return false;
    if (move.letter != 'S' && move.letter != 'O') return false;
    if (move.index < 0 || move.index >= state.board.length) return false;
    return state.board[move.index] == null;
  }

  static List<SosSegment> detectNewSos(
    List<String?> board,
    int n,
    int index,
    String letter,
    int ownerIndex,
  ) {
    final r = index ~/ n;
    final c = index % n;
    bool inBounds(int rr, int cc) => rr >= 0 && rr < n && cc >= 0 && cc < n;
    int idx(int rr, int cc) => rr * n + cc;

    final found = <SosSegment>[];

    if (letter == 'O') {
      for (final axis in _axes) {
        final r1 = r - axis[0];
        final c1 = c - axis[1];
        final r2 = r + axis[0];
        final c2 = c + axis[1];
        if (inBounds(r1, c1) && inBounds(r2, c2)) {
          if (board[idx(r1, c1)] == 'S' && board[idx(r2, c2)] == 'S') {
            found.add(SosSegment(
              cells: [idx(r1, c1), index, idx(r2, c2)],
              ownerIndex: ownerIndex,
            ));
          }
        }
      }
    } else if (letter == 'S') {
      for (final dir in _dirs) {
        final rMid = r + dir[0];
        final cMid = c + dir[1];
        final rEnd = r + dir[0] * 2;
        final cEnd = c + dir[1] * 2;
        if (inBounds(rMid, cMid) && inBounds(rEnd, cEnd)) {
          if (board[idx(rMid, cMid)] == 'O' && board[idx(rEnd, cEnd)] == 'S') {
            found.add(SosSegment(
              cells: [index, idx(rMid, cMid), idx(rEnd, cEnd)],
              ownerIndex: ownerIndex,
            ));
          }
        }
      }
    }
    return found;
  }

  static SosState applyMove(SosState state, SosMove move) {
    if (!isValidMove(state, move)) {
      throw ArgumentError('Invalid SOS move: $move');
    }

    final nextBoard = List<String?>.from(state.board);
    nextBoard[move.index] = move.letter;

    final newlyCompleted = detectNewSos(
      nextBoard,
      state.gridSize,
      move.index,
      move.letter,
      state.currentPlayerIndex,
    );

    final nextScores = List<int>.from(state.scores);
    nextScores[state.currentPlayerIndex] += newlyCompleted.length;

    final nextSegments = [...state.segments, ...newlyCompleted];
    final boardFull = nextBoard.every((e) => e != null);

    if (boardFull) {
      final p0 = nextScores[0];
      final p1 = nextScores[1];
      return SosState(
        gridSize: state.gridSize,
        board: nextBoard,
        currentPlayerIndex: state.currentPlayerIndex,
        scores: nextScores,
        segments: nextSegments,
        extraTurnOnScore: state.extraTurnOnScore,
        isGameOver: true,
        winnerIndex: p0 == p1 ? null : (p0 > p1 ? 0 : 1),
        isDraw: p0 == p1,
        lastMoveIndex: move.index,
      );
    }

    final keepTurn = state.extraTurnOnScore && newlyCompleted.isNotEmpty;
    return SosState(
      gridSize: state.gridSize,
      board: nextBoard,
      currentPlayerIndex:
          keepTurn ? state.currentPlayerIndex : 1 - state.currentPlayerIndex,
      scores: nextScores,
      segments: nextSegments,
      extraTurnOnScore: state.extraTurnOnScore,
      lastMoveIndex: move.index,
    );
  }

  static SosMove pickAiMove(SosState state, {Random? rng}) {
    final random = rng ?? Random();
    final emptyIndices = <int>[];
    for (var i = 0; i < state.board.length; i++) {
      if (state.board[i] == null) emptyIndices.add(i);
    }
    if (emptyIndices.isEmpty) {
      throw StateError('No moves left');
    }

    SosMove? bestScoringMove;
    var bestCount = 0;
    for (final i in emptyIndices) {
      for (final letter in const ['S', 'O']) {
        final copy = List<String?>.from(state.board);
        copy[i] = letter;
        final hits = detectNewSos(
          copy,
          state.gridSize,
          i,
          letter,
          state.currentPlayerIndex,
        ).length;
        if (hits > bestCount) {
          bestCount = hits;
          bestScoringMove = SosMove(index: i, letter: letter);
        }
      }
    }
    if (bestScoringMove != null) return bestScoringMove;

    // Otherwise filter moves that don't immediately hand the opponent an SOS.
    final safeMoves = <SosMove>[];
    for (final i in emptyIndices) {
      for (final letter in const ['S', 'O']) {
        final copy = List<String?>.from(state.board);
        copy[i] = letter;
        if (!_createsThreat(copy, state.gridSize, i, letter)) {
          safeMoves.add(SosMove(index: i, letter: letter));
        }
      }
    }

    if (safeMoves.isNotEmpty) {
      return safeMoves[random.nextInt(safeMoves.length)];
    }
    return SosMove(
      index: emptyIndices[random.nextInt(emptyIndices.length)],
      letter: random.nextBool() ? 'S' : 'O',
    );
  }

  static bool _createsThreat(List<String?> board, int n, int idxPlaced, String letter) {
    final empty = <int>[];
    for (var i = 0; i < board.length; i++) {
      if (board[i] == null) empty.add(i);
    }
    // Check neighbor cells near idxPlaced only for speed
    final r0 = idxPlaced ~/ n;
    final c0 = idxPlaced % n;
    for (final i in empty) {
      final r = i ~/ n;
      final c = i % n;
      if ((r - r0).abs() > 2 || (c - c0).abs() > 2) continue;
      for (final nextLetter in const ['S', 'O']) {
        board[i] = nextLetter;
        final hits = detectNewSos(board, n, i, nextLetter, 0);
        board[i] = null;
        if (hits.isNotEmpty) return true;
      }
    }
    return false;
  }
}
