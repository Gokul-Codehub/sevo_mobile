import 'package:calservices_customer/features/auth/domain/auth_models.dart';
import 'package:calservices_customer/features/auth/domain/auth_notifier.dart';
import 'package:calservices_customer/features/booking/domain/booking_models.dart';
import 'package:calservices_customer/features/booking/domain/booking_providers.dart';
import 'package:calservices_customer/features/booking/presentation/screens/my_bookings_screen.dart';
import 'package:calservices_customer/features/orders/data/grocery_orders_repository.dart';
import 'package:calservices_customer/features/orders/presentation/payment_badge.dart';
import 'package:calservices_customer/features/prebooking/data/prebooking_models.dart';
import 'package:calservices_customer/features/prebooking/data/prebooking_repository.dart';
import 'package:calservices_customer/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GroceryOrder _order(String status, String method, String payment, {String refund = 'NONE', String number = 'MKT1'}) => GroceryOrder.tryParse({
      'order_type': 'marketplace',
      'order_number': number,
      'status': status,
      'status_label': status,
      'payment_method': method,
      'payment_status': payment,
      'refund_status': refund,
      'total_amount': '88.00',
      'created_at': '2026-11-02T10:00:00Z',
      'detail': {
        'items': [
          {'product_title': 'Salt', 'quantity': 1, 'unit_price_snapshot': '88.00', 'line_amount': '88.00'},
        ],
      },
    })!;

PreBooking _pre(String status, String method, String payment) => PreBooking.fromJson({
      'id': 3,
      'order_number': 'PBK00003',
      'status': status,
      'total_amount': '80.00',
      'payment_method': method,
      'payment_status': payment,
      'items': [
        {'product_title': 'Apple', 'quantity': 1, 'line_amount': '80.00'},
      ],
    });

Booking _booking(String status, String payment) => Booking.fromJson({
      'id': 9,
      'request_id': 'SEVO-9',
      'status': status,
      'payment_status': payment,
      'total_amount': '499.00',
      'scheduled_date': '2026-12-25',
      'scheduled_time_slot': '10:00 AM - 12:00 PM',
    });

void main() {
  test('grocery orders', () {
    expect(orderPaymentState(_order('CONFIRMED', 'COD', 'PENDING')), PaymentState.pending);
    expect(orderPaymentState(_order('CONFIRMED', 'ONLINE', 'PAID')), PaymentState.paid);
    expect(orderPaymentState(_order('DELIVERED', 'COD', 'PAID')), PaymentState.paid);
    expect(orderPaymentState(_order('DELIVERED', 'COD', 'PENDING')), PaymentState.paid);
    expect(orderPaymentState(_order('CANCELLED', 'COD', 'PENDING')), PaymentState.notCharged);
    expect(orderPaymentState(_order('CANCELLED', 'ONLINE', 'PAID')), PaymentState.refundPending);
    expect(orderPaymentState(_order('CANCELLED', 'ONLINE', 'REFUND_PROCESSING')), PaymentState.refundPending);
    expect(orderPaymentState(_order('CANCELLED', 'ONLINE', 'REFUNDED', refund: 'PROCESSED')), PaymentState.refunded);
  });

  test('pre-orders', () {
    expect(preBookingPaymentState(_pre('PENDING', 'COD', 'COD'), null), PaymentState.pending);
    expect(preBookingPaymentState(_pre('ACCEPTED', 'ONLINE', 'PAID'), null), PaymentState.paid);
    expect(preBookingPaymentState(_pre('CANCELLED', 'COD', 'COD'), null), PaymentState.notCharged);
    expect(preBookingPaymentState(_pre('REJECTED', 'ONLINE', 'PAID'), null), PaymentState.refundPending);
    expect(preBookingPaymentState(_pre('REJECTED', 'ONLINE', 'REFUNDED'), null), PaymentState.refunded);
    // It became an order: the order's payment is shown.
    expect(preBookingPaymentState(_pre('FULFILLED', 'COD', 'COD'), _order('OUT_FOR_DELIVERY', 'COD', 'PENDING')), PaymentState.pending);
  });

  test('service bookings', () {
    expect(bookingPaymentState(_booking('confirmed', 'pending')), PaymentState.pending);
    expect(bookingPaymentState(_booking('confirmed', 'processing')), PaymentState.pending);
    expect(bookingPaymentState(_booking('completed', 'collected')), PaymentState.paid);
    expect(bookingPaymentState(_booking('confirmed', 'partially_paid')), PaymentState.partPaid);
    expect(bookingPaymentState(_booking('cancelled', 'pending')), PaymentState.notCharged);
    expect(bookingPaymentState(_booking('cancelled', 'refunded')), PaymentState.refunded);
  });

  testWidgets('every card in Active and History carries its payment tag, also on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(const UserProfile(id: 1, phone: '9876501234', name: 'Asha')),
        myBookingsProvider(null).overrideWith((ref) async => [_booking('completed', 'paid')]),
        myPreBookingsProvider.overrideWith((ref) async => [_pre('ACCEPTED', 'ONLINE', 'PAID')]),
        groceryOrdersProvider.overrideWith((ref) async => [
              _order('PACKING', 'COD', 'PENDING'),
              _order('CANCELLED', 'ONLINE', 'REFUNDED', refund: 'PROCESSED', number: 'MKT2'),
            ]),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => const MyBookingsScreen())]),
      ),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await settle();
    expect(find.text('PAID'), findsOneWidget); // the pre-order
    expect(find.text('PENDING'), findsOneWidget); // the cash order
    expect(find.text('Payment: '), findsNWidgets(2));

    await tester.tap(find.textContaining('History'));
    await settle();
    expect(find.text('PAID'), findsOneWidget); // the service booking
    expect(find.text('REFUNDED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
