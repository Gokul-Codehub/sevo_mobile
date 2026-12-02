import '../../../orders/presentation/buy_it_again_strip.dart';
import '../../../auth/domain/auth_return.dart';
import 'dart:math' as math;
import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/cart_warehouse.dart';
import '../../domain/combo_key.dart';
import '../../domain/marketplace_cart.dart';
import '../../domain/marketplace_cart_refresh.dart';
import '../../../orders/data/grocery_orders_repository.dart';
import '../../../orders/data/marketplace_online_payment.dart' show paymentLauncherProvider;
import '../../../orders/presentation/payment_progress_overlay.dart';
import '../../../../core/errors/api_error.dart';
import '../../../../core/errors/error_manager.dart';
import '../../../../core/utils/image_url_helper.dart';
import '../../../../core/utils/location_gate.dart';
import '../../../../routing/app_router.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../addresses/domain/address_models.dart';
import '../../../addresses/domain/address_notifier.dart';
import '../../../addresses/presentation/widgets/location_sheet.dart' show showLocationSheet;
import '../../../coverage/domain/coverage.dart';
import '../../../logistics/domain/logistics_providers.dart' show customerLocationProvider, CustomerLocationState;
import '../../../auth/domain/auth_notifier.dart';
import '../../../logistics/domain/logistics_models.dart';
import '../../../home/domain/home_flow_mode.dart';
import '../../../home/presentation/widgets/book_again_section.dart' show OrderAgainStrip, RecentlyViewedStrip;
import '../../domain/booking_models.dart';
import '../../../catalog/domain/catalog_models.dart' show ServiceItem;
import '../../domain/cart_notifier.dart';
import '../../../pricing/domain/pricing_providers.dart';
import '../../../catalog/data/marketplace_catalog_repository.dart';
import '../widgets/coupon_bottom_sheet.dart';
import '../../../../shared/utils/focus_first_error.dart';
import '../../../../shared/utils/date_utils.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
  
/// Added 2026-10-06 per explicit request ("Before checkout ask the user
/// to select the delivery option below [Quick delivery, Slot booking
/// (every day 6pm to 8pm)]"): the two delivery-timing choices a grocery
/// order can be placed with. [quick] = Instant Delivery — the next
/// available real slot for today. [scheduled] = Scheduled Delivery — a
/// customer-picked date (today + the next two days) and a real slot for
/// that date.
///
/// Corrected 2026-10-07 ("the slots for grocery/vegetale of should from
/// the seller hub-delivery slot as per the uploaded image"): both options
/// used to resolve to ONE hardcoded fixed window (quick = a fake "30-45
/// Min Express Delivery", scheduled = a fixed daily "6:00 PM - 8:00 PM")
/// with no connection to any real delivery capacity. Both now resolve to
/// a real `workforce_api.DeliverySlot` from the Vendor Seller Hub's own
/// admin-configured "Delivery Slots & Capacity" page (e.g. 09:00-11:00,
/// 11:00-13:00, 14:00-16:00, 16:00-18:00 for "Jeemangalam Hub" today),
/// fetched live via [marketplaceDeliverySlotsForDateProvider] — see that
/// provider's doc comment for the full proxy chain.
enum _DeliveryOption { quick, scheduled, takeaway }

/// Top-level cart fulfilment mode shown as the Instant / Schedule / Take Away chips.
enum _DeliveryMode { instant, schedule, takeaway }

/// The next 3 calendar dates (today + 2) a customer can pick a Scheduled
/// delivery slot for — "List 3 dates with slots which is getting from the
/// vendor application - seller hub - delivery slots".
List<DateTime> _nextThreeDeliveryDates() {
  final today = DateTime.now();
  final base = DateTime(today.year, today.month, today.day);
  return [base, base.add(const Duration(days: 1)), base.add(const Duration(days: 2))];
}

/// Authoritative Quick Commerce Grocery Cart & Checkout Screen matching calservices_web.
class GroceryCartScreen extends ConsumerStatefulWidget {
  const GroceryCartScreen({super.key});

  @override
  ConsumerState<GroceryCartScreen> createState() => _GroceryCartScreenState();
}

class _GroceryCartScreenState extends ConsumerState<GroceryCartScreen> {
  List<PromoOffer> _lastOffers = const [];
  String _lastQuoteState = '';
  // Scroll target for "choose a delivery slot first" - see revealField().
  final _slotCardKey = GlobalKey(debugLabel: 'deliverySlot');
  /// The cart as the list shows it: loose products one by one, and each combo's
  /// products collapsed into ONE entry (at the position of its first product).
  static List<({int? index, String? comboKey})> _cartEntries(List<CartItem> items) {
    final out = <({int? index, String? comboKey})>[];
    final seen = <String>{};
    for (var i = 0; i < items.length; i++) {
      final key = items[i].comboKey;
      if (key == null) {
        out.add((index: i, comboKey: null));
      } else if (seen.add(key)) {
        out.add((index: null, comboKey: key));
      }
    }
    return out;
  }

  Address? _selectedAddress;

  /// Key of the live (GPS / typed) location the customer has confirmed as the delivery address. A customer with no saved
  /// address is never shown (or charged for) a made-up address: they confirm their current location first.
  String? _confirmedLiveKey;

  String _liveKey(CustomerLocationState l) => '${l.latitude?.toStringAsFixed(5)},${l.longitude?.toStringAsFixed(5)}';

  /// The confirmed live location as a delivery address (id 0 = not saved to the account), or null.
  Address? _liveAddressFor(CustomerLocationState loc) {
    if (!loc.hasLocation || _confirmedLiveKey != _liveKey(loc)) return null;
    return Address(
      id: 0,
      addressLine1: loc.address.isNotEmpty ? loc.address : 'Current location',
      city: '',
      postalCode: loc.pincode,
      addressType: 'current location',
      latitude: loc.latitude,
      longitude: loc.longitude,
    );
  }

