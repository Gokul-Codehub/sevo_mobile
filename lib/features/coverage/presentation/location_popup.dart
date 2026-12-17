import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/push/launch_gate.dart';
import '../../../core/utils/location_gate.dart' show useCurrentLocationWithHelp;
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/common_widgets.dart' show ShimmerBox;
import '../../addresses/domain/address_models.dart' show Address;
import '../../addresses/domain/address_notifier.dart' show addressListProvider, chooseDeliveryAddress;
import '../../booking/domain/cart_notifier.dart' show isUserAuthenticatedProvider;
import '../../logistics/domain/logistics_providers.dart' show customerLocationProvider;
import 'inline_location_search.dart';
import '../../auth/domain/auth_notifier.dart';
import '../../catalog/data/marketplace_catalog_repository.dart';
import '../data/coverage_repository.dart';
import '../domain/coverage.dart';

/// True when this start is Android bringing the app back after closing it in the background (the customer only
/// switched to another app). Read once per app run; an in-app restart (logout, session expiry) counts as fresh.
final restoredFromBackgroundProvider = Provider<bool>((ref) => LaunchGate.takeRestoredFromBackground());

/// True once the customer has finished the "where should we deliver?" pop-up for this run of the app. It starts false
/// on every real launch, so the pop-up appears every time the app is opened - but not when the customer merely
/// switched to another app and back (even if Android closed SEVONIQ meanwhile to free memory).
final locationPopupDoneProvider = StateProvider<bool>((ref) => ref.read(restoredFromBackgroundProvider));

/// The Blinkit-style location pop-up shown on every app open (see AppAccessGate). Two choices: use the current
/// location, or enter it manually. The chosen place is checked right here: if neither groceries nor services reach
/// it, the pop-up says so and stays (the customer can only pick another place or ask to be notified). Otherwise it
/// closes and the app opens. An unknown answer (check slow, network down) never blocks.
class LocationPopup extends ConsumerStatefulWidget {
  const LocationPopup({super.key});

  @override
  ConsumerState<LocationPopup> createState() => _LocationPopupState();
}

class _LocationPopupState extends ConsumerState<LocationPopup> {
  /// The customer has chosen (or confirmed) a place; the coverage of it is now being checked.
  bool _acted = false;
  bool _checkTimedOut = false;
  bool _finished = false;
  bool _locating = false;

  /// The search bar is in use: the pop-up shows only the bar and its results.
  bool _searchActive = false;
  final GlobalKey _searchKey = GlobalKey();
  String? _locateError;
  Timer? _checkTimer;

  final _phone = TextEditingController();
  bool _sending = false;
  bool _notified = false;
  String? _notifyError;

  @override
  void dispose() {
    _checkTimer?.cancel();
    _phone.dispose();
    super.dispose();
  }

