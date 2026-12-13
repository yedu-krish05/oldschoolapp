import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

class LanCreateRoomScreen extends ConsumerStatefulWidget {
  const LanCreateRoomScreen({super.key, this.initialGameType});

  final GameType? initialGameType;

  @override
  ConsumerState<LanCreateRoomScreen> createState() =>
      _LanCreateRoomScreenState();
}

class _LanCreateRoomScreenState extends ConsumerState<LanCreateRoomScreen> {
  late GameType _selectedGame;
  late final TextEditingController _nameCtrl;
  bool _creating = false;
  String? _error;

  // Per-game options
  int _sosGridSize = 4;
  int _dotsGridBoxes = 4;
  int _npatRounds = 3;
  int _npatSeconds = 60;
  int _battleshipSize = 8;

  @override
  void initState() {
    super.initState();
    _selectedGame = widget.initialGameType ?? GameType.ticTacToe;
    final profileName = ref.read(currentProfileProvider).valueOrNull?.username;
    _nameCtrl = TextEditingController(
      text: (profileName != null && profileName.trim().isNotEmpty)
          ? profileName
          : 'Host',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _buildGameConfig() {
    switch (_selectedGame) {
      case GameType.ticTacToe:
        return const {};
      case GameType.sos:
        return {'gridSize': _sosGridSize, 'extraTurnOnScore': true};
      case GameType.dotsAndBoxes:
        return {'gridBoxes': _dotsGridBoxes};
      case GameType.hangman:
        return const {};
      case GameType.npat:
        return {'totalRounds': _npatRounds, 'roundSeconds': _npatSeconds};
      case GameType.battleship:
        return {'boardSize': _battleshipSize};
    }
  }

  Future<void> _createRoom() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2 || name.length > 24) {
      setState(() => _error = 'Player name must be 2–24 characters.');
      return;
    }

    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final avatarId =
          ref.read(currentProfileProvider).valueOrNull?.avatarId ?? 'pen';
      await ref.read(lanSessionProvider.notifier).createAndHostRoom(
            gameType: _selectedGame,
            hostUsername: name,
            avatarId: avatarId,
            config: _buildGameConfig(),
          );
      if (mounted) {
        context.go('/lan/room');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final isWeb = ref.watch(isWebPlatformProvider);

    if (isWeb) {
      return Scaffold(
        appBar: AppBar(title: const Text('Host Local Wi-Fi Room')),
        body: RuledPaperBackground(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: SketchCard(
                  borderColor: colors.accentAmber,
                  backgroundColor: colors.accentAmber.withValues(alpha: 0.08),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.phonelink_lock_rounded,
                        size: 44,
                        color: colors.accentAmber,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Android App Required to Host',
                        textAlign: TextAlign.center,
                        style: NotebookTheme.handwritten(
                          fontSize: 28,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Web browsers cannot host a local Wi-Fi game server. Hosting a LAN room requires the Android application. You can still join a room hosted by an Android device or play local Pass & Play and Solo AI games.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          InkButton(
                            label: 'Join LAN Room',
                            icon: Icons.meeting_room_rounded,
                            color: colors.accentBlue,
                            onPressed: () => context.go('/lan/join'),
                          ),
                          InkButton(
                            label: 'Return Home',
                            icon: Icons.home_rounded,
                            outlined: true,
                            color: colors.accentGreen,
                            onPressed: () => context.go('/home'),
                          ),
                        ],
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

    return Scaffold(
      appBar: AppBar(title: const Text('Host Local Wi-Fi Room')),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Host Details',
                        style: NotebookTheme.handwritten(
                          fontSize: 26,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Start a local game server on this device. Friends on the same Wi-Fi or mobile hotspot can join via QR code or IP.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _nameCtrl,
                        maxLength: 24,
                        decoration: const InputDecoration(
                          labelText: 'Your Player Name',
                          hintText: 'e.g. Alex',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const NotebookSectionHeader(title: 'Select Game'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: GameCatalog.all.map((entry) {
                    final selected = _selectedGame == entry.type;
                    return ChoiceChip(
                      avatar: Icon(
                        entry.icon,
                        size: 18,
                        color: selected ? Colors.white : entry.accentColor,
                      ),
                      label: Text(entry.shortTitle),
                      selected: selected,
                      selectedColor: entry.accentColor,
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : colors.ink,
                      ),
                      onSelected: (_) =>
                          setState(() => _selectedGame = entry.type),
                    );
                  }).toList(),
                ),
                if (_hasConfigOptions(_selectedGame)) ...[
                  const SizedBox(height: 16),
                  SketchCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Room Rules',
                          style: NotebookTheme.handwritten(
                            fontSize: 22,
                            color: colors.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildGameConfigSection(),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  SketchCard(
                    borderColor: colors.accentCoral,
                    backgroundColor: colors.accentCoral.withValues(alpha: 0.1),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline_rounded,
                            color: colors.accentCoral),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: colors.accentCoral,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                InkButton(
                  label: 'Create Room',
                  icon: Icons.wifi_tethering_rounded,
                  color: colors.accentGreen,
                  loading: _creating,
                  expanded: true,
                  onPressed: _createRoom,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _hasConfigOptions(GameType type) {
    return type == GameType.sos ||
        type == GameType.dotsAndBoxes ||
        type == GameType.npat ||
        type == GameType.battleship;
  }

  Widget _buildGameConfigSection() {
    switch (_selectedGame) {
      case GameType.sos:
        return SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 3, label: Text('3×3')),
            ButtonSegment(value: 4, label: Text('4×4')),
            ButtonSegment(value: 5, label: Text('5×5')),
          ],
          selected: {_sosGridSize},
          onSelectionChanged: (v) => setState(() => _sosGridSize = v.first),
        );
      case GameType.dotsAndBoxes:
        return SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 3, label: Text('3×3 Boxes')),
            ButtonSegment(value: 4, label: Text('4×4 Boxes')),
            ButtonSegment(value: 5, label: Text('5×5 Boxes')),
          ],
          selected: {_dotsGridBoxes},
          onSelectionChanged: (v) => setState(() => _dotsGridBoxes = v.first),
        );
      case GameType.npat:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
        return SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 8, label: Text('8×8 Quick')),
            ButtonSegment(value: 10, label: Text('10×10 Classic')),
          ],
          selected: {_battleshipSize},
          onSelectionChanged: (v) => setState(() => _battleshipSize = v.first),
        );
      case GameType.ticTacToe:
      case GameType.hangman:
        return const SizedBox.shrink();
    }
  }
}
