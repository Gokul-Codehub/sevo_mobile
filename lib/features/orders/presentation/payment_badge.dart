import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';
import '../../booking/domain/booking_models.dart';
import '../../booking/domain/booking_status.dart';
import '../../booking/domain/mason_rules.dart' show bookingAmountLabel;
import '../../prebooking/data/prebooking_models.dart';
import '../data/grocery_orders_repository.dart';

/// Where the money of an order or booking stands. Same colours and icons as the My payments page.
enum PaymentState {
  paid('PAID', 'Paid', AppColors.swatch1B7F4B, Icons.check_circle_rounded),
  partPaid('PART PAID', 'Partly paid', AppColors.swatchB26A00, Icons.timelapse_rounded),
  pending('PENDING', 'Payment pending', AppColors.swatchB26A00, Icons.schedule_rounded),
  failed('FAILED', 'Payment failed', AppColors.error, Icons.cancel_rounded),
  refundPending('REFUND PENDING', 'Refund pending', Color(0xFF1E5AA8), Icons.undo_rounded),
  refunded('REFUNDED', 'Refunded', Color(0xFF1E5AA8), Icons.undo_rounded),
  free('FREE', 'Nothing to pay', AppColors.swatch1B7F4B, Icons.check_circle_rounded),

  /// Cancelled before anything was paid: not "pending", nothing is owed.
  notCharged('NOT CHARGED', 'No payment was taken', AppColors.textSecondary, Icons.remove_circle_outline_rounded);

  const PaymentState(this.label, this.spoken, this.color, this.icon);

  final String label;

  /// Read out by screen readers.
  final String spoken;
  final Color color;
  final IconData icon;
}

/// A grocery order. The server marks a cash order PAID when the rider hands over the cash.
PaymentState orderPaymentState(GroceryOrder o) {
  final cancelled = o.stage == OrderStage.cancelled;
  switch (o.paymentStatus.trim().toUpperCase()) {
    case 'REFUNDED':
      // The gateway accepted the refund; the bank confirms it later (same wording as the order page).
      return o.refundStatus == 'PROCESSED' ? PaymentState.refunded : PaymentState.refundPending;
    case 'REFUND_INITIATED' || 'REFUND_PROCESSING' || 'REFUND_FAILED' || 'PAYMENT_CAPTURED_NEEDS_REFUND':
      return PaymentState.refundPending;
    case 'PAID' || 'COLLECTED':
      return cancelled ? (o.isCod ? PaymentState.notCharged : PaymentState.refundPending) : PaymentState.paid;
    case 'FAILED':
      return cancelled ? PaymentState.notCharged : PaymentState.failed;
    default:
      if (cancelled) return PaymentState.notCharged;
      // A delivered cash order was paid at the door (older orders were not marked).
      if (o.isCod && o.stage == OrderStage.delivered) return PaymentState.paid;
      return PaymentState.pending;
  }
}

/// A pre-order. Once it became an [order], the order knows best.
PaymentState preBookingPaymentState(PreBooking b, GroceryOrder? order) {
  if (order != null) return orderPaymentState(order);
  final stopped = b.isRejected || b.isCancelled;
  return switch (b.paymentStatus.trim().toUpperCase()) {
    'REFUNDED' => PaymentState.refunded,
    'REFUND_INITIATED' || 'REFUND_PROCESSING' || 'REFUND_FAILED' => PaymentState.refundPending,
    'PAID' => stopped ? PaymentState.refundPending : PaymentState.paid,
    _ when stopped => PaymentState.notCharged,
    _ when b.isFulfilled => PaymentState.paid,
    _ => PaymentState.pending,
  };
}

/// A service booking (and the older grocery bookings).
PaymentState bookingPaymentState(Booking b) {
  final stage = bookingStageOf(b.status);
  final cancelled = stage == BookingStage.cancelled;
  return switch (b.paymentStatus.trim().toLowerCase()) {
    'paid' || 'collected' || 'cash_collected' => PaymentState.paid,
    'partially_paid' || 'advance_paid' => PaymentState.partPaid,
    'refunded' || 'partially_refunded' => PaymentState.refunded,
    _ when cancelled => PaymentState.notCharged,
    _ when bookingAmountLabel(b) == 'FREE' => PaymentState.free,
    'failed' => PaymentState.failed,
    _ => PaymentState.pending,
  };
}

/// The small payment tag at the top of every order card: "Payment: PAID", "Payment: PENDING" ...
class PaymentBadge extends StatelessWidget {
  const PaymentBadge(this.state, {super.key});
  final PaymentState state;

  @override
  Widget build(BuildContext context) => Semantics(
        label: state.spoken,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: state.color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
          // Shrinks instead of overflowing when the phone's text size is very large.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Payment: ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
              Icon(state.icon, size: 11, color: state.color),
              const SizedBox(width: 3),
              Text(state.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: state.color)),
            ]),
          ),
        ),
      );
}
