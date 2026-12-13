import 'dart:math';

import 'package:equatable/equatable.dart';

enum NpatCategory {
  name('name', 'Name'),
  place('place', 'Place'),
  animal('animal', 'Animal'),
  thing('thing', 'Thing');

  const NpatCategory(this.key, this.label);
  final String key;
  final String label;
}

class NpatConfig extends Equatable {
  const NpatConfig({
    this.totalRounds = 3,
    this.roundSeconds = 60,
    this.uniquePoints = 10,
    this.sharedPoints = 5,
  });

  final int totalRounds;
  final int roundSeconds;
  final int uniquePoints;
  final int sharedPoints;

  factory NpatConfig.fromJson(Map<String, dynamic> json) => NpatConfig(
        totalRounds: (json['totalRounds'] as num?)?.toInt() ?? 3,
        roundSeconds: (json['roundSeconds'] as num?)?.toInt() ?? 60,
        uniquePoints: (json['uniquePoints'] as num?)?.toInt() ?? 10,
        sharedPoints: (json['sharedPoints'] as num?)?.toInt() ?? 5,
      );

  Map<String, dynamic> toJson() => {
        'totalRounds': totalRounds,
        'roundSeconds': roundSeconds,
        'uniquePoints': uniquePoints,
        'sharedPoints': sharedPoints,
      };

  @override
  List<Object?> get props =>
      [totalRounds, roundSeconds, uniquePoints, sharedPoints];
}

enum NpatPhase { answering, disputeReview, roundResult, finished }

class NpatRoundResult extends Equatable {
  const NpatRoundResult({
    required this.roundNumber,
    required this.letter,
    required this.answersByPlayer,
    required this.disputedKeys,
    required this.roundScores,
  });

  final int roundNumber;
  final String letter;
  // playerId -> { 'name': '...', 'place': '...', 'animal': '...', 'thing': '...' }
  final Map<String, Map<String, String>> answersByPlayer;
  // Set of "{playerId}:{categoryKey}" toggled as rejected/invalid during review
  final Set<String> disputedKeys;
  final Map<String, int> roundScores;

  factory NpatRoundResult.fromJson(Map<String, dynamic> json) {
    final rawAns = json['answersByPlayer'] as Map<String, dynamic>? ?? {};
    final parsedAns = rawAns.map(
      (pid, catMap) => MapEntry(
        pid,
        Map<String, String>.from(catMap as Map),
      ),
    );
    final rawScores = json['roundScores'] as Map<String, dynamic>? ?? {};
    return NpatRoundResult(
      roundNumber: (json['roundNumber'] as num?)?.toInt() ?? 1,
      letter: (json['letter'] as String?) ?? 'A',
      answersByPlayer: parsedAns,
      disputedKeys: Set<String>.from(json['disputedKeys'] ?? const []),
      roundScores: rawScores.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
    );
  }

  Map<String, dynamic> toJson() => {
        'roundNumber': roundNumber,
        'letter': letter,
        'answersByPlayer': answersByPlayer,
        'disputedKeys': disputedKeys.toList(),
        'roundScores': roundScores,
      };

  @override
  List<Object?> get props =>
      [roundNumber, letter, answersByPlayer, disputedKeys, roundScores];
}

class NpatState extends Equatable {
  const NpatState({
    required this.config,
    required this.currentRound,
    required this.currentLetter,
    required this.usedLetters,
    required this.phase,
    required this.totalScores,
    required this.submittedPlayers,
    required this.currentAnswers,
    required this.currentDisputes,
    required this.history,
    this.winnerIds = const [],
  });

  factory NpatState.initial({
    required List<String> playerIds,
    NpatConfig config = const NpatConfig(),
    Random? rng,
  }) {
    final letter = pickRandomLetter(const {}, rng: rng);
    return NpatState(
      config: config,
      currentRound: 1,
      currentLetter: letter,
      usedLetters: {letter},
      phase: NpatPhase.answering,
      totalScores: {for (final id in playerIds) id: 0},
      submittedPlayers: const {},
      currentAnswers: const {},
      currentDisputes: const {},
      history: const [],
    );
  }

  final NpatConfig config;
  final int currentRound;
  final String currentLetter;
  final Set<String> usedLetters;
  final NpatPhase phase;
  final Map<String, int> totalScores;
  final Set<String> submittedPlayers;
  final Map<String, Map<String, String>> currentAnswers;
  final Set<String> currentDisputes;
  final List<NpatRoundResult> history;
  final List<String> winnerIds;

