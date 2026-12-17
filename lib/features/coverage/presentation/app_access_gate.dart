import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../shared/theme/app_colors.dart';
import '../../addresses/domain/address_notifier.dart' show chooseDeliveryAddress;
import '../../catalog/data/marketplace_catalog_repository.dart' show deliveryPointProvider;
import '../../home/domain/home_flow_mode.dart';
import '../../logistics/domain/logistics_providers.dart'
    show CustomerLocationNotifier, CustomerLocationState, LocationSource, customerLocationProvider;
import '../domain/coverage.dart';
import '../domain/location_settle.dart' show appLocationSettledProvider;
import 'location_popup.dart';
import 'not_served_view.dart';

/// Blinkit-style access rule for the whole app (wraps the bottom-nav shell, so every tab and every page opened from it,
/// including deep links and notification taps):
///  * the app opens at once: Home (the shell) is built and loads in the background, behind a dimmed layer;
///  * LOCATION ON at launch (service on + permission granted): no pop-up. A remembered place opens Home straight away and
///    is refreshed from the phone in the background; with no remembered place the phone is read ("Finding your
///    location...") and used. A customer who chose a saved address or typed a place keeps it, and is only OFFERED the
///    current location (a small bar) when the phone is more than 1 km away from it;
///  * LOCATION OFF / denied / unreadable: the "Deliver to this location?" pop-up blocks the app until a place is chosen
///    or confirmed (current location, manual entry, saved addresses, "Log in" for guests);
///  * while the app is open, switching the phone's location off brings the pop-up back, but only when the place in use
///    came from the phone (a saved address is not taken away);
///  * if we are SURE neither groceries nor services is served at the chosen location, a page says so.
/// An unknown coverage answer (check still running, network down) never blocks.
/// Becomes true 2 seconds after start: how long the remembered place may take to load after a background restore.
final _restoreGraceProvider = FutureProvider<bool>((ref) => Future<bool>.delayed(const Duration(seconds: 2), () => true));

/// Farther than this from the place the customer chose, and the current location is offered (not applied).
const double _kOfferDistanceMeters = 1000;

/// Whether the phone's location is on AND allowed. Read once while the splash plays (the splash waits for it with the
/// rest of its start-up work), so the gate already knows the answer the moment Home appears and can show the pop-up
/// (or not) in the very first frame, together with Home.
final launchDeviceLocationReadyProvider = FutureProvider<bool>((ref) => CustomerLocationNotifier.deviceLocationReady());

enum _Phase { deciding, locating, ask, done }

class AppAccessGate extends ConsumerStatefulWidget {
  const AppAccessGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppAccessGate> createState() => _AppAccessGateState();
}

class _AppAccessGateState extends ConsumerState<AppAccessGate> {
  _Phase _phase = _Phase.deciding;
  CustomerLocationState? _offer;
  Timer? _offerTimer;
  StreamSubscription<ServiceStatus>? _serviceSub;

