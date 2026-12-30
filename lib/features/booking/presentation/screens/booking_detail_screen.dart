import '../../../tracking/data/call_service.dart';
import '../../../../core/refresh/refresh_runner.dart';
import '../../../../core/analytics/analytics_manager.dart';
import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:decimal/decimal.dart';
import '../../../../core/storage/app_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/errors/api_error.dart';
import '../../../../core/network/api_client.dart';
import '../../../tracking/domain/tracking_models.dart';
import '../../../../core/utils/image_url_helper.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/theme/grocery_theme.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../catalog/domain/catalog_models.dart';
import '../../../tracking/presentation/widgets/gt_trip_cards.dart' show GtStopsEditorCard;
import '../../../logistics/domain/logistics_providers.dart'
    show selectedBookingDateProvider, selectedBookingServiceIdProvider, selectedTimeSlotProvider;
import '../../../logistics/presentation/widgets/gt_slot_picker.dart' show GtSlotPicker;
import '../../../logistics/presentation/widgets/slot_picker_widget.dart' show SlotPickerWidget;
import '../../data/booking_repository.dart';
import '../../domain/booking_models.dart';
import '../../domain/booking_providers.dart';
import '../../../addresses/domain/address_models.dart' show Address;
import '../../../addresses/domain/address_notifier.dart' show addressListProvider;
import '../widgets/active_quote_card.dart';
import '../widgets/mason_quote_payment_card.dart';
import '../../domain/mason_rules.dart' show bookingAmountLabel;
import 'pdf_viewer_screen.dart';
import '../widgets/grocery_order_status_view.dart';
import '../../domain/grocery_fee_split.dart';
import '../../../pricing/domain/pricing_providers.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../../shared/utils/app_toast.dart';

part 'booking_detail_screen_part2.dart';

/// Comprehensive booking detail screen with timeline, actions, and technician info.
class BookingDetailScreen extends ConsumerWidget {
  const BookingDetailScreen({
    super.key,
    required this.bookingId,
    this.initialBooking,
  });

  final int bookingId;
  final Booking? initialBooking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final bookingAsync = ref.watch(bookingDetailProvider(bookingId));
    final booking = bookingAsync.valueOrNull ?? initialBooking;

