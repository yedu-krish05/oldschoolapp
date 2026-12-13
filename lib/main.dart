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
import 'package:the_notebook_club/features/auth/presentation/verify_email_screen.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';
import 'package:the_notebook_club/features/remote_config/presentation/maintenance_screen.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';
import 'package:the_notebook_club/features/remote_config/presentation/update_required_screen.dart';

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
  String? _dismissedMaintenanceKey;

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
      ref.read(remotePolicyControllerProvider.notifier).onAppResumed();
      // Returning from the email app: pick up a just-clicked verification
      // link. Only touch the auth controller when the current session
      // actually requires verification (guests/verified/signed-out skip).
      if (ref.read(authStateProvider).valueOrNull?.requiresEmailVerification ==
          true) {
        unawaited(
          ref
              .read(authControllerProvider.notifier)
              .refreshEmailVerification(silent: true),
        );
      }
    }
  }

  String _maintenanceKey(RemoteAppConfig config) =>
      '${config.updatedAt.millisecondsSinceEpoch}:'
      '${config.maintenanceReturnAt?.millisecondsSinceEpoch}:'
      '${config.maintenanceMessage}';

  Future<void> _openUpdateUrl(BuildContext gateContext, String url) async {
    final messenger = ScaffoldMessenger.of(gateContext);
    final opened = await ref.read(appUpdateLauncherProvider).openHttpsUrl(url);
    if (!mounted || opened) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Could not open the update link. Please try again later.',
        ),
      ),
    );
  }

  /// Email-verification gate, applied only where the remote-policy gate
  /// lets the app through: maintenance and mandatory-update screens keep
  /// precedence. Fails open unless a signed-in email/password account is
  /// unverified — guests, Google sign-ins, signed-out/local-only users
  /// and still-loading auth state are unaffected.
  Widget _withVerificationGate(Widget child, bool requiresEmailVerification) {
    return requiresEmailVerification ? const VerifyEmailScreen() : child;
  }

  Widget _buildPolicyGate(
    BuildContext context,
    Widget? child,
    RemotePolicyState policy,
    bool requiresEmailVerification,
  ) {
    final safeChild = _withVerificationGate(
      child ?? const SizedBox.shrink(),
      requiresEmailVerification,
    );
    switch (policy.status) {
      case RemotePolicyStatus.maintenance:
        final config = policy.config;
        if (config == null) return safeChild;
        final key = _maintenanceKey(config);
        if (_dismissedMaintenanceKey == key) return safeChild;
        return MaintenanceScreen(
          config: config,
          onCheckAgain: () =>
              ref.read(remotePolicyControllerProvider.notifier).refresh(),
          onContinueOffline: () =>
              setState(() => _dismissedMaintenanceKey = key),
        );
      case RemotePolicyStatus.mandatoryUpdate:
        final config = policy.config;
        if (config == null) return safeChild;
        return UpdateRequiredScreen(
          config: config,
          installedVersionCode: policy.installedVersionCode,
          installedVersionName: policy.installedVersionName,
          onUpdatePressed: () => _openUpdateUrl(context, config.apkUrl),
          onCheckAgain: () =>
              ref.read(remotePolicyControllerProvider.notifier).refresh(),
        );
      case RemotePolicyStatus.loading:
      case RemotePolicyStatus.allow:
      case RemotePolicyStatus.optionalUpdate:
        return safeChild;
    }
  }

  @override
  Widget build(BuildContext context) {
    GoogleFonts.config.allowRuntimeFetching = widget.allowFontFetching;
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(appRouterProvider);
    ref.watch(profileBootstrapProvider);
    ref.watch(cloudSyncControllerProvider);
    final policy = ref.watch(remotePolicyControllerProvider);
    // Null while auth is loading or signed out: gate fails open.
    final requiresEmailVerification =
        ref.watch(authStateProvider).valueOrNull?.requiresEmailVerification ??
        false;

    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: NotebookTheme.light(),
      darkTheme: NotebookTheme.dark(),
      themeMode: settings.themeMode,
      routerConfig: router,
      builder: (context, child) =>
          _buildPolicyGate(context, child, policy, requiresEmailVerification),
    );
  }
}