  @override
  void initState() {
    super.initState();
    if (ref.read(locationPopupDoneProvider)) {
      _phase = _Phase.done; // came back from the background: nothing to decide
    } else if (!_decideNow()) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _decideAtLaunch());
    }
    try {
      _serviceSub = Geolocator.getServiceStatusStream().listen(_onServiceStatus, onError: (_) {});
    } catch (_) {
      // no location service stream on this device: the launch check is all there is
    }
  }

  @override
  void dispose() {
    _offerTimer?.cancel();
    _serviceSub?.cancel();
    super.dispose();
  }

  void _markDone() {
    if (!mounted) return;
    setState(() => _phase = _Phase.done);
    ref.read(locationPopupDoneProvider.notifier).state = true;
  }

  /// The splash already did the waiting: the remembered place is loaded and the phone's location state is known. Then the
  /// answer is given in the very first frame (no dim-only frames before the pop-up), so Home and the pop-up appear
  /// together. Returns false when something is not known yet and the slower path below has to wait for it.
  bool _decideNow() {
    final ready = ref.read(launchDeviceLocationReadyProvider).valueOrNull;
    final settled = ref.read(appLocationSettledProvider).hasValue;
    if (ready == null || !settled) return false;
    if (!ready) {
      _phase = _Phase.ask; // location is off or not allowed: the pop-up
      return true;
    }
    if (ref.read(deliveryPointProvider).label.isNotEmpty) {
      _phase = _Phase.done; // open Home with the remembered place; the provider flag is set right after this frame
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(locationPopupDoneProvider.notifier).state = true;
        unawaited(_refreshInBackground());
      });
      return true;
    }
    return false; // location on but no place yet: read it (slower path, "Finding your location...")
  }

  /// Location on and allowed: no pop-up. Otherwise ask.
  Future<void> _decideAtLaunch() async {
    final loc = ref.read(customerLocationProvider.notifier);
    await loc.ready;
    if (!mounted || ref.read(locationPopupDoneProvider)) return;
    final ready = await CustomerLocationNotifier.deviceLocationReady();
    if (!mounted || ref.read(locationPopupDoneProvider)) return;
    if (!ready) {
      setState(() => _phase = _Phase.ask); // location is off or not allowed: the pop-up
      return;
    }
    if (ref.read(deliveryPointProvider).label.isNotEmpty) {
      _markDone(); // open at once with the remembered place; check the phone in the background
      unawaited(_refreshInBackground());
      return;
    }
    setState(() => _phase = _Phase.locating);
    final fix = await loc.readLiveQuietly();
    if (!mounted) return;
    if (fix != null) {
      loc.adoptLive(fix);
      await chooseDeliveryAddress(ref, null);
      if (!mounted) return;
      _markDone();
    } else {
      setState(() => _phase = _Phase.ask);
    }
  }

  /// The place in use is the phone's own position (not a saved address, not a typed place).
  bool get _placeIsLive {
    final point = ref.read(deliveryPointProvider);
    return point.addressId == null && ref.read(customerLocationProvider).source != LocationSource.manual;
  }

  Future<void> _refreshInBackground() async {
    final loc = ref.read(customerLocationProvider.notifier);
    final fix = await loc.readLiveQuietly();
    if (!mounted || fix == null || fix.latitude == null || fix.longitude == null) return;
    final point = ref.read(deliveryPointProvider);
    final lat = point.lat;
    final lng = point.lng;
    if (lat == null || lng == null) {
      loc.adoptLive(fix);
      return;
    }
    final meters = Geolocator.distanceBetween(lat, lng, fix.latitude!, fix.longitude!);
    if (_placeIsLive) {
      if (meters >= 100) loc.adoptLive(fix); // follows the phone; ignores small GPS drift
      return;
    }
    if (meters >= _kOfferDistanceMeters) {
      setState(() => _offer = fix);
      _offerTimer?.cancel();
      _offerTimer = Timer(const Duration(seconds: 15), () {
        if (mounted) setState(() => _offer = null);
      });
    }
  }

  void _onServiceStatus(ServiceStatus status) {
    if (status != ServiceStatus.disabled || !mounted) return;
    if (!ref.read(locationPopupDoneProvider) || !_placeIsLive) return; // already asking, or the place is not the phone's
    // Location was switched off while the app is open and the place in use came from the phone: ask again.
    setState(() {
      _offer = null;
      _phase = _Phase.ask;
    });
    ref.read(locationPopupDoneProvider.notifier).state = false;
  }

  Future<void> _acceptOffer() async {
    final fix = _offer;
    if (fix == null) return;
    _offerTimer?.cancel();
    setState(() => _offer = null);
    ref.read(customerLocationProvider.notifier).adoptLive(fix);
    await chooseDeliveryAddress(ref, null);
  }

  Widget _offerBar(String currentLabel) {
    return Positioned(
      left: 12,
      right: 12,
      bottom: 92,
      child: SafeArea(
        top: false,
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
            child: Row(
              children: [
                const Icon(Icons.my_location_rounded, color: AppColors.navy, size: 22),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('You seem to be somewhere else',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.navy)),
                      SizedBox(height: 2),
                      Text('Deliver to your current location instead?',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.3)),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _offerTimer?.cancel();
                    setState(() => _offer = null);
                  },
                  child: const Text('Keep', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                ),
                FilledButton(
                  onPressed: _acceptOffer,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.navy,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    minimumSize: const Size(0, 38),
                  ),
                  child: const Text('Deliver here', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stack({required bool popup, required bool noPlaceYet, Widget? overlay, bool dim = false, bool lock = false}) => PopScope(
        canPop: !(popup || lock),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (popup) Positioned.fill(child: ColoredBox(color: Color(noPlaceYet ? 0xB3000000 : 0x99000000))),
            if (popup) const Positioned.fill(child: LocationPopup()),
            if (!popup && dim) const Positioned.fill(child: ColoredBox(color: Color(0x99000000))),
            if (overlay != null) overlay,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final point = ref.watch(deliveryPointProvider);
    // `_phase == done` covers the one frame before the provider flag is set (see _decideNow).
    final popupDone = ref.watch(locationPopupDoneProvider) || _phase == _Phase.done;

    if (!popupDone) {
      if (_phase == _Phase.deciding) return _stack(popup: false, noPlaceYet: true, dim: true, lock: true);
      if (_phase == _Phase.locating) {
        return _stack(
          popup: false,
          noPlaceYet: true,
          dim: true,
          lock: true,
          overlay: const Center(
            child: Material(
              borderRadius: BorderRadius.all(Radius.circular(16)),
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
                    SizedBox(width: 14),
                    Text('Finding your location…', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.navy)),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return _stack(popup: true, noPlaceYet: point.label.isEmpty);
    }

    // Back from the background: the remembered place is read from the phone's storage, which takes a moment. Give
    // it that moment; if there is still no place after it, ask for one (never the "no location" page here).
    if (point.label.isEmpty && ref.watch(restoredFromBackgroundProvider)) {
      final waited = ref.watch(_restoreGraceProvider).valueOrNull ?? false;
      return _stack(popup: waited, noPlaceYet: true);
    }

    if (point.label.isEmpty) {
      final mode = ref.watch(homeFlowModeProvider);
      return _stack(popup: false, noPlaceYet: false, overlay: Positioned.fill(child: NotServedView(key: const ValueKey('no-location'), info: NotServed(mode: mode), noLocation: true)), lock: false);
    }
    final c = ref.watch(areaCoverageProvider);
    if (c.services == Coverage.no && c.groceries == Coverage.no) {
      final mode = ref.watch(homeFlowModeProvider);
      return _stack(popup: false, noPlaceYet: false, overlay: Positioned.fill(child: NotServedView(key: ValueKey('blocked|${point.key}'), info: NotServed(mode: mode, message: c.messageOf(mode)))));
    }
    return _stack(popup: false, noPlaceYet: false, overlay: _offer != null ? _offerBar(point.label) : null);
  }
}
