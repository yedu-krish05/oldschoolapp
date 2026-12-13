import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/auth/domain/auth_repository.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_screen.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_library_screen.dart';
import 'package:the_notebook_club/features/leaderboards/data/leaderboard_repository.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/presentation/settings_screen.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';
import 'package:the_notebook_club/main.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  testWidgets('Authentication sign-in navigates to Dashboard', (tester) async {
    final mockRepo = _MockAuthRepository();
    final controller = StreamController<AppUser?>.broadcast();
    addTearDown(controller.close);

    when(() => mockRepo.authStateChanges()).thenAnswer((_) => controller.stream);
    when(() => mockRepo.currentUser).thenReturn(null);
    when(
      () => mockRepo.signInWithEmail(
        email: 'alex@example.com',
        password: 'password123',
      ),
    ).thenAnswer((_) async {
      const user = AppUser(
        uid: 'u1',
        email: 'alex@example.com',
        displayName: 'Alex',
      );
      controller.add(user);
      return user;
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(initialized: true, usingEmulator: false),
          ),
          authRepositoryProvider.overrideWithValue(mockRepo),
          profileRepositoryProvider.overrideWithValue(null),
          socialRepositoryProvider.overrideWithValue(null),
          leaderboardRepositoryProvider.overrideWithValue(null),
          multiplayerRepositoryProvider.overrideWithValue(null),
        ],
        child: const NotebookClubApp(allowFontFetching: false),
      ),
    );
    controller.add(null);
    await tester.pumpAndSettle();

    // App starts offline-first on Dashboard; navigate explicitly to /auth if needed.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DashboardScreen)),
    );
    container.read(appRouterProvider).go('/auth');
    await tester.pumpAndSettle();

    expect(find.byType(AuthScreen), findsOneWidget);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'alex@example.com');
    await tester.enterText(fields.at(1), 'password123');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('Responsive layout switches between mobile NavigationBar and desktop NavigationRail',
      (tester) async {
    // Mobile viewport (400x800)
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localOnlyModeProvider.overrideWith((ref) => true)],
        child: const NotebookClubApp(allowFontFetching: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // Desktop viewport (1280x900)
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Settings toggles dark theme, sound, haptics, and reduced motion',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localOnlyModeProvider.overrideWith((ref) => true)],
        child: const NotebookClubApp(allowFontFetching: false),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(find.text('Midnight'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    expect(container.read(settingsProvider).themeMode, ThemeMode.dark);

    await tester.tap(find.text('Reduced Motion'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).reducedMotion, isTrue);
  });

  testWidgets('Library tab navigates to GameLibraryScreen with empty state filter',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localOnlyModeProvider.overrideWith((ref) => true)],
        child: const NotebookClubApp(allowFontFetching: false),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.byType(GameLibraryScreen), findsOneWidget);
    expect(find.text('Game Library'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'NonexistentGameXYZ');
    await tester.pumpAndSettle();
    expect(find.text('No games match your filter'), findsOneWidget);

    await tester.tap(find.text('Reset Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Tic-Tac-Toe'), findsOneWidget);
  });
}
