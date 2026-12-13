import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/sync_status_card.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notebookColors;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final user = ref.watch(authStateProvider).valueOrNull;
    final activeProfile = ref.watch(currentProfileProvider).valueOrNull;
    final bootstrap = ref.watch(profileBootstrapProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Old School Settings')),
      body: RuledPaperBackground(
        showMargin: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SketchCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Paper Theme',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.wb_sunny_outlined),
                        label: Text('Loose-Leaf'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.nights_stay_outlined),
                        label: Text('Midnight'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(Icons.brightness_auto_outlined),
                        label: Text('System'),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (v) => notifier.setThemeMode(v.first),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SketchCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Pen & Paper Sound Effects'),
                    subtitle: const Text('Subtle taps, flips, and win chimes'),
                    value: settings.soundEnabled,
                    onChanged: notifier.setSoundEnabled,
                  ),
                  Divider(height: 1, color: colors.ruledLine),
                  SwitchListTile(
                    title: const Text('Haptic Feedback / Vibration'),
                    subtitle: const Text('Tactile taps on turns and victories'),
                    value: settings.hapticsEnabled,
                    onChanged: notifier.setHapticsEnabled,
                  ),
                  Divider(height: 1, color: colors.ruledLine),
                  SwitchListTile(
                    title: const Text('Reduced Motion'),
                    subtitle: const Text(
                      'Minimize board transitions and animations',
                    ),
                    value: settings.reducedMotion,
                    onChanged: notifier.setReducedMotion,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SketchCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Account',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  if (user != null) ...[
                    Text(
                      user.isAnonymous
                          ? 'Signed in as Guest (${user.displayName ?? user.uid})'
                          : 'Signed in as ${user.email ?? user.displayName}',
                    ),
                    if (bootstrap.isPending) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.accentAmber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: colors.accentAmber),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bootstrap.message ??
                                  'Cloud profile setup is pending.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 6),
                            TextButton.icon(
                              onPressed: () => ref
                                  .read(profileBootstrapProvider.notifier)
                                  .retry(),
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('Retry Cloud Profile Setup'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (user.isAnonymous)
                          InkButton(
                            label: 'Upgrade Guest Account',
                            icon: Icons.verified_user_outlined,
                            color: colors.accentBlue,
                            onPressed: () =>
                                _openUpgradeGuestDialog(context, ref),
                          ),
                        InkButton(
                          label: 'Log Out',
                          icon: Icons.logout_rounded,
                          color: colors.accentCoral,
                          outlined: true,
                          onPressed: () async {
                            await ref
                                .read(authControllerProvider.notifier)
                                .signOut();
                            if (context.mounted) context.go('/auth');
                          },
                        ),
                      ],
                    ),
                  ] else ...[
                    Text(
                      activeProfile != null
                          ? 'Active Local Profile: ${activeProfile.username} (${activeProfile.friendCode})'
                          : 'Using offline local profile storage (no internet required).',
                    ),
                    const SizedBox(height: 12),
                    InkButton(
                      label: 'Manage Local Profiles',
                      icon: Icons.badge_outlined,
                      onPressed: () => context.go('/profile'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            const CloudSyncStatusCard(),
            const SizedBox(height: 14),
            InkButton(
              label: 'Release Notes',
              icon: Icons.description_outlined,
              expanded: true,
              onPressed: () => context.push('/updates/release-notes'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openUpgradeGuestDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final formKey = GlobalKey<FormState>();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    String? linkError;
    var submitting = false;

    final upgraded = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Upgrade Guest Account'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Link an email and password to keep your existing account ID and progress across sessions.',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: usernameCtrl,
                    maxLength: 24,
                    decoration: const InputDecoration(
                      labelText: 'Old School Handle (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email'),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (!t.contains('@') || !t.contains('.')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                    validator: (v) {
                      if ((v ?? '').length < 6) {
                        return 'Minimum 6 characters';
                      }
                      return null;
                    },
                  ),
                  if (linkError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      linkError!,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() {
                        submitting = true;
                        linkError = null;
                      });
                      final ok = await ref
                          .read(authControllerProvider.notifier)
                          .linkGuestWithEmail(
                            email: emailCtrl.text,
                            password: passwordCtrl.text,
                            username: usernameCtrl.text,
                          );
                      if (!ctx.mounted) return;
                      if (ok) {
                        Navigator.pop(ctx, true);
                      } else {
                        final err = ref.read(authControllerProvider).error;
                        setDialogState(() {
                          submitting = false;
                          linkError =
                              err?.toString() ??
                              'Could not upgrade guest account.';
                        });
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Link Account'),
            ),
          ],
        ),
      ),
    );

    emailCtrl.dispose();
    passwordCtrl.dispose();
    usernameCtrl.dispose();

    if (upgraded == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Guest account upgraded! Your account ID was preserved.',
          ),
        ),
      );
    }
  }
}
