import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/games/hangman/domain/hangman_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';

/// Shared Lobby screen for any of the 6 games: pick local modes, configure
/// game rules, view rules/tutorials, or start/join online multiplayer rooms.
class GameLobbyScreen extends ConsumerStatefulWidget {
  const GameLobbyScreen({super.key, required this.gameType});

  final GameType gameType;

  @override
  ConsumerState<GameLobbyScreen> createState() => _GameLobbyScreenState();
}

class _GameLobbyScreenState extends ConsumerState<GameLobbyScreen> {
  // Per-game configurable settings
  int _sosGridSize = 4;
  bool _sosExtraTurn = true;
  int _dotsGridBoxes = 4;
  String _hangmanCategory = HangmanWordBank.categories.keys.first;
  int _npatRounds = 3;
  int _npatSeconds = 60;
  int _battleshipSize = 8;
  bool _hardAi = true;
  bool _creatingOnline = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final entry = GameCatalog.byType(widget.gameType);
    final fb = ref.watch(firebaseStatusProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final onlineMultiplayerRepo = ref.watch(multiplayerRepositoryProvider);
    final onlineReady =
        fb.initialized && user != null && onlineMultiplayerRepo != null;
    final isWeb = ref.watch(isWebPlatformProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.shortTitle),
        actions: [
          IconButton(
            tooltip: 'Rules',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () =>
                context.push('/games/${widget.gameType.id}/rules'),
          ),
          IconButton(
            tooltip: 'Tutorial',
            icon: const Icon(Icons.school_outlined),
            onPressed: () =>
                context.push('/games/${widget.gameType.id}/tutorial'),
          ),
        ],
      ),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                SketchCard(
                  backgroundColor: entry.accentColor.withValues(alpha: 0.11),
                  borderColor: entry.accentColor,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.paperCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: entry.accentColor, width: 1.6),
                        ),
                        child: Icon(entry.icon, color: entry.accentColor, size: 36),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.shortTitle,
                              style: NotebookTheme.handwritten(
                                fontSize: 30,
                                color: colors.ink,
                              ),
                            ),
                            Text(entry.description),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Configurable Options Card
                SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Match Rules & Options',
                        style: NotebookTheme.handwritten(
                          fontSize: 22,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildConfigSection(),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Local Play Section
                const NotebookSectionHeader(title: 'Local Play'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    if (widget.gameType != GameType.hangman)
                      InkButton(
                        label: 'Solo vs AI',
                        icon: Icons.smart_toy_outlined,
                        color: entry.accentColor,
                        onPressed: () => _launchLocal(GameMode.soloAi),
                      )
                    else
                      InkButton(
                        label: 'Solo Word Challenge',
                        icon: Icons.person_outline_rounded,
                        color: entry.accentColor,
                        onPressed: () => _launchLocal(GameMode.soloAi),
                      ),
                    InkButton(
                      label: widget.gameType == GameType.hangman
                          ? 'Friend Challenge (Local)'
                          : 'Pass & Play (1 Device)',
                      icon: Icons.people_outline_rounded,
                      outlined: true,
                      color: entry.accentColor,
                      onPressed: () => _launchLocal(GameMode.passAndPlay),
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // Local Wi-Fi / Hotspot Multiplayer (LAN)
                const NotebookSectionHeader(title: 'Local Wi-Fi Multiplayer'),
                const SizedBox(height: 10),
                if (isWeb) ...[
                  SketchCard(
                    backgroundColor: colors.paperAlt,
                    child: Text(
                      'Hosting a local Wi-Fi server requires the Android application. On Web, you can still join an Android-hosted room or play local games.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    if (!isWeb)
                      InkButton(
                        label: 'Host LAN Room',
                        icon: Icons.wifi_tethering_rounded,
                        color: colors.accentGreen,
                        onPressed: () => context.push(
                          '/lan/create?gameId=${widget.gameType.id}',
                        ),
                      ),
                    InkButton(
                      label: 'Join LAN Room',
                      icon: Icons.qr_code_scanner_rounded,
                      outlined: !isWeb,
                      color: colors.accentBlue,
                      onPressed: () => context.push('/lan/join'),
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // Online Multiplayer Section
                const NotebookSectionHeader(title: 'Online Multiplayer'),
                const SizedBox(height: 10),
                if (!onlineReady)
                  SketchCard(
                    backgroundColor: colors.paperAlt,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fb.initialized && onlineMultiplayerRepo == null
                              ? 'Internet multiplayer is disabled in this Spark / offline-first build. Play Solo vs AI, Pass & Play, or Local Wi-Fi (LAN).'
                              : fb.initialized
                                  ? 'Sign in to play online with friends or public matchmaking.'
                                  : 'Offline-first mode active. Play Solo vs AI, Pass & Play, or Local Wi-Fi (LAN) without Firebase.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        if (fb.initialized &&
                            user == null &&
                            onlineMultiplayerRepo != null) ...[
                          const SizedBox(height: 10),
                          InkButton(
                            label: 'Sign In',
                            icon: Icons.login_rounded,
                            onPressed: () {
                              ref.read(localOnlyModeProvider.notifier).state =
                                  false;
                              context.go('/auth');
                            },
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      InkButton(
                        label: 'Create Private Room',
                        icon: Icons.lock_outline_rounded,
                        color: colors.accentGreen,
                        loading: _creatingOnline,
                        onPressed: () => _startOnline(isPrivate: true),
                      ),
                      InkButton(
                        label: 'Public Matchmaking',
                        icon: Icons.public_rounded,
                        color: colors.accentBlue,
                        loading: _creatingOnline,
                        onPressed: () => _startOnline(isPrivate: false),
                      ),
                      InkButton(
                        label: 'Join Room Code',
                        icon: Icons.key_rounded,
                        outlined: true,
                        onPressed: () => context.push('/join-room'),
                      ),
                    ],
                  ),
                const SizedBox(height: 22),

                // Learn Section
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () =>
                          context.push('/games/${widget.gameType.id}/rules'),
                      icon: const Icon(Icons.menu_book_outlined),
                      label: const Text('Read Full Rules'),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () =>
                          context.push('/games/${widget.gameType.id}/tutorial'),
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Interactive Tutorial'),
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

  Widget _buildConfigSection() {
    switch (widget.gameType) {
      case GameType.ticTacToe:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Smart Minimax AI'),
          subtitle: const Text('Unbeatable strategy in Solo mode'),
          value: _hardAi,
          onChanged: (v) => setState(() => _hardAi = v),
        );
      case GameType.sos:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Grid Size', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 3, label: Text('3×3')),
                ButtonSegment(value: 4, label: Text('4×4')),
                ButtonSegment(value: 5, label: Text('5×5')),
                ButtonSegment(value: 6, label: Text('6×6')),
              ],
              selected: {_sosGridSize},
              onSelectionChanged: (v) => setState(() => _sosGridSize = v.first),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Bonus Turn on SOS'),
              subtitle: const Text('Keep playing when you score an S-O-S'),
              value: _sosExtraTurn,
              onChanged: (v) => setState(() => _sosExtraTurn = v),
            ),
          ],
        );
      case GameType.dotsAndBoxes:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Box Grid Size',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 3, label: Text('3×3 Boxes')),
                ButtonSegment(value: 4, label: Text('4×4 Boxes')),
                ButtonSegment(value: 5, label: Text('5×5 Boxes')),
              ],
              selected: {_dotsGridBoxes},
              onSelectionChanged: (v) =>
                  setState(() => _dotsGridBoxes = v.first),
            ),
          ],
        );
      case GameType.hangman:
        return DropdownButtonFormField<String>(
          value: _hangmanCategory,
          decoration: const InputDecoration(labelText: 'Word Category'),
          items: HangmanWordBank.categories.keys
              .map((cat) => DropdownMenuItem(value: cat, child: Text(cat)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _hangmanCategory = v);
          },
        );
      case GameType.npat:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Rounds', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('1 Round')),
                ButtonSegment(value: 3, label: Text('3 Rounds')),
                ButtonSegment(value: 5, label: Text('5 Rounds')),
              ],
              selected: {_npatRounds},
              onSelectionChanged: (v) => setState(() => _npatRounds = v.first),
            ),
            const SizedBox(height: 10),
            const Text('Timer per Round',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 30, label: Text('30s')),
                ButtonSegment(value: 60, label: Text('60s')),
                ButtonSegment(value: 90, label: Text('90s')),
              ],
              selected: {_npatSeconds},
              onSelectionChanged: (v) => setState(() => _npatSeconds = v.first),
            ),
          ],
        );
      case GameType.battleship:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ocean Grid Size',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 8, label: Text('8×8 (4 ships)')),
                ButtonSegment(value: 10, label: Text('10×10 (5 ships)')),
              ],
              selected: {_battleshipSize},
              onSelectionChanged: (v) =>
                  setState(() => _battleshipSize = v.first),
            ),
          ],
        );
    }
  }

  Map<String, dynamic> _currentConfigMap() {
    switch (widget.gameType) {
      case GameType.ticTacToe:
        return {'hardAi': _hardAi};
      case GameType.sos:
        return {'gridSize': _sosGridSize, 'extraTurnOnScore': _sosExtraTurn};
      case GameType.dotsAndBoxes:
        return {'gridBoxes': _dotsGridBoxes};
      case GameType.hangman:
        return {'category': _hangmanCategory};
      case GameType.npat:
        return {'totalRounds': _npatRounds, 'roundSeconds': _npatSeconds};
      case GameType.battleship:
        return {'boardSize': _battleshipSize};
    }
  }

  void _launchLocal(GameMode mode) {
    final cfg = _currentConfigMap();
    final qp = <String, String>{
      'mode': mode.id,
      for (final e in cfg.entries) e.key: e.value.toString(),
    };
    final uri = Uri(path: '/play/local/${widget.gameType.id}', queryParameters: qp);
    context.push(uri.toString());
  }

  Future<void> _startOnline({required bool isPrivate}) async {
    // Wired to Cloud Functions in Milestone 5; route cleanly to matchmaking/create
    setState(() => _creatingOnline = true);
    try {
      final cfg = _currentConfigMap();
      final qp = <String, String>{
        'type': isPrivate ? 'private' : 'public',
        for (final e in cfg.entries) e.key: e.value.toString(),
      };
      final uri = Uri(
        path: '/online/launch/${widget.gameType.id}',
        queryParameters: qp,
      );
      if (mounted) context.push(uri.toString());
    } finally {
      if (mounted) setState(() => _creatingOnline = false);
    }
  }
}
