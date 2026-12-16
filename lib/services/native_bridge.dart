import 'package:flutter/services.dart';

/// The app's small Android-only bridge (see MainActivity.kt): adding a Wi-Fi
/// network and receiving an image shared from another app. Every call fails
/// safe (false / null), so a missing or older Android side never crashes.
class NativeBridge {
  static const _channel = MethodChannel('qr_toolkit/native');
  static var _ready = false;

  /// Called when another app shares an image while this app is already running.
  static void Function()? onSharedImage;

  /// Called when the home-screen widget or launcher shortcut is tapped while
  /// this app is already running.
  static void Function()? onOpenScan;

  static void init() {
    if (_ready) return;
    _ready = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedImage') onSharedImage?.call();
      if (call.method == 'openScan') onOpenScan?.call();
      return null;
    });
  }

  /// Path of an image another app shared to this one, or null. Returns the
  /// path once; asking again gives null until a new image is shared.
  static Future<String?> takeSharedImage() async {
    try {
      return await _channel.invokeMethod<String>('takeSharedImage');
    } catch (_) {
      return null;
    }
  }

  /// Asks Android to save a Wi-Fi network (the system shows its own
  /// confirmation). False when this phone or network type can't do it.
  static Future<bool> addWifi({
    required String ssid,
    String? password,
    required String security,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('addWifi', {
            'ssid': ssid,
            'password': password,
            'security': security,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openWifiSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openWifiSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}
