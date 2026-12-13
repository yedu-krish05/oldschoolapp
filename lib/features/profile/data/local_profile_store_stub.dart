import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store_contract.dart';

/// Web-safe profile store factory using [PrefsProfileStore] without importing
/// `package:sqflite`.
LocalProfileStore createPlatformProfileStore(SharedPreferences? prefs) {
  return PrefsProfileStore(prefs);
}
