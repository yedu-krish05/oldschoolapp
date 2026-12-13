import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

class GamePlayShell extends ConsumerWidget {
  const GamePlayShell({
    super.key,
    required this.gameType,
    required this.modeLabel,
    required this.turnLabel,
    required this.turnAccent,
    required this.body,
    this.scorePill,
    this.onRestart,
    this.onRules,
    this.isGameOver = false,
  });

  final GameType gameType;
  final String modeLabel;
  final String turnLabel;
  final Color turnAccent;
  final Widget body;
  final Widget? scorePill;
  final VoidCallback? onRestart;
  final VoidCallback? onRules;
  final bool isGameOver;

  Future<bool> _confirmExit(BuildContext context) async {
    if (isGameOver) return true;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pause or Exit Match?'),
        content: const Text(
          'Your current local board progress will be lost if you leave now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Playing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Exit Match'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(gameType);
    final soundOn = ref.watch(settingsProvider.select((s) => s.soundEnabled));
    final reduceMotion = shouldReduceMotion(context, ref);

    return PopScope(
      canPop: isGameOver,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmExit(context);
        if (leave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () async {
              if (await _confirmExit(context) && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(entry.shortTitle),
              Text(
                modeLabel,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: soundOn ? 'Mute sound' : 'Unmute sound',
              icon: Icon(
                soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              ),
              onPressed: () => ref
                  .read(settingsProvider.notifier)
                  .setSoundEnabled(!soundOn),
            ),
            if (onRules != null)
              IconButton(
                tooltip: 'Rules',
                icon: const Icon(Icons.help_outline_rounded),
                onPressed: onRules,
              ),
            if (onRestart != null)
              IconButton(
                tooltip: 'Rematch / Restart',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: onRestart,
              ),
          ],
        ),
        body: RuledPaperBackground(
          showMargin: false,
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: turnAccent.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: turnAccent, width: 1.6),
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: turnAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      turnLabel,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: colors.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (scorePill != null) scorePill!,
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(child: body),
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

class MatchResultCard extends StatelessWidget {
  const MatchResultCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onRematch,
    required this.onExit,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onRematch;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      backgroundColor: accentColor.withValues(alpha: 0.10),
      borderColor: accentColor,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.emoji_events_rounded, size: 38, color: accentColor),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: NotebookTheme.handwritten(fontSize: 28, color: colors.ink),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              InkButton(
                label: 'Rematch',
                icon: Icons.replay_rounded,
                color: accentColor,
                onPressed: onRematch,
              ),
              InkButton(
                label: 'Back to Lobby',
                outlined: true,
                color: colors.ink,
                onPressed: onExit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
