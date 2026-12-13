import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_player_identity.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 12 secure LAN host identity', () {
    test(
      'persists host identity across app restarts and new rooms reuse it',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final ctrl1 = LanSessionController(prefs: prefs);
        addTearDown(ctrl1.dispose);
        final room1 = await ctrl1.createAndHostRoom(
          gameType: GameType.ticTacToe,
          hostUsername: 'Alice',
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
        final hostId = ctrl1.state.myPlayerId!;
        expect(hostId, isNotEmpty);
        expect(room1.hostPlayerId, hostId);
        expect(room1.players[hostId]?.isHost, isTrue);
        await ctrl1.leaveOrClose();

        // Simulate an app restart: a fresh controller reads the persisted host
        // identity instead of minting a new unauthenticated host seat.
        final persisted = await LanHostIdentityStore(
          prefs,
        ).getOrCreateIdentity();
        expect(persisted.playerId, hostId);

        final ctrl2 = LanSessionController(prefs: prefs);
        addTearDown(ctrl2.dispose);
        final room2 = await ctrl2.createAndHostRoom(
          gameType: GameType.ticTacToe,
          hostUsername: 'Alice',
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
        expect(ctrl2.state.myPlayerId, hostId);
        expect(room2.hostPlayerId, hostId);
        expect(room2.players[hostId]?.isHost, isTrue);
        expect(room2.roomId, isNot(room1.roomId));

        // Secrets must never be serialized into client-visible snapshots.
        final encoded = jsonEncode(room2.toJson());
        expect(encoded.contains(persisted.clientSecret), isFalse);
        await ctrl2.leaveOrClose();
      },
    );

    test(
      'blocks host-seat takeover and permits reconnection only with the secret',
      () async {
        var now = DateTime.utc(2026, 1, 1, 12);
        final manager = LanRoomManager(clock: () => now);
        final server = LanHostServer(roomManager: manager);
        final port = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
        addTearDown(server.stop);

        const hostId = 'host-1';
        const hostName = 'Alice';
        const hostSecret = 'super-secret-host-token';
        final room = server.createHostedRoom(
          gameType: GameType.ticTacToe,
          hostPlayerId: hostId,
          hostUsername: hostName,
          hostClientToken: hostSecret,
          autoStartWhenAllReady: false,
          roomCode: 'HOST12',
        );

        final attacker = LanClient(autoReconnect: false);
        addTearDown(attacker.dispose);

        // Matching playerId + username is no longer sufficient.
        await expectLater(
          attacker.connectAndJoin(
            host: '127.0.0.1',
            port: port,
            roomCode: room.roomCode,
            username: hostName,
            playerId: hostId,
          ),
          throwsA(
            isA<LanClientException>().having(
              (e) => e.code,
              'code',
              'not_authorized',
            ),
          ),
        );

        // A mismatched secret is rejected and never echoed back.
        await expectLater(
          attacker.connectAndJoin(
            host: '127.0.0.1',
            port: port,
            roomCode: room.roomCode,
            username: hostName,
            playerId: hostId,
            clientToken: 'wrong-secret',
          ),
          throwsA(
            isA<LanClientException>()
                .having((e) => e.code, 'code', 'not_authorized')
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('wrong-secret')),
                ),
          ),
        );

        final hostView = manager.snapshotForPlayer(room.roomId, hostId)!;
        expect(hostView.players[hostId]?.isHost, isTrue);
        expect(hostView.players[hostId]?.connected, isTrue);

        // Simulate the host socket dropping, then reconnect within the existing
        // 90-second grace window using the persisted host secret.
        manager.markDisconnected(roomId: room.roomId, playerId: hostId);
        now = now.add(const Duration(seconds: 60));

        final hostClient = LanClient(autoReconnect: false);
        addTearDown(hostClient.dispose);
        final recovered = await hostClient.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: room.roomCode,
          username: hostName,
          playerId: hostId,
          clientToken: hostSecret,
        );
        expect(recovered.players[hostId]?.connected, isTrue);
        expect(recovered.players[hostId]?.isHost, isTrue);
        expect(recovered.hostPlayerId, hostId);

        // Host grace expiry still closes the room; the old room code cannot be
        // reclaimed even with the correct secret.
        await hostClient.disconnect(clearTarget: true);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        now = now.add(const Duration(seconds: 91));
        server.runCleanupCycle();
        expect(manager.hasRoom(room.roomId), isFalse);

        await expectLater(
          attacker.connectAndJoin(
            host: '127.0.0.1',
            port: port,
            roomCode: room.roomCode,
            username: hostName,
            playerId: hostId,
            clientToken: hostSecret,
          ),
          throwsA(isA<LanClientException>()),
        );
      },
    );

    test('requires credentials for existing guest seats too', () {
      final manager = LanRoomManager();
      final room = manager.createRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        hostClientToken: 'host-secret',
      );
      manager.joinRoom(
        roomCode: room.roomCode,
        playerId: 'guest-1',
        username: 'Bob',
        clientToken: 'guest-secret',
      );

      expect(
        () => manager.joinRoom(
          roomCode: room.roomCode,
          playerId: 'guest-1',
          username: 'Bob',
        ),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'not_authorized',
          ),
        ),
      );
      expect(
        () => manager.joinRoom(
          roomCode: room.roomCode,
          playerId: 'guest-1',
          username: 'Bob',
          clientToken: 'wrong-secret',
        ),
        throwsA(
          isA<LanRoomException>().having(
            (e) => e.code,
            'code',
            'not_authorized',
          ),
        ),
      );

      final recovered = manager.joinRoom(
        roomCode: room.roomCode,
        playerId: 'guest-1',
        username: 'Bob',
        clientToken: 'guest-secret',
      );
      expect(recovered.reconnected, isTrue);
      expect(recovered.player.playerId, 'guest-1');
    });

    test(
      'keeps host-only operations and snapshots protected across all six games',
      () async {
        final server = LanHostServer();
        final port = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
        addTearDown(server.stop);

        for (final game in GameType.values) {
          final hostId = 'host-${game.id}';
          final hostSecret = 'host-secret-${game.id}';
          final guestId = 'guest-${game.id}';
          final guestSecret = 'guest-secret-${game.id}';
          final room = server.createHostedRoom(
            gameType: game,
            hostPlayerId: hostId,
            hostUsername: 'Alice',
            hostClientToken: hostSecret,
            autoStartWhenAllReady: false,
            config: game == GameType.battleship
                ? const {'boardSize': 8}
                : const {},
          );

          final attacker = LanClient(autoReconnect: false);
          addTearDown(attacker.dispose);
          await expectLater(
            attacker.connectAndJoin(
              host: '127.0.0.1',
              port: port,
              roomCode: room.roomCode,
              username: 'Alice',
              playerId: hostId,
            ),
            throwsA(
              isA<LanClientException>().having(
                (e) => e.code,
                'code',
                'not_authorized',
              ),
            ),
            reason: '${game.id}: missing host secret must be rejected',
          );

          final guest = LanClient(autoReconnect: false);
          addTearDown(guest.dispose);
          final guestSnap = await guest.connectAndJoin(
            host: '127.0.0.1',
            port: port,
            roomCode: room.roomCode,
            username: 'Bob',
            playerId: guestId,
            clientToken: guestSecret,
          );
          expect(guestSnap.players[hostId]?.isHost, isTrue, reason: game.id);
          expect(guestSnap.players[guestId]?.isHost, isFalse, reason: game.id);

          // Remote guests cannot invoke host-only lifecycle operations.
          expect(
            () => server.startHostedGame(
              roomId: room.roomId,
              hostPlayerId: guestId,
            ),
            throwsA(
              isA<LanRoomException>().having(
                (e) => e.code,
                'code',
                'not_authorized',
              ),
            ),
            reason: game.id,
          );
          expect(
            () =>
                server.startRematch(roomId: room.roomId, hostPlayerId: guestId),
            throwsA(
              isA<LanRoomException>().having(
                (e) => e.code,
                'code',
                'not_authorized',
              ),
            ),
            reason: game.id,
          );

          server.roomManager.setPlayerReady(
            roomId: room.roomId,
            playerId: hostId,
            ready: true,
          );
          server.roomManager.setPlayerReady(
            roomId: room.roomId,
            playerId: guestId,
            ready: true,
          );
          // The legitimate in-process host still controls the room.
          server.startHostedGame(roomId: room.roomId, hostPlayerId: hostId);

          if (game == GameType.battleship) {
            final hostFleet = BattleshipEngine.generateRandomFleet(8);
            server.submitHostMove(
              roomId: room.roomId,
              hostPlayerId: hostId,
              move: {'ships': hostFleet.map((s) => s.toJson()).toList()},
            );
            final guestView = server.roomManager.snapshotForPlayer(
              room.roomId,
              guestId,
            )!;
            expect(guestView.myFleet, isNull);
            expect(guestView.gameState.containsKey('fleets'), isFalse);
            expect(
              server.roomManager.snapshotForPlayer(
                room.roomId,
                'unjoined-attacker',
              ),
              isNull,
            );
          }

          await guest.disconnect(clearTarget: true);
          await server.closeHostedRoom(room.roomId);
        }
      },
    );
  });
}
