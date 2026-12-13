import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/widgets/responsive_scaffold.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_screen.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/games/battleship/presentation/battleship_screen.dart';
import 'package:the_notebook_club/features/games/dots_and_boxes/presentation/dots_and_boxes_screen.dart';
import 'package:the_notebook_club/features/games/hangman/presentation/hangman_screen.dart';
import 'package:the_notebook_club/features/games/npat/presentation/npat_screen.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_library_screen.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_lobby_screen.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_rules_screen.dart';
import 'package:the_notebook_club/features/games/shared/presentation/interactive_tutorial_screen.dart';
import 'package:the_notebook_club/features/games/sos/presentation/sos_screen.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';
import 'package:the_notebook_club/features/leaderboards/presentation/leaderboards_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/join_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_create_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_join_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/online_launch_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/online_room_screen.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_screen.dart';
import 'package:the_notebook_club/features/profile/presentation/settings_screen.dart';
import 'package:the_notebook_club/features/remote_config/presentation/release_notes_screen.dart';
import 'package:the_notebook_club/features/social/presentation/social_screen.dart';

final firebaseStatusProvider = Provider<FirebaseBootstrapResult>(
  (ref) =>
      const FirebaseBootstrapResult(initialized: false, usingEmulator: false),
);

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/auth', builder: (context, state) => const AuthScreen()),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/updates/release-notes',
        builder: (context, state) => const ReleaseNotesScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return ResponsiveScaffold(currentPath: state.uri.path, child: child);
        },
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/games',
            builder: (context, state) => const GameLibraryScreen(),
          ),
          GoRoute(
            path: '/social',
            builder: (context, state) => const SocialScreen(),
          ),
          GoRoute(
            path: '/leaderboards',
            builder: (context, state) => const LeaderboardsScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/games/:gameId',
        builder: (context, state) {
          final game = GameType.fromId(state.pathParameters['gameId'] ?? '');
          return GameLobbyScreen(gameType: game);
        },
      ),
      GoRoute(
        path: '/games/:gameId/rules',
        builder: (context, state) {
          final game = GameType.fromId(state.pathParameters['gameId'] ?? '');
          return GameRulesScreen(gameType: game);
        },
      ),
      GoRoute(
        path: '/games/:gameId/tutorial',
        builder: (context, state) {
          final game = GameType.fromId(state.pathParameters['gameId'] ?? '');
          return InteractiveTutorialScreen(gameType: game);
        },
      ),
      GoRoute(
        path: '/play/local/:gameId',
        builder: (context, state) {
          final game = GameType.fromId(state.pathParameters['gameId'] ?? '');
          final qp = state.uri.queryParameters;
          final mode = GameMode.fromId(qp['mode'] ?? 'solo_ai');
          switch (game) {
            case GameType.ticTacToe:
              return TicTacToeLocalScreen(
                mode: mode,
                hardAi: qp['hardAi'] != 'false',
              );
            case GameType.sos:
              return SosLocalScreen(
                mode: mode,
                gridSize: int.tryParse(qp['gridSize'] ?? '4') ?? 4,
                extraTurnOnScore: qp['extraTurnOnScore'] != 'false',
              );
            case GameType.dotsAndBoxes:
              return DotsAndBoxesLocalScreen(
                mode: mode,
                gridBoxes: int.tryParse(qp['gridBoxes'] ?? '4') ?? 4,
              );
            case GameType.hangman:
              return HangmanLocalScreen(
                mode: mode,
                category: qp['category'] ?? 'Animals',
              );
            case GameType.npat:
              return NpatLocalScreen(
                mode: mode,
                totalRounds: int.tryParse(qp['totalRounds'] ?? '3') ?? 3,
                roundSeconds: int.tryParse(qp['roundSeconds'] ?? '60') ?? 60,
              );
            case GameType.battleship:
              return BattleshipLocalScreen(
                mode: mode,
                boardSize: int.tryParse(qp['boardSize'] ?? '8') ?? 8,
              );
          }
        },
      ),
      GoRoute(
        path: '/online/launch/:gameId',
        builder: (context, state) {
          final game = GameType.fromId(state.pathParameters['gameId'] ?? '');
          final qp = state.uri.queryParameters;
          final isPrivate = qp['type'] != 'public';
          final cfg = <String, dynamic>{};
          for (final entry in qp.entries) {
            if (entry.key == 'type') continue;
            if (entry.value == 'true' || entry.value == 'false') {
              cfg[entry.key] = entry.value == 'true';
            } else if (int.tryParse(entry.value) != null) {
              cfg[entry.key] = int.parse(entry.value);
            } else {
              cfg[entry.key] = entry.value;
            }
          }
          return OnlineLaunchScreen(
            gameType: game,
            isPrivate: isPrivate,
            config: cfg,
          );
        },
      ),
      GoRoute(
        path: '/room/:roomId',
        builder: (context, state) {
          final roomId = state.pathParameters['roomId'] ?? '';
          return OnlineRoomScreen(roomId: roomId);
        },
      ),
      GoRoute(
        path: '/join-room',
        builder: (context, state) {
          return JoinRoomScreen(initialCode: state.uri.queryParameters['code']);
        },
      ),
      GoRoute(
        path: '/lan/create',
        builder: (context, state) {
          final rawGame = state.uri.queryParameters['gameId'];
          return LanCreateRoomScreen(
            initialGameType: rawGame != null ? GameType.fromId(rawGame) : null,
          );
        },
      ),
      GoRoute(
        path: '/lan/join',
        builder: (context, state) => const LanJoinRoomScreen(),
      ),
      GoRoute(
        path: '/lan/room',
        builder: (context, state) => const LanRoomScreen(),
      ),
    ],
  );
});
