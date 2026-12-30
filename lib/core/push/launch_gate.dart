import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Holds a notification tap until the launch splash has finished.
///
/// The splash runs once per app start. A tap that opens the app from a
/// closed state arrives while the splash is still showing; opening its
/// screen right away would skip the splash (and the splash would then
/// replace that screen with Home). Instead the route is parked here and
/// opened by the splash the moment it hands over to Home.
class LaunchGate {
  LaunchGate._();

  static bool _restoredFromBackground = false;

  /// True for the whole run when Android brought the app back after closing it in the background.
  static bool get wasRestored => _wasRestored;
  static bool _wasRestored = false;

  /// Asks Android whether this start is the app coming back after the system closed it in the background (same
  /// visit) rather than a real launch. Android only; anything else (iOS, web, an error) counts as a real launch.
  static Future<void> detectRestore() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      _restoredFromBackground = await const MethodChannel('sevoniq/launch')
              .invokeMethod<bool>('wasRestored')
              .timeout(const Duration(milliseconds: 400)) ??
          false;
    } catch (_) {
      _restoredFromBackground = false;
    }
    _wasRestored = _restoredFromBackground;
  }

  /// Read once (and cleared): a later in-app restart (logout, session expiry) is a fresh start again.
  static bool takeRestoredFromBackground() {
    final r = _restoredFromBackground;
    _restoredFromBackground = false;
    return r;
  }

  /// True once the splash has handed over to Home (or was deliberately skipped).
  static bool splashDone = false;

  static String? _pending;
  static void Function(String route)? _open;

  /// Registered by whoever knows how to open a route (push manager).
  static void register(void Function(String route) open) => _open = open;

  /// Returns true when the route was parked (caller must not navigate).
  static bool hold(String route, [void Function(String route)? open]) {
    if (splashDone) return false;
    _pending = route;
    if (open != null) _open = open;
    return true;
  }

  /// Called by the splash right after it opens Home.
  static void release() {
    splashDone = true;
    final route = _pending;
    _pending = null;
    if (route != null) _open?.call(route);
  }
}
