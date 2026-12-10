import '../../domain/payment_failure.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../booking/domain/booking_providers.dart';
import '../../../booking/domain/cart_notifier.dart' show cartProvider;
import '../../../../core/services/notification_service.dart';
import '../../../notifications/domain/notification_providers.dart';
import '../../domain/payment_controller.dart';
import '../../domain/payment_models.dart';
import '../../data/payment_repository.dart';
import '../../../../core/navigation/safe_back.dart';
import '../../../../shared/utils/app_toast.dart';

/// Screen 16: Payment Options Screen
/// Matches reference screen 16 with amount payable banner, selectable payment methods,
/// Razorpay integration, 256-bit security seal, and sticky pay button.
/// The "test payment" notice is shown only when the server reports a TEST
/// gateway (sandbox / mock / Razorpay `rzp_test_` key) - see
/// [paymentTestModeProvider]. With the live Razorpay key it never shows.

class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({
    super.key,
    required this.bookingId,
    this.paymentType = 'advance',
    this.fromCheckout = false,
  });

  /// True when opened straight after "Confirm Booking" with Pay Online: a
  /// successful payment then continues to the booking-confirmed screen.
  final bool fromCheckout;

  final int bookingId;
  final String paymentType; // 'advance' | 'balance' | 'full'

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  int _selectedMethodIndex = 0;

  final List<_PaymentMethodOption> _paymentMethods = const [
    _PaymentMethodOption(
      title: 'UPI',
      subtitle: 'GPay, PhonePe, Paytm and more',
      icon: Icons.account_balance_wallet_rounded,
    ),
    _PaymentMethodOption(
      title: 'Credit / Debit Card',
      subtitle: 'Visa, Mastercard, RuPay, Maestro',
      icon: Icons.credit_card_rounded,
    ),
    _PaymentMethodOption(
      title: 'Net Banking',
      subtitle: 'All Indian banks supported',
      icon: Icons.account_balance_rounded,
    ),
  ];

  bool _leaving = false;

  /// Electrician / Plumbing: pay the whole booking now instead of only the confirmation charge.
  bool _payFull = false;

  /// Back / close from the payment page. Straight after checkout the booking
  /// only exists to take this payment, so leaving unpaid withdraws it: nothing
  /// is booked until the payment goes through.
  Future<void> _leave() async {
    if (_leaving) return;
    if (!widget.fromCheckout) {
      context.goBack();
      return;
    }
    final payState = ref.read(paymentControllerProvider);
    // The payment is being checked with the bank right now: leaving must not withdraw a booking that may be paid.
    if (payState is PaymentProcessing) {
      AppToast.show(context, 'Please wait - we are confirming your payment.', type: AppToastType.info);
      return;
    }
    // Paid, or the gateway took the money but the server has not confirmed it yet: keep the booking and show it.
    final status = ref.read(bookingDetailProvider(widget.bookingId)).valueOrNull?.status.toLowerCase() ?? '';
    final stillUnpaid = status.isEmpty || const {'draft', 'pending_payment', 'waiting_for_payment'}.contains(status);
    if (payState is PaymentSuccess || (payState is PaymentFailed && payState.moneyMayBeTaken) || !stillUnpaid) {
      context.go('/bookings/${widget.bookingId}');
      return;
    }
    final cancel = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel payment?'),
        content: const Text(
          'Your booking will not be placed until the payment is completed. '
          'If you leave now, it will be withdrawn.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Leave', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (cancel != true || !mounted) return;
    setState(() => _leaving = true);
    await ref
        .read(bookingActionControllerProvider.notifier)
        .cancelBooking(widget.bookingId, kOnlinePaymentWithdrawnReason);
    if (!mounted) return;
    AppToast.show(context, 'Payment cancelled. Your booking was not placed.', type: AppToastType.info);
    // Back to the booking summary the customer came from (their cart is still there); Home only when there is
    // no page to return to (e.g. opened from a link).
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Color _accent = AppColors.navy;
  Color _accentLight = AppColors.primaryLight;

  @override
  Widget build(BuildContext context) {
    final bookingAsync = ref.watch(bookingDetailProvider(widget.bookingId));
    final paymentState = ref.watch(paymentControllerProvider);

    // Listen for payment events
    ref.listen(paymentControllerProvider, (previous, next) {
      if (next is PaymentSuccess) {
        // The cart this booking was made from is emptied only now that it is paid.
        if (ref.read(cartClearOnPaymentProvider) == widget.bookingId) {
          ref.read(cartProvider.notifier).clearCart();
          ref.read(cartClearOnPaymentProvider.notifier).state = null;
        }
        // The booking is only announced once the payment has gone through.
        final svcTitle = bookingAsync.valueOrNull?.items.firstOrNull?.service.title;
        // Same title as the server inbox and BookingNotificationWatcher use,
        // so the customer gets one "confirmed" alert, not two or three.
        const confirmedTitle = 'Booking Confirmation';
        final confirmedBody = svcTitle != null
            ? '$svcTitle has been booked successfully.'
            : 'Your booking has been placed successfully.';
        final inbox = ref.read(notificationsControllerProvider.notifier);
        if (!inbox.hasRecent(confirmedTitle)) {
          inbox.addLocal(title: confirmedTitle, body: confirmedBody);
          NotificationService.instance.show(
            title: confirmedTitle,
            body: confirmedBody,
            routePayload: '/bookings/${widget.bookingId}',
          );
        }
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            title: const FadeSlideIn(
              child: Row(
                children: [
                  CelebrationBurst(
                    size: 44,
                    child: Icon(Icons.check_circle, color: AppColors.primary, size: 28),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Payment Successful',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            content: FadeSlideIn(
              index: 1,
              child: Text(
                'Your payment has been received successfully.\n\nTransaction ID: ${next.paymentId}',
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
            ),
            actions: [
              PressScale(
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.go(widget.fromCheckout
                          ? '/bookings/success/${widget.bookingId}'
                          : '/bookings/${widget.bookingId}');
                    },
                    child: Text(widget.fromCheckout ? 'Continue' : 'View Booking'),
                  ),
                ),
              ),
            ],
          ),
        );
      } else if (next is PaymentFailed) {
        AppToast.show(context, next.errorMessage, type: AppToastType.error);
      }
    });

    final booking = bookingAsync.valueOrNull;
    // Colour by order type (2026-10-28): grocery orders pay in green,
    // services (and goods transport) in navy.
    final isGrocery = booking?.isGroceryBooking ?? false;
    _accent = isGrocery ? AppColors.groceryGreen : AppColors.navy;
    _accentLight = isGrocery ? AppColors.groceryGreenLight : AppColors.primaryLight;
    // Electrician / Plumbing: only the confirmation charge is due now (the server's own figure); the balance is paid
    // after the service. Once it is paid, anything still due is the normal amount.
    final confirmationDue = booking != null &&
        booking.needsConfirmationPayment &&
        booking.confirmationCharge > 0 &&
        const {'waiting_for_payment', 'pending_payment', 'draft'}.contains(booking.status.toLowerCase());
    final amount = booking == null
        ? null
        : (confirmationDue
            ? (_payFull ? booking.totalAmount : Decimal.parse(booking.confirmationCharge.toStringAsFixed(2)))
            : widget.paymentType == 'advance'
            ? booking.advanceAmount
            : (widget.paymentType == 'balance'
                ? booking.balanceAmount
                : booking.totalAmount));
    final processing = paymentState is PaymentProcessing;
    final testMode = ref.watch(paymentTestModeProvider).valueOrNull ?? false;
    // Electrician / Plumbing after the confirmation is paid: the server works out what is still due (service charge
    // only - materials are paid on site - minus what was paid). The booking total would be the wrong figure, so no
    // number is promised here; the payment window shows the exact amount.
    final serverDecidesAmount = booking != null && booking.needsConfirmationPayment && !confirmationDue;
    final amountText = serverDecidesAmount ? 'Shown in payment window' : '₹${amount ?? ''}';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF6F7FA),
      appBar: AppBar(
        centerTitle: true,
        title: const Text(
          'Payment Method',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
        backgroundColor: const Color(0xFFF6F7FA),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
        tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: AppColors.navy, size: 20),
          onPressed: _leave,
        ),
      ),
      body: bookingAsync.when(
        // A live refresh keeps the screen as it is (no flash back to the skeleton).
        skipLoadingOnReload: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            children: [
              ShimmerCard(height: 72, borderRadius: 16),
              SizedBox(height: 12),
              ShimmerCard(height: 72, borderRadius: 16),
              SizedBox(height: 12),
              ShimmerCard(height: 72, borderRadius: 16),
            ],
          ),
        ),
        error: (err, stackTrace) => ErrorStateWidget(
          message: err.toString(),
          onRetry: () => ref.refresh(bookingDetailProvider(widget.bookingId)),
        ),
        data: (booking) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Recovery: why it failed + what to do next (retry / another method / support) ──
                if (paymentState is PaymentFailed)
                  _PaymentRecoveryCard(
                    failed: paymentState,
                    onTryAgain: () => ref.read(paymentControllerProvider.notifier).reset(),
                    onSupport: () => context.push('/support'),
                  ),
                // ── Method cards ──
                ...List.generate(_paymentMethods.length, (index) {
                  final method = _paymentMethods[index];
                  final isSelected = _selectedMethodIndex == index;
                  return FadeSlideIn(
                    index: index,
                    child: PressScale(
                      scale: 0.985,
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedMethodIndex = index),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isSelected
                                  ? _accent
                                  : Colors.transparent,
                              width: 1.4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isSelected
                                    ? _accent.withValues(alpha: 0.14)
                                    : AppColors.navy.withValues(alpha: 0.06),
                                blurRadius: isSelected ? 16 : 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: _accentLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(method.icon,
                                    color: _accent, size: 22),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      method.title,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      method.subtitle,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isSelected
                                        ? _accent
                                        : AppColors.border,
                                    width: 1.6,
                                  ),
                                ),
                                child: isSelected
                                    ? Center(
                                        child: Container(
                                          width: 11,
                                          height: 11,
                                          decoration: BoxDecoration(
                                            color: _accent,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),

                const SizedBox(height: 8),

                // ── Electrician / Plumbing: confirmation charge now, or the whole booking now ──
                if (confirmationDue) ...[
                  const SizedBox(height: 8),
                  _PayAmountChoice(
                    title: 'Pay ₹${booking.confirmationCharge.toStringAsFixed(booking.confirmationCharge % 1 == 0 ? 0 : 2)} now',
                    subtitle: 'Confirms the booking. Pay the rest (₹${booking.balanceAfterService.toStringAsFixed(2)}) after the service.',
                    selected: !_payFull,
                    accent: _accent,
                    onTap: processing ? null : () => setState(() => _payFull = false),
                  ),
                  const SizedBox(height: 10),
                  _PayAmountChoice(
                    title: 'Pay full ₹${booking.totalAmount} now',
                    subtitle: 'Nothing to pay after the service. Extra work you approve is paid later; '
                        'if the final bill is lower, the difference is refunded automatically.',
                    selected: _payFull,
                    accent: _accent,
                    onTap: processing ? null : () => setState(() => _payFull = true),
                  ),
                  const SizedBox(height: 8),
                ],

                // ── Highlight bar (test notice while the gateway is a mock) ──
                if (testMode)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: _accent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.science_outlined,
                            color: Colors.white, size: 20),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Test payment - no real money is charged.',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 24),

                // ── Summary ──
                _SummaryRow(
                    label: 'Booking ID', value: booking.requestId, muted: true),
                const SizedBox(height: 12),
                _SummaryRow(
                  label: confirmationDue
                      ? (_payFull ? 'Full booking amount' : 'Booking confirmation charge')
                      : widget.paymentType == 'advance'
                          ? 'Advance amount'
                          : 'Service amount',
                  value: amountText,
                  muted: true,
                ),
                if (confirmationDue && !_payFull) ...[
                  const SizedBox(height: 12),
                  _SummaryRow(
                    label: 'Balance to pay after service',
                    value: '₹${booking.balanceAfterService.toStringAsFixed(2)}',
                    muted: true,
                  ),
                ],
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: AppColors.border),
                ),
                BounceOnChange(
                  value: amount?.toString() ?? '0',
                  child: _SummaryRow(
                    label: 'Total',
                    value: amountText,
                    bold: true,
                  ),
                ),
                const SizedBox(height: 18),
                const FadeSlideIn(
                  index: 4,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.lock_outline_rounded,
                          color: AppColors.textSecondary, size: 14),
                      SizedBox(width: 6),
                      Text(
                        'Safe & secure, 256-bit encrypted payment',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),

      // ── Pay button ──
      bottomNavigationBar: Container(
        color: const Color(0xFFF6F7FA),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: SafeArea(
          top: false,
          child: AttentionPulse(
            enabled: !processing && booking != null && amount != null,
            child: PressScale(
              child: SizedBox(
              height: 56,
              child: ElevatedButton(
                onPressed: (processing || booking == null || amount == null)
                    ? null
                    : () {
                        AppHaptics.success();
                        ref.read(paymentControllerProvider.notifier).startPayment(
                              booking: booking,
                              amount: amount,
                              paymentType: widget.paymentType,
                              payFull: confirmationDue && _payFull,
                            );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _accent.withValues(alpha: 0.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  elevation: 0,
                ),
                child: processing
                    ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : BounceOnChange(
                        value: amount?.toString() ?? 'pay',
                        child: Text(
                          amount == null || serverDecidesAmount ? 'Pay' : 'Pay ₹$amount',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
              ),
            ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.muted = false,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool muted;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: bold ? 15 : 13,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: muted ? AppColors.textSecondary : AppColors.navy,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 18 : 14,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
      ],
    );
  }
}

class _PaymentMethodOption {
  const _PaymentMethodOption({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}



/// Shown above the payment methods after a failed or interrupted payment. The booking is not lost:
/// the customer can retry, pick another method below, or contact support.
class _PaymentRecoveryCard extends StatelessWidget {
  const _PaymentRecoveryCard({required this.failed, required this.onTryAgain, required this.onSupport});
  final PaymentFailed failed;
  final VoidCallback onTryAgain;
  final VoidCallback onSupport;

  @override
  Widget build(BuildContext context) {
    final info = failed.info ?? classifyPaymentFailure(code: failed.code, message: failed.errorMessage);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF3C6C0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.error, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(info.title, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.error, fontSize: 15))),
          ]),
          const SizedBox(height: 6),
          Text('${info.message} ${info.nextStep}', style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.black87)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton(onPressed: onTryAgain, child: const Text('Try again')),
            OutlinedButton(onPressed: onTryAgain, child: const Text('Choose another method')),
            TextButton(onPressed: onSupport, child: const Text('Contact support')),
          ]),
        ],
      ),
    );
  }
}

/// One of the two "how much now" choices for an Electrician / Plumbing booking.
class _PayAmountChoice extends StatelessWidget {
  const _PayAmountChoice({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? accent : AppColors.border, width: selected ? 1.6 : 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: selected ? accent : AppColors.textSecondary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy)),
                      const SizedBox(height: 3),
                      Text(subtitle,
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.3)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