  void _markActed() {
    _checkTimer?.cancel();
    _checkTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _checkTimedOut = true);
    });
    setState(() {
      _acted = true;
      _checkTimedOut = false;
      _locateError = null;
      _notified = false;
      _notifyError = null;
    });
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(locationPopupDoneProvider.notifier).state = true;
    });
  }

  Future<void> _useCurrent() async {
    setState(() {
      _locating = true;
      _locateError = null;
    });
    final ok = await useCurrentLocationWithHelp(context, ref);
    if (ok) await chooseDeliveryAddress(ref, null);
    if (!mounted) return;
    setState(() => _locating = false);
    if (ok) {
      _markActed();
    } else {
      setState(() => _locateError = "We couldn't get your location. Try again, or enter it manually.");
    }
  }

  /// Guests can sign in from here. The pop-up stays after sign-in (it only closes when a place is chosen), so a customer who
  /// just logged in is still asked to select or confirm the delivery location.
  void _openLogin() => GoRouter.of(context).push('/login');

  /// A place picked from the search bar: it becomes the delivery place and its coverage is checked, as before.
  Future<void> _pickedFromSearch(String label, String pincode, double lat, double lng) async {
    ref.read(customerLocationProvider.notifier).setManualLocation(label, pincode, latitude: lat, longitude: lng);
    await chooseDeliveryAddress(ref, null); // a chosen place replaces the saved address
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _searchActive = false);
    _markActed();
  }

  Future<void> _notifyMe(DeliveryPoint point) async {
    final user = ref.read(currentUserProvider);
    final accountPhone = (user?.phone ?? '').replaceAll(RegExp(r'\D'), '');
    final typed = _phone.text.trim();
    if (accountPhone.length < 10 && !RegExp(r'^[6-9]\d{9}$').hasMatch(typed)) {
      setState(() => _notifyError = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (point.lat == null || point.lng == null) return;
    setState(() {
      _sending = true;
      _notifyError = null;
    });
    final repo = ref.read(coverageRepositoryProvider);
    var anyOk = false;
    String? failure;
    for (final vertical in const ['groceries', 'services']) {
      final result = await repo.notifyMe(
        vertical: vertical,
        lat: point.lat!,
        lng: point.lng!,
        phone: accountPhone.length >= 10 ? null : typed,
        pincode: point.pincode,
        areaLabel: point.label,
      );
      switch (result) {
        case Success():
          anyOk = true;
        case Failure(:final error):
          failure = error.message;
      }
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (anyOk) {
        _notified = true;
      } else {
        _notifyError = failure ?? 'Could not save that. Please try again.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final point = ref.watch(deliveryPointProvider);
    final coverage = ref.watch(areaCoverageProvider);
    final checking = ref.watch(servicesCoverageProvider).isLoading || ref.watch(deliveryZoneProvider).isLoading;
    final blocked = coverage.services == Coverage.no && coverage.groceries == Coverage.no;

    Widget card;
    if (_acted && point.label.isNotEmpty) {
      if (blocked) {
        card = _notServedCard(point);
      } else if (checking && !_checkTimedOut) {
        card = _checkingCard(point);
      } else {
        _finish();
        card = _checkingCard(point);
      }
    } else {
      card = _chooseCard(point, blocked: blocked);
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: Material(
          color: Colors.white,
          elevation: 12,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: const Color(0xFFD1D5DB), borderRadius: BorderRadius.circular(4))),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.topCenter,
                    child: card,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const Color _yellow = Color(0xFFFFCC21);
  static const Color _cream = Color(0xFFFFF7DC);
  static const Color _ink = Color(0xFF111827);

  IconData _typeIcon(String type) => switch (type.toLowerCase()) {
        'home' => Icons.home_outlined,
        'work' || 'office' => Icons.work_outline_rounded,
        _ => Icons.place_outlined,
      };

  /// Small flat illustration (buildings, bushes, scooter, pin) drawn with widgets, so it needs no image asset.
  Widget _illustration() {
    return SizedBox(
      width: 118,
      height: 92,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 8, bottom: 12, child: Container(width: 40, height: 46, decoration: BoxDecoration(color: const Color(0xFFFCEFC4), borderRadius: BorderRadius.circular(5)))),
          Positioned(right: 4, bottom: 12, child: Container(width: 34, height: 38, decoration: BoxDecoration(color: const Color(0xFFFCEFC4), borderRadius: BorderRadius.circular(5)))),
          Positioned(left: 0, bottom: 6, child: Container(width: 30, height: 16, decoration: BoxDecoration(color: const Color(0xFFB7E38E), borderRadius: BorderRadius.circular(10)))),
          Positioned(right: 0, bottom: 6, child: Container(width: 34, height: 18, decoration: BoxDecoration(color: const Color(0xFFA5DB78), borderRadius: BorderRadius.circular(10)))),
          const Positioned(right: 18, top: 0, child: Icon(Icons.location_on_rounded, size: 44, color: Color(0xFFE53935))),
          const Positioned(left: 22, bottom: 4, child: Icon(Icons.delivery_dining_rounded, size: 56, color: Color(0xFFF5B301))),
        ],
      ),
    );
  }

  Widget _chooseCard(DeliveryPoint point, {required bool blocked}) {
    final hasSaved = point.label.isNotEmpty && !blocked;
    final signedIn = ref.watch(isUserAuthenticatedProvider);
    final authLoading = ref.watch(authLoadingProvider); // the stored sign-in is still being read (a split second)
    final listAsync = signedIn ? ref.watch(addressListProvider) : null;
    final addresses = listAsync?.valueOrNull ?? const <Address>[];
    // Skeleton rows while the saved addresses are on their way, instead of nothing (or a wrong "Log in").
    final loadingAddresses = authLoading || (listAsync != null && listAsync.isLoading && !listAsync.hasValue);
    return Column(
      key: const ValueKey('choose'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_searchActive)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Deliver to this location?',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: _ink, height: 1.2)),
                    SizedBox(height: 6),
                    Text("We'll show you the products and delivery time for this area.",
                        style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.4)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            _illustration(),
          ],
        ),
        SizedBox(height: _searchActive ? 4 : 14),
        // Blinkit style: search for the place right here; the X at the right leaves the search.
        InlineLocationSearch(
          key: _searchKey,
          onActiveChanged: (v) => setState(() => _searchActive = v),
          onPicked: _pickedFromSearch,
        ),
        if (_searchActive)
          InkWell(
            onTap: _locating ? null : _useCurrent,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  _locating
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFF15803D)))
                      : const Icon(Icons.my_location_rounded, color: Color(0xFF15803D), size: 22),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Use current location',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
        if (!_searchActive) ...[
        if (hasSaved) ...[
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _locating ? null : _markActed,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(
                color: _cream,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFF6E4A6)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.location_on_rounded, color: Color(0xFFB8860B), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          point.label,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink, height: 1.3),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(color: const Color(0xFFD9F5E3), borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.history_rounded, size: 14, color: Color(0xFF15803D)),
                              const SizedBox(width: 4),
                              // The place used last time (kept on the phone / account), so say where it came from.
                              Text(point.addressId != null ? 'Last used address' : 'Last used · current location',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF15803D))),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 24, color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _yellow,
              foregroundColor: _ink,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: _locating ? null : _useCurrent,
            icon: _locating
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _ink))
                : const Icon(Icons.my_location_rounded, size: 22),
            label: const Text('Use current location', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
        if (_locateError != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_locateError!, style: const TextStyle(fontSize: 12.5, color: AppColors.error, height: 1.35)),
          ),
        if (loadingAddresses && addresses.isEmpty) ...[
          const SizedBox(height: 14),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Your saved addresses', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < 2; i++)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: ShimmerBox(height: 56, borderRadius: 14),
            ),
        ],
        if (addresses.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Row(
            children: [
              Expanded(child: Divider(color: Color(0xFFE5E7EB))),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('Or choose from saved addresses', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              ),
              Expanded(child: Divider(color: Color(0xFFE5E7EB))),
            ],
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.26),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final a in addresses)
                  InkWell(
                    onTap: _locating
                        ? null
                        : () async {
                            await chooseDeliveryAddress(ref, a);
                            if (mounted) _markActed();
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(14)),
                            child: Icon(_typeIcon(a.addressType), color: _ink, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.addressType.isEmpty ? 'Address' : a.addressType[0].toUpperCase() + a.addressType.substring(1),
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink),
                                ),
                                Text(a.formattedAddress,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.3)),
                              ],
                            ),
                          ),
                          Icon(
                            point.addressId == a.id ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                            color: point.addressId == a.id ? const Color(0xFFB8860B) : const Color(0xFF9CA3AF),
                            size: 24,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (!signedIn && !authLoading) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Already have an account?', style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
              TextButton(
                onPressed: _locating ? null : _openLogin,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Log in', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
              ),
            ],
          ),
        ],
        ],
      ],
    );
  }

  Widget _checkingCard(DeliveryPoint point) {
    return Padding(
      key: const ValueKey('checking'),
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: [
          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.navy)),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Checking delivery to ${point.label}...',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.navy),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notServedCard(DeliveryPoint point) {
    final user = ref.watch(currentUserProvider);
    final knowsPhone = (user?.phone ?? '').replaceAll(RegExp(r'\D'), '').length >= 10;
    return Column(
      key: const ValueKey('not-served'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(color: Color(0xFFFFF4E5), shape: BoxShape.circle),
              child: const Icon(Icons.location_off_outlined, color: Color(0xFFB45309), size: 24),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                "We're not available here yet",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.navy, height: 1.25),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          _notified
              ? "You're on the list. We'll notify you as soon as we start delivering to ${point.label}."
              : 'Delivery and services are unavailable in ${point.label} right now. We\'ll notify you when they become available.',
          style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.45),
        ),
        const SizedBox(height: 16),
        if (_notified)
          const Center(child: Icon(Icons.check_circle_rounded, size: 36, color: Color(0xFF059669)))
        else ...[
          if (!knowsPhone) ...[
            TextField(
              controller: _phone,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
              decoration: InputDecoration(
                hintText: 'Your mobile number',
                prefixText: '+91  ',
                filled: true,
                fillColor: Colors.white,
                errorText: _notifyError,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _sending ? null : () => _notifyMe(point),
              child: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Notify me when available', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
          if (knowsPhone && _notifyError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_notifyError!, style: const TextStyle(fontSize: 12, color: AppColors.error)),
            ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          height: 50,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.navy,
              side: const BorderSide(color: AppColors.navy),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => setState(() {
              _acted = false;
              _checkTimedOut = false;
            }),
            icon: const Icon(Icons.edit_location_alt_outlined, size: 20),
            label: const Text('Change location', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}
