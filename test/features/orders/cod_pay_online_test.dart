import 'dart:convert';

import 'package:calservices_customer/core/errors/api_error.dart';
import 'package:calservices_customer/core/network/api_client.dart';
import 'package:calservices_customer/core/network/error_interceptor.dart';
import 'package:calservices_customer/features/auth/domain/auth_notifier.dart';
import 'package:calservices_customer/features/orders/data/grocery_orders_repository.dart';
import 'package:calservices_customer/features/orders/data/marketplace_online_payment.dart';
import 'package:calservices_customer/features/orders/presentation/order_payment_card.dart';
import 'package:calservices_customer/features/payment/domain/payment_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers the three calls of paying a cash order online. [paidAfterChecks] = how many checks say "not paid" first.
class _Server implements HttpClientAdapter {
  _Server({this.verifyStatus = 200, this.verifyBody, this.paidAfterChecks, this.orderFails = false});
  final int verifyStatus;
  final Map<String, Object?>? verifyBody;
  final int? paidAfterChecks;
  final bool orderFails;
  final paths = <String>[];
  var _checks = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.path;
    paths.add(path);
    var status = 200;
    Object body;
    if (path.endsWith('/pay-online/')) {
      body = {'success': true, 'data': {'order_id': 'order_1', 'amount': '450.00', 'provider': 'razorpay', 'key_id': 'rzp_test_1'}};
    } else if (path.endsWith('/check/')) {
      final after = paidAfterChecks;
      body = {'success': true, 'data': {'paid': after != null && _checks++ >= after}};
    } else if (path.contains('verify-payment')) {
      status = verifyStatus;
      body = verifyBody ?? {'success': true, 'data': {'order_number': 'MKT1'}};
    } else {
      if (orderFails) status = 503;
      body = {'success': true, 'data': {'order_number': 'MKT1', 'status': 'OUT_FOR_DELIVERY', 'total_amount': '450.00', 'payment_method': 'ONLINE', 'payment_status': 'PAID'}};
    }
    return ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

class _Gateway implements PaymentLauncher {
  _Gateway(this.result);
  final PaymentCompletion result;
  final opened = <PaymentOrder>[];
  @override
  Future<PaymentCompletion> launch(PaymentOrder order, {required String name, required String email, required String phone}) async {
    opened.add(order);
    return result;
  }
}

const _paid = PaymentCompletion(askServer: true, paymentId: 'pay_1', signature: 'sig');

/// With the app's own error handling, so a refusal carries the server's code and message.
GroceryOrdersRepository _repo(_Server s) => GroceryOrdersRepository(
      api: ApiClient.withDio(Dio(BaseOptions(baseUrl: 'https://x.test'))
        ..httpClientAdapter = s
        ..interceptors.add(ErrorInterceptor())),
    );

Future<Result<GroceryOrder>> _pay(_Server s, PaymentCompletion done, {List<PaymentPhase>? phases}) => _repo(s).payCashOrderOnline(
      'MKT1',
      launcher: _Gateway(done),
      onPhase: phases?.add,
      confirmTimeout: Duration.zero,
      failureCheckTimeout: Duration.zero,
    );

GroceryOrder _order({bool offered = true}) => GroceryOrder.tryParse({
      'order_number': 'MKT1',
      'status': 'OUT_FOR_DELIVERY',
      'total_amount': '500.00',
      'discount_amount': '50.00',
      'payment_method': 'COD',
      'payment_status': 'PENDING',
      if (offered) 'cod_payment': {'can_pay_online': true, 'amount': '450.00'},
    })!;

void main() {
  test('offered only when the server says so; an older server never offers it', () {
    expect(_order().canPayOnline, isTrue);
    expect(_order().onlineAmount, 450);
    expect(_order(offered: false).canPayOnline, isFalse);
  });

  test('paid: opened, verified, order read again as paid', () async {
    final s = _Server();
    final r = await _pay(s, _paid);
    expect((r as Success<GroceryOrder>).data.paymentStatus, 'PAID');
    expect(s.paths, [
      '/api/orders/marketplace/MKT1/pay-online/',
      '/api/orders/marketplace/checkout/verify-payment/',
      '/api/orders/marketplace/MKT1/',
    ]);
  });

  test('paid, but the order cannot be read again right now: still a success', () async {
    final r = await _pay(_Server(orderFails: true), _paid);
    expect((r as Success<GroceryOrder>).data.paymentStatus, 'PAID');
  });

  test('closing the payment screen keeps the order on cash', () async {
    final s = _Server();
    final r = await _pay(s, const PaymentCompletion(askServer: false, cancelledByUser: true));
    final e = (r as Failure<GroceryOrder>).error as ValidationError;
    expect(e.code, kPaymentCancelled);
    expect(e.message, contains('still pay in cash'));
    expect(s.paths.any((p) => p.contains('verify-payment')), isFalse);
  });

  test('closed, but the payment had gone through: it counts', () async {
    final r = await _pay(_Server(paidAfterChecks: 0), const PaymentCompletion(askServer: false, cancelledByUser: true));
    expect(r, isA<Success<GroceryOrder>>());
  });

  test('a gateway error warns the customer to check before paying again', () async {
    final phases = <PaymentPhase>[];
    final r = await _pay(_Server(), const PaymentCompletion(askServer: false, message: 'Your bank declined the payment.'), phases: phases);
    expect(((r as Failure<GroceryOrder>).error).message, allOf(startsWith('Your bank declined the payment.'), contains('before paying again')));
    expect(phases, [PaymentPhase.confirming, PaymentPhase.idle]);
  });

  test('the confirmation is lost, the server finds the payment itself', () async {
    final phases = <PaymentPhase>[];
    final r = await _pay(_Server(verifyStatus: 502, paidAfterChecks: 0), _paid, phases: phases);
    expect(r, isA<Success<GroceryOrder>>());
    expect(phases, [PaymentPhase.confirming, PaymentPhase.success]);
  });

  test('the rider had already taken the cash: the refund message is shown, nothing waits', () async {
    final phases = <PaymentPhase>[];
    final s = _Server(verifyStatus: 409, verifyBody: {'success': false, 'code': 'PAYMENT_REFUNDED', 'message': 'This order was already paid or cancelled, so your online payment is being refunded to you.'});
    final r = await _pay(s, _paid, phases: phases);
    expect((r as Failure<GroceryOrder>).error.message, contains('being refunded'));
    expect(phases, isEmpty);
  });

  testWidgets('cash is chosen by default; Online shows the amount and opens the payment', (tester) async {
    final gateway = _Gateway(const PaymentCompletion(askServer: false, cancelledByUser: true));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        groceryOrdersRepositoryProvider.overrideWithValue(_repo(_Server())),
        paymentLauncherProvider.overrideWithValue(gateway),
        currentUserProvider.overrideWithValue(null),
      ],
      child: MaterialApp(home: Scaffold(body: OrderPaymentChoiceCard(order: _order()))),
    ));
    expect(find.text('Cash on Delivery'), findsOneWidget);
    expect(find.textContaining('Pay ₹450 online'), findsNothing);
    await tester.tap(find.text('Online'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Pay ₹450 online'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(gateway.opened.single.orderId, 'order_1');
    expect(find.text('Pay ₹450 online'), findsOneWidget); // still offered after giving up
    await tester.pump(const Duration(seconds: 6)); // the message goes away by itself
    await tester.pump(const Duration(seconds: 1));
  });

