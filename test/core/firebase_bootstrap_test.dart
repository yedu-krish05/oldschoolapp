import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 17.7 Firebase initialization (device-free)', () {
    test('AppConfig defaults keep Firebase opt-in and emulator off', () {
      // No --dart-define flags in the test harness: production defaults
      // must stay offline-first (Spark-safe) until explicitly enabled.
      expect(AppConfig.enableFirebase, isFalse);
      expect(AppConfig.useFirebaseEmulator, isFalse);
      expect(AppConfig.useCloudFunctions, isFalse);
      expect(AppConfig.emulatorHost, 'localhost');
      expect(AppConfig.functionsRegion, 'us-central1');
      expect(AppConfig.databaseUrlOverride, '');
    });

    test('initialize() fails safe without platform channels', () async {
      final previous = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = previous);

      // No Firebase app or method channels exist in the test VM, so real
      // initialization must land in the catch path: never throw, report
      // uninitialized, and keep every provider on its local fallback.
      final result = await FirebaseBootstrap.initialize();
      expect(result.initialized, isFalse);
      expect(result.usingEmulator, isFalse);
      expect(result.rtdbConfigured, isFalse);
      expect(result.errorMessage, contains('Firebase initialization failed'));
    });
  });
}
