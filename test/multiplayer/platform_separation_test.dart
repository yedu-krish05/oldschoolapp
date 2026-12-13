import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_host_server.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_join_room_screen.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    NotebookTheme.useGoogleFonts = false;
  });

  tearDownAll(() {
    NotebookTheme.useGoogleFonts = true;
  });

  group('Phase 14.1 Platform separation & conditional imports', () {
    test('platform-neutral default LAN port is 4567 across all entrypoints', () {
      expect(kDefaultLanPort, 4567);
      expect(LanHostServer.defaultPort, 4567);
    });

    testWidgets('LanJoinRoomScreen uses platform-neutral default port 4567',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: NotebookTheme.light(),
            home: const LanJoinRoomScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final portField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Port'),
      );
      expect(portField.controller?.text, '4567');
    });
    test('profile store platform selection chooses ResilientProfileStore on Android and PrefsProfileStore elsewhere',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // PrefsProfileStore remains the fallback store (also used directly
      // in tests); the platform factory selects it off-Android.
      final prefsStore = PrefsProfileStore(prefs);
      expect(prefsStore, isA<PrefsProfileStore>());

      final repo = LocalProfileRepository(prefsStore);
      final profile = await repo.ensureActiveProfile();
      expect(profile.username, 'Scholar');
      repo.dispose();

      // IO factory selects ResilientProfileStore on Android and PrefsProfileStore on desktop
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final androidStore = createPlatformProfileStore(prefs);
        expect(androidStore, isA<ResilientProfileStore>());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final desktopStore = createPlatformProfileStore(prefs);
        expect(desktopStore, isA<PrefsProfileStore>());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('platform-neutral String bindAddress works on IO host and preserves identity checks',
        () async {
      SharedPreferences.setMockInitialValues({});
      final hostPrefs = await SharedPreferences.getInstance();
      final hostCtrl = LanSessionController(
        clientFactory: () => LanClient(autoReconnect: false),
        prefs: hostPrefs,
      );
      addTearDown(hostCtrl.dispose);

      final snap = await hostCtrl.createAndHostRoom(
        gameType: GameType.ticTacToe,
        hostUsername: 'Alice',
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = hostCtrl.state.port!;
      expect(port, greaterThan(0));

      // Guest cannot impersonate the host seat over WebSocket
      final intruder = LanClient(autoReconnect: false);
      addTearDown(intruder.dispose);
      await expectLater(
        intruder.connectAndJoin(
          host: '127.0.0.1',
          port: port,
          roomCode: snap.roomCode,
          username: 'Alice',
          playerId: snap.hostPlayerId,
          clientToken: 'forged-token',
        ),
        throwsA(
          isA<LanClientException>().having((e) => e.code, 'code', 'not_authorized'),
        ),
      );

      // Legitimate guest joins normally
      final guest = LanClient(autoReconnect: false);
      addTearDown(guest.dispose);
      final joined = await guest.connectAndJoin(
        host: '127.0.0.1',
        port: port,
        roomCode: snap.roomCode,
        username: 'Bob',
        playerId: 'guest-p14',
        clientToken: 'guest-secret-p14',
      );
      expect(joined.players.length, 2);
      expect(joined.players['guest-p14']?.seatIndex, 1);
    });
  });
}
