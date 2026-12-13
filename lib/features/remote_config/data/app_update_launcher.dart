import 'package:flutter/foundation.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a published update URL outside the app (browser / Play Store).
///
/// Phase 17.5 deliberately does **not** download or install APKs; this
/// abstraction is the single handoff point a later installer phase would
/// sit behind. Implementations must never synthesize URLs and must
/// fail soft (return false) instead of throwing.
abstract interface class AppUpdateLauncher {
  Future<bool> openHttpsUrl(String url);
}

/// [AppUpdateLauncher] backed by `url_launcher` in external-application
/// mode (system browser / store app handles the handoff).
class UrlLauncherAppUpdateLauncher implements AppUpdateLauncher {
  const UrlLauncherAppUpdateLauncher();

  @override
  Future<bool> openHttpsUrl(String url) async {
    if (!RemoteAppConfig.isValidHttpsApkUrl(url)) return false;
    try {
      return await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('AppUpdateLauncher: could not open update URL: $e');
      return false;
    }
  }
}
