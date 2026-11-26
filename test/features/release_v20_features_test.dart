import 'package:calservices_customer/features/booking/domain/cart_notifier.dart';
import 'package:calservices_customer/features/booking/domain/marketplace_cart.dart';
import 'package:calservices_customer/features/catalog/data/marketplace_catalog_repository.dart';
import 'package:calservices_customer/features/catalog/domain/search_keywords.dart';
import 'package:calservices_customer/features/home/data/home_studio_repository.dart';
import 'package:calservices_customer/features/home/data/homepage_repository.dart';
import 'package:calservices_customer/features/orders/data/grocery_orders_repository.dart';
import 'package:calservices_customer/features/tracking/presentation/widgets/rider_glide.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

void main() {
  group('Promotional campaign offers', () {
    test('PromoOffer.listFrom parses active campaign and qualification progress', () {
      final offers = PromoOffer.listFrom({
        'has_active_campaign': true,
        'campaigns': [
          {
            'min_eligible_subtotal': '500.00',
            'eligible_subtotal': '350.00',
            'amount_needed': '150.00',
            'progress_percentage': 70,
            'is_qualified': false,
            'rejection_reasons': ['Add ₹150 more to unlock'],
            'campaign': {
              'id': 42,
              'promotional_price': '1.00',
              'product': {
                'id': 108,
                'title': '1kg Sugar',
                'pack_size': '1 kg',
                'image_url': '/media/sugar.png',
                'is_available': true,
              },
            },
          },
        ],
      });

      expect(offers, hasLength(1));
      final o = offers.first;
      expect(o.campaignId, 42);
      expect(o.productId, 108);
      expect(o.name, '1kg Sugar - 1 kg');
      expect(o.price, Decimal.parse('1.00'));
      expect(o.threshold, Decimal.parse('500.00'));
      expect(o.amountNeeded, Decimal.parse('150.00'));
      expect(o.progress, 70);
      expect(o.qualified, isFalse);
      expect(o.available, isTrue);
      expect(o.reason, isEmpty);
    });

    test('CartNotifier keeps promo item separate and serializes campaign_id', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      final regular = MarketplaceProduct.fromJson({'id': 108, 'title': '1kg Sugar', 'selling_price': '48.00'}).toServiceItem();
      final promo = MarketplaceProduct.fromJson({'id': 108, 'title': '1kg Sugar', 'selling_price': '1.00'}).toServiceItem();

      notifier.addService(regular);
      notifier.addPromoItem(promo, 42);

      final items = container.read(cartProvider);
      expect(items, hasLength(2));
      expect(items.where((i) => !i.isPromotional).single.quantity, 1);
      expect(items.where((i) => i.isPromotional).single.campaignId, 42);

      final entries = marketplaceCartEntries(items).map((e) => e.toJson()).toList();
      expect(entries, [
        {'seller_product_id': 108, 'quantity': 1},
        {'seller_product_id': 108, 'is_promotional': true, 'campaign_id': 42, 'quantity': 1},
      ]);

      notifier.removePromoItems();
      expect(container.read(cartProvider), hasLength(1));
    });
  });

  group('Scheduled banners and Home Studio sections', () {
    test('StudioPage.visibleAt filters expired slides and hides empty scheduled sections', () {
      final now = DateTime(2026, 11, 26, 12, 0);
      final page = StudioPage.fromJson({
        'page': 'grocery_home',
        'version': 3,
        'sections': [
          {
            'id': 'sec1',
            'template': 'hero_banner',
            'name': 'Hero',
            'slides': [
              {
                'id': 'expired',
                'image_url': 'https://sevo.co.in/a.jpg',
                'schedule': {'ends_at': now.subtract(const Duration(minutes: 5)).toIso8601String()},
              },
              {
                'id': 'live',
                'image_url': 'https://sevo.co.in/b.jpg',
                'schedule': {
                  'starts_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
                  'ends_at': now.add(const Duration(hours: 1)).toIso8601String(),
                },
              },
            ],
          },
          {
            'id': 'sec2',
            'template': 'hero_banner',
            'name': 'All Expired',
            'slides': [
              {
                'id': 'old',
                'image_url': 'https://sevo.co.in/c.jpg',
                'schedule': {'ends_at': now.subtract(const Duration(minutes: 1)).toIso8601String()},
              },
            ],
          },
        ],
      });

      final visible = page.visibleAt(now);
      expect(visible.sections, hasLength(1));
      expect(visible.sections.first.slides.map((s) => s.id), ['live']);
    });

    test('MobileMediaItem.isLiveAt honors startsAt and endsAt', () {
      final now = DateTime(2026, 11, 26, 12, 0);
      final active = MobileMediaItem(
        id: '1',
        imageUrl: 'https://sevo.co.in/1.jpg',
        startsAt: now.subtract(const Duration(minutes: 10)),
        endsAt: now.add(const Duration(minutes: 10)),
      );
      final upcoming = MobileMediaItem(
        id: '2',
        imageUrl: 'https://sevo.co.in/2.jpg',
        startsAt: now.add(const Duration(minutes: 5)),
      );
      expect(active.isLiveAt(now), isTrue);
      expect(upcoming.isLiveAt(now), isFalse);
      expect(upcoming.nextChangeAfter(now), upcoming.startsAt);
    });
  });

  group('RiderGlide interpolation', () {
    test('computes initial pose and movement heading cleanly', () {
      final glide = RiderGlide();
      addTearDown(glide.dispose);

      glide.update(const LatLng(12.7400, 77.8250));
      expect(glide.pose.value?.position, const LatLng(12.7400, 77.8250));

      // Move roughly north-east (> 4m)
      glide.update(const LatLng(12.7410, 77.8260));
      expect(glide.pose.value, isNotNull);
      expect(glide.pose.value!.heading, inInclusiveRange(0, 90));
    });
  });

  group('Multilingual and pack-size search', () {
    test('normalizeQuery keeps non-Latin scripts and strips symbols', () {
      expect(normalizeQuery('தக்காளி / fresh!'), 'தக்காளி fresh');
      expect(normalizeQuery('a/c repair'), 'ac repair');
    });

    test('entityMatchesQuery ignores pack size tokens when matching product name', () {
      const e = SearchEntity(type: 'product', entityId: 10, title: 'Idly Batter', subtitle: 'Fresh', packLabel: '500 g');
      expect(entityMatchesQuery(e, 'idly batter 1kg'), isTrue);
    });
  });
}
