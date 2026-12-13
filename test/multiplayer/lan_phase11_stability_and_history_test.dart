import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_room_manager.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';

Future<LocalProfileRepository> _createLocalRepo() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final repo = LocalProfileRepository(PrefsProfileStore(prefs));
  await repo.ensureActiveProfile();
  return repo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 11 LAN stability, reconnect, cleanup, and rematch', () {
    test('rematch resets engine state cleanly, enforces host-only, and preserves players',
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
        roomCode: 'RMCH01',
      );
      final guest = LanClient(autoReconnect: false);
      addTearDown(guest.dispose);

      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: 'RMCH01',
        username: 'Bob',
        playerId: 'guest-1',
      );
      server.setHostReady(roomId: room.roomId, hostPlayerId: 'host-1', ready: true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await guest.roomStream.firstWhere((r) => r?.status == LanRoomStatus.playing);

      // Finish Round 1 (Host wins)
      server.submitHostMove(roomId: room.roomId, hostPlayerId: 'host-1', move: {'cellIndex': 0});
      await guest.roomStream.firstWhere((r) => r?.gameState['board']?[0] == 'X');
      await guest.submitMove({'cellIndex': 3});
      await guest.roomStream.firstWhere((r) => r?.gameState['board']?[3] == 'O');
      server.submitHostMove(roomId: room.roomId, hostPlayerId: 'host-1', move: {'cellIndex': 1});
      await guest.roomStream.firstWhere((r) => r?.gameState['board']?[1] == 'X');
      await guest.submitMove({'cellIndex': 4});
      await guest.roomStream.firstWhere((r) => r?.gameState['board']?[4] == 'O');
      server.submitHostMove(roomId: room.roomId, hostPlayerId: 'host-1', move: {'cellIndex': 2});
      final round1End = await guest.roomStream
          .firstWhere((r) => r?.status == LanRoomStatus.finished);
      final match1Id = round1End!.matchId;
      expect(round1End.matchNumber, 1);

      // Non-host cannot initiate rematch
      expect(
        () => server.startRematch(roomId: room.roomId, hostPlayerId: 'guest-1'),
        throwsA(isA<LanRoomException>().having((e) => e.code, 'code', 'not_authorized')),
      );

      // Host initiates rematch -> old board cleared, players preserved, new matchId
      server.startRematch(roomId: room.roomId, hostPlayerId: 'host-1');
      final round2Start = await guest.roomStream.firstWhere(
        (r) => r?.status == LanRoomStatus.playing && r?.matchNumber == 2,
      );
      expect(round2Start!.matchId, isNot(match1Id));
      expect(round2Start.winnerId, isNull);
      expect(round2Start.isDraw, isFalse);
      expect(round2Start.players.keys, containsAll(['host-1', 'guest-1']));
      expect(
        (round2Start.gameState['board'] as List).every((c) => c == null),
        isTrue,
      );
    });

    test('host close notifies clients immediately and mid-match reconnect preserves seat',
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
        roomCode: 'MIDREC',
      );
      final guest = LanClient(autoReconnect: false);
      addTearDown(guest.dispose);

      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: 'MIDREC',
        username: 'Bob',
        playerId: 'guest-bob',
        clientToken: 'bob-secret',
      );
      server.setHostReady(roomId: room.roomId, hostPlayerId: 'host-1', ready: true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      server.startHostedGame(roomId: room.roomId, hostPlayerId: 'host-1');
      await guest.roomStream.firstWhere((r) => r?.status == LanRoomStatus.playing);

      // Host makes move 0, then guest drops socket mid-match
      server.submitHostMove(roomId: room.roomId, hostPlayerId: 'host-1', move: {'cellIndex': 0});
      await guest.roomStream.firstWhere((r) => r?.gameState['board']?[0] == 'X');

      await guest.disconnect(clearTarget: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        server.roomManager.snapshotForPlayer(room.roomId, 'host-1')?.players['guest-bob']?.connected,
        isFalse,
      );

      // Guest reconnects using same playerId -> seat & board preserved!
      final reconnected = await guest.reconnect();
      expect(reconnected.players['guest-bob']?.connected, isTrue);
      expect(reconnected.players['guest-bob']?.seatIndex, 1);
      expect(reconnected.gameState['board']?[0], 'X');

      // Intentional host close notifies client immediately with closed status
      final closedFuture = guest.stateStream.firstWhere(
        (s) => s.status == LanConnectionStatus.closed,
      );
      await server.closeHostedRoom(room.roomId);
      final closedState = await closedFuture.timeout(const Duration(seconds: 3));
      expect(closedState.lastErrorCode, 'room_closed');
      expect(server.roomManager.activeRoomCount, 0);
    });

    test('unreachable host address produces clear user-facing error', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final unusedPort = probe.port;
      await probe.close();

      final client = LanClient(
        autoReconnect: false,
        connectTimeout: const Duration(milliseconds: 500),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.connectAndJoin(
          host: '127.0.0.1',
          port: unusedPort,
          roomCode: 'ABCD',
          username: 'Sam',
        ),
        throwsA(
          isA<LanClientException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('Could not reach host'),
              contains('Timed out connecting'),
            ),
          ),
        ),
      );
    });
  });

  group('Phase 11 LAN match history & duplicate prevention across all 6 games', () {
    test('records completed LAN match once, prevents duplicates on reconnect, and records rematch separately',
        () async {
      final repo = await _createLocalRepo();
      addTearDown(repo.dispose);

      final hostCtrl = LanSessionController(profileRepository: repo);
      addTearDown(hostCtrl.dispose);

      final room = await hostCtrl.createAndHostRoom(
        gameType: GameType.ticTacToe,
        hostUsername: 'Alice',
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      final port = hostCtrl.state.port!;

      final guest = LanClient(autoReconnect: false);
      addTearDown(guest.dispose);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: room.roomCode,
        username: 'Bob',
        playerId: 'guest-1',
        clientToken: 'guest-secret',
      );
      await hostCtrl.setReady(true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      await hostCtrl.startGame();

      // Round 1: Host wins
      await hostCtrl.submitMove({'cellIndex': 0});
      await guest.submitMove({'cellIndex': 3});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'cellIndex': 1});
      await guest.submitMove({'cellIndex': 4});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'cellIndex': 2});
      await Future<void>.delayed(const Duration(milliseconds: 80));

      var active = (await repo.getActiveProfile())!;
      var matches = await repo.getMatchesForProfile(active.uid);
      expect(matches, hasLength(1));
      expect(matches.first.gameType, 'tic_tac_toe');
      expect(matches.first.mode, 'lan_host');
      expect(matches.first.winnerUid, active.uid);
      expect(matches.first.playerNames['opponent'], 'Bob');
      expect(matches.first.completedAt, isNotNull);
      expect(active.stats.wins, 1);

      // Simulate a fresh client controller reconnecting to the same finished match
      final clientRepo = await _createLocalRepo();
      addTearDown(clientRepo.dispose);
      final clientCtrl = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        profileRepository: clientRepo,
      );
      addTearDown(clientCtrl.dispose);

      await clientCtrl.joinRoom(
        host: '127.0.0.1',
        port: port,
        roomCode: room.roomCode,
        username: 'Bob',
        playerId: 'guest-1',
        clientToken: 'guest-secret',
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      // Reconnecting again with same matchId must NOT duplicate client match
      await clientCtrl.joinRoom(
        host: '127.0.0.1',
        port: port,
        roomCode: room.roomCode,
        username: 'Bob',
        playerId: 'guest-1',
        clientToken: 'guest-secret',
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      final clientProfile = (await clientRepo.getActiveProfile())!;
      final clientMatches = await clientRepo.getMatchesForProfile(clientProfile.uid);
      expect(clientMatches, hasLength(1));
      expect(clientMatches.first.mode, 'lan_client');
      expect(clientProfile.stats.losses, 1);

      // Host initiates Rematch -> Round 2 finishes -> recorded as 2nd match
      await hostCtrl.requestRematch();
      await hostCtrl.submitMove({'cellIndex': 0});
      await clientCtrl.submitMove({'cellIndex': 1});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'cellIndex': 2});
      await clientCtrl.submitMove({'cellIndex': 4});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'cellIndex': 3});
      await clientCtrl.submitMove({'cellIndex': 6});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'cellIndex': 7});
      await clientCtrl.submitMove({'cellIndex': 5});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'cellIndex': 8});
      await Future<void>.delayed(const Duration(milliseconds: 80));

      active = (await repo.getActiveProfile())!;
      matches = await repo.getMatchesForProfile(active.uid);
      expect(matches, hasLength(2));
      expect(active.stats.wins, 1);
      expect(active.stats.draws, 1);
    });

    test('records accurate LAN match history for SOS, Dots & Boxes, Hangman, NPAT, and Battleship',
        () async {
      final repo = await _createLocalRepo();
      addTearDown(repo.dispose);
      final hostCtrl = LanSessionController(profileRepository: repo);
      addTearDown(hostCtrl.dispose);

      // 1. SOS (3x3 draw)
      var snap = await hostCtrl.createAndHostRoom(
        gameType: GameType.sos,
        hostUsername: 'Alice',
        config: const {'gridSize': 3, 'extraTurnOnScore': true},
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      var guest = LanClient(autoReconnect: false);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: hostCtrl.state.port!,
        roomCode: snap.roomCode,
        username: 'Bob',
        playerId: 'g-sos',
      );
      await hostCtrl.setReady(true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      await hostCtrl.startGame();
      for (var i = 0; i < 9; i++) {
        if (i.isEven) {
          await hostCtrl.submitMove({'index': i, 'letter': 'S'});
        } else {
          await guest.submitMove({'index': i, 'letter': 'S'});
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await guest.dispose();

      // 2. Dots & Boxes (2x2 -> 12 edges)
      snap = await hostCtrl.createAndHostRoom(
        gameType: GameType.dotsAndBoxes,
        hostUsername: 'Alice',
        config: const {'gridBoxes': 2},
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      guest = LanClient(autoReconnect: false);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: hostCtrl.state.port!,
        roomCode: snap.roomCode,
        username: 'Bob',
        playerId: 'g-dab',
      );
      await hostCtrl.setReady(true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      await hostCtrl.startGame();
      final edges = <Map<String, dynamic>>[
        for (var r = 0; r < 2; r++)
          for (var c = 0; c <= 2; c++)
            {'isHorizontal': true, 'row': c, 'col': r},
        for (var r = 0; r < 2; r++)
          for (var c = 0; c <= 2; c++)
            {'isHorizontal': false, 'row': r, 'col': c},
      ];
      for (final edge in edges) {
        final idx = hostCtrl.state.snapshot!.gameState['currentPlayerIndex'] as int;
        if (idx == 0) {
          await hostCtrl.submitMove(edge);
        } else {
          await guest.submitMove(edge);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await guest.dispose();

      // 3. Hangman (Host sets word 'PEN', guest fails 6 wrong letters -> Host wins)
      snap = await hostCtrl.createAndHostRoom(
        gameType: GameType.hangman,
        hostUsername: 'Alice',
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      guest = LanClient(autoReconnect: false);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: hostCtrl.state.port!,
        roomCode: snap.roomCode,
        username: 'Bob',
        playerId: 'g-hm',
      );
      await hostCtrl.setReady(true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      await hostCtrl.startGame();
      await hostCtrl.submitMove({'word': 'PEN'});
      for (final wrong in ['A', 'B', 'C', 'D', 'F', 'G']) {
        await guest.submitMove({'letter': wrong});
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await guest.dispose();

      // 4. NPAT (1 round)
      snap = await hostCtrl.createAndHostRoom(
        gameType: GameType.npat,
        hostUsername: 'Alice',
        config: const {'totalRounds': 1, 'roundSeconds': 30},
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      guest = LanClient(autoReconnect: false);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: hostCtrl.state.port!,
        roomCode: snap.roomCode,
        username: 'Bob',
        playerId: 'g-npat',
      );
      await hostCtrl.setReady(true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      await hostCtrl.startGame();
      final letter = hostCtrl.state.snapshot!.gameState['currentLetter'] as String;
      await hostCtrl.submitMove({
        'answers': {
          'name': '${letter}lex',
          'place': '${letter}thens',
          'animal': '${letter}nt',
          'thing': '${letter}pple',
        },
      });
      await guest.submitMove({
        'answers': {'name': '', 'place': '', 'animal': '', 'thing': ''},
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await hostCtrl.submitMove({'action': 'finalize_round'});
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await guest.dispose();

      // 5. Battleship (8x8)
      snap = await hostCtrl.createAndHostRoom(
        gameType: GameType.battleship,
        hostUsername: 'Alice',
        config: const {'boardSize': 8},
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      guest = LanClient(autoReconnect: false);
      await guest.connectAndJoin(
        host: '127.0.0.1',
        port: hostCtrl.state.port!,
        roomCode: snap.roomCode,
        username: 'Bob',
        playerId: 'g-bs',
      );
      await hostCtrl.setReady(true);
      await guest.setReady(true);
      await guest.roomStream.firstWhere(
        (r) => r != null && r.players.values.every((p) => p.ready),
      );
      await hostCtrl.startGame();
      final hostFleet = BattleshipEngine.generateRandomFleet(8);
      final guestFleet = BattleshipEngine.generateRandomFleet(8);
      await hostCtrl.submitMove({
        'ships': hostFleet.map((s) => s.toJson()).toList(),
      });
      await guest.submitMove({
        'ships': guestFleet.map((s) => s.toJson()).toList(),
      });
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final guestShipCells = guestFleet.expand((s) => s.cells).toList();
      final hostShipCells = hostFleet.expand((s) => s.cells).toSet();
      final nonHostCells = [
        for (var i = 0; i < 64; i++)
          if (!hostShipCells.contains(i)) i,
      ];
      for (var i = 0; i < guestShipCells.length; i++) {
        await hostCtrl.submitMove({'cell': guestShipCells[i]});
        if (hostCtrl.state.snapshot!.status == LanRoomStatus.finished) break;
        await guest.submitMove({'cell': nonHostCells[i]});
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await guest.dispose();

      final profile = (await repo.getActiveProfile())!;
      final matches = await repo.getMatchesForProfile(profile.uid);
      final recordedGames = matches.map((m) => m.gameType).toSet();
      expect(
        recordedGames,
        containsAll(['sos', 'dots_and_boxes', 'hangman', 'npat', 'battleship']),
      );
      expect(matches, hasLength(5));
      expect(profile.stats.gamesPlayed, 5);
      final unlocked = await repo.listProfiles().then((_) => matches);
      expect(unlocked.length, 5);
    });
  });
}
