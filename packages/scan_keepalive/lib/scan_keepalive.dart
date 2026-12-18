import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps a long on-device scan running while the app is in the background.
/// Android: a foreground service with a progress notification and a Stop
/// button. Other platforms: no-op.
class ScanKeepAlive {
  ScanKeepAlive._();

  static const _channel = MethodChannel('scan_keepalive');
  static void Function()? _onStop;

  static bool get _supported => Platform.isAndroid;

  /// [onStopRequested] runs when the user taps Stop in the notification.
  static Future<bool> start({
    required String title,
    required String text,
    void Function()? onStopRequested,
  }) async {
    if (!_supported) return false;
    _onStop = onStopRequested;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopRequested') _onStop?.call();
    });
    try {
      return await _channel.invokeMethod<bool>('start', {'title': title, 'text': text}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> update({required String title, required String text, int done = 0, int total = 0}) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('update', {'title': title, 'text': text, 'done': done, 'total': total});
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!_supported) return;
    _onStop = null;
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }
}
