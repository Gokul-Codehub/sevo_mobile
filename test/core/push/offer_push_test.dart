import 'dart:convert';

import 'package:calservices_customer/core/push/offer_push.dart';
import 'package:calservices_customer/features/notifications/data/offers_repository.dart';
import 'package:calservices_customer/features/notifications/presentation/widgets/offer_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, String> _data({int slides = 0, Map<String, String> more = const {}}) => {
      'title': 'Fresh fruits',
      'body': 'Apple @ ₹120',
      'route': '/offers',
      'image_url': 'https://x/banner.jpg',
      'event_key': 'promo_campaign_7_r1',
      'campaign_id': '7',
      'recipient_id': '42',
      if (slides > 0)
        'slides': jsonEncode([for (var i = 1; i <= slides; i++) {'image': 'https://x/$i.jpg', 'text': 'Item $i', 'route': '/products/seller-hub-$i'}]),
      ...more,
    };

void main() {
  test('a plain offer: text, picture and link', () {
    final o = OfferPush.fromData(_data())!;
    expect((o.title, o.caption, o.route, o.imageUrl), ('Fresh fruits', 'Apple @ ₹120', '/offers', 'https://x/banner.jpg'));
    expect(o.buttons, isEmpty);
    expect(o.showCountdown, isFalse);
    expect(OfferPush.fromData({'body': 'no title'}), isNull);
    expect(OfferPush.fromData(_data(more: {'image_url': 'http://x/a.jpg'}))!.imageUrl, isNull); // https only
  });

  test('the payload carries everything, so a tap on a closed app still works', () {
    final o = OfferPush.fromPayload(OfferPush.fromData(_data(slides: 3))!.next().payload)!;
    expect((o.slide, o.campaignId, o.recipientId, o.title), (1, 7, 42, 'Fresh fruits'));
    for (final other in [null, '', '/bookings/3', 'web:0|/x', 'offer:not json', 'offer:{}', 'offer:{"d":{}}']) {
      expect(OfferPush.fromPayload(other), isNull, reason: '$other');
    }
  });

  test('carousel goes round; the tap opens the product on show; one card only', () {
    var o = OfferPush.fromData(_data(slides: 3))!;
    final id = o.notificationId;
    expect((o.imageUrl, o.caption, o.route), ('https://x/1.jpg', 'Item 1', '/products/seller-hub-1'));
    o = o.next();
    expect(o.route, '/products/seller-hub-2');
    o = o.next().next();
    expect((o.slide, o.notificationId), (0, id));
    expect(OfferPush.fromData(_data(slides: 1))!.route, '/offers'); // one picture is no carousel
  });

  test('card numbers never meet those of the live tracking cards', () {
    for (final id in ['1', '89999999', '90000001', '2147483647']) {
      final n = OfferPush.fromData(_data(more: {'recipient_id': id}))!.notificationId;
      expect(n, inInclusiveRange(500000000, 589999999));
    }
  });

  test('buttons: at most two, broken ones left out, matched to the tap', () {
    final o = OfferPush.fromData(_data(more: {
      'buttons': jsonEncode([
        {'label': 'Add to cart', 'action': 'add_to_cart', 'product_id': 9},
        {'label': '', 'action': 'open'},
        {'label': 'x', 'action': 'delete_everything'},
        {'label': 'Later', 'action': 'remind'},
        {'label': 'Third', 'action': 'open', 'route': '/cart'},
      ]),
    }))!;
    expect([for (final b in o.buttons) b.label], ['Add to cart', 'Later']);
    expect(o.buttonFor('b0')!.productId, 9);
    expect(o.buttonFor('b1')!.action, 'remind');
    for (final a in [null, 'b2', 'b', 'next', 'bx']) {
      expect(o.buttonFor(a), isNull, reason: '$a');
    }
    expect(OfferPush.fromData(_data(more: {'buttons': 'broken', 'slides': '{}'}))!.buttons, isEmpty);
  });

  test('countdown and the end of the sale', () {
    final end = DateTime(2027, 1, 14, 20);
    final o = OfferPush.fromData(_data(more: {'ends_at': '${end.millisecondsSinceEpoch}', 'countdown': '1'}))!;
    expect((o.showCountdown, o.ended(end.subtract(const Duration(minutes: 1))), o.ended(end)), (true, false, true));
    expect(OfferPush.fromData(_data(more: {'countdown': '1'}))!.showCountdown, isFalse);
  });

  test('test sends and service notices are told apart', () {
    expect(OfferPush.fromData(_data(more: {'recipient_id': '0'}))!.isTest, isTrue);
    expect(OfferPush.fromData(_data(more: {'event_key': 'app_notice_3_r1'}))!.isNotice, isTrue);
  });

  group('offers list', () {
    test('reads the server rows and skips broken ones', () {
      final o = CustomerOffer.tryParse({'id': 5, 'campaign_id': 7, 'title': 'Deal', 'body': null, 'image_url': null, 'route': '/offers', 'coupon_code': 'VEG20', 'ends_at': '2027-01-14T12:00:00+05:30'})!;
      expect((o.id, o.body, o.imageUrl, o.couponCode, o.endsAt!.toUtc()), (5, '', null, 'VEG20', DateTime.utc(2027, 1, 14, 6, 30)));
      expect(CustomerOffer.tryParse({'id': 'x', 'title': 'Deal'}), isNull);
      expect(CustomerOffer.tryParse('x'), isNull);
    });

    test('time left in plain words', () {
      final now = DateTime(2027, 1, 1, 12);
      expect(offerEndsText(null, now), '');
      expect(offerEndsText(now.add(const Duration(minutes: 20)), now), 'Ends in 20 min');
      expect(offerEndsText(now.add(const Duration(hours: 5)), now), 'Ends in 5 h');
      expect(offerEndsText(now.add(const Duration(days: 1, hours: 2)), now), 'Ends in 1 day');
      expect(offerEndsText(now.subtract(const Duration(hours: 1)), now), 'Ended');
    });

    test('the customer choices come from the server', () {
      final p = OfferPreferences.tryParse({'language': 'ta', 'muted_topics': ['services'], 'frequency': 'less', 'cart_reminders': false,
        'languages': [{'code': '', 'name': 'Language of my phone'}, {'code': 'ta', 'name': 'Tamil'}], 'topics': [{'key': 'services', 'name': 'Home services'}]})!;
      expect((p.language, p.fewer, p.cartReminders, p.priceAlerts, p.languages.length, p.topics.first.key), ('ta', true, false, true, 2, 'services'));
      expect(OfferPreferences.tryParse(null), isNull);
    });

    testWidgets('card shows the offer and opens it', (tester) async {
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OfferCard(offer: const CustomerOffer(id: 1, campaignId: 2, title: 'Fresh fruits', body: 'Apple', route: '/offers', couponCode: 'VEG20'), onTap: () => taps++),
        ),
      ));
      expect(find.text('Fresh fruits'), findsOneWidget);
      expect(find.text('VEG20'), findsOneWidget);
      await tester.tap(find.text('Fresh fruits'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });
  });
}
