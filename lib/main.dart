import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/config/firebase_bootstrap.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final localStore = createPlatformProfileStore(prefs);
  final localRepo = LocalProfileRepository(localStore);
  await localRepo.ensureActiveProfile();
  localRepo.dispose();

  final firebaseResult = AppConfig.enableFirebase
      ? await FirebaseBootstrap.initialize()
      : const FirebaseBootstrapResult(
          initialized: false,
          usingEmulator: false,
          rtdbConfigured: false,
        );

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localProfileStoreProvider.overrideWithValue(localStore),
        firebaseStatusProvider.overrideWithValue(firebaseResult),
      ],
      child: const NotebookClubApp(),
    ),
  );
}

class NotebookClubApp extends ConsumerStatefulWidget {
  const NotebookClubApp({super.key, this.allowFontFetching = true});

  final bool allowFontFetching;

  @override
  ConsumerState<NotebookClubApp> createState() => _NotebookClubAppState();
}

class _NotebookClubAppState extends ConsumerState<NotebookClubApp> {
  StreamSubscription<dynamic>? _globalPresenceSub;
  String? _boundUid;

  @override
  void dispose() {
    _globalPresenceSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    GoogleFonts.config.allowRuntimeFetching = widget.allowFontFetching;
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(appRouterProvider);
    final fb = ref.watch(firebaseStatusProvider);
    final authUser = ref.watch(authStateProvider).valueOrNull;

    if (fb.initialized && authUser != null && _boundUid != authUser.uid) {
      _boundUid = authUser.uid;
      _globalPresenceSub?.cancel();
      _globalPresenceSub =
          ref.read(multiplayerRepositoryProvider)?.bindPresence(uid: authUser.uid);
    } else if (authUser == null && _boundUid != null) {
      _boundUid = null;
      _globalPresenceSub?.cancel();
      _globalPresenceSub = null;
    }

    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: NotebookTheme.light(),
      darkTheme: NotebookTheme.dark(),
      themeMode: settings.themeMode,
      routerConfig: router,
    );
  }
}
