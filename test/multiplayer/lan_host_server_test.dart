import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';

class _TestWsClient {
  _TestWsClient._(this.socket) {
    _sub = socket.listen((raw) {
      final msg = LanMessage.parse(raw as String);
      _messages.add(msg);
      if (_waiters.isNotEmpty) {
        final next = _waiters.removeAt(0);
        if (!next.isCompleted) next.complete();
      }
    });
  }

  final WebSocket socket;
  late final StreamSubscription<dynamic> _sub;
  final List<LanMessage> _messages = [];
  final List<Completer<void>> _waiters = [];

  static Future<_TestWsClient> connect(int port) async {
    final ws = await WebSocket.connect('ws://127.0.0.1:$port/ws');
    return _TestWsClient._(ws);
  }

  void send(String type, [Map<String, dynamic> payload = const {}, String? reqId]) {
    socket.add(
      LanMessage.now(type: type, payload: payload, requestId: reqId).encode(),
    );
  }

  Future<LanMessage> nextWhere(bool Function(LanMessage m) predicate) async {
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (true) {
      for (var i = 0; i < _messages.length; i++) {
        if (predicate(_messages[i])) {
          return _messages.removeAt(i);
        }
      }
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('Timed out waiting for WebSocket message.');
      }
      final c = Completer<void>();
      _waiters.add(c);
      await c.future.timeout(const Duration(seconds: 3));
    }
  }

  Future<void> close() async {
    await _sub.cancel();
    await socket.close();
  }
}

