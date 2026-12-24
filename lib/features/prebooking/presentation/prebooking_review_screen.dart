import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/app_toast.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../addresses/domain/address_notifier.dart' show selectedAddressProvider;
import '../../addresses/presentation/widgets/location_sheet.dart' show showLocationSheet;
import '../../auth/domain/auth_notifier.dart' show currentUserProvider;
import '../../booking/domain/cart_notifier.dart' show isUserAuthenticatedProvider;
import '../../catalog/data/marketplace_catalog_repository.dart' show deliveryPointProvider;
import '../../orders/data/marketplace_online_payment.dart';
import '../../payment/domain/payment_models.dart' show PaymentOrder;
import '../../../shared/widgets/app_remote_image.dart';
import '../../../shared/widgets/cart_fly.dart' show flyToBookings;
import '../../catalog/data/marketplace_catalog_repository.dart' show marketplaceProductDetailProvider;
import 'prebookings_view.dart' show openMyPreBookings;
import '../data/prebooking_models.dart';
import '../data/prebooking_repository.dart';
import '../domain/prebooking_cart.dart';

const Color _green = Color(0xFF157038);
const Color _page = Color(0xFFF6F8F6);

final _preBookSlotsProvider = FutureProvider.autoDispose<PreBookSlots>((ref) async {
  final result = await ref.watch(preBookingRepositoryProvider).slots();
  switch (result) {
    case Success(:final data):
      return data;
    case Failure(:final error):
      throw error;
  }
});

enum _Pay { cash, online }

/// Step 2: delivery address, day and slot, payment - then book.
class PreBookingReviewScreen extends ConsumerStatefulWidget {
  const PreBookingReviewScreen({super.key, this.embedded = false, this.tabs});

  /// Shown as the Pre-book tab of the Cart page: cart-style app bar with the tab bar underneath.
  final bool embedded;
  final PreferredSizeWidget? tabs;

  @override
  ConsumerState<PreBookingReviewScreen> createState() => _PreBookingReviewScreenState();
}

class _PreBookingReviewScreenState extends ConsumerState<PreBookingReviewScreen> {
  DateTime? _date;
  int? _slotId;
  _Pay _pay = _Pay.cash;
  bool _busy = false;
  String? _error;
  final _addrKey = GlobalKey();
  final _dayKey = GlobalKey();
  final _slotKey = GlobalKey();
  String? _missing; // 'address' | 'day' | 'slot': the field to draw attention to

