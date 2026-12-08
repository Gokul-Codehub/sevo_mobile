/// Holds a notification tap until the launch splash has finished.
///
/// The splash runs once per app start. A tap that opens the app from a
/// closed state arrives while the splash is still showing; opening its
/// screen right away would skip the splash (and the splash would then
/// replace that screen with Home). Instead the route is parked here and
/// opened by the splash the moment it hands over to Home.
class LaunchGate {
  LaunchGate._();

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
