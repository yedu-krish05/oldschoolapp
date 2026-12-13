import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_lobby_screen.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_create_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_join_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_room_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('Phase 14.2 Web LAN UX, browser diagnostics, and QR paste fallback', () {
    testWidgets('DashboardScreen and GameLobbyScreen hide LAN hosting on Web and show Android note',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);

      // Web Dashboard: Create Room hidden, Join Room shown, Android hosting note visible.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localProfileStoreProvider.overrideWithValue(store),
            isWebPlatformProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const Scaffold(body: DashboardScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Local Wi-Fi Multiplayer'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Create Room'), findsNothing);
      expect(find.text('Join Room'), findsAtLeastNWidgets(1));
      expect(
        find.textContaining('Hosting a local Wi-Fi server requires the Android app'),
        findsOneWidget,
      );

      // Web GameLobbyScreen: Host LAN Room hidden, Join LAN Room shown.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localProfileStoreProvider.overrideWithValue(store),
            isWebPlatformProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const GameLobbyScreen(gameType: GameType.ticTacToe),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Join LAN Room'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Host LAN Room'), findsNothing);
      expect(find.text('Join LAN Room'), findsOneWidget);
      expect(
        find.textContaining('Hosting a local Wi-Fi server requires the Android application'),
        findsOneWidget,
      );

      // Android GameLobbyScreen (isWeb = false): Host LAN Room remains intact.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localProfileStoreProvider.overrideWithValue(store),
            isWebPlatformProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const GameLobbyScreen(gameType: GameType.ticTacToe),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Host LAN Room'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Host LAN Room'), findsOneWidget);
      expect(find.text('Join LAN Room'), findsOneWidget);
    });

    testWidgets('LanCreateRoomScreen shows unsupported-hosting explanation on Web and routes cleanly',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final router = GoRouter(
        initialLocation: '/lan/create',
        routes: [
          GoRoute(
            path: '/lan/create',
            builder: (_, __) => const LanCreateRoomScreen(),
          ),
          GoRoute(
            path: '/lan/join',
            builder: (_, __) => const Scaffold(body: Text('Join Screen')),
          ),
          GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('Home Screen')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            isWebPlatformProvider.overrideWithValue(true),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Android App Required to Host'), findsOneWidget);
      expect(find.text('Create Room'), findsNothing);
      expect(find.text('Join LAN Room'), findsOneWidget);
      expect(find.text('Return Home'), findsOneWidget);

      await tester.tap(find.text('Join LAN Room'));
      await tester.pumpAndSettle();
      expect(find.text('Join Screen'), findsOneWidget);

      // Controller also rejects Web hosting with clear message.
      final ctrl = LanSessionController(isWebOverride: true, prefs: prefs);
      addTearDown(ctrl.dispose);
      await expectLater(
        ctrl.createAndHostRoom(
          gameType: GameType.ticTacToe,
          hostUsername: 'Alice',
        ),
        throwsA(
          isA<LanServerException>()
              .having((e) => e.code, 'code', 'unsupported_platform')
              .having((e) => e.message, 'message', contains('Android application')),
        ),
      );
    });

    test('LanClient surfaces HTTPS mixed-content diagnostic and allows HTTP localhost',
        () async {
      // HTTPS page targeting a non-loopback LAN IP triggers browser_mixed_content.
      final httpsClient = LanClient(
        autoReconnect: false,
        isWebOverride: true,
        pageUriOverride: Uri.parse('https://notebook.example.com'),
      );
      addTearDown(httpsClient.dispose);

      await expectLater(
        httpsClient.connectAndJoin(
          host: '192.168.43.1',
          port: 4567,
          roomCode: 'ABCD12',
          username: 'Sam',
        ),
        throwsA(
          isA<LanClientException>()
              .having((e) => e.code, 'code', 'browser_mixed_content')
              .having((e) => e.message, 'message', contains('mixed-content'))
              .having((e) => e.message, 'message', contains('wss://')),
        ),
      );

      // HTTP localhost origin connects to local ws:// server without mixed-content block.
      final server = LanHostServer();
      final port = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
      );
      addTearDown(server.stop);
      server.createHostedRoom(
        gameType: GameType.ticTacToe,
        hostPlayerId: 'host-1',
        hostUsername: 'Alice',
        roomCode: 'WEB001',
      );

      final httpLocalClient = LanClient(
        autoReconnect: false,
        isWebOverride: true,
        pageUriOverride: Uri.parse('http://localhost:8080'),
      );
      addTearDown(httpLocalClient.dispose);

      final snap = await httpLocalClient.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: 'WEB001',
        username: 'WebGuest',
      );
      expect(snap.roomCode, 'WEB001');
      expect(snap.players.length, 2);
    });

    testWidgets('LanJoinRoomScreen shows HTTPS notice and rejects mixed-content ws:// join',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            isWebPlatformProvider.overrideWithValue(true),
            webPageUriProvider.overrideWithValue(
              Uri.parse('https://notebook.example.com'),
            ),
          ],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const LanJoinRoomScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('HTTPS Mixed-Content Notice'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'WebSam');
      await tester.enterText(find.byType(TextField).at(1), '192.168.43.1');
      await tester.enterText(find.byType(TextField).at(2), '4567');
      await tester.enterText(find.byType(TextField).at(3), 'ABCD12');

      await tester.ensureVisible(find.text('Join Room'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Join Room'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(find.textContaining('mixed-content restriction'), findsOneWidget);
    });

    testWidgets('LanJoinRoomScreen Paste Invite Data validates malformed payloads and populates valid ones to join',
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
            isWebPlatformProvider.overrideWithValue(true),
            webPageUriProvider.overrideWithValue(Uri.parse('http://localhost:8080')),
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
        find.textContaining('not a Notebook Club LAN room'),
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
        'BrowserSam',
      );
      await tester.ensureVisible(find.text('Join Room'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Join Room'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.byType(LanRoomScreen), findsOneWidget);
      expect(find.text('BrowserSam'), findsOneWidget);

      await tester.runAsync(() async {
        await ctrl.leaveOrClose();
        await server.stop();
      });
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
