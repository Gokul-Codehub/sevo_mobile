part of 'booking_detail_screen.dart';

/// Live tracking snapshot for the detail screen's status tracker.
///
/// Added 2026-10-28: the tracker used to read only the booking's own
/// `status`, fetched once when the screen opened, so a job the technician
/// had already started showed "Requested" here while Live Tracking showed
/// "On the Way". This reads the same `/live-location/` payload the tracking
/// screen uses and refreshes every 10 s while the job is still active.
final _bookingLiveSnapshotProvider = FutureProvider.autoDispose
    .family<TrackingUpdate?, ({int id, String? token})>((ref, args) async {
  try {
    final token = (args.token ?? '').trim();
    final response = await ref.read(apiClientProvider).get(
          '/booking/${args.id}/live-location/',
          queryParameters: token.isNotEmpty ? {'token': token} : null,
        );
    final data = response.data;
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    final inner = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : map;
    final snap = TrackingUpdate.fromJson(inner, isWs: false);
    if (!snap.isTerminal) {
      final timer = Timer(const Duration(seconds: 10), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
    }
    return snap;
  } catch (_) {
    // Tracking not available for this booking (or offline): fall back to
    // the booking's own status, retry a little later.
    final timer = Timer(const Duration(seconds: 20), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
    return null;
  }
});

/// Works out the freshest status for a grocery order (its own record, or the live snapshot if that is further along)
/// and hands it to [GroceryOrderStatusView]. Same rule as [_LiveTimelineTracker], without the map.
class _GroceryStatusLoader extends ConsumerWidget {
  const _GroceryStatusLoader({required this.booking, required this.onHelp, this.onCancel, this.onInvoice});

  final Booking booking;
  final VoidCallback onHelp;
  final VoidCallback? onCancel;
  final VoidCallback? onInvoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = normalizeBookingStatus(booking.status);
    var status = own;
    if (!isBookingFinished(own) && !const {'draft', 'pending_payment', 'waiting_for_payment'}.contains(own)) {
      final live = ref.watch(_bookingLiveSnapshotProvider((id: booking.id, token: booking.trackingIdentifier))).valueOrNull;
      final liveStatus = normalizeBookingStatus(live?.status);
      if (liveStatus.isNotEmpty &&
          (isBookingFinished(liveStatus) || _TimelineTracker.indexFor(liveStatus) > _TimelineTracker.indexFor(own))) {
        status = liveStatus;
      }
    }
    final itemsTotal = booking.items.fold<Decimal>(Decimal.zero, (s, i) => s + i.totalPrice);
    final other = booking.totalAmount - itemsTotal;
    return GroceryOrderStatusView(
      booking: booking,
      feeLines: other > Decimal.zero
          ? splitGroceryFees(itemsTotal: itemsTotal, other: other, pricing: ref.watch(pricingConfigProvider))
          : null,
      status: status,
      itemThumb: (s) => _BookingItemThumb(service: s),
      onHelp: onHelp,
      onCancel: onCancel,
      onInvoice: onInvoice,
    );
  }
}

class _LiveTimelineTracker extends ConsumerWidget {
  const _LiveTimelineTracker({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = normalizeBookingStatus(booking.status);
    // Nothing live to ask about before payment or once the booking is over.
    if (isBookingFinished(own) ||
        const {'draft', 'pending_payment', 'waiting_for_payment'}.contains(own)) {
      return _TimelineTracker(currentStatus: own, grocery: booking.isGroceryBooking);
    }
    final live = ref
        .watch(_bookingLiveSnapshotProvider((id: booking.id, token: booking.trackingIdentifier)))
        .valueOrNull;
    final liveStatus = normalizeBookingStatus(live?.status);
    // Never go backwards: show whichever source is further along. A
    // finished live status (cancelled / completed) always wins.
    final useLive = liveStatus.isNotEmpty &&
        (isBookingFinished(liveStatus) ||
            _TimelineTracker.indexFor(liveStatus) > _TimelineTracker.indexFor(own));
    final status = useLive ? liveStatus : own;
    return _TimelineTracker(
      grocery: booking.isGroceryBooking,
      currentStatus: status,
      arrived: (live?.hasArrived ?? false) || isBookingArrivedStatus(status),
    );
  }
}

class _TimelineTracker extends StatelessWidget {
  const _TimelineTracker({required this.currentStatus, this.arrived = false, this.grocery = false});

  final String currentStatus;

  /// Grocery / vegetable order: delivery wording instead of the service steps.
  final bool grocery;

  static const _grocerySteps = [
    'Placed',
    'Confirmed',
    'Packing',
    'On the Way',
    'Arriving',
    'Delivered',
  ];

  /// Technician inside the 35 m arrival radius: "On the Way" reads "Arrived".
  final bool arrived;

  // Steps come from the shared stage table (booking_status.dart) — the
  // same one the chip, the list and live tracking use. Before 2026-10-28
  // this kept its own copy, which put feedback_pending / verified at
  // "In Progress" while the list had already filed them under History.
  static const _steps = [
    'Requested',
    'Confirmed',
    'Assigned',
    'On the Way',
    'In Progress',
    'Completed',
  ];

  int get _currentIndex => indexFor(currentStatus);

  /// Step index for a status; -1 for a booking that ended without the
  /// service (cancelled, rejected, unable to complete, quote declined).
  static int indexFor(String rawStatus) => switch (bookingStageOf(rawStatus)) {
        BookingStage.requested => 0,
        BookingStage.confirmed => 1,
        BookingStage.assigned => 2,
        BookingStage.onTheWay => 3,
        BookingStage.inProgress => 4,
        BookingStage.completed => 5,
        BookingStage.ended || BookingStage.cancelled => -1,
      };

  static String _endedMessage(String status) => switch (normalizeBookingStatus(status)) {
        'refund_requested' => 'Booking Cancelled — Refund in Progress',
        'refunded' => 'Booking Cancelled — Refunded',
        'rejected' => 'This booking was rejected',
        'expired' => 'This booking expired before it was confirmed',
        'unable_to_complete' => 'The job could not be completed',
        'customer_rejected' => 'You declined the quotation',
        'estimation_closed' => 'This estimate was closed',
        _ => 'This booking has been cancelled',
      };

  @override
  Widget build(BuildContext context) {
    // Mode colour: green for grocery orders (GroceryTheme), navy otherwise.
    final accent = Theme.of(context).colorScheme.primary;
    if (indexFor(currentStatus) < 0) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.errorLight,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            const Icon(Icons.cancel, color: AppColors.error, size: 20),
            const SizedBox(width: 10),
            Text(
              _endedMessage(currentStatus),
              style: const TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      );
    }

    final activeIndex = _currentIndex;

    return Row(
      children: List.generate(_steps.length * 2 - 1, (index) {
        if (index.isOdd) {
          // Connector Line
          final stepIndex = index ~/ 2;
          final isCompleted = stepIndex < activeIndex;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              height: 2.5,
              color: isCompleted ? accent : AppColors.divider,
            ),
          );
        }

        final stepIndex = index ~/ 2;
        final isCompleted = stepIndex < activeIndex;
        final isCurrent = stepIndex == activeIndex;
        final label = (stepIndex == 3 && arrived) ? 'Arrived' : (grocery ? _grocerySteps : _steps)[stepIndex];

        return Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: isCurrent ? 26 : 24,
              height: isCurrent ? 26 : 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isCompleted
                    ? accent
                    : isCurrent
                        ? AppColors.primaryLight
                        : AppColors.surface,
                border: Border.all(
                  color: (isCompleted || isCurrent)
                      ? accent
                      : AppColors.border,
                  width: isCurrent ? 2.5 : 1.5,
                ),
                boxShadow: isCurrent
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: isCompleted
                      ? const Icon(Icons.check_rounded,
                          key: ValueKey('done'), size: 14, color: Colors.white)
                      : isCurrent
                          ? PulseDot(
                              key: const ValueKey('active'),
                              size: 8,
                              color: accent,
                            )
                          : const SizedBox.shrink(key: ValueKey('idle')),
                ),
              ),
            ),
            const SizedBox(height: 5),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: (isCompleted || isCurrent)
                    ? FontWeight.bold
                    : FontWeight.normal,
                color: isCurrent
                    ? AppColors.navy
                    : isCompleted
                        ? accent
                        : AppColors.textSecondary,
              ),
              child: Text(label),
            ),
          ],
        );
      }),
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow({
    required this.label,
    required this.amount,
    this.isBold = false,
    this.multiline = false,
    this.leftFlex = false,
  });

  final String label;
  final String amount;
  final bool isBold;
  final bool multiline;
  final bool leftFlex;

  @override
  Widget build(BuildContext context) {
    final labelText = Text(
      label,
      style: TextStyle(
        fontSize: isBold ? 14 : 12,
        fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
        color: isBold ? AppColors.navy : AppColors.navy,
      ),
    );
    final valueText = Text(
      amount,
      textAlign: TextAlign.right,
      style: TextStyle(
        fontSize: isBold ? 18 : 12,
        fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
        color: AppColors.navy,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leftFlex)
            Expanded(child: labelText)
          else
            Flexible(flex: 0, child: labelText),
          const SizedBox(width: 16),
          leftFlex
              ? valueText
              : Expanded(child: multiline ? valueText : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: valueText,
                )),
        ],
      ),
    );
  }
}

