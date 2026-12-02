import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'app_config.dart';
import 'windows_input.dart';

final _uuid = const Uuid();
final _supabase = Supabase.instance.client;
final _secureRandom = math.Random.secure();

String newInviteCode() =>
    (100000000 + _secureRandom.nextInt(900000000)).toString();

class ViewerRoomSession extends ChangeNotifier {
  ViewerRoomSession({required this.code, required this.viewerName});

  final String code;
  final String viewerName;
  final String viewerId = _uuid.v4();
  final Map<String, RemotePeerSession> peers = {};
  final Map<String, List<RTCIceCandidate>> _earlyCandidates = {};
  RealtimeChannel? _channel;
  bool _disposed = false;

  Future<void> start() async {
    final channel = _supabase.channel('room-$code');
    channel
      ..onBroadcast(
        event: 'share-ready',
        callback: (payload, [ref]) {
          final shareId = payload['shareId'] as String?;
          if (shareId != null && shareId.isNotEmpty && !_disposed) {
            unawaited(
              _send('viewer-join', {
                'viewerId': viewerId,
                'name': viewerName,
                'shareId': shareId,
              }),
            );
          }
        },
      )
      ..onBroadcast(
        event: 'offer',
        callback: (payload, [ref]) =>
            unawaited(_handleOffer(Map<String, dynamic>.from(payload))),
      )
      ..onBroadcast(
        event: 'ice',
        callback: (payload, [ref]) =>
            unawaited(_handleIce(Map<String, dynamic>.from(payload))),
      )
      ..onBroadcast(
        event: 'denied',
        callback: (payload, [ref]) {
          if (payload['to'] == viewerId)
            _removePeer(
              payload['shareId'] as String?,
              'เครื่อง Share ปฏิเสธการเชื่อมต่อ',
            );
        },
      )
      ..onBroadcast(
        event: 'bye',
        callback: (payload, [ref]) {
          if (payload['from'] == 'host')
            _removePeer(
              payload['shareId'] as String?,
              'เครื่อง Share หยุดแชร์แล้ว',
            );
        },
      );
    _channel = channel;
    channel.subscribe();
  }

  Future<void> _send(String event, Map<String, dynamic> payload) async {
    final channel = _channel;
    if (channel != null && !_disposed)
      await channel.sendBroadcastMessage(event: event, payload: payload);
  }

