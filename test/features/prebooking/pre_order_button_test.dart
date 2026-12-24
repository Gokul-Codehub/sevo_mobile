import 'package:calservices_customer/features/booking/domain/cart_notifier.dart';
import 'package:calservices_customer/features/catalog/domain/catalog_models.dart';
import 'package:calservices_customer/features/catalog/presentation/widgets/product_card.dart';
import 'package:calservices_customer/features/prebooking/data/prebooking_models.dart';
import 'package:calservices_customer/features/prebooking/data/prebooking_repository.dart';
import 'package:calservices_customer/features/prebooking/domain/prebooking_cart.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _sellerId = 7;

ServiceItem _apple({required bool inStock}) => ServiceItem(
      id: 800000000 + _sellerId, // Seller Hub products use this offset as their id in the app
      title: 'Apple',
      slug: 'apple',
      price: Decimal.fromInt(80),
      categoryId: 18,
      categorySlug: 'vegetables_groceries',
      inStock: inStock,
    );

PreBookCategory _preBookList(int sellerId) => PreBookCategory(id: 1, name: 'Fruits', products: [
      PreBookProduct(sellerProductId: sellerId, title: 'Apple', variantLabel: '', packSize: '500 g', unit: '', price: Decimal.fromInt(85), categoryName: 'Fruits'),
    ]);

Future<ProviderContainer> _show(WidgetTester tester, Widget child, {int preBookable = _sellerId}) async {
  final container = ProviderContainer(overrides: [
    preBookProductsProvider.overrideWith((ref) async => [_preBookList(preBookable)]),
  ]);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 170, child: child)))),
  ));
  await tester.pump();
  await tester.pump();
  return container;
}

/// Removes the page and lets the toast / picture timers run out.
Future<void> _close(WidgetTester tester, ProviderContainer container) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(minutes: 5));
}

void main() {
  testWidgets('a sold-out product that can be pre-booked: Pre-order fills the Pre-book basket, not the cart', (tester) async {
    final c = await _show(tester, ProductCard(service: _apple(inStock: false)));
    expect(find.text('OUT OF STOCK'), findsOneWidget); // still says so, and what the customer can do about it
    expect(find.text('Pre-order it for later'), findsOneWidget);
    expect(find.text('Add'), findsNothing);

    await tester.tap(find.text('Pre-order'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.read(preBookCartProvider)[_sellerId]?.quantity, 1);
    expect(c.read(cartProvider), isEmpty);
    expect(find.textContaining('added to Pre-order at ₹85'), findsOneWidget); // the Pre Booking price, not the card's
    expect(find.text('Pre-order'), findsNothing); // now a - 1 + stepper

    await tester.tap(find.byIcon(Icons.add));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.read(preBookCartProvider)[_sellerId]?.quantity, 2);
    await _close(tester, c);
  });

  testWidgets('a sold-out product the admin did not open for Pre Booking has no button', (tester) async {
    final c = await _show(tester, ProductCard(service: _apple(inStock: false)), preBookable: 99);
    expect(find.text('OUT OF STOCK'), findsOneWidget);
    expect(find.textContaining('Pre-order'), findsNothing);
    expect(find.text('Add'), findsNothing);
    await _close(tester, c);
  });

  testWidgets('a product in stock keeps its Add button, even when it can be pre-booked', (tester) async {
    final c = await _show(tester, ProductCard(service: _apple(inStock: true)));
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('Pre-order'), findsNothing);
    await _close(tester, c);
  });

  testWidgets('list rows and the size picker use the same button', (tester) async {
    final c = await _show(tester, Center(child: QuickAddControl(service: _apple(inStock: false))));
    expect(find.text('Pre-order'), findsOneWidget);
    expect(find.text('OUT'), findsNothing);
    await _close(tester, c);
  });
}