BoxDecoration _bdCardDecoration() => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        BoxShadow(
          color: AppColors.blue900.withValues(alpha: 0.06),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ],
    );

class _BdDivider extends StatelessWidget {
  const _BdDivider();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Divider(height: 1, thickness: 0.8, color: AppColors.swatchEDF0F5),
      );
}

class _BdMeta extends StatelessWidget {
  const _BdMeta(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.swatch6B7788),
          const SizedBox(width: 6),
          Text(text,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.navy)),
        ],
      );
}

// Fixed 2026-09-17 per explicit report ("there is hardcoded like Advance
// paid even i dont have made any payment"): this used to be two
// unconditional _BillRow widgets ("Advance Paid" / "Balance Remaining")
// computed from a fabricated 20%-of-total split that booking_models.dart
// invented whenever the backend didn't send a real advance_amount — which,
// per the real booking API, it never does. There is no advance/deposit
// concept in the backend at all. This now shows only what payment_status
// actually says: a real "Amount Paid" row when the booking is genuinely
// 'paid', an honest "Amount Due" row otherwise, and a plain status line for
// 'refunded' — never an invented partial figure.
List<Widget> _paymentSummaryRows(Booking booking) {
  switch (booking.paymentStatus) {
    case 'paid':
      return [
        _BillRow(
          label: 'Amount Paid',
          amount: '₹${booking.totalAmount}',
        ),
      ];
    case 'refunded':
      return [
        const _BillRow(
          label: 'Payment Status',
          amount: 'Refunded',
        ),
      ];
    case 'partially_paid':
      return [
        const _BillRow(
          label: 'Payment Status',
          amount: 'Partially Paid',
        ),
      ];
    case 'pending':
    default:
      return [
        _BillRow(
          label: 'Amount Due',
          amount: '₹${booking.totalAmount}',
        ),
      ];
  }
}