  /// Scroll the missing field into view and outline it until the customer fixes it.
  void _focusMissing(String which, String message) {
    setState(() {
      _missing = which;
      _error = message;
    });
    final key = which == 'address' ? _addrKey : (which == 'day' ? _dayKey : _slotKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), curve: Curves.easeOut, alignment: 0.1);
    });
    HapticFeedback.mediumImpact();
  }

  String get _address {
    final signedIn = ref.read(isUserAuthenticatedProvider);
    final saved = signedIn ? ref.read(selectedAddressProvider) : null;
    final full = saved?.formattedAddress.trim() ?? '';
    if (full.isNotEmpty) return full;
    return ref.read(deliveryPointProvider).label.trim();
  }

  Future<void> _book(PreBookSlots slots) async {
    final lines = ref.read(preBookCartProvider).values.toList();
    final date = _date;
    final slotId = _slotId;
    if (!ref.read(isUserAuthenticatedProvider)) {
      context.push('/login');
      return;
    }
    if (_address.isEmpty) {
      _focusMissing('address', 'Choose a delivery address first.');
      return;
    }
    if (date == null) {
      _focusMissing('day', 'Choose a delivery day.');
      return;
    }
    if (slotId == null) {
      _focusMissing('slot', 'Choose a delivery slot.');
      return;
    }
    final go = await _confirmSheet(date, slots);
    if (go != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(preBookingRepositoryProvider);
    final req = PreBookRequest(
      address: _address,
      date: date,
      slotId: slotId,
      warehouseId: slots.warehouseId,
      lines: [for (final l in lines) (sellerProductId: l.product.sellerProductId, quantity: l.quantity)],
    );

    if (_pay == _Pay.cash) {
      final r = await repo.createCash(req);
      if (!mounted) return;
      switch (r) {
        case Success(:final data):
          _done(data);
        case Failure(:final error):
          setState(() {
            _busy = false;
            _error = error.message;
          });
      }
      return;
    }

    // Online: server opens the payment, the gateway collects it, the server checks it and only then books.
    final started = await repo.startOnline(req);
    if (!mounted) return;
    if (started is Failure<PreBookPaymentIntent>) {
      setState(() {
        _busy = false;
        _error = started.error.message;
      });
      return;
    }
    final intent = (started as Success<PreBookPaymentIntent>).data;
    final user = ref.read(currentUserProvider);
    final completion = await ref.read(paymentLauncherProvider).launch(
          PaymentOrder(
            orderId: intent.razorpayOrderId,
            amount: intent.amount,
            amountInPaiseDirect: intent.amountPaise,
            keyId: intent.keyId.isEmpty ? null : intent.keyId,
          ),
          name: user?.name ?? '',
          email: user?.email ?? '',
          phone: user?.phone ?? '',
        );
    if (!mounted) return;
    if (!completion.askServer) {
      // A gateway error (UPI left pending, bank timeout) can still end with money taken: the server then creates the
      // pre-order by itself a little later, so never invite a second payment without this warning.
      if (!completion.cancelledByUser) ref.invalidate(myPreBookingsProvider);
      setState(() {
        _busy = false;
        _error = completion.cancelledByUser
            ? null
            : '${plainGatewayReason(completion.message)} If money was deducted, your pre-order will appear in My Bookings shortly - please check there before paying again.';
      });
      if (completion.cancelledByUser) AppToast.show(context, 'Payment cancelled. Nothing was ordered.', type: AppToastType.info);
      return;
    }
    final verified = await repo.verifyOnline(
      intentId: intent.intentId,
      orderId: intent.razorpayOrderId,
      paymentId: completion.paymentId,
      signature: completion.signature,
    );
    if (!mounted) return;
    switch (verified) {
      case Success(:final data):
        _done(data);
      case Failure(:final error):
        // The money may have moved: never say "failed" flatly.
        ref.invalidate(myPreBookingsProvider);
        setState(() {
          _busy = false;
          _error = "We couldn't confirm your payment yet (${error.message}). If money was deducted, your pre-order will appear in My Bookings shortly - please check there before paying again, or contact support.";
        });
    }
  }

  /// Last look before booking, like the cart: where, when, how much. The address can still be changed here.
  Future<bool?> _confirmSheet(DateTime date, PreBookSlots slots) {
    final slot = slots.days.expand((d) => d.slots).where((x) => x.id == _slotId).firstOrNull;
    return showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetCtx) => Consumer(
        builder: (ctx, r, _) {
          r.watch(selectedAddressProvider);
          final addr = _address;
          final total = r.watch(preBookCartTotalProvider);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Confirm your pre-order', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.navy)),
                const SizedBox(height: 4),
                const Text('Please check the delivery address before we book.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                const SizedBox(height: 14),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.location_on_rounded, size: 20, color: _green),
                  const SizedBox(width: 8),
                  Expanded(child: Text(addr.isEmpty ? 'No delivery address selected' : addr, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.35))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  const Icon(Icons.event_available_rounded, size: 20, color: _green),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${DateFormat('EEE, d MMM').format(date)}${slot == null ? '' : '  •  ${slot.display}'}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Icon(_pay == _Pay.cash ? Icons.payments_outlined : Icons.credit_card_rounded, size: 20, color: _green),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_pay == _Pay.cash ? 'Pay on delivery  •  ₹$total' : 'Pay online  •  ₹$total', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                ]),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: addr.isEmpty ? null : () => Navigator.of(sheetCtx).pop(true),
                    style: FilledButton.styleFrom(backgroundColor: _green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                    child: Text(_pay == _Pay.cash ? 'Confirm & book' : 'Confirm & pay', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => showLocationSheet(context),
                    child: const Text('Change address', style: TextStyle(fontWeight: FontWeight.w700, color: _green)),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _bottomBar(Decimal total, PreBookSlots? slots) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, -4))]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FilledButton(
            onPressed: _busy || slots == null ? null : () => _book(slots),
            style: FilledButton.styleFrom(backgroundColor: _green, minimumSize: const Size.fromHeight(58), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(29))),
            child: _busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('₹$total', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      const Text('TOTAL AMOUNT', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
                    ]),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_pay == _Pay.cash ? 'Place pre-order' : 'Pay & pre-order', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward_rounded, size: 20),
                    ]),
                  ]),
          ),
          const SizedBox(height: 6),
          const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.lock_outline_rounded, size: 13, color: AppColors.textHint),
            SizedBox(width: 4),
            Text('Your payment is 100% secure', style: TextStyle(fontSize: 11.5, color: AppColors.textHint)),
          ]),
        ]),
      ),
    );
  }

  void _done(PreBooking booking) {
    final firstPhoto = ref.read(preBookCartProvider).values.firstOrNull;
    final fromCtx = context;
    ref.read(preBookCartProvider.notifier).clear();
    ref.invalidate(myPreBookingsProvider);
    setState(() => _busy = false);
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheet) => _ConfirmedSheet(
        booking: booking,
        onDone: () async {
          Navigator.of(sheet).pop();
          openMyPreBookings(context, ref);
          // The booking drops into the Bookings tab, which pops (a beat later, once that page is showing).
          if (firstPhoto != null) {
            final img = ref.read(marketplaceProductDetailProvider(firstPhoto.product.sellerProductId)).valueOrNull;
            await Future<void>.delayed(const Duration(milliseconds: 350));
            if (fromCtx.mounted) flyToBookings(fromCtx, imageUrl: img?.thumbnailUrl ?? img?.primaryImage, title: firstPhoto.product.title);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = ref.watch(preBookCartProvider).values.toList();
    final total = ref.watch(preBookCartTotalProvider);
    ref.watch(selectedAddressProvider);
    final slotsAsync = ref.watch(_preBookSlotsProvider);
    final address = _address;

    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(
        backgroundColor: widget.embedded ? AppColors.swatchF8F4EF : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        bottom: widget.tabs,
        leading: widget.embedded
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
                onPressed: () => Navigator.of(context).canPop() ? Navigator.of(context).pop() : context.go('/'),
              )
            : null,
        title: Text(widget.embedded ? 'My Cart' : 'Review pre-order', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy, fontSize: 18)),
      ),
      bottomNavigationBar: lines.isEmpty ? null : _bottomBar(total, slotsAsync.valueOrNull),
      body: lines.isEmpty && !_busy
          ? EmptyState(
              icon: Icons.shopping_basket_outlined,
              title: 'Your pre-order is empty',
              body: 'Add vegetables or fruits to book them ahead.',
              actionLabel: 'Browse fruits & vegetables',
              onAction: () => widget.embedded ? context.push('/prebooking') : context.pop(),
            )
          : slotsAsync.when(
              loading: () => const LoadingState(),
              error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(_preBookSlotsProvider)),
              data: (slots) {
                final days = slots.days.where((d) => d.slots.isNotEmpty).toList();
                final selectedDay = days.where((d) => _date != null && d.date.year == _date!.year && d.date.month == _date!.month && d.date.day == _date!.day).firstOrNull;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 0, 10),
                      child: Row(children: [
                        const Icon(Icons.shopping_basket_outlined, size: 20, color: _green),
                        const SizedBox(width: 8),
                        Text('Items (${lines.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.navy)),
                        const Spacer(),
                        InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => widget.embedded ? context.push('/prebooking') : context.pop(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(color: const Color(0xFFEFF3F1), borderRadius: BorderRadius.circular(20)),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.add_rounded, size: 18, color: _green),
                              SizedBox(width: 4),
                              Text('Add More', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _green)),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                    for (final l in lines) PreBookLineRow(line: l),
                    const SizedBox(height: 4),
                    _Card(
                      key: _addrKey,
                      highlight: _missing == 'address' && address.isEmpty,
                      title: 'Deliver to',
                      trailing: TextButton(onPressed: () => showLocationSheet(context), child: const Text('Change', style: TextStyle(fontWeight: FontWeight.w800, color: _green))),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(Icons.location_on_rounded, size: 20, color: _green),
                        const SizedBox(width: 8),
                        Expanded(child: Text(address.isEmpty ? 'Select a delivery address' : address, style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textPrimary))),
                      ]),
                    ),
                    _Card(
                      key: _dayKey,
                      highlight: _missing == 'day' || _missing == 'slot',
                      title: 'Delivery day',
                      child: days.isEmpty
                          ? const Text('No delivery slots are open right now. Please try again later.', style: TextStyle(color: AppColors.textSecondary))
                          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Theme(
                                data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme.copyWith(primary: _green)),
                                child: CalendarDatePicker(
                                  key: ValueKey(days.length),
                                  initialDate: _date ?? days.first.date,
                                  firstDate: DateUtils.dateOnly(days.first.date),
                                  lastDate: DateUtils.dateOnly(days.last.date),
                                  selectableDayPredicate: (d) => days.any((x) => DateUtils.isSameDay(x.date, d)),
                                  onDateChanged: (d) => setState(() {
                                    _date = d;
                                    _missing = _missing == 'day' ? null : _missing;
                                    _slotId = null;
                                    _error = null;
                                  }),
                                ),
                              ),
                              if (selectedDay != null) ...[
                                const SizedBox(height: 14),
                                Text('Delivery slot', key: _slotKey, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _missing == 'slot' ? const Color(0xFFD92D20) : AppColors.textSecondary)),
                                const SizedBox(height: 8),
                                LayoutBuilder(builder: (context, box) {
                                  const gap = 10.0;
                                  final w = (box.maxWidth - gap) / 2;
                                  return Wrap(spacing: gap, runSpacing: gap, children: [
                                    for (final s in selectedDay.slots)
                                      SizedBox(
                                        width: w,
                                        height: 46,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(23),
                                          onTap: () => setState(() {
                                            _slotId = s.id;
                                            _missing = null;
                                            _error = null;
                                          }),
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 150),
                                            alignment: Alignment.center,
                                            padding: const EdgeInsets.symmetric(horizontal: 6),
                                            decoration: BoxDecoration(
                                              color: _slotId == s.id ? _green : Colors.white,
                                              borderRadius: BorderRadius.circular(23),
                                              border: Border.all(color: _slotId == s.id ? _green : const Color(0xFFD9E2DC)),
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(s.display, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _slotId == s.id ? Colors.white : AppColors.textPrimary)),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ]);
                                }),
                              ],
                              if (!slots.sameDayEnabled) ...[
                                const SizedBox(height: 10),
                                const Text('Same-day pre-order is not available. Earliest delivery is tomorrow.', style: TextStyle(fontSize: 11.5, color: AppColors.textHint)),
                              ],
                            ]),
                    ),
                    _Card(
                      title: 'Payment',
                      child: Column(children: [
                        _PayTile(selected: _pay == _Pay.cash, title: 'Pay on delivery', subtitle: 'No payment now. Pay when your order arrives.', icon: Icons.payments_outlined, onTap: () => setState(() => _pay = _Pay.cash)),
                        const SizedBox(height: 8),
                        _PayTile(selected: _pay == _Pay.online, title: 'Pay online now', subtitle: 'UPI, cards, netbanking. Refunded if we can’t fulfil it.', icon: Icons.credit_card_rounded, onTap: () => setState(() => _pay = _Pay.online)),
                      ]),
                    ),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE6EDE8))),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        const Text('Items total', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                        Text('₹$total', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: _green)),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    const Text('Prices are the pre-order prices at the time you order. We confirm your pre-order, then deliver it in your chosen slot.', style: TextStyle(fontSize: 11.5, color: AppColors.textHint, height: 1.35)),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFFFF1F1), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF5C6C6))),
                        child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFB42318), fontWeight: FontWeight.w600, height: 1.35)),
                      ),
                    ],
                  ],
                );
              },
            ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.title, required this.child, this.trailing, this.highlight = false});
  final bool highlight;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: highlight ? const Color(0xFFD92D20) : const Color(0xFFE6EDE8), width: highlight ? 1.8 : 1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.navy))),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 8),
          child,
        ]),
      );
}

