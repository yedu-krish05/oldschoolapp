import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/dashboard/presentation/dashboard_screen.dart';
import 'package:the_notebook_club/main.dart';

void main() {
  testWidgets('Offline-first app boots directly to Dashboard without Firebase',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: NotebookClubApp(allowFontFetching: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DashboardScreen), findsOneWidget);
    final verticalScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Tic-Tac-Toe'),
      200,
      scrollable: verticalScroll,
    );
    expect(find.text('Tic-Tac-Toe'), findsOneWidget);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Dots & Boxes'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Name Place Animal Thing'),
      200,
      scrollable: verticalScroll,
    );
    expect(find.text('Hangman'), findsOneWidget);
    expect(find.text('Name Place Animal Thing'), findsOneWidget);
    expect(find.text('Battleship'), findsAtLeastNWidgets(1));
  });

  testWidgets('Dashboard search filters games cleanly', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: NotebookClubApp(allowFontFetching: false),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Hangman');
    await tester.pumpAndSettle();
    expect(find.text('1 of 6'), findsOneWidget);
  });
}
