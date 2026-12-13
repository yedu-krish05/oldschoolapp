import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/responsive_scaffold.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/games/battleship/presentation/battleship_screen.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/hangman/presentation/hangman_screen.dart';
import 'package:the_notebook_club/features/games/npat/presentation/npat_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_lobby_screen.dart';
import 'package:the_notebook_club/features/games/sos/presentation/sos_screen.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_join_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_room_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('Phase 14.3 Web branding, invite sharing, and responsive layouts', () {
    test('web/manifest.json has Notebook Club branding and existing icon paths',
        () {
      final file = File('web/manifest.json');
      expect(file.existsSync(), isTrue);
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

      expect(json['name'], 'The Notebook Club');
      expect(json['short_name'], 'Notebook Club');
      expect(json['background_color'], '#FBF7EE');
      expect(json['theme_color'], '#2855B8');
      expect(
        (json['description'] as String).toLowerCase(),
        isNot(contains('new flutter project')),
      );

      final icons =
          (json['icons'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(icons, isNotEmpty);
      for (final icon in icons) {
        final src = icon['src'] as String;
        expect(File('web/$src').existsSync(), isTrue,
            reason: 'Missing manifest icon asset: web/$src');
      }
    });

    testWidgets(
        'LanRoomScreen host Copy Invite Data copies clean LanQrPayload without credentials',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);
      final repo = LocalProfileRepository(store);
      await repo.ensureActiveProfile();

      final controller = LanSessionController(profileRepository: repo);
      addTearDown(() async {
        await tester.runAsync(() => controller.leaveOrClose());
      });

      await tester.runAsync(() async {
        await controller.createAndHostRoom(
          gameType: GameType.battleship,
          hostUsername: 'CaptainAlice',
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
        );
      });

      String? copiedClipboardText;
      var throwClipboardError = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (throwClipboardError) {
            throw PlatformException(
              code: 'clipboard_error',
              message: 'Clipboard unavailable',
            );
          }
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedClipboardText = args['text'] as String?;
          return null;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final router = GoRouter(
        initialLocation: '/lan/room',
        routes: [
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
            localProfileStoreProvider.overrideWithValue(store),
            localProfileRepositoryProvider.overrideWithValue(repo),
            lanSessionProvider.overrideWith((_) => controller),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // QR code remains visible alongside Copy Invite Data.
      expect(find.byType(QrImageView), findsOneWidget);
      final copyBtn = find.text('Copy Invite Data');
      await tester.scrollUntilVisible(
        copyBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(copyBtn, findsOneWidget);

      await tester.tap(copyBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Invite data copied! Share it with players joining without a camera.',
        ),
        findsOneWidget,
      );
      expect(copiedClipboardText, isNotNull);

      final decodedMap =
          jsonDecode(copiedClipboardText!) as Map<String, dynamic>;
      expect(
        decodedMap.keys.toSet(),
        {'app', 'v', 'host', 'port', 'code', 'game'},
      );
      expect(copiedClipboardText, isNot(contains('token')));
      expect(copiedClipboardText, isNot(contains('secret')));
      expect(copiedClipboardText, isNot(contains('playerId')));

      final hostProfile = await repo.getActiveProfile();
      if (hostProfile != null && hostProfile.uid.isNotEmpty) {
        expect(copiedClipboardText, isNot(contains(hostProfile.uid)));
      }

      final parsed = LanQrPayload.parse(copiedClipboardText!);
      expect(parsed.port, controller.state.port);
      expect(parsed.roomCode, controller.state.snapshot!.roomCode);
      expect(parsed.gameType, GameType.battleship);
      expect(parsed.host, controller.state.primaryHostIp);

      // Failure path shows clear error snackbar instead of throwing.
      throwClipboardError = true;
      await tester.tap(copyBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not copy invite data:'),
        findsOneWidget,
      );

      // Flush snackbar timers cleanly.
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets(
        'Major screens render without layout overflow at 360px and 1280px viewports',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'nb_sound_enabled': false,
        'nb_haptics_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PrefsProfileStore(prefs);
      final repo = LocalProfileRepository(store);
      final profile = await repo.ensureActiveProfile();
      await repo.recordMatch(
        profileId: profile.uid,
        gameType: GameType.battleship.id,
        mode: 'lan_host',
        opponentName: 'GuestBob',
        isWin: true,
        isDraw: false,
        myScore: 5,
        opponentScore: 2,
        roomId: 'resp-match-1',
      );

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      Future<void> pumpAndVerifyNoErrors({
        required Size viewport,
        required Widget child,
        required String label,
        bool isWeb = false,
        Future<void> Function(WidgetTester tester)? afterPump,
      }) async {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localProfileStoreProvider.overrideWithValue(store),
              localProfileRepositoryProvider.overrideWithValue(repo),
              isWebPlatformProvider.overrideWithValue(isWeb),
              webPageUriProvider.overrideWithValue(
                Uri.parse('http://localhost:8080'),
              ),
            ],
            child: MaterialApp(
              theme: NotebookTheme.light(),
              home: child,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        if (afterPump != null) {
          await afterPump(tester);
        }

        final thrown = tester.takeException();
        expect(thrown, isNull,
            reason: 'Exception in $label at $viewport: $thrown');

        // Dispose widget tree so any periodic game timers stop before next check.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }

      for (final viewport in const [Size(360, 720), Size(1280, 900)]) {
        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'DashboardScreen + ResponsiveScaffold (Web)',
          isWeb: true,
          child: const ResponsiveScaffold(
            currentPath: '/home',
            child: DashboardScreen(),
          ),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'GameLobbyScreen (Battleship)',
          isWeb: true,
          child: const GameLobbyScreen(gameType: GameType.battleship),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'GameLobbyScreen (NPAT)',
          isWeb: false,
          child: const GameLobbyScreen(gameType: GameType.npat),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'TicTacToeLocalScreen',
          child: const TicTacToeLocalScreen(mode: GameMode.passAndPlay),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'SosLocalScreen',
          child: const SosLocalScreen(mode: GameMode.passAndPlay),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'DotsAndBoxesLocalScreen',
          child: const DotsAndBoxesLocalScreen(mode: GameMode.passAndPlay),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'HangmanLocalScreen',
          child: const HangmanLocalScreen(
            mode: GameMode.passAndPlay,
            category: 'Science & Tech',
          ),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'NpatLocalScreen',
          child: const NpatLocalScreen(mode: GameMode.passAndPlay),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'BattleshipLocalScreen',
          child: const BattleshipLocalScreen(mode: GameMode.passAndPlay),
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'ProfileScreen (Match History)',
          isWeb: true,
          child: const Scaffold(body: ProfileScreen()),
          afterPump: (t) async {
            await t.scrollUntilVisible(
              find.textContaining('GuestBob'),
              250,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.textContaining('GuestBob'), findsOneWidget);
          },
        );

        await pumpAndVerifyNoErrors(
          viewport: viewport,
          label: 'LanJoinRoomScreen (Web)',
          isWeb: true,
          child: const LanJoinRoomScreen(),
          afterPump: (t) async {
            await t.scrollUntilVisible(
              find.text('Paste Invite Data'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('Paste Invite Data'), findsOneWidget);
          },
        );
      }
    });
  });
}
