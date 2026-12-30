import 'package:calservices_customer/features/catalog/data/marketplace_catalog_repository.dart';
import 'package:calservices_customer/features/catalog/domain/catalog_models.dart';
import 'package:calservices_customer/features/catalog/domain/category_search.dart';
import 'package:calservices_customer/features/catalog/domain/search_keywords.dart';
import 'package:calservices_customer/features/catalog/presentation/widgets/category_match_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MarketplaceCategory _c(int id, String name, {int products = 5, List<MarketplaceCategory> children = const []}) => MarketplaceCategory(
      id: id,
      name: name,
      slug: 'c-$id',
      children: children,
      totalProductCount: children.isEmpty ? products : children.fold(0, (n, k) => n + k.totalProductCount),
    );

final _tree = [
  _c(1, 'Beauty & Personal Care', children: [
    _c(11, 'Hair', children: [_c(111, 'Shampoo', products: 30), _c(112, 'Hair Oil')]),
    _c(12, 'Bath & Body', children: [_c(121, 'Bathing Soaps', products: 40)]),
    _c(13, 'Health and Wellness', children: [_c(131, 'Sexual Wellness'), _c(132, 'Cold & Cough')]),
  ]),
  _c(2, 'Baby care', children: [_c(21, 'Baby Soap'), _c(22, 'Baby Shampoo'), _c(23, 'Pampers')]),
  _c(3, 'Fresh Vegetables & Fruits', children: [
    _c(31, 'Fresh Fruits', children: [_c(311, 'Fruits')]),
    _c(32, 'Fresh vegetables', children: [_c(321, 'Vegetables')]),
  ]),
  _c(4, 'Snacks and Drinks', children: [_c(41, 'Chips'), _c(42, 'Chocolates'), _c(43, 'Cakes'), _c(45, 'Heat & Eat'), _c(44, 'Closed aisle', products: 0)]),
];

List<String> _names(String q) => [for (final m in matchGroceryCategories(_tree, q)) m.name];
SearchDepartment _d(int id, [String name = '']) => SearchDepartment(id: id, name: name);
List<String> _labels(List<LevelNode> l) => [for (final n in l) n.name];

void main() {
  group('category names while typing', () {
    test('every level is found, with the levels above it', () {
      expect(_names('beauty'), ['Beauty & Personal Care']); // level 1
      expect(_names('hair').first, 'Hair'); // level 2
      final shampoo = matchGroceryCategories(_tree, 'shampoo').first; // level 3
      expect(shampoo.name, 'Shampoo');
      expect(shampoo.trail, 'Beauty & Personal Care › Hair');
      expect(shampoo.route, '/groceries/seller-hub?category=c-111');
    });

    test('half words, plurals and spelling mistakes', () {
      expect(_names('ch'), containsAll(['Chips', 'Chocolates']));
      expect(_names('chip'), ['Chips']);
      expect(_names('snacks'), ['Snacks and Drinks']);
      expect(_names('choclates'), ['Chocolates']);
      expect(_names('c'), isEmpty);
    });

    test('a product name does not bring an unrelated category', () {
      for (final q in ['pepper', 'pen', 'coke', 'wheat', 'onion', 'milk']) {
        expect(_names(q), isEmpty, reason: q);
      }
    });

    test('empty categories are not offered, the private one only when asked for', () {
      expect(_names('closed'), isEmpty);
      expect(_names('wellness'), ['Health and Wellness']);
      expect(_names('sexual'), ['Sexual Wellness']);
      expect([for (final b in matchGroceryCategories(_tree, 'health').first.below) b.name], ['Cold & Cough']);
    });

    test('a level that only repeats the one below is shown once', () {
      expect(_names('fruits').where((n) => n == 'Fruits' || n == 'Fresh Fruits').length, 1);
    });

    test('services: categories and the services inside them', () {
      const cats = [
        Category(id: 5, name: 'AC Service', slug: 'ac', subcategories: [Subcategory(id: 51, name: 'Gas refill', slug: 'gas-refill')]),
        Category(id: 18, name: 'Vegetables & Groceries', slug: 'vegetables_groceries'),
      ];
      expect(matchServiceCategories(cats, 'ac').single.route, '/categories/ac');
      final gas = matchServiceCategories(cats, 'gas').single;
      expect((gas.route, gas.trail), ('/categories/ac?sub=gas-refill', 'AC Service'));
      expect(matchServiceCategories(cats, 'vegetables'), isEmpty);
    });

    test('a brand shows the categories its products stand in', () {
      final found = categoriesOfProducts(_tree, [_d(111), _d(121), _d(999)], shown: [121]);
      expect(found.map((m) => (m.name, m.trail)), [('Shampoo', 'Beauty & Personal Care › Hair')]);
    });
  });

  group('levels on the results page', () {
    final soap = [_d(121), _d(21), _d(111)];

    test('different departments: level 1 first, then the levels inside', () {
      final top = resultLevels(_tree, soap);
      // Baby care holds only one answer, so it goes straight to it.
      expect(_labels(top), ['Beauty & Personal Care', 'Baby Soap']);
      final inside = levelChoices(top, 1);
      expect(_labels(inside.parents), ['Beauty & Personal Care']);
      expect(_labels(inside.options), ['Bathing Soaps', 'Shampoo']);
      final last = levelChoices(top, 121);
      expect(_labels(last.parents), ['Beauty & Personal Care']);
      expect(_labels(last.options), ['Bathing Soaps', 'Shampoo']); // the neighbours stay in reach
    });

    test('one department: its own levels at once', () {
      final top = resultLevels(_tree, [_d(41), _d(42)]);
      expect(_labels(top), ['Chips', 'Chocolates']);
      expect(commonCategory(_tree, [_d(41), _d(42)], null)!.name, 'Snacks and Drinks');
      expect(commonCategory(_tree, soap, null), isNull);
      expect(commonCategory(_tree, soap, 121)!.trail, 'Beauty & Personal Care › Bath & Body');
    });

    test('without the tree the names of the server are used', () {
      expect(_labels(resultLevels(const [], [_d(7, 'Chips'), _d(8, 'Cakes')])), ['Chips', 'Cakes']);
      expect(commonCategory(const [], [_d(7, 'Chips')], null), isNull);
    });
  });

  testWidgets('a category shows its levels and opens the one that is tapped', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CategoryMatchTile(
          match: matchGroceryCategories(_tree, 'hair').first,
          accent: Colors.green,
          showBelow: true,
          onOpen: (c) => opened.add(c.name),
        ),
      ),
    ));
    expect(find.text('in Beauty & Personal Care'), findsOneWidget);
    await tester.tap(find.text('Shampoo'));
    await tester.tap(find.text('Hair'));
    expect(opened, ['Shampoo', 'Hair']);
  });
}
