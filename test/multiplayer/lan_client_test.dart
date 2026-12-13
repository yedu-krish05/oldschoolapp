import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';

void main() {
  group('LanQrPayload validation', () {
    test('encodes and parses valid QR payload and rejects invalid payloads', () {
      const payload = LanQrPayload(
        host: '192.168.43.1',
        port: 4567,
        roomCode: 'AB12CD',
        gameType: GameType.battleship,
      );
      final encoded = payload.encode();
      final decoded = LanQrPayload.parse(encoded);
      expect(decoded, payload);

      // Invalid cases
      expect(LanQrPayload.tryParse(''), isNull);
      expect(LanQrPayload.tryParse('not json'), isNull);
      expect(LanQrPayload.tryParse('{"app":"other","host":"1.2.3.4","port":4567,"code":"ABCD","game":"sos"}'), isNull);
      expect(LanQrPayload.tryParse('{"app":"the_notebook_club","host":"bad host","port":4567,"code":"ABCD","game":"sos"}'), isNull);
      expect(LanQrPayload.tryParse('{"app":"the_notebook_club","host":"192.168.1.5","port":99999,"code":"ABCD","game":"sos"}'), isNull);
      expect(LanQrPayload.tryParse('{"app":"the_notebook_club","host":"192.168.1.5","port":4567,"code":"12","game":"sos"}'), isNull);
      expect(LanQrPayload.tryParse('{"app":"the_notebook_club","host":"192.168.1.5","port":4567,"code":"ABCD","game":"chess"}'), isNull);
    });
  });

  group('LanClient WebSocket integration', () {
    test('connects, joins room, rejects invalid room codes & spoofed moves, and plays match',
        () async {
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
        roomCode: 'CLNT01',
      );

      final client = LanClient(autoReconnect: false);
      addTearDown(client.dispose);

      // Invalid room code format rejected before connecting
      await expectLater(
        client.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: 'X',
          username: 'Bob',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'invalid_room_code'),
        ),
      );

      // Unknown room code rejected by host server
      await expectLater(
        client.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: 'NOPE99',
          username: 'Bob',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'room_not_found'),
        ),
      );

      // Successful connection and room join
      final snap = await client.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: 'clnt01',
        username: 'Bob',
      );
      expect(snap.roomCode, 'CLNT01');
      expect(snap.players.length, 2);
      expect(client.currentState.status, LanConnectionStatus.connected);

      // Host-only startGame rejects non-host
      expect(
        () => server.startHostedGame(
          roomId: room.roomId,
          hostPlayerId: client.currentState.myPlayerId!,
        ),
        throwsA(
          isA<LanRoomException>().having((e) => e.code, 'code', 'not_authorized'),
        ),
      );

      // Client readies up & host starts game
      final readyFut = client.roomStream.firstWhere(
        (r) => r?.players[client.currentState.myPlayerId]?.ready == true,
      );
      await client.setReady(true);
      await readyFut;

      final startFut = client.roomStream.firstWhere(
        (r) => r?.status == LanRoomStatus.playing,
      );
      server.setHostReady(
        roomId: room.roomId,
        hostPlayerId: 'host-1',
        ready: true,
      );
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await startFut;

      // Client cannot submit forbidden result-override keys
      await expectLater(
        client.submitMove({'cellIndex': 0, 'winnerId': 'bob'}),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'forbidden_move_field'),
        ),
      );

      // Play valid Tic-Tac-Toe moves to host win
      Future<void> hostMove(int idx) async {
        final upd = client.roomStream.firstWhere(
          (r) => r?.gameState['board']?[idx] != null,
        );
        server.submitHostMove(
          roomId: room.roomId,
          hostPlayerId: 'host-1',
          move: {'cellIndex': idx},
        );
        await upd;
      }

      Future<void> clientMove(int idx) async {
        final upd = client.roomStream.firstWhere(
          (r) => r?.gameState['board']?[idx] != null,
        );
        await client.submitMove({'cellIndex': idx});
        await upd;
      }

      await hostMove(0);
      await clientMove(3);
      await hostMove(1);
      await clientMove(4);
      await hostMove(2);

      final finalSnap = client.currentState.snapshot!;
      expect(finalSnap.status, LanRoomStatus.finished);
      expect(finalSnap.winnerId, 'host-1');
    });

    test('handles connection loss, automatic reconnection, and connection timeout',
        () async {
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
        roomCode: 'RECON1',
      );

      final client = LanClient(
        autoReconnect: true,
        maxReconnectAttempts: 2,
        reconnectBaseDelay: const Duration(milliseconds: 120),
      );
      addTearDown(client.dispose);

      await client.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: room.roomCode,
        username: 'Bob',
        playerId: 'bob-fixed-id',
        clientToken: 'bob-secret',
      );
      await client.setReady(true);
      await client.roomStream.firstWhere(
        (r) => r?.players['bob-fixed-id']?.ready == true,
      );
      server.setHostReady(
        roomId: room.roomId,
        hostPlayerId: 'host-1',
        ready: true,
      );
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await client.roomStream.firstWhere((r) => r?.status == LanRoomStatus.playing);

      // Simulate unexpected socket drop by restarting server on same port
      await server.stop();

      // Wait briefly for client to observe disconnect and enter reconnecting/error
      await client.stateStream.firstWhere(
        (s) =>
            s.status == LanConnectionStatus.reconnecting ||
            s.status == LanConnectionStatus.error,
      );

      // Start fresh server on same port with same room/players -> manual reconnect succeeds
      final server2 = LanHostServer();
      await server2.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: port,
      );
      addTearDown(server2.stop);
      final room2 = server2.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        roomCode: 'RECON1',
      );
      server2.roomManager.joinRoom(
        roomCode: 'RECON1',
        playerId: 'bob-fixed-id',
        username: 'Bob',
        clientToken: 'bob-secret',
      );
      server2.roomManager.markDisconnected(
        roomId: room2.roomId,
        playerId: 'bob-fixed-id',
      );

      final reconnected = await client.reconnect();
      expect(reconnected.players['bob-fixed-id']?.connected, isTrue);
      expect(client.currentState.status, LanConnectionStatus.connected);

      // Connection to unreachable closed port fails cleanly
      final deadPort = port + 1;
      final timeoutClient = LanClient(
        autoReconnect: false,
        connectTimeout: const Duration(milliseconds: 500),
      );
      addTearDown(timeoutClient.dispose);
      await expectLater(
        timeoutClient.connectAndJoin(
          host: '127.0.0.1',
          port: deadPort,
          roomCode: 'ABCD',
          username: 'Bob',
        ),
        throwsA(isA<LanClientException>()),
      );
    });

    test('preserves Battleship and Hangman secret isolation on LanClient',
        () async {
      final server = LanHostServer();
      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      addTearDown(server.stop);

      // Battleship
      final bsRoom = server.createHostedRoom(
        gameType: GameType.battleship,
        hostPlayerId: 'host-bs',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        config: const {'boardSize': 8},
      );
      final bsGuest = LanClient(autoReconnect: false);
      addTearDown(bsGuest.dispose);
      await bsGuest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: bsRoom.roomCode,
        username: 'Bob',
        playerId: 'guest-bs',
      );
      await bsGuest.setReady(true);
      await bsGuest.roomStream.firstWhere(
        (r) => r?.players['guest-bs']?.ready == true,
      );
      server.setHostReady(
        roomId: bsRoom.roomId,
        hostPlayerId: 'host-bs',
        ready: true,
      );
      server.startHostedGame(roomId: bsRoom.roomId, hostPlayerId: 'host-bs');
      await bsGuest.roomStream.firstWhere((r) => r?.status == LanRoomStatus.setup);

      final hostFleet = BattleshipEngine.generateRandomFleet(8);
      final guestFleet = BattleshipEngine.generateRandomFleet(8);
      server.submitHostMove(
        roomId: bsRoom.roomId,
        hostPlayerId: 'host-bs',
        move: {'ships': hostFleet.map((s) => s.toJson()).toList()},
      );
      final afterHostFleet = await bsGuest.roomStream.firstWhere(
        (r) =>
            (r?.gameState['readyPlayers'] as List?)?.contains('host-bs') == true,
      );
      expect(afterHostFleet?.myFleet, isNull);
      expect(afterHostFleet?.gameState.containsKey('fleets'), isFalse);

      await bsGuest.submitMove({
        'ships': guestFleet.map((s) => s.toJson()).toList(),
      });
      final battleSnap = await bsGuest.roomStream.firstWhere(
        (r) => r?.status == LanRoomStatus.playing,
      );
      expect(battleSnap?.myFleet, guestFleet);
      expect(battleSnap?.gameState.containsKey('fleets'), isFalse);

      // Hangman
      final hmRoom = server.createHostedRoom(
        gameType: GameType.hangman,
        hostPlayerId: 'host-hm',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
      );
      final hmGuest = LanClient(autoReconnect: false);
      addTearDown(hmGuest.dispose);
      await hmGuest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: hmRoom.roomCode,
        username: 'Bob',
        playerId: 'guest-hm',
      );
      await hmGuest.setReady(true);
      await hmGuest.roomStream.firstWhere(
        (r) => r?.players['guest-hm']?.ready == true,
      );
      server.setHostReady(
        roomId: hmRoom.roomId,
        hostPlayerId: 'host-hm',
        ready: true,
      );
      server.startHostedGame(roomId: hmRoom.roomId, hostPlayerId: 'host-hm');
      await hmGuest.roomStream.firstWhere((r) => r?.status == LanRoomStatus.setup);

      server.submitHostMove(
        roomId: hmRoom.roomId,
        hostPlayerId: 'host-hm',
        move: {'word': 'INK'},
      );
      final hmPlaying = await hmGuest.roomStream.firstWhere(
        (r) => r?.status == LanRoomStatus.playing,
      );
      expect(hmPlaying?.gameState['wordLength'], 3);
      expect(hmPlaying?.gameState['revealedAnswer'], isNull);
    });
  });
}
