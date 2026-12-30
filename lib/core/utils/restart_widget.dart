import 'package:flutter/material.dart';

/// Wraps the whole app so any screen can force a full app reload — every
/// provider, every cached value, every route reset back to a cold start —
/// without actually killing and relaunching the OS process.
///
/// Added 2026-09-19 per explicit request ("In at home page only if user
/// swipe down make it reload the entire applicaiton...once"): Home's
/// pull-to-refresh calls [RestartWidget.restartApp] instead of just
/// re-fetching its own data, which is what a plain `RefreshIndicator` would
/// otherwise do. This is deliberately app-wide (not scoped to Home's own
/// providers) because "reload the entire application" was explicit and
/// literal — everything remounts from `main.dart`'s `ProviderScope` down,
/// exactly like a cold start, the next time it's needed elsewhere too.
///
/// How it works: the old app is taken off the screen completely for one frame, and only then is a new one built.
/// The two steps matter. Swapping old for new in a single frame let the new app pick up the old one's navigator
/// (`rootNavigatorKey` / `shellNavigatorKey` are app-wide GlobalKeys): the old bottom bar was still leaving while the
/// new one came in, both with the same GlobalKeys, and the app broke right after "Log Out" (2026-12-30).
/// See `main.dart` for where this wraps `ProviderScope`.
class RestartWidget extends StatefulWidget {
  const RestartWidget({super.key, required this.child});

  final Widget child;

  /// Call from anywhere under this widget (e.g. a `RefreshIndicator`'s
  /// `onRefresh`) to trigger the full reload.
  ///
  /// [skipSplash] reopens straight on Home (a logout / session reset should not replay the launch splash) and
  /// [notice] is shown once on the screen that opens (for example "Your session has expired").
  static void restartApp(BuildContext context, {bool skipSplash = false, String? notice}) {
    skipSplashOnce = skipSplash;
    noticeAfterRestart = notice;
    context.findAncestorStateOfType<_RestartWidgetState>()?._restart();
  }

  /// Read-and-clear by the splash screen / Home after a restart.
  static bool skipSplashOnce = false;
  static String? noticeAfterRestart;

  @override
  State<RestartWidget> createState() => _RestartWidgetState();
}

class _RestartWidgetState extends State<RestartWidget> {
  Key _key = UniqueKey();

  /// True for the one frame in which the old app is gone and the new one is not there yet.
  bool _clearing = false;

  void _restart() {
    if (_clearing) return; // already restarting (for example a logout and an ended session at the same moment)
    setState(() => _clearing = true);
    // Runs after the frame that removed the old app: its pages, providers and GlobalKeys are released by then.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _key = UniqueKey();
        _clearing = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_clearing) return const ColoredBox(color: Colors.white, child: SizedBox.expand());
    return KeyedSubtree(
      key: _key,
      child: widget.child,
    );
  }
}
