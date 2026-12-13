import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';

class GameLibraryScreen extends StatefulWidget {
  const GameLibraryScreen({super.key});

  @override
  State<GameLibraryScreen> createState() => _GameLibraryScreenState();
}

class _GameLibraryScreenState extends State<GameLibraryScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  GameCategory _category = GameCategory.all;
  bool _sortAlphabetical = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    var games = GameCatalog.all.where((g) {
      final matchesCat =
          _category == GameCategory.all || g.categories.contains(_category);
      final q = _query.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          g.shortTitle.toLowerCase().contains(q) ||
          g.subtitle.toLowerCase().contains(q) ||
          g.description.toLowerCase().contains(q);
      return matchesCat && matchesQuery;
    }).toList();

    if (_sortAlphabetical) {
      games.sort((a, b) => a.shortTitle.compareTo(b.shortTitle));
    }

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: const Text('Game Library'),
          actions: [
            IconButton(
              tooltip: _sortAlphabetical ? 'Default order' : 'Sort A–Z',
              icon: Icon(
                _sortAlphabetical
                    ? Icons.sort_by_alpha_rounded
                    : Icons.sort_rounded,
              ),
              onPressed: () =>
                  setState(() => _sortAlphabetical = !_sortAlphabetical),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          sliver: SliverList.list(
            children: [
              TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Search all 6 classic games...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: GameCategory.values.map((cat) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(cat.label),
                        selected: _category == cat,
                        onSelected: (_) => setState(() => _category = cat),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 16),
              if (games.isEmpty)
                EmptyNotebookState(
                  icon: Icons.menu_book_outlined,
                  title: 'No games match your filter',
                  subtitle: 'Reset search and categories to view all 6 games.',
                  action: InkButton(
                    label: 'Reset Filters',
                    icon: Icons.refresh_rounded,
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _query = '';
                        _category = GameCategory.all;
                      });
                    },
                  ),
                )
              else
                ...games.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: SketchCard(
                      borderColor: entry.accentColor,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: entry.accentColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: entry.accentColor.withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Icon(
                                  entry.icon,
                                  color: entry.accentColor,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.shortTitle,
                                      style: NotebookTheme.handwritten(
                                        fontSize: 26,
                                        color: colors.ink,
                                      ),
                                    ),
                                    Text(
                                      '${entry.playersLabel} • ${entry.estimatedMinutes}',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            entry.description,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              InkButton(
                                label: 'Play',
                                icon: Icons.play_arrow_rounded,
                                color: entry.accentColor,
                                onPressed: () =>
                                    context.push('/games/${entry.type.id}'),
                              ),
                              InkButton(
                                label: 'Rules',
                                icon: Icons.menu_book_outlined,
                                outlined: true,
                                color: entry.accentColor,
                                onPressed: () => context
                                    .push('/games/${entry.type.id}/rules'),
                              ),
                              InkButton(
                                label: 'Tutorial',
                                icon: Icons.school_outlined,
                                outlined: true,
                                color: colors.inkMuted,
                                onPressed: () => context
                                    .push('/games/${entry.type.id}/tutorial'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
