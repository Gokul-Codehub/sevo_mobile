import 'package:calservices_customer/features/prebooking/data/prebooking_models.dart';
import 'package:calservices_customer/features/prebooking/presentation/more_than_stock.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The customer's own example: 1 kg of apples in stock, 1 kg in the cart, and they need 2 kg.
final _apple = PreBookProduct(sellerProductId: 7, title: 'Apple', variantLabel: '', packSize: '1 kg', unit: '', price: Decimal.fromInt(40), categoryName: 'Fruits');

Future<List<({MoreThanStockChoice choice, int wanted})?>> _open(WidgetTester tester, {int inCart = 1}) async {
  final out = <({MoreThanStockChoice choice, int wanted})?>[];
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: ElevatedButton(
          onPressed: () async => out.add(await showModalBottomSheet<({MoreThanStockChoice choice, int wanted})>(
            context: context,
            isScrollControlled: true,
            builder: (_) => MoreThanStockSheet(product: _apple, available: 1, startWith: 2, inCart: inCart),
          )),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return out;
}

void main() {
  test('where the packs go for each answer', () {
    expect(splitForChoice(MoreThanStockChoice.preOrderAll, wanted: 2, available: 1), (cart: 0, preOrder: 2));
    expect(splitForChoice(MoreThanStockChoice.split, wanted: 5, available: 1), (cart: 1, preOrder: 4));
    expect(splitForChoice(MoreThanStockChoice.keep, wanted: 5, available: 1, alreadyPreOrdered: 3), (cart: 1, preOrder: 3));
  });

  testWidgets('asks clearly and pre-orders all of it', (tester) async {
    final out = await _open(tester);
    expect(find.text('Only 1 left today'), findsOneWidget);
    expect(find.text('Apple • 1 kg'), findsOneWidget);
    expect(find.textContaining('₹80 • Delivered together'), findsOneWidget);
    expect(find.text('Take 1 now, pre-order 1'), findsOneWidget);
    await tester.tap(find.text('Pre-order all 2'));
    await tester.pumpAndSettle();
    expect(out, [(choice: MoreThanStockChoice.preOrderAll, wanted: 2)]);
  });

  testWidgets('the number can be raised, but never below one more than the stock', (tester) async {
    final out = await _open(tester);
    await tester.tap(find.byTooltip('One less'));
    await tester.pump();
    expect(find.text('Pre-order all 2'), findsOneWidget);
    await tester.tap(find.byTooltip('One more'));
    await tester.pump();
    await tester.tap(find.text('Take 1 now, pre-order 2'));
    await tester.pumpAndSettle();
    expect(out, [(choice: MoreThanStockChoice.split, wanted: 3)]);
  });

  testWidgets('keeping only what is in the cart', (tester) async {
    final out = await _open(tester);
    await tester.tap(find.text('No, only 1 in my cart'));
    await tester.pumpAndSettle();
    expect(out.single?.choice, MoreThanStockChoice.keep);
  });

  testWidgets('from the product page, with nothing in the cart', (tester) async {
    await _open(tester, inCart: 0);
    expect(find.text('Not now'), findsOneWidget);
  });
}
