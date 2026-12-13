import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _isRegister = false;
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _usernameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final ctrl = ref.read(authControllerProvider.notifier);
    final ok = _isRegister
        ? await ctrl.registerWithEmail(
            email: _emailCtrl.text,
            password: _passwordCtrl.text,
            username: _usernameCtrl.text,
          )
        : await ctrl.signInWithEmail(_emailCtrl.text, _passwordCtrl.text);

    if (ok && mounted) {
      ref.read(localOnlyModeProvider.notifier).state = false;
      context.go('/home');
    }
  }

  Future<void> _showForgotPassword() async {
    final resetCtrl = TextEditingController(text: _emailCtrl.text);
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Password'),
        content: TextField(
          controller: resetCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Account Email',
            hintText: 'scholar@example.com',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await ref
                  .read(authControllerProvider.notifier)
                  .sendPasswordReset(resetCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx, ok);
            },
            child: const Text('Send Reset Link'),
          ),
        ],
      ),
    );
    resetCtrl.dispose();
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password reset email sent!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final fb = ref.watch(firebaseStatusProvider);
    final authAction = ref.watch(authControllerProvider);
    final isLoading = authAction.isLoading;

    return Scaffold(
      body: RuledPaperBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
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
                            border: Border.all(color: colors.borderSketch, width: 1.8),
                          ),
                          child: Icon(
                            Icons.menu_book_rounded,
                            size: 36,
                            color: colors.accentBlue,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      AppConfig.appName,
                      textAlign: TextAlign.center,
                      style: NotebookTheme.handwritten(
                        fontSize: 38,
                        color: colors.ink,
                      ),
                    ),
                    Text(
                      AppConfig.appTagline,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 20),
                    if (!fb.initialized)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: SketchCard(
                          backgroundColor: colors.accentAmber.withValues(alpha: 0.12),
                          borderColor: colors.accentAmber,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.info_outline_rounded,
                                      color: colors.accentAmber),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Firebase Configuration Needed for Online Mode',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: colors.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                fb.errorMessage ??
                                    'Configure Firebase or run with the Firebase Emulator Suite to enable accounts & online multiplayer.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 12),
                              InkButton(
                                label: 'Play Local & AI Games Now',
                                icon: Icons.play_arrow_rounded,
                                color: colors.accentGreen,
                                expanded: true,
                                onPressed: () {
                                  ref.read(localOnlyModeProvider.notifier).state =
                                      true;
                                  context.go('/home');
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (fb.usingEmulator)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Center(
                          child: NotebookBadge(
                            label: 'Connected to Firebase Emulator Suite',
                            icon: Icons.dns_rounded,
                          ),
                        ),
                      ),
                    SketchCard(
                      padding: const EdgeInsets.all(22),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(value: false, label: Text('Sign In')),
                                ButtonSegment(value: true, label: Text('Register')),
                              ],
                              selected: {_isRegister},
                              onSelectionChanged: (val) {
                                setState(() => _isRegister = val.first);
                              },
                            ),
                            const SizedBox(height: 18),
                            if (_isRegister) ...[
                              TextFormField(
                                controller: _usernameCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Old School Handle',
                                  prefixIcon: Icon(Icons.badge_outlined),
                                ),
                                validator: (v) {
                                  if (!_isRegister) return null;
                                  final t = v?.trim() ?? '';
                                  if (t.length < 2 || t.length > 24) {
                                    return 'Enter 2–24 characters';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (v) {
                                final t = v?.trim() ?? '';
                                if (!t.contains('@') || !t.contains('.')) {
                                  return 'Enter a valid email address';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _passwordCtrl,
                              obscureText: _obscurePassword,
                              onFieldSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                ),
                              ),
                              validator: (v) {
                                if ((v ?? '').length < 6) {
                                  return 'Minimum 6 characters';
                                }
                                return null;
                              },
                            ),
                            if (!_isRegister)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: fb.initialized && !isLoading
                                      ? _showForgotPassword
                                      : null,
                                  child: const Text('Forgot password?'),
                                ),
                              )
                            else
                              const SizedBox(height: 14),
                            if (authAction.hasError)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  authAction.error.toString(),
                                  style: TextStyle(
                                    color: colors.accentCoral,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            InkButton(
                              label: _isRegister ? 'Create Account' : 'Sign In',
                              icon: _isRegister
                                  ? Icons.person_add_alt_1_rounded
                                  : Icons.login_rounded,
                              loading: isLoading,
                              expanded: true,
                              onPressed: fb.initialized ? _submit : null,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: Divider(color: colors.ruledLine)),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  child: Text(
                                    'or',
                                    style: TextStyle(color: colors.inkMuted),
                                  ),
                                ),
                                Expanded(child: Divider(color: colors.ruledLine)),
                              ],
                            ),
                            const SizedBox(height: 12),
                            InkButton(
                              label: 'Continue with Google',
                              icon: Icons.g_mobiledata_rounded,
                              outlined: true,
                              expanded: true,
                              onPressed: fb.initialized && !isLoading
                                  ? () async {
                                      final ok = await ref
                                          .read(authControllerProvider.notifier)
                                          .signInWithGoogle();
                                      if (ok && context.mounted) {
                                        ref
                                            .read(localOnlyModeProvider.notifier)
                                            .state = false;
                                        context.go('/home');
                                      }
                                    }
                                  : null,
                            ),
                            const SizedBox(height: 10),
                            InkButton(
                              label: 'Continue as Guest',
                              icon: Icons.person_outline_rounded,
                              outlined: true,
                              color: colors.accentPurple,
                              expanded: true,
                              onPressed: fb.initialized && !isLoading
                                  ? () async {
                                      final ok = await ref
                                          .read(authControllerProvider.notifier)
                                          .signInAsGuest();
                                      if (ok && context.mounted) {
                                        ref
                                            .read(localOnlyModeProvider.notifier)
                                            .state = false;
                                        context.go('/home');
                                      }
                                    }
                                  : null,
                            ),
                            if (fb.initialized) ...[
                              const SizedBox(height: 10),
                              TextButton.icon(
                                onPressed: () {
                                  ref.read(localOnlyModeProvider.notifier).state =
                                      true;
                                  context.go('/home');
                                },
                                icon: const Icon(Icons.offline_bolt_outlined, size: 18),
                                label: const Text('Play Local / Pass & Play Without Account'),
                              ),
                            ],
                          ],
                        ),
                      ),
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
