import 'dart:io';
import 'package:flutter/services.dart';

/// Blocks screenshots / screen recording / recent-apps thumbnails (Android FLAG_SECURE).
/// The native side is added by app/tool/setup_android.sh. On other platforms this is a no-op.
class ScreenGuard {
  static const _ch = MethodChannel('safedox/secure');

  static Future<void> enable() => _call('enable');
  static Future<void> disable() => _call('disable');

  static Future<void> _call(String m) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod(m);
    } catch (_) {
      // channel missing (e.g. running in a test) — never crash because of this
    }
  }
}
