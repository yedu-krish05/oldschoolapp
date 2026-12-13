import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

class CloudSyncStatusCard extends ConsumerWidget {
  const CloudSyncStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fb = ref.watch(firebaseStatusProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final syncState = ref.watch(cloudSyncControllerProvider);
    final colors = context.notebookColors;

    if (!fb.initialized) {
      return SketchCard(
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, color: colors.inkMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Local-Only Storage',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Firebase cloud backup is disabled. Matches and profiles stay saved on this device.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (user == null) {
      return SketchCard(
        child: Row(
          children: [
            Icon(Icons.cloud_queue_rounded, color: colors.accentBlue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cloud Sync Inactive',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    syncState.pendingCount > 0
                        ? '${syncState.pendingCount} local change(s) queued. Sign in to sync to your cloud account.'
                        : 'Sign in with a cloud account to back up profiles, matches, and achievements.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final (label, icon, accent) = switch (syncState.status) {
      SyncStatus.synced => ('Synced', Icons.cloud_done_rounded, colors.accentGreen),
      SyncStatus.syncing => ('Syncing...', Icons.sync_rounded, colors.accentBlue),
      SyncStatus.pendingChanges => (
          'Pending changes (${syncState.pendingCount})',
          Icons.cloud_upload_outlined,
          colors.accentAmber,
        ),
      SyncStatus.offline => ('Offline', Icons.cloud_off_rounded, colors.inkMuted),
      SyncStatus.failed => (
          'Sync failed',
          Icons.error_outline_rounded,
          colors.accentCoral,
        ),
      SyncStatus.disabled => ('Disabled', Icons.cloud_off_rounded, colors.inkMuted),
      SyncStatus.idle => ('Ready to sync', Icons.cloud_outlined, colors.accentBlue),
    };

    final lastSyncText = syncState.lastSyncedAt != null
        ? 'Last synced ${DateFormat.jm().format(syncState.lastSyncedAt!)}'
        : null;

    return SketchCard(
      borderColor: accent.withValues(alpha: 0.65),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                NotebookBadge(label: label, icon: icon, color: accent),
                OutlinedButton.icon(
                  onPressed: syncState.status == SyncStatus.syncing
                      ? null
                      : () => ref
                          .read(cloudSyncControllerProvider.notifier)
                          .syncNow(ignoreBackoff: true),
                  icon: syncState.status == SyncStatus.syncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 17),
                  label: const Text('Sync Now'),
                ),
              ],
            ),
          ),
          if (syncState.errorMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              syncState.errorMessage!,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.accentCoral),
            ),
          ] else if (lastSyncText != null) ...[
            const SizedBox(height: 6),
            Text(lastSyncText, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
