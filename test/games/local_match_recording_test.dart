import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/battleship/presentation/battleship_screen.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/hangman/presentation/hangman_screen.dart';
import 'package:the_notebook_club/features/games/npat/presentation/npat_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_play_shell.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_rules_screen.dart';
import 'package:the_notebook_club/features/games/sos/presentation/sos_screen.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

Future<({SharedPreferences prefs, PrefsProfileStore store})> _createTestStore() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final store = PrefsProfileStore(prefs);
  return (prefs: prefs, store: store);
}

Widget _wrapWithProviders({
  required SharedPreferences prefs,
  required LocalProfileStore store,
  required Widget child,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      localProfileStoreProvider.overrideWithValue(store),
    ],
    child: MaterialApp(
      theme: NotebookTheme.light(),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Local match recording across all six games', () {
    testWidgets(
        'TicTacToe records win once, avoids duplicate on route navigation/rebuild, and records rematch',
        (tester) async {
      final env = await _createTestStore();
      final router = GoRouter(
        initialLocation: '/play',
        routes: [
          GoRoute(
            path: '/play',
            builder: (_, __) =>
                const TicTacToeLocalScreen(mode: GameMode.passAndPlay),
          ),
          GoRoute(
            path: '/games/tic_tac_toe/rules',
            builder: (_, __) =>
                const GameRulesScreen(gameType: GameType.ticTacToe),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(env.prefs),
            localProfileStoreProvider.overrideWithValue(env.store),
          ],
          child: MaterialApp.router(
            theme: NotebookTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // X wins top row: X=1, O=4, X=2, O=5, X=3
      for (final cell in [1, 4, 2, 5, 3]) {
        await tester.tap(find.bySemanticsLabel('Cell $cell: empty'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(MatchResultCard), findsOneWidget);

      var profiles = await env.store.listProfiles();
      expect(profiles, hasLength(1));
      var p = profiles.first;
      expect(p.stats.gamesPlayed, 1);
      expect(p.stats.wins, 1);
      expect(p.stats.losses, 0);
      expect(p.stats.draws, 0);
      expect(p.stats.perGame['tic_tac_toe']?.wins, 1);
      expect(p.xp, 100); // 50 win + 50 first_ink
      expect(await env.store.getUnlockedAchievements(p.uid), contains('first_ink'));

      var matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches, hasLength(1));
      expect(matches.first.gameType, 'tic_tac_toe');

      // Navigate to rules and back; verify no duplicate match is recorded.
      await tester.tap(find.byTooltip('Rules'));
      await tester.pumpAndSettle();
      expect(find.byType(GameRulesScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches, hasLength(1));

      // Rematch and play a draw: X=1, O=2, X=3, O=5, X=4, O=7, X=6, O=9, X=8
      await tester.tap(find.widgetWithText(InkButton, 'Rematch'));
      await tester.pumpAndSettle();
      for (final cell in [1, 2, 3, 5, 4, 7, 6, 9, 8]) {
        await tester.tap(find.bySemanticsLabel('Cell $cell: empty'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(MatchResultCard), findsOneWidget);

      p = (await env.store.listProfiles()).first;
      expect(p.stats.gamesPlayed, 2);
      expect(p.stats.wins, 1);
      expect(p.stats.draws, 1);
      expect(p.xp, 130); // +30 draw
      matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches, hasLength(2));
    });

    testWidgets('SOS records completed 3x3 match to active local profile',
        (tester) async {
      final env = await _createTestStore();
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: env.prefs,
          store: env.store,
          child: const SosLocalScreen(mode: GameMode.passAndPlay, gridSize: 3),
        ),
      );
      await tester.pumpAndSettle();

      // Placing S in every cell creates 0 SOS segments -> Draw (0-0)
      for (var i = 1; i <= 9; i++) {
        await tester.tap(find.bySemanticsLabel('SOS cell $i: empty'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(MatchResultCard), findsOneWidget);

      final p = (await env.store.listProfiles()).first;
      expect(p.stats.gamesPlayed, 1);
      expect(p.stats.draws, 1);
      expect(p.stats.perGame['sos']?.draws, 1);
      expect(p.xp, 80); // 30 draw + 50 first_ink
      final matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches.single.gameType, 'sos');
    });

    testWidgets('Dots & Boxes records completed 3x3 match to active local profile',
        (tester) async {
      final env = await _createTestStore();
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: env.prefs,
          store: env.store,
          child: const DotsAndBoxesLocalScreen(
            mode: GameMode.passAndPlay,
            gridBoxes: 3,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final paintFinder = find.descendant(
        of: find.descendant(
          of: find.byType(DotsAndBoxesBoard),
          matching: find.byType(GestureDetector),
        ),
        matching: find.byType(CustomPaint),
      );
      final rect = tester.getRect(paintFinder);
      const n = 3;
      const pad = 12.0;
      final step = (rect.shortestSide - pad * 2) / n;

      // Draw all vertical edges first (no box closes), then horizontal edges.
      for (var r = 0; r < n; r++) {
        for (var c = 0; c <= n; c++) {
          final offset = Offset(
            rect.left + pad + c * step,
            rect.top + pad + (r + 0.5) * step,
          );
          await tester.tapAt(offset);
          await tester.pump();
        }
      }
      for (var r = 0; r <= n; r++) {
        for (var c = 0; c < n; c++) {
          final offset = Offset(
            rect.left + pad + (c + 0.5) * step,
            rect.top + pad + r * step,
          );
          await tester.tapAt(offset);
          await tester.pump();
        }
      }
      await tester.pumpAndSettle();

      expect(find.byType(MatchResultCard), findsOneWidget);
      final p = (await env.store.listProfiles()).first;
      expect(p.stats.gamesPlayed, 1);
      expect(p.stats.losses, 1);
      expect(p.stats.perGame['dots_and_boxes']?.losses, 1);
      expect(p.xp, 70); // 20 loss + 50 first_ink
      final matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches.single.gameType, 'dots_and_boxes');
    });

    testWidgets('Hangman Friend Challenge records win and unlocks wordsmith',
        (tester) async {
      final env = await _createTestStore();
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: env.prefs,
          store: env.store,
          child: const HangmanLocalScreen(mode: GameMode.passAndPlay),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'PEN');
      await tester.tap(find.text('Lock Word & Start'));
      await tester.pumpAndSettle();

      for (final letter in ['P', 'E', 'N']) {
        await tester.tap(find.widgetWithText(OutlinedButton, letter));
        await tester.pumpAndSettle();
      }
      expect(find.byType(MatchResultCard), findsOneWidget);

      final p = (await env.store.listProfiles()).first;
      expect(p.stats.gamesPlayed, 1);
      expect(p.stats.wins, 1);
      expect(p.stats.perGame['hangman']?.wins, 1);
      expect(
        await env.store.getUnlockedAchievements(p.uid),
        containsAll(['first_ink', 'wordsmith']),
      );
      final matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches.single.gameType, 'hangman');
    });

    testWidgets('NPAT records completed match to active local profile',
        (tester) async {
      final env = await _createTestStore();
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: env.prefs,
          store: env.store,
          child: const NpatLocalScreen(
            mode: GameMode.passAndPlay,
            totalRounds: 1,
            roundSeconds: 30,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Player 1 submits
      await tester.tap(find.text('Submit Round Answers'));
      await tester.pumpAndSettle();

      // Pass curtain -> Player 2 submits
      await tester.tap(find.text('Ready — Start Player 2 Timer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit Round Answers'));
      await tester.pumpAndSettle();

      // Finalize round -> match ends
      await tester.ensureVisible(find.text('Finalize Match Scores'));
      await tester.tap(find.text('Finalize Match Scores'));
      await tester.pumpAndSettle();

      expect(find.byType(MatchResultCard), findsOneWidget);
      final p = (await env.store.listProfiles()).first;
      expect(p.stats.gamesPlayed, 1);
      expect(p.stats.perGame['npat']?.gamesPlayed, 1);
      final matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches.single.gameType, 'npat');
    });

    testWidgets('Battleship records completed match to active local profile',
        (tester) async {
      final env = await _createTestStore();
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: env.prefs,
          store: env.store,
          child: const BattleshipLocalScreen(
            mode: GameMode.passAndPlay,
            boardSize: 8,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // P1 fleet setup
      await tester.tap(find.text('Randomize'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lock Fleet & Ready Up'));
      await tester.tap(find.text('Lock Fleet & Ready Up'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("I'm Player 2 — Ready"));
      await tester.pumpAndSettle();

      // P2 fleet setup
      await tester.tap(find.text('Randomize'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lock Fleet & Ready Up'));
      await tester.tap(find.text('Lock Fleet & Ready Up'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("I'm Player 1 — Ready"));
      await tester.pumpAndSettle();

      // Fire sequentially on radar GridView (first GridView in BattleshipBattleBoard)
      for (var cell = 0; cell < 64; cell++) {
        if (find.byType(MatchResultCard).evaluate().isNotEmpty) break;
        // Player 1 fires at cell
        final radarGrid = find.byType(GridView).first;
        final cellFinder = find.descendant(
          of: radarGrid,
          matching: find.byType(InkWell),
        ).at(cell);
        await tester.ensureVisible(cellFinder);
        await tester.tap(cellFinder);
        await tester.pump();
        if (find.byType(MatchResultCard).evaluate().isNotEmpty) break;

        // Pass to Player 2
        await tester.tap(find.text("I'm Player 2 — Ready"));
        await tester.pump();

        // Player 2 fires at cell
        final radarGridP2 = find.byType(GridView).first;
        final cellFinderP2 = find.descendant(
          of: radarGridP2,
          matching: find.byType(InkWell),
        ).at(cell);
        await tester.ensureVisible(cellFinderP2);
        await tester.tap(cellFinderP2);
        await tester.pump();
        if (find.byType(MatchResultCard).evaluate().isNotEmpty) break;

        // Pass back to Player 1
        await tester.tap(find.text("I'm Player 1 — Ready"));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.byType(MatchResultCard), findsOneWidget);
      final p = (await env.store.listProfiles()).first;
      expect(p.stats.gamesPlayed, 1);
      expect(p.stats.perGame['battleship']?.gamesPlayed, 1);
      final matches = await env.store.getMatchesForProfile(p.uid);
      expect(matches.single.gameType, 'battleship');
    });
  });
}
