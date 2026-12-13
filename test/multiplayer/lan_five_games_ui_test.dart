import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/npat/domain/npat_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_room_models.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_room_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

Future<({
  SharedPreferences prefs,
  PrefsProfileStore store,
  LocalProfileRepository repo,
  LanSessionController controller,
})> _setupHostHarness({
  required WidgetTester tester,
  required GameType gameType,
  Map<String, dynamic> config = const {},
}) async {
  SharedPreferences.setMockInitialValues({
    'nb_sound_enabled': false,
    'nb_haptics_enabled': false,
  });
  final prefs = await SharedPreferences.getInstance();
  final store = PrefsProfileStore(prefs);
  final repo = LocalProfileRepository(store);
  await repo.ensureActiveProfile();
  final controller = LanSessionController(profileRepository: repo);

  await tester.runAsync(() async {
    await controller.createAndHostRoom(
      gameType: gameType,
      hostUsername: 'HostAlice',
      config: config,
      bindAddress: InternetAddress.loopbackIPv4,
      port: 0,
    );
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

  return (prefs: prefs, store: store, repo: repo, controller: controller);
}

Future<void> _waitSession(
  LanSessionController controller,
  bool Function(LanSessionState s) cond,
) async {
  if (cond(controller.state)) return;
  await controller.stream.firstWhere(cond).timeout(const Duration(seconds: 3));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('LAN UI end-to-end tests for remaining 5 games + Rematch', () {
    testWidgets('SOS LAN UI completes 3x3 draw, records history, and supports Rematch',
        (tester) async {
      final h = await _setupHostHarness(
        tester: tester,
        gameType: GameType.sos,
        config: const {'gridSize': 3, 'extraTurnOnScore': true},
      );

      final guest = LanClient(autoReconnect: false);
      await tester.runAsync(() async {
        await guest.connectAndJoin(
          host: '127.0.0.1',
          port: h.controller.state.port!,
          roomCode: h.controller.state.snapshot!.roomCode,
          username: 'GuestBob',
          playerId: 'guest-sos',
        );
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.players.containsKey('guest-sos') == true,
        );
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await h.controller.setReady(true);
        await guest.setReady(true);
        await _waitSession(
          h.controller,
          (s) =>
              s.snapshot != null &&
              s.snapshot!.players.values.every((p) => p.ready),
        );
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Start Game'));
      await tester.tap(find.text('Start Game'));
      await tester.pumpAndSettle();

      // Alternate placing 'S' in all 9 cells -> 0 SOS -> Tie Game!
      for (var i = 0; i < 9; i++) {
        if (i.isEven) {
          await tester.tap(find.bySemanticsLabel('SOS cell ${i + 1}: empty'));
          await tester.pumpAndSettle();
        } else {
          await tester.runAsync(() async {
            await guest.submitMove({'index': i, 'letter': 'S'});
            await _waitSession(
              h.controller,
              (s) => s.snapshot?.gameState['board']?[i] == 'S',
            );
          });
          await tester.pumpAndSettle();
        }
      }

      expect(find.text('Tie Game!'), findsOneWidget);
      expect(find.text('Rematch'), findsOneWidget);
      expect(find.text('Return Home'), findsOneWidget);

      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      final profile = (await h.repo.getActiveProfile())!;
      final matches = await h.repo.getMatchesForProfile(profile.uid);
      expect(matches, hasLength(1));
      expect(matches.single.gameType, 'sos');
      expect(matches.single.isDraw, isTrue);

      // Tap Rematch -> fresh board starts
      await tester.ensureVisible(find.text('Rematch'));
      await tester.tap(find.text('Rematch'));
      await tester.pumpAndSettle();
      expect(h.controller.state.snapshot?.matchNumber, 2);
      expect(h.controller.state.snapshot?.status, LanRoomStatus.playing);
      expect(find.text('Tie Game!'), findsNothing);

      await tester.runAsync(() async {
        await guest.dispose();
        await h.controller.leaveOrClose();
      });
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Dots & Boxes LAN UI completes 2x2 match and shows result',
        (tester) async {
      final h = await _setupHostHarness(
        tester: tester,
        gameType: GameType.dotsAndBoxes,
        config: const {'gridBoxes': 2},
      );

      final guest = LanClient(autoReconnect: false);
      await tester.runAsync(() async {
        await guest.connectAndJoin(
          host: '127.0.0.1',
          port: h.controller.state.port!,
          roomCode: h.controller.state.snapshot!.roomCode,
          username: 'GuestBob',
          playerId: 'guest-dab',
        );
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.players.containsKey('guest-dab') == true,
        );
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await h.controller.setReady(true);
        await guest.setReady(true);
        await _waitSession(
          h.controller,
          (s) =>
              s.snapshot != null &&
              s.snapshot!.players.values.every((p) => p.ready),
        );
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Start Game'));
      await tester.tap(find.text('Start Game'));
      await tester.pumpAndSettle();

      final paintFinder = find.descendant(
        of: find.descendant(
          of: find.byType(DotsAndBoxesBoard),
          matching: find.byType(GestureDetector),
        ),
        matching: find.byType(CustomPaint),
      );
      await tester.ensureVisible(paintFinder);
      await tester.pumpAndSettle();
      final rect = tester.getRect(paintFinder);
      const n = 2;
      const pad = 12.0;
      final step = (rect.shortestSide - pad * 2) / n;

      int drawnEdgeCount(LanSessionState s) {
        final gs = s.snapshot?.gameState;
        if (gs == null) return 0;
        final hEdges = (gs['horizontalEdges'] as List?) ?? const [];
        final vEdges = (gs['verticalEdges'] as List?) ?? const [];
        return hEdges.where((e) => e != null).length +
            vEdges.where((e) => e != null).length;
      }

      // Build all 12 edge moves & tap or submit depending on whose turn it is
      final edges = <({bool h, int r, int c, Offset pos})>[
        for (var r = 0; r <= n; r++)
          for (var c = 0; c < n; c++)
            (
              h: true,
              r: r,
              c: c,
              pos: Offset(
                rect.left + pad + (c + 0.5) * step,
                rect.top + pad + r * step,
              ),
            ),
        for (var r = 0; r < n; r++)
          for (var c = 0; c <= n; c++)
            (
              h: false,
              r: r,
              c: c,
              pos: Offset(
                rect.left + pad + c * step,
                rect.top + pad + (r + 0.5) * step,
              ),
            ),
      ];

      for (final edge in edges) {
        final beforeCount = drawnEdgeCount(h.controller.state);
        final idx =
            h.controller.state.snapshot!.gameState['currentPlayerIndex'] as int;
        if (idx == 0) {
          await tester.tapAt(edge.pos);
          await tester.pumpAndSettle();
        } else {
          await tester.runAsync(() async {
            await guest.submitMove({
              'isHorizontal': edge.h,
              'row': edge.r,
              'col': edge.c,
            });
            await _waitSession(
              h.controller,
              (s) => drawnEdgeCount(s) > beforeCount,
            );
          });
          await tester.pumpAndSettle();
        }
      }

      expect(h.controller.state.snapshot?.status, LanRoomStatus.finished);
      expect(find.text('Rematch'), findsOneWidget);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await guest.dispose();
        await h.controller.leaveOrClose();
      });
      final profile = (await h.repo.getActiveProfile())!;
      final matches = await h.repo.getMatchesForProfile(profile.uid);
      expect(matches.single.gameType, 'dots_and_boxes');
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Hangman LAN UI sets secret word without leaking and finishes on guesser win',
        (tester) async {
      final h = await _setupHostHarness(
        tester: tester,
        gameType: GameType.hangman,
      );

      final guest = LanClient(autoReconnect: false);
      await tester.runAsync(() async {
        await guest.connectAndJoin(
          host: '127.0.0.1',
          port: h.controller.state.port!,
          roomCode: h.controller.state.snapshot!.roomCode,
          username: 'GuestBob',
          playerId: 'guest-hm',
        );
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.players.containsKey('guest-hm') == true,
        );
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await h.controller.setReady(true);
        await guest.setReady(true);
        await _waitSession(
          h.controller,
          (s) =>
              s.snapshot != null &&
              s.snapshot!.players.values.every((p) => p.ready),
        );
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Start Game'));
      await tester.tap(find.text('Start Game'));
      await tester.pumpAndSettle();

      // Host sets secret word 'INK'
      expect(find.text('Set Secret Hangman Word'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'INK');
      await tester.enterText(find.byType(TextField).at(1), 'Inside a pen');
      await tester.tap(find.text('Lock Word & Start Match'));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        if (guest.currentState.snapshot?.status != LanRoomStatus.playing) {
          await guest.roomStream
              .firstWhere((r) => r?.status == LanRoomStatus.playing)
              .timeout(const Duration(seconds: 3));
        }
      });
      expect(guest.currentState.snapshot?.gameState['revealedAnswer'], isNull);

      // Guest guesses 'I', 'N', 'K'
      for (final letter in ['I', 'N', 'K']) {
        await tester.runAsync(() async {
          await guest.submitMove({'letter': letter});
          await _waitSession(
            h.controller,
            (s) =>
                (s.snapshot?.gameState['guessedLetters'] as List?)
                    ?.contains(letter) ==
                true,
          );
        });
        await tester.pumpAndSettle();
      }

      await tester.runAsync(() async {
        if (guest.currentState.snapshot?.status != LanRoomStatus.finished) {
          await guest.roomStream
              .firstWhere((r) => r?.status == LanRoomStatus.finished)
              .timeout(const Duration(seconds: 3));
        }
      });

      expect(find.text('GuestBob Won!'), findsOneWidget);
      expect(guest.currentState.snapshot?.gameState['revealedAnswer'], 'INK');

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await guest.dispose();
        await h.controller.leaveOrClose();
      });
      final profile = (await h.repo.getActiveProfile())!;
      final matches = await h.repo.getMatchesForProfile(profile.uid);
      expect(matches.single.gameType, 'hangman');
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('NPAT LAN UI submits answers, reviews disputes, and finalizes round',
        (tester) async {
      final h = await _setupHostHarness(
        tester: tester,
        gameType: GameType.npat,
        config: const {'totalRounds': 1, 'roundSeconds': 30},
      );

      final guest = LanClient(autoReconnect: false);
      await tester.runAsync(() async {
        await guest.connectAndJoin(
          host: '127.0.0.1',
          port: h.controller.state.port!,
          roomCode: h.controller.state.snapshot!.roomCode,
          username: 'GuestBob',
          playerId: 'guest-npat',
        );
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.players.containsKey('guest-npat') == true,
        );
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await h.controller.setReady(true);
        await guest.setReady(true);
        await _waitSession(
          h.controller,
          (s) =>
              s.snapshot != null &&
              s.snapshot!.players.values.every((p) => p.ready),
        );
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Start Game'));
      await tester.tap(find.text('Start Game'));
      await tester.pumpAndSettle();

      final letter =
          h.controller.state.snapshot!.gameState['currentLetter'] as String;
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '${letter}lex');
      await tester.enterText(fields.at(1), '${letter}thens');
      await tester.enterText(fields.at(2), '${letter}nt');
      await tester.enterText(fields.at(3), '${letter}pple');
      await tester.ensureVisible(find.text('Submit Round Answers'));
      await tester.tap(find.text('Submit Round Answers'));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await guest.submitMove({
          'answers': {
            'name': '',
            'place': '',
            'animal': '',
            'thing': '',
          },
        });
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.gameState['phase'] == NpatPhase.disputeReview.name,
        );
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Finalize Match Scores'));
      await tester.tap(find.text('Finalize Match Scores'));
      await tester.pumpAndSettle();

      final resultCard = find.ancestor(
        of: find.text('Rematch'),
        matching: find.byType(SketchCard),
      );
      expect(resultCard, findsOneWidget);
      expect(
        find.descendant(of: resultCard, matching: find.text('You Won!')),
        findsOneWidget,
      );
      expect(find.text('Rematch'), findsOneWidget);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await guest.dispose();
        await h.controller.leaveOrClose();
      });
      final profile = (await h.repo.getActiveProfile())!;
      final matches = await h.repo.getMatchesForProfile(profile.uid);
      expect(matches.single.gameType, 'npat');
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Battleship LAN UI isolates fleets and finishes battle via WebSocket',
        (tester) async {
      final h = await _setupHostHarness(
        tester: tester,
        gameType: GameType.battleship,
        config: const {'boardSize': 8},
      );

      final guest = LanClient(autoReconnect: false);
      await tester.runAsync(() async {
        await guest.connectAndJoin(
          host: '127.0.0.1',
          port: h.controller.state.port!,
          roomCode: h.controller.state.snapshot!.roomCode,
          username: 'GuestBob',
          playerId: 'guest-bs',
        );
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.players.containsKey('guest-bs') == true,
        );
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await h.controller.setReady(true);
        await guest.setReady(true);
        await _waitSession(
          h.controller,
          (s) =>
              s.snapshot != null &&
              s.snapshot!.players.values.every((p) => p.ready),
        );
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Start Game'));
      await tester.tap(find.text('Start Game'));
      await tester.pumpAndSettle();

      // Host locks randomized fleet in UI
      await tester.tap(find.text('Randomize'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lock Fleet & Ready Up'));
      await tester.tap(find.text('Lock Fleet & Ready Up'));
      await tester.pump();
      await tester.pump();

      // Guest locks fleet via WebSocket & verify host fleet is NOT leaked
      final guestFleet = BattleshipEngine.generateRandomFleet(8);
      await tester.runAsync(() async {
        expect(guest.currentState.snapshot?.myFleet, isNull);
        expect(
          guest.currentState.snapshot?.gameState.containsKey('fleets'),
          isFalse,
        );
        await guest.submitMove({
          'ships': guestFleet.map((s) => s.toJson()).toList(),
        });
        await _waitSession(
          h.controller,
          (s) => s.snapshot?.status == LanRoomStatus.playing,
        );
      });
      await tester.pumpAndSettle();

      final hostShipCells =
          h.controller.state.snapshot!.myFleet!.expand((s) => s.cells).toSet();
      final guestShipCells = guestFleet.expand((s) => s.cells).toList();
      final missPool = [
        for (var c = 0; c < 64; c++)
          if (!hostShipCells.contains(c)) c,
      ];

      // Host taps guest's ship cells on the Enemy Waters GridView (first GridView)
      for (var i = 0; i < guestShipCells.length; i++) {
        final targetCell = guestShipCells[i];
        final radarCell = find
            .descendant(
              of: find.byType(GridView).first,
              matching: find.byType(InkWell),
            )
            .at(targetCell);
        await tester.ensureVisible(radarCell);
        await tester.tap(radarCell);
        await tester.pumpAndSettle();

        if (h.controller.state.snapshot?.status == LanRoomStatus.finished) {
          break;
        }

        final missCell = missPool[i];
        await tester.runAsync(() async {
          await guest.submitMove({'cell': missCell});
          await _waitSession(
            h.controller,
            (s) => s.snapshot?.gameState['currentPlayerIndex'] == 0,
          );
        });
        await tester.pumpAndSettle();
      }

      final resultCard = find.ancestor(
        of: find.text('Rematch'),
        matching: find.byType(SketchCard),
      );
      expect(resultCard, findsOneWidget);
      expect(
        find.descendant(of: resultCard, matching: find.text('You Won!')),
        findsOneWidget,
      );
      expect(find.text('Rematch'), findsOneWidget);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await guest.dispose();
        await h.controller.leaveOrClose();
      });
      final profile = (await h.repo.getActiveProfile())!;
      final matches = await h.repo.getMatchesForProfile(profile.uid);
      expect(matches.single.gameType, 'battleship');
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