Widget _buildTechAvatarFallback(String? name) {
  final initial = (name != null && name.trim().isNotEmpty)
      ? name.trim()[0].toUpperCase()
      : 'T';
  return Container(
    width: 48,
    height: 48,
    color: AppColors.primary,
    child: Center(
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    ),
  );
}

/// Package picture for a booking line. The booking record (cart_data) only
/// stores id / name / price / quantity, so when the item carries no image we
/// look the package up in the catalog by id (falling back to exact title).
final bookingItemImageProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, key) async {
  final sep = key.indexOf('|');
  final id = int.tryParse(key.substring(0, sep));
  final title = key.substring(sep + 1).trim();
  if (title.isEmpty) return null;
  final res = await ref.watch(catalogRepositoryProvider).searchServices(title);
  if (res is! Success<List<ServiceItem>>) return null;
  bool hasImg(ServiceItem s) => (s.imageUrl ?? '').trim().isNotEmpty;
  for (final s in res.data) {
    if (s.id == id && hasImg(s)) return s.imageUrl;
  }
  for (final s in res.data) {
    if (s.title.trim().toLowerCase() == title.toLowerCase() && hasImg(s)) {
      return s.imageUrl;
    }
  }
  return null;
});

class _BookingItemThumb extends ConsumerWidget {
  const _BookingItemThumb({required this.service});
  final ServiceItem service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var url = service.imageUrl;
    if ((url ?? '').trim().isEmpty) {
      final lookup = ref
          .watch(bookingItemImageProvider('${service.id}|${service.title}'));
      // Shimmer while the lookup runs, so the category icon never flashes
      // before the real picture.
      if (lookup.isLoading) {
        return const ShimmerBox(width: 84, height: 84, borderRadius: 0);
      }
      url = lookup.valueOrNull;
    }
    return AppRemoteImage(
      imageUrl: url,
      rawPath: url,
      categoryName: service.categoryName,
      slug: service.slug,
      semanticIcon:
          ImageUrlHelper.mapCategoryIcon(service.categoryName, service.slug),
      width: 84,
      height: 84,
      fit: BoxFit.cover,
    );
  }
}


