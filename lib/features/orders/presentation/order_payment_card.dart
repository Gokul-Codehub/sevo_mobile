import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/errors/error_manager.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/app_toast.dart';
import '../../auth/domain/auth_notifier.dart';
import '../data/grocery_orders_repository.dart';
import '../data/marketplace_online_payment.dart';
import 'payment_progress_overlay.dart';

const _green = AppColors.swatch1B7F4B;

/// How a Cash on Delivery order is paid: Cash (the default) or Online. Choosing Online and tapping Pay opens the same
/// payment screen as a normal online order. Until that payment is confirmed the order stays on cash, so a customer who
/// changes their mind has nothing to undo.
///
/// Shown only while the server says the order can still be paid online ([GroceryOrder.canPayOnline]).
class OrderPaymentChoiceCard extends ConsumerStatefulWidget {
  const OrderPaymentChoiceCard({super.key, required this.order});
  final GroceryOrder order;

  @override
  ConsumerState<OrderPaymentChoiceCard> createState() => _OrderPaymentChoiceCardState();
}

class _OrderPaymentChoiceCardState extends ConsumerState<OrderPaymentChoiceCard> {
  bool _online = false;
  bool _busy = false;

  String get _amount {
    final v = widget.order.onlineAmount ?? widget.order.total;
    return '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
  }

  Future<void> _pay() async {
    if (_busy) return;
    setState(() => _busy = true);
    final order = widget.order;
    // Held before the gateway opens: this card disappears by itself the moment the order is paid.
    final container = ProviderScope.containerOf(context, listen: false);
    final repo = container.read(groceryOrdersRepositoryProvider);
    final navigator = Navigator.of(context, rootNavigator: true);
    final user = ref.read(currentUserProvider);
    final phase = ValueNotifier<PaymentPhase>(PaymentPhase.idle);
    Future<void>? dialog;
    void close() {
      if (dialog == null) return;
      dialog = null;
      if (navigator.mounted) navigator.pop();
    }

    void onPhase(PaymentPhase p) {
      phase.value = p;
      if (p == PaymentPhase.idle) {
        close();
      } else if (dialog == null && navigator.mounted) {
        dialog = showPaymentProgressDialog(navigator.context, phase, onViewBookings: close, forExistingOrder: true);
      }
    }

    final result = await repo.payCashOrderOnline(
          order.orderNumber,
          launcher: container.read(paymentLauncherProvider),
          name: user?.name ?? '',
          email: user?.email ?? '',
          phone: user?.phone ?? '',
          onPhase: onPhase,
        );
    if (dialog != null) {
      if (result is Success) {
        phase.value = PaymentPhase.success; // let the tick be seen for a moment
        await Future<void>.delayed(const Duration(milliseconds: 1600));
        close();
      } else if (phase.value == PaymentPhase.unconfirmed) {
        await dialog;
      } else {
        close();
      }
    }
    container.invalidate(groceryOrderProvider(order.orderNumber));
    container.invalidate(groceryOrdersProvider);
    if (mounted) setState(() => _busy = false);
    if (!navigator.mounted) return;
    switch (result) {
      case Success():
        AppToast.show(navigator.context, 'Payment received. Nothing to pay on ${order.isTakeaway ? 'pickup' : 'delivery'}.', overlayOverride: navigator.overlay);
      case Failure(:final error):
        final cancelled = error is ValidationError && error.code == kPaymentCancelled;
        AppToast.show(
          navigator.context,
          cancelled ? error.message : ErrorManager.present(error).body,
          type: cancelled ? AppToastType.info : AppToastType.error,
          overlayOverride: navigator.overlay,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final takeaway = widget.order.isTakeaway;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(takeaway ? 'Cash on Pickup' : 'Cash on Delivery', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
        const SizedBox(height: 2),
        Text('$_amount to pay. Choose how you want to pay it.', style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _Choice(
              icon: Icons.payments_outlined,
              label: 'Cash',
              sub: takeaway ? 'At the counter' : 'To the rider',
              selected: !_online,
              onTap: _busy ? null : () => setState(() => _online = false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Choice(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Online',
              sub: 'UPI, card, wallet',
              selected: _online,
              onTap: _busy ? null : () => setState(() => _online = true),
            ),
          ),
        ]),
        if (_online) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _busy ? null : _pay,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text('Pay $_amount online'),
            ),
          ),
        ],
      ]),
    );
  }
}

/// The delivery partner opened a payment link for this cash order: pay with that one, or in cash. The order page checks
/// the payment again when the customer comes back to the app.
class RiderPaymentLinkCard extends StatelessWidget {
  const RiderPaymentLinkCard({super.key, required this.link, this.open});
  final RiderPaymentLink link;

  /// Test seam: replaces opening the browser.
  final Future<bool> Function(Uri url)? open;

  Future<void> _open(BuildContext context) async {
    var ok = false;
    try {
      ok = await (open ?? (u) => launchUrl(u, mode: LaunchMode.externalApplication))(link.url!);
    } catch (_) {}
    if (!ok && context.mounted) {
      AppToast.show(context, 'Could not open the payment page. Please ask your delivery partner to show it, or pay in cash.', type: AppToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = '₹${link.amount.toStringAsFixed(link.amount == link.amount.roundToDouble() ? 0 : 2)}';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Pay your delivery partner online', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
        const SizedBox(height: 2),
        Text(
          link.url == null ? 'The payment link for $amount is being made. It appears here in a moment.' : 'Your delivery partner opened a secure Razorpay payment for this order.',
          style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textSecondary),
        ),
        if (link.url != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: () => _open(context),
              child: Text('Pay $amount online'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        const Text('Prefer cash? Ask your delivery partner to cancel the online payment first.', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
      ]),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.label, required this.sub, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final String sub;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: selected ? _green.withValues(alpha: 0.08) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? _green : AppColors.border, width: selected ? 1.4 : 0.8),
            ),
            child: Row(children: [
              Icon(icon, size: 20, color: selected ? _green : AppColors.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: selected ? _green : AppColors.textPrimary)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                ]),
              ),
              if (selected) const Icon(Icons.check_circle, size: 17, color: _green),
            ]),
          ),
        ),
      );
}
