import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';

/// Shown while a valid remote maintenance policy is active.
///
/// Local/offline functionality remains reachable via
/// [onContinueOffline] (the gate dismisses for this configuration);
/// online sync continues to fail soft in the background by design.
class MaintenanceScreen extends StatelessWidget {
  const MaintenanceScreen({
    super.key,
    required this.config,
    required this.onCheckAgain,
    required this.onContinueOffline,
  });

  final RemoteAppConfig config;
  final VoidCallback onCheckAgain;
  final VoidCallback onContinueOffline;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final returnAt = config.maintenanceReturnAt;
    final message = config.maintenanceMessage.trim().isEmpty
        ? 'We are performing scheduled maintenance. Please check back soon.'
        : config.maintenanceMessage;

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
                      Icons.construction_rounded,
                      size: 44,
                      color: colors.accentAmber,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Scheduled Maintenance',
                      textAlign: TextAlign.center,
                      style: NotebookTheme.handwritten(
                        fontSize: 28,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (returnAt != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Expected back by '
                        '${DateFormat('MMM d, yyyy • h:mm a').format(returnAt.toLocal())}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      'The online service is temporarily unavailable. '
                      'Local games and LAN multiplayer still work offline.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        InkButton(
                          label: 'Check again',
                          icon: Icons.refresh_rounded,
                          color: colors.accentGreen,
                          onPressed: onCheckAgain,
                        ),
                        InkButton(
                          label: 'Continue offline',
                          icon: Icons.wifi_off_rounded,
                          outlined: true,
                          color: colors.accentBlue,
                          onPressed: onContinueOffline,
                        ),
                      ],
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
