import 'dart:convert';

import 'package:calservices_customer/core/errors/api_error.dart';
import 'package:calservices_customer/core/network/api_client.dart';
import 'package:calservices_customer/core/storage/secure_storage.dart';
import 'package:calservices_customer/features/auth/domain/auth_models.dart';
import 'package:calservices_customer/features/auth/domain/auth_notifier.dart';
import 'package:calservices_customer/features/booking/domain/cart_notifier.dart';
import 'package:calservices_customer/features/catalog/data/marketplace_catalog_repository.dart';
import 'package:calservices_customer/features/catalog/domain/catalog_models.dart';
import 'package:calservices_customer/features/orders/data/grocery_orders_repository.dart';
import 'package:calservices_customer/features/orders/domain/checkout_cleanup.dart';
import 'package:calservices_customer/features/prebooking/data/prebooking_models.dart';
import 'package:calservices_customer/features/prebooking/data/prebooking_repository.dart';
import 'package:calservices_customer/features/prebooking/domain/prebooking_cart.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ServiceItem _shop(int id, String title) => MarketplaceProduct.fromJson({'id': id, 'title': title, 'selling_price': '45'}).toServiceItem();
PreBookProduct _pre(int id) =>
    PreBookProduct(sellerProductId: id, title: 'P$id', variantLabel: '', packSize: '1 kg', unit: '', price: null, categoryName: '');

/// The phone's storage, which outlives the app.
class _Phone extends SecureStorage {
  String? cart;
  String? pending;
  @override
  Future<String?> getCartJson() async => cart;
  @override
  Future<void> setCartJson(String json) async => cart = json;
  @override
  Future<void> clearCartStorage() async => cart = null;
  @override
  Future<String?> getPendingCheckoutsJson() async => pending;
  @override
  Future<void> setPendingCheckoutsJson(String? json) async => pending = json;
}

final _api = ApiClient.withDio(Dio(BaseOptions(baseUrl: 'https://x.test')));

class _Orders extends GroceryOrdersRepository {
  _Orders() : super(api: _api);
  List<GroceryOrder> orders = [];
  int asked = 0;
  @override
  Future<Result<List<GroceryOrder>>> myOrders() async {
    asked++;
    return Success(orders);
  }
}

class _PreOrders extends PreBookingRepository {
  _PreOrders() : super(_api);
  List<PreBooking> bookings = [];
  @override
  Future<Result<List<PreBooking>>> mine() async => Success(bookings);
}

GroceryOrder _order(String number, List<int> products, {DateTime? at, String status = 'CONFIRMED'}) => GroceryOrder.tryParse({
      'order_number': number,
      'status': status,
      'total_amount': '90',
      'created_at': (at ?? DateTime.now()).toUtc().toIso8601String(),
      'items': [for (final p in products) {'product_title': 'x', 'seller_product_id': p, 'quantity': 1}],
    })!;

PreBooking _booking(String number, List<int> products) => PreBooking.fromJson({
      'id': 1,
      'order_number': number,
      'status': 'BOOKED',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'items': [for (final p in products) {'seller_product_id': p, 'product_title': 'x', 'quantity': 1}],
    });

void main() {
  late _Phone phone;
  late _Orders orders;
  late _PreOrders preOrders;

  ProviderContainer app() {
    final c = ProviderContainer(overrides: [
      secureStorageProvider.overrideWithValue(phone),
      currentUserProvider.overrideWithValue(const UserProfile(id: 7, phone: '9876543210')),
      groceryOrdersRepositoryProvider.overrideWithValue(orders),
      preBookingRepositoryProvider.overrideWithValue(preOrders),
      groceryOrdersProvider.overrideWith((ref) async => const []),
      myPreBookingsProvider.overrideWith((ref) async => const []),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    phone = _Phone();
    orders = _Orders();
    preOrders = _PreOrders();
  });

  List<(String, int)> cartOf(ProviderContainer c) => [for (final i in c.read(cartProvider)) (i.service.title, i.quantity)];

  test('the app was closed while paying: after the restart the bought products leave the cart', () async {
    final before = app();
    before.read(cartProvider.notifier).addService(_shop(5, 'Bread'), quantity: 2);
    await before.read(checkoutCleanupProvider).beginGrocery(before.read(cartProvider));

    orders.orders = [_order('MKT1', [5])]; // the server got the payment
    final after = app();
    await after.read(checkoutCleanupProvider).check();
    expect(cartOf(after), isEmpty);
    expect(phone.pending, isNull);
    final asked = orders.asked;
    await after.read(checkoutCleanupProvider).check(); // nothing open: no request
    expect(orders.asked, asked);
  });

  test('what was added after the payment stays', () async {
    final c = app();
    final cart = c.read(cartProvider.notifier);
    cart.addService(_shop(5, 'Bread'), quantity: 2);
    await c.read(checkoutCleanupProvider).beginGrocery(c.read(cartProvider));
    cart.addService(_shop(5, 'Bread'));
    cart.addService(_shop(6, 'Milk'));
    orders.orders = [_order('MKT1', [5])];
    await c.read(checkoutCleanupProvider).check();
    expect(cartOf(c), [('Bread', 1), ('Milk', 1)]);
  });

  test('no order, an old order, a cancelled one or one with other products: the cart is not touched', () async {
    final c = app();
    c.read(cartProvider.notifier).addService(_shop(5, 'Bread'));
    await c.read(checkoutCleanupProvider).beginGrocery(c.read(cartProvider));
    for (final list in [
      <GroceryOrder>[],
      [_order('OLD', [5], at: DateTime.now().subtract(const Duration(days: 2)))],
      [_order('GONE', [5], status: 'CANCELLED')],
      [_order('OTHER', [9])],
    ]) {
      orders.orders = list;
      await c.read(checkoutCleanupProvider).check();
      expect(cartOf(c), [('Bread', 1)]);
    }
  });

  test('a refused order is not looked for', () async {
    final c = app();
    c.read(cartProvider.notifier).addService(_shop(5, 'Bread'));
    final cleanup = c.read(checkoutCleanupProvider);
    await cleanup.notPlaced(await cleanup.beginGrocery(c.read(cartProvider)));
    orders.orders = [_order('MKT1', [5])];
    await cleanup.check();
    expect(cartOf(c), [('Bread', 1)]);
    expect(phone.pending, isNull);
  });

  test('a pre-order that was confirmed late leaves the pre-order cart, and only that one', () async {
    final c = app();
    c.read(cartProvider.notifier).addService(_shop(5, 'Bread'));
    final pre = c.read(preBookCartProvider.notifier);
    pre.setQuantity(_pre(5), 3);
    pre.setQuantity(_pre(8), 1);
    await c.read(checkoutCleanupProvider).beginPreOrder({5: 3});
    preOrders.bookings = [_booking('PBK1', [5])];
    await c.read(checkoutCleanupProvider).check();
    expect(c.read(preBookCartProvider).keys, [8]);
    expect(cartOf(c), [('Bread', 1)]);
  });

  test('the note survives being saved and read', () async {
    final c = app();
    await c.read(checkoutCleanupProvider).beginPreOrder({5: 3});
    final back = PendingCheckout.tryParse((jsonDecode(phone.pending!) as List).single)!;
    expect((back.kind, back.userId), (CheckoutKind.preOrder, '7'));
    expect(back.products, {5: 3});
    expect(PendingCheckout.tryParse('x'), isNull);
    expect(PendingCheckout.tryParse({'kind': 'nonsense'}), isNull);
  });
}
