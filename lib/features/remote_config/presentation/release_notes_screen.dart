import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/remote_config/domain/release_note.dart';
import 'package:the_notebook_club/features/remote_config/presentation/remote_config_providers.dart';

/// Release notes fetched only while this screen is open (via
/// [releaseNotesProvider]); loading, error, and empty states are all
/// handled gracefully without exposing any admin-only data.
class ReleaseNotesScreen extends ConsumerWidget {
  const ReleaseNotesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notebookColors;
    final notesAsync = ref.watch(releaseNotesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Release Notes')),
      body: RuledPaperBackground(
        child: notesAsync.when(
          loading: () => const Center(child: LoadingNotebook()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyNotebookState(
                icon: Icons.cloud_off_rounded,
                title: 'Release notes unavailable',
                subtitle:
                    'Could not load release notes. '
                    'Check your connection and try again.',
                action: InkButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  color: colors.accentGreen,
                  onPressed: () => ref.invalidate(releaseNotesProvider),
                ),
              ),
            ),
          ),
          data: (notes) {
            if (notes.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: EmptyNotebookState(
                    icon: Icons.description_outlined,
                    title: 'No release notes yet',
                    subtitle:
                        'New release notes will appear here after an '
                        'update is published.',
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(18),
              children: [
                for (final note in notes) ...[
                  _ReleaseNoteCard(note: note),
                  const SizedBox(height: 12),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReleaseNoteCard extends StatelessWidget {
  const _ReleaseNoteCard({required this.note});

  final ReleaseNote note;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  note.versionName,
                  style: NotebookTheme.handwritten(
                    fontSize: 22,
                    color: colors.ink,
                  ),
                ),
              ),
              Text(
                DateFormat('MMM d, yyyy').format(note.releaseDate.toLocal()),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          if (note.title != null) ...[
            const SizedBox(height: 4),
            Text(
              note.title!,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
          const SizedBox(height: 8),
          for (final line in note.notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(child: Text(line)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
