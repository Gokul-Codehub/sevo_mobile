import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catalog/data/marketplace_catalog_repository.dart' show deliveryPointProvider;
import '../../home/domain/home_flow_mode.dart';
import '../domain/coverage.dart';
import 'location_popup.dart';
import 'not_served_view.dart';

/// Blinkit-style access rule for the whole app (wraps the bottom-nav shell, so every tab and every page opened from it,
/// including deep links and notification taps):
///  * the app opens at once: Home (the shell) is built and loads in the background, behind a dimmed layer, so by the time
///    the customer has chosen a place its content is already there;
///  * the "Deliver to this location?" pop-up sits on top of it on EVERY app open and blocks the app until a place is
///    chosen or confirmed (the pop-up offers current location, manual entry, saved addresses, and "Log in" for guests);
///    signing in does not close it: the customer is still asked to select or confirm the location afterwards;
///  * if we are SURE neither groceries nor services is served at the chosen location, a page says so.
/// An unknown coverage answer (check still running, network down) never blocks.
class AppAccessGate extends ConsumerWidget {
  const AppAccessGate({super.key, required this.child});

  final Widget child;

  Widget _withPopup({required bool show, required bool noPlaceYet}) => PopScope(
        canPop: !show,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (show) Positioned.fill(child: ColoredBox(color: Color(noPlaceYet ? 0xB3000000 : 0x99000000))),
            if (show) const Positioned.fill(child: LocationPopup()),
          ],
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final point = ref.watch(deliveryPointProvider);
    final popupDone = ref.watch(locationPopupDoneProvider);

    if (!popupDone) return _withPopup(show: true, noPlaceYet: point.label.isEmpty);

    if (point.label.isEmpty) {
      final mode = ref.watch(homeFlowModeProvider);
      return NotServedView(key: const ValueKey('no-location'), info: NotServed(mode: mode), noLocation: true);
    }
    final c = ref.watch(areaCoverageProvider);
    if (c.services == Coverage.no && c.groceries == Coverage.no) {
      final mode = ref.watch(homeFlowModeProvider);
      return NotServedView(key: ValueKey('blocked|${point.key}'), info: NotServed(mode: mode, message: c.messageOf(mode)));
    }
    return _withPopup(show: false, noPlaceYet: false);
  }
}
