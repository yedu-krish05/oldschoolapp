import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/firebase_options.dart';

void main() {
  group('Android-only Firebase configuration', () {
    test('Firebase bootstrap is supported only on non-web platforms', () {
      expect(FirebaseBootstrap.isFirebaseSupportedOnPlatform(true), isFalse);
      expect(FirebaseBootstrap.isFirebaseSupportedOnPlatform(false), isTrue);
    });

    test('Android Firebase options target old-school-games-8177e', () {
      // Flutter test runs with kIsWeb=false and an Android target platform
      // by default, so currentPlatform resolves to the Android options.
      expect(kIsWeb, isFalse);
      expect(
        DefaultFirebaseOptions.android.projectId,
        'old-school-games-8177e',
      );
      expect(
        DefaultFirebaseOptions.currentPlatform.projectId,
        'old-school-games-8177e',
      );
    });

    test('Stale Web Firebase options block is removed', () {
      final source = File('lib/firebase_options.dart').readAsStringSync();
      expect(source, isNot(contains('static const FirebaseOptions web')));
      expect(source, isNot(contains("'notetraker-8837d'")));
      expect(source, contains("projectId: 'old-school-games-8177e'"));
    });

    test('Firebase remains disabled by default', () {
      // Compile-time default (no dart-define in tests).
      expect(AppConfig.enableFirebase, isFalse);
    });

    test('firebase.json registers Android only for FlutterFire', () {
      final firebaseJson = File('firebase.json').readAsStringSync();
      expect(firebaseJson, contains('"old-school-games-8177e"'));
      expect(firebaseJson, contains('"android"'));
      // No Web platform registration remains in the dart configurations.
      expect(firebaseJson, isNot(contains('"web":"1:')));
    });
  });
}
