import 'package:calservices_customer/features/prebooking/data/prebooking_models.dart';
import 'package:calservices_customer/features/prebooking/domain/prebooking_cart.dart';
import 'package:calservices_customer/features/prebooking/presentation/prebookings_view.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PreBookProduct _p(int id, {String price = '50', String pack = '1 kg'}) => PreBookProduct(
      sellerProductId: id,
      title: 'Item $id',
      variantLabel: '',
      packSize: pack,
      unit: 'kg',
      price: Decimal.parse(price),
      categoryName: 'Fruits',
    );

PreBooking _b(String status, {String no = 'PBK1', String? order, String item = 'Apple'}) => PreBooking.fromJson({
      'id': 1,
      'order_number': no,
      'status': status,
      'total_amount': '100.00',
      'payment_method': 'COD',
      'fulfilled_order_number': order,
      'items': [
        {'seller_product_id': 7, 'product_title': item, 'pack_size': '1 kg', 'quantity': 2, 'line_amount': '100.00'},
      ],
    });

void main() {
  _reconcileTests();
  group('parsing the server payloads', () {
    test('products are grouped, empty categories dropped, bad prices tolerated', () {
      final cats = PreBookCategory.parseList([
        {
          'category_id': 1,
          'category_name': 'Fruits',
          'products': [
            {'seller_product_id': 11, 'title': 'Apple', 'pack_size': '1 kg', 'price': '160.00'},
            {'seller_product_id': '12', 'title': 'Guava', 'price': null},
          ],
        },
        {'category_id': 2, 'category_name': 'Empty', 'products': []},
      ]);
      expect(cats.length, 1);
      expect(cats.first.products.length, 2);
      expect(cats.first.products.first.price, Decimal.parse('160'));
      expect(cats.first.products[1].sellerProductId, 12);
      expect(cats.first.products[1].price, isNull);
      expect(PreBookCategory.parseList(null), isEmpty);
      expect(PreBookCategory.parseList('garbage'), isEmpty);
    });

    test('size text falls back pack size -> variant -> unit', () {
      expect(_p(1, pack: '500 g').sizeText, '500 g');
      expect(const PreBookProduct(sellerProductId: 1, title: 't', variantLabel: '2 kg', packSize: '', unit: 'kg', price: null, categoryName: '').sizeText, '2 kg');
    });

    test('slots keep only days with valid dates and slots with ids', () {
      final s = PreBookSlots.fromJson({
        'warehouse_id': 3,
        'same_day_slots_enabled': false,
        'dates': [
          {'date': '2026-12-19', 'is_today': false, 'slots': [{'delivery_slot_id': 5, 'label': 'Morning', 'time_window': '8-10'}, {'delivery_slot_id': 0, 'label': 'bad'}]},
          {'date': 'not-a-date', 'slots': []},
        ],
      });
      expect(s.warehouseId, 3);
      expect(s.days.length, 1);
      expect(s.days.first.slots.length, 1);
      expect(s.days.first.slots.first.display, '8-10');
      expect(PreBookSlots.fromJson(null).days, isEmpty);
      expect(s.codEnabled, isFalse); // online only unless the server allows pay on delivery
      expect(PreBookSlots.fromJson({'cod_enabled': true}).codEnabled, isTrue);
    });

    test('a booking parses items and status flags', () {
      final b = _b('BOOKED');
      expect(b.isActive, isTrue);
      expect(b.total, Decimal.parse('100'));
      expect(b.items.single.quantity, 2);
      expect(b.items.single.sizeText, '1 kg');
      expect(_b('REJECTED').isActive, isFalse);
      expect(_b('CANCELLED').isActive, isFalse);
      expect(_b('FULFILLED').isActive, isFalse);
      expect(_b('MOVED_TO_SLOT').isActive, isTrue);
    });
  });

  group('pre-book basket', () {
    late ProviderContainer c;
    setUp(() => c = ProviderContainer());
    tearDown(() => c.dispose());

    test('add, increment, decrement, remove at zero', () {
      final n = c.read(preBookCartProvider.notifier);
      n.increment(_p(1));
      n.increment(_p(1));
      expect(c.read(preBookCartCountProvider), 2);
      expect(c.read(preBookCartTotalProvider), Decimal.parse('100'));
      n.decrement(_p(1));
      n.decrement(_p(1));
      expect(c.read(preBookCartProvider), isEmpty);
      n.decrement(_p(1)); // never goes negative
      expect(c.read(preBookCartCountProvider), 0);
    });

    test('quantity is capped at 99 and totals add across items', () {
      final n = c.read(preBookCartProvider.notifier);
      n.setQuantity(_p(1), 500);
      expect(n.quantityOf(1), 99);
      n.setQuantity(_p(2, price: '10.50'), 2);
      expect(c.read(preBookCartTotalProvider), Decimal.parse('${50 * 99 + 21}'));
      n.clear();
      expect(c.read(preBookCartCountProvider), 0);
    });

    test('a product with no price counts as zero rather than crashing', () {
      c.read(preBookCartProvider.notifier).setQuantity(
          const PreBookProduct(sellerProductId: 9, title: 'x', variantLabel: '', packSize: '', unit: '', price: null, categoryName: ''), 3);
      expect(c.read(preBookCartTotalProvider), Decimal.zero);
    });
  });

  group('My Pre-bookings filtering', () {
    final all = [
      _b('BOOKED', no: 'PBK1'),
      _b('REJECTED', no: 'PBK2'),
      _b('FULFILLED', no: 'PBK3', order: 'ORD9'),
      _b('ACCEPTED', no: 'PBK4', order: 'ORD10', item: 'Guava'),
    ];
    test('active vs history', () {
      expect(PreBookingsView.select(all, active: true).map((b) => b.orderNumber), ['PBK1', 'PBK4']);
      expect(PreBookingsView.select(all, active: false).map((b) => b.orderNumber), ['PBK2', 'PBK3']);
    });
    test('hidden when its delivery order is already listed (no duplicate cards)', () {
      final r = PreBookingsView.select(all, active: true, hideOrderNumbers: {'ORD10'});
      expect(r.map((b) => b.orderNumber), ['PBK1']);
    });
    test('search matches item names and number', () {
      expect(PreBookingsView.select(all, active: true, query: 'guava').single.orderNumber, 'PBK4');
      expect(PreBookingsView.select(all, active: true, query: 'pbk1').single.orderNumber, 'PBK1');
      expect(PreBookingsView.select(all, active: true, query: 'zzz'), isEmpty);
    });
  });
}

