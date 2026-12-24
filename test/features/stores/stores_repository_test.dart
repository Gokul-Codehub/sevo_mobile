import 'dart:ui' show Color;

import 'package:calservices_customer/features/home/data/home_studio_repository.dart';
import 'package:calservices_customer/features/stores/data/stores_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StoreInfo.fromJson', () {
    test('reads the optional tab badge; none by default', () {
      final withBadge = StoreInfo.fromJson({'slug': 'xmas', 'name': 'Christmas', 'badge_text': ' New ', 'badge_color': '#E53935'});
      expect(withBadge.badgeText, 'New');
      expect(withBadge.badgeColor, const Color(0xFFE53935));
      final plain = StoreInfo.fromJson({'slug': 'a', 'name': 'A'});
      expect(plain.badgeText, '');
      expect(plain.badgeColor, isNull);
      expect(StoreInfo.fromJson({'slug': 'a', 'name': 'A', 'badge_color': 'red'}).badgeColor, isNull);
    });

    test('reads identity, tint and live categories', () {
      final s = StoreInfo.fromJson({
        'slug': 'pooja',
        'name': 'Pooja Store',
        'icon_url': 'https://x/i.png',
        'tint': '#FFE0B2',
        'has_page': true,
        'categories': [
          {'id': '7', 'name': 'Pooja Items', 'slug': 'pooja-items', 'image': 'https://x/c.png'},
          {'id': '', 'name': 'dropped'},
        ],
      });
      expect(s.pageKey, 'store_pooja');
      expect(s.tint, const Color(0xFFFFE0B2));
      expect(s.hasPage, isTrue);
      expect(s.categories.map((c) => c.id), ['7']);
      expect(s.categories.single.intId, 7);
    });

    test('a bad tint or missing fields never throws', () {
      final s = StoreInfo.fromJson({'slug': 'a', 'name': 'A', 'tint': 'red'});
      expect(s.tint, const Color(0xFFE8F5E9));
      expect(s.hasPage, isFalse);
      expect(s.categories, isEmpty);
    });
  });

  test('store pages count as grocery pages; services home does not', () {
    expect(isGroceryPageKey('grocery_home'), isTrue);
    expect(isGroceryPageKey('store_pooja'), isTrue);
    expect(isGroceryPageKey('services_home'), isFalse);
  });

  group('store tabs on Home', () {
    ProviderContainer container(List<StoreInfo> stores) => ProviderContainer(overrides: [
          storesProvider.overrideWith((ref) async => stores),
        ]);

    const pooja = StoreInfo(slug: 'pooja', name: 'Pooja Store');
    const gift = StoreInfo(slug: 'gift', name: 'Gift Store');

    test('"All" is the default: no store is active', () async {
      final c = container([pooja, gift]);
      addTearDown(c.dispose);
      await c.read(storesProvider.future);
      expect(c.read(selectedStoreSlugProvider), isNull);
      expect(c.read(activeStoreProvider), isNull);
    });

    test('picking a tab makes that store active', () async {
      final c = container([pooja, gift]);
      addTearDown(c.dispose);
      await c.read(storesProvider.future);
      c.read(selectedStoreSlugProvider.notifier).state = 'gift';
      expect(c.read(activeStoreProvider)?.slug, 'gift');
      c.read(selectedStoreSlugProvider.notifier).state = null;
      expect(c.read(activeStoreProvider), isNull);
    });

    test('a store that is no longer offered falls back to "All"', () async {
      final c = container([pooja]);
      addTearDown(c.dispose);
      await c.read(storesProvider.future);
      c.read(selectedStoreSlugProvider.notifier).state = 'gift';
      expect(c.read(activeStoreProvider), isNull);
    });
  });
}
