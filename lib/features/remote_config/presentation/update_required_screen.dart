import 'package:flutter/material.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';

/// Shown while a mandatory-update policy is valid and the installed
/// version is below the minimum supported version.
///
/// The update action is only offered when the published APK URL is a
/// valid HTTPS URL; otherwise a clear unavailable message is shown and
/// no link is attempted. This phase never downloads or installs APKs.
class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({
    super.key,
    required this.config,
    required this.onUpdatePressed,
    required this.onCheckAgain,
    this.installedVersionCode,
    this.installedVersionName,
  });

  final RemoteAppConfig config;
  final int? installedVersionCode;
  final String? installedVersionName;
  final VoidCallback onUpdatePressed;
  final VoidCallback onCheckAgain;

  String _versionLabel(String? name, int? code) {
    final n = (name == null || name.isEmpty) ? 'Unknown' : name;
    return code == null ? n : '$n (build $code)';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final updateMessage = config.updateMessage?.trim();
    final hasMessage = updateMessage != null && updateMessage.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text(AppConfig.appName)),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: SketchCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.system_update_alt_rounded,
                      size: 44,
                      color: colors.accentBlue,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Update Required',
                      textAlign: TextAlign.center,
                      style: NotebookTheme.handwritten(
                        fontSize: 28,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Installed version: '
                      '${_versionLabel(installedVersionName, installedVersionCode)}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Latest version: '
                      '${_versionLabel(config.latestVersionName, config.latestVersionCode)}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hasMessage
                          ? updateMessage
                          : 'This version is no longer supported. '
                                'Please update to keep playing.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    if (config.hasValidHttpsApkUrl)
                      InkButton(
                        label: 'Update now',
                        icon: Icons.download_rounded,
                        color: colors.accentGreen,
                        onPressed: onUpdatePressed,
                      )
                    else
                      Text(
                        'A download link is not available yet. '
                        'Please check back later or contact support.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.accentAmber,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    const SizedBox(height: 12),
                    InkButton(
                      label: 'Check again',
                      icon: Icons.refresh_rounded,
                      outlined: true,
                      color: colors.accentBlue,
                      onPressed: onCheckAgain,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