// ── Pay after service ───────────────────────────────────────────────────────

/// A finished booking that has not been paid yet (cash-on-service).
bool _awaitingServicePayment(Booking b) {
  const done = {
    'completed',
    'awaiting_verification',
    'verified',
    'feedback_pending',
    'feedback_received',
  };
  const settled = {'paid', 'collected', 'refunded', 'partially_refunded', 'cancelled'};
  return done.contains(b.status) && !settled.contains(b.paymentStatus);
}

class _PayAfterServiceCard extends ConsumerStatefulWidget {
  const _PayAfterServiceCard({required this.booking});

  final Booking booking;

  @override
  ConsumerState<_PayAfterServiceCard> createState() => _PayAfterServiceCardState();
}

class _PayAfterServiceCardState extends ConsumerState<_PayAfterServiceCard> {
  bool _busy = false;

  Future<void> _payOnline() async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pay online',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.navy)),
            const SizedBox(height: 6),
            Text('Amount: \u20B9${widget.booking.totalAmount}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7E0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Test payment - no real money is charged while the payment gateway is being set up.',
                style: TextStyle(fontSize: 12, color: Color(0xFF8A6100), fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Pay now'),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    // Short pause so the test payment feels like a real one.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final result = await ref.read(bookingRepositoryProvider).settlePaymentOnline(widget.booking.id);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Success():
        ref.invalidate(bookingDetailProvider(widget.booking.id));
        ref.invalidate(myBookingsProvider);
        AppToast.show(context, 'Payment successful. Thank you!', type: AppToastType.info);
      case Failure(:final error):
        AppToast.show(context, error.message, type: AppToastType.error);
    }
  }