void _reconcileTests() {
  group('PreBookCartNotifier.reconcile', () {
    PreBookCategory cat(List<PreBookProduct> p) => PreBookCategory(id: 1, name: 'Fruits', products: p);

    test('drops a product the admin removed and keeps the rest with their quantities', () {
      final n = PreBookCartNotifier()
        ..setQuantity(_p(1), 2)
        ..setQuantity(_p(2), 5);
      final r = n.reconcile([cat([_p(2)])]);
      expect(r.removed, ['Item 1']);
      expect(r.message, 'Item 1 is no longer available to pre-order and left your basket.');
      expect(n.quantityOf(1), 0);
      expect(n.quantityOf(2), 5);
    });

    test('refreshes a changed price but keeps the quantity', () {
      final n = PreBookCartNotifier()..setQuantity(_p(1, price: '50'), 3);
      final r = n.reconcile([cat([_p(1, price: '65')])]);
      expect(r.repriced, ['Item 1']);
      expect(r.message, 'Updated price: Item 1.');
      expect(n.state[1]!.product.price, Decimal.parse('65'));
      expect(n.state[1]!.quantity, 3);
    });

    test('an empty list (feature off or request failed) changes nothing', () {
      final n = PreBookCartNotifier()..setQuantity(_p(1), 2);
      final r = n.reconcile(const []);
      expect(r.changed, isFalse);
      expect(n.quantityOf(1), 2);
    });

    test('nothing changed reports nothing', () {
      final n = PreBookCartNotifier()..setQuantity(_p(1), 2);
      expect(n.reconcile([cat([_p(1)])]).message, isNull);
    });
  });
}
