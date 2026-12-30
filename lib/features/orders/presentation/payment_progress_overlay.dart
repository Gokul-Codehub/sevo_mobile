import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';
import '../data/grocery_orders_repository.dart' show PaymentPhase;

/// Full-screen "your payment is being confirmed" card shown over the checkout while an online payment is pending.
///
/// UPI payments often come back as "pending" for a few minutes before the bank confirms them. Without this the
/// customer sees nothing and may pay a second time. It shows a spinner while we wait, flips to an "Order placed"
/// check once the order exists, and - if confirmation takes unusually long - tells them their money is safe.
///
/// Drive it with a [ValueNotifier] of [PaymentPhase]; [idle] shows nothing (the caller closes the dialog).
Future<void> showPaymentProgressDialog(
  BuildContext context,
  ValueListenable<PaymentPhase> phase, {
  required VoidCallback onViewBookings,
  bool forExistingOrder = false, // paying an order that is already placed: the words differ
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Payment status',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 220),
    useRootNavigator: true,
    pageBuilder: (ctx, _, __) => PopScope(
      canPop: false,
      child: Center(child: PaymentProgressCard(phase: phase, onViewBookings: onViewBookings, forExistingOrder: forExistingOrder)),
    ),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(opacity: anim, child: child),
  );
}

class PaymentProgressCard extends StatelessWidget {
  const PaymentProgressCard({super.key, required this.phase, required this.onViewBookings, this.forExistingOrder = false});

  final ValueListenable<PaymentPhase> phase;
  final VoidCallback onViewBookings;
  final bool forExistingOrder;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: MediaQuery.sizeOf(context).width * 0.84,
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 30, offset: const Offset(0, 12))],
        ),
        child: ValueListenableBuilder<PaymentPhase>(
          valueListenable: phase,
          builder: (context, value, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: switch (value) {
              PaymentPhase.success => _SuccessView(key: const ValueKey('success'), existing: forExistingOrder),
              PaymentPhase.unconfirmed => _UnconfirmedView(key: const ValueKey('unconfirmed'), onViewBookings: onViewBookings, existing: forExistingOrder),
              _ => _ConfirmingView(key: const ValueKey('confirming'), existing: forExistingOrder),
            },
          ),
        ),
      ),
    );
  }
}

class _ConfirmingView extends StatelessWidget {
  const _ConfirmingView({super.key, required this.existing});
  final bool existing;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 56,
          height: 56,
          child: CircularProgressIndicator(strokeWidth: 5, color: AppColors.groceryGreen),
        ),
        const SizedBox(height: 22),
        const Text(
          'Payment pending',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 10),
        Text(
          existing
              ? "We're waiting for your bank to confirm the payment. Your order will show as paid as soon as it does."
              : "We're waiting for your bank to confirm the payment. Your order will be placed automatically as soon as it does - this can take a few minutes.",
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFF475569)),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12)),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFFC2410C)),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  "Please don't close the app or pay again.",
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF9A3412)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({super.key, required this.existing});
  final bool existing;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.4, end: 1),
          duration: const Duration(milliseconds: 520),
          curve: Curves.elasticOut,
          builder: (context, t, child) => Transform.scale(scale: t, child: child),
          child: Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(color: AppColors.groceryGreen, shape: BoxShape.circle),
            child: const Icon(Icons.check_rounded, size: 44, color: Colors.white),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          existing ? 'Payment received' : 'Order placed!',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 8),
        Text(
          existing ? 'Your order is paid. No cash needed.' : 'Payment received. We are getting your order ready.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFF475569)),
        ),
      ],
    );
  }
}

class _UnconfirmedView extends StatelessWidget {
  const _UnconfirmedView({super.key, required this.onViewBookings, required this.existing});
  final bool existing;

  final VoidCallback onViewBookings;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: Color(0xFFFFF7ED), shape: BoxShape.circle),
          child: const Icon(Icons.hourglass_top_rounded, size: 34, color: Color(0xFFEA580C)),
        ),
        const SizedBox(height: 18),
        const Text(
          'Still confirming your payment',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 10),
        Text(
          existing
              ? "Your bank hasn't confirmed it yet. If money was deducted, this order will show as paid shortly. Please check before paying again."
              : "Your bank hasn't confirmed it yet. If money was deducted, your order will appear in My Bookings shortly. If it can't be placed, the amount is refunded to you.",
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFF475569)),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.groceryGreen,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: onViewBookings,
            child: Text(existing ? 'OK' : 'View My Bookings', style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}
