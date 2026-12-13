import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/multiplayer/data/multiplayer_repository.dart';

class JoinRoomScreen extends ConsumerStatefulWidget {
  const JoinRoomScreen({super.key, this.initialCode});

  final String? initialCode;

  @override
  ConsumerState<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends ConsumerState<JoinRoomScreen> {
  late final TextEditingController _codeCtrl;
  bool _joining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeCtrl = TextEditingController(text: widget.initialCode ?? '');
    if (widget.initialCode != null && widget.initialCode!.length >= 4) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _join());
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    if (code.length < 4) {
      setState(() => _error = 'Enter a valid room code.');
      return;
    }
    final repo = ref.read(multiplayerRepositoryProvider);
    if (repo == null) {
      setState(() => _error = 'Firebase is not configured.');
      return;
    }
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final roomId = await repo.joinRoom(roomCode: code);
      if (mounted) context.go('/room/$roomId');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return Scaffold(
      appBar: AppBar(title: const Text('Join Private Room')),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SketchCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Enter Room Code',
                      style: NotebookTheme.handwritten(
                          fontSize: 28, color: colors.ink),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _codeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 8,
                      decoration: const InputDecoration(
                        labelText: '6-Character Code',
                        hintText: 'e.g. X7K9P2',
                        prefixIcon: Icon(Icons.key_rounded),
                      ),
                      onSubmitted: (_) => _join(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: colors.accentCoral,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    InkButton(
                      label: 'Join Room',
                      icon: Icons.meeting_room_rounded,
                      loading: _joining,
                      expanded: true,
                      onPressed: _join,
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
