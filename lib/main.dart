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
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final localStore = createPlatformProfileStore(prefs);
  final localRepo = LocalProfileRepository(
    localStore,
    enableCloudSyncQueue: AppConfig.enableFirebase,
  );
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

class _NotebookClubAppState extends ConsumerState<NotebookClubApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(cloudSyncControllerProvider.notifier).onConnectivityRestored();
    }
  }

  @override
  Widget build(BuildContext context) {
    GoogleFonts.config.allowRuntimeFetching = widget.allowFontFetching;
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(appRouterProvider);
    ref.watch(profileBootstrapProvider);
    ref.watch(cloudSyncControllerProvider);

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
