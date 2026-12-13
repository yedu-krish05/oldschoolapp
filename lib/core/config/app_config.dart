/// Global application configuration driven by compile-time `--dart-define`
/// flags so both local Firebase Emulator Suite and live Firebase projects
/// can be targeted without hardcoding secrets.
class AppConfig {
  const AppConfig._();

  static const String appName = 'The Notebook Club';
  static const String appTagline = 'Classic pen-and-paper games, reimagined.';

  /// Firebase cloud integration is strictly opt-in (`--dart-define=ENABLE_FIREBASE=true`).
  /// By default the app runs offline-first with local SQLite profiles.
  static const bool enableFirebase = bool.fromEnvironment(
    'ENABLE_FIREBASE',
    defaultValue: false,
  );

  /// Enable local Firebase Emulator Suite with:
  /// `--dart-define=USE_FIREBASE_EMULATOR=true`
  static const bool useFirebaseEmulator = bool.fromEnvironment(
    'USE_FIREBASE_EMULATOR',
    defaultValue: false,
  );

  /// Host for Firebase Emulator Suite (use `10.0.2.2` on Android emulator).
  static const String emulatorHost = String.fromEnvironment(
    'FIREBASE_EMULATOR_HOST',
    defaultValue: 'localhost',
  );

  /// Optional Web ReCaptcha v3 / Enterprise site key for Firebase App Check.
  static const String appCheckWebRecaptchaKey = String.fromEnvironment(
    'APP_CHECK_WEB_KEY',
    defaultValue: '',
  );

  /// Enable Cloud Functions + RTDB backend (requires Blaze plan or Emulator Suite).
  /// Defaults to `true` when `USE_FIREBASE_EMULATOR=true`, otherwise `false`
  /// so the app runs on the Firebase Spark (free) plan via Cloud Firestore.
  static const bool useCloudFunctions = bool.fromEnvironment(
    'USE_CLOUD_FUNCTIONS',
    defaultValue: useFirebaseEmulator,
  );

  /// Cloud Functions region.
  static const String functionsRegion = String.fromEnvironment(
    'FIREBASE_FUNCTIONS_REGION',
    defaultValue: 'us-central1',
  );

  /// Optional Realtime Database URL override when not yet baked into
  /// `firebase_options.dart` (e.g. before creating an RTDB instance).
  static const String databaseUrlOverride = String.fromEnvironment(
    'FIREBASE_DATABASE_URL',
    defaultValue: '',
  );

  /// Room expiration window in minutes.
  static const int roomExpiryMinutes = 60;
}