  bool get isGameOver => phase == NpatPhase.finished;

  static const String alphabet = 'ABCDEFGHIJKLMNOPRSTUVW';

  static String pickRandomLetter(Set<String> used, {Random? rng}) {
    final pool = alphabet.split('').where((l) => !used.contains(l)).toList();
    final effective = pool.isNotEmpty ? pool : alphabet.split('');
    final random = rng ?? Random();
    return effective[random.nextInt(effective.length)];
  }

  factory NpatState.fromJson(Map<String, dynamic> json) {
    final rawAns = json['currentAnswers'] as Map<String, dynamic>? ?? {};
    return NpatState(
      config: NpatConfig.fromJson(
          Map<String, dynamic>.from(json['config'] as Map? ?? const {})),
      currentRound: (json['currentRound'] as num?)?.toInt() ?? 1,
      currentLetter: (json['currentLetter'] as String?) ?? 'A',
      usedLetters: Set<String>.from(json['usedLetters'] ?? const []),
      phase: NpatPhase.values.firstWhere(
        (p) => p.name == json['phase'],
        orElse: () => NpatPhase.answering,
      ),
      totalScores: (json['totalScores'] as Map<String, dynamic>? ?? {})
          .map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
      submittedPlayers: Set<String>.from(json['submittedPlayers'] ?? const []),
      currentAnswers: rawAns.map(
        (pid, m) => MapEntry(pid, Map<String, String>.from(m as Map)),
      ),
      currentDisputes: Set<String>.from(json['currentDisputes'] ?? const []),
      history: (json['history'] as List<dynamic>? ?? const [])
          .map((e) => NpatRoundResult.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      winnerIds: List<String>.from(json['winnerIds'] ?? const []),
    );
  }

  Map<String, dynamic> toJson() => {
        'config': config.toJson(),
        'currentRound': currentRound,
        'currentLetter': currentLetter,
        'usedLetters': usedLetters.toList(),
        'phase': phase.name,
        'totalScores': totalScores,
        'submittedPlayers': submittedPlayers.toList(),
        'currentAnswers': currentAnswers,
        'currentDisputes': currentDisputes.toList(),
        'history': history.map((h) => h.toJson()).toList(),
        'winnerIds': winnerIds,
      };

  @override
  List<Object?> get props => [
        config,
        currentRound,
        currentLetter,
        usedLetters,
        phase,
        totalScores,
        submittedPlayers,
        currentAnswers,
        currentDisputes,
        history,
        winnerIds,
      ];
}

class NpatEngine {
  const NpatEngine._();

  static bool isBasicValidAnswer(String answer, String requiredLetter) {
    final cleaned = answer.trim();
    if (cleaned.length < 2) return false;
    if (!RegExp(r'^[A-Za-z][A-Za-z\s\-]*$').hasMatch(cleaned)) return false;
    return cleaned[0].toUpperCase() == requiredLetter.toUpperCase();
  }

  static NpatState submitAnswers(
    NpatState state, {
    required String playerId,
    required Map<String, String> answers,
    required List<String> allPlayerIds,
  }) {
    if (state.phase != NpatPhase.answering) {
      throw StateError('Cannot submit answers during ${state.phase.name}');
    }

    final normalized = <String, String>{};
    for (final cat in NpatCategory.values) {
      normalized[cat.key] = (answers[cat.key] ?? '').trim();
    }

    final nextAnswers = Map<String, Map<String, String>>.from(state.currentAnswers);
    nextAnswers[playerId] = normalized;
    final nextSubmitted = {...state.submittedPlayers, playerId};

    final allIn = allPlayerIds.every(nextSubmitted.contains);
    return NpatState(
      config: state.config,
      currentRound: state.currentRound,
      currentLetter: state.currentLetter,
      usedLetters: state.usedLetters,
      phase: allIn ? NpatPhase.disputeReview : NpatPhase.answering,
      totalScores: state.totalScores,
      submittedPlayers: nextSubmitted,
      currentAnswers: nextAnswers,
      currentDisputes: state.currentDisputes,
      history: state.history,
    );
  }

