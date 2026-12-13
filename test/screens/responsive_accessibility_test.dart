import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/features/games/shared/presentation/game_library_screen.dart';
import 'package:the_notebook_club/main.dart';

void main() {
  testWidgets('Dashboard and Library adapt cleanly across mobile, tablet, and desktop viewports',
      (tester) async {
    for (final size in const [
      Size(360, 720), // Compact mobile
      Size(768, 1024), // Tablet
      Size(1280, 900), // Desktop
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(size),
          overrides: [localOnlyModeProvider.overrideWith((ref) => true)],
          child: const NotebookClubApp(allowFontFetching: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.byType(GameLibraryScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    tester.view.resetPhysicalSize();
  });
}
