import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/social/data/social_repository.dart';

class OnlineLaunchScreen extends ConsumerStatefulWidget {
  const OnlineLaunchScreen({
    super.key,
    required this.gameType,
    required this.isPrivate,
    required this.config,
  });

  final GameType gameType;
  final bool isPrivate;
  final Map<String, dynamic> config;

  @override
  ConsumerState<OnlineLaunchScreen> createState() => _OnlineLaunchScreenState();
}

class _OnlineLaunchScreenState extends ConsumerState<OnlineLaunchScreen> {
  String _statusText = 'Opening notebook room...';
  String? _error;
  bool _queued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final repo = ref.read(multiplayerRepositoryProvider);
    if (repo == null) {
      setState(() => _error = 'Firebase is not configured.');
      return;
    }

    try {
      if (widget.isPrivate) {
        final created = await repo.createRoom(
          gameType: widget.gameType,
          isPrivate: true,
          config: widget.config,
        );
        if (mounted) {
          context.go('/room/${created.roomId}');
        }
      } else {
        setState(() => _statusText = 'Searching for an online opponent...');
        final res = await repo.joinMatchmaking(
          gameType: widget.gameType,
          config: widget.config,
        );
        if (!mounted) return;
        if (res.matched && res.roomId != null) {
          context.go('/room/${res.roomId}');
        } else {
          setState(() {
            _queued = true;
            _statusText =
                'In matchmaking queue for ${widget.gameType.title}. Waiting for a player...';
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _cancel() async {
    if (_queued) {
      await ref
          .read(multiplayerRepositoryProvider)
          ?.cancelMatchmaking(widget.gameType);
    }
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;

    // Auto-enter matched room when opponent pops us from matchmaking queue.
    ref.listen(notificationsProvider, (prev, next) {
      if (!_queued) return;
      final list = next.valueOrNull ?? const [];
      for (final n in list) {
        if (!n.read && n.type == 'match_found') {
          final roomId = n.data['roomId'] as String?;
          if (roomId != null && mounted) {
            _queued = false;
            context.go('/room/$roomId');
            break;
          }
        }
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(widget.gameType.title)),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SketchCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error != null) ...[
                      Icon(Icons.error_outline_rounded,
                          size: 44, color: colors.accentCoral),
                      const SizedBox(height: 12),
                      Text(
                        'Could not start online match',
                        style: NotebookTheme.handwritten(
                            fontSize: 24, color: colors.ink),
                      ),
                      const SizedBox(height: 6),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      InkButton(
                        label: 'Back',
                        onPressed: () => context.pop(),
                      ),
                    ] else ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(
                        _statusText,
                        textAlign: TextAlign.center,
                        style: NotebookTheme.handwritten(
                            fontSize: 22, color: colors.ink),
                      ),
                      const SizedBox(height: 18),
                      InkButton(
                        label: 'Cancel',
                        outlined: true,
                        color: colors.accentCoral,
                        onPressed: _cancel,
                      ),
                    ],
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