  static NpatState toggleDispute(
    NpatState state, {
    required String targetPlayerId,
    required String categoryKey,
  }) {
    if (state.phase != NpatPhase.disputeReview) return state;
    final key = '$targetPlayerId:$categoryKey';
    final next = Set<String>.from(state.currentDisputes);
    if (next.contains(key)) {
      next.remove(key);
    } else {
      next.add(key);
    }
    return NpatState(
      config: state.config,
      currentRound: state.currentRound,
      currentLetter: state.currentLetter,
      usedLetters: state.usedLetters,
      phase: state.phase,
      totalScores: state.totalScores,
      submittedPlayers: state.submittedPlayers,
      currentAnswers: state.currentAnswers,
      currentDisputes: next,
      history: state.history,
    );
  }

  static Map<String, int> computeRoundScores(NpatState state) {
    final scores = {for (final pid in state.totalScores.keys) pid: 0};
    for (final cat in NpatCategory.values) {
      final validAnswers = <String, String>{};
      final freq = <String, int>{};

      for (final pid in state.totalScores.keys) {
        final raw = state.currentAnswers[pid]?[cat.key] ?? '';
        final disputed = state.currentDisputes.contains('$pid:${cat.key}');
        if (!disputed && isBasicValidAnswer(raw, state.currentLetter)) {
          final norm = raw.trim().toLowerCase();
          validAnswers[pid] = norm;
          freq[norm] = (freq[norm] ?? 0) + 1;
        }
      }

      for (final entry in validAnswers.entries) {
        final count = freq[entry.value] ?? 1;
        scores[entry.key] = (scores[entry.key] ?? 0) +
            (count > 1 ? state.config.sharedPoints : state.config.uniquePoints);
      }
    }
    return scores;
  }

  static NpatState finalizeRound(NpatState state, {Random? rng}) {
    if (state.phase != NpatPhase.disputeReview) {
      throw StateError('Must be in disputeReview to finalize round');
    }
    final roundScores = computeRoundScores(state);
    final updatedTotals = Map<String, int>.from(state.totalScores);
    for (final entry in roundScores.entries) {
      updatedTotals[entry.key] = (updatedTotals[entry.key] ?? 0) + entry.value;
    }

    final result = NpatRoundResult(
      roundNumber: state.currentRound,
      letter: state.currentLetter,
      answersByPlayer: state.currentAnswers,
      disputedKeys: state.currentDisputes,
      roundScores: roundScores,
    );

    final nextHistory = [...state.history, result];
    final finished = state.currentRound >= state.config.totalRounds;

    if (finished) {
      final maxScore = updatedTotals.values.fold<int>(0, max);
      final winners = updatedTotals.entries
          .where((e) => e.value == maxScore)
          .map((e) => e.key)
          .toList();
      return NpatState(
        config: state.config,
        currentRound: state.currentRound,
        currentLetter: state.currentLetter,
        usedLetters: state.usedLetters,
        phase: NpatPhase.finished,
        totalScores: updatedTotals,
        submittedPlayers: const {},
        currentAnswers: const {},
        currentDisputes: const {},
        history: nextHistory,
        winnerIds: winners,
      );
    }

    final nextLetter = NpatState.pickRandomLetter(state.usedLetters, rng: rng);
    return NpatState(
      config: state.config,
      currentRound: state.currentRound + 1,
      currentLetter: nextLetter,
      usedLetters: {...state.usedLetters, nextLetter},
      phase: NpatPhase.answering,
      totalScores: updatedTotals,
      submittedPlayers: const {},
      currentAnswers: const {},
      currentDisputes: const {},
      history: nextHistory,
    );
  }