void main() {
  group('LanHostServer HTTP & WebSocket integration', () {
    test('starts, serves /health, handles port conflict + fallback, and stops gracefully',
        () async {
      final server1 = LanHostServer();
      final port = await server1.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      expect(server1.isRunning, isTrue);
      expect(port, greaterThan(0));

      // Verify /health endpoint
      final client = HttpClient();
      try {
        final req = await client.get('127.0.0.1', port, '/health');
        final res = await req.close();
        expect(res.statusCode, HttpStatus.ok);
        final body = jsonDecode(await utf8.decoder.bind(res).join())
            as Map<String, dynamic>;
        expect(body['status'], 'ok');
        expect(body['port'], port);
        expect(body['activeRooms'], 0);
      } finally {
        client.close(force: true);
      }

      // Port conflict fails when allowPortFallback is false
      final server2 = LanHostServer();
      await expectLater(
        server2.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: port,
          allowPortFallback: false,
        ),
        throwsA(
          isA<LanServerException>()
              .having((e) => e.code, 'code', 'startup_failed'),
        ),
      );

      // Port conflict falls back when allowPortFallback is true
      final fallbackPort = await server2.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: port,
        allowPortFallback: true,
      );
      expect(fallbackPort, isNot(port));
      expect(fallbackPort, greaterThan(0));

      await server2.stop();
      await server1.stop();
      expect(server1.isRunning, isFalse);
      expect(server2.isRunning, isFalse);
    });

    test('handles ping/pong, invalid messages, and full Tic-Tac-Toe WebSocket match',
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
        roomCode: 'WS1234',
      );

      final p2Client = await _TestWsClient.connect(port);
      addTearDown(p2Client.close);

      // Ping/Pong
      p2Client.send(LanMessageType.ping, const {}, 'ping-1');
      final pong = await p2Client.nextWhere((m) => m.type == LanMessageType.pong);
      expect(pong.requestId, 'ping-1');
      expect(pong.payload['serverTime'], isA<int>());

      // Malformed JSON -> error frame
      p2Client.socket.add('{not valid json');
      final parseErr =
          await p2Client.nextWhere((m) => m.type == LanMessageType.error);
      expect(parseErr.payload['code'], 'invalid_json');

      // Move before joining -> error frame
      p2Client.send(LanMessageType.gameMove, {'cellIndex': 0});
      final unjoinedErr =
          await p2Client.nextWhere((m) => m.type == LanMessageType.error);
      expect(unjoinedErr.payload['code'], 'not_in_room');

      // Join room over WebSocket
      p2Client.send(LanMessageType.joinRoom, {
        'roomCode': room.roomCode,
        'playerId': 'p2',
        'username': 'Bob',
      });
      final joinedState =
          await p2Client.nextWhere((m) => m.type == LanMessageType.roomState);
      expect(joinedState.payload['roomCode'], 'WS1234');
      expect((joinedState.payload['players'] as Map).length, 2);

      // Both players ready -> game_start emitted
      server.setHostReady(
          roomId: room.roomId, hostPlayerId: 'host-1', ready: true);
      p2Client.send(LanMessageType.playerReady, {'ready': true});
      final started =
          await p2Client.nextWhere((m) => m.type == LanMessageType.gameStart);
      expect(started.payload['status'], 'playing');

      // Client tries to move out of turn -> error frame
      p2Client.send(LanMessageType.gameMove, {'cellIndex': 0});
      final turnErr =
          await p2Client.nextWhere((m) => m.type == LanMessageType.error);
      expect(turnErr.payload['code'], 'not_your_turn');

      // Client tries to spoof win result -> error frame
      server.submitHostMove(
        roomId: room.roomId,
        hostPlayerId: 'host-1',
        move: {'cellIndex': 0},
      );
      await p2Client.nextWhere((m) => m.type == LanMessageType.gameUpdate);

      p2Client.send(LanMessageType.gameMove, {
        'cellIndex': 3,
        'winnerId': 'p2',
      });
      final spoofErr =
          await p2Client.nextWhere((m) => m.type == LanMessageType.error);
      expect(spoofErr.payload['code'], 'unauthorized_payload');

      // Finish match legitimately: p2=3, host=1, p2=4, host=2 -> host wins!
      p2Client.send(LanMessageType.gameMove, {'cellIndex': 3});
      await p2Client.nextWhere((m) => m.type == LanMessageType.gameUpdate);

      server.submitHostMove(
        roomId: room.roomId,
        hostPlayerId: 'host-1',
        move: {'cellIndex': 1},
      );
      await p2Client.nextWhere((m) => m.type == LanMessageType.gameUpdate);

      p2Client.send(LanMessageType.gameMove, {'cellIndex': 4});
      await p2Client.nextWhere((m) => m.type == LanMessageType.gameUpdate);

      server.submitHostMove(
        roomId: room.roomId,
        hostPlayerId: 'host-1',
        move: {'cellIndex': 2},
      );
      final finished =
          await p2Client.nextWhere((m) => m.type == LanMessageType.gameFinished);
      expect(finished.payload['status'], 'finished');
      expect(finished.payload['winnerId'], 'host-1');
    });

    test('protects Battleship secrets over WebSocket and notifies on client disconnect',
        () async {
      final server = LanHostServer();
      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      addTearDown(server.stop);

      final room = server.createHostedRoom(
        gameType: GameType.battleship,
        hostPlayerId: 'p1',
        hostUsername: 'Host',
        hostClientToken: 'host-secret-p1',
        config: const {'boardSize': 8},
      );

      final hostWs = await _TestWsClient.connect(port);
      final guestWs = await _TestWsClient.connect(port);
      addTearDown(hostWs.close);
      addTearDown(guestWs.close);

      hostWs.send(LanMessageType.joinRoom, {
        'roomCode': room.roomCode,
        'playerId': 'p1',
        'username': 'Host',
        'clientToken': 'host-secret-p1',
      });
      await hostWs.nextWhere((m) => m.type == LanMessageType.roomState);

      guestWs.send(LanMessageType.joinRoom, {
        'roomCode': room.roomCode,
        'playerId': 'p2',
        'username': 'Guest',
      });
      await guestWs.nextWhere((m) => m.type == LanMessageType.roomState);

      hostWs.send(LanMessageType.playerReady, {'ready': true});
      guestWs.send(LanMessageType.playerReady, {'ready': true});
      await hostWs.nextWhere((m) => m.type == LanMessageType.gameStart);
      await guestWs.nextWhere((m) => m.type == LanMessageType.gameStart);

      final p1Fleet = BattleshipEngine.generateRandomFleet(8);
      final p2Fleet = BattleshipEngine.generateRandomFleet(8);

      hostWs.send(LanMessageType.gameMove, {
        'ships': p1Fleet.map((s) => s.toJson()).toList(),
      });
      final guestAfterP1Setup =
          await guestWs.nextWhere((m) => m.type == LanMessageType.gameUpdate);
      // Guest must NEVER receive host's ship fleet
      expect(guestAfterP1Setup.payload['myFleet'], isNull);
      expect(
        (guestAfterP1Setup.payload['gameState'] as Map).containsKey('fleets'),
        isFalse,
      );

      guestWs.send(LanMessageType.gameMove, {
        'ships': p2Fleet.map((s) => s.toJson()).toList(),
      });
      final guestAfterP2Setup =
          await guestWs.nextWhere((m) => m.type == LanMessageType.gameUpdate);
      expect(guestAfterP2Setup.payload['status'], 'playing');
      expect(guestAfterP2Setup.payload['myFleet'], isNotNull);
      expect(
        (guestAfterP2Setup.payload['myFleet'] as List).length,
        p2Fleet.length,
      );

      // Disconnect guest unexpectedly -> host receives player_left (disconnected) + updated state
      await guestWs.close();
      final leftMsg =
          await hostWs.nextWhere((m) => m.type == LanMessageType.playerLeft);
      expect(leftMsg.payload['playerId'], 'p2');
      expect(leftMsg.payload['reason'], 'disconnected');

      final stateAfterDisconnect = await hostWs.nextWhere(
        (m) =>
            m.type == LanMessageType.roomState &&
            ((m.payload['players'] as Map)['p2'] as Map)['connected'] == false,
      );
      final players = stateAfterDisconnect.payload['players'] as Map;
      expect((players['p2'] as Map)['connected'], isFalse);
    });

    test('schedules single cleanup job across multiple disconnects and cancels on stop',
        () async {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final roomManager = LanRoomManager(
        clock: () => now,
        defaultIdleTimeout: const Duration(minutes: 10),
      );
      final server = LanHostServer(
        roomManager: roomManager,
        cleanupInterval: const Duration(milliseconds: 25),
        reconnectGracePeriod: const Duration(seconds: 90),
        idleRoomTimeout: const Duration(minutes: 10),
      );

      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      expect(server.isCleanupScheduled, isTrue);
      expect(server.cleanupTimerCreationCount, 1);

      final room = server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        roomCode: 'CLN001',
      );

      // Connect and disconnect multiple times -> must never spawn duplicate cleanup timers.
      final ws1 = await _TestWsClient.connect(port);
      ws1.send(LanMessageType.joinRoom, {
        'roomCode': room.roomCode,
        'playerId': 'guest-1',
        'username': 'Bob',
        'clientToken': 'guest-secret-1',
      });
      await ws1.nextWhere((m) => m.type == LanMessageType.roomState);
      await ws1.close();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final ws2 = await _TestWsClient.connect(port);
      ws2.send(LanMessageType.joinRoom, {
        'roomCode': room.roomCode,
        'playerId': 'guest-1',
        'username': 'Bob',
        'clientToken': 'guest-secret-1',
      });
      await ws2.nextWhere((m) => m.type == LanMessageType.roomState);
      ws2.send(LanMessageType.playerReady, {'ready': true});
      await ws2.nextWhere((m) => m.type == LanMessageType.roomState);
      server.setHostReady(roomId: room.roomId, hostPlayerId: 'host-1', ready: true);
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await ws2.nextWhere((m) => m.type == LanMessageType.gameStart);
      await ws2.close();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(server.isCleanupScheduled, isTrue);
      expect(server.cleanupTimerCreationCount, 1);

      // Within 90s grace, cleanup cycle preserves seat and active game.
      now = now.add(const Duration(seconds: 60));
      final beforeExpiry = server.runCleanupCycle();
      expect(beforeExpiry.hasChanges, isFalse);
      expect(roomManager.hasRoom(room.roomId), isTrue);

      // After 90s grace, cleanup cycle forfeits active game to host.
      now = now.add(const Duration(seconds: 30));
      final afterExpiry = server.runCleanupCycle();
      expect(afterExpiry.expiredSeats, hasLength(1));
      expect(afterExpiry.expiredSeats.single.forfeitedMatch, isTrue);
      expect(
        roomManager.snapshotForPlayer(room.roomId, 'host-1')?.status.id,
        'finished',
      );

      // After idle timeout on finished room, cleanup cycle removes the room.
      now = now.add(const Duration(minutes: 10));
      final afterIdle = server.runCleanupCycle();
      expect(afterIdle.closedRoomIds, contains(room.roomId));
      expect(roomManager.activeRoomCount, 0);

      // Graceful shutdown cancels cleanup timer cleanly.
      await server.stop();
      expect(server.isRunning, isFalse);
      expect(server.isCleanupScheduled, isFalse);
      expect(server.cleanupTimerCreationCount, 1);
    });

    test('runCleanupCycle protects active playing rooms and notifies clients on idle room close',
        () async {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final mgr = LanRoomManager(
        clock: () => now,
        defaultIdleTimeout: const Duration(minutes: 5),
      );
      final server = LanHostServer(
        roomManager: mgr,
        cleanupInterval: const Duration(seconds: 15),
        idleRoomTimeout: const Duration(minutes: 5),
      );
      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      addTearDown(server.stop);

      final activeRoom = server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'h-active',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        roomCode: 'ACTV99',
      );
      final activeGuest = await _TestWsClient.connect(port);
      addTearDown(activeGuest.close);
      activeGuest.send(LanMessageType.joinRoom, {
        'roomCode': activeRoom.roomCode,
        'playerId': 'g-active',
        'username': 'Bob',
      });
      await activeGuest.nextWhere((m) => m.type == LanMessageType.roomState);
      activeGuest.send(LanMessageType.playerReady, {'ready': true});
      await activeGuest.nextWhere((m) => m.type == LanMessageType.roomState);
      server.setHostReady(
        roomId: activeRoom.roomId,
        hostPlayerId: 'h-active',
        ready: true,
      );
      server.startHostedGame(
        roomId: activeRoom.roomId,
        hostPlayerId: 'h-active',
      );
      await activeGuest.nextWhere((m) => m.type == LanMessageType.gameStart);

      final idleWaitingRoom = server.createHostedRoom(
        gameType: GameType.sos,
        hostPlayerId: 'h-idle',
        hostUsername: 'Cara',
        autoStartWhenAllReady: false,
        roomCode: 'IDLE99',
      );
      final idleGuest = await _TestWsClient.connect(port);
      addTearDown(idleGuest.close);
      idleGuest.send(LanMessageType.joinRoom, {
        'roomCode': idleWaitingRoom.roomCode,
        'playerId': 'g-idle',
        'username': 'Dan',
      });
      await idleGuest.nextWhere((m) => m.type == LanMessageType.roomState);

      // Advance past idleRoomTimeout (5m): active match stays alive; idle waiting room closes.
      now = now.add(const Duration(minutes: 6));
      final report = server.runCleanupCycle();
      expect(report.closedRoomIds, [idleWaitingRoom.roomId]);
      expect(mgr.hasRoom(activeRoom.roomId), isTrue);
      expect(mgr.hasRoom(idleWaitingRoom.roomId), isFalse);

      final closedNotice =
          await idleGuest.nextWhere((m) => m.type == LanMessageType.error);
      expect(closedNotice.payload['code'], 'room_closed');
    });
  });
}
