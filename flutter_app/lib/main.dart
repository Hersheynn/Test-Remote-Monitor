import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_config.dart';
import 'remote_session.dart';

const _androidScreenCaptureChannel = MethodChannel(
  'remote_monitor/screen_capture',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
  );
  runApp(const RemoteMonitorApp());
}

class RemoteMonitorApp extends StatelessWidget {
  const RemoteMonitorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Remote Monitor',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff3457d5)),
      useMaterial3: true,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: const AuthGate(),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: Supabase.instance.client.auth.onAuthStateChange,
    builder: (context, snapshot) =>
        Supabase.instance.client.auth.currentSession == null
        ? const SignInPage()
        : const RolePage(),
  );
}

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        await auth.signUp(email: _email.text.trim(), password: _password.text);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'สมัครสมาชิกแล้ว หากระบบขอให้ยืนยันอีเมล กรุณาตรวจสอบกล่องจดหมาย',
            ),
          ),
        );
      } else {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'เข้าสู่ระบบไม่สำเร็จ: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.connected_tv, size: 54),
                const SizedBox(height: 12),
                Text(
                  'Remote Monitor',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'อีเมล'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'รหัสผ่าน'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(
                    _busy
                        ? 'กำลังดำเนินการ…'
                        : _register
                        ? 'สร้างบัญชี'
                        : 'เข้าสู่ระบบ',
                  ),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _register = !_register;
                          _error = null;
                        }),
                  child: Text(
                    _register
                        ? 'มีบัญชีแล้ว? เข้าสู่ระบบ'
                        : 'ยังไม่มีบัญชี? สมัครสมาชิก',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class RolePage extends StatelessWidget {
  const RolePage({super.key});
  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Remote Monitor'),
        actions: [
          IconButton(
            tooltip: 'ออกจากระบบ',
            onPressed: () => Supabase.instance.client.auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'เลือกบทบาท',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                if (user?.email != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(user!.email!),
                  ),
                const SizedBox(height: 24),
                _RoleCard(
                  icon: Icons.dashboard_customize,
                  title: 'Viewer',
                  description:
                      'สร้างรหัสและ QR เพื่อรับภาพจากหลายเครื่อง พร้อมควบคุมเครื่องที่อนุญาต',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ViewerPage()),
                  ),
                ),
                _RoleCard(
                  icon: Icons.screen_share,
                  title: 'Share',
                  description: 'แชร์หน้าจอเข้าห้อง Viewer ด้วยรหัสหรือ QR',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SharePage()),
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

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });
  final IconData icon;
  final String title, description;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(icon, size: 34),
      title: Text(title, style: Theme.of(context).textTheme.titleLarge),
      subtitle: Text(description),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
      contentPadding: const EdgeInsets.all(16),
    ),
  );
}