    final scaffold = Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text((booking?.isGroceryBooking ?? false) ? 'Order Details' : 'Booking Details'),
        actions: [
          IconButton(
        tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.refresh(bookingDetailProvider(bookingId)),
          ),
        ],
      ),
      body: booking != null
          ? _buildContent(context, ref, theme, booking)
          : bookingAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  children: [
                    ShimmerCard(height: 120),
                    SizedBox(height: 16),
                    ShimmerCard(height: 180),
                    SizedBox(height: 16),
                    ShimmerCard(height: 140),
                  ],
                ),
              ),
              error: (err, stackTrace) => ErrorStateWidget(
                message: err.toString(),
                onRetry: () => ref.refresh(bookingDetailProvider(bookingId)),
              ),
              data: (b) => _buildContent(context, ref, theme, b),
            ),
    );
    // Colour by order type (2026-10-28): a grocery order's detail screen
    // uses the green grocery theme; services / goods transport stay navy.
    return (booking?.isGroceryBooking ?? false)
        ? GroceryTheme(child: scaffold)
        : scaffold;
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    Booking booking,
  ) {
    // Grocery / vegetable orders get their own status page: no map, only the order's progress.
    if (booking.isGroceryBooking) {
      return _GroceryStatusLoader(
        booking: booking,
        onHelp: () => context.push('/support/new?topic=booking&booking=${booking.id}&ref=${Uri.encodeQueryComponent(booking.requestId)}'),
        onCancel: booking.canCancel ? () => _showCancelDialog(context, ref, booking) : null,
        onInvoice: booking.isCancelled ? null : () => _downloadInvoice(context, ref, booking),
      );
    }
    final first = booking.items.isNotEmpty ? booking.items.first.service : null;
    final extra = booking.items.length - 1;
    final title = first == null
        ? 'Service Booking'
        : (extra > 0 ? '${first.title} +$extra more' : first.title);
    final itemCount = booking.items.fold<int>(0, (s, i) => s + i.quantity);
    final created = booking.createdAt;
    final note = (booking.specialInstructions ?? '').trim();
    final cancelReason = (booking.cancellationReason ?? '').trim();
    final addressType = _bookingAddressType(ref, booking.address);

    return RefreshIndicator(
      onRefresh: () => RefreshRunner.run(context, [() => ref.refresh(bookingDetailProvider(booking.id).future)]),
      child: SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 1. Summary card (template layout) ───────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _bdCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 84,
                        height: 84,
                        child: first == null
                            ? Container(
                                color: AppColors.surfaceVariant,
                                child: const Icon(Icons.home_repair_service_outlined,
                                    color: AppColors.textHint),
                              )
                            : _BookingItemThumb(service: first),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            booking.address?.formattedAddress ?? booking.requestId,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.swatch6B7788,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          BounceOnChange(
                            value: booking.status,
                            child: BookingStatusChip(
                              status: booking.status,
                              grocery: booking.isGroceryBooking,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const _BdDivider(),
                FadeSlideIn(
                  index: 1,
                  child: Wrap(
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      _BdMeta(Icons.schedule_rounded, booking.scheduledTimeSlot),
                      _BdMeta(Icons.calendar_today_outlined, formatDateString(booking.scheduledDate)),
                      _BdMeta(Icons.shopping_bag_outlined,
                          '$itemCount item${itemCount == 1 ? '' : 's'}'),
                    ],
                  ),
                ),
                const _BdDivider(),
                const Text(
                  'SUMMARY OF CHARGES',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                    color: AppColors.swatch6B7788,
                  ),
                ),
                const SizedBox(height: 10),
                _BillRow(label: 'Service Request', amount: booking.requestId),
                if (created != null)
                  _BillRow(
                    label: 'Booking Date',
                    amount: DateFormat('dd-MM-yyyy, h:mm a').format(created.toLocal()),
                  ),
                _BillRow(label: 'Scheduled Date', amount: formatDateString(booking.scheduledDate)),
                _BillRow(label: 'Time Slot', amount: booking.scheduledTimeSlot),
                if (booking.address != null) ...[
                  if (addressType != null)
                    _BillRow(
                      label: 'Address Type',
                      amount: '${addressType[0].toUpperCase()}${addressType.substring(1)}',
                    ),
                  _BillRow(
                    label: _isLogisticsBooking(booking) ? 'Pickup Address' : 'Service Address',
                    amount: booking.address!.formattedAddress,
                    multiline: true,
                  ),
                ],
                // GT / P&M (web 2026-10-27): show where the goods go and how
                // far, not just the pickup.
                if (_isLogisticsBooking(booking) && booking.vehicleLabel != null)
                  _BillRow(
                    label: 'Vehicle',
                    amount: [
                      booking.vehicleLabel!,
                      if (booking.logisticsLaneName != null) booking.logisticsLaneName!,
                    ].join(' · '),
                    multiline: true,
                  ),
                if (_isLogisticsBooking(booking) && (booking.dropAddress ?? '').isNotEmpty) ...[
                  _BillRow(
                    label: 'Drop Address',
                    amount: booking.dropAddress!,
                    multiline: true,
                  ),
                  if (booking.tripDistanceKm > 0 || booking.tripExtraStops > 0)
                    _BillRow(
                      label: 'Trip',
                      amount: [
                        if (booking.tripDistanceKm > 0)
                          '${booking.tripDistanceKm.toStringAsFixed(1)} km',
                        if (booking.tripExtraStops > 0)
                          '${booking.tripExtraStops} stop${booking.tripExtraStops > 1 ? 's' : ''} on the way',
                      ].join(' · '),
                      multiline: true,
                    ),
                ],
                // Grocery orders carry an internal "Quick Commerce ..." tag in the note; that is not something the
                // customer wrote, so it is not shown back to them.
                if (note.isNotEmpty && !(booking.isGroceryBooking && note.toLowerCase().contains('quick commerce')))
                  _BillRow(label: 'Special Instructions', amount: note, multiline: true),
                if (booking.isCancelled && booking.cancelledByLabel != null)
                  _BillRow(
                    label: booking.status == 'rejected' ? 'Declined' : 'Cancelled',
                    amount: booking.cancelledByLabel!,
                    multiline: true,
                  ),
                if (cancelReason.isNotEmpty)
                  _BillRow(
                      label: 'Cancellation Reason', amount: cancelReason, multiline: true)
                else if (booking.cancelledByOthers)
                  const _BillRow(
                    label: 'Cancellation Reason',
                    amount: 'No reason was given. Please contact support if you need help.',
                    multiline: true,
                  ),
                const _BdDivider(),
                Text(
                  booking.isGroceryBooking ? 'ITEMS' : 'SERVICES',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                    color: AppColors.swatch6B7788,
                  ),
                ),
                const SizedBox(height: 10),
                ...booking.items.map(
                  (item) => _BillRow(
                    label: '${item.service.title} x ${item.quantity}',
                    amount: '₹${item.totalPrice}',
                    multiline: true,
                    leftFlex: true,
                  ),
                ),
                // Fixed 2026-09-17 per explicit report: the payment rows
                // reflect the booking's real `payment_status` only — a
                // 'paid' booking claims an amount paid, everything else is
                // shown as owed / refunded, never an invented advance.
                // Truck / two-wheeler fares are GST-inclusive with no
                // platform fee: show how the fare was built and the GST
                // already inside it — never add anything on top.
                // Itemised for every goods booking now — P&M / PTL quotes
                // carry their lines in `fare_breakdown.pricing` (web
                // gtFareLineRows, 2026-10-28).
                if (_isLogisticsBooking(booking) && booking.gtFareLines.isNotEmpty)
                  _GtFareLines(booking: booking),
                if (booking.isGtFareInclusive && booking.gstIncluded > 0)
                  _BillRow(
                    label: 'GST (included in fare)',
                    amount: '₹${booking.gstIncluded.toStringAsFixed(2)}',
                  ),
                ..._paymentSummaryRows(booking),
                const _BdDivider(),
                _BillRow(
                  label: 'Total',
                  amount: bookingAmountLabel(booking),
                  isBold: true,
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

                // ── 1b. Active Quotation (Painting/Masonry/AC-Inspection) ───
                // Added 2026-09-26: this ESTIMATION-kind booking may have a
                // live quotation attached (see ActiveQuoteCard's doc
                // comment) — shows nothing when booking.quote is null, so
                // this is a no-op for every ordinary fixed-price booking.
          // The technician asked for additional work / replacement parts during the visit.
          if (booking.activeExtension case final ext?
              when !booking.isCancelled && ext.token.isNotEmpty && (ext.awaitingCustomer || ext.underReview)) ...[
            _ExtraWorkBanner(extension: ext),
            const SizedBox(height: 14),
          ],
          if (booking.hasActiveQuote) ...[
                  ActiveQuoteCard(booking: booking),
                  const SizedBox(height: 16),
                  // Mason / waterproofing: accepted quote -> Quote Total / Advance / Remaining (web parity).
                  if (isMasonQuoteBooking(booking) && (booking.quote?.isAccepted ?? false)) ...[
                    MasonQuotePaymentCard(booking: booking),
                    const SizedBox(height: 16),
                  ],
                ],

          // Logistics bookings: add / edit stops (a paid booking whose fare
          // would change goes through the fare-amendment approval).
          if (_isLogisticsBooking(booking) &&
              !const {
                'cancelled',
                'rejected',
                'completed',
                'closed',
                'feedback_pending',
                'feedback_received',
                // Goods already delivered: stops can no longer change.
                'proof_submitted',
                'cash_pending',
                'waiting_for_payment',
                'payment_pending',
              }.contains(booking.status.toLowerCase())) ...[
            GtStopsEditorCard(bookingId: booking.id),
          ],

          // ── 2. Booking Timeline Tracker ─────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _bdCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isLogisticsBooking(booking)
                      ? 'Trip Status Tracker'
                      : (booking.isGroceryBooking ? 'Order Status' : 'Service Status Tracker'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                FadeSlideIn(
                  index: 2,
                  child: _LiveTimelineTracker(booking: booking),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

                // ── 3. Assigned Technician Card (if assigned) ───────────────
                if (booking.technician != null) ...[
                  Container(
                    decoration: _bdCardDecoration(),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ClipOval(
                                child: (booking.technician!.profilePictureUrl != null &&
                                        booking.technician!.profilePictureUrl!.isNotEmpty)
                                    ? CachedNetworkImage(
                                        imageUrl: booking.technician!.profilePictureUrl!,
                                        cacheManager: AppCache.personalPictures,
                                        memCacheWidth: 200,
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.cover,
                                        placeholder: (context, url) => Container(
                                          width: 48,
                                          height: 48,
                                          color: AppColors.primary,
                                        ),
                                        errorWidget: (context, url, error) =>
                                            _buildTechAvatarFallback(booking.technician!.name),
                                      )
                                    : _buildTechAvatarFallback(booking.technician!.name),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _isLogisticsBooking(booking)
                                          ? 'ASSIGNED DRIVER'
                                          : 'ASSIGNED TECHNICIAN',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primaryDark,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    Text(
                                      booking.technician!.name,
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    // Only shown when the backend actually sent a
                                    // rating/job count — never a made-up 4.9 (fixed
                                    // 2026-08-27, see TechnicianInfo.rating).
                                    if (booking.technician!.rating != null)
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.star_rounded,
                                            size: 16,
                                            color: AppColors.warning,
                                          ),
                                          const SizedBox(width: 2),
                                          Text(
                                            booking.technician!.rating!.toStringAsFixed(1),
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          if (booking.technician!.completedJobsCount != null)
                                            Text(
                                              ' (${booking.technician!.completedJobsCount} jobs completed)',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    if (booking.technician!.vehicleNumber != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(
                                          [
                                            if (booking.technician!.vehicleType != null)
                                              booking.technician!.vehicleType!,
                                            booking.technician!.vehicleNumber!,
                                          ].join(' · '),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          Row(
                            children: [
                              if (booking.technician!.phone != null) ...[
                                Expanded(
                                  child: OutlinedButton.icon(
                                    // The server decides: a masked bridge call, or a direct dial when masking is off.
                                    // Disabled once the job is completed / cancelled: nobody should be ringing the pro afterwards.
                                    onPressed: isBookingFinished(booking.status)
                                        ? null
                                        : () => callProfessional(
                                              context,
                                              ref,
                                              bookingId: booking.id,
                                              directNumber: booking.technician!.phone,
                                            ),
                                    icon: const Icon(Icons.call, size: 16),
                                    label: Text(_isLogisticsBooking(booking)
                                        ? 'Call Driver'
                                        : 'Call Pro'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: isBookingFinished(booking.status)
                                      ? null
                                      : () {
                                    final identifier =
                                        booking.trackingIdentifier ?? '${booking.id}';
                                    // Pass the full booking so the tracking
                                    // screen can show the real assigned
                                    // technician (name/phone/rating/photo)
                                    // and real service address instead of
                                    // depending solely on the live-location
                                    // feed for that data.
                                    context.push('/track/$identifier', extra: booking);
                                  },
                                  icon: const Icon(Icons.location_on, size: 16),
                                  label: const Text('Live Track'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Owner-only codes from the booking detail (web My Bookings):
                // pickup / service start OTP, the goods Delivery OTP while the
                // trip is at the drop, and the cash confirmation code.
                ..._otpCards(booking),

                // Track Service — shown even before a technician is assigned
                // (the technician card above carries its own Live Track).
                if (booking.technician == null &&
                    !isBookingFinished(booking.status) &&
                    !const {'draft', 'waiting_for_payment', 'pending_payment'}
                        .contains(booking.status)) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        final identifier =
                            booking.trackingIdentifier ?? '${booking.id}';
                        context.push('/track/$identifier', extra: booking);
                      },
                      icon: const Icon(Icons.location_on, size: 18),
                      label: Text(_isLogisticsBooking(booking)
                          ? 'Finding Driver - Track'
                          : (booking.isGroceryBooking ? 'Track Order' : 'Track Service')),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // ── 6. Action Buttons driven strictly by available_actions ──
                if ((booking.canReschedule && !booking.isGroceryBooking) || booking.canCancel) ...[
                  Row(
                    children: [
                      if (booking.canReschedule && !booking.isGroceryBooking) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _showRescheduleModal(context, ref, booking),
                            icon: const Icon(Icons.event_repeat),
                            label: const Text('Reschedule'),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      if (booking.canCancel) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.error,
                              side: const BorderSide(color: AppColors.errorLight),
                            ),
                            onPressed: () => _showCancelDialog(context, ref, booking),
                            icon: const Icon(Icons.cancel_outlined),
                            label: const Text('Cancel'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                ],

                // Online booking created but not paid yet (advance / full
                // payment). Unpaid online Goods & Transport bookings are
                // cancelled by the server after a short window, so offer the
                // payment here instead of leaving the customer to find it.
                if (!booking.canPayBalance &&
                    (booking.canPayAdvance ||
                        (booking.status == 'waiting_for_payment' &&
                            booking.paymentStatus != 'paid'))) ...[
                  FilledButton.icon(
                    onPressed: () {
                      context.push('/checkout/payment?booking=${booking.id}&type=advance');
                    },
                    icon: const Icon(Icons.payment),
                    label: const Text('Pay now'),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Unpaid online bookings are cancelled automatically after a short time.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 16),
                ],

                // Pay after service: once the job is done, a cash-on-service
                // booking can be settled online or in cash.
                if (_awaitingServicePayment(booking)) ...[
                  _PayAfterServiceCard(booking: booking),
                  const SizedBox(height: 16),
                ],

                if (booking.canPayBalance) ...[
                  FilledButton.icon(
                    onPressed: () {
                      context.push('/checkout/payment?booking=${booking.id}&type=balance');
                    },
                    icon: const Icon(Icons.payment),
                    label: Text('Pay Balance (₹${booking.balanceAmount})'),
                  ),
                  const SizedBox(height: 16),
                ],

                OutlinedButton.icon(
                  onPressed: () => context.push('/support/new?topic=booking&booking=${booking.id}&ref=${Uri.encodeQueryComponent(booking.requestId)}'),
                  icon: const Icon(Icons.support_agent_rounded),
                  label: Text(booking.isGroceryBooking ? 'Get help with this order' : 'Get help with this booking'),
                ),
                const SizedBox(height: 12),

                if (booking.canRate) ...[
                  FilledButton.tonalIcon(
                    onPressed: () {
                      context.push('/feedback/${booking.requestId}');
                    },
                    icon: const Icon(Icons.star_outline),
                    label: const Text('Rate Service Experience'),
                  ),
                  const SizedBox(height: 16),
                ],

                // Fixed per explicit report ("after the payment there user
                // should get the invoice that also not places in Booking to
                // seen by user"): the backend already generates a real,
                // ownership-verified invoice PDF
                // (GET /api/booking/<id>/invoice/) — this app just never
                // called it. Mirrors the backend's own restriction
                // (service_requests/payment_views.py InvoiceDownloadView):
                // not available for a cancelled or rejected booking.
                if (!booking.isCancelled) ...[
                  OutlinedButton.icon(
                    onPressed: () => _downloadInvoice(context, ref, booking),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Download Invoice'),
                  ),
                  const SizedBox(height: 16),
                  // Advance-payment receipt (web parity): only for bookings that
                  // carry an advance (quoted work / inspections).
                  if (booking.advanceAmount > Decimal.zero) ...[
                    OutlinedButton.icon(
                      onPressed: () => _downloadReceipt(context, ref, booking),
                      icon: const Icon(Icons.receipt_outlined),
                      label: const Text('Download Advance Receipt'),
                    ),
                    const SizedBox(height: 16),
                  ],
                ],

          const SizedBox(height: 40),
        ],
      ),
    ));
  }

  // Fetches the real backend-generated invoice PDF and hands it to the
  // system share sheet so the customer can view, save, or send it on --
  // avoids building a dedicated in-app PDF viewer just for this.
  Future<void> _downloadInvoice(
      BuildContext context, WidgetRef ref, Booking booking) async {
    final messenger = ScaffoldMessenger.of(context);
    AppToast.show(messenger.context, 'Preparing invoice…', type: AppToastType.info);

    final result =
        await ref.read(bookingRepositoryProvider).downloadInvoice(booking.id);

    if (!context.mounted) return;

    switch (result) {
      case Success(:final data):
        try {
          final dir = await getTemporaryDirectory();
          final file = File('${dir.path}/Invoice-${booking.requestId}.pdf');
          await file.writeAsBytes(data, flush: true);
          if (!context.mounted) return;
          messenger.hideCurrentSnackBar();
          // Open it on screen (Share / save stays in the viewer's app bar) rather than only the Android share sheet.
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => PdfViewerScreen(
              filePath: file.path,
              title: 'Invoice ${booking.requestId}',
              shareSubject: 'Invoice ${booking.requestId}',
            ),
          ));
        } catch (_) {
          if (context.mounted) {
            AppToast.show(messenger.context, 'Could not open the invoice. Please try again.', type: AppToastType.error);
          }
        }
      case Failure(:final error):
        AppToast.show(messenger.context, error.message, type: AppToastType.error);
    }
  }

  Future<void> _downloadReceipt(
      BuildContext context, WidgetRef ref, Booking booking) async {
    final messenger = ScaffoldMessenger.of(context);
    AppToast.show(messenger.context, 'Preparing receipt…', type: AppToastType.info);
    final result = await ref.read(bookingRepositoryProvider).downloadAdvanceReceipt(booking.id);
    if (!context.mounted) return;
    switch (result) {
      case Success(:final data):
        try {
          final dir = await getTemporaryDirectory();
          final file = File('${dir.path}/Receipt-${booking.requestId}.pdf');
          await file.writeAsBytes(data, flush: true);
          if (!context.mounted) return;
          messenger.hideCurrentSnackBar();
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => PdfViewerScreen(
              filePath: file.path,
              title: 'Receipt ${booking.requestId}',
              shareSubject: 'Advance receipt ${booking.requestId}',
            ),
          ));
        } catch (_) {
          if (context.mounted) {
            AppToast.show(messenger.context, 'Could not open the receipt. Please try again.', type: AppToastType.error);
          }
        }
      case Failure(:final error):
        AppToast.show(messenger.context, error.message, type: AppToastType.error);
    }
  }

  // Preset cancellation reasons shown as selectable options, with a final
  // "Other" option that reveals a free-text field -- replaces the old
  // single open TextField per the user's request for a pick-list.
  //
  // Worded so the server's keyword mapping (CustomerBookingCancelView, Cus
  // 2026-10-28: plan / mistake / faster / wrong / alternative / price) files
  // each under its real cancellation category instead of "Other".
  static const _cancelReasonOptions = <String>[
    'Plans changed',
    'Booked by mistake',
    'Selected wrong service, date or address',
    'Found a better price elsewhere',
    'Expected faster service — taking too long to get assigned',
    'Found an alternative / solved it myself',
    'Need to reschedule instead',
  ];

  static const _groceryCancelReasonOptions = <String>[
    'Plans changed',
    'Ordered by mistake',
    'Added wrong items or quantity',
    'Delivery address or slot is wrong',
    'Found a better price elsewhere',
    'Expected faster delivery — taking too long',
    'Want to place a new order instead',
  ];

  void _showCancelDialog(BuildContext context, WidgetRef ref, Booking booking) {
    final grocery = booking.isGroceryBooking;
    final otherController = TextEditingController();
    String? selectedReason;
    // Real fee / refund for cancelling right now (null = couldn't load; the
    // dialog then keeps its generic wording).
    final previewFuture =
        ref.read(bookingRepositoryProvider).getCancellationPreview(booking.id);

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final isOther = selectedReason == 'Other';
          return AlertDialog(
            title: Text(grocery ? 'Cancel Order' : 'Cancel Booking'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    grocery
                        ? 'Are you sure you want to cancel this order? If you already paid, the amount will be refunded.'
                        : 'Are you sure you want to cancel this booking? If advance was paid, refund will be initiated.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  FutureBuilder<CancellationPreview?>(
                    future: previewFuture,
                    builder: (context, snap) {
                      final p = snap.data;
                      if (p == null) return const SizedBox.shrink();
                      String money(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
                      final locked = p.locked;
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: locked ? AppColors.errorLight : AppColors.primaryTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (locked)
                              Text(
                                p.message ?? 'Cancellation is locked for this booking.',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              )
                            else ...[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Cancellation fee', style: TextStyle(fontSize: 12)),
                                  Text(p.fee > 0 ? money(p.fee) : 'Free',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                ],
                              ),
                              if (p.confirmationRetained > 0) ...[
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Confirmation charge kept', style: TextStyle(fontSize: 12)),
                                    Text(money(p.confirmationRetained),
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                  ],
                                ),
                              ],
                              if (p.isPaid) ...[
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Refund to you', style: TextStyle(fontSize: 12)),
                                    Text(money(p.refund),
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w900,
                                            color: AppColors.primary)),
                                  ],
                                ),
                              ],
                              if (p.message != null) ...[
                                const SizedBox(height: 6),
                                Text(p.message!,
                                    style: const TextStyle(
                                        fontSize: 11, color: AppColors.textSecondary)),
                              ],
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const Text(
                    'Reason for cancellation',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                  ...(grocery ? _groceryCancelReasonOptions : _cancelReasonOptions).map(
                    (reason) => RadioListTile<String>(
                      value: reason,
                      groupValue: selectedReason,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      title: Text(reason, style: const TextStyle(fontSize: 12)),
                      onChanged: (value) => setState(() => selectedReason = value),
                    ),
                  ),
                  RadioListTile<String>(
                    value: 'Other',
                    groupValue: selectedReason,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    title: const Text('Other', style: TextStyle(fontSize: 12)),
                    onChanged: (value) => setState(() => selectedReason = value),
                  ),
                  if (isOther) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: otherController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Please specify',
                        hintText: 'Type your reason',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(grocery ? 'Keep Order' : 'Keep Booking'),
              ),
              FutureBuilder<CancellationPreview?>(
                future: previewFuture,
                builder: (_, cancelSnap) => FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.error),
                onPressed: (cancelSnap.data?.locked ?? false) || selectedReason == null || (isOther && otherController.text.trim().isEmpty)
                    ? null
                    : () async {
                        final finalReason = isOther
                            ? otherController.text.trim()
                            : selectedReason!;
                        Navigator.pop(ctx);
                        AnalyticsManager.instance.track(AnalyticsEvents.cancelTapped);
                        final error = await ref
                            .read(bookingActionControllerProvider.notifier)
                            .cancelBooking(booking.id, finalReason);
                        if (error != null && context.mounted) {
                          AppToast.show(context, error, type: AppToastType.error);
                        }
                      },
                child: const Text('Confirm Cancel'),
              ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showRescheduleModal(BuildContext context, WidgetRef ref, Booking booking) {
    // Fixed 2026-10-15: the sheet used a hard-coded slot list that didn't match
    // the real slots, and sent the wrong request fields (see
    // BookingRepository.rescheduleBooking). It now uses the same server-driven
    // calendar + slot picker as checkout, starting from today with nothing
    // selected.
    // Start on today: customers can pick today's remaining slots as well as
    // any upcoming day (the calendar greys out days the server won't book).
    ref.read(selectedBookingDateProvider.notifier).state = DateTime.now();
    ref.read(selectedTimeSlotProvider.notifier).state = null;
    // Use the booked service's own slot rules (hours, closed days, notice),
    // like the web reschedule modal; goods & transport uses its own endpoint.
    final firstSvc = booking.items.isNotEmpty ? booking.items.first.service : null;
    final svcSlug = (firstSvc?.slug ?? '').trim();
    // The server's slot endpoint 404s when it isn't told which service, so
    // fall back from the slug to the numeric service id the booking carries.
    final svcId = (firstSvc?.id ?? 0) > 0 ? '${firstSvc!.id}' : null;
    ref.read(selectedBookingServiceIdProvider.notifier).state =
        (svcSlug.isEmpty || svcSlug == 'service') ? svcId : svcSlug;
    final catHint = '${firstSvc?.categorySlug ?? ''} $svcSlug'.toLowerCase();
    String? gtCategory;
    if (catHint.contains('packers')) {
      gtCategory = 'packers_movers';
    } else if (catHint.contains('ptl')) {
      gtCategory = 'ptl';
    } else if (catHint.contains('two') && catHint.contains('wheel')) {
      gtCategory = 'goods_transport_two_wheeler';
    } else if (catHint.contains('goods') || catHint.contains('transport') || catHint.contains('truck')) {
      gtCategory = 'goods_transport_truck';
    }

    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final slot = sheetRef.watch(selectedTimeSlotProvider);
          final date = sheetRef.watch(selectedBookingDateProvider);
          // Goods & Transport is booked by DATE only (the server ignores any
          // slot), so no slot is asked for and none is needed to confirm.
          final isGt = gtCategory != null;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Reschedule Booking',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.navy),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isGt
                        ? 'Pick a new date. Our team will confirm the change.'
                        : 'Pick a new date and time. Our team will confirm the change.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: SingleChildScrollView(
                      child: gtCategory != null
                          ? GtSlotPicker(category: gtCategory, showSlots: false)
                          : const SlotPickerWidget(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: (!isGt && slot == null)
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              final formattedDate = DateFormat('yyyy-MM-dd').format(date);
                              final error = await ref
                                  .read(bookingActionControllerProvider.notifier)
                                  .rescheduleBooking(
                                    id: booking.id,
                                    date: formattedDate,
                                    slot: isGt ? 'Flexible (Anytime)' : slot!.label,
                                  );
                              if (!context.mounted) return;
                              AppToast.show(context, error ??
                                        'Reschedule request submitted. We will confirm your new time shortly.', type: error != null ? AppToastType.error : AppToastType.success);
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.navy,
                        minimumSize: const Size(0, 50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
                      ),
                      child: Text(
                        (!isGt && slot == null) ? 'Select a time slot' : 'Confirm Reschedule',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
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
}

/// The type (Home / Work / ...) of the address a booking was made for. The server keeps a service booking's address
/// as plain text, so the type is found by matching it with the customer's saved addresses. Null when it is not one
/// of them - then no type is shown rather than a guessed one.
String? _bookingAddressType(WidgetRef ref, Address? address) {
  if (address == null) return null;
  if (address.addressType.trim().isNotEmpty) return address.addressType.trim();
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final target = norm(address.addressLine1);
  if (target.isEmpty) return null;
  final saved = ref.watch(addressListProvider).valueOrNull ?? const <Address>[];
  for (final a in saved) {
    final full = norm(a.formattedAddress);
    if (full.isNotEmpty && (full == target || target.startsWith(full))) {
      final t = a.addressType.trim();
      return t.isEmpty ? null : t;
    }
  }
  return null;
}

/// "Your technician asked for additional work" - opens the approve / decline page once our team has reviewed it.
class _ExtraWorkBanner extends StatelessWidget {
  const _ExtraWorkBanner({required this.extension});

  final WorkExtensionSummary extension;

  @override
  Widget build(BuildContext context) {
    final ext = extension;
    final amount = ext.amount != null && ext.amount! > Decimal.zero ? ' (₹${ext.amount})' : '';
    final actionable = ext.awaitingCustomer;
    return Material(
      color: const Color(0xFFFFF7E6),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: actionable ? () => context.push('/work-extension/${ext.token}') : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.build_circle_outlined, color: Color(0xFF9A6700)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      actionable ? 'Additional work needs your approval$amount' : 'Additional work requested$amount',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF7A5200)),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (ext.reason.isNotEmpty) ext.reason,
                        actionable
                            ? 'If you approve, it is added to your final bill.'
                            : 'Our team is reviewing your technician\'s request. We\'ll ask you to approve it shortly.',
                      ].join(' '),
                      style: const TextStyle(fontSize: 12, height: 1.35, color: Color(0xFF7A5200)),
                    ),
                  ],
                ),
              ),
              if (actionable) const Icon(Icons.chevron_right_rounded, color: Color(0xFF9A6700)),
            ],
          ),
        ),
      ),
    );
  }
}
