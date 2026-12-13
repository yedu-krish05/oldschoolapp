import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/leaderboards/data/leaderboard_repository.dart';
import 'package:the_notebook_club/features/leaderboards/presentation/leaderboards_screen.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';
import 'package:the_notebook_club/features/social/presentation/social_screen.dart';

class _MockSocialRepo extends Mock implements SocialRepository {}

class _MockLeaderboardRepo extends Mock implements LeaderboardRepository {}

void main() {
  testWidgets('SocialScreen renders friends, incoming/outgoing requests, and blocked controls',
      (tester) async {
    final mockSocial = _MockSocialRepo();
    const me = AppUser(uid: 'u1', email: 'me@test.com', displayName: 'Me');
    const friend = PlayerProfile(
      uid: 'u2',
      username: 'StudyBuddy',
      friendCode: 'NB-BUDDY1',
      online: true,
      level: 3,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(me)),
          socialRepositoryProvider.overrideWithValue(mockSocial),
          friendsListProvider.overrideWith((ref) => Stream.value([friend])),
          incomingFriendRequestsProvider.overrideWith(
            (ref) => Stream.value(const [
              FriendRequestItem(
                id: 'r1',
                fromUid: 'u3',
                toUid: 'u1',
                fromUsername: 'Rival',
                toUsername: 'Me',
                status: 'pending',
              ),
            ]),
          ),
          outgoingFriendRequestsProvider.overrideWith(
            (ref) => Stream.value(const [
              FriendRequestItem(
                id: 'r2',
                fromUid: 'u1',
                toUid: 'u4',
                fromUsername: 'Me',
                toUsername: 'InvitedPal',
                status: 'pending',
              ),
            ]),
          ),
          notificationsProvider.overrideWith((ref) => Stream.value(const [])),
          currentPrivateDataProvider.overrideWith(
            (ref) => Stream.value({
              'blockedUids': ['u99'],
            }),
          ),
        ],
        child: MaterialApp(
          theme: NotebookTheme.light(),
          home: const SocialScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('StudyBuddy'), findsOneWidget);
    expect(find.text('Online • Lvl 3'), findsOneWidget);
    expect(find.text('Challenge'), findsOneWidget);

    await tester.tap(find.text('Requests (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Rival'), findsOneWidget);
    expect(find.text('Pending: InvitedPal'), findsOneWidget);

    await tester.tap(find.text('Find & Invites'));
    await tester.pumpAndSettle();
    expect(find.text('Blocked Players'), findsOneWidget);
    expect(find.text('Unblock'), findsOneWidget);
  });

  testWidgets('LeaderboardsScreen filters Global vs Friends and displays entries',
      (tester) async {
    final mockLb = _MockLeaderboardRepo();
    const entries = [
      LeaderboardEntry(
        uid: 'u1',
        username: 'Alpha',
        avatarId: 'pen',
        gameType: 'overall',
        xp: 450,
        level: 3,
        wins: 7,
        losses: 2,
        draws: 1,
        gamesPlayed: 10,
        winRate: 70,
      ),
      LeaderboardEntry(
        uid: 'u9',
        username: 'Stranger',
        avatarId: 'owl',
        gameType: 'overall',
        xp: 300,
        level: 2,
        wins: 4,
        losses: 4,
        draws: 0,
        gamesPlayed: 8,
        winRate: 50,
      ),
    ];

    when(() => mockLb.watchTopEntries(gameType: any(named: 'gameType')))
        .thenAnswer((_) => Stream.value(entries));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
            (ref) => Stream.value(const AppUser(uid: 'u1')),
          ),
          leaderboardRepositoryProvider.overrideWithValue(mockLb),
          friendsListProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: NotebookTheme.light(),
          home: const LeaderboardsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Stranger'), findsOneWidget);

    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Stranger'), findsNothing);
  });
}
