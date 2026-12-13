import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_create_room_screen.dart';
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

  group('LAN UI flows: Create, Join, QR validation, Lobby, and Gameplay', () {
    testWidgets(
        'Host creates room, sees QR/IP/port/lobby, guest joins via WebSocket, and both finish Tic-Tac-Toe',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final sessionController = LanSessionController(
        hostServerFactory: () => LanHostServer(),
      );

      final router = GoRouter(
        initialLocation: '/lan/create',
        routes: [
          GoRoute(
            path: '/lan/create',
            builder: (_, __) => const LanCreateRoomScreen(),
          ),
          GoRoute(
            path: '/lan/room',
            builder: (_, __) => const LanRoomScreen(),
          ),
          GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('Home')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lanSessionProvider.overrideWith((_) => sessionController),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'HostAlice');
      await tester.ensureVisible(find.text('Create Room'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Create Room'));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      // Host lands in Lobby with QR code, room code, port, and Host badge
      expect(find.byType(LanRoomScreen), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('HostAlice'), findsOneWidget);
      expect(find.text('Host'), findsOneWidget);

      final snap1 = sessionController.state.snapshot!;
      final port = sessionController.state.port!;
      expect(find.text(snap1.roomCode), findsAtLeastNWidgets(1));
      expect(find.text('Port: $port'), findsOneWidget);

      // Start Game must be disabled while < 2 players
      final startBtnBefore = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Start Game'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(startBtnBefore.onPressed, isNull);

      // Helper to wait deterministically for a session state condition in real async.
      Future<void> waitForSession(bool Function(LanSessionState s) cond) async {
        if (cond(sessionController.state)) return;
        await sessionController.stream.firstWhere(cond).timeout(
              const Duration(seconds: 3),
            );
      }

      // Real WebSocket guest connects to the hosted server
      final guest = LanClient(autoReconnect: false);
      await tester.runAsync(() async {
        await guest.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: snap1.roomCode,
          username: 'GuestBob',
          playerId: 'guest-bob',
        );
        await waitForSession(
          (s) => s.snapshot?.players.containsKey('guest-bob') == true,
        );
      });
      await tester.pumpAndSettle();

      // Lobby shows both players and Start Game is now enabled for host
      expect(find.text('GuestBob'), findsOneWidget);
      expect(find.text('Lobby Players (2/2)'), findsOneWidget);

      await tester.runAsync(() async {
        await sessionController.setReady(true);
        await guest.setReady(true);
        await waitForSession(
          (s) =>
              s.snapshot != null &&
              s.snapshot!.players.values.every((p) => p.ready),
        );
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ready').first);
      expect(find.text('Ready'), findsWidgets);

      await tester.ensureVisible(find.text('Start Game'));
      await tester.tap(find.text('Start Game'));
      await tester.pumpAndSettle();

      // Game has started: host plays X (cells 0, 1, 2) and guest plays O (cells 3, 4)
      expect(find.text('Your Turn!'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Cell 1: empty'));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await guest.submitMove({'cellIndex': 3});
        await waitForSession(
          (s) => s.snapshot?.gameState['board']?[3] == 'O',
        );
      });
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Cell 2: empty'));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await guest.submitMove({'cellIndex': 4});
        await waitForSession(
          (s) => s.snapshot?.gameState['board']?[4] == 'O',
        );
      });
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Cell 3: empty'));
      await tester.pumpAndSettle();

      // Host wins and finish banner is shown
      expect(find.text('You Won!'), findsAtLeastNWidgets(1));
      await tester.runAsync(() async {
        if (guest.currentState.snapshot?.status != LanRoomStatus.finished) {
          await guest.roomStream
              .firstWhere((r) => r?.status == LanRoomStatus.finished)
              .timeout(const Duration(seconds: 3));
        }
        await guest.dispose();
        await sessionController.leaveOrClose();
      });
      expect(guest.currentState.snapshot?.status, LanRoomStatus.finished);
      expect(guest.currentState.snapshot?.winnerId, isNotNull);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets(
        'LanJoinRoomScreen validates QR data and manual inputs, surfaces errors, and joins lobby',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final server = LanHostServer();
      final port = await tester.runAsync(() async {
        return server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
      });

      final room = server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        roomCode: 'JOIN99',
      );

      final sessionController = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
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
            lanSessionProvider.overrideWith((_) => sessionController),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Invalid QR payload is rejected cleanly without connecting
      final joinState = tester.state<LanJoinRoomScreenState>(
        find.byType(LanJoinRoomScreen),
      );
      final acceptedBad = joinState.handleScannedQrRaw('https://not-a-lan-qr');
      expect(acceptedBad, isFalse);
      await tester.pumpAndSettle();
      expect(find.textContaining('Invalid QR code'), findsOneWidget);

      // Valid QR payload populates host, port, and room code
      final qr = LanQrPayload(
        host: '127.0.0.1',
        port: port!,
        roomCode: room.roomCode,
        gameType: GameType.ticTacToe,
      ).encode();
      final acceptedGood = joinState.handleScannedQrRaw(qr, autoJoin: false);
      expect(acceptedGood, isTrue);
      await tester.pumpAndSettle();
      expect(find.textContaining('Scanned Tic-Tac-Toe (JOIN99)'), findsOneWidget);

      // Enter player name and tap Join Room -> navigates to lobby
      await tester.enterText(find.byType(TextField).first, 'GuestSam');
      await tester.ensureVisible(find.text('Join Room'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Join Room'));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.byType(LanRoomScreen), findsOneWidget);
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('GuestSam'), findsOneWidget);
      // Non-host should NOT see Start Game button
      expect(find.text('Start Game'), findsNothing);

      await tester.runAsync(() async {
        await sessionController.leaveOrClose();
        await server.stop();
      });
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets(
        'LanJoinRoomScreen Paste Invite Data validates malformed payloads and populates valid ones to join',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final server = LanHostServer();
      final port = await tester.runAsync(() {
        return server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
      });
      server.createHostedRoom(
        gameType: GameType.sos,
        hostPlayerId: 'host-paste',
        hostUsername: 'Alice',
        autoStartWhenAllReady: false,
        roomCode: 'PST123',
      );

      final ctrl = LanSessionController(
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
            lanSessionProvider.overrideWith((_) => ctrl),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Paste Invite Data panel
      expect(find.text('Scan QR Code'), findsOneWidget);
      await tester.tap(find.text('Paste Invite Data'));
      await tester.pumpAndSettle();

      // Invalid invite payload shows validation error gracefully
      await tester.enterText(
        find.byKey(const Key('paste_invite_field')),
        '{"app":"wrong_app","host":"1.2.3.4","port":4567,"code":"ABCD","game":"sos"}',
      );
      await tester.ensureVisible(find.text('Apply Invite Data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Invite Data'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('not an Old School LAN room'),
        findsOneWidget,
      );

      // Valid invite payload populates host, port, and room code fields
      final validPayload = LanQrPayload(
        host: '127.0.0.1',
        port: port!,
        roomCode: 'PST123',
        gameType: GameType.sos,
      ).encode();
      await tester.enterText(
        find.byKey(const Key('paste_invite_field')),
        validPayload,
      );
      await tester.ensureVisible(find.text('Apply Invite Data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Invite Data'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Loaded SOS (PST123)'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Host IP Address'))
            .controller
            ?.text,
        '127.0.0.1',
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Port'))
            .controller
            ?.text,
        '$port',
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Room Code'))
            .controller
            ?.text,
        'PST123',
      );

      // Join Room succeeds without using the camera
      await tester.enterText(
        find.widgetWithText(TextField, 'Your Player Name'),
        'PasteSam',
      );
      await tester.ensureVisible(find.text('Join Room'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Join Room'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.byType(LanRoomScreen), findsOneWidget);
      expect(find.text('PasteSam'), findsOneWidget);

      await tester.runAsync(() async {
        await ctrl.leaveOrClose();
        await server.stop();
      });
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
