import 'package:calservices_customer/features/orders/data/grocery_orders_repository.dart';
import 'package:calservices_customer/features/orders/presentation/grocery_orders_screens.dart';
import 'package:flutter_test/flutter_test.dart';

GroceryOrder _order([Map<String, dynamic> extra = const {}]) => GroceryOrder.tryParse({
      'order_number': 'MKT00200',
      'status': 'CONFIRMED',
      'total_amount': '110.00', // items + delivery, BEFORE the coupon (this is how the server sends it)
      'subtotal_amount': '80.00',
      'delivery_fee': '30.00',
      'coupon_code': 'SAVE15',
      'discount_amount': '15.00',
      'total_after_discount': '95.00',
      'payment_method': 'UPI',
      'payment_status': 'PAID',
      'items': [
        {'product_title': 'Apple', 'quantity': 2, 'unit_price_snapshot': '40.00', 'mrp_snapshot': '50.00', 'line_amount': '80.00'},
      ],
      ...extra,
    })!;

List<String> _bill(GroceryOrder o) => [for (final r in groceryBillRows(o)) '${r.label} ${r.value}'];

void main() {
  test('a coupon order shows what was paid (95), not the amount before the coupon (110)', () {
    final o = _order();
    expect(o.total, 95);
    expect(_bill(o), [
      'MRP ₹100',
      'Product discount -₹20',
      'Item total ₹80',
      'Delivery charges +₹30',
      'Coupon discount (SAVE15) -₹15',
    ]);
    expect(groceryBillTotalLabel(o), 'Total paid');
  });

  test('cash on delivery asks for the amount after the coupon', () {
    final o = _order({'payment_method': 'COD', 'payment_status': 'PENDING'});
    expect(o.total, 95);
    expect(groceryBillTotalLabel(o), 'Amount to pay on delivery');
  });

  test('no coupon, no MRP saving, free delivery: just the lines that apply', () {
    final o = _order({
      'total_amount': '80.00', 'delivery_fee': '0.00', 'coupon_code': '', 'discount_amount': '0.00', 'total_after_discount': '0.00', //
      'items': [
        {'product_title': 'Apple', 'quantity': 1, 'unit_price_snapshot': '80.00', 'mrp_snapshot': null, 'line_amount': '80.00'},
      ],
    });
    expect(o.total, 80);
    expect(_bill(o), ['Item total ₹80', 'Delivery charges FREE']);
  });

  test('an older server without coupon fields keeps its total', () {
    final o = GroceryOrder.tryParse({'order_number': 'M1', 'status': 'CONFIRMED', 'total_amount': '45.00', 'subtotal_amount': '45.00'})!;
    expect(o.total, 45);
    expect(_bill(o), ['Item total ₹45']);
  });

  test('the orders list (fields inside "detail") gets the same total', () {
    final o = GroceryOrder.tryParse({
      'order_number': 'M2',
      'status': 'DELIVERED',
      'total_amount': '110.00',
      'discount_amount': '15.00',
      'detail': {'coupon_code': 'SAVE15'},
    })!;
    expect((o.total, o.couponCode), (95, 'SAVE15'));
  });

  test('an unexplained difference is still listed, so the lines add up', () {
    expect(_bill(_order({'total_amount': '120.00'})).last, 'Other charges +₹10');
  });

  test('paise are not lost to rounding', () {
    expect(_order({'total_amount': '110.10', 'discount_amount': '15.20'}).total, 94.9);
  });
}
