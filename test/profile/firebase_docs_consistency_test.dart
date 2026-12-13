import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 16.5 Firebase documentation consistency', () {
    late String firebaseSetup;
    late String readme;

    setUpAll(() {
      firebaseSetup = File('FIREBASE_SETUP.md').readAsStringSync();
      readme = File('README.md').readAsStringSync();
    });

    test(
      'FIREBASE_SETUP documents the opt-in Spark architecture accurately',
      () {
        // Opt-in flags.
        expect(firebaseSetup, contains('--dart-define=ENABLE_FIREBASE=true'));
        expect(firebaseSetup, contains('USE_CLOUD_FUNCTIONS'));
        // Firebase is Android-only; no Web App Check key anymore.
        expect(firebaseSetup, contains('Android-only'));
        expect(firebaseSetup, isNot(contains('APP_CHECK_WEB_KEY')));

        // Owner-scoped Firestore layout and rules deployment.
        expect(firebaseSetup, contains('users/{uid}'));
        expect(
          firebaseSetup,
          contains('firebase deploy --only firestore:rules'),
        );

        // Offline queue persistence (SQLite primary, SharedPreferences fallback).
        expect(firebaseSetup, contains('sync_queue'));
        expect(firebaseSetup, contains('SharedPreferences fallback queue'));

        // Phase 17.1 remote management is documented as pending deployment.
        expect(firebaseSetup, contains('appConfig/remote'));
        expect(firebaseSetup, contains('PENDING DEPLOYMENT'));

        // Stubbed Blaze/Storage features are documented as such.
        expect(firebaseSetup, contains('UnsupportedError'));
      },
    );

    test(
      'FIREBASE_SETUP no longer prescribes Blaze/RTDB multiplayer setup',
      () {
        expect(
          firebaseSetup,
          isNot(contains('firebase deploy --only functions')),
        );
        expect(firebaseSetup, isNot(contains('Create RTDB instance')));
        expect(firebaseSetup, isNot(contains('Locked mode')));
      },
    );

    test(
      'README documents Firebase-disabled default and Spark sync opt-in',
      () {
        expect(readme, contains('ENABLE_FIREBASE=false'));
        expect(readme, contains('--dart-define=ENABLE_FIREBASE=true'));
        expect(readme, contains('sync_queue'));
        expect(readme, contains('CloudSyncStatusCard'));
        expect(readme, contains('FIREBASE_SETUP.md'));
      },
    );
  });
}