class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key});
  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  late final ViewerRoomSession _room;
  late final String _code;
  bool _starting = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _code = newInviteCode();
    _room = ViewerRoomSession(
      code: _code,
      viewerName: Supabase.instance.client.auth.currentUser?.email ?? 'Viewer',
    );
    _room.addListener(_refresh);
    _start();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    try {
      await _room.start();
    } catch (e) {
      _error = 'เชื่อมต่อห้องไม่ได้: $e';
    }
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _requestControl(RemotePeerSession peer) async {
    peer.requestControl();
  }

  void _systemCommand(RemotePeerSession peer, String command) {
    peer.sendControl({
      'type': 'control',
      'action': 'system',
      'command': command,
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Viewer · หลายหน้าจอ'),
      actions: [
        IconButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: _code)),
          icon: const Icon(Icons.copy),
          tooltip: 'คัดลอกรหัส',
        ),
      ],
    ),
    body: Column(
      children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                QrImageView(data: _code, size: 104),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'รหัสเชิญ Viewer',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      SelectableText(
                        _code,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const Text(
                        'กรอกรหัสนี้หรือสแกน QR จากเครื่อง Share แต่ละเครื่อง',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_starting) const LinearProgressIndicator(),
        Expanded(
          child: _room.peers.isEmpty
              ? const Center(child: Text('รอเครื่อง Share เชื่อมต่อ…'))
              : LayoutBuilder(
                  builder: (context, box) {
                    final columns = box.maxWidth > 1100
                        ? 3
                        : box.maxWidth > 650
                        ? 2
                        : 1;
                    return GridView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _room.peers.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        childAspectRatio: columns == 1 ? 1.15 : 1.3,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemBuilder: (context, i) {
                        final peer = _room.peers.values.elementAt(i);
                        return AnimatedBuilder(
                          animation: peer,
                          builder: (context, _) => _PeerCard(
                            peer: peer,
                            onRemove: () => _room.closePeer(peer),
                            onControl: () => _requestControl(peer),
                            onSystem: (command) =>
                                _systemCommand(peer, command),
                            onFullscreen: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => _FullscreenPeerPage(
                                  peer: peer,
                                  onControl: () => _requestControl(peer),
                                  onSystem: (command) =>
                                      _systemCommand(peer, command),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    _room.removeListener(_refresh);
    unawaited(_room.close());
    super.dispose();
  }
}

class _PeerCard extends StatelessWidget {
  const _PeerCard({
    required this.peer,
    required this.onRemove,
    required this.onControl,
    required this.onSystem,
    required this.onFullscreen,
  });
  final RemotePeerSession peer;
  final VoidCallback onRemove, onControl;
  final ValueChanged<String> onSystem;
  final VoidCallback onFullscreen;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          dense: true,
          title: Text(peer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(peer.connectionState),
          trailing: Wrap(
            spacing: 0,
            children: [
              IconButton(
                onPressed: onFullscreen,
                icon: const Icon(Icons.fullscreen),
                tooltip: 'เปิดดูเต็มจอ',
              ),
              IconButton(
                onPressed: onRemove,
                icon: const Icon(Icons.close),
                tooltip: 'ตัดการเชื่อมต่อ',
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (peer.frozenFrame != null)
                Image.memory(peer.frozenFrame!, fit: BoxFit.contain)
              else if (peer.videoTrack != null)
                RTCVideoView(
                  peer.renderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                )
              else
                Center(child: Text(peer.status, textAlign: TextAlign.center)),
              if (peer.videoTrack != null && peer.frozenFrame == null)
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (_, constraints) => GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTapDown: (d) => peer.sendPointer(
                        'pointer',
                        d.localPosition.dx,
                        d.localPosition.dy,
                        d.localPosition.dx / constraints.maxWidth,
                        d.localPosition.dy / constraints.maxHeight,
                        button: 'left',
                        phase: 'down',
                      ),
                      onTapUp: (d) => peer.sendPointer(
                        'pointer',
                        d.localPosition.dx,
                        d.localPosition.dy,
                        d.localPosition.dx / constraints.maxWidth,
                        d.localPosition.dy / constraints.maxHeight,
                        button: 'left',
                        phase: 'up',
                      ),
                      onPanUpdate: (d) => peer.sendPointer(
                        'pointer',
                        d.localPosition.dx,
                        d.localPosition.dy,
                        d.localPosition.dx / constraints.maxWidth,
                        d.localPosition.dy / constraints.maxHeight,
                        phase: 'move',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            IconButton(
              tooltip: peer.frozenFrame == null ? 'หยุดภาพ' : 'เล่นภาพ',
              onPressed: peer.frozenFrame == null ? peer.freeze : peer.unfreeze,
              icon: Icon(
                peer.frozenFrame == null ? Icons.pause : Icons.play_arrow,
              ),
            ),
            IconButton(
              tooltip: peer.controlGranted ? 'ควบคุมได้' : 'ขอควบคุม',
              onPressed:
                  !peer.controlSupported ||
                      peer.controlGranted ||
                      peer.controlPending
                  ? null
                  : onControl,
              icon: Icon(
                peer.controlGranted ? Icons.keyboard : Icons.pan_tool_alt,
              ),
            ),
            IconButton(
              tooltip: 'ส่งข้อความแป้นพิมพ์',
              onPressed: peer.controlGranted
                  ? () async {
                      final text = await _askText(context);
                      if (text != null)
                        peer.sendControl({
                          'type': 'control',
                          'action': 'text',
                          'text': text,
                        });
                    }
                  : null,
              icon: const Icon(Icons.text_fields),
            ),
            IconButton(
              tooltip: 'Restart',
              onPressed: peer.controlGranted ? () => onSystem('restart') : null,
              icon: const Icon(Icons.restart_alt),
            ),
            IconButton(
              tooltip: 'Shutdown',
              onPressed: peer.controlGranted
                  ? () => onSystem('shutdown')
                  : null,
              icon: const Icon(Icons.power_settings_new),
            ),
          ],
        ),
      ],
    ),
  );
  Future<String?> _askText(BuildContext context) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ส่งข้อความไปยังเครื่อง'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'ข้อความ'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('ส่ง'),
          ),
        ],
      ),
    );
  }
}

class _FullscreenPeerPage extends StatelessWidget {
  const _FullscreenPeerPage({
    required this.peer,
    required this.onControl,
    required this.onSystem,
  });

  final RemotePeerSession peer;
  final VoidCallback onControl;
  final ValueChanged<String> onSystem;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!peer.controlGranted || event is KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final code = _windowsVirtualKey(event.logicalKey);
    if (code == null) return KeyEventResult.ignored;
    peer.sendControl({
      'type': 'control',
      'action': 'key',
      'keyCode': code,
      'phase': event is KeyUpEvent ? 'up' : 'down',
    });
    return KeyEventResult.handled;
  }

  int? _windowsVirtualKey(LogicalKeyboardKey key) {
    final value = key.keyId;
    if (value >= 0x61 && value <= 0x7a) return value - 0x20;
    if (value >= 0x30 && value <= 0x39) return value;
    if (value >= 0x100000070 && value <= 0x10000007b) {
      return 0x70 + (value - 0x100000070);
    }
    if (key == LogicalKeyboardKey.enter) return 0x0d;
    if (key == LogicalKeyboardKey.escape) return 0x1b;
    if (key == LogicalKeyboardKey.backspace) return 0x08;
    if (key == LogicalKeyboardKey.tab) return 0x09;
    if (key == LogicalKeyboardKey.space) return 0x20;
    if (key == LogicalKeyboardKey.delete) return 0x2e;
    if (key == LogicalKeyboardKey.insert) return 0x2d;
    if (key == LogicalKeyboardKey.home) return 0x24;
    if (key == LogicalKeyboardKey.end) return 0x23;
    if (key == LogicalKeyboardKey.pageUp) return 0x21;
    if (key == LogicalKeyboardKey.pageDown) return 0x22;
    if (key == LogicalKeyboardKey.arrowLeft) return 0x25;
    if (key == LogicalKeyboardKey.arrowUp) return 0x26;
    if (key == LogicalKeyboardKey.arrowRight) return 0x27;
    if (key == LogicalKeyboardKey.arrowDown) return 0x28;
    if (key == LogicalKeyboardKey.shiftLeft) return 0xa0;
    if (key == LogicalKeyboardKey.shiftRight) return 0xa1;
    if (key == LogicalKeyboardKey.controlLeft) return 0xa2;
    if (key == LogicalKeyboardKey.controlRight) return 0xa3;
    if (key == LogicalKeyboardKey.altLeft) return 0xa4;
    if (key == LogicalKeyboardKey.altRight) return 0xa5;
    if (key == LogicalKeyboardKey.metaLeft) return 0x5b;
    if (key == LogicalKeyboardKey.metaRight) return 0x5c;
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(peer.name),
      actions: [
        IconButton(
          tooltip: peer.frozenFrame == null ? 'หยุดภาพ' : 'เล่นภาพ',
          onPressed: peer.frozenFrame == null ? peer.freeze : peer.unfreeze,
          icon: Icon(peer.frozenFrame == null ? Icons.pause : Icons.play_arrow),
        ),
        IconButton(
          tooltip: peer.controlGranted ? 'ควบคุมได้' : 'ขอควบคุม',
          onPressed:
              !peer.controlSupported ||
                  peer.controlGranted ||
                  peer.controlPending
              ? null
              : onControl,
          icon: Icon(peer.controlGranted ? Icons.keyboard : Icons.pan_tool_alt),
        ),
        IconButton(
          tooltip: 'Restart',
          onPressed: peer.controlGranted ? () => onSystem('restart') : null,
          icon: const Icon(Icons.restart_alt),
        ),
        IconButton(
          tooltip: 'Shutdown',
          onPressed: peer.controlGranted ? () => onSystem('shutdown') : null,
          icon: const Icon(Icons.power_settings_new),
        ),
      ],
    ),
    body: AnimatedBuilder(
      animation: peer,
      builder: (context, _) => Focus(
        autofocus: true,
        onKeyEvent: _handleKey,
        child: LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: peer.controlGranted && peer.frozenFrame == null
                ? (d) =>
                      _sendPointer(d.localPosition, constraints.biggest, 'down')
                : null,
            onTapUp: peer.controlGranted && peer.frozenFrame == null
                ? (d) =>
                      _sendPointer(d.localPosition, constraints.biggest, 'up')
                : null,
            onPanStart: peer.controlGranted && peer.frozenFrame == null
                ? (d) =>
                      _sendPointer(d.localPosition, constraints.biggest, 'down')
                : null,
            onPanUpdate: peer.controlGranted && peer.frozenFrame == null
                ? (d) =>
                      _sendPointer(d.localPosition, constraints.biggest, 'move')
                : null,
            onPanEnd: peer.controlGranted && peer.frozenFrame == null
                ? (d) => peer.sendPointer(
                    'pointer',
                    0,
                    0,
                    0,
                    0,
                    button: 'left',
                    phase: 'up',
                  )
                : null,
            child: ColoredBox(
              color: Colors.black,
              child: Center(
                child: peer.frozenFrame != null
                    ? Image.memory(peer.frozenFrame!, fit: BoxFit.contain)
                    : peer.videoTrack != null
                    ? RTCVideoView(
                        peer.renderer,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                      )
                    : Text(
                        peer.status,
                        style: const TextStyle(color: Colors.white),
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  void _sendPointer(Offset position, Size size, String phase) {
    peer.sendPointer(
      'pointer',
      position.dx,
      position.dy,
      position.dx / size.width,
      position.dy / size.height,
      button: 'left',
      phase: phase,
    );
  }
}

class SharePage extends StatefulWidget {
  const SharePage({super.key});
  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  final _code = TextEditingController();
  final _name = TextEditingController(text: 'เครื่องนี้');
  ShareHostSession? _session;
  bool _busy = false;
  String? _error;

  Future<void> _scan() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const _QrScannerPage()),
    );
    if (result != null)
      setState(() => _code.text = result.replaceAll(RegExp(r'\D'), ''));
  }

  Future<void> _start() async {
    final code = _code.text.trim();
    if (code.length < 6) {
      setState(() => _error = 'กรอกรหัส Viewer ให้ถูกต้อง');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final consent = await _confirmShareAccess();
    if (!mounted || consent != true) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (WebRTC.platformIsAndroid) {
      try {
        // Keep Android's standard picker choice: the user may share the whole
        // display or one app. The native foreground service starts only after
        // the user grants MediaProjection permission.
        final captureAllowed = await Helper.requestCapturePermission(
          fullScreenOnly: false,
        );
        if (!captureAllowed) {
          throw StateError('ไม่ได้รับอนุญาตให้แชร์หน้าจอจาก Android');
        }
        await _startAndroidScreenCaptureService();
      } catch (error) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'เตรียมแชร์หน้าจอบน Android ไม่สำเร็จ: $error';
          });
        }
        return;
      }
    }
    DesktopCapturerSource? desktopSource;
    if (WebRTC.platformIsDesktop) {
      desktopSource = await _chooseDesktopSource();
      if (!mounted || desktopSource == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    final session = ShareHostSession(
      code: code,
      hostName: _name.text.trim().isEmpty ? 'เครื่อง Share' : _name.text.trim(),
      onStopped: _disableAndroidBackground,
      // This consent is scoped to this explicitly started share session and
      // this invite code. Stopping the session revokes it.
      allowViewer: (_) async => true,
      askSystemAction: (_) async => true,
    );
    try {
      await session.start(desktopSource: desktopSource);
      if (mounted) setState(() => _session = session);
    } catch (e) {
      setState(() => _error = 'เริ่มแชร์ไม่ได้: $e');
      await session.stop();
      await _disableAndroidBackground();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disableAndroidBackground() async {
    if (WebRTC.platformIsAndroid) {
      try {
        await _androidScreenCaptureChannel.invokeMethod<bool>('stop');
      } on PlatformException catch (error) {
        debugPrint('Unable to stop Android screen-capture service: $error');
      } on MissingPluginException catch (error) {
        debugPrint(
          'Android screen-capture service channel is unavailable: $error',
        );
      }
    }
  }

  Future<void> _startAndroidScreenCaptureService() async {
    final started = await _androidScreenCaptureChannel.invokeMethod<bool>(
      'start',
    );
    if (started != true) {
      throw StateError('เปิดบริการแชร์หน้าจอเบื้องหลังไม่ได้');
    }
  }

  Future<void> _stopSharing() async {
    final session = _session;
    setState(() => _session = null);
    await session?.stop();
  }

  Future<bool?> _confirmShareAccess() => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('อนุญาตการเข้าถึงสำหรับการแชร์ครั้งนี้?'),
      content: const Text(
        'เมื่อเริ่มแชร์ ผู้ที่มีรหัส Viewer นี้จะดูหน้าจอ ควบคุมเมาส์/แป้นพิมพ์ '
        'และบน Windows สั่งปิดหรือเริ่มเครื่องใหม่ได้ตลอดช่วงแชร์นี้ '
        'การหยุดแชร์จะยกเลิกสิทธิ์ทั้งหมด ควรแชร์รหัสนี้เฉพาะกับผู้ที่ไว้ใจ '
        'ระบบปฏิบัติการอาจแสดงหน้าต่างอนุญาตจับภาพหน้าจออีกครั้ง',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('อนุญาตและดำเนินต่อ'),
        ),
      ],
    ),
  );

  Future<DesktopCapturerSource?> _chooseDesktopSource() async {
    try {
      final sources = await desktopCapturer.getSources(
        types: [SourceType.Screen, SourceType.Window],
      );
      if (!mounted) return null;
      if (sources.isEmpty) {
        setState(
          () => _error = 'Windows did not report any screens or windows.',
        );
        return null;
      }
      return await showDialog<DesktopCapturerSource>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Choose a screen to share'),
          content: SizedBox(
            width: 440,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final source in sources)
                  ListTile(
                    leading: Icon(
                      source.type == SourceType.Screen
                          ? Icons.desktop_windows
                          : Icons.web_asset,
                    ),
                    title: Text(
                      source.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      source.type == SourceType.Screen ? 'Screen' : 'Window',
                    ),
                    onTap: () => Navigator.pop(dialogContext, source),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not list screens: $error');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Share · แชร์หน้าจอ')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _session == null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'ชื่อเครื่อง เช่น pc1',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'รหัสเชิญ Viewer',
                        suffixIcon: IconButton(
                          onPressed: _scan,
                          icon: const Icon(Icons.qr_code_scanner),
                          tooltip: 'สแกน QR',
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _busy ? null : _start,
                      icon: const Icon(Icons.screen_share),
                      label: Text(_busy ? 'กำลังเริ่ม…' : 'เริ่มแชร์หน้าจอ'),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: Text(
                        'ยินยอมหนึ่งครั้งต่อรอบแชร์เพื่อให้ Viewer ดูและควบคุมเครื่องได้ '
                        'หยุดแชร์เพื่อยกเลิกสิทธิ์ การจับภาพหน้าจอยังต้องยืนยันผ่านระบบปฏิบัติการ',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.screen_share, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      'กำลังแชร์: ${_session!.hostName}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    Text('รหัส Viewer: ${_session!.code}'),
                    const SizedBox(height: 20),
                    FilledButton.tonalIcon(
                      onPressed: _stopSharing,
                      icon: const Icon(Icons.stop),
                      label: const Text('หยุดแชร์'),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    unawaited(_session?.stop());
    unawaited(_disableAndroidBackground());
    super.dispose();
  }
}

class _QrScannerPage extends StatelessWidget {
  const _QrScannerPage();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('สแกน QR Viewer')),
    body: MobileScanner(
      onDetect: (capture) {
        final value = capture.barcodes.firstOrNull?.rawValue;
        if (value != null && value.isNotEmpty) Navigator.pop(context, value);
      },
    ),
  );
}
