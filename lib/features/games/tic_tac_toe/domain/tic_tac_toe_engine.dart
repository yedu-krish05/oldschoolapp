import 'dart:math';

import 'package:equatable/equatable.dart';

class TicTacToeState extends Equatable {
  const TicTacToeState({
    required this.board,
    required this.currentPlayerIndex,
    this.winnerIndex,
    this.isDraw = false,
    this.winningLine = const [],
    this.sessionWins = const [0, 0],
    this.sessionDraws = 0,
  });

  factory TicTacToeState.initial({
    List<int> sessionWins = const [0, 0],
    int sessionDraws = 0,
  }) {
    return TicTacToeState(
      board: List<String?>.filled(9, null),
      currentPlayerIndex: 0,
      sessionWins: sessionWins,
      sessionDraws: sessionDraws,
    );
  }

  final List<String?> board; // 9 cells: 'X', 'O', or null
  final int currentPlayerIndex; // 0 = X, 1 = O
  final int? winnerIndex;
  final bool isDraw;
  final List<int> winningLine;
  final List<int> sessionWins;
  final int sessionDraws;

  bool get isGameOver => winnerIndex != null || isDraw;
  String get currentSymbol => currentPlayerIndex == 0 ? 'X' : 'O';

  factory TicTacToeState.fromJson(Map<String, dynamic> json) {
    final rawBoard = (json['board'] as List<dynamic>? ?? List.filled(9, null))
        .map((e) => e as String?)
        .toList();
    return TicTacToeState(
      board: rawBoard,
      currentPlayerIndex: (json['currentPlayerIndex'] as num?)?.toInt() ?? 0,
      winnerIndex: (json['winnerIndex'] as num?)?.toInt(),
      isDraw: (json['isDraw'] as bool?) ?? false,
      winningLine: List<int>.from(json['winningLine'] ?? const []),
      sessionWins: List<int>.from(json['sessionWins'] ?? const [0, 0]),
      sessionDraws: (json['sessionDraws'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'board': board,
        'currentPlayerIndex': currentPlayerIndex,
        'winnerIndex': winnerIndex,
        'isDraw': isDraw,
        'winningLine': winningLine,
        'sessionWins': sessionWins,
        'sessionDraws': sessionDraws,
      };

  @override
  List<Object?> get props => [
        board,
        currentPlayerIndex,
        winnerIndex,
        isDraw,
        winningLine,
        sessionWins,
        sessionDraws,
      ];
}

class TicTacToeEngine {
  const TicTacToeEngine._();

  static const List<List<int>> winLines = [
    [0, 1, 2],
    [3, 4, 5],
    [6, 7, 8],
    [0, 3, 6],
    [1, 4, 7],
    [2, 5, 8],
    [0, 4, 8],
    [2, 4, 6],
  ];

  static bool isValidMove(TicTacToeState state, int cellIndex) {
    if (state.isGameOver) return false;
    if (cellIndex < 0 || cellIndex >= 9) return false;
    return state.board[cellIndex] == null;
  }

  static TicTacToeState applyMove(TicTacToeState state, int cellIndex) {
    if (!isValidMove(state, cellIndex)) {
      throw ArgumentError('Invalid Tic-Tac-Toe move at index $cellIndex');
    }

    final nextBoard = List<String?>.from(state.board);
    nextBoard[cellIndex] = state.currentSymbol;

    for (final line in winLines) {
      final a = nextBoard[line[0]];
      final b = nextBoard[line[1]];
      final c = nextBoard[line[2]];
      if (a != null && a == b && b == c) {
        final nextWins = List<int>.from(state.sessionWins);
        nextWins[state.currentPlayerIndex] += 1;
        return TicTacToeState(
          board: nextBoard,
          currentPlayerIndex: state.currentPlayerIndex,
          winnerIndex: state.currentPlayerIndex,
          winningLine: line,
          sessionWins: nextWins,
          sessionDraws: state.sessionDraws,
        );
      }
    }

    final full = nextBoard.every((e) => e != null);
    if (full) {
      return TicTacToeState(
        board: nextBoard,
        currentPlayerIndex: state.currentPlayerIndex,
        isDraw: true,
        sessionWins: state.sessionWins,
        sessionDraws: state.sessionDraws + 1,
      );
    }

    return TicTacToeState(
      board: nextBoard,
      currentPlayerIndex: 1 - state.currentPlayerIndex,
      sessionWins: state.sessionWins,
      sessionDraws: state.sessionDraws,
    );
  }

  static int pickAiMove(TicTacToeState state, {bool hard = true, Random? rng}) {
    final available = <int>[];
    for (var i = 0; i < 9; i++) {
      if (state.board[i] == null) available.add(i);
    }
    if (available.isEmpty) return -1;

    final random = rng ?? Random();
    if (!hard && random.nextDouble() < 0.35) {
      return available[random.nextInt(available.length)];
    }

    final aiSymbol = state.currentSymbol;
    final oppSymbol = aiSymbol == 'X' ? 'O' : 'X';

    int bestScore = -1000;
    int bestMove = available.first;
    for (final move in available) {
      final copy = List<String?>.from(state.board);
      copy[move] = aiSymbol;
      final score = _minimax(copy, false, aiSymbol, oppSymbol, 0);
      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
    }
    return bestMove;
  }

  static int _minimax(
    List<String?> board,
    bool isMax,
    String aiSymbol,
    String oppSymbol,
    int depth,
  ) {
    final winner = _checkWinner(board);
    if (winner == aiSymbol) return 10 - depth;
    if (winner == oppSymbol) return depth - 10;
    if (board.every((e) => e != null)) return 0;

    if (isMax) {
      var best = -1000;
      for (var i = 0; i < 9; i++) {
        if (board[i] == null) {
          board[i] = aiSymbol;
          best = max(best, _minimax(board, false, aiSymbol, oppSymbol, depth + 1));
          board[i] = null;
        }
      }
      return best;
    } else {
      var best = 1000;
      for (var i = 0; i < 9; i++) {
        if (board[i] == null) {
          board[i] = oppSymbol;
          best = min(best, _minimax(board, true, aiSymbol, oppSymbol, depth + 1));
          board[i] = null;
        }
      }
      return best;
    }
  }

  static String? _checkWinner(List<String?> board) {
    for (final line in winLines) {
      final a = board[line[0]];
      if (a != null && a == board[line[1]] && a == board[line[2]]) {
        return a;
      }
    }
    return null;
  }
}