  Future<void> _handleOffer(Map<String, dynamic> payload) async {
    final shareId = payload['shareId'] as String?;
    if (_disposed ||
        payload['to'] != viewerId ||
        shareId == null ||
        peers.containsKey(shareId))
      return;
    if (peers.length >= 12) {
      await _send('denied', {'to': viewerId, 'shareId': shareId});
      return;
    }
    final pc = await createPeerConnection({'iceServers': AppConfig.iceServers});
    final peer = RemotePeerSession(shareId: shareId, pc: pc);
    peers[shareId] = peer;
    notifyListeners();
    try {
      await peer.initialize(
        (candidate) => _send('ice', {
          'from': viewerId,
          'to': payload['from'],
          'shareId': shareId,
          'candidate': candidate.toMap(),
        }),
      );
      peer.onDataMessage = (message) => _handleHostMessage(peer, message);
      peer.pc.onTrack = (event) {
        if (event.streams.isNotEmpty)
          peer.renderer.srcObject = event.streams.first;
        peer.videoTrack = event.track;
        peer.notifyListeners();
      };
      peer.pc.onConnectionState = (state) {
        peer.connectionState = state.name
            .replaceAll('RTCPeerConnectionState', '')
            .toLowerCase();
        peer.notifyListeners();
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          _removePeer(shareId, 'การเชื่อมต่อขาดหาย');
        }
      };
      final sdp = payload['sdp'];
      if (sdp is! Map) throw const FormatException('รูปแบบ SDP ไม่ถูกต้อง');
      await peer.pc.setRemoteDescription(
        RTCSessionDescription(
          sdp['sdp'] as String?,
          sdp['type'] as String? ?? 'offer',
        ),
      );
      peer.hasRemoteDescription = true;
      for (final candidate
          in _earlyCandidates.remove(shareId) ?? const <RTCIceCandidate>[]) {
        try {
          await peer.pc.addCandidate(candidate);
        } catch (_) {}
      }
      final answer = await peer.pc.createAnswer();
      await peer.pc.setLocalDescription(answer);
      await _send('answer', {
        'from': viewerId,
        'to': payload['from'],
        'shareId': shareId,
        'sdp': answer.toMap(),
      });
    } catch (error) {
      _removePeer(shareId, 'เชื่อมต่อเครื่องนี้ไม่ได้: $error');
    }
  }

  Future<void> _handleIce(Map<String, dynamic> payload) async {
    if (_disposed || payload['to'] != viewerId || payload['candidate'] is! Map)
      return;
    final shareId = payload['shareId'] as String?;
    if (shareId == null) return;
    final map = Map<String, dynamic>.from(payload['candidate'] as Map);
    final candidate = RTCIceCandidate(
      map['candidate'] as String?,
      map['sdpMid'] as String?,
      map['sdpMLineIndex'] as int?,
    );
    final peer = peers[shareId];
    if (peer == null || !peer.hasRemoteDescription) {
      (_earlyCandidates[shareId] ??= []).add(candidate);
      return;
    }
    try {
      await peer.pc.addCandidate(candidate);
    } catch (_) {}
  }

  void _handleHostMessage(
    RemotePeerSession peer,
    Map<String, dynamic> message,
  ) {
    if (message['type'] == 'hello') {
      final name = (message['name'] as String?)?.trim();
      peer.name = name?.isNotEmpty == true
          ? name!
          : 'Share ${peer.shareId.substring(0, 5)}';
      peer.controlSupported = message['controlSupported'] == true;
      if (!peer.controlSupported) {
        peer.status = 'Remote input is supported on Windows Share hosts';
      }
    } else if (message['type'] == 'control-result') {
      peer.controlGranted = message['allowed'] == true;
      peer.controlPending = false;
      peer.status = peer.controlGranted
          ? 'ควบคุมได้'
          : 'ไม่ได้รับอนุญาตให้ควบคุม';
    } else if (message['type'] == 'system-result') {
      peer.status = message['message'] as String? ?? 'ระบบตอบรับคำสั่งแล้ว';
    }
    peer.notifyListeners();
  }

  void _removePeer(String? shareId, [String? reason]) {
    if (shareId == null) return;
    final peer = peers.remove(shareId);
    if (peer == null) return;
    if (reason != null) peer.status = reason;
    unawaited(peer.dispose());
    notifyListeners();
  }

  Future<void> closePeer(RemotePeerSession peer) async {
    await _send('bye', {
      'from': viewerId,
      'to': peer.shareId,
      'shareId': peer.shareId,
    });
    _removePeer(peer.shareId);
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    for (final peer in peers.values.toList()) {
      await peer.dispose();
    }
    peers.clear();
    final channel = _channel;
    if (channel != null) await channel.unsubscribe();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

class RemotePeerSession extends ChangeNotifier {
  RemotePeerSession({required this.shareId, required this.pc})
    : renderer = RTCVideoRenderer();

  final String shareId;
  final RTCPeerConnection pc;
  final RTCVideoRenderer renderer;
  RTCDataChannel? dataChannel;
  MediaStreamTrack? videoTrack;
  String name = 'กำลังเชื่อมต่อ…';
  String status = 'รอภาพจากเครื่อง Share';
  String connectionState = 'new';
  bool controlPending = false;
  bool controlGranted = false;
  bool controlSupported = false;
  bool _hasRemoteDescription = false;
  Uint8List? frozenFrame;
  bool get hasRemoteDescription => _hasRemoteDescription;
  set hasRemoteDescription(bool value) => _hasRemoteDescription = value;
  void Function(Map<String, dynamic>)? onDataMessage;

  Future<void> initialize(void Function(RTCIceCandidate) onCandidate) async {
    await renderer.initialize();
    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null) onCandidate(candidate);
    };
    pc.onDataChannel = (channel) {
      dataChannel = channel;
      channel.onMessage = (message) {
        if (message.isBinary) return;
        try {
          final parsed = jsonDecode(message.text);
          if (parsed is Map)
            onDataMessage?.call(Map<String, dynamic>.from(parsed));
        } catch (_) {}
      };
      notifyListeners();
    };
  }

  void sendControl(Map<String, dynamic> message) {
    final channel = dataChannel;
    if (channel?.state == RTCDataChannelState.RTCDataChannelOpen) {
      channel!.send(RTCDataChannelMessage(jsonEncode(message)));
    }
  }

  void requestControl() {
    controlPending = true;
    notifyListeners();
    sendControl({'type': 'control-request'});
  }

  void sendPointer(
    String action,
    double dx,
    double dy,
    double x,
    double y, {
    String? button,
    String? phase,
  }) {
    if (!controlGranted) return;
    sendControl({
      'type': 'control',
      'action': action,
      'x': x.clamp(0.0, 1.0),
      'y': y.clamp(0.0, 1.0),
      'button': button,
      'phase': phase,
    });
  }

  Future<void> freeze() async {
    final track = videoTrack;
    if (track == null || frozenFrame != null) return;
    try {
      frozenFrame = (await track.captureFrame()).asUint8List();
      notifyListeners();
    } catch (_) {}
  }

  void unfreeze() {
    frozenFrame = null;
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    try {
      await pc.close();
    } catch (_) {}
    try {
      await renderer.dispose();
    } catch (_) {}
    try {
      await dataChannel?.close();
    } catch (_) {}
    try {
      await videoTrack?.stop();
    } catch (_) {}
    super.dispose();
  }
}

