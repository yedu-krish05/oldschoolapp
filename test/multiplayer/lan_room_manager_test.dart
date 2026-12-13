import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

void main() {
  group('LanMessage protocol validation', () {
    test('parses valid messages and rejects malformed or unknown types', () {
      final raw = jsonEncode({
        'type': LanMessageType.joinRoom,
        'payload': {'roomCode': 'AB12CD', 'playerId': 'p1', 'username': 'Host'},
        'timestamp': 12345,
        'requestId': 'req-1',
      });
      final parsed = LanMessage.parse(raw);
      expect(parsed.type, LanMessageType.joinRoom);
      expect(parsed.payload['roomCode'], 'AB12CD');
      expect(parsed.requestId, 'req-1');

      expect(
        () => LanMessage.parse('not-json'),
        throwsA(isA<LanProtocolException>()),
      );
      expect(
        () => LanMessage.parse('[1, 2, 3]'),
        throwsA(isA<LanProtocolException>()),
      );
      expect(
        () => LanMessage.parse(jsonEncode({'type': 'hack_win', 'payload': {}})),
        throwsA(isA<LanProtocolException>()),
      );
      expect(
        () => LanMessage.parse(
            jsonEncode({'type': LanMessageType.ping, 'payload': 'bad'})),
        throwsA(isA<LanProtocolException>()),
      );
      expect(
        () => LanMessage.parse([1, 2, 3]), // non-text frame
        throwsA(isA<LanProtocolException>()),
      );
    });
  });

  group('LanRoomManager room lifecycle & security', () {
    test('creates room with unique code, rejects duplicate codes and capacity violations',
        () {
      final mgr = LanRoomManager();
      final snap = mgr.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        roomCode: 'NB2026',
      );
      expect(snap.roomCode, 'NB2026');
      expect(snap.hostPlayerId, 'host-1');
      expect(snap.players['host-1']?.isHost, isTrue);
      expect(snap.players['host-1']?.seatIndex, 0);

      // Duplicate room code rejected
      expect(
        () => mgr.createRoom(
          gameType: GameType.sos,
          hostPlayerId: 'host-2',
          hostUsername: 'Bob',
          roomCode: 'nb2026',
        ),
        throwsA(
          isA<LanRoomException>()
              .having((e) => e.code, 'code', 'duplicate_room_code'),
        ),
      );

      // Unsupported capacity rejected
      expect(
        () => mgr.createRoom(
          gameType: GameType.ticTacToe,
          hostPlayerId: 'host-3',
          hostUsername: 'Cara',
          maxPlayers: 4,
        ),
        throwsA(
          isA<LanRoomException>()
              .having((e) => e.code, 'code', 'invalid_capacity'),
        ),
      );

      // Configurable capacity works for NPAT (e.g. 3 players)
      final npatSnap = mgr.createRoom(
        gameType: GameType.npat,
        hostPlayerId: 'host-4',
        hostUsername: 'Dan',
        maxPlayers: 3,
      );
      expect(npatSnap.maxPlayers, 3);
      expect(npatSnap.roomCode, isNot('NB2026'));
    });

    test('enforces capacity, non-member, turn ownership, and rejects client result overrides',
        () {
      final mgr = LanRoomManager();
      final created = mgr.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'p1',
        hostUsername: 'Alice',
        roomCode: 'TTT123',
      );

      final joined = mgr.joinRoom(
        roomCode: 'ttt123',
        playerId: 'p2',
        username: 'Bob',
      );
      expect(joined.player.seatIndex, 1);

      // Third player rejected when capacity is 2
      expect(
        () => mgr.joinRoom(
          roomCode: 'TTT123',
          playerId: 'p3',
          username: 'Intruder',
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'room_full'),
        ),
      );

      // Ready up both players -> starts match
      expect(
        mgr.setPlayerReady(roomId: created.roomId, playerId: 'p1', ready: true),
        isFalse,
      );
      expect(
        mgr.setPlayerReady(roomId: created.roomId, playerId: 'p2', ready: true),
        isTrue,
      );

      // Non-member rejected
      expect(
        () => mgr.applyMove(
          roomId: created.roomId,
          playerId: 'p3',
          move: {'cellIndex': 0},
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'not_a_member'),
        ),
      );

      // Wrong turn rejected (Seat 0 goes first)
      expect(
        () => mgr.applyMove(
          roomId: created.roomId,
          playerId: 'p2',
          move: {'cellIndex': 0},
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'not_your_turn'),
        ),
      );

      // Client-submitted result override rejected
      expect(
        () => mgr.applyMove(
          roomId: created.roomId,
          playerId: 'p1',
          move: {'cellIndex': 0, 'winnerId': 'p1', 'scores': {'p1': 99}},
        ),
        throwsA(
          isA<LanRoomException>()
              .having((e) => e.code, 'code', 'unauthorized_payload'),
        ),
      );

      // Valid authoritative moves to victory
      mgr.applyMove(roomId: created.roomId, playerId: 'p1', move: {'cellIndex': 0});
      mgr.applyMove(roomId: created.roomId, playerId: 'p2', move: {'cellIndex': 3});
      mgr.applyMove(roomId: created.roomId, playerId: 'p1', move: {'cellIndex': 1});
      mgr.applyMove(roomId: created.roomId, playerId: 'p2', move: {'cellIndex': 4});
      final winOutcome = mgr.applyMove(
        roomId: created.roomId,
        playerId: 'p1',
        move: {'cellIndex': 2},
      );

      expect(winOutcome.finished, isTrue);
      final finalSnap = mgr.snapshotForPlayer(created.roomId, 'p1')!;
      expect(finalSnap.status, LanRoomStatus.finished);
      expect(finalSnap.winnerId, 'p1');
      expect(finalSnap.scores, {'p1': 1, 'p2': 0});
    });

    test('isolates Battleship fleets and Hangman secret word from opponents', () {
      final mgr = LanRoomManager();

      // Battleship secret isolation
      final bsRoom = mgr.createRoom(
        gameType: GameType.battleship,
        hostPlayerId: 'p1',
        hostUsername: 'Admiral1',
        config: const {'boardSize': 8},
      );
      mgr.joinRoom(roomCode: bsRoom.roomCode, playerId: 'p2', username: 'Admiral2');
      mgr.setPlayerReady(roomId: bsRoom.roomId, playerId: 'p1', ready: true);
      mgr.setPlayerReady(roomId: bsRoom.roomId, playerId: 'p2', ready: true);

      final p1Fleet = BattleshipEngine.generateRandomFleet(8);
      final p2Fleet = BattleshipEngine.generateRandomFleet(8);

      mgr.applyMove(
        roomId: bsRoom.roomId,
        playerId: 'p1',
        move: {'ships': p1Fleet.map((s) => s.toJson()).toList()},
      );
      final readyOutcome = mgr.applyMove(
        roomId: bsRoom.roomId,
        playerId: 'p2',
        move: {'ships': p2Fleet.map((s) => s.toJson()).toList()},
      );
      expect(readyOutcome.becamePlaying, isTrue);

      final p1View = mgr.snapshotForPlayer(bsRoom.roomId, 'p1')!;
      final p2View = mgr.snapshotForPlayer(bsRoom.roomId, 'p2')!;
      expect(p1View.myFleet, p1Fleet);
      expect(p2View.myFleet, p2Fleet);
      expect(p1View.gameState.containsKey('fleets'), isFalse);
      expect(p2View.gameState.containsKey('fleets'), isFalse);

      // Hangman secret isolation
      final hmRoom = mgr.createRoom(
        gameType: GameType.hangman,
        hostPlayerId: 'p1',
        hostUsername: 'Challenger',
      );
      mgr.joinRoom(roomCode: hmRoom.roomCode, playerId: 'p2', username: 'Guesser');
      mgr.setPlayerReady(roomId: hmRoom.roomId, playerId: 'p1', ready: true);
      mgr.setPlayerReady(roomId: hmRoom.roomId, playerId: 'p2', ready: true);

      // Guesser cannot set the secret word
      expect(
        () => mgr.applyMove(
          roomId: hmRoom.roomId,
          playerId: 'p2',
          move: {'word': 'NOTEBOOK'},
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'not_authorized'),
        ),
      );

      mgr.applyMove(
        roomId: hmRoom.roomId,
        playerId: 'p1',
        move: {'word': 'PEN', 'hint': 'Writing tool'},
      );

      final guesserView = mgr.snapshotForPlayer(hmRoom.roomId, 'p2')!;
      expect(guesserView.gameState['wordLength'], 3);
      expect(guesserView.gameState['revealedAnswer'], isNull);
      expect(jsonEncode(guesserView.toJson()).contains('PEN'), isFalse);

      // Challenger cannot guess
      expect(
        () => mgr.applyMove(
          roomId: hmRoom.roomId,
          playerId: 'p1',
          move: {'letter': 'P'},
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'not_your_turn'),
        ),
      );

      // Guesser wins -> answer is now revealed
      mgr.applyMove(roomId: hmRoom.roomId, playerId: 'p2', move: {'letter': 'P'});
      mgr.applyMove(roomId: hmRoom.roomId, playerId: 'p2', move: {'letter': 'E'});
      final hmDone = mgr.applyMove(
          roomId: hmRoom.roomId, playerId: 'p2', move: {'letter': 'N'});
      expect(hmDone.finished, isTrue);
      final doneView = mgr.snapshotForPlayer(hmRoom.roomId, 'p2')!;
      expect(doneView.winnerId, 'p2');
      expect(doneView.gameState['revealedAnswer'], 'PEN');
    });

    test('handles disconnect, forfeit on active leave, and room cleanup', () {
      final mgr = LanRoomManager();
      final room = mgr.createRoom(
        gameType: GameType.sos,
        hostPlayerId: 'p1',
        hostUsername: 'Alice',
      );
      mgr.joinRoom(
        roomCode: room.roomCode,
        playerId: 'p2',
        username: 'Bob',
        clientToken: 'bob-secret',
      );

      // Disconnect in waiting resets ready and preserves seat for reconnect
      mgr.setPlayerReady(roomId: room.roomId, playerId: 'p2', ready: true);
      mgr.markDisconnected(roomId: room.roomId, playerId: 'p2');
      var snap = mgr.snapshotForPlayer(room.roomId, 'p1')!;
      expect(snap.players['p2']?.connected, isFalse);
      expect(snap.players['p2']?.ready, isFalse);

      // Reconnect restores connection
      final recon = mgr.joinRoom(
        roomCode: room.roomCode,
        playerId: 'p2',
        username: 'Bob',
        clientToken: 'bob-secret',
      );
      expect(recon.reconnected, isTrue);
      mgr.setPlayerReady(roomId: room.roomId, playerId: 'p1', ready: true);
      mgr.setPlayerReady(roomId: room.roomId, playerId: 'p2', ready: true);

      // Active match leave -> forfeit win for opponent
      final leave = mgr.leavePlayer(roomId: room.roomId, playerId: 'p2');
      expect(leave.forfeitedMatch, isTrue);
      snap = mgr.snapshotForPlayer(room.roomId, 'p1')!;
      expect(snap.status, LanRoomStatus.finished);
      expect(snap.winnerId, 'p1');

      // Disconnect remaining player and clean up
      mgr.markDisconnected(roomId: room.roomId, playerId: 'p1');
      final cleaned = mgr.cleanupDisconnectedRooms();
      expect(cleaned, contains(room.roomId));
      expect(mgr.activeRoomCount, 0);
      expect(mgr.hasRoomCode(room.roomCode), isFalse);
    });
  });

  group('Phase 11 reconnect grace (90s) and automatic room cleanup', () {
    test('preserves disconnected seat within 90s and allows same playerId to reconnect',
        () {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final mgr = LanRoomManager(clock: () => now);

      final room = mgr.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
      );
      mgr.joinRoom(
        roomCode: room.roomCode,
        playerId: 'guest-1',
        username: 'Bob',
        clientToken: 'guest-secret',
      );
      mgr.setPlayerReady(roomId: room.roomId, playerId: 'host-1', ready: true);
      mgr.setPlayerReady(roomId: room.roomId, playerId: 'guest-1', ready: true);
      mgr.applyMove(roomId: room.roomId, playerId: 'host-1', move: {'cellIndex': 0});

      mgr.markDisconnected(roomId: room.roomId, playerId: 'guest-1');

      // At 89s (< 90s grace), cleanup must preserve the seat and keep match active.
      now = now.add(const Duration(seconds: 89));
      final reportBeforeExpiry = mgr.cleanupExpiredAndIdleRooms();
      expect(reportBeforeExpiry.hasChanges, isFalse);

      var snap = mgr.snapshotForPlayer(room.roomId, 'host-1')!;
      expect(snap.status, LanRoomStatus.playing);
      expect(snap.players['guest-1']?.connected, isFalse);
      expect(snap.players['guest-1']?.seatIndex, 1);

      // Reconnecting at 89s restores seat and board state.
      final recon = mgr.joinRoom(
        roomCode: room.roomCode,
        playerId: 'guest-1',
        username: 'Bob',
        clientToken: 'guest-secret',
      );
      expect(recon.reconnected, isTrue);
      expect(recon.player.seatIndex, 1);
      expect(recon.player.connected, isTrue);
      snap = mgr.snapshotForPlayer(room.roomId, 'guest-1')!;
      expect(snap.gameState['board']?[0], 'X');
    });

    test('expires disconnected seat after 90s in waiting and playing, then cleans up idle room',
        () {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final mgr = LanRoomManager(
        clock: () => now,
        defaultIdleTimeout: const Duration(minutes: 10),
      );

      // Case 1: Waiting room guest disconnects -> seat removed after 90s.
      final waitingRoom = mgr.createRoom(
        gameType: GameType.sos,
        hostPlayerId: 'h1',
        hostUsername: 'Alice',
        roomCode: 'WAIT90',
      );
      mgr.joinRoom(roomCode: 'WAIT90', playerId: 'g1', username: 'Bob');
      mgr.markDisconnected(roomId: waitingRoom.roomId, playerId: 'g1');

      now = now.add(const Duration(seconds: 90));
      final waitExpiry = mgr.cleanupExpiredAndIdleRooms();
      expect(waitExpiry.expiredSeats, hasLength(1));
      expect(waitExpiry.expiredSeats.single.roomClosed, isFalse);
      expect(waitExpiry.expiredSeats.single.forfeitedMatch, isFalse);

      final waitSnap = mgr.snapshotForPlayer(waitingRoom.roomId, 'h1')!;
      expect(waitSnap.players.containsKey('g1'), isFalse);
      expect(waitSnap.playerOrder, ['h1']);

      // Case 2: Playing room guest disconnects -> forfeit win after 90s & block late reclaim.
      final playRoom = mgr.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'h2',
        hostUsername: 'Cara',
        roomCode: 'PLAY90',
      );
      mgr.joinRoom(roomCode: 'PLAY90', playerId: 'g2', username: 'Dan');
      mgr.setPlayerReady(roomId: playRoom.roomId, playerId: 'h2', ready: true);
      mgr.setPlayerReady(roomId: playRoom.roomId, playerId: 'g2', ready: true);
      mgr.markDisconnected(roomId: playRoom.roomId, playerId: 'g2');

      now = now.add(const Duration(seconds: 90));
      final playExpiry = mgr.cleanupExpiredAndIdleRooms();
      expect(
        playExpiry.expiredSeats.any(
          (e) => e.roomId == playRoom.roomId && e.forfeitedMatch,
        ),
        isTrue,
      );
      final playSnap = mgr.snapshotForPlayer(playRoom.roomId, 'h2')!;
      expect(playSnap.status, LanRoomStatus.finished);
      expect(playSnap.winnerId, 'h2');

      expect(
        () => mgr.joinRoom(roomCode: 'PLAY90', playerId: 'g2', username: 'Dan'),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'seat_expired'),
        ),
      );

      // Advance past idleRoomTimeout (10m) -> idle waiting & finished rooms are cleaned up.
      now = now.add(const Duration(minutes: 10));
      final idleCleanup = mgr.cleanupExpiredAndIdleRooms();
      expect(
        idleCleanup.closedRoomIds,
        containsAll([waitingRoom.roomId, playRoom.roomId]),
      );
      expect(mgr.activeRoomCount, 0);
      expect(mgr.hasRoomCode('WAIT90'), isFalse);
      expect(mgr.hasRoomCode('PLAY90'), isFalse);
    });

    test('protects active matches with connected players from idle cleanup', () {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final mgr = LanRoomManager(
        clock: () => now,
        defaultIdleTimeout: const Duration(minutes: 5),
      );

      final activeRoom = mgr.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'h1',
        hostUsername: 'Alice',
        roomCode: 'ACTV01',
      );
      mgr.joinRoom(roomCode: 'ACTV01', playerId: 'g1', username: 'Bob');
      mgr.setPlayerReady(roomId: activeRoom.roomId, playerId: 'h1', ready: true);
      mgr.setPlayerReady(roomId: activeRoom.roomId, playerId: 'g1', ready: true);

      // Even hours later, an active match with connected players must not be deleted.
      now = now.add(const Duration(hours: 2));
      final report = mgr.cleanupExpiredAndIdleRooms();
      expect(report.hasChanges, isFalse);
      expect(mgr.hasRoom(activeRoom.roomId), isTrue);
    });
  });
}
