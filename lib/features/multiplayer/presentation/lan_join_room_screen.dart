import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';
import 'package:the_notebook_club/features/multiplayer/data/lan_client.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_protocol.dart';
import 'package:the_notebook_club/features/multiplayer/domain/lan_qr_payload.dart';
import 'package:the_notebook_club/features/multiplayer/presentation/lan_providers.dart';
import 'package:the_notebook_club/features/profile/presentation/profile_providers.dart';

class LanJoinRoomScreen extends ConsumerStatefulWidget {
  const LanJoinRoomScreen({super.key});

  @override
  ConsumerState<LanJoinRoomScreen> createState() => LanJoinRoomScreenState();
}

class LanJoinRoomScreenState extends ConsumerState<LanJoinRoomScreen> {
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _inviteCtrl;

  bool _joining = false;
  bool _scanningQr = false;
  bool _pastingInvite = false;
  String? _error;
  String? _scannedHint;

  @override
  void initState() {
    super.initState();
    _hostCtrl = TextEditingController();
    _portCtrl = TextEditingController(text: '$kDefaultLanPort');
    _codeCtrl = TextEditingController();
    _inviteCtrl = TextEditingController();
    final profileName = ref.read(currentProfileProvider).valueOrNull?.username;
    _nameCtrl = TextEditingController(
      text: (profileName != null && profileName.trim().isNotEmpty)
          ? profileName
          : 'Player',
    );
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  /// Validates and applies a pasted QR/invite JSON payload using
  /// [LanQrPayload.parse] without auto-connecting, so users without camera
  /// access can verify and join manually.
  bool handlePastedInviteRaw(String raw) {
    try {
      final parsed = LanQrPayload.parse(raw);
      setState(() {
        _hostCtrl.text = parsed.host;
        _portCtrl.text = '${parsed.port}';
        _codeCtrl.text = parsed.roomCode;
        _pastingInvite = false;
        _scanningQr = false;
        _error = null;
        _scannedHint =
            'Loaded ${parsed.gameType.title} (${parsed.roomCode}) at ${parsed.host}:${parsed.port}';
      });
      return true;
    } on LanQrValidationException catch (e) {
      setState(() {
        _error = e.message;
        _scannedHint = null;
      });
      return false;
    }
  }

  Future<void> _pasteInviteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      setState(() => _error = 'Clipboard is empty. Paste invite JSON below.');
      return;
    }
    _inviteCtrl.text = text;
    handlePastedInviteRaw(text);
  }

  /// Validates [raw] QR payload before populating fields or connecting.
  /// Returns `true` if the payload was valid.
  bool handleScannedQrRaw(String raw, {bool autoJoin = true}) {
    final parsed = LanQrPayload.tryParse(raw);
    if (parsed == null) {
      String message = 'Invalid QR code. Scan a Notebook Club LAN room QR.';
      try {
        LanQrPayload.parse(raw);
      } on LanQrValidationException catch (e) {
        message = e.message;
      }
      setState(() {
        _error = message;
        _scannedHint = null;
        _scanningQr = false;
      });
      return false;
    }

    setState(() {
      _hostCtrl.text = parsed.host;
      _portCtrl.text = '${parsed.port}';
      _codeCtrl.text = parsed.roomCode;
      _scanningQr = false;
      _error = null;
      _scannedHint =
          'Scanned ${parsed.gameType.title} (${parsed.roomCode}) at ${parsed.host}:${parsed.port}';
    });

    if (autoJoin && _nameCtrl.text.trim().length >= 2) {
      _join();
    }
    return true;
  }

  Future<void> _join() async {
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? -1;
    final code = _codeCtrl.text.trim().toUpperCase();
    final name = _nameCtrl.text.trim();

    if (!LanQrPayload.isValidHost(host)) {
      setState(() => _error = 'Enter a valid host IP address (e.g. 192.168.1.10).');
      return;
    }
    if (!LanQrPayload.isValidPort(port)) {
      setState(() => _error = 'Enter a valid port (1–65535).');
      return;
    }
    if (!LanQrPayload.isValidRoomCode(code)) {
      setState(() => _error = 'Enter a valid 4–8 character room code.');
      return;
    }
    if (name.length < 2 || name.length > 24) {
      setState(() => _error = 'Player name must be 2–24 characters.');
      return;
    }

    setState(() {
      _joining = true;
      _error = null;
    });

    try {
      final avatarId =
          ref.read(currentProfileProvider).valueOrNull?.avatarId ?? 'pen';
      await ref.read(lanSessionProvider.notifier).joinRoom(
            host: host,
            port: port,
            roomCode: code,
            username: name,
            avatarId: avatarId,
          );
      if (mounted) {
        context.go('/lan/room');
      }
    } on LanClientException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _joining = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final isWeb = ref.watch(isWebPlatformProvider);
    final pageUri = ref.watch(webPageUriProvider);
    final isHttpsPage =
        isWeb && pageUri != null && pageUri.scheme.toLowerCase() == 'https';

    return Scaffold(
      appBar: AppBar(title: const Text('Join Local Wi-Fi Room')),
      body: RuledPaperBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (isWeb) ...[
                  SketchCard(
                    borderColor:
                        isHttpsPage ? colors.accentAmber : colors.accentBlue,
                    backgroundColor: (isHttpsPage
                            ? colors.accentAmber
                            : colors.accentBlue)
                        .withValues(alpha: 0.08),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isHttpsPage
                              ? Icons.warning_amber_rounded
                              : Icons.public_rounded,
                          color: isHttpsPage
                              ? colors.accentAmber
                              : colors.accentBlue,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isHttpsPage
                                ? 'HTTPS Mixed-Content Notice: Browsers normally block insecure ws:// connections to LAN IPs from HTTPS pages, and Android LAN hosts do not serve TLS/wss:// certificates. Open this app over HTTP (or http://localhost for local testing), or use the Android app.'
                                : 'Browser LAN Client: Connect to an Android-hosted room over ws:// on compatible HTTP or http://localhost origins. If camera scanning is unavailable, use Paste Invite Data or manual entry.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (_scanningQr)
                  SketchCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Scan Host QR Code',
                                style: NotebookTheme.handwritten(
                                  fontSize: 24,
                                  color: colors.ink,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close Scanner',
                              onPressed: () =>
                                  setState(() => _scanningQr = false),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 240,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: MobileScanner(
                              onDetect: (capture) {
                                final raw = capture.barcodes.firstOrNull?.rawValue;
                                if (raw != null && raw.isNotEmpty) {
                                  handleScannedQrRaw(raw);
                                }
                              },
                              errorBuilder: (context, error, _) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Text(
                                      'Camera unavailable ($error). Use Paste Invite Data or enter IP, port, and room code manually below.',
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_pastingInvite)
                  SketchCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Paste Invite Data',
                                style: NotebookTheme.handwritten(
                                  fontSize: 24,
                                  color: colors.ink,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close Invite Paste',
                              onPressed: () =>
                                  setState(() => _pastingInvite = false),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Paste the QR invite JSON shared by the host to fill connection fields without a camera.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('paste_invite_field'),
                          controller: _inviteCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'QR / Invite Payload',
                            hintText:
                                '{"app":"the_notebook_club","v":1,"host":"192.168.43.1","port":4567,"code":"X7K9P2","game":"tic_tac_toe"}',
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_error != null) ...[
                          Text(
                            _error!,
                            style: TextStyle(
                              color: colors.accentCoral,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: _pasteInviteFromClipboard,
                              icon: const Icon(Icons.content_paste_rounded),
                              label: const Text('Paste from Clipboard'),
                            ),
                            InkButton(
                              label: 'Apply Invite Data',
                              icon: Icons.check_rounded,
                              color: colors.accentBlue,
                              onPressed: () =>
                                  handlePastedInviteRaw(_inviteCtrl.text),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      InkButton(
                        label: 'Scan QR Code',
                        icon: Icons.qr_code_scanner_rounded,
                        outlined: true,
                        color: colors.accentBlue,
                        onPressed: () => setState(() {
                          _error = null;
                          _pastingInvite = false;
                          _scanningQr = true;
                        }),
                      ),
                      InkButton(
                        label: 'Paste Invite Data',
                        icon: Icons.content_paste_go_rounded,
                        outlined: true,
                        color: colors.accentPurple,
                        onPressed: () => setState(() {
                          _error = null;
                          _scanningQr = false;
                          _pastingInvite = true;
                        }),
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                SketchCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Connection Details',
                        style: NotebookTheme.handwritten(
                          fontSize: 26,
                          color: colors.ink,
                        ),
                      ),
                      if (_scannedHint != null) ...[
                        const SizedBox(height: 8),
                        NotebookBadge(
                          label: _scannedHint!,
                          icon: Icons.check_circle_outline_rounded,
                          color: colors.accentGreen,
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nameCtrl,
                        maxLength: 24,
                        decoration: const InputDecoration(
                          labelText: 'Your Player Name',
                          hintText: 'e.g. Sam',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _hostCtrl,
                              keyboardType: TextInputType.url,
                              decoration: const InputDecoration(
                                labelText: 'Host IP Address',
                                hintText: '192.168.43.1',
                                prefixIcon: Icon(Icons.wifi_rounded),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Port',
                                hintText: '4567',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 8,
                        decoration: const InputDecoration(
                          labelText: 'Room Code',
                          hintText: 'e.g. X7K9P2',
                          prefixIcon: Icon(Icons.key_rounded),
                        ),
                        onSubmitted: (_) => _join(),
                      ),
                      if (_error != null && !_pastingInvite) ...[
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
                        color: colors.accentGreen,
                        loading: _joining,
                        expanded: true,
                        onPressed: _join,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
