import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Sends input only after the Share user has granted control in the app.
class WindowsInput {
  static Future<void> handle(Map<String, dynamic> message) async {
    if (!Platform.isWindows) return;
    final action = message['action'];
    if (action == 'pointer') {
      final x = ((message['x'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
      final y = ((message['y'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
      final phase = message['phase'];
      final button = message['button'];
      var flags = MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE;
      if (phase == 'down') {
        flags =
            flags |
            (button == 'right' ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_LEFTDOWN);
      }
      if (phase == 'up') {
        flags =
            flags |
            (button == 'right' ? MOUSEEVENTF_RIGHTUP : MOUSEEVENTF_LEFTUP);
      }
      {
        final input = calloc<INPUT>();
        try {
          input.ref.type = INPUT_MOUSE;
          input.ref.mi.dx = (x * 65535).round();
          input.ref.mi.dy = (y * 65535).round();
          input.ref.mi.dwFlags = flags;
          SendInput(1, input, sizeOf<INPUT>());
        } finally {
          calloc.free(input);
        }
      }
    } else if (action == 'key') {
      final code = (message['keyCode'] as num?)?.toInt();
      final phase = message['phase'];
      if (code == null || (phase != 'down' && phase != 'up')) return;
      final input = calloc<INPUT>();
      try {
        input.ref.type = INPUT_KEYBOARD;
        input.ref.ki.wVk = VIRTUAL_KEY(code);
        input.ref.ki.dwFlags = phase == 'up'
            ? KEYEVENTF_KEYUP
            : KEYBD_EVENT_FLAGS(0);
        SendInput(1, input, sizeOf<INPUT>());
      } finally {
        calloc.free(input);
      }
    } else if (action == 'text') {
      final text = message['text'] as String? ?? '';
      for (final unit in text.codeUnits) {
        final inputs = calloc<INPUT>(2);
        try {
          inputs[0].type = INPUT_KEYBOARD;
          inputs[0].ki.wScan = unit;
          inputs[0].ki.dwFlags = KEYEVENTF_UNICODE;
          inputs[1].type = INPUT_KEYBOARD;
          inputs[1].ki.wScan = unit;
          inputs[1].ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;
          SendInput(2, inputs, sizeOf<INPUT>());
        } finally {
          calloc.free(inputs);
        }
      }
    }
  }
}
