import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/app_logger.dart';
import '../../booking/domain/cart_notifier.dart' show isUserAuthenticatedProvider;
import 'catalog_models.dart';

/// Tells the server which grocery product a signed-in customer just opened, so a "still thinking about it?"
/// reminder can be sent later (like the big shopping apps). Best effort: never blocks or shows an error.
/// Guests are not tracked, and the same product is reported at most once every 10 minutes.
const int _marketplaceOffset = 800000000;
final Map<int, DateTime> _lastReported = {};

void reportProductView(WidgetRef ref, ServiceItem item) {
  final id = item.id;
  if (id <= _marketplaceOffset || id >= 900000000) return; // only seller-hub grocery products
  if (!ref.read(isUserAuthenticatedProvider)) return;
  final now = DateTime.now();
  final last = _lastReported[id];
  if (last != null && now.difference(last) < const Duration(minutes: 10)) return;
  _lastReported[id] = now;
  final image = (item.imageUrl ?? '').trim();
  final price = item.discountedPrice ?? item.price;
  () async {
    try {
      await ref.read(apiClientProvider).post(
        '/app/product-views/',
        data: {
          'seller_product_id': id - _marketplaceOffset,
          'title': item.title,
          'image_url': image.startsWith('https://') ? image : '',
          'price': price.toString(),
        },
        options: Options(sendTimeout: const Duration(seconds: 4), receiveTimeout: const Duration(seconds: 4), extra: {'skipRetry': true}),
      );
    } catch (e) {
      AppLogger.d('product_view', 'not reported: $e');
    }
  }();
}