  Future<void> _payCash() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pay cash'),
        content: Text(
          'Please hand \u20B9${widget.booking.totalAmount} in cash to your technician. '
          'They will mark it as received.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Payment due',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.navy)),
          const SizedBox(height: 4),
          Text('Your service is complete. Pay \u20B9${widget.booking.totalAmount} online or in cash.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _payOnline,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.payment),
                  label: const Text('Pay online'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _payCash,
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Pay cash'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The OTP cards the web My Bookings page shows, with its GT rules: the pickup
/// OTP disappears once the trip is under way, the Delivery OTP is shown only
/// while the server returns it, and the cash code only while cash is pending.
List<Widget> _otpCards(Booking b) {
  final s = b.status;
  if (isBookingFinished(s)) return const [];
  final gt = _isLogisticsBooking(b);
  final out = <Widget>[];
  void add(String label, String hint, String code, Color fg, Color bg) {
    out
      ..add(Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: fg.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: fg,
                          letterSpacing: 0.5)),
                  const SizedBox(height: 2),
                  Text(hint,
                      style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.85), height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: fg.withValues(alpha: 0.35)),
              ),
              child: SelectableText(code,
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 3,
                      color: fg)),
            ),
          ],
        ),
      ))
      ..add(const SizedBox(height: 12));
  }

  final start = b.startOtp;
  final active = const {'assigned', 'accepted', 'on_the_way', 'arrived', 'in_progress', 'proof_submitted'}
      .contains(s);
  final hideStart = (gt && const {'in_progress', 'proof_submitted'}.contains(s)) ||
      (b.deliveryOtp != null && s == 'in_progress');
  if (start != null && active && !hideStart) {
    add(
      gt ? 'PICKUP OTP' : 'SERVICE START OTP',
      gt
          ? 'Share this code with the driver at pickup to start the trip'
          : 'Share this code with your technician on arrival to begin work',
      start,
      const Color(0xFFC2410C),
      const Color(0xFFFFF7ED),
    );
  }
  if (gt && b.deliveryOtp != null) {
    add(
      'DELIVERY OTP',
      'Share this code with the driver only after your goods have been delivered',
      b.deliveryOtp!,
      AppColors.emerald700,
      AppColors.swatchECFDF5,
    );
  }
  if (b.paymentConfirmationOtp != null) {
    add(
      'CASH PAYMENT OTP',
      gt
          ? 'Driver reported cash collection. Share this code with your driver to confirm the payment.'
          : 'Technician reported cash collection. Share this code to confirm the payment.',
      b.paymentConfirmationOtp!,
      AppColors.blue900,
      AppColors.swatchE8EDF7,
    );
  }
  return out;
}

/// Goods Transport / Packers & Movers bookings (the only ones with editable stops).
bool _isLogisticsBooking(Booking b) {
  if (b.isLogistics) return true;
  for (final i in b.items) {
    final slug = (i.service.categorySlug ?? '').toLowerCase();
    final title = i.service.title.toLowerCase();
    if (slug.contains('goods_transport') ||
        slug.contains('packers') ||
        title.startsWith('packers & movers')) {
      return true;
    }
  }
  return false;
}

/// "How this fare was calculated" for a Goods Transport booking (web
/// booking card, 2026-10-27): the non-zero lines of the server's
/// `fare_breakdown`. Display only — the total stays the server's amount.
class _GtFareLines extends StatelessWidget {
  const _GtFareLines({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final km = booking.tripDistanceKm;
    const muted = TextStyle(fontSize: 11.5, color: AppColors.textSecondary);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.only(left: 10),
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: AppColors.border, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            km > 0
                ? 'HOW THIS FARE WAS CALCULATED · ${km.toStringAsFixed(1)} KM ROUTE'
                : 'HOW THIS FARE WAS CALCULATED',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          for (final line in booking.gtFareLines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Row(
                children: [
                  Expanded(child: Text(line.$1, style: muted)),
                  Text(
                    '₹${line.$2.toStringAsFixed(line.$2 % 1 == 0 ? 0 : 2)}',
                    style: muted.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                ],
              ),
            ),
          if (booking.minimumFareApplied)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text('Minimum fare applied', style: muted),
            ),
        ],
      ),
    );
  }
}
