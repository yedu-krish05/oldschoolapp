import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notebookColors;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final user = ref.watch(authStateProvider).valueOrNull;
    final activeProfile = ref.watch(currentProfileProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Notebook Settings')),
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
                    subtitle: const Text('Minimize board transitions and animations'),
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
                    const SizedBox(height: 12),
                    InkButton(
                      label: 'Log Out',
                      icon: Icons.logout_rounded,
                      color: colors.accentCoral,
                      outlined: true,
                      onPressed: () async {
                        await ref.read(authControllerProvider.notifier).signOut();
                        if (context.mounted) context.go('/auth');
                      },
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
          ],
        ),
      ),
    );
  }
}
