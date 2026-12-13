import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/firebase_options.dart';

class FirebaseBootstrapResult {
  const FirebaseBootstrapResult({
    required this.initialized,
    required this.usingEmulator,
    this.rtdbConfigured = true,
    this.errorMessage,
  });

  final bool initialized;
  final bool usingEmulator;
  final bool rtdbConfigured;
  final String? errorMessage;
}

class FirebaseBootstrap {
  const FirebaseBootstrap._();

  /// Firebase (Auth + Firestore sync) is Android-only. Flutter Web remains
  /// fully supported for gameplay/LAN-joining, but Firebase must never
  /// initialize in a browser, even with ENABLE_FIREBASE=true. Returning
  /// `initialized: false` keeps every Firebase provider unconfigured and
  /// the app on its local/offline paths.
  @visibleForTesting
  static bool isFirebaseSupportedOnPlatform(bool isWeb) => !isWeb;

  static Future<FirebaseBootstrapResult> initialize() async {
    if (!isFirebaseSupportedOnPlatform(kIsWeb)) {
      return const FirebaseBootstrapResult(
        initialized: false,
        usingEmulator: false,
        rtdbConfigured: false,
      );
    }
    try {
      final base = DefaultFirebaseOptions.currentPlatform;
      final effectiveDbUrl =
          (base.databaseURL != null && base.databaseURL!.isNotEmpty)
          ? base.databaseURL
          : AppConfig.databaseUrlOverride.isNotEmpty
          ? AppConfig.databaseUrlOverride
          : AppConfig.useFirebaseEmulator
          ? 'https://${base.projectId}-default-rtdb.firebaseio.com'
          : null;

      final options = effectiveDbUrl == base.databaseURL
          ? base
          : FirebaseOptions(
              apiKey: base.apiKey,
              appId: base.appId,
              messagingSenderId: base.messagingSenderId,
              projectId: base.projectId,
              authDomain: base.authDomain,
              databaseURL: effectiveDbUrl,
              storageBucket: base.storageBucket,
              measurementId: base.measurementId,
            );

      await Firebase.initializeApp(options: options);

      if (AppConfig.useFirebaseEmulator) {
        final host = AppConfig.emulatorHost;
        await FirebaseAuth.instance.useAuthEmulator(host, 9099);
        FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
        FirebaseDatabase.instance.useDatabaseEmulator(host, 9000);
        FirebaseFunctions.instanceFor(
          region: AppConfig.functionsRegion,
        ).useFunctionsEmulator(host, 5001);
        await FirebaseStorage.instance.useStorageEmulator(host, 9199);

        return const FirebaseBootstrapResult(
          initialized: true,
          usingEmulator: true,
          rtdbConfigured: true,
        );
      }

      // Activate App Check in live mode when configured (Android-only;
      // web already returned above).
      await FirebaseAppCheck.instance.activate(
        androidProvider: kDebugMode
            ? AndroidProvider.debug
            : AndroidProvider.playIntegrity,
      );

      return FirebaseBootstrapResult(
        initialized: true,
        usingEmulator: false,
        rtdbConfigured: effectiveDbUrl != null && effectiveDbUrl.isNotEmpty,
      );
    } catch (e) {
      return FirebaseBootstrapResult(
        initialized: false,
        usingEmulator: AppConfig.useFirebaseEmulator,
        rtdbConfigured: false,
        errorMessage: 'Firebase initialization failed: $e',
      );
    }
  }
}