/// One basket line, laid out like a cart item (photo, name, size • price, total, − 1 + pill).
class PreBookLineRow extends ConsumerWidget {
  const PreBookLineRow({super.key, required this.line});
  final PreBookLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.read(preBookCartProvider.notifier);
    final p = line.product;
    final detail = ref.watch(marketplaceProductDetailProvider(p.sellerProductId)).valueOrNull;
    final image = detail?.thumbnailUrl ?? detail?.primaryImage;
    final mrp = detail?.mrp;
    final unit = p.price ?? Decimal.zero;
    final showMrp = mrp != null && mrp > unit;
    Widget stepBtn(IconData i, VoidCallback f) => InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: f,
          child: Padding(padding: const EdgeInsets.all(8), child: Icon(i, size: 20, color: _green)),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 12, offset: Offset(0, 3))]),
      child: Row(children: [
        SizedBox(
          width: 68,
          height: 68,
          child: AppRemoteImage(imageUrl: image, title: p.title, fit: BoxFit.contain, borderRadius: BorderRadius.circular(12)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.navy, height: 1.25)),
            const SizedBox(height: 3),
            Text('${p.sizeText}${p.sizeText.isEmpty ? '' : ' • '}₹$unit', style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Row(children: [
              Text('₹${line.lineTotal}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.navy)),
              if (showMrp) ...[
                const SizedBox(width: 6),
                Text('₹${mrp * Decimal.fromInt(line.quantity)}', style: const TextStyle(fontSize: 12.5, color: AppColors.textHint, decoration: TextDecoration.lineThrough)),
              ],
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        Container(
          decoration: BoxDecoration(color: const Color(0xFFEFF3F1), borderRadius: BorderRadius.circular(22)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            stepBtn(Icons.remove_rounded, () => cart.decrement(p)),
            Text('${line.quantity}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            stepBtn(Icons.add_rounded, () => cart.increment(p)),
          ]),
        ),
      ]),
    );
  }
}

class _PayTile extends StatelessWidget {
  const _PayTile({required this.selected, required this.title, required this.subtitle, required this.icon, required this.onTap});
  final bool selected;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEAF5EE) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? _green : const Color(0xFFD9E2DC), width: selected ? 1.5 : 1),
          ),
          child: Row(children: [
            Icon(icon, color: selected ? _green : AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.3)),
              ]),
            ),
            Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: selected ? _green : AppColors.textHint),
          ]),
        ),
      );
}

class _ConfirmedSheet extends StatelessWidget {
  const _ConfirmedSheet({required this.booking, required this.onDone});
  final PreBooking booking;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final date = booking.date == null ? '' : DateFormat('EEE, d MMM').format(booking.date!);
    return Container(
      padding: EdgeInsets.fromLTRB(24, 14, 24, 24 + MediaQuery.of(context).padding.bottom),
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD4D8D6), borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 22),
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: _green.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: const Icon(Icons.check_rounded, size: 38, color: _green),
        ),
        const SizedBox(height: 14),
        const Text('Pre-order placed', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: AppColors.navy)),
        const SizedBox(height: 6),
        Text('Booking #${booking.orderNumber}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        if (date.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('$date  •  ${booking.slotWindow}', style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
        ],
        const SizedBox(height: 14),
        const Text('We will confirm your pre-order shortly. You can follow it under Bookings, Pre-orders.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary)),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: onDone,
          style: FilledButton.styleFrom(backgroundColor: _green, minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))),
          child: const Text('View my pre-orders', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }
}