class ShareHostSession {
  ShareHostSession({
    required this.code,
    required this.hostName,
    required this.allowViewer,
    required this.askSystemAction,
    this.onStopped,
  });

  final String code;
  final String hostName;
  final Future<bool> Function(String viewerName) allowViewer;
  final Future<bool> Function(String command) askSystemAction;
  final Future<void> Function()? onStopped;
  final String shareId = _uuid.v4();
  final Map<String, _HostPeer> peers = {};
  final Set<String> _pendingViewers = {};
  RealtimeChannel? _channel;
  MediaStream? localStream;
  Timer? _readyTimer;
  bool _stopped = false;

  Future<void> start({DesktopCapturerSource? desktopSource}) async {
    final videoConstraints = desktopSource == null
        ? <String, dynamic>{
            'frameRate': 20,
            'width': {'max': 1920},
          }
        : <String, dynamic>{
            'deviceId': {'exact': desktopSource.id},
            'mandatory': {'frameRate': 20.0},
          };
    localStream = await navigator.mediaDevices.getDisplayMedia({
      'video': videoConstraints,
      'audio': false,
    });
    final channel = _supabase.channel('room-$code');
    channel
      ..onBroadcast(
        event: 'viewer-join',
        callback: (payload, [ref]) {
          if (payload['shareId'] == shareId)
            unawaited(_onViewerJoin(Map<String, dynamic>.from(payload)));
        },
      )
      ..onBroadcast(
        event: 'answer',
        callback: (payload, [ref]) {
          if (payload['shareId'] == shareId)
            unawaited(_onAnswer(Map<String, dynamic>.from(payload)));
        },
      )
      ..onBroadcast(
        event: 'ice',
        callback: (payload, [ref]) {
          if (payload['shareId'] == shareId)
            unawaited(_onIce(Map<String, dynamic>.from(payload)));
        },
      )
      ..onBroadcast(
        event: 'bye',
        callback: (payload, [ref]) {
          if (payload['shareId'] == shareId && payload['from'] != 'host')
            _removeHostPeer(payload['from'] as String?);
        },
      );
    _channel = channel;
    channel.subscribe();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _announceReady();
    _readyTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_stopped) unawaited(_announceReady());
    });
    final tracks = localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (tracks.isNotEmpty) tracks.first.onEnded = stop;
  }

  Future<void> _announceReady() =>
      _send('share-ready', {'shareId': shareId, 'name': hostName});
  Future<void> _send(String event, Map<String, dynamic> payload) async {
    final channel = _channel;
    if (channel != null && !_stopped)
      await channel.sendBroadcastMessage(event: event, payload: payload);
  }

  Future<void> _onViewerJoin(Map<String, dynamic> payload) async {
    final viewerId = payload['viewerId'] as String?;
    if (_stopped ||
        viewerId == null ||
        peers.containsKey(viewerId) ||
        !_pendingViewers.add(viewerId)) {
      return;
    }
    final viewerName = payload['name'] as String? ?? 'Viewer';
    try {
      await _acceptViewer(viewerId, viewerName);
    } finally {
      _pendingViewers.remove(viewerId);
    }
  }

  Future<void> _acceptViewer(String viewerId, String viewerName) async {
    if (!await allowViewer(viewerName) || _stopped) {
      await _send('denied', {'to': viewerId, 'shareId': shareId});
      return;
    }
    final pc = await createPeerConnection({'iceServers': AppConfig.iceServers});
    final data = await pc.createDataChannel('ctrl', RTCDataChannelInit());
    final peer = _HostPeer(
      viewerId: viewerId,
      name: viewerName,
      pc: pc,
      dataChannel: data,
    );
    peers[viewerId] = peer;
    data.onMessage = (message) {
      if (!message.isBinary) unawaited(_handleDataMessage(peer, message.text));
    };
    data.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen) {
        // The Share user gave one explicit consent before this session began.
        // Apply it to each viewer that joins while this share is active.
        peer.controlAllowed = Platform.isWindows;
        data.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'hello',
              'name': hostName,
              'controlSupported': Platform.isWindows,
            }),
          ),
        );
        data.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'control-result',
              'allowed': peer.controlAllowed,
            }),
          ),
        );
      }
    };
    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null)
        unawaited(
          _send('ice', {
            'from': 'host',
            'to': viewerId,
            'shareId': shareId,
            'candidate': candidate.toMap(),
          }),
        );
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed)
        _removeHostPeer(viewerId);
    };
    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await pc.addTrack(track, localStream!);
    }
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _send('offer', {
      'from': shareId,
      'to': viewerId,
      'shareId': shareId,
      'sdp': offer.toMap(),
    });
  }

  Future<void> _onAnswer(Map<String, dynamic> payload) async {
    final peer = peers[payload['from']];
    final sdp = payload['sdp'];
    if (peer == null || sdp is! Map) return;
    try {
      await peer.pc.setRemoteDescription(
        RTCSessionDescription(
          sdp['sdp'] as String?,
          sdp['type'] as String? ?? 'answer',
        ),
      );
      peer.hasRemoteDescription = true;
      for (final candidate in peer.pendingCandidates) {
        try {
          await peer.pc.addCandidate(candidate);
        } catch (_) {}
      }
      peer.pendingCandidates.clear();
    } catch (_) {}
  }

  Future<void> _onIce(Map<String, dynamic> payload) async {
    final peer = peers[payload['from']];
    final raw = payload['candidate'];
    if (peer == null || raw is! Map) return;
    final map = Map<String, dynamic>.from(raw);
    final candidate = RTCIceCandidate(
      map['candidate'] as String?,
      map['sdpMid'] as String?,
      map['sdpMLineIndex'] as int?,
    );
    if (!peer.hasRemoteDescription) {
      peer.pendingCandidates.add(candidate);
    } else {
      try {
        await peer.pc.addCandidate(candidate);
      } catch (_) {}
    }
  }

  Future<void> _handleDataMessage(_HostPeer peer, String raw) async {
    Map<String, dynamic> message;
    try {
      message = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    if (message['type'] == 'control-request') {
      peer.dataChannel.send(
        RTCDataChannelMessage(
          jsonEncode({
            'type': 'control-result',
            'allowed': peer.controlAllowed,
          }),
        ),
      );
      return;
    }
    if (message['type'] != 'control' || !peer.controlAllowed) return;
    final action = message['action'];
    if (action == 'pointer' ||
        action == 'wheel' ||
        action == 'key' ||
        action == 'text') {
      await WindowsInput.handle(message);
    } else if (action == 'system' &&
        (message['command'] == 'shutdown' || message['command'] == 'restart')) {
      final command = message['command'] as String;
      if (!await askSystemAction(command)) {
        peer.dataChannel.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'system-result',
              'message': 'ผู้ใช้ที่เครื่อง Share ปฏิเสธคำสั่ง',
            }),
          ),
        );
      } else if (!Platform.isWindows) {
        peer.dataChannel.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'system-result',
              'message': 'คำสั่งนี้รองรับเฉพาะ Windows',
            }),
          ),
        );
      } else {
        final args = command == 'shutdown'
            ? ['/s', '/t', '30']
            : ['/r', '/t', '30'];
        await Process.start(
          'shutdown.exe',
          args,
          mode: ProcessStartMode.detached,
        );
        peer.dataChannel.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'system-result',
              'message': 'ส่งคำสั่งแล้ว · ยกเลิกได้ด้วย shutdown /a',
            }),
          ),
        );
      }
    }
  }

  void _removeHostPeer(String? viewerId) {
    if (viewerId == null) return;
    final peer = peers.remove(viewerId);
    if (peer != null) unawaited(peer.dispose());
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _readyTimer?.cancel();
    final channel = _channel;
    if (channel != null)
      await channel.sendBroadcastMessage(
        event: 'bye',
        payload: {'from': 'host', 'shareId': shareId},
      );
    for (final peer in peers.values.toList()) {
      await peer.dispose();
    }
    peers.clear();
    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    localStream?.dispose();
    if (channel != null) await channel.unsubscribe();
    await onStopped?.call();
  }
}

class _HostPeer {
  _HostPeer({
    required this.viewerId,
    required this.name,
    required this.pc,
    required this.dataChannel,
  });
  final String viewerId;
  final String name;
  final RTCPeerConnection pc;
  final RTCDataChannel dataChannel;
  final List<RTCIceCandidate> pendingCandidates = [];
  bool hasRemoteDescription = false;
  bool controlAllowed = false;
  Future<void> dispose() async {
    try {
      await dataChannel.close();
    } catch (_) {}
    try {
      await pc.close();
    } catch (_) {}
  }
}
