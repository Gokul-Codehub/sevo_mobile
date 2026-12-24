import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../../../core/errors/friendly_message.dart';
import '../../../routing/app_router.dart' show rootNavigatorKey;
import '../../payment/domain/payment_models.dart';
import '../../payment/presentation/screens/paytm_checkout_screen.dart';

/// How a gateway interaction ended. The app never decides whether money moved: [askServer] says whether the server
/// should be asked to verify (it is the only judge); [message] is shown when there is nothing to verify.
class PaymentCompletion {
  const PaymentCompletion({required this.askServer, this.paymentId = '', this.signature = '', this.message, this.cancelledByUser = false});
  final bool askServer;
  /// True only when the customer themselves closed the payment screen. Any other gateway error (UPI left pending,
  /// network drop, bank timeout) may still end in a captured payment, so the app waits and checks before saying "failed".
  final bool cancelledByUser;
  final String paymentId;
  final String signature;
  final String? message;
}

/// The gateway's reason, only when it is a short plain sentence. [FriendlyMessage.polish] replaces a WHOLE message when
/// any part looks technical ("timed out", JSON, too long), which would also drop the "check before paying again"
/// warning that follows it - so a reason it would replace is swapped for a neutral one here first.
String plainGatewayReason(String? raw) {
  final reason = (raw ?? '').trim();
  final plain = reason.isNotEmpty && reason.length <= 80 && FriendlyMessage.polish(reason) == reason;
  return plain ? reason : 'Payment was not completed.';
}

/// Opens the gateway the SERVER chose for this order and reports how it ended.
abstract class PaymentLauncher {
  Future<PaymentCompletion> launch(PaymentOrder order, {required String name, required String email, required String phone});
}

/// The real gateways: Razorpay (SDK) and Paytm (hosted checkout page), exactly as service payments already use them.
class GatewayPaymentLauncher implements PaymentLauncher {
  const GatewayPaymentLauncher();

  @override
  Future<PaymentCompletion> launch(PaymentOrder order, {required String name, required String email, required String phone}) async {
    switch (order.provider) {
      case 'paytm_mock':
      case 'sandbox':
        // Non-production: the server already signed the completion, nothing to open.
        return PaymentCompletion(askServer: true, paymentId: order.providerTransactionId ?? '', signature: order.providerSignature ?? '');
      case 'paytm':
        return _paytm(order);
      case 'razorpay':
        return _razorpay(order, name: name, email: email, phone: phone);
      default:
        return const PaymentCompletion(askServer: false, message: 'Online payment is not available right now. Please choose cash on delivery.');
    }
  }

  Future<PaymentCompletion> _paytm(PaymentOrder order) async {
    final navigator = rootNavigatorKey.currentState;
    final token = order.txnToken;
    final mid = order.mid;
    final script = order.checkoutScriptUrl;
    if (navigator == null || token == null || mid == null || script == null) {
      return const PaymentCompletion(askServer: false, message: 'Paytm checkout could not be started. Please try again.');
    }
    await navigator.push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PaytmCheckoutScreen(orderId: order.orderId, mid: mid, txnToken: token, checkoutOrigin: Uri.parse(script).origin),
    ));
    // Closed by the customer or finished by Paytm: either way the server confirms with Paytm itself.
    return const PaymentCompletion(askServer: true);
  }

  Future<PaymentCompletion> _razorpay(PaymentOrder order, {required String name, required String email, required String phone}) async {
    final key = order.keyId;
    if (key == null) {
      return const PaymentCompletion(askServer: false, message: 'Online payment is not configured. Please choose cash on delivery.');
    }
    final done = Completer<PaymentCompletion>();
    final rp = Razorpay();
    rp.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
      if (!done.isCompleted) done.complete(PaymentCompletion(askServer: true, paymentId: r.paymentId ?? '', signature: r.signature ?? ''));
    });
    rp.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      // Razorpay reports PAYMENT_CANCELLED (code 0) when the customer backs out of the payment screen. (Code 2 is
      // INVALID_OPTIONS - a real error - so it must not be treated as a cancel.) The message is a second signal for
      // platforms that report the cancel with a different code.
      final cancelled = r.code == Razorpay.PAYMENT_CANCELLED || (r.message ?? '').toLowerCase().contains('cancel');
      if (!done.isCompleted) {
        done.complete(PaymentCompletion(
          askServer: false,
          cancelledByUser: cancelled,
          message: (r.message ?? '').isEmpty ? 'Payment was not completed.' : r.message,
        ));
      }
    });
    rp.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse _) {});
    try {
      rp.open({
        'key': key,
        'amount': order.amountInPaise,
        'name': 'SevoNiq',
        'description': 'Grocery order',
        'order_id': order.orderId,
        'prefill': {if (phone.isNotEmpty) 'contact': phone, if (email.isNotEmpty) 'email': email, if (name.isNotEmpty) 'name': name},
        'theme': {'color': '#1B7F4B'},
        'retry': {'enabled': true, 'max_count': 3},
      });
      return await done.future;
    } catch (e) {
      return PaymentCompletion(askServer: false, message: "We couldn't open the payment screen. Please try again in a moment.");
    } finally {
      rp.clear();
    }
  }
}

final paymentLauncherProvider = Provider<PaymentLauncher>((ref) => const GatewayPaymentLauncher());
