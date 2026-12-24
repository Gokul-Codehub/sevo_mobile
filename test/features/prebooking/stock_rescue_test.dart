import 'package:calservices_customer/features/prebooking/presentation/stock_rescue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens the sheet the way the cart does and returns what the customer chose (null until a button is tapped).
Future<String?> Function() _open(WidgetTester tester, List<({String title, int wanted, int available})> lines, List<String?> out) {
  return () async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async => out.add(await showModalBottomSheet<String>(
                context: context,
                isScrollControlled: true,
                builder: (_) => stockRescueSheetForTest(lines),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return null;
  };
}

void main() {
  testWidgets('sold-out item: says out of stock and offers to remove it', (tester) async {
    final out = <String?>[];
    await _open(tester, [(title: 'Tomato', wanted: 3, available: 0)], out)();
    expect(find.text('Out of stock right now'), findsOneWidget);
    expect(find.textContaining('Tomato is out of stock'), findsOneWidget);
    expect(find.text('Pre-order 3'), findsOneWidget);
    expect(find.text('Remove from cart'), findsOneWidget);
    expect(find.text('Move to Pre-order'), findsOneWidget);
  });

  testWidgets('several sold-out items use the plural wording', (tester) async {
    await _open(tester, [(title: 'Tomato', wanted: 1, available: 0), (title: 'Onion', wanted: 2, available: 0)], <String?>[])();
    expect(find.textContaining('Tomato, Onion are out of stock'), findsOneWidget);
  });

  testWidgets('short stock: shows what is left and "Keep only what is in stock"', (tester) async {
    await _open(tester, [(title: 'Milk', wanted: 5, available: 2)], <String?>[])();
    expect(find.text('Not enough stock right now'), findsOneWidget);
    expect(find.text('2 left • pre-order 3'), findsOneWidget);
    expect(find.text('Keep only what is in stock'), findsOneWidget);
    expect(find.text('Remove from cart'), findsNothing);
  });

  testWidgets('each button returns its own choice', (tester) async {
    for (final c in const [('Move to Pre-order', 'move'), ('Remove from cart', 'remove'), ('Not now', 'later')]) {
      final out = <String?>[];
      await _open(tester, [(title: 'Tomato', wanted: 3, available: 0)], out)();
      await tester.tap(find.text(c.$1));
      await tester.pumpAndSettle();
      expect(out, [c.$2], reason: c.$1);
    }
  });
}