  group("the delivery partner's payment link", () {
    GroceryOrder withLink(Object? link) => GroceryOrder.tryParse({
          'order_number': 'MKT1',
          'status': 'OUT_FOR_DELIVERY',
          'total_amount': '450.00',
          'payment_method': 'COD',
          'payment_status': 'PENDING',
          'cod_payment': {'can_pay_online': false, 'amount': '', 'rider_link': link},
        })!;

    test('read from the order; only a secure link can be opened', () {
      expect(withLink({'url': 'https://rzp.io/i/x', 'amount': '450.00'}).riderLink!.url, Uri.parse('https://rzp.io/i/x'));
      expect(withLink({'url': '', 'amount': '450.00'}).riderLink!.url, isNull); // still being made
      expect(withLink({'url': 'http://bad.test', 'amount': '450.00'}).riderLink!.url, isNull);
      expect(withLink(null).riderLink, isNull);
    });

    testWidgets('one button opens it', (tester) async {
      final opened = <Uri>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RiderPaymentLinkCard(
            link: withLink({'url': 'https://rzp.io/i/x', 'amount': '450.00'}).riderLink!,
            open: (u) async {
              opened.add(u);
              return true;
            },
          ),
        ),
      ));
      await tester.tap(find.text('Pay ₹450 online'));
      await tester.pump();
      expect(opened, [Uri.parse('https://rzp.io/i/x')]);
    });

    testWidgets('no button while it is still being made', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: RiderPaymentLinkCard(link: withLink({'url': '', 'amount': '450.00'}).riderLink!))));
      expect(find.byType(FilledButton), findsNothing);
      expect(find.textContaining('being made'), findsOneWidget);
    });
  });
}
