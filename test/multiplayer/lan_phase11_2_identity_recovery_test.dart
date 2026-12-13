import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_player_identity.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_join_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_room_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('Phase 11.2 Persistent LAN Identity & Guest Seat Recovery', () {
    test('persists playerId and secret across store and controller recreation',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs1 = await SharedPreferences.getInstance();

      final store1 = LanPlayerIdentityStore(prefs1);
      final id1 = await store1.getOrCreateIdentity();
      expect(id1.playerId, isNotEmpty);
      expect(id1.clientSecret, isNotEmpty);

      final ctrl1 = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        prefs: prefs1,
      );
      expect(await ctrl1.getOrCreatePlayerId(), id1.playerId);
      ctrl1.dispose();

      // Simulate app restart with fresh SharedPreferences handle & controller
      final prefs2 = await SharedPreferences.getInstance();
      final store2 = LanPlayerIdentityStore(prefs2);
      final id2 = await store2.getOrCreateIdentity();
      expect(id2.playerId, id1.playerId);
      expect(id2.clientSecret, id1.clientSecret);

      final ctrl2 = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        prefs: prefs2,
      );
      expect(await ctrl2.getOrCreatePlayerId(), id1.playerId);
      ctrl2.dispose();
    });

    test('reopening app reclaims disconnected seat within 90s and rejects after expiry',
        () async {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final server = LanHostServer(
        roomManager: LanRoomManager(clock: () => now),
      );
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
        roomCode: 'REC112',
      );

      SharedPreferences.setMockInitialValues({});
      final guestPrefs = await SharedPreferences.getInstance();

      // App launch #1: Guest joins using persisted identity.
      final rawClient1 = LanClient(autoReconnect: false);
      final guestCtrl1 = LanSessionController(
        clientFactory: () => rawClient1,
        prefs: guestPrefs,
      );
      final joinedSnap = await guestCtrl1.joinRoom(
        host: '127.0.0.1',
        port: port,
        roomCode: 'REC112',
        username: 'Bob',
      );
      final persistedId = guestCtrl1.state.myPlayerId!;
      expect(joinedSnap.players[persistedId]?.seatIndex, 1);

      await guestCtrl1.setReady(true);
      await rawClient1.roomStream.firstWhere(
        (r) => r?.players[persistedId]?.ready == true,
      );
      server.setHostReady(roomId: room.roomId, hostPlayerId: 'host-1', ready: true);
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      server.submitHostMove(
        roomId: room.roomId,
        hostPlayerId: 'host-1',
        move: {'cellIndex': 0},
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));

      // Simulate unexpected app close (socket closes without sending player_left).
      await rawClient1.disconnect(clearTarget: false);
      guestCtrl1.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(
        server.roomManager
            .snapshotForPlayer(room.roomId, 'host-1')
            ?.players[persistedId]
            ?.connected,
        isFalse,
      );

      // Advance 60s (< 90s grace): App launch #2 reclaims Seat 1 cleanly.
      now = now.add(const Duration(seconds: 60));
      final rawClient2 = LanClient(autoReconnect: false);
      final guestCtrl2 = LanSessionController(
        clientFactory: () => rawClient2,
        prefs: guestPrefs,
      );
      addTearDown(guestCtrl2.dispose);

      final recovered = await guestCtrl2.joinRoom(
        host: '127.0.0.1',
        port: port,
        roomCode: 'REC112',
        username: 'Bob',
      );
      expect(guestCtrl2.state.myPlayerId, persistedId);
      expect(recovered.players[persistedId]?.seatIndex, 1);
      expect(recovered.players[persistedId]?.connected, isTrue);
      expect(recovered.gameState['board']?[0], 'X');

      // Disconnect again and let the 90s grace window expire.
      await rawClient2.disconnect(clearTarget: false);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      now = now.add(const Duration(seconds: 91));
      server.runCleanupCycle();

      // App launch #3 after expiry is rejected with clear seat_expired message.
      final guestCtrl3 = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        prefs: guestPrefs,
      );
      addTearDown(guestCtrl3.dispose);

      await expectLater(
        guestCtrl3.joinRoom(
          host: '127.0.0.1',
          port: port,
          roomCode: 'REC112',
          username: 'Bob',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'seat_expired')
              .having(
                (e) => e.message,
                'message',
                contains('grace period has expired'),
              ),
        ),
      );
    });

    test('prevents another player from taking over a connected or token-bound seat',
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
        roomCode: 'GUARD1',
      );

      SharedPreferences.setMockInitialValues({});
      final bobPrefs = await SharedPreferences.getInstance();
      final bobCtrl = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        prefs: bobPrefs,
      );
      addTearDown(bobCtrl.dispose);

      await bobCtrl.joinRoom(
        host: '127.0.0.1',
        port: port,
        roomCode: 'GUARD1',
        username: 'Bob',
      );
      final bobId = bobCtrl.state.myPlayerId!;

      server.roomManager.setPlayerReady(
        roomId: room.roomId,
        playerId: bobId,
        ready: true,
      );
      server.setHostReady(roomId: room.roomId, hostPlayerId: 'host-1', ready: true);
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await Future<void>.delayed(const Duration(milliseconds: 40));

      // Attacker with a different playerId is rejected while match is active.
      final intruder = LanClient(autoReconnect: false);
      addTearDown(intruder.dispose);
      await expectLater(
        intruder.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: 'GUARD1',
          username: 'Bob',
          playerId: 'attacker-id',
          clientToken: 'attacker-secret',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'match_already_started'),
        ),
      );

      // Attacker spoofing Bob's playerId with a wrong or missing token is rejected
      // while Bob is connected AND even while Bob is temporarily disconnected.
      await expectLater(
        intruder.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: 'GUARD1',
          username: 'Bob',
          playerId: bobId,
          clientToken: 'wrong-secret',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'not_authorized'),
        ),
      );

      // Bob disconnects temporarily -> intruder STILL cannot hijack Bob's seat!
      await bobCtrl.leaveOrClose().timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
      // Create a fresh room to test disconnect without explicit leavePlayer forfeit
      final room2 = server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-2',
        hostUsername: 'Alice2',
        autoStartWhenAllReady: false,
        roomCode: 'GUARD2',
      );
      final bobSocket = LanClient(autoReconnect: false);
      addTearDown(bobSocket.dispose);
      await bobSocket.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: 'GUARD2',
        username: 'Bob',
        playerId: 'bob-2',
        clientToken: 'bob-secret-2',
      );
      await bobSocket.setReady(true);
      await bobSocket.roomStream.firstWhere(
        (r) => r?.players['bob-2']?.ready == true,
      );
      server.setHostReady(roomId: room2.roomId, hostPlayerId: 'host-2', ready: true);
      server.startHostedGame(roomId: room2.roomId, hostPlayerId: 'host-2');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await bobSocket.disconnect(clearTarget: false);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      await expectLater(
        intruder.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: 'GUARD2',
          username: 'Bob',
          playerId: 'bob-2',
          clientToken: 'wrong-secret',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'not_authorized'),
        ),
      );

      // Existing LanClient.reconnect() with matching identity & token succeeds.
      final reconnected = await bobSocket.reconnect();
      expect(reconnected.players['bob-2']?.connected, isTrue);
    });

    test('recovers seat cleanly across all 6 games without exposing Hangman or Battleship secrets',
        () async {
      final server = LanHostServer();
      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      addTearDown(server.stop);

      SharedPreferences.setMockInitialValues({});
      final guestPrefs = await SharedPreferences.getInstance();

      for (final game in GameType.values) {
        final room = server.createHostedRoom(
          gameType: game,
          hostPlayerId: 'host-${game.id}',
          hostUsername: 'Alice',
          autoStartWhenAllReady: false,
          config: game == GameType.battleship
              ? const {'boardSize': 8}
              : const {},
        );

        final client1 = LanClient(autoReconnect: false);
        final ctrl1 = LanSessionController(
          clientFactory: () => client1,
          prefs: guestPrefs,
        );
        await ctrl1.joinRoom(
          host: '127.0.0.1',
          port: port,
          roomCode: room.roomCode,
          username: 'Bob',
        );
        final guestId = ctrl1.state.myPlayerId!;

        server.roomManager.setPlayerReady(
          roomId: room.roomId,
          playerId: guestId,
          ready: true,
        );
        server.setHostReady(
          roomId: room.roomId,
          hostPlayerId: 'host-${game.id}',
          ready: true,
        );
        server.startHostedGame(
          roomId: room.roomId,
          hostPlayerId: 'host-${game.id}',
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        List<PlacedShip>? expectedGuestFleet;
        if (game == GameType.hangman) {
          server.submitHostMove(
            roomId: room.roomId,
            hostPlayerId: 'host-${game.id}',
            move: {'word': 'NOTEBOOK', 'hint': 'Paper'},
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
        } else if (game == GameType.battleship) {
          final hostFleet = BattleshipEngine.generateRandomFleet(8);
          expectedGuestFleet = BattleshipEngine.generateRandomFleet(8);
          server.submitHostMove(
            roomId: room.roomId,
            hostPlayerId: 'host-${game.id}',
            move: {'ships': hostFleet.map((s) => s.toJson()).toList()},
          );
          await ctrl1.submitMove({
            'ships': expectedGuestFleet.map((s) => s.toJson()).toList(),
          });
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }

        // Simulate abrupt disconnect + app restart
        await client1.disconnect(clearTarget: false);
        ctrl1.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        final client2 = LanClient(autoReconnect: false);
        final ctrl2 = LanSessionController(
          clientFactory: () => client2,
          prefs: guestPrefs,
        );
        final recovered = await ctrl2.joinRoom(
          host: '127.0.0.1',
          port: port,
          roomCode: room.roomCode,
          username: 'Bob',
        );

        expect(recovered.gameType, game);
        expect(recovered.players[guestId]?.connected, isTrue);
        expect(recovered.players[guestId]?.seatIndex, 1);

        if (game == GameType.hangman) {
          expect(recovered.gameState['revealedAnswer'], isNull);
          expect(recovered.gameState['wordLength'], 8);
        } else if (game == GameType.battleship) {
          expect(recovered.myFleet, expectedGuestFleet);
          expect(recovered.gameState.containsKey('fleets'), isFalse);
        }

        await client2.disconnect(clearTarget: true);
        ctrl2.dispose();
        await server.closeHostedRoom(room.roomId);
      }
    });

    testWidgets('LanJoinRoomScreen displays clear seat-expired message after 90s expiry',
        (tester) async {
      var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final server = LanHostServer(
        roomManager: LanRoomManager(clock: () => now),
      );
      final port = await tester.runAsync(() {
        return server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
      });

      final room = server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-ui',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        roomCode: 'UIEXP1',
      );

      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();

      // Join, start, disconnect abruptly, and expire 90s grace
      final rawClient = LanClient(autoReconnect: false);
      final ctrl1 = LanSessionController(
        clientFactory: () => rawClient,
        prefs: prefs,
      );
      await tester.runAsync(() async {
        await ctrl1.joinRoom(
          host: '127.0.0.1',
          port: port!,
          roomCode: 'UIEXP1',
          username: 'Sam',
        );
        server.setHostReady(
          roomId: room.roomId,
          hostPlayerId: 'host-ui',
          ready: true,
        );
        await ctrl1.setReady(true);
        await rawClient.roomStream.firstWhere(
          (r) => r != null && r.players.values.every((p) => p.ready),
        );
        server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-ui');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await rawClient.disconnect(clearTarget: false);
        ctrl1.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        now = now.add(const Duration(seconds: 95));
        server.runCleanupCycle();
      });

      // Reopen UI with fresh controller sharing the same SharedPreferences
      final ctrl2 = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        prefs: prefs,
      );
      final router = GoRouter(
        initialLocation: '/lan/join',
        routes: [
          GoRoute(
            path: '/lan/join',
            builder: (_, __) => const LanJoinRoomScreen(),
          ),
          GoRoute(
            path: '/lan/room',
            builder: (_, __) => const LanRoomScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lanSessionProvider.overrideWith((_) => ctrl2),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'Sam');
      await tester.enterText(find.byType(TextField).at(1), '127.0.0.1');
      await tester.enterText(find.byType(TextField).at(2), '$port');
      await tester.enterText(find.byType(TextField).at(3), 'UIEXP1');

      await tester.ensureVisible(find.text('Join Room'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Join Room'));
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pumpAndSettle();

      expect(
        find.textContaining('90-second reconnect grace period has expired'),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        await ctrl2.leaveOrClose();
        await server.stop();
      });
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
