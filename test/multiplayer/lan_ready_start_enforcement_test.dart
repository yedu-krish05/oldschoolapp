import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

void main() {
  group('LAN ready-state start enforcement', () {
    final fixedNow = DateTime.utc(2026, 1, 1, 12);

    ({LanRoomManager mgr, String roomId, String roomCode}) makeRoom({
      bool autoStart = false,
    }) {
      final mgr = LanRoomManager(clock: () => fixedNow);
      final created = mgr.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        hostClientToken: 'tok-host',
        autoStartWhenAllReady: autoStart,
        roomCode: 'RTS001',
      );
      return (mgr: mgr, roomId: created.roomId, roomCode: created.roomCode);
    }

    void joinGuest(
      LanRoomManager mgr,
      String roomId,
      String roomCode,
      String playerId,
    ) {
      mgr.joinRoom(
        roomCode: roomCode,
        playerId: playerId,
        username: 'Bob',
        clientToken: 'tok-$playerId',
      );
    }

    void readyAll(LanRoomManager mgr, String roomId, List<String> ids) {
      for (final id in ids) {
        mgr.setPlayerReady(roomId: roomId, playerId: id, ready: true);
      }
    }

    LanRoomStatus statusOf(LanRoomManager mgr, String roomId) =>
        mgr.snapshotForPlayer(roomId, 'host-1')!.status;

    test('all players Ready + host starts succeeds', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      readyAll(mgr, roomId, ['host-1', 'guest-1']);

      mgr.startGame(roomId: roomId, hostPlayerId: 'host-1');

      expect(statusOf(mgr, roomId), LanRoomStatus.playing);
    });

    test('one player Not Ready rejects host start', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      mgr.setPlayerReady(roomId: roomId, playerId: 'host-1', ready: true);

      expect(
        () => mgr.startGame(roomId: roomId, hostPlayerId: 'host-1'),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'players_not_ready',
          ),
        ),
      );
      expect(statusOf(mgr, roomId), LanRoomStatus.waiting);
    });

    test('host Not Ready rejects start even when guests are ready', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      mgr.setPlayerReady(roomId: roomId, playerId: 'guest-1', ready: true);

      expect(
        () => mgr.startGame(roomId: roomId, hostPlayerId: 'host-1'),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'players_not_ready',
          ),
        ),
      );
      expect(statusOf(mgr, roomId), LanRoomStatus.waiting);
    });

    test('becoming Not Ready before Start rejects the start', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      readyAll(mgr, roomId, ['host-1', 'guest-1']);
      mgr.setPlayerReady(roomId: roomId, playerId: 'guest-1', ready: false);

      expect(
        () => mgr.startGame(roomId: roomId, hostPlayerId: 'host-1'),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'players_not_ready',
          ),
        ),
      );
      expect(statusOf(mgr, roomId), LanRoomStatus.waiting);
    });

    test('reconnecting player cannot bypass readiness', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      readyAll(mgr, roomId, ['host-1', 'guest-1']);

      mgr.markDisconnected(roomId: roomId, playerId: 'guest-1');
      expect(
        mgr.snapshotForPlayer(roomId, 'host-1')!.players['guest-1']!.ready,
        isFalse,
      );

      final rejoined = mgr.joinRoom(
        roomCode: code,
        playerId: 'guest-1',
        username: 'Bob',
        clientToken: 'tok-guest-1',
      );
      expect(rejoined.reconnected, isTrue);
      expect(
        mgr.snapshotForPlayer(roomId, 'host-1')!.players['guest-1']!.ready,
        isFalse,
      );

      expect(
        () => mgr.startGame(roomId: roomId, hostPlayerId: 'host-1'),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'players_not_ready',
          ),
        ),
      );

      mgr.setPlayerReady(roomId: roomId, playerId: 'guest-1', ready: true);
      mgr.startGame(roomId: roomId, hostPlayerId: 'host-1');
      expect(statusOf(mgr, roomId), LanRoomStatus.playing);
    });

    test('non-host start attempt is rejected even when everyone is ready', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      readyAll(mgr, roomId, ['host-1', 'guest-1']);

      expect(
        () => mgr.startGame(roomId: roomId, hostPlayerId: 'guest-1'),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'not_authorized'),
        ),
      );
      expect(statusOf(mgr, roomId), LanRoomStatus.waiting);
    });

    test('duplicate Start is rejected without re-initializing the game', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom();
      joinGuest(mgr, roomId, code, 'guest-1');
      readyAll(mgr, roomId, ['host-1', 'guest-1']);
      mgr.startGame(roomId: roomId, hostPlayerId: 'host-1');

      mgr.applyMove(
        roomId: roomId,
        playerId: 'host-1',
        move: {'cellIndex': 0},
      );

      expect(
        () => mgr.startGame(roomId: roomId, hostPlayerId: 'host-1'),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'invalid_phase',
          ),
        ),
      );

      // The live game was not reset: the guest can still answer cell 3.
      mgr.applyMove(
        roomId: roomId,
        playerId: 'guest-1',
        move: {'cellIndex': 3},
      );
      final snap = mgr.snapshotForPlayer(roomId, 'host-1')!;
      expect(snap.gameState['board'][0], 'X');
      expect(snap.gameState['board'][3], 'O');
    });

    test('auto-start rooms still start when the last player readies', () {
      final (mgr: mgr, roomId: roomId, roomCode: code) = makeRoom(autoStart: true);
      joinGuest(mgr, roomId, code, 'guest-1');

      expect(
        mgr.setPlayerReady(roomId: roomId, playerId: 'host-1', ready: true),
        isFalse,
      );
      expect(statusOf(mgr, roomId), LanRoomStatus.waiting);

      expect(
        mgr.setPlayerReady(roomId: roomId, playerId: 'guest-1', ready: true),
        isTrue,
      );
      expect(statusOf(mgr, roomId), LanRoomStatus.playing);
    });

    test('WebSocket guest only reaches playing after server-confirmed start', () async {
      final server = LanHostServer();
      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      addTearDown(server.stop);

      final room = server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        roomCode: 'RTSWS1',
      );

      final guest = LanClient(autoReconnect: false);
      addTearDown(guest.dispose);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: room.roomCode,
        username: 'Bob',
        playerId: 'guest-ws',
        clientToken: 'tok-guest-ws',
      );

      // Host start while guest is Not Ready: rejected, guest stays waiting.
      expect(
        () => server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1'),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'players_not_ready',
          ),
        ),
      );
      expect(
        guest.currentState.snapshot?.status,
        LanRoomStatus.waiting,
      );

      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r?.players['guest-ws']?.ready == true,
      );
      server.setHostReady(roomId: room.roomId, hostPlayerId: 'host-1', ready: true);

      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      final playing = await guest.roomStream.firstWhere(
        (r) => r?.status == LanRoomStatus.playing,
      );
      expect(playing?.status, LanRoomStatus.playing);
    });
  });
}