  static const Map<String, Map<String, List<String>>> _aiBank = {
    'name': {
      'A': ['Alice', 'Arthur'],
      'B': ['Bella', 'Benjamin'],
      'C': ['Clara', 'Caleb'],
      'D': ['Daniel', 'Diana'],
      'E': ['Elena', 'Ethan'],
      'F': ['Fiona', 'Felix'],
      'G': ['Grace', 'Gabriel'],
      'H': ['Hannah', 'Henry'],
      'I': ['Iris', 'Isaac'],
      'J': ['Julian', 'Jasmine'],
      'K': ['Kiran', 'Kevin'],
      'L': ['Liam', 'Lucas'],
      'M': ['Maya', 'Mateo'],
      'N': ['Nora', 'Nathan'],
      'O': ['Olivia', 'Oscar'],
      'P': ['Priya', 'Peter'],
      'R': ['Rohan', 'Rachel'],
      'S': ['Sofia', 'Samuel'],
      'T': ['Tessa', 'Thomas'],
      'U': ['Uma', 'Ulysses'],
      'V': ['Victor', 'Violet'],
      'W': ['Willow', 'Wyatt'],
    },
    'place': {
      'A': ['Athens', 'Austria'],
      'B': ['Berlin', 'Brazil'],
      'C': ['Cairo', 'Canada'],
      'D': ['Dublin', 'Denmark'],
      'E': ['Edinburgh', 'Egypt'],
      'F': ['Florence', 'Finland'],
      'G': ['Geneva', 'Greece'],
      'H': ['Havana', 'Hungary'],
      'I': ['Istanbul', 'Iceland'],
      'J': ['Jaipur', 'Japan'],
      'K': ['Kyoto', 'Kenya'],
      'L': ['Lisbon', 'London'],
      'M': ['Madrid', 'Morocco'],
      'N': ['Nairobi', 'Norway'],
      'O': ['Oslo', 'Ottawa'],
      'P': ['Paris', 'Portugal'],
      'R': ['Rome', 'Reykjavik'],
      'S': ['Seoul', 'Spain'],
      'T': ['Tokyo', 'Toronto'],
      'U': ['Utrecht', 'Uruguay'],
      'V': ['Vienna', 'Venice'],
      'W': ['Warsaw', 'Wales'],
    },
    'animal': {
      'A': ['Antelope', 'Albatross'],
      'B': ['Badger', 'Bear'],
      'C': ['Cheetah', 'Camel'],
      'D': ['Dolphin', 'Duck'],
      'E': ['Elephant', 'Eagle'],
      'F': ['Falcon', 'Fox'],
      'G': ['Giraffe', 'Gazelle'],
      'H': ['Hedgehog', 'Heron'],
      'I': ['Iguana', 'Impala'],
      'J': ['Jaguar', 'Jackal'],
      'K': ['Kangaroo', 'Koala'],
      'L': ['Leopard', 'Lemur'],
      'M': ['Meerkat', 'Moose'],
      'N': ['Narwhal', 'Newt'],
      'O': ['Octopus', 'Otter'],
      'P': ['Penguin', 'Panda'],
      'R': ['Rabbit', 'Raven'],
      'S': ['Squirrel', 'Seal'],
      'T': ['Tortoise', 'Tiger'],
      'U': ['Urchin', 'Urial'],
      'V': ['Vulture', 'Vole'],
      'W': ['Walrus', 'Wolf'],
    },
    'thing': {
      'A': ['Anchor', 'Atlas'],
      'B': ['Backpack', 'Bicycle'],
      'C': ['Compass', 'Clock'],
      'D': ['Diary', 'Drum'],
      'E': ['Envelope', 'Easel'],
      'F': ['Fountain', 'Flute'],
      'G': ['Globe', 'Guitar'],
      'H': ['Hammer', 'Helmet'],
      'I': ['Inkwell', 'Iron'],
      'J': ['Journal', 'Jacket'],
      'K': ['Kettle', 'Keychain'],
      'L': ['Lantern', 'Ladder'],
      'M': ['Microscope', 'Map'],
      'N': ['Notebook', 'Needle'],
      'O': ['Oar', 'Organ'],
      'P': ['Pencil', 'Piano'],
      'R': ['Ruler', 'Radio'],
      'S': ['Sketchbook', 'Stapler'],
      'T': ['Telescope', 'Teapot'],
      'U': ['Umbrella', 'Ukulele'],
      'V': ['Violin', 'Vase'],
      'W': ['Whistle', 'Watch'],
    },
  };

  static Map<String, String> generateAiAnswers(String letter, {Random? rng}) {
    final random = rng ?? Random();
    final upper = letter.toUpperCase();
    final result = <String, String>{};
    for (final cat in NpatCategory.values) {
      final list = _aiBank[cat.key]?[upper];
      if (list != null && list.isNotEmpty && random.nextDouble() > 0.08) {
        result[cat.key] = list[random.nextInt(list.length)];
      } else {
        result[cat.key] = '';
      }
    }
    return result;
  }
}
