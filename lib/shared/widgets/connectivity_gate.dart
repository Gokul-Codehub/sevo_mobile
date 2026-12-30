import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/loading/load_queue.dart';
import '../../core/services/connectivity_service.dart';

/// Mounted once above the entire routed app (see main.dart's
/// `MaterialApp.router(builder: ...)`), alongside [BookingNotificationWatcher].
///
/// Watches [connectivityStatusProvider] and, the instant the device goes
/// offline, overlays [NoInternetScreen] on top of whatever the customer was
/// looking at — no navigation, no route change, nothing pushed onto the
/// back stack to pop. The moment connectivity returns, the overlay is
/// removed automatically and the customer is exactly where they left off.
///
/// Changed: offline no longer covers the whole app with a full-screen page. That hid the saved bookings, orders and
/// Home content the app deliberately keeps for exactly this moment. Now a small non-blocking pill says the phone is
/// offline and the saved data stays usable; screens that have nothing saved show their own "try again" state.
///
/// Deliberately does not block on the very first frame: while the initial
/// connectivity check is still in flight (`AsyncLoading`), the real app is
/// shown as-is rather than flashing a false "offline" state on cold start.
class ConnectivityGate extends ConsumerWidget {
  const ConnectivityGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(connectivityStatusProvider);
    final isOffline = status.valueOrNull == false;
    // Back online: pages that could not load try again by themselves.
    ref.listen<AsyncValue<bool>>(connectivityStatusProvider, (previous, next) {
      if (previous?.valueOrNull == false && next.valueOrNull == true) BackOnline.announce();
    });

    return Stack(
      children: [
        child,
        if (isOffline)
          Positioned(
            top: MediaQuery.of(context).padding.top + 6,
            left: 0,
            right: 0,
            child: const IgnorePointer(
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xE6334155), borderRadius: BorderRadius.all(Radius.circular(20))),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: Text(
                      "You're offline. Showing your saved data.",
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, decoration: TextDecoration.none),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
