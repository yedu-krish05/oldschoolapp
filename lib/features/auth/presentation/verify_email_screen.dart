import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';

/// Shown (via the app-level builder gate in `main.dart`) while a
/// signed-in email/password account still needs email verification.
/// Guests, Google sign-ins, and signed-out/local-only users never see
/// this screen. Refreshing or resending never destroys the account;
/// signing out is always available.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  static const _resendCooldownSeconds = 60;

  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _resending = false;
  bool _checking = false;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = _resendCooldownSeconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _cooldownSeconds--;
        if (_cooldownSeconds <= 0) {
          _cooldownSeconds = 0;
          timer.cancel();
        }
      });
    });
  }

  String get _cooldownLabel {
    final minutes = _cooldownSeconds ~/ 60;
    final seconds = (_cooldownSeconds % 60).toString().padLeft(2, '0');
    return 'Resend in $minutes:$seconds';
  }

  Future<void> _resend() async {
    if (_resending || _cooldownSeconds > 0) return;
    setState(() => _resending = true);
    final ok = await ref
        .read(authControllerProvider.notifier)
        .sendEmailVerification();
    if (!mounted) return;
    setState(() => _resending = false);
    if (ok) {
      _startCooldown();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Verification email sent! Check your inbox — and your spam folder too.',
          ),
        ),
      );
    }
  }

  Future<void> _checkAgain() async {
    if (_checking) return;
    setState(() => _checking = true);
    final ok = await ref
        .read(authControllerProvider.notifier)
        .refreshEmailVerification();
    if (!mounted) return;
    setState(() => _checking = false);
    if (!ok) {
      // Still unverified (or the reload failed; the controller error, if
      // any, is shown inline below).
      final hasError = ref.read(authControllerProvider).hasError;
      if (!hasError) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Not verified yet. Open the link in your email, then try again.',
            ),
          ),
        );
      }
    }
    // On success the refreshed auth state lifts this gate automatically.
  }

  Future<void> _signOut() async {
    await ref.read(authControllerProvider.notifier).signOut();
    // This screen is rendered by MaterialApp's builder, above the
    // Navigator, so GoRouter.of(context) cannot find the router.
    // Navigate via the provider-held instance instead (also safe
    // after sign-out unmounts this screen).
    ref.read(appRouterProvider).go('/auth');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final user = ref.watch(authStateProvider).valueOrNull;
    final authAction = ref.watch(authControllerProvider);
    final email = user?.email ?? 'your email address';
    final cooldownActive = _cooldownSeconds > 0;

    return Scaffold(
      body: RuledPaperBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SketchCard(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.accentBlue.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.borderSketch,
                                width: 1.8,
                              ),
                            ),
                            child: Icon(
                              Icons.mark_email_unread_outlined,
                              size: 36,
                              color: colors.accentBlue,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Verify Your Email',
                        textAlign: TextAlign.center,
                        style: NotebookTheme.handwritten(
                          fontSize: 32,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'We sent a verification link to $email. '
                        'Open it to finish setting up your account.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "Don't see it? Check your spam or junk folder — "
                        'the email can land there.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 20),
                      if (authAction.hasError)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            authAction.error.toString(),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.accentCoral,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      InkButton(
                        label: "I've Verified — Check Again",
                        icon: Icons.verified_outlined,
                        color: colors.accentGreen,
                        expanded: true,
                        loading: _checking,
                        onPressed: _checking ? null : _checkAgain,
                      ),
                      const SizedBox(height: 10),
                      InkButton(
                        label: cooldownActive
                            ? _cooldownLabel
                            : 'Resend Verification Email',
                        icon: Icons.send_outlined,
                        outlined: true,
                        expanded: true,
                        loading: _resending,
                        onPressed: (_resending || cooldownActive)
                            ? null
                            : _resend,
                      ),
                      const SizedBox(height: 10),
                      InkButton(
                        label: 'Sign Out',
                        icon: Icons.logout_rounded,
                        outlined: true,
                        color: colors.accentCoral,
                        expanded: true,
                        onPressed: _signOut,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Your account and progress are saved — sign back '
                        'in any time to pick up where you left off.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
