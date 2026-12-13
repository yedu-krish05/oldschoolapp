import 'package:flutter/material.dart';

enum GameType {
  ticTacToe('tic_tac_toe', 'Tic-Tac-Toe'),
  sos('sos', 'SOS'),
  dotsAndBoxes('dots_and_boxes', 'Dots & Boxes'),
  hangman('hangman', 'Hangman'),
  npat('npat', 'Name, Place, Animal, Thing'),
  battleship('battleship', 'Battleship');

  const GameType(this.id, this.title);

  final String id;
  final String title;

  static GameType fromId(String id) {
    return GameType.values.firstWhere(
      (g) => g.id == id,
      orElse: () => GameType.ticTacToe,
    );
  }
}

enum GameCategory {
  all('All'),
  strategy('Strategy'),
  wordAndTrivia('Word & Trivia'),
  quick('Quick 2P'),
  solo('Solo AI');

  const GameCategory(this.label);
  final String label;
}

enum GameMode {
  soloAi('solo_ai', 'Solo vs AI'),
  passAndPlay('pass_and_play', 'Pass & Play'),
  onlinePrivate('online_private', 'Private Room'),
  onlinePublic('online_public', 'Public Match');

  const GameMode(this.id, this.label);
  final String id;
  final String label;

  static GameMode fromId(String id) {
    return GameMode.values.firstWhere(
      (m) => m.id == id,
      orElse: () => GameMode.onlinePrivate,
    );
  }
}

class GameCatalogEntry {
  const GameCatalogEntry({
    required this.type,
    required this.shortTitle,
    required this.subtitle,
    required this.description,
    required this.icon,
    required this.accentColor,
    required this.categories,
    required this.playersLabel,
    required this.estimatedMinutes,
    required this.rulesBullets,
  });

  final GameType type;
  final String shortTitle;
  final String subtitle;
  final String description;
  final IconData icon;
  final Color accentColor;
  final List<GameCategory> categories;
  final String playersLabel;
  final String estimatedMinutes;
  final List<String> rulesBullets;
}

class GameCatalog {
  const GameCatalog._();

  static const List<GameCatalogEntry> all = [
    GameCatalogEntry(
      type: GameType.ticTacToe,
      shortTitle: 'Tic-Tac-Toe',
      subtitle: 'Classic 3×3 X & O duel',
      description:
          'Claim three marks in a row horizontally, vertically, or diagonally before your opponent.',
      icon: Icons.grid_3x3_rounded,
      accentColor: Color(0xFF2855B8),
      categories: [GameCategory.strategy, GameCategory.quick, GameCategory.solo],
      playersLabel: '2 Players',
      estimatedMinutes: '1-2 min',
      rulesBullets: [
        'Players take turns placing X or O on an empty 3×3 cell.',
        'First player to align 3 marks horizontally, vertically, or diagonally wins.',
        'If all 9 squares are filled with no winner, the match ends in a draw.',
      ],
    ),
    GameCatalogEntry(
      type: GameType.sos,
      shortTitle: 'SOS',
      subtitle: 'Spell S-O-S to chain turns',
      description:
          'Place either S or O on a configurable grid. Every newly formed S-O-S scores 1 point!',
      icon: Icons.spellcheck_rounded,
      accentColor: Color(0xFFD64933),
      categories: [GameCategory.strategy, GameCategory.wordAndTrivia, GameCategory.solo],
      playersLabel: '2 Players',
      estimatedMinutes: '3-5 min',
      rulesBullets: [
        'On each turn, choose either S or O and place it in any empty square.',
        'Every new S-O-S formed horizontally, vertically, or diagonally awards 1 point.',
        'In Extra Turn mode, scoring an S-O-S grants another turn immediately.',
        'Game ends when the grid is completely filled; highest score wins.',
      ],
    ),
    GameCatalogEntry(
      type: GameType.dotsAndBoxes,
      shortTitle: 'Dots & Boxes',
      subtitle: 'Draw lines, claim boxes',
      description:
          'Connect adjacent dots to close 1×1 boxes. Closing a box earns a point and an extra turn.',
      icon: Icons.border_all_rounded,
      accentColor: Color(0xFF2C7A58),
      categories: [GameCategory.strategy, GameCategory.solo],
      playersLabel: '2 Players',
      estimatedMinutes: '3-6 min',
      rulesBullets: [
        'Take turns drawing one horizontal or vertical segment between two adjacent dots.',
        'Completing the 4th side of a box claims it and awards 1 point (or 2 if two boxes close).',
        'Claiming any box grants an immediate bonus turn.',
        'When all edges are drawn, the player with the most claimed boxes wins.',
      ],
    ),
    GameCatalogEntry(
      type: GameType.hangman,
      shortTitle: 'Hangman',
      subtitle: 'Uncover the secret word',
      description:
          'Pick a category or challenge a friend with a custom secret word before 6 mistakes!',
      icon: Icons.psychology_alt_rounded,
      accentColor: Color(0xFF6B4C9A),
      categories: [GameCategory.wordAndTrivia, GameCategory.quick, GameCategory.solo],
      playersLabel: '1-2 Players',
      estimatedMinutes: '2-3 min',
      rulesBullets: [
        'Guess one letter at a time using the notebook keyboard.',
        'Correct guesses reveal every matching letter in the word.',
        'Wrong guesses draw the next part of the stick figure (6 attempts allowed).',
        'In Friend Challenge, one player secretly sets the word and optional hint.',
      ],
    ),
    GameCatalogEntry(
      type: GameType.npat,
      shortTitle: 'Name Place Animal Thing',
      subtitle: 'Beat the clock by letter',
      description:
          'Fill all four categories starting with the round letter before time runs out, then review disputes.',
      icon: Icons.fact_check_rounded,
      accentColor: Color(0xFFD88424),
      categories: [GameCategory.wordAndTrivia, GameCategory.solo],
      playersLabel: '2+ Players',
      estimatedMinutes: '4-8 min',
      rulesBullets: [
        'A random starting letter is drawn for each round.',
        'Fill Name, Place, Animal, and Thing starting with that letter before the timer expires.',
        'Unique valid answers earn 10 points; shared valid answers earn 5 points.',
        'Disputed words can be flagged for manual review before finalizing round scores.',
      ],
    ),
    GameCatalogEntry(
      type: GameType.battleship,
      shortTitle: 'Battleship',
      subtitle: 'Hide your fleet, sink theirs',
      description:
          'Secretly arrange your fleet, then fire alternating salvoes to locate and sink every enemy ship.',
      icon: Icons.directions_boat_rounded,
      accentColor: Color(0xFF0077B6),
      categories: [GameCategory.strategy, GameCategory.solo],
      playersLabel: '2 Players',
      estimatedMinutes: '5-10 min',
      rulesBullets: [
        'Arrange your fleet horizontally or vertically without overlapping ships.',
        'Opponent ship locations stay strictly hidden throughout the match.',
        'Take turns firing at grid coordinates to score Hits or Misses.',
        'Sink all enemy ships first to claim naval victory.',
      ],
    ),
  ];

  static GameCatalogEntry byType(GameType type) {
    return all.firstWhere((e) => e.type == type);
  }
}
