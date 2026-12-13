import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

class GameRulesScreen extends StatelessWidget {
  const GameRulesScreen({super.key, required this.gameType});

  final GameType gameType;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(gameType);

    return Scaffold(
      appBar: AppBar(title: Text('${entry.shortTitle} Rules')),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SketchCard(
                  borderColor: entry.accentColor,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: entry.accentColor.withValues(alpha: 0.16),
                        child: Icon(entry.icon, color: entry.accentColor, size: 30),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.shortTitle,
                              style: NotebookTheme.handwritten(
                                fontSize: 28,
                                color: colors.ink,
                              ),
                            ),
                            Text(
                              '${entry.playersLabel} • ${entry.estimatedMinutes}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'How to Play',
                        style: NotebookTheme.handwritten(
                          fontSize: 24,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...entry.rulesBullets.asMap().entries.map((item) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 13,
                                backgroundColor:
                                    entry.accentColor.withValues(alpha: 0.18),
                                child: Text(
                                  '${item.key + 1}',
                                  style: TextStyle(
                                    color: entry.accentColor,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.value,
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    InkButton(
                      label: 'Interactive Tutorial',
                      icon: Icons.school_rounded,
                      outlined: true,
                      color: entry.accentColor,
                      onPressed: () =>
                          context.push('/games/${gameType.id}/tutorial'),
                    ),
                    InkButton(
                      label: 'Play ${entry.shortTitle}',
                      icon: Icons.play_arrow_rounded,
                      color: entry.accentColor,
                      onPressed: () => context.go('/games/${gameType.id}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
