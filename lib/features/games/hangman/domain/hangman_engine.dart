import 'dart:math';

import 'package:equatable/equatable.dart';

class HangmanWordBank {
  const HangmanWordBank._();

  static const Map<String, List<String>> categories = {
    'Animals': [
      'ELEPHANT',
      'PENGUIN',
      'GIRAFFE',
      'DOLPHIN',
      'KANGAROO',
      'CHEETAH',
      'OCTOPUS',
      'FLAMINGO',
      'HEDGEHOG',
      'SQUIRREL',
      'CHAMELEON',
      'PLATYPUS',
      'PANTHER',
      'MEERKAT',
      'ALBATROSS',
      'TORTOISE',
    ],
    'Countries': [
      'PORTUGAL',
      'JAPAN',
      'ARGENTINA',
      'MOROCCO',
      'ICELAND',
      'THAILAND',
      'CANADA',
      'AUSTRALIA',
      'SWITZERLAND',
      'BRAZIL',
      'NORWAY',
      'CROATIA',
      'VIETNAM',
      'SCOTLAND',
      'MEXICO',
      'NEWZEALAND',
    ],
    'Science': [
      'GRAVITY',
      'MOLECULE',
      'TELESCOPE',
      'ECLIPSE',
      'ELECTRON',
      'SPECTRUM',
      'CATALYST',
      'MAGNETISM',
      'NEUTRON',
      'PENDULUM',
      'OSMOSIS',
      'GALAXY',
      'COMPASS',
      'CRYSTAL',
      'VELOCITY',
      'PHOTON',
    ],
    'Food & Kitchen': [
      'PANCAKE',
      'AVOCADO',
      'CINNAMON',
      'ESPRESSO',
      'CROISSANT',
      'SPAGHETTI',
      'PINEAPPLE',
      'BLUEBERRY',
      'PRETZEL',
      'TIRAMISU',
      'HAZELNUT',
      'DUMPLING',
      'WAFFLE',
      'APRICOT',
      'PISTACHIO',
      'LEMONADE',
    ],
    'School & Study': [
      'NOTEBOOK',
      'BACKPACK',
      'GEOMETRY',
      'LIBRARY',
      'CALENDAR',
      'FOUNTAIN',
      'DIAGRAM',
      'TEXTBOOK',
      'COMPASS',
      'HOMEWORK',
      'PENCIL',
      'BLACKBOARD',
      'PROTRACTOR',
      'QUIZ',
      'BOOKMARK',
      'DICTIONARY',
    ],
    'Books & Cinema': [
      'ODYSSEY',
      'DETECTIVE',
      'SOUNDTRACK',
      'CHAPTER',
      'TREASURE',
      'PROLOGUE',
      'ADVENTURE',
      'MYSTERY',
      'DIRECTOR',
      'LANTERN',
      'CLOCKWORK',
      'VOYAGER',
      'CHARACTER',
      'SPOTLIGHT',
      'CHRONICLE',
      'FESTIVAL',
    ],
  };

  static String pickWord(String category, {Random? rng}) {
    final list = categories[category] ?? categories.values.first;
    final random = rng ?? Random();
    return list[random.nextInt(list.length)];
  }
}

class HangmanState extends Equatable {
  const HangmanState({
    required this.category,
    required this.maskedLetters,
    required this.wordLength,
    required this.guessedLetters,
    required this.wrongGuesses,
    this.maxWrongGuesses = 6,
    this.hint,
    this.revealedAnswer,
    this.isWon = false,
    this.isLost = false,
    String? secretWord,
  }) : _secretWord = secretWord;

  factory HangmanState.createLocal({
    required String category,
    required String secretWord,
    String? hint,
    int maxWrongGuesses = 6,
  }) {
    final normalized = secretWord.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    if (normalized.length < 3 || normalized.length > 18) {
      throw ArgumentError('Word must be 3–18 letters A-Z.');
    }
    return HangmanState(
      category: category,
      maskedLetters: List<String?>.filled(normalized.length, null),
      wordLength: normalized.length,
      guessedLetters: const [],
      wrongGuesses: 0,
      maxWrongGuesses: maxWrongGuesses,
      hint: hint?.trim().isEmpty == true ? null : hint?.trim(),
      secretWord: normalized,
    );
  }