  /// "Confirm your delivery location": shows the detected location, checks we deliver there, and only then lets the
  /// customer use it as the delivery address.
  Future<void> _openConfirmLocationSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetCtx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final loc = sheetRef.watch(customerLocationProvider);
          final zone = sheetRef.watch(deliveryZoneProvider);
          final cov = sheetRef.watch(areaCoverageProvider).groceries;
          final checking = loc.hasLocation && zone.isLoading;
          final blocked = cov == Coverage.no;
          final IconData icon;
          final Color color;
          final String status;
          if (!loc.hasLocation) {
            icon = Icons.location_off_rounded;
            color = Colors.red.shade700;
            status = 'We could not find your location. Turn on location or choose a place.';
          } else if (checking) {
            icon = Icons.hourglass_top_rounded;
            color = AppColors.textSecondary;
            status = 'Checking delivery to this location...';
          } else if (blocked) {
            icon = Icons.cancel_rounded;
            color = Colors.red.shade700;
            status = sheetRef.watch(areaCoverageProvider).groceriesMessage ?? 'Sorry, we do not deliver here yet. Please choose another location.';
          } else if (cov == Coverage.yes) {
            icon = Icons.check_circle_rounded;
            color = AppColors.groceryGreen;
            status = 'Great news - we deliver to this location.';
          } else {
            icon = Icons.info_outline_rounded;
            color = AppColors.textSecondary;
            status = 'We could not verify delivery here right now. Your order will be checked when you place it.';
          }
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Confirm delivery location',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const SizedBox(height: 6),
                  const Text('You have no saved address, so we will deliver to your current location. Please confirm it.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35)),
                  const SizedBox(height: 14),
                  if (loc.hasLocation)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on_rounded, size: 20, color: AppColors.groceryGreen),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            [if (loc.address.isNotEmpty) loc.address, if (loc.pincode.isNotEmpty && !loc.address.contains(loc.pincode)) loc.pincode].join(' - '),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary, height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: 8),
                      Expanded(child: Text(status, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600, height: 1.3))),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (loc.hasLocation)
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: (checking || blocked)
                            ? null
                            : () {
                                if (mounted) setState(() => _confirmedLiveKey = _liveKey(loc));
                                Navigator.of(sheetCtx).pop();
                              },
                        style: FilledButton.styleFrom(backgroundColor: AppColors.groceryGreen),
                        child: const Text('Confirm & deliver here', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        showLocationSheet(context);
                      },
                      child: Text(loc.hasLocation ? 'Change location' : 'Choose location',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.groceryGreen)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  bool _isSubmitting = false;
  String? _errorMessage;
  /// Seller-product id → units left in stock (from revalidate / checkout).
  /// When set, those cart lines show an on-card "reduce quantity" prompt.
  Map<int, int> _stockCaps = const {};
  // Added 2026-10-07 ("the promp/coupons model is not showing up"): this
  // whole grocery checkout flow never had ANY coupon entry point at all —
  // [_handlePlaceOrder] below creates the booking directly from this
  // screen without ever routing through checkout_screen.dart (the
  // scheduled-service booking flow's own checkout), which was the only
  // screen with a working Apply Coupon box. There is no separate
  // "coupon_code" field on the booking API — exactly like
  // checkout_screen.dart's own `_openCouponSheet`/`_couponDiscountAmount`,
  // the discount is applied by folding it into the lower `totalAmount`
  // this screen already sends to `createBooking`, never by telling the
  // backend which coupon was used.
  String? _appliedCouponCode;
  int _couponDiscountAmount = 0;
  // Grocery (Seller Hub) coupon: the code the customer typed and the discount THE SERVER worked out for it. The app
  // only shows these; it never calculates a discount itself.
  String? _mktCouponCode;
  Decimal _mktDiscount = Decimal.zero;
  // The delivery charge the SERVER quoted for the chosen address and mode (zero for Take Away or until quoted).
  Decimal _mktDeliveryFee = Decimal.zero;
  String? _mktCouponSig; // cart subtotal when the coupon was applied; a changed cart drops the coupon
  // Null until the customer actually picks one — Proceed to Pay opens the
  // picker instead of placing the order whenever this is still null, so a
  // delivery option is always explicitly chosen before checkout, never
  // silently defaulted.
  _DeliveryOption? _deliveryOption;
  // The real Seller Hub DeliverySlot the picker resolved — for [quick]
  // this is the earliest available slot for today; for [scheduled] it's
  // whichever slot the customer tapped for [_selectedSlotDate]. Both are
  // set together, only on a successful "Confirm" in the picker sheet.
  DeliverySlotOption? _selectedSlot;
  String? _selectedSlotDate;
  // Date currently shown in the inline slot card (defaults to today).
  DateTime? _inlineSlotDate;
  // Added 2026-10-08 ("here also show the payment setting whether online
  // or cash on delivery" — grocery orders had no payment-method UI at all,
  // unlike the home-service checkout_screen.dart flow which already got
  // this on 2026-10-08 for QA CME02. [_handlePlaceOrder] below creates the
  // booking directly from THIS screen without ever routing through
  // checkout_screen.dart (see the coupon comment on `_appliedCouponCode`
  // above for why), so that earlier fix never reached grocery orders —
  // every one was silently COD regardless of what the customer might have
  // wanted. Defaults to 'COD' so behaviour for anyone who never touches
  // this selector is unchanged.
  // 2026-11: Online payment is now the default (the customer can still switch to cash).
  String _paymentMethod = 'ONLINE';

  // Take Away: the customer collects at the warehouse (no address, slot or rider). The warehouse comes from the server,
  // which reads the cart; the confirmation box must be ticked before the order can be placed.
  PickupLocation? _pickup;
  bool _pickupLoading = false;
  bool _takeawayConfirmed = false;
  bool get _isTakeaway => _deliveryOption == _DeliveryOption.takeaway;

  Future<void> _selectTakeaway() async {
    if (_isTakeaway) return;
    final items = marketplaceLines(ref.read(cartProvider));
    if (items.isEmpty) return;
    // Switch the UI to Take Away immediately and fetch the warehouse in the background; if the server says it is not
    // possible, go back to what the customer had before.
    final previousOption = _deliveryOption;
    final previousSlot = _selectedSlot;
    final previousSlotDate = _selectedSlotDate;
    setState(() {
      _pickupLoading = true;
      _deliveryOption = _DeliveryOption.takeaway;
      _selectedSlot = null;
      _selectedSlotDate = null;
      _takeawayConfirmed = false;
    });
    void revert() => setState(() {
          _pickupLoading = false;
          _deliveryOption = previousOption;
          _selectedSlot = previousSlot;
          _selectedSlotDate = previousSlotDate;
        });
    final result = await ref.read(groceryOrdersRepositoryProvider).pickupLocation(items);
    if (!mounted) return;
    switch (result) {
      case Success(:final data):
        if (!data.available) {
          revert();
          AppToast.show(context, 'Take Away needs all your items to come from one SevoNiq warehouse. Please choose delivery.', type: AppToastType.error);
          return;
        }
        setState(() {
          _pickupLoading = false;
          _pickup = data.location ?? const PickupLocation();
        });
      case Failure(:final error):
        revert();
        AppToast.show(context, ErrorManager.present(error).body, type: AppToastType.error);
    }
  }

  String _takeawayAddressText() {
    final p = _pickup;
    final name = (p?.name ?? '').isEmpty ? 'SevoNiq warehouse' : p!.name;
    return 'Take Away - collect from $name${(p?.address ?? '').isEmpty ? '' : ', ${p!.address}'}';
  }

  Widget _buildTakeawayCard() {
    final p = _pickup;
    final name = (p?.name ?? '').isEmpty ? 'SevoNiq warehouse' : p!.name;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: AppColors.green900.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.storefront_outlined, size: 18, color: AppColors.groceryGreen),
          SizedBox(width: 8),
          Text('Pickup location', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.navy)),
        ]),
        const SizedBox(height: 8),
        Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        if ((p?.address ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(p!.address, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.3))),
        if ((p?.mapsUrl ?? '').isNotEmpty)
          TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(p!.mapsUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.directions_outlined, size: 18),
            label: const Text('View route on Google Maps'),
          ),
        const SizedBox(height: 4),
        const Text(
          'You collect the order yourself. We will notify you when it is ready and show a pickup code to give at the counter. '
          'No delivery, platform or handling fee - prices include GST.',
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.35),
        ),
        CheckboxListTile(
          value: _takeawayConfirmed,
          onChanged: (v) => setState(() => _takeawayConfirmed = v == true),
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('I will come to the warehouse myself and pick up my order.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() {
              _deliveryOption = null;
              _takeawayConfirmed = false;
            }),
            child: const Text('Switch to home delivery'),
          ),
        ),
      ]),
    );
  }

  @override
  void initState() {
    super.initState();
    // Added 2026-09-19: prompt to turn on device location right as the
    // customer opens their grocery cart/checkout — see
    // location_gate.dart's doc comment.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ensureLocationEnabled(context);
    });
    // Fixed 2026-10-06 ("set the minimum order in the admin page it does
    // not change the visual in the cart and it does not perform as per
    // the setting"): PricingConfigNotifier only ever fetches the live
    // admin-set values once, the moment the app process starts (see
    // pricing_providers.dart's build()) — it never refetches after that.
    // The admin Settings > Pricing page's own "How this reaches the app"
    // banner explicitly promises "The customer app fetches these values
    // when a customer opens checkout or the grocery cart", but nothing
    // actually called the `refreshNow()` it provides for exactly that —
    // so an admin's price change never reached an already-running app
    // until the customer force-quit and reopened it. Now the cart
    // actually re-fetches every time it's opened, matching that promise.
    ref.read(pricingConfigProvider.notifier).refreshNow();
  }

  @override
  void dispose() {
    super.dispose();
  }

  /// One key per order attempt: a retry of the same attempt (double tap, flaky network) returns the same order
  /// instead of placing it twice. Cleared once the order is placed.
  String? _orderKey;

  /// Places the order through the marketplace checkout, exactly like the web store: the order goes to the seller to
  /// pack, Seller Hub stock is reserved, and it is tracked on its own order page (also listed in My Bookings).
  /// Where this order is going (and how), for the server's road-distance delivery pricing.
  /// The address this screen is delivering to: the one chosen app-wide, else the same saved / confirmed-live address the
  /// screen shows. The offers and the delivery price must be asked for THIS address - reading only the app-wide choice left
  /// them without a map pin (no quote, so no Special offers card) when the customer is using a saved default or a confirmed
  /// current location.
  Address? _deliveryAddressFor(Address? chosen, List<Address> addresses, CustomerLocationState loc) {
    if (chosen != null) return chosen;
    final saved = _selectedAddress ?? addresses.where((a) => a.isDefault).firstOrNull ?? addresses.firstOrNull;
    return saved ?? _liveAddressFor(loc);
  }

  QuoteDestination _quoteDestination() {
    final takeaway = _isTakeaway;
    final addr = _deliveryAddressFor(
      ref.read(selectedAddressProvider),
      ref.read(addressListProvider).valueOrNull ?? const [],
      ref.read(customerLocationProvider),
    );
    return QuoteDestination(
      type: takeaway ? 'TAKEAWAY' : (_deliveryOption == _DeliveryOption.scheduled ? 'SLOT' : 'FAST'),
      lat: takeaway ? _pickup?.latitude : addr?.latitude,
      lng: takeaway ? _pickup?.longitude : addr?.longitude,
      address: takeaway ? '' : (addr?.formattedAddress ?? ''),
    );
  }

  Future<void> _placeMarketplaceOrder(BuildContext context, List<CartItem> items, Address? address) async {
    final takeaway = _isTakeaway;
    final addr = address ?? ref.read(selectedAddressProvider);
    if (addr == null && !takeaway) {
      AppToast.show(context, 'Please choose a delivery address first.', type: AppToastType.error);
      return;
    }
    final user = ref.read(currentUserProvider);
    if (user == null || !user.hasMobileNumber) {
      AppToast.show(context, 'Please add your mobile number in Profile so the delivery partner can reach you.', type: AppToastType.error);
      return;
    }
    // Show the customer the server's price BEFORE anything is charged: if it differs from what the cart displays (a seller
    // changed a price, an item sold out), refresh the cart and ask them to confirm instead of charging a different amount.
    final quote = await ref
        .read(groceryOrdersRepositoryProvider)
        .quote(items, couponCode: _mktCouponCode, destination: _quoteDestination());
    if (!context.mounted) return;
    if (quote != null) {
      final onlySingles = items.every((i) => i.comboKey == null);
      final shown = ref.read(cartSummaryProvider).subtotal;
      // Compare the ITEMS only: the server's total also holds the delivery charge and has the coupon taken off.
      final serverItems = quote.subtotal ?? (quote.total + quote.discountOrZero - (quote.deliveryFee ?? Decimal.zero));
      final priceChanged = onlySingles && (serverItems - shown).abs() >= Decimal.parse('0.5');
      // The delivery charge could not be worked out (for example no exact delivery location): say so, instead of
      // blaming the items.
      if (quote.pricingError.isNotEmpty) {
        AppToast.show(context, quote.pricingError, type: AppToastType.error);
        return;
      }
      if (!quote.valid || priceChanged) {
        await refreshMarketplaceCart(ref);
        if (!context.mounted) return;
        AppToast.show(
          context,
          !quote.valid
              ? 'Some items in your cart changed or sold out. We have updated your cart - please review it and place the order again.'
              : 'Prices changed. Your total is now ₹${quote.total}. Please review your cart and place the order again.',
          type: AppToastType.error,
        );
        return;
      }
      if (_mktCouponCode != null) {
        if (quote.discountOrZero <= Decimal.zero) {
          setState(_clearGroceryCoupon);
          AppToast.show(
            context,
            quote.message.isNotEmpty ? quote.message : 'Your coupon is no longer valid. Your total has been updated.',
            type: AppToastType.error,
          );
          return;
        }
        if ((quote.discountOrZero - _mktDiscount).abs() >= Decimal.parse('0.5')) {
          setState(() => _mktDiscount = quote.discountOrZero);
          AppToast.show(context, 'Your discount changed to ₹${quote.discountOrZero}. Please check your total and place the order again.', type: AppToastType.error);
          return;
        }
      }
    }
    final instant = _deliveryOption == _DeliveryOption.quick;
    final slot = _selectedSlot;
    _orderKey ??= 'app-${DateTime.now().microsecondsSinceEpoch}';
    final online = _paymentMethod == 'ONLINE';
    final checkout = MarketplaceCheckout(
            paymentMethod: online ? 'UPI' : 'COD',
            takeaway: takeaway,
            address: takeaway ? _takeawayAddressText() : addr!.formattedAddress,
            name: user.name ?? '',
            phone: user.phone ?? '',
            email: user.email ?? '',
            lat: takeaway ? _pickup?.latitude : addr?.latitude,
            lng: takeaway ? _pickup?.longitude : addr?.longitude,
            instant: instant,
            slotId: slot?.id,
            slotLabel: slot == null ? null : (slot.label.isNotEmpty ? slot.label : _slotTimeRangeLabel(slot)),
            slotDate: _selectedSlotDate,
            slotStart: slot?.startTime,
            slotEnd: slot?.endTime,
            idempotencyKey: _orderKey!,
            couponCode: _mktCouponCode,
          );
    final repo = ref.read(groceryOrdersRepositoryProvider);
    // Held BEFORE the gateway opens: Razorpay is a separate screen, and the cart must still be emptied if this screen
    // was rebuilt or closed while the customer was paying. Money has moved, so the lines must not stay behind.
    final cartNotifier = ref.read(cartProvider.notifier);
    final startedAt = DateTime.now().subtract(const Duration(seconds: 30));
    // While an online payment is pending (UPI often takes a few minutes to confirm) show a spinner card, then an
    // "Order placed" check, instead of leaving the customer on a silent screen who might pay a second time.
    final payPhase = ValueNotifier<PaymentPhase>(PaymentPhase.idle);
    Future<void>? payDialog;
    var payDialogOpen = false;
    void closePayDialog() {
      if (payDialogOpen && context.mounted) {
        payDialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
    void onPayPhase(PaymentPhase p) {
      payPhase.value = p;
      if (p == PaymentPhase.idle) {
        closePayDialog();
      } else if (!payDialogOpen && context.mounted) {
        payDialogOpen = true;
        payDialog = showPaymentProgressDialog(context, payPhase, onViewBookings: closePayDialog);
      }
    }
    var result = online
        ? await repo.payOnline(items, checkout, launcher: ref.read(paymentLauncherProvider), onPhase: onPayPhase)
        : await repo.place(items, checkout);
    if (payDialogOpen) {
      if (result is Success) {
        // Let the customer see the "Order placed" check for a moment before moving on.
        payPhase.value = PaymentPhase.success;
        await Future<void>.delayed(const Duration(milliseconds: 1600));
        closePayDialog();
      } else if (payPhase.value == PaymentPhase.unconfirmed) {
        // Wait for the customer to read it and tap "View My Bookings".
        await payDialog;
      } else {
        closePayDialog();
      }
    }
    // The answer can be lost (slow network, timeout) after the server has already placed the order. Before telling the
    // customer it failed, look at their orders: if one was placed just now, treat it as placed (and empty the cart).
    if (result is Failure<List<GroceryOrder>> && (result.error is NetworkError || result.error is ParseError)) {
      final placed = await repo.recentOrdersSince(startedAt);
      if (placed.isNotEmpty) result = Success(placed);
    }
    final paidButUnconfirmed = result is Failure && result.error is ValidationError && (result.error as ValidationError).code == 'PAYMENT_UNCONFIRMED';
    if (result is Success || paidButUnconfirmed) {
      _orderKey = null;
      _clearGroceryCoupon();
      cartNotifier.removeMarketplaceLines();
    }
    if (!context.mounted) return;
    switch (result) {
      case Success(:final data):
        ref.invalidate(groceryOrdersProvider);
        AppToast.show(context, online ? 'Payment received. Order placed!' : (takeaway ? 'Order placed! Pay in cash when you pick it up.' : 'Order placed! Pay in cash on delivery.'), type: AppToastType.success);
        // Land on Bookings (where grocery orders are listed) and open the order on top of it, so the Bookings tab is the
        // active one and Back returns to the list instead of leaving the customer somewhere unrelated.
        context.go('/bookings');
        if (data.length == 1) context.push('/grocery-orders/${data.first.orderNumber}');
      case Failure(:final error) when paidButUnconfirmed:
        // Paid, but the confirmation did not reach us: the gateway tells the server directly, so the order will appear.
        // The cart is already empty (paying again would charge twice); take the customer to their bookings.
        ref.invalidate(groceryOrdersProvider);
        AppToast.show(context, error.message, type: AppToastType.info);
        context.go('/bookings');
      case Failure(:final error):
        // A failed attempt may be retried with a different cart, so it must not reuse the key.
        if (error is! NetworkError) _orderKey = null;
        var msg = ErrorManager.present(error).body;
        Map<int, int> stockCaps = const {};
        if (error is ValidationError) {
          final raw = error.extra['stockCaps'];
          if (raw is Map) {
            stockCaps = {
              for (final e in raw.entries)
                if (int.tryParse(e.key.toString()) != null && int.tryParse(e.value.toString()) != null)
                  int.parse(e.key.toString()): int.parse(e.value.toString()),
            };
          }
        }
        // Stock shortfall: keep quantities as the customer chose them and mark
        // the affected cards so they can reduce — don't silently rewrite the cart.
        if (error is ValidationError && (error.code ?? '').toUpperCase() == 'INSUFFICIENT_STOCK') {
          if (mounted) {
            setState(() {
              _stockCaps = stockCaps;
              _errorMessage = stockCaps.isEmpty
                  ? msg
                  : 'Reduce quantity on the highlighted items to match what is left in stock.';
            });
          }
          AppToast.show(context, 'Please reduce quantity on items that exceed stock.', type: AppToastType.error);
          return;
        }
        // A combo offer ended (Seller Hub schedule): the server already dropped it from ITS cart, but this app would
        // put it back on the next try, so remove the ended combo(s) here too and ask the customer to review.
        if (isComboEndedError(error)) {
          final n = await removeEndedCombos(ref);
          msg = n > 0
              ? 'A combo offer in your cart has ended and was removed. Please review your cart and place the order again.'
              : msg;
          if (!context.mounted) return;
        }
        // Sold out / price changed / delisted: refresh the cart like the web does.
        if (isCartStaleError(error)) {
          final server = (error as ValidationError).message;
          await refreshMarketplaceCart(ref);
          msg = '${server.trim().isEmpty ? 'Some items in your cart changed.' : server.trim()} We have updated your cart - please review it and place the order again.';
          if (!context.mounted) return;
        }
        if (mounted) {
          setState(() {
            _errorMessage = msg;
            _stockCaps = stockCaps;
          });
        }
        AppToast.show(context, msg, type: AppToastType.error);
    }
  }

  /// In-stock cap for a single-product cart line, if we know one (revalidate
  /// result or the product's own maxQuantity when the qty already exceeds it).
  int? _stockCapFor(CartItem item) {
    final pid = marketplaceProductIdOf(item);
    if (pid != null && _stockCaps.containsKey(pid)) return _stockCaps[pid];
    final max = item.service.maxQuantity;
    if (max > 0 && max < 99 && item.quantity > max) return max;
    return null;
  }

  /// Opens the real [CouponBottomSheet] (live coupons from the backend,
  /// "No coupons available right now." when there are none) and applies
  /// whatever it returns — mirrors checkout_screen.dart's own
  /// `_openCouponSheet` exactly, since that's the screen this flow never
  /// shared a coupon mechanism with.
  Future<void> _openCouponSheet() async {
    final cartTotalForCoupon = ref.read(cartSummaryProvider).subtotal;
    final applied = await CouponBottomSheet.show(
      context,
      cartTotal: cartTotalForCoupon,
      currentCode: _appliedCouponCode,
    );

    if (applied != null && mounted) {
      setState(() {
        _appliedCouponCode = applied.code;
        _couponDiscountAmount = applied.discountAmount.toDouble().round();
      });
      if (mounted) {
        AppToast.show(
          context,
          'Coupon "${applied.code}" applied! Saved ₹$_couponDiscountAmount',
        );
      }
    }
  }

  /// `cartSummary.total` minus whatever coupon discount is currently
  /// applied, floored at zero — the single place both the displayed Grand
  /// Total/sticky bar amount and the real `totalAmount` sent to
  /// `createBooking` in [_handlePlaceOrder] derive the discounted figure
  /// from, so the two can never drift apart.
  Decimal _effectiveGrandTotal(CartSummary summary) {
    final discount = Decimal.fromInt(_couponDiscountAmount) + _mktDiscount;
    final payable = summary.total + _mktDeliveryFee;
    return payable > discount ? payable - discount : Decimal.zero;
  }

  void _clearGroceryCoupon() {
    _mktCouponCode = null;
    _mktDiscount = Decimal.zero;
    _mktCouponSig = null;
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  Widget _couponTile(AvailableCoupon c, {required bool busy, required VoidCallback onApply}) {
    final details = <String>[
      if ((double.tryParse(c.minOrderAmount) ?? 0) > 0) 'Minimum order ₹${AvailableCoupon.trimNumber(c.minOrderAmount)}',
      if ((double.tryParse(c.maxDiscountAmount) ?? 0) > 0) 'Maximum discount ₹${AvailableCoupon.trimNumber(c.maxDiscountAmount)}',
      if (c.validUntil != null) 'Valid until ${c.validUntil!.day} ${_months[c.validUntil!.month - 1]} ${c.validUntil!.year}',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.applicable ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.applicable ? AppColors.groceryGreen.withValues(alpha: 0.4) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.groceryGreen),
                      ),
                      child: Text(c.code,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.groceryGreenDark)),
                    ),
                    const SizedBox(height: 6),
                    Text(c.headline, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                    if (c.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(c.description, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              TextButton(
                onPressed: (c.applicable && !busy) ? onApply : null,
                style: TextButton.styleFrom(
                  backgroundColor: c.applicable ? AppColors.groceryGreen : const Color(0xFFE2E8F0),
                  foregroundColor: Colors.white,
                  disabledForegroundColor: const Color(0xFF94A3B8),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ),
            ],
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final d in details)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text('•  $d', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ),
          ],
          const SizedBox(height: 4),
          if (c.applicable && (double.tryParse(c.discountAmount) ?? 0) > 0)
            Text('You save ₹${AvailableCoupon.trimNumber(c.discountAmount)} on this order',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.groceryGreenDark))
          else if (!c.applicable && c.message.isNotEmpty)
            Text(c.message, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFFB45309))),
        ],
      ),
    );
  }

  /// Asks for a code, lets the SERVER check it against the cart, and keeps the discount it returns.
  Future<void> _openGroceryCouponSheet(List<CartItem> items) async {
    final controller = TextEditingController(text: _mktCouponCode ?? '');
    String? errorText;
    var busy = false;
    final couponsFuture = ref.read(groceryOrdersRepositoryProvider).availableCoupons(items);
    final applied = await showModalBottomSheet<MarketplaceQuote>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Future<void> apply([String? codeArg]) async {
            if (codeArg != null) controller.text = codeArg;
            final code = controller.text.trim();
            if (code.isEmpty) {
              setSheet(() => errorText = 'Enter a coupon code');
              return;
            }
            setSheet(() {
              busy = true;
              errorText = null;
            });
            final result = await ref.read(groceryOrdersRepositoryProvider).applyCoupon(items, code, destination: _quoteDestination());
            switch (result) {
              case Success(:final data):
                if (data.discountOrZero > Decimal.zero) {
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop(data);
                  return;
                }
                setSheet(() {
                  busy = false;
                  errorText = data.message.isNotEmpty ? data.message : "This coupon can't be used on this cart.";
                });
              case Failure(:final error):
                setSheet(() {
                  busy = false;
                  errorText = ErrorManager.present(error).body;
                });
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Apply coupon', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => busy ? null : apply(),
                  decoration: InputDecoration(
                    hintText: 'Enter coupon code',
                    errorText: errorText,
                    prefixIcon: const Icon(Icons.local_offer_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: busy ? null : () => apply(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.groceryGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                    child: busy
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Apply', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 18),
                const Text('Available coupons',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 10),
                FutureBuilder<Result<List<AvailableCoupon>>>(
                  future: couponsFuture,
                  builder: (_, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 18),
                        child: Center(child: SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                      );
                    }
                    final result = snap.data;
                    final list = result is Success<List<AvailableCoupon>> ? result.data : const <AvailableCoupon>[];
                    if (list.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('No coupons are available right now.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      );
                    }
                    return Column(
                      children: [for (final c in list) _couponTile(c, busy: busy, onApply: () => apply(c.code))],
                    );
                  },
                ),
              ],
            ),
            ),
          );
        },
      ),
    );
    if (applied == null || !mounted) return;
    setState(() {
      _mktCouponCode = applied.couponCode.isNotEmpty ? applied.couponCode : controller.text.trim().toUpperCase();
      _mktDiscount = applied.discountOrZero;
      _mktCouponSig = ref.read(cartSummaryProvider).subtotal.toString();
    });
    AppToast.show(context, 'Coupon applied! You save ₹${applied.discountOrZero}');
  }

  @override
  Widget build(BuildContext context) {
    // Only Seller Hub groceries are sold here (like the web store); a service that happens to be in the shared cart
    // is not part of a grocery order.
    final cartItems = marketplaceLines(ref.watch(cartProvider));
    // A campaign offer item is an add-on unlocked by regular items; if the customer removes every regular item,
    // clear the orphaned promo line so they aren't left with a ₹1 promo-only cart that cannot check out.
    if (cartItems.isNotEmpty && cartItems.every((i) => i.isPromotional)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(cartProvider.notifier).removePromoItems();
      });
    }
    final cartSummary = ref.watch(cartSummaryProvider);
    // A changed cart invalidates a coupon the server priced for the old one.
    if (_mktCouponCode != null && _mktCouponSig != cartSummary.subtotal.toString()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_clearGroceryCoupon);
      });
    }
    // Seller Hub carts are charged exactly the items (no fees, no coupon), so those rows and the free-delivery
    // progress card are not shown.
    final mkt = cartItems.isNotEmpty;
    // Seller Hub grocery delivery is priced by the server from the road distance to the chosen address.
    final deliveryAddress = mkt && !_isTakeaway
        ? _deliveryAddressFor(
            ref.watch(selectedAddressProvider),
            ref.watch(addressListProvider).valueOrNull ?? const [],
            ref.watch(customerLocationProvider),
          )
        : null;
    final deliveryQuoteAsync = (deliveryAddress?.latitude != null && deliveryAddress?.longitude != null)
        ? ref.watch(marketplaceDeliveryQuoteProvider((destination: _quoteDestination(), coupon: _mktCouponCode ?? '')))
        : null;
    final deliveryQuote = deliveryQuoteAsync?.valueOrNull;
    // Why the Special offers card may be missing: it needs the server quote, which needs an address with a map pin.
    final quoteState = deliveryQuoteAsync == null
        ? 'skipped (mkt=$mkt takeaway=$_isTakeaway addr=${deliveryAddress == null ? 'none' : 'lat=${deliveryAddress.latitude} lng=${deliveryAddress.longitude}'})'
        : (deliveryQuote == null ? 'no quote yet/failed' : 'offers=${deliveryQuote.offers.length}');
    if (quoteState != _lastQuoteState) {
      _lastQuoteState = quoteState;
      debugPrint('[CartOffers] $quoteState');
    }
    // Kept between quotes, so the offer card (and its counting numbers) stays on screen while a new quote loads.
    if (deliveryQuote != null) _lastOffers = deliveryQuote.offers;
    final promoOffers = deliveryQuote?.offers ?? _lastOffers;
    _mktDeliveryFee = (mkt && !_isTakeaway) ? (deliveryQuote?.deliveryFee ?? Decimal.zero) : Decimal.zero;
    final String mktDeliveryLabel;
    if (deliveryAddress == null || deliveryAddress.latitude == null || deliveryAddress.longitude == null) {
      mktDeliveryLabel = 'Choose a location';
    } else if (deliveryQuote == null && (deliveryQuoteAsync == null || deliveryQuoteAsync.isLoading)) {
      // Only the very first quote shows this. After a cart change the previous fee stays on screen until the new one
      // arrives (the order itself is re-priced by the server at checkout), so the cart no longer flickers.
      mktDeliveryLabel = 'Calculating...';
    } else if (deliveryQuote == null || deliveryQuote.pricingError.isNotEmpty) {
      mktDeliveryLabel = 'Pick exact location';
    } else {
      mktDeliveryLabel = (deliveryQuote.deliveryFee ?? Decimal.zero) == Decimal.zero ? 'FREE' : '₹${deliveryQuote.deliveryFee}';
    }
    // The line under "Delivery fee": how far the order travels, or how close the customer is to free delivery.
    String? mktDeliveryNote;
    var mktDeliveryNoteIsOffer = false;
    if (deliveryQuote != null && deliveryQuote.pricingError.isEmpty) {
      final fee = deliveryQuote.deliveryFee ?? Decimal.zero;
      final threshold = deliveryQuote.freeDeliveryThreshold;
      if (fee == Decimal.zero) {
        mktDeliveryNote = deliveryQuote.freeDeliveryQualified ? 'Free delivery on this order' : null;
      } else if (threshold != null && cartSummary.subtotal < threshold) {
        mktDeliveryNote = 'Add ₹${threshold - cartSummary.subtotal} more for free delivery';
        mktDeliveryNoteIsOffer = true;
      } else if (deliveryQuote.distanceKm != null) {
        mktDeliveryNote = '${deliveryQuote.distanceKm!.toStringAsFixed(1)} km from the store';
      }
    }
    final addressesAsync = ref.watch(addressListProvider);

    final addresses = addressesAsync.valueOrNull ?? const [];
    final savedAddress = _selectedAddress ??
        addresses.where((a) => a.isDefault).firstOrNull ??
        addresses.firstOrNull;
    // No saved address: the customer's confirmed live location (never an invented one).
    final liveLoc = ref.watch(customerLocationProvider);
    final activeAddress = savedAddress ?? _liveAddressFor(liveLoc);

    if (cartItems.isEmpty) {
      // Fixed 2026-10-08 per explicit correction ("Grocery and services
      // cannot be the same cart at all... Even user inside the service
      // home page click the cart from footer that should be show only the
      // groceries list if user has added before or else show empty cart
      // browse groceries/vegetable to redirect to the grocery home page"):
      // this screen (route '/cart') is now ALWAYS the grocery cart —
      // services never enter `cartProvider` at all (they book directly via
      // Checkout, see service_detail_screen.dart/app_router.dart's matching
      // reverts) — so this empty state is always grocery-themed and always
      // sends "Explore" to the grocery/vegetable category, regardless of
      // which Home tab (Services/Groceries) the customer currently has
      // selected. Previously (2026-09-19 fix, now superseded) this themed
      // itself off Home's current flow mode because a service COULD still
      // land in this same cart back then — that's no longer possible.
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('My Cart'),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: FadeSlideIn(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 190,
                    height: 190,
                    child: Lottie.asset(
                      'assets/animations/empty_cart_bag.json',
                      fit: BoxFit.contain,
                      repeat: true,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Your grocery cart is empty',
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Add farm-fresh vegetables and daily essentials to get instant 30-45 min delivery.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 28),
                  PressScale(
                    child: FilledButton.icon(
                      onPressed: _goShopGroceries,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.groceryGreen,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.shopping_bag_rounded, size: 18),
                      label: const Text(
                        'Shop Now',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                      ),),
                  ),
                  const SizedBox(height: 28),
                  // Suggestions instead of a dead end: what they bought before, then what they looked at lately.
                  const Align(alignment: Alignment.centerLeft, child: OrderAgainStrip()),
                  const Align(alignment: Alignment.centerLeft, child: RecentlyViewedStrip(grocery: true)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Fixed 2026-10-06: this used to be a literal '200.00', completely
    // independent of the admin-configurable PricingConfig — so this
    // banner's progress bar and "₹x/₹y" text kept showing the old
    // hardcoded ₹200 target no matter what the admin set Free Delivery
    // Threshold to in Settings > Pricing (cartSummary.deliveryFee itself,
    // down in Bill Details, was already correctly reading the real admin
    // value via cart_notifier.dart — only this banner had its own
    // disconnected copy of the number).
    final freeThreshold = ref.watch(pricingConfigProvider).freeDeliveryThreshold;
    final amountForFreeDelivery = cartSummary.subtotal < freeThreshold
        ? freeThreshold - cartSummary.subtotal
        : Decimal.zero;
    final progressFraction =
        (cartSummary.subtotal / freeThreshold).toDecimal().toDouble().clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: AppColors.swatchF8F4EF,
      appBar: AppBar(
        backgroundColor: AppColors.swatchF8F4EF,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        leading: IconButton(
        tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/');
            }
          },
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'My Cart',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
              ),
            ),
            Text(
              'Hosur Express Delivery',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            // IntrinsicWidth: an AppBar's actions render in a Row, which
            // hands non-Expanded children like this button an unbounded
            // width for sizing — the exact condition that made
            // FilledButton.icon's internal minimum-tap-target padding
            // throw "BoxConstraints forces an infinite width" on the
            // category screen's cart bar. Same button family, same risk
            // here, so it gets the same fix pre-emptively.
            child: IntrinsicWidth(
              child: OutlinedButton.icon(
                onPressed: () {
                  Share.share(
                    'Check out my CalServices fresh grocery cart with ${cartSummary.itemCount} items worth ₹${cartSummary.total}!',
                    subject: 'My CalServices Grocery Cart',
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                icon: const Icon(Icons.share_outlined, size: 14),
                label: const Text(
                  'Share Cart',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_errorMessage != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: Colors.red.shade900,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── Delivery address (moved up from the fixed bottom bar) / pickup location (Take Away) ──
            if (_isTakeaway) ...[
              _buildTakeawayCard(),
              const SizedBox(height: 14),
            ] else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.green900.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: AppColors.swatchE8EDF7,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.location_on_rounded,
                      size: 20,
                      color: AppColors.groceryGreen,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeAddress == null
                              ? 'Confirm your delivery location'
                              : activeAddress.id == 0
                                  ? 'Delivering to your current location'
                                  : 'Delivering to ${activeAddress.addressType}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          activeAddress?.formattedAddress ??
                              (liveLoc.hasLocation && liveLoc.address.isNotEmpty
                                  ? '${liveLoc.address} - not confirmed yet'
                                  : 'No delivery location set'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                            height: 1.3,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => (savedAddress == null)
                        ? _openConfirmLocationSheet(context)
                        : _openAddressSheet(context, addresses),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.groceryGreen,
                      backgroundColor: AppColors.swatchEEF1F7,
                      side: const BorderSide(color: Color(0xFFDDE3ED)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      minimumSize: const Size(0, 34),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    child: Text(
                      activeAddress == null ? 'Confirm' : 'Change',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ],

            // ── Free Delivery Incentive Card ────────────────────────────────
            if (!mkt) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.green900.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.auto_awesome,
                            size: 14,
                            color: AppColors.groceryGreen,
                          ),
                          const SizedBox(width: 6),
                          if (cartSummary.subtotal >= freeThreshold)
                            BounceOnChange(
                              value: cartSummary.subtotal >= freeThreshold,
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CelebrationBurst(
                                    size: 22,
                                    color: AppColors.groceryGreen,
                                    child: Icon(
                                      Icons.local_shipping_rounded,
                                      size: 14,
                                      color: AppColors.groceryGreen,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'You unlocked FREE delivery!',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.groceryGreen,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            RichText(
                              text: TextSpan(
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                ),
                                children: [
                                  const TextSpan(text: 'Add '),
                                  TextSpan(
                                    text: '₹$amountForFreeDelivery',
                                    style: const TextStyle(
                                      color: AppColors.groceryGreen,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const TextSpan(text: ' more to get '),
                                  const TextSpan(
                                    text: 'FREE delivery',
                                    style: TextStyle(
                                      color: AppColors.groceryGreen,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (cartSummary.subtotal < freeThreshold)
                        Text(
                          '₹${cartSummary.subtotal}/₹$freeThreshold',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SmoothProgressBar(
                    value: progressFraction,
                    minHeight: 7,
                    backgroundColor: AppColors.surfaceVariant,
                    color: AppColors.groceryGreen,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ],

            // ── Cart Items List (template: one card per item) ────────────────
            Container(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 0),
                    child: Row(
                      children: [
                        const Icon(Icons.shopping_basket_outlined,
                            size: 18, color: AppColors.groceryGreen),
                        const SizedBox(width: 8),
                        Expanded(
                          child: BounceOnChange(
                            value: cartSummary.itemCount,
                            child: Text(
                              'Cart Items (${cartSummary.itemCount})',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _goShopGroceries,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.groceryGreen,
                            backgroundColor: AppColors.swatchEEF1F7,
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add More',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
                    itemCount: _cartEntries(cartItems).length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = _cartEntries(cartItems)[index];
                      if (entry.comboKey != null) {
                        return FadeSlideIn(
                          index: index,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.green900.withValues(alpha: 0.05),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: _ComboCartGroup(
                              members: cartItems
                                  .where((c) => c.comboKey == entry.comboKey)
                                  .toList(),
                            ),
                          ),
                        );
                      }
                      final item = cartItems[entry.index!];
                      if (item.isPromotional) return FadeSlideIn(index: index, child: _PromoLineCard(item: item));
                      final effectivePrice = item.service.effectivePrice;
                      final mrp = item.service.mrp;
                      final stockCap = _stockCapFor(item);
                      final overStock = stockCap != null && item.quantity > stockCap;
                      return FadeSlideIn(
                     index: index,
                     child: Container(
                     padding: const EdgeInsets.all(12),
                     decoration: BoxDecoration(
                       color: Colors.white,
                       borderRadius: BorderRadius.circular(16),
                       border: overStock
                           ? Border.all(color: const Color(0xFFFECACA), width: 1.2)
                           : null,
                       boxShadow: [
                         BoxShadow(
                           color: AppColors.green900.withValues(alpha: 0.05),
                           blurRadius: 14,
                           offset: const Offset(0, 4),
                         ),
                       ],
                     ),
                     child: Builder(builder: (context) {

                      // Tapping the image or details opens that product's own
                      // page (same route the product cards use).
                      void openProduct() {
                        final slug = item.service.slug.isNotEmpty
                            ? item.service.slug
                            : 'svc-${item.service.id}';
                        context.push(
                          '/products/${Uri.encodeComponent(slug)}',
                          extra: item.service,
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                        Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: openProduct,
                              borderRadius: BorderRadius.circular(8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                          // Thumbnail
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceVariant,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            clipBehavior: Clip.antiAlias,
                            // Fixed 2026-10-07 ("Images are not showing
                            // inside cart"): `title` was never passed here,
                            // which was one real bug — but STILL showed the
                            // generic icon afterward for Seller Hub
                            // Marketplace / Grocery Hub items (e.g. "Red
                            // Banana") because of a second one: this passed
                            // `item.service.categoryName` (the raw vendor
                            // category label, e.g. "Fruits") as the grocery
                            // signal, but ImageUrlHelper's grocery check is
                            // a bare `contains('veg') || contains('groc')`
                            // substring match — "Fruits", "Dairy", "Chips &
                            // Namkeen" etc. never match it. `categoryId`
                            // doesn't help either: MarketplaceProduct.
                            // toServiceItem() / GroceryHubProduct.
                            // toServiceItem() never set it at all. Every
                            // grocery source instead force-sets
                            // `categorySlug` to literally contain
                            // "vegetable"/"grocery" for exactly this
                            // reason (see those two toServiceItem() doc
                            // comments) — using THAT here instead, the same
                            // fix already applied to the Home screen's
                            // "Book Again" tile, makes the grocery signal
                            // reliable regardless of the vendor's own
                            // category naming.
                            child: AppRemoteImage(
                              imageUrl: item.service.imageUrl,
                              rawPath: item.service.imageUrl,
                              title: item.service.title,
                              categoryName: item.service.categorySlug,
                              categoryId: item.service.categoryId,
                              slug: item.service.categorySlug,
                              semanticIcon: ImageUrlHelper.mapCategoryIcon(
                                  item.service.categorySlug, item.service.categorySlug),
                              width: 68,
                              height: 68,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 12),

                          // Details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.service.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: AppColors.textPrimary,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                // "500 g • ₹90.00" — pack size and unit price.
                                Text(
                                  [
                                    if ((item.service.unit ?? '').trim().isNotEmpty)
                                      item.service.unit!.trim(),
                                    '₹${effectivePrice.toStringAsFixed(2)}',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                // Line total for this quantity.
                                Row(
                                  children: [
                                    Text(
                                      '₹${item.totalPrice}',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    if (mrp > effectivePrice) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        '₹${mrp * Decimal.fromInt(item.quantity)}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textSecondary,
                                          decoration: TextDecoration.lineThrough,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Quantity Stepper matching Web
                          Container(
                            decoration: BoxDecoration(
                              color: overStock
                                  ? const Color(0xFFFFF1F2)
                                  : const Color(0xFFF3F5F9),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: overStock
                                    ? const Color(0xFFFECACA)
                                    : AppColors.swatchE3E8F0,
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  onTap: () {
                                    final next = item.quantity - 1;
                                    ref
                                        .read(cartProvider.notifier)
                                        .updateQuantity(
                                          item.service.id,
                                          next,
                                        );
                                    final pid = marketplaceProductIdOf(item);
                                    if (pid != null &&
                                        _stockCaps.containsKey(pid) &&
                                        next <= (_stockCaps[pid] ?? 0)) {
                                      setState(() {
                                        final nextCaps = Map<int, int>.from(_stockCaps)
                                          ..remove(pid);
                                        _stockCaps = nextCaps;
                                        if (_stockCaps.isEmpty &&
                                            (_errorMessage ?? '')
                                                .contains('highlighted')) {
                                          _errorMessage = null;
                                        }
                                      });
                                    }
                                  },
                                  borderRadius: const BorderRadius.horizontal(
                                    left: Radius.circular(20),
                                  ),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    child: Icon(
                                      Icons.remove,
                                      size: 14,
                                      color: AppColors.groceryGreen,
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: BounceOnChange(
                                    value: item.quantity,
                                    child: Text(
                                      '${item.quantity}',
                                      style: TextStyle(
                                        color: overStock
                                            ? AppColors.red700
                                            : AppColors.textPrimary,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () {
                                    final cap = stockCap ??
                                        (item.service.maxQuantity > 0 &&
                                                item.service.maxQuantity < 99
                                            ? item.service.maxQuantity
                                            : null);
                                    if (cap != null && item.quantity >= cap) {
                                      AppToast.show(
                                        context,
                                        'Only $cap left in stock for ${item.service.title}.',
                                        type: AppToastType.error,
                                      );
                                      setState(() {
                                        final pid = marketplaceProductIdOf(item);
                                        if (pid != null) {
                                          _stockCaps = {
                                            ..._stockCaps,
                                            pid: cap,
                                          };
                                        }
                                      });
                                      return;
                                    }
                                    ref.read(cartProvider.notifier).addService(
                                          item.service,
                                        );
                                    // Fixed 2026-09-18 per explicit request
                                    // ("the message popped up only for the
                                    // first, if count increases that also
                                    // should be popping out"): bumping the
                                    // quantity of an already-in-cart item
                                    // is still adding to the cart — it just
                                    // didn't have its own confirmation yet.
                                    AppToast.addedToCart(
                                        context, item.service.title);
                                  },
                                  borderRadius: const BorderRadius.horizontal(
                                    right: Radius.circular(20),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    child: Icon(
                                      Icons.add,
                                      size: 14,
                                      color: (stockCap != null &&
                                              item.quantity >= stockCap)
                                          ? AppColors.textHint
                                          : AppColors.groceryGreen,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (overStock) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF1F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.inventory_2_outlined,
                                  size: 16, color: AppColors.red700),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  stockCap <= 0
                                      ? 'Out of stock — please remove this item.'
                                      : 'Only $stockCap left in stock. Please reduce quantity to $stockCap or less.',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF9F1239),
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              if (stockCap > 0)
                                TextButton(
                                  onPressed: () {
                                    ref.read(cartProvider.notifier).updateQuantity(
                                          item.service.id,
                                          stockCap,
                                        );
                                    final pid = marketplaceProductIdOf(item);
                                    if (pid != null) {
                                      setState(() {
                                        final nextCaps =
                                            Map<int, int>.from(_stockCaps)
                                              ..remove(pid);
                                        _stockCaps = nextCaps;
                                        if (_stockCaps.isEmpty) {
                                          _errorMessage = null;
                                        }
                                      });
                                    }
                                  },
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.red700,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    'Set to $stockCap',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                        ],
                      );
                    }),
                    ),
                    );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Campaign offers set in the vendor app ("Promotions & Campaigns") ──
            if (mkt && !_isTakeaway && promoOffers.isNotEmpty) ...[
              _PromoOffersCard(offers: promoOffers, selectedCampaignId: [for (final i in cartItems) if (i.isPromotional) i.campaignId].firstOrNull),
              const SizedBox(height: 14),
            ],

            // ── Buy it again: things already bought before, at today's price ─────
            const BuyItAgainStrip(),

            // ── Delivery slot card (inline, always visible) ──────────────────
            KeyedSubtree(key: _slotCardKey, child: _buildDeliverySlotCard(context)),
            const SizedBox(height: 14),

            // ── Payment method (moved up from the fixed bottom bar) ──────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.green900.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.account_balance_wallet_outlined,
                          size: 18, color: AppColors.textPrimary),
                      SizedBox(width: 8),
                      Text(
                        'Payment Method',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _GroceryPaymentMethodOption(
                          label: 'Pay Online',
                          subtitle: 'Card / UPI / Wallet now',
                          icon: Icons.account_balance_wallet_outlined,
                          selected: _paymentMethod == 'ONLINE',
                          onTap: () => setState(() => _paymentMethod = 'ONLINE'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _GroceryPaymentMethodOption(
                          label: _isTakeaway ? 'Cash on Pickup' : 'Cash on Delivery',
                          subtitle: _isTakeaway ? 'Pay at the warehouse counter' : 'Cash / UPI on arrival',
                          icon: Icons.payments_outlined,
                          selected: _paymentMethod == 'COD',
                          onTap: () => setState(() => _paymentMethod = 'COD'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Bill Details Card (Matching Web Reference) ───────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.green900.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Bill Details',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Items total
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.description_outlined,
                              size: 15, color: AppColors.textSecondary),
                          const SizedBox(width: 6),
                          const Text(
                            'Items total',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (cartSummary.totalSavings > Decimal.zero) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.swatchEEF1F7,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFDDE3ED),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                'Saved ₹${cartSummary.totalSavings}',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.green900,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        children: [
                          if (cartSummary.totalSavings > Decimal.zero) ...[
                            Text(
                              '₹${cartSummary.originalTotal}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            '₹${cartSummary.subtotal}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (mkt && _isTakeaway)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Delivery fee', style: TextStyle(fontSize: 12, color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                          Text('Not applicable', style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  if (mkt && !_isTakeaway)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Delivery fee',
                                  style: TextStyle(fontSize: 12, color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                                ),
                                // One short line of context, never the raw pricing tier text.
                                if (mktDeliveryNote != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      mktDeliveryNote,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        height: 1.3,
                                        fontWeight: mktDeliveryNoteIsOffer ? FontWeight.w700 : FontWeight.w500,
                                        color: mktDeliveryNoteIsOffer ? AppColors.groceryGreen : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            mktDeliveryLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: mktDeliveryLabel == 'FREE' ? AppColors.groceryGreen : AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (mkt) ...[
                    InkWell(
                      onTap: () => _openGroceryCouponSheet(cartItems),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(Icons.local_offer_outlined,
                                size: 15, color: _mktCouponCode != null ? AppColors.groceryGreen : AppColors.textSecondary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _mktCouponCode != null ? 'Coupon: $_mktCouponCode' : 'Apply Coupon / Promo Code',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _mktCouponCode != null ? AppColors.groceryGreen : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (_mktCouponCode != null)
                              GestureDetector(
                                onTap: () => setState(_clearGroceryCoupon),
                                child: const Text('Remove',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.error)),
                              )
                            else
                              const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textSecondary),
                          ],
                        ),
                      ),
                    ),
                    if (_mktDiscount > Decimal.zero) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Coupon Discount ($_mktCouponCode)',
                              style: const TextStyle(fontSize: 12, color: AppColors.groceryGreen, fontWeight: FontWeight.w600)),
                          Text('-₹$_mktDiscount',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.groceryGreen)),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                  ],
                  if (!mkt) ...[
                  // Delivery charge
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.local_shipping_outlined,
                              size: 15, color: AppColors.textSecondary),
                          SizedBox(width: 6),
                          Text(
                            'Delivery charge',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(Icons.info_outline,
                              size: 13, color: AppColors.textSecondary),
                        ],
                      ),
                      Text(
                        cartSummary.deliveryFee == Decimal.zero
                            ? 'FREE'
                            : '₹${cartSummary.deliveryFee}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: cartSummary.deliveryFee == Decimal.zero
                              ? AppColors.groceryGreen
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Handling & packaging
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.inventory_2_outlined,
                              size: 15, color: AppColors.textSecondary),
                          SizedBox(width: 6),
                          Text(
                            'Handling & packaging',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(Icons.info_outline,
                              size: 13, color: AppColors.textSecondary),
                        ],
                      ),
                      Text(
                        '₹${cartSummary.handlingFee}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),

                  // Small cart fee (if applicable)
                  if (cartSummary.smallCartFee > Decimal.zero) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.shopping_bag_outlined,
                                size: 15, color: AppColors.textSecondary),
                            SizedBox(width: 6),
                            Text(
                              'Small cart fee',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(Icons.info_outline,
                                size: 13, color: AppColors.textSecondary),
                          ],
                        ),
                        Text(
                          '₹${cartSummary.smallCartFee}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 10),

                  // ── Apply Coupon / Promo Code ──
                  // Added 2026-10-07 — see the doc comment on
                  // `_appliedCouponCode` above for why this didn't exist
                  // here at all until now.
                  InkWell(
                    onTap: _openCouponSheet,
                    borderRadius: BorderRadius.circular(6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.discount_outlined,
                              size: 15,
                              color: _appliedCouponCode != null
                                  ? AppColors.groceryGreen
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _appliedCouponCode != null
                                  ? 'Coupon: $_appliedCouponCode'
                                  : 'Apply Coupon / Promo Code',
                              style: TextStyle(
                                fontSize: 12,
                                color: _appliedCouponCode != null
                                    ? AppColors.groceryGreen
                                    : AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: AppColors.textHint,
                        ),
                      ],
                    ),
                  ),

                  if (_couponDiscountAmount > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.local_offer_outlined,
                                size: 15, color: AppColors.groceryGreen),
                            const SizedBox(width: 6),
                            Text(
                              'Coupon Discount ($_appliedCouponCode)',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.groceryGreen,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '-₹$_couponDiscountAmount',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.groceryGreen,
                          ),
                        ),
                      ],
                    ),
                  ],
                  ],

                  const Divider(height: 22, color: AppColors.border),

                  // Grand Total
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Grand Total',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '₹${_effectiveGrandTotal(cartSummary)}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.priceColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Cancellation Policy Card ─────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border, width: 1),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cancellation Policy',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Orders cannot be cancelled once packed for delivery. In case of unexpected delays, a refund will be provided, if applicable.',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),

      // ── Fixed Bottom Bar Matching Uploaded Reference ────────────────────────
      bottomNavigationBar: Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: AppColors.green900.withValues(alpha: 0.12),
              blurRadius: 22,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Big Green Proceed To Pay Button
              PressScale(
                child: SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => _onProceedToPayTapped(context, activeAddress),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.groceryGreen,
                    disabledBackgroundColor:
                        AppColors.groceryGreen.withValues(alpha: 0.5),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          BounceOnChange(
                            value: _effectiveGrandTotal(cartSummary).toString(),
                            child: Text(
                              '₹${_effectiveGrandTotal(cartSummary)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                height: 1.1,
                              ),
                            ),
                          ),
                          const Text(
                            'TOTAL AMOUNT',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              color: Colors.white70,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            _isSubmitting ? 'Placing Order...' : 'Proceed to Pay',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              ),
              const SizedBox(height: 6),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outline_rounded,
                      size: 12, color: AppColors.textHint),
                  SizedBox(width: 4),
                  Text('Your payment is 100% secure',
                      style: TextStyle(
                          fontSize: 10.5, color: AppColors.textSecondary)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }


  /// Takes the customer to the Groceries home page to shop (the old
  /// /categories/vegetables_groceries route now lands on "No Produce Found").
  void _goShopGroceries() {
    ref.read(homeFlowModeProvider.notifier).state = HomeFlowMode.groceries;
    context.go(AppRoutes.home);
  }

  Future<void> _openAddressSheet(BuildContext context, List<Address> addresses) {
    return showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select Delivery Address',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
                ...addresses.map(
                  (addr) => ListTile(
                    leading: Icon(
                      addr.addressType.toLowerCase().contains('work')
                          ? Icons.work_outline
                          : Icons.home_outlined,
                      color: AppColors.groceryGreen,
                    ),
                    title: Text(
                      addr.addressType.toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(addr.formattedAddress),
                    onTap: () {
                      setState(() => _selectedAddress = addr);
                      Navigator.pop(ctx);
                    },
                  ),
                ),
              if (addresses.isNotEmpty) const Divider(height: 8),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: const Icon(Icons.add_location_alt_rounded, color: AppColors.groceryGreen),
                title: const Text(
                  'Add New Address',
                  style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.groceryGreen),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await context.push('/addresses/add');
                  // The add screen selects the address it just saved; use it
                  // here too instead of the one picked earlier.
                  if (!mounted) return;
                  final added = ref.read(selectedAddressProvider);
                  if (added != null) setState(() => _selectedAddress = added);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Always-visible delivery slot picker (shown in the cart body, above
  /// Bill Details) — the same real Seller Hub slots the bottom-bar sheet
  /// offers, but surfaced inline so the customer sees them without having
  /// to discover a hidden "Choose" button. Writes straight into
  /// [_deliveryOption]/[_selectedSlot]/[_selectedSlotDate].
  Widget _buildDeliverySlotCard(BuildContext context) {
    final dates = _nextThreeDeliveryDates();
    final pickedDate = _inlineSlotDate ?? dates.first;
    final pickedStr = _formatDateForBooking(pickedDate);
    // Slots of the warehouse the cart's products ship from (same rule as the web cart). Looked up from the
    // product when the cart line does not carry it (items saved before the app recorded it).
    final warehouseAsync = ref.watch(cartWarehouseIdProvider);
    if (warehouseAsync.isLoading) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: const Row(children: [
          SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Text('Loading delivery slots...', style: TextStyle(fontSize: 12)),
        ]),
      );
    }
    final warehouseId = warehouseAsync.valueOrNull;
    SlotQuery slotQuery(String date) => (date: date, warehouseId: warehouseId);

    Widget label(String t) => Text(
          t,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textSecondary),
        );

    Widget retry(String date) => Row(
          children: [
            const Expanded(
              child: Text(
                'Could not load delivery slots.',
                style: TextStyle(fontSize: 11, color: AppColors.error),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(marketplaceDeliverySlotsForDateProvider((date: date, warehouseId: warehouseId))),
              child: const Text('Retry', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
            ),
          ],
        );

    final slotsAsync = ref.watch(marketplaceDeliverySlotsForDateProvider(slotQuery(pickedStr)));

    // Instant = "Fast Delivery" on the web: delivered now (~30-45 mins), no time slot involved.

    final mode = _isTakeaway
        ? _DeliveryMode.takeaway
        : _deliveryOption == _DeliveryOption.quick
            ? _DeliveryMode.instant
            : _deliveryOption == _DeliveryOption.scheduled
                ? _DeliveryMode.schedule
                : null;

    // Fast Delivery and Take Away only run inside the operating hours the super admin sets in the Store Profile.
    // Outside them they are greyed out and the customer picks Slot Delivery.
    final hours = ref.watch(storeHoursProvider).valueOrNull;
    final hoursClosed = hours?.closed ?? false;
    if (hoursClosed && (_deliveryOption == _DeliveryOption.quick || _isTakeaway)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _deliveryOption = _DeliveryOption.scheduled;
          _selectedSlot = null;
          _takeawayConfirmed = false;
          _inlineSlotDate ??= dates.first;
        });
      });
    }

    Widget modeChip({
      required _DeliveryMode value,
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      bool enabled = true,
    }) {
      final selected = mode == value;
      return Expanded(
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Material(
          color: selected ? AppColors.groceryGreen : const Color(0xFFF3F5F9),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? AppColors.groceryGreen : AppColors.swatchE3E8F0,
                ),
              ),
              child: Column(
                children: [
                  Icon(icon, size: 18, color: selected ? Colors.white : AppColors.textSecondary),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white.withValues(alpha: 0.88) : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: AppColors.green900.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.schedule_outlined, size: 18, color: AppColors.textPrimary),
              SizedBox(width: 8),
              Text(
                'How do you want it?',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              modeChip(
                value: _DeliveryMode.instant,
                icon: Icons.bolt_rounded,
                title: 'Instant',
                subtitle: hoursClosed ? 'Opens at ${hours!.openingLabel}' : 'Deliver now (~30-45 mins)',
                enabled: !hoursClosed,
                onTap: () => setState(() {
                  _deliveryOption = _DeliveryOption.quick;
                  _selectedSlot = null;
                  _selectedSlotDate = null;
                }),
              ),
              const SizedBox(width: 8),
              modeChip(
                value: _DeliveryMode.schedule,
                icon: Icons.event_available_rounded,
                title: 'Schedule',
                subtitle: 'Pick a time slot',
                onTap: () => setState(() {
                  _deliveryOption = _DeliveryOption.scheduled;
                  _inlineSlotDate ??= dates.first;
                }),
              ),
              const SizedBox(width: 8),
              modeChip(
                value: _DeliveryMode.takeaway,
                icon: Icons.storefront_rounded,
                title: 'Take Away',
                subtitle: hoursClosed ? 'Opens at ${hours!.openingLabel}' : 'Collect at warehouse',
                enabled: !hoursClosed,
                onTap: () {
                  _selectTakeaway();
                },
              ),
            ],
          ),
          if (hoursClosed) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                'Instant delivery and Take Away are available ${hours!.openingLabel} - ${hours.closingLabel}. '
                'You can schedule your order now with a time slot.',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF92400E), height: 1.3),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (mode == _DeliveryMode.instant)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.groceryGreenLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.groceryGreen.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ModeBadge(icon: Icons.bolt_rounded, color: AppColors.groceryGreen),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Fast delivery',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: AppColors.groceryGreenDark),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Delivered to your door in about 30-45 mins. No time slot to pick - we start packing as soon as you order.',
                          style: TextStyle(fontSize: 11.5, height: 1.4, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (mode == _DeliveryMode.takeaway)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.swatchEDF0F5,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.swatchE3E8F0),
              ),
              child: _pickupLoading
                  ? const Row(
                      children: [
                        SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 12),
                        Text('Checking the warehouse…', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ModeBadge(icon: Icons.storefront_rounded, color: AppColors.navy),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (_pickup?.name ?? '').isEmpty ? 'Collect at the warehouse' : 'Collect from ${_pickup!.name}',
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: AppColors.navy),
                              ),
                              if ((_pickup?.address ?? '').isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  _pickup!.address,
                                  style: const TextStyle(fontSize: 11.5, height: 1.4, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                                ),
                              ],
                              const SizedBox(height: 8),
                              const Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _ModePill(icon: Icons.check_circle_outline_rounded, text: 'No delivery fee'),
                                  _ModePill(icon: Icons.pin_outlined, text: 'Pickup code on order'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            )
          else if (mode == _DeliveryMode.schedule) ...[
            label('Pick a date'),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < dates.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _SlotChip(
                      label: _describeSlotDate(dates[i]),
                      isSelected: dates[i].year == pickedDate.year &&
                          dates[i].month == pickedDate.month &&
                          dates[i].day == pickedDate.day,
                      onTap: () => setState(() {
                        _inlineSlotDate = dates[i];
                        _deliveryOption = _DeliveryOption.scheduled;
                      }),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            label('Available time slots'),
            const SizedBox(height: 8),
            slotsAsync.when(
              data: (day) {
                if (day.failed) return retry(pickedStr);
                final visible = day.slots.where((s) => !_isSlotPast(pickedDate, s)).toList();
                if (visible.isEmpty) {
                  return const Text(
                    'No delivery slots available for this date.',
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  );
                }
                Widget slotTile(DeliverySlotOption slot) {
                  final selected = _deliveryOption == _DeliveryOption.scheduled &&
                      _selectedSlotDate == pickedStr &&
                      _selectedSlot?.id == slot.id;
                  return _SlotTile(
                    label: _slotTimeRangeLabel(slot),
                    isSelected: selected,
                    isDisabled: !slot.isAvailable,
                    onTap: slot.isAvailable
                        ? () => setState(() {
                              _deliveryOption = _DeliveryOption.scheduled;
                              _selectedSlot = slot;
                              _selectedSlotDate = pickedStr;
                            })
                        : null,
                  );
                }

                // Two-column grid of time slots.
                return Column(
                  children: [
                    for (var i = 0; i < visible.length; i += 2) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: slotTile(visible[i])),
                          const SizedBox(width: 8),
                          Expanded(
                            child: i + 1 < visible.length
                                ? slotTile(visible[i + 1])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
              error: (_, __) => retry(pickedStr),
            ),
          ] else
            const Text(
              'Choose Instant, Schedule, or Take Away to continue.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35),
            ),
        ],
      ),
    );
  }

  /// "Today" / "Tomorrow" / "Mon D" for one of [_nextThreeDeliveryDates] —
  /// replacing the old fixed "every day 6pm-8pm" framing now that the
  /// customer actually picks among real, separately-dated slot lists.
  String _describeSlotDate(DateTime date) {
    final today = DateTime.now();
    final base = DateTime(today.year, today.month, today.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = target.difference(base).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    return formatDmy(date);
  }

  String _formatDateForBooking(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// "09:00" -> "9:00 AM" — the Vendor Seller Hub stores slot times as
  /// plain 24-hour strings; this is purely a display formatter, the raw
  /// "HH:MM" strings are still what's sent to [TimeSlot] for booking.
  String _formatTimeLabel(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length < 2) return hhmm;
    var hour = int.tryParse(parts[0]) ?? 0;
    final minute = parts[1].padLeft(2, '0');
    final period = hour >= 12 ? 'PM' : 'AM';
    hour = hour % 12;
    if (hour == 0) hour = 12;
    return '$hour:$minute $period';
  }

  String _slotTimeRangeLabel(DeliverySlotOption slot) =>
      '${_formatTimeLabel(slot.startTime)} - ${_formatTimeLabel(slot.endTime)}';

  /// Fixed 2026-10-07 ("in at scheduled delivery the past time slots also
  /// showing"): `DeliverySlotOption.isAvailable` only reflects the Seller
  /// Hub's configured capacity/cutoff for the slot in general — it does
  /// NOT know the customer's current wall-clock time, so a 09:00-11:00
  /// slot for "Today" still came back `available: true` from the backend
  /// at 2pm.
  ///
  /// Fixed 2026-10-08 ("across the slot that should show the very next
  /// slot" — at 11:24 the 11:00-12:00 slot was still offered and
  /// selectable even though it had already started): the original fix
  /// above only dropped a slot once its END time had elapsed, so a slot
  /// already in progress (start <= now < end) stayed selectable — the
  /// customer could "schedule" a delivery for a window that was already
  /// half over. A slot now counts as past once its START time has
  /// elapsed, so only slots that haven't begun yet — starting with the
  /// very next upcoming one — are offered. Slots for any other date are
  /// never touched.
  bool _isSlotPast(DateTime date, DeliverySlotOption slot) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    if (target != today) return false;
    final parts = slot.startTime.split(':');
    if (parts.length < 2) return false;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return false;
    final slotStart = DateTime(now.year, now.month, now.day, hour, minute);
    // 2026-10-27 (web + Seller Hub parity): today's slots need a 1-hour
    // minimum lead time - a slot starting within the next 60 minutes is
    // no longer offered.
    return slotStart.isBefore(now.add(const Duration(hours: 1)));
  }

  /// Gates "Proceed to Pay": a delivery option must be explicitly chosen
  /// first (per "Before checkout ask the user to select the delivery
  /// option"), so this opens the picker instead of placing the order
  /// whenever none has been chosen yet, and only calls through to
  /// [_handlePlaceOrder] once one has.
  void _onProceedToPayTapped(BuildContext context, Address? activeAddress) {
    if (_isTakeaway) {
      if (_pickupLoading) {
        AppToast.show(context, 'Checking the warehouse - one moment.', type: AppToastType.info);
        return;
      }
      if (!_takeawayConfirmed) {
        AppToast.show(context, 'Please tick the box to confirm you will come to the warehouse and pick up your order.', type: AppToastType.error);
        return;
      }
      _handlePlaceOrder(context, ref, activeAddress);
      return;
    }
    if (activeAddress == null) {
      AppToast.show(context, 'Please confirm your delivery location first.', type: AppToastType.error);
      _openConfirmLocationSheet(context);
      return;
    }
    if (_deliveryOption == null || (_deliveryOption == _DeliveryOption.scheduled && _selectedSlot == null)) {
      // The delivery slot card is on this page — point the customer at it
      // instead of opening a second picker.
      AppToast.show(
        context,
        'Please choose a delivery slot first (Instant or a scheduled slot).',
        type: AppToastType.error,
      );
      revealField(_slotCardKey);
      return;
    }
    _confirmAddressThenPlace(context, activeAddress);
  }

  /// The last step before an order is placed: shows the delivery address in a pop-up with a Confirm button and a way to
  /// change it. Confirming places the order; "Change address" opens the saved-address list (or the location picker for a
  /// live location) and, for a saved address, comes straight back here with the newly chosen one.
  Future<void> _confirmAddressThenPlace(BuildContext context, Address address) async {
    var current = address;
    while (true) {
      if (!context.mounted) return;
      final choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (sheetCtx) {
          final isLive = current.id == 0;
          final label = isLive ? 'Current location' : current.addressType.toUpperCase();
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Confirm delivery address',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const SizedBox(height: 6),
                  const Text('Please check where your order will be delivered.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35)),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F8FA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on_rounded, size: 20, color: AppColors.groceryGreen),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.groceryGreen)),
                              const SizedBox(height: 3),
                              Text(current.formattedAddress,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary, height: 1.35)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).pop('confirm'),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.groceryGreen),
                      child: const Text('Confirm & place order', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () => Navigator.of(sheetCtx).pop('change'),
                      child: const Text('Change address',
                          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.groceryGreen)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (!mounted || !context.mounted) return;
      if (choice == 'confirm') {
        _handlePlaceOrder(context, ref, current);
        return;
      }
      if (choice != 'change') return; // dismissed: nothing is placed
      if (current.id == 0) {
        // A live location is changed on the location picker; the cart then asks to confirm the new one.
        showLocationSheet(context);
        return;
      }
      final addresses = ref.read(addressListProvider).valueOrNull ?? const <Address>[];
      await _openAddressSheet(context, addresses);
      if (!mounted) return;
      final picked = _selectedAddress ?? ref.read(selectedAddressProvider);
      if (picked != null) current = picked;
    }
  }

  Future<void> _handlePlaceOrder(
    BuildContext context,
    WidgetRef ref,
    Address? activeAddress,
  ) async {
    final cartItems = marketplaceLines(ref.read(cartProvider));

    if (cartItems.isEmpty) return;

    final isAuthenticated = ref.read(isUserAuthenticatedProvider);
    if (!isAuthenticated) {
      ref.read(pendingActionProvider.notifier).setAction(
            PendingCartAction(
              service: cartItems.first.service,
              actionType: PendingCartActionType.buy,
              quantity: cartItems.first.quantity,
              returnPath: AppRoutes.cart,
            ),
          );
      requireLogin(context, ref);
      return;
    }

    if (activeAddress != null && activeAddress.id != 0) {
      ref.read(selectedAddressProvider.notifier).state = activeAddress;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      // Every grocery / vegetable order goes through the marketplace checkout, exactly like the web store: the seller
      // receives it, stock is reserved, and it is tracked on its own page. (The old booking path for in-house
      // catalog groceries is gone - those items are not sold any more.)
      await _placeMarketplaceOrder(context, cartItems, activeAddress);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = "We couldn't place your order just now. Please check your connection and try again.");
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }
}

/// A single selectable row in [_GroceryCartScreenState._openDeliveryOptionSheet]
/// Date / mode chip used by the inline delivery picker.
class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.label,
    required this.isSelected,
    this.isDisabled = false,
    this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isDisabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final background = isDisabled
        ? AppColors.surfaceVariant
        : isSelected
            ? AppColors.groceryGreen
            : Colors.white;
    final foreground = isDisabled
        ? AppColors.textSecondary
        : isSelected
            ? Colors.white
            : AppColors.textPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isSelected && !isDisabled ? AppColors.groceryGreen : AppColors.border,
            width: isSelected && !isDisabled ? 1.4 : 1,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: foreground,
            decoration: isDisabled ? TextDecoration.lineThrough : null,
          ),
        ),
      ),
    );
  }
}

/// One time-slot tile in the delivery slot grid: centred range label, green
/// tint + check mark when selected, struck through when unavailable.
class _SlotTile extends StatelessWidget {
  const _SlotTile({
    required this.label,
    required this.isSelected,
    this.isDisabled = false,
    this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isDisabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isDisabled
        ? AppColors.surfaceVariant
        : isSelected
            ? AppColors.groceryGreenLight
            : const Color(0xFFF7FAF8);
    final border = isSelected && !isDisabled
        ? AppColors.groceryGreen
        : const Color(0xFFDDE7E0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: isSelected ? 1.4 : 1),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDisabled
                        ? AppColors.textSecondary
                        : isSelected
                            ? AppColors.green900
                            : AppColors.groceryGreen,
                    decoration: isDisabled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ),
            if (isSelected && !isDisabled) ...[
              const SizedBox(width: 6),
              Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: AppColors.groceryGreen,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, size: 12, color: Colors.white),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One tappable payment-method choice (Cash on Delivery / Pay Online) in
/// the grocery cart's bottom summary bar — see the "Added 2026-10-08" doc
/// comment on `_GroceryCartScreenState._paymentMethod` for why this exists.
/// Visually mirrors checkout_screen.dart's `_PaymentMethodOption`.
class _GroceryPaymentMethodOption extends StatelessWidget {
  const _GroceryPaymentMethodOption({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.groceryGreen.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.groceryGreen : AppColors.border,
            width: selected ? 1.4 : 0.8,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? AppColors.groceryGreen : AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: selected ? AppColors.groceryGreen : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle, size: 16, color: AppColors.groceryGreen),
          ],
        ),
      ),
    );
  }
}

/// One combo offer in the cart: its name, then the products it contains, with a
/// stepper for the whole combo and its total. (The order is still placed per
/// product — each at its own price.)
/// The cart line of a chosen campaign offer: the product at its offer price, one unit, with Remove.
class _PromoLineCard extends ConsumerWidget {
  const _PromoLineCard({required this.item});
  final CartItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = item.service;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1FBF5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFBFE8CF)),
      ),
      child: Row(children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: AppRemoteImage(
            imageUrl: s.imageUrl,
            rawPath: s.imageUrl,
            title: s.title,
            categoryName: s.categorySlug,
            slug: s.categorySlug,
            width: 56,
            height: 56,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
            if ((s.unit ?? '').isNotEmpty) Text(s.unit!, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            const SizedBox(height: 2),
            const Text('Campaign offer · limit 1', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('₹${item.totalPrice}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy)),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => ref.read(cartProvider.notifier).removePromoItems(),
            borderRadius: BorderRadius.circular(10),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text('Remove', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFBE123C))),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// A number that counts up (or down) to its new value and gives a small "jump" each time it changes, so the customer
/// sees the progress move when an item is added to the cart.
class _JumpNumber extends StatefulWidget {
  const _JumpNumber({required this.value, required this.style, this.prefix = '', this.suffix = '', this.decimals = 0, this.highlight});

  final double value;
  final TextStyle style;
  final String prefix;
  final String suffix;
  final int decimals;

  /// The colour the text flashes to while it is moving.
  final Color? highlight;

  @override
  State<_JumpNumber> createState() => _JumpNumberState();
}

class _JumpNumberState extends State<_JumpNumber> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late double _from = widget.value;
  late double _to = widget.value;

  double get _current => _from + (_to - _from) * Curves.easeOutCubic.transform(_c.value);

  @override
  void didUpdateWidget(covariant _JumpNumber old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _from = _current;
      _to = widget.value;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final moving = _c.isAnimating;
        final bump = moving ? math.sin(math.pi * t) : 0.0;
        final color = widget.highlight == null ? widget.style.color : Color.lerp(widget.style.color, widget.highlight, bump);
        return Transform.translate(
          offset: Offset(0, -4 * bump),
          child: Transform.scale(
            scale: 1 + 0.22 * bump,
            alignment: Alignment.center,
            child: Text(
              '${widget.prefix}${_current.toStringAsFixed(widget.decimals)}${widget.suffix}',
              style: widget.style.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        );
      },
    );
  }
}

/// "Special offers": the running campaigns, each with an animated progress bar towards its spend target and a Choose
/// button once the cart qualifies. One offer item per order. Everything shown comes from the server's quote.
class _PromoOffersCard extends ConsumerStatefulWidget {
  const _PromoOffersCard({required this.offers, required this.selectedCampaignId});
  final List<PromoOffer> offers;
  final int? selectedCampaignId;

  @override
  ConsumerState<_PromoOffersCard> createState() => _PromoOffersCardState();
}

class _PromoOffersCardState extends ConsumerState<_PromoOffersCard> {
  static const _green = Color(0xFF059669);
  static const _greenDark = Color(0xFF065F46);
  static const _amber = Color(0xFFF59E0B);

  void _choose(PromoOffer o) {
    final service = ServiceItem(
      // Seller Hub products carry this id offset in the cart (see marketplace_cart.dart).
      id: 800000000 + o.productId,
      title: o.title,
      slug: 'offer-${o.campaignId}-${o.productId}',
      price: o.price,
      unit: o.packSize.isEmpty ? null : o.packSize,
      imageUrl: o.imageUrl,
      maxQuantity: 1,
    );
    ref.read(cartProvider.notifier).addPromoItem(service, o.campaignId);
    AppToast.show(context, '${o.title} added for ₹${o.price}.', type: AppToastType.success);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedCampaignId;
    final unlocked = widget.offers.where((o) => o.qualified && o.available && o.reason.isEmpty).length;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: _green.withValues(alpha: 0.10), blurRadius: 18, offset: const Offset(0, 6))],
        border: Border.all(color: const Color(0xFFD1FAE5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFFFFF7E0), Color(0xFFEAFBF2)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: _amber.withValues(alpha: 0.25), blurRadius: 8)]),
              child: const Icon(Icons.local_offer_rounded, size: 19, color: Color(0xFFD97706)),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Special offers for you', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: AppColors.navy)),
                SizedBox(height: 2),
                Text('Reach the spend target to pick one item at a special price', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.25)),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: unlocked > 0 ? _green : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: unlocked > 0 ? _green : const Color(0xFFFDE68A))),
              child: Text(
                selected != null ? 'Added' : (unlocked > 0 ? '$unlocked unlocked' : 'Pick 1'),
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: unlocked > 0 || selected != null ? (unlocked > 0 ? Colors.white : _greenDark) : const Color(0xFFB45309)),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(children: [
            for (final o in widget.offers) ...[
              _offerTile(o, selected),
              const SizedBox(height: 10),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _offerTile(PromoOffer o, int? selected) {
    final isSelected = selected != null && selected == o.campaignId;
    final usable = o.available && o.reason.isEmpty;
    final unlocked = o.qualified && usable;
    final eligible = o.eligibleSubtotal.toDouble();
    final target = o.threshold.toDouble();
    final needed = o.amountNeeded.toDouble();
    final progress = target <= 0 ? 1.0 : (eligible / target).clamp(0.0, 1.0);
    final accent = isSelected || unlocked ? _green : _amber;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFF0FDF6) : (unlocked ? const Color(0xFFF7FEFA) : const Color(0xFFFFFDF7)),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isSelected ? const Color(0xFF6EE7B7) : (unlocked ? const Color(0xFFA7F3D0) : const Color(0xFFFDEFC3)), width: isSelected ? 1.4 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF1F5F9))),
              clipBehavior: Clip.antiAlias,
              child: Opacity(
                opacity: unlocked || isSelected ? 1 : 0.92,
                child: AppRemoteImage(imageUrl: o.imageUrl, rawPath: o.imageUrl, title: o.title, width: 58, height: 58, fit: BoxFit.contain),
              ),
            ),
            if (!unlocked && !isSelected && usable)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 4)]),
                  child: const Icon(Icons.lock_rounded, size: 12, color: Color(0xFFB45309)),
                ),
              ),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.navy, height: 1.2)),
              const SizedBox(height: 5),
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(8)),
                  child: Text('₹${o.price}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _greenDark)),
                ),
                const SizedBox(width: 6),
                const Flexible(child: Text('offer price', style: TextStyle(fontSize: 11, color: AppColors.textSecondary))),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          _action(o, isSelected, unlocked, usable, selected),
        ]),
        if (!isSelected) ...[
          const SizedBox(height: 12),
          // Animated progress bar: it slides to the new value whenever the cart changes.
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: unlocked ? 1.0 : progress.clamp(0.0, 0.985)),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(children: [
                Container(height: 8, color: const Color(0xFFF3F4F6)),
                FractionallySizedBox(
                  widthFactor: v,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [accent.withValues(alpha: 0.75), accent])),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 7),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: unlocked
                  ? const Row(children: [
                      Icon(Icons.check_circle_rounded, size: 15, color: _green),
                      SizedBox(width: 5),
                      Flexible(child: Text('Offer unlocked - tap Choose to add it', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _greenDark))),
                    ])
                  : !usable
                      ? Text(!o.available ? 'This item is currently out of stock' : o.reason, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFBE123C)))
                      : Row(children: [
                          const Text('Add ', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                          _JumpNumber(value: needed, prefix: '₹', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFFB45309)), highlight: _green),
                          const Flexible(child: Text(' more to unlock', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
                        ]),
            ),
            const SizedBox(width: 8),
            _JumpNumber(value: (unlocked ? 100 : (progress * 100).floorToDouble().clamp(0.0, 99.0)), suffix: '%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: unlocked ? _green : const Color(0xFF92400E)), highlight: _green),
          ]),
          if (!unlocked && usable) ...[
            const SizedBox(height: 2),
            Row(children: [
              _JumpNumber(value: eligible, prefix: '₹', decimals: 0, style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary), highlight: _green),
              Text(' of ₹${target.toStringAsFixed(0)} eligible spend', style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
            ]),
          ],
        ],
      ]),
    );
  }

  Widget _action(PromoOffer o, bool isSelected, bool unlocked, bool usable, int? selected) {
    if (isSelected) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_circle_rounded, size: 16, color: _green),
          SizedBox(width: 4),
          Text('Added', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: _greenDark)),
        ]),
        InkWell(
          onTap: () => ref.read(cartProvider.notifier).removePromoItems(),
          borderRadius: BorderRadius.circular(8),
          child: const Padding(padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6), child: Text('Remove', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFBE123C)))),
        ),
      ]);
    }
    if (selected != null) {
      return const Text('One offer\nper order', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary, height: 1.25));
    }
    if (unlocked) {
      return FilledButton(
        onPressed: () => _choose(o),
        style: FilledButton.styleFrom(backgroundColor: _green, minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Choose', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
      );
    }
    return const SizedBox.shrink();
  }
}

