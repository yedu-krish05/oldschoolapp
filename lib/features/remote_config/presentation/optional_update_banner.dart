import 'package:flutter/material.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';

/// Non-blocking banner for optional updates, shown on the Home screen
/// while the installed version is supported but outdated.
///
/// The Update action is only offered with a valid HTTPS APK URL;
/// dismissal is session-scoped (owned by the host screen's state).
class OptionalUpdateBanner extends StatelessWidget {
  const OptionalUpdateBanner({
    super.key,
    required this.config,
    required this.onUpdatePressed,
    required this.onDismiss,
  });

  final RemoteAppConfig config;
  final VoidCallback onUpdatePressed;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final updateMessage = config.updateMessage?.trim();
    final hasMessage = updateMessage != null && updateMessage.isNotEmpty;

    return SketchCard(
      borderColor: colors.accentBlue.withValues(alpha: 0.65),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(Icons.system_update_rounded, color: colors.accentBlue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Version ${config.latestVersionName} is available',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  hasMessage
                      ? updateMessage
                      : 'New features and fixes are ready to install.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (config.hasValidHttpsApkUrl)
            TextButton(onPressed: onUpdatePressed, child: const Text('Update')),
          IconButton(
            tooltip: 'Dismiss update notification',
            onPressed: onDismiss,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}