  final String category;
  final List<String?> maskedLetters; // null for unguessed letters
  final int wordLength;
  final List<String> guessedLetters;
  final int wrongGuesses;
  final int maxWrongGuesses;
  final String? hint;

  /// Only populated once game is over (won or lost) so answers are never
  /// prematurely exposed in state!
  final String? revealedAnswer;
  final bool isWon;
  final bool isLost;

  /// Internal local-only secret word; omitted from public JSON projections.
  final String? _secretWord;

  bool get isGameOver => isWon || isLost;
  int get remainingAttempts => (maxWrongGuesses - wrongGuesses).clamp(0, maxWrongGuesses);

  Set<String> get wrongLetters => guessedLetters
      .where((l) => !maskedLetters.contains(l))
      .toSet();

  factory HangmanState.fromJson(Map<String, dynamic> json) {
    final rawMasked = (json['maskedLetters'] as List<dynamic>? ?? const [])
        .map((e) => e as String?)
        .toList();
    return HangmanState(
      category: (json['category'] as String?) ?? 'Animals',
      maskedLetters: rawMasked,
      wordLength: (json['wordLength'] as num?)?.toInt() ?? rawMasked.length,
      guessedLetters: List<String>.from(json['guessedLetters'] ?? const []),
      wrongGuesses: (json['wrongGuesses'] as num?)?.toInt() ?? 0,
      maxWrongGuesses: (json['maxWrongGuesses'] as num?)?.toInt() ?? 6,
      hint: json['hint'] as String?,
      revealedAnswer: json['revealedAnswer'] as String?,
      isWon: (json['isWon'] as bool?) ?? false,
      isLost: (json['isLost'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toPublicJson() => {
        'category': category,
        'maskedLetters': maskedLetters,
        'wordLength': wordLength,
        'guessedLetters': guessedLetters,
        'wrongGuesses': wrongGuesses,
        'maxWrongGuesses': maxWrongGuesses,
        'hint': hint,
        'revealedAnswer': isGameOver ? revealedAnswer : null,
        'isWon': isWon,
        'isLost': isLost,
      };

  @override
  List<Object?> get props => [
        category,
        maskedLetters,
        wordLength,
        guessedLetters,
        wrongGuesses,
        maxWrongGuesses,
        hint,
        revealedAnswer,
        isWon,
        isLost,
      ];
}

class HangmanEngine {
  const HangmanEngine._();

  static bool isValidGuess(HangmanState state, String letter) {
    if (state.isGameOver) return false;
    final l = letter.trim().toUpperCase();
    if (l.length != 1 || !RegExp(r'^[A-Z]$').hasMatch(l)) return false;
    return !state.guessedLetters.contains(l);
  }

  static HangmanState applyGuess(HangmanState state, String letter) {
    final l = letter.trim().toUpperCase();
    if (!isValidGuess(state, l)) {
      throw ArgumentError('Invalid Hangman guess: $letter');
    }
    final word = state._secretWord;
    if (word == null) {
      throw StateError('Local secret word missing for client evaluation.');
    }

    final nextGuessed = [...state.guessedLetters, l];
    final nextMasked = List<String?>.from(state.maskedLetters);
    var hit = false;
    for (var i = 0; i < word.length; i++) {
      if (word[i] == l) {
        nextMasked[i] = l;
        hit = true;
      }
    }

    final nextWrong = hit ? state.wrongGuesses : state.wrongGuesses + 1;
    final won = nextMasked.every((e) => e != null);
    final lost = !won && nextWrong >= state.maxWrongGuesses;

    return HangmanState(
      category: state.category,
      maskedLetters: nextMasked,
      wordLength: state.wordLength,
      guessedLetters: nextGuessed,
      wrongGuesses: nextWrong,
      maxWrongGuesses: state.maxWrongGuesses,
      hint: state.hint,
      revealedAnswer: (won || lost) ? word : null,
      isWon: won,
      isLost: lost,
      secretWord: word,
    );
  }
}