class _ComboCartGroup extends ConsumerWidget {
  const _ComboCartGroup({required this.members});

  final List<CartItem> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (members.isEmpty) return const SizedBox.shrink();
    final first = members.first;
    final cart = ref.read(cartProvider.notifier);
    final count = (first.quantity / first.comboUnitQty).round().clamp(1, 99);
    final total = comboGroupTotal(members);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.surfaceVariant),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.redeem_rounded, size: 19, color: AppColors.groceryGreen),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.comboTitle ?? 'Combo offer',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.navy),
                    ),
                    Text(
                      'Combo \u00b7 ${members.length} ${members.length == 1 ? 'item' : 'items'}',
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove combo',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.textSecondary),
                onPressed: () => cart.removeCombo(first.comboKey!),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < members.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: AppRemoteImage(
                            imageUrl: members[i].service.imageUrl,
                            rawPath: members[i].service.imageUrl,
                            title: members[i].service.title,
                            categoryName: members[i].service.categorySlug,
                            slug: members[i].service.categorySlug,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                members[i].service.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary),
                              ),
                              Text(
                                [
                                  if ((members[i].service.unit ?? '').trim().isNotEmpty)
                                    members[i].service.unit!.trim(),
                                  '\u00d7 ${members[i].quantity}',
                                ].join(' \u00b7 '),
                                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '\u20b9${members[i].totalPrice}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () => cart.setComboCount(first.comboKey!, count - 1),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.remove, size: 18, color: AppColors.groceryGreen),
                      ),
                    ),
                    SizedBox(
                      width: 26,
                      child: Text('$count',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    ),
                    InkWell(
                      onTap: () => cart.setComboCount(first.comboKey!, count + 1),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.add, size: 18, color: AppColors.groceryGreen),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const Text('Combo total  ',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
              Text(
                '\u20b9$total',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Round icon badge used by the Instant / Take Away explainer cards in the delivery picker.
class _ModeBadge extends StatelessWidget {
  const _ModeBadge({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
        child: Icon(icon, size: 20, color: color),
      );
}

/// Small rounded "benefit" tag (e.g. "No delivery fee").
class _ModePill extends StatelessWidget {
  const _ModePill({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.swatchE3E8F0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: AppColors.groceryGreen),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ],
        ),
      );
}
