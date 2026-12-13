import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

/// Ensures a completed local match is recorded to the active local profile
/// exactly once per match lifecycle, resetting only on explicit rematch.
mixin LocalMatchRecorderMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool _matchRecorded = false;

  bool get hasRecordedCurrentMatch => _matchRecorded;

  /// Resets the single-recording guard when starting a fresh match or rematch.
  void resetMatchRecording() {
    _matchRecorded = false;
  }

  /// Records a completed local match once. Subsequent calls for the same match
  /// are ignored until [resetMatchRecording] is called.
  Future<void> recordCompletedMatchOnce({
    required GameType gameType,
    required GameMode mode,
    required String opponentName,
    required bool isWin,
    required bool isDraw,
    required int myScore,
    required int opponentScore,
  }) async {
    if (_matchRecorded) return;
    _matchRecorded = true;

    // Capture repository synchronously before any await so widget disposal
    // during navigation cannot trigger ref-after-dispose errors.
    final repo = ref.read(localProfileRepositoryProvider);
    try {
      final active = await repo.ensureActiveProfile();
      await repo.recordMatch(
        profileId: active.uid,
        gameType: gameType.id,
        mode: mode.id,
        opponentName: opponentName,
        isWin: isWin,
        isDraw: isDraw,
        myScore: myScore,
        opponentScore: opponentScore,
      );
    } catch (e, st) {
      debugPrint('Failed to record local match (${gameType.id}): $e\n$st');
    }
  }
}
