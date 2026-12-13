import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

void main() {
  group('Phase 13 authoritative NPAT LAN timing', () {
    late DateTime now;
    late LanRoomManager mgr;

    setUp(() {
      now = DateTime.utc(2026, 1, 1, 12);
      mgr = LanRoomManager(clock: () => now, rng: Random(13));
    });

    void advance(Duration duration) {
      now = now.add(duration);
    }

    String createNpatRoom({
      int maxPlayers = 2,
      int roundSeconds = 30,
      int totalRounds = 1,
    }) {
      final created = mgr.createRoom(
        gameType: GameType.npat,
        hostPlayerId: 'p1',
        hostUsername: 'Alice',
        hostClientToken: 'tok-p1',
        maxPlayers: maxPlayers,
        config: {'totalRounds': totalRounds, 'roundSeconds': roundSeconds},
        autoStartWhenAllReady: false,
      );
      return created.roomId;
    }

    void join(String roomId, String playerId) {
      mgr.joinRoom(
        roomCode: mgr.snapshotForPlayer(roomId, 'p1')!.roomCode,
        playerId: playerId,
        username: playerId,
        clientToken: 'tok-$playerId',
      );
    }

    void startReady(String roomId, List<String> playerIds) {
      for (final id in playerIds) {
        mgr.setPlayerReady(roomId: roomId, playerId: id, ready: true);
      }
      mgr.startGame(roomId: roomId, hostPlayerId: 'p1');
    }

    LanRoomSnapshot snap(String roomId, String playerId) =>
        mgr.snapshotForPlayer(roomId, playerId)!;

    Map<String, String> validAnswers(String letter) => {
      'name': '${letter}lpha',
      'place': '${letter}thens',
      'animal': '${letter}nt',
      'thing': '${letter}rtifact',
    };

    test(
      'broadcasts identical deadlines and reconnect keeps remaining time',
      () {
        final roomId = createNpatRoom(roundSeconds: 30);
        join(roomId, 'p2');
        startReady(roomId, ['p1', 'p2']);

        final hostStart = snap(roomId, 'p1');
        final guestStart = snap(roomId, 'p2');
        final startedAt = hostStart.gameState['roundStartedAtMs'] as int;
        final deadline = hostStart.gameState['roundDeadlineMs'] as int;

        expect(deadline, startedAt + 30000);
        expect(guestStart.gameState['roundStartedAtMs'], startedAt);
        expect(guestStart.gameState['roundDeadlineMs'], deadline);
        expect(hostStart.gameState['remainingSeconds'], 30);
        expect(guestStart.gameState['remainingSeconds'], 30);

        advance(const Duration(seconds: 10));
        expect(snap(roomId, 'p1').gameState['remainingSeconds'], 20);
        expect(snap(roomId, 'p2').gameState['remainingSeconds'], 20);

        mgr.markDisconnected(roomId: roomId, playerId: 'p2');
        advance(const Duration(seconds: 5));

        final reconnected = mgr.joinRoom(
          roomCode: hostStart.roomCode,
          playerId: 'p2',
          username: 'p2',
          clientToken: 'tok-p2',
        );
        expect(reconnected.reconnected, isTrue);

        final guestReconnect = snap(roomId, 'p2');
        expect(guestReconnect.gameState['roundStartedAtMs'], startedAt);
        expect(guestReconnect.gameState['roundDeadlineMs'], deadline);
        // Remaining time is preserved; reconnecting never refreshes the timer.
        expect(guestReconnect.gameState['remainingSeconds'], 15);
      },
    );

    test('hides other players answers until the round is finalized', () {
      final roomId = createNpatRoom();
      join(roomId, 'p2');
      startReady(roomId, ['p1', 'p2']);
      final letter = NpatState.fromJson(
        snap(roomId, 'p1').gameState,
      ).currentLetter;

      mgr.applyMove(
        roomId: roomId,
        playerId: 'p1',
        move: {'answers': validAnswers(letter)},
      );

      final hostView = NpatState.fromJson(snap(roomId, 'p1').gameState);
      final guestView = NpatState.fromJson(snap(roomId, 'p2').gameState);
      expect(hostView.currentAnswers.keys, ['p1']);
      expect(guestView.currentAnswers, isEmpty);
      expect(guestView.submittedPlayers, contains('p1'));
    });

    test('auto-finalizes at the authoritative deadline and scores blanks', () {
      final roomId = createNpatRoom(roundSeconds: 20);
      join(roomId, 'p2');
      startReady(roomId, ['p1', 'p2']);
      final letter = NpatState.fromJson(
        snap(roomId, 'p1').gameState,
      ).currentLetter;

      mgr.applyMove(
        roomId: roomId,
        playerId: 'p1',
        move: {'answers': validAnswers(letter)},
      );

      advance(const Duration(seconds: 19));
      expect(mgr.processNpatDeadlines(), isEmpty);
      expect(snap(roomId, 'p1').gameState['remainingSeconds'], 1);
      expect(
        NpatState.fromJson(snap(roomId, 'p1').gameState).phase,
        NpatPhase.answering,
      );

      advance(const Duration(seconds: 1));
      final events = mgr.processNpatDeadlines();
      expect(events, hasLength(1));
      expect(events.single.finished, isTrue);

      final finalSnap = snap(roomId, 'p1');
      expect(finalSnap.status, LanRoomStatus.finished);
      expect(finalSnap.winnerId, 'p1');
      // Existing scoring is preserved: four unique valid answers = 40 points,
      // while the missing submission is locked in as blanks and scores 0.
      expect(finalSnap.scores, {'p1': 40, 'p2': 0});
      expect(finalSnap.gameState['phase'], NpatPhase.finished.name);
      expect(mgr.nextNpatDeadlineMs(), isNull);
    });

    test('rejects duplicate and late submissions without changing scoring', () {
      final roomId = createNpatRoom(roundSeconds: 30, totalRounds: 2);
      join(roomId, 'p2');
      startReady(roomId, ['p1', 'p2']);
      final letter = NpatState.fromJson(
        snap(roomId, 'p1').gameState,
      ).currentLetter;
      final original = validAnswers(letter);

      mgr.applyMove(
        roomId: roomId,
        playerId: 'p1',
        move: {'answers': original},
      );

      // A delayed duplicate cannot overwrite locked answers.
      expect(
        () => mgr.applyMove(
          roomId: roomId,
          playerId: 'p1',
          move: {
            'answers': {
              'name': '${letter}duplicate',
              'place': '',
              'animal': '',
              'thing': '',
            },
          },
        ),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'already_submitted',
          ),
        ),
      );
      expect(
        NpatState.fromJson(snap(roomId, 'p1').gameState).currentAnswers['p1'],
        original,
      );

      advance(const Duration(seconds: 30));
      expect(
        () => mgr.applyMove(
          roomId: roomId,
          playerId: 'p2',
          move: {'answers': validAnswers(letter)},
        ),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'round_expired',
          ),
        ),
      );

      final events = mgr.processNpatDeadlines();
      expect(events, hasLength(1));
      expect(events.single.finished, isFalse);

      final nextRound = snap(roomId, 'p1');
      expect(nextRound.status, LanRoomStatus.playing);
      expect(nextRound.gameState['phase'], NpatPhase.answering.name);
      expect(nextRound.gameState['currentRound'], 2);
      expect(nextRound.scores, {'p1': 40, 'p2': 0});
      // The next round gets a fresh authoritative deadline.
      expect(
        nextRound.gameState['roundDeadlineMs'] as int,
        now.millisecondsSinceEpoch + 30000,
      );
    });

    test(
      'review stays host-driven when everyone submits before the deadline',
      () {
        final roomId = createNpatRoom(roundSeconds: 20, totalRounds: 2);
        join(roomId, 'p2');
        startReady(roomId, ['p1', 'p2']);
        final letter = NpatState.fromJson(
          snap(roomId, 'p1').gameState,
        ).currentLetter;

        for (final pid in ['p1', 'p2']) {
          mgr.applyMove(
            roomId: roomId,
            playerId: pid,
            move: {'answers': validAnswers(letter)},
          );
        }
        expect(
          NpatState.fromJson(snap(roomId, 'p1').gameState).phase,
          NpatPhase.disputeReview,
        );

        advance(const Duration(seconds: 25));
        // All answers are in before the deadline, so the review flow is not
        // auto-finalized and disputes remain available.
        expect(mgr.processNpatDeadlines(), isEmpty);
        expect(
          NpatState.fromJson(snap(roomId, 'p1').gameState).phase,
          NpatPhase.disputeReview,
        );

        mgr.applyMove(
          roomId: roomId,
          playerId: 'p1',
          move: {
            'action': 'toggle_dispute',
            'targetPlayerId': 'p1',
            'categoryKey': 'name',
          },
        );
        final outcome = mgr.applyMove(
          roomId: roomId,
          playerId: 'p1',
          move: {'action': 'finalize_round'},
        );
        expect(outcome.finished, isFalse);

        final nextRound = snap(roomId, 'p1');
        expect(nextRound.gameState['phase'], NpatPhase.answering.name);
        expect(nextRound.gameState['currentRound'], 2);
        // p1 lost the disputed shared Name answer; p2's Name is now unique.
        expect(nextRound.scores, {'p1': 15, 'p2': 25});
        expect(
          nextRound.gameState['roundDeadlineMs'] as int,
          now.millisecondsSinceEpoch + 20000,
        );
      },
    );

    test('3-player match finalizes when a disconnected seat expires', () {
      final roomId = createNpatRoom(maxPlayers: 3, roundSeconds: 20);
      join(roomId, 'p2');
      join(roomId, 'p3');
      startReady(roomId, ['p1', 'p2', 'p3']);
      final letter = NpatState.fromJson(
        snap(roomId, 'p1').gameState,
      ).currentLetter;

      mgr.applyMove(
        roomId: roomId,
        playerId: 'p1',
        move: {'answers': validAnswers(letter)},
      );
      // p1 and p3 share a Name answer so existing shared scoring still applies.
      mgr.applyMove(
        roomId: roomId,
        playerId: 'p3',
        move: {
          'answers': {
            'name': '${letter}lpha',
            'place': '${letter}rgentina',
            'animal': '${letter}ntelope',
            'thing': '${letter}pron',
          },
        },
      );
      mgr.markDisconnected(roomId: roomId, playerId: 'p2');

      advance(const Duration(seconds: 91));
      final cleanup = mgr.cleanupExpiredAndIdleRooms();
      expect(cleanup.expiredSeats.map((e) => e.playerId), contains('p2'));
      expect(cleanup.closedRoomIds, isEmpty);

      expect(
        () => mgr.joinRoom(
          roomCode: snap(roomId, 'p1').roomCode,
          playerId: 'p2',
          username: 'p2',
          clientToken: 'tok-p2',
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'seat_expired'),
        ),
      );

      final events = mgr.processNpatDeadlines();
      expect(events, hasLength(1));
      expect(events.single.finished, isTrue);

      final finalSnap = snap(roomId, 'p1');
      expect(finalSnap.status, LanRoomStatus.finished);
      // p1: shared name 5 + three unique 10s = 35. p3 matches. p2 timed out.
      expect(finalSnap.scores, {'p1': 35, 'p2': 0, 'p3': 35});
      expect(finalSnap.isDraw, isTrue);
    });

    test(
      '4-player match continues with remaining players after a seat expires',
      () {
        final roomId = createNpatRoom(maxPlayers: 4, roundSeconds: 20);
        join(roomId, 'p2');
        join(roomId, 'p3');
        join(roomId, 'p4');
        startReady(roomId, ['p1', 'p2', 'p3', 'p4']);
        final letter = NpatState.fromJson(
          snap(roomId, 'p1').gameState,
        ).currentLetter;

        for (final pid in ['p1', 'p2', 'p3']) {
          mgr.applyMove(
            roomId: roomId,
            playerId: pid,
            move: {'answers': validAnswers(letter)},
          );
        }
        mgr.markDisconnected(roomId: roomId, playerId: 'p4');

        advance(const Duration(seconds: 91));
        final cleanup = mgr.cleanupExpiredAndIdleRooms();
        expect(cleanup.expiredSeats.map((e) => e.playerId), contains('p4'));
        expect(cleanup.expiredSeats.single.forfeitedMatch, isFalse);
        expect(cleanup.closedRoomIds, isEmpty);

        final events = mgr.processNpatDeadlines();
        expect(events, hasLength(1));
        expect(events.single.finished, isTrue);

        final finalSnap = snap(roomId, 'p1');
        expect(finalSnap.status, LanRoomStatus.finished);
        // The expired seat cannot stall the round or alter connected scores.
        // All three connected players gave identical answers, so every category
        // is shared and worth 5 points (4 categories = 20 each).
        expect(finalSnap.scores, {'p1': 20, 'p2': 20, 'p3': 20, 'p4': 0});
        expect(finalSnap.winnerId, isNull);
        expect(finalSnap.isDraw, isTrue);
      },
    );

    test('host maintenance sweep finalizes expired NPAT deadlines', () {
      final hostMgr = LanRoomManager(clock: () => now, rng: Random(13));
      final server = LanHostServer(roomManager: hostMgr);
      final created = server.createHostedRoom(
        gameType: GameType.npat,
        hostPlayerId: 'p1',
        hostUsername: 'Alice',
        hostClientToken: 'tok-p1',
        config: const {'totalRounds': 1, 'roundSeconds': 20},
        autoStartWhenAllReady: false,
      );
      hostMgr.joinRoom(
        roomCode: created.roomCode,
        playerId: 'p2',
        username: 'p2',
        clientToken: 'tok-p2',
      );
      hostMgr.setPlayerReady(
        roomId: created.roomId,
        playerId: 'p1',
        ready: true,
      );
      hostMgr.setPlayerReady(
        roomId: created.roomId,
        playerId: 'p2',
        ready: true,
      );
      server.startHostedGame(roomId: created.roomId, hostPlayerId: 'p1');
      final letter = NpatState.fromJson(
        hostMgr.snapshotForPlayer(created.roomId, 'p1')!.gameState,
      ).currentLetter;
      server.submitHostMove(
        roomId: created.roomId,
        hostPlayerId: 'p1',
        move: {'answers': validAnswers(letter)},
      );

      advance(const Duration(seconds: 20));
      // No seats expire here, so the maintenance report has no changes, but the
      // NPAT deadline sweep must still run and finalize the round.
      final report = server.runCleanupCycle();
      expect(report.hasChanges, isFalse);

      final finalSnap = hostMgr.snapshotForPlayer(created.roomId, 'p1')!;
      expect(finalSnap.status, LanRoomStatus.finished);
      expect(finalSnap.gameState['phase'], NpatPhase.finished.name);
      expect(finalSnap.scores, {'p1': 40, 'p2': 0});
    });
  });
}
