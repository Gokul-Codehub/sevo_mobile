import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/app_logger.dart';
import '../../booking/domain/cart_notifier.dart' show isUserAuthenticatedProvider;

/// An offer the customer was sent and can still use.
class CustomerOffer {
  const CustomerOffer({
    required this.id,
    required this.campaignId,
    required this.title,
    required this.body,
    required this.route,
    this.imageUrl,
    this.couponCode = '',
    this.endsAt,
    this.sentAt,
    this.opened = false,
  });

  final int id;
  final int campaignId;
  final String title;
  final String body;
  final String route;
  final String? imageUrl;
  final String couponCode;
  final DateTime? endsAt;
  final DateTime? sentAt;
  final bool opened;

  static CustomerOffer? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], title = '${raw['title'] ?? ''}'.trim();
    if (id is! int || title.isEmpty) return null;
    final image = '${raw['image_url'] ?? ''}';
    return CustomerOffer(
      id: id,
      campaignId: raw['campaign_id'] is int ? raw['campaign_id'] as int : 0,
      title: title,
      body: '${raw['body'] ?? ''}'.trim(),
      route: '${raw['route'] ?? ''}'.trim(),
      imageUrl: image.startsWith('https://') ? image : null,
      couponCode: '${raw['coupon_code'] ?? ''}'.trim(),
      endsAt: DateTime.tryParse('${raw['ends_at'] ?? ''}')?.toLocal(),
      sentAt: DateTime.tryParse('${raw['sent_at'] ?? ''}')?.toLocal(),
      opened: raw['opened'] == true,
    );
  }
}

/// What the customer chose about offers. The languages and subjects come from the server.
class OfferPreferences {
  const OfferPreferences({
    required this.language,
    required this.mutedTopics,
    required this.fewer,
    required this.cartReminders,
    required this.priceAlerts,
    required this.languages,
    required this.topics,
  });

  final String language; // '' = the language of the phone
  final Set<String> mutedTopics;
  final bool fewer;
  final bool cartReminders;
  final bool priceAlerts;
  final List<({String code, String name})> languages;
  final List<({String key, String name})> topics;

  static OfferPreferences? tryParse(Object? raw) {
    if (raw is! Map) return null;
    List<Object?> list(String key) => raw[key] is List ? raw[key] as List : const [];
    return OfferPreferences(
      language: '${raw['language'] ?? ''}',
      mutedTopics: {for (final t in list('muted_topics')) '$t'},
      fewer: raw['frequency'] == 'less',
      cartReminders: raw['cart_reminders'] != false,
      priceAlerts: raw['stock_price_alerts'] != false,
      languages: [for (final l in list('languages')) if (l is Map) (code: '${l['code'] ?? ''}', name: '${l['name'] ?? ''}')],
      topics: [for (final t in list('topics')) if (t is Map) (key: '${t['key'] ?? ''}', name: '${t['name'] ?? ''}')],
    );
  }
}

class OffersRepository {
  OffersRepository(this.api);
  final ApiClient api;

  static Object? _data(Object? body) => body is Map ? body['data'] : null;

  Future<List<CustomerOffer>> offers() async {
    final data = _data((await api.get('/app/offers/')).data);
    return [for (final o in data is List ? data : const <Object?>[]) ?CustomerOffer.tryParse(o)];
  }

  Future<OfferPreferences?> preferences() async => OfferPreferences.tryParse(_data((await api.get('/app/offer-preferences/')).data));

  /// Saves [changes] and returns all choices as the server now has them; null when it did not work.
  Future<OfferPreferences?> save(Map<String, Object> changes) async {
    try {
      return OfferPreferences.tryParse(_data((await api.patch('/app/offer-preferences/', data: changes)).data));
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'offers_repository save $e');
      return null;
    }
  }
}

final offersRepositoryProvider = Provider<OffersRepository>((ref) => OffersRepository(ref.watch(apiClientProvider)));

/// Offers for the notifications page. Signed out, or on any problem: simply none.
final customerOffersProvider = FutureProvider.autoDispose<List<CustomerOffer>>((ref) async {
  if (!ref.watch(isUserAuthenticatedProvider)) return const [];
  try {
    return await ref.watch(offersRepositoryProvider).offers();
  } catch (e) {
    AppLogger.d('[SWALLOWED]', 'customer offers $e');
    return const [];
  }
});

final offerPreferencesProvider = FutureProvider.autoDispose<OfferPreferences?>((ref) => ref.watch(offersRepositoryProvider).preferences());
