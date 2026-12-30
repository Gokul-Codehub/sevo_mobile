import 'package:calservices_customer/features/prebooking/data/prebooking_models.dart';
import 'package:calservices_customer/features/prebooking/domain/prebook_search.dart';
import 'package:calservices_customer/features/prebooking/presentation/prebooking_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PreBookProduct _p(int id, String title, String category) =>
    PreBookProduct(sellerProductId: id, title: title, variantLabel: '', packSize: '1 kg', unit: '', price: null, categoryName: category);

final _list = [
  PreBookCategory(id: 1, name: 'Fruits', products: [_p(1, 'Indian Apple', 'Fruits'), _p(2, 'Red Banana', 'Fruits')]),
  PreBookCategory(id: 2, name: 'Vegetables', products: [_p(3, 'Tomato', 'Vegetables'), _p(4, 'தக்காளி', 'Vegetables')]),
];
List<int> _ids(List<PreBookProduct> l) => [for (final p in l) p.sellerProductId];

void main() {
  test('the phone matches the start of any word, in every language', () {
    expect(_ids(matchPreBook(_list, 'app')), [1]);
    expect(_ids(matchPreBook(_list, 'Red ban')), [2]);
    expect(_ids(matchPreBook(_list, 'தக்')), [4]);
    expect(_ids(matchPreBook(_list, 'fruits')), [1, 2]);
    expect(matchPreBook(_list, 'milk'), isEmpty);
    expect(matchPreBook(_list, '  '), isEmpty);
  });

  test('the server adds what the phone cannot know, never products off the list', () {
    const server = PreBookSearchAnswer(ids: [3, 99], didYouMean: 'tomato');
    expect(_ids(mergePreBookResults(_list, const [], server)), [3]);
    expect(_ids(mergePreBookResults(_list, [_p(1, 'Indian Apple', 'Fruits')], server)), [3, 1]);
    expect(_ids(mergePreBookResults(_list, [_p(1, 'Indian Apple', 'Fruits')], null)), [1]);
  });

  test('"closest" answers do not water down real matches', () {
    const closest = PreBookSearchAnswer(ids: [2, 3], exact: false);
    expect(_ids(mergePreBookResults(_list, [_p(1, 'Indian Apple', 'Fruits')], closest)), [1]);
    expect(_ids(mergePreBookResults(_list, const [], closest)), [2, 3]);
  });

  test('a strange answer is treated as empty', () {
    expect(PreBookSearchAnswer.fromJson('x').ids, isEmpty);
    expect(PreBookSearchAnswer.fromJson({'ids': [1, 'a', '2'], 'exact': false}).ids, [1, 2]);
  });

  testWidgets('the box reports what is typed and can be cleared', (tester) async {
    final c = TextEditingController();
    addTearDown(c.dispose);
    final typed = <String>[];
    var cleared = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PreBookSearchBox(controller: c, onChanged: typed.add, onClear: () => cleared++))));
    expect(find.text('Search pre-order items'), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsNothing);
    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pump();
    expect(typed, ['apple']);
    await tester.tap(find.byTooltip('Clear search'));
    expect(cleared, 1);
  });

  testWidgets('nothing found: says so and offers the shop', (tester) async {
    var shop = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PreBookNoResults(query: 'milk', onShopSearch: () => shop++, onShowAll: () {}))));
    expect(find.text('"milk" is not on the pre-order list'), findsOneWidget);
    await tester.tap(find.text('Search in Groceries'));
    expect(shop, 1);
  });
}
