import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/response_normalizer.dart';
import '../../auth/domain/auth_notifier.dart' show authLoadingProvider, signedInUserIdProvider;
import 'prebooking_models.dart';
import '../domain/prebook_search.dart' show PreBookSearchAnswer;
import '../domain/prebooking_cart.dart';

/// What the review screen sends: the same body for a cash booking and for starting an online payment.
class PreBookRequest {
  const PreBookRequest({required this.address, required this.date, required this.slotId, required this.warehouseId, required this.lines});
  final String address;
  final DateTime date;
  final int slotId;
  final int? warehouseId;
  final List<({int sellerProductId, int quantity})> lines;

  Map<String, dynamic> toJson() {
    final d = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return {
      'delivery_address': address,
      'requested_delivery_date': d,
      'delivery_slot_id': slotId,
      if (warehouseId != null) 'warehouse_id': warehouseId,
      'items': [for (final l in lines) {'seller_product_id': l.sellerProductId, 'quantity': l.quantity}],
    };
  }
}

class PreBookingRepository {
  PreBookingRepository(this.api);
  final ApiClient api;

  ApiError _err(Object e) {
    if (e is ApiError) return e;
    if (e is DioException && e.error is ApiError) return e.error! as ApiError;
    return const NetworkError();
  }

  Future<Result<List<PreBookCategory>>> products() async {
    try {
      final r = await api.get('/orders/prebooking/products/');
      return ResponseNormalizer.extract(r, PreBookCategory.parseList);
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Which products of [products] answer a text typed in the page's search box.
  Future<Result<PreBookSearchAnswer>> search(String query) async {
    try {
      final r = await api.get('/orders/prebooking/search/', queryParameters: {'q': query});
      return ResponseNormalizer.extract(r, PreBookSearchAnswer.fromJson);
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  Future<Result<PreBookSlots>> slots({int? warehouseId}) async {
    try {
      final r = await api.get('/orders/prebooking/slots/', queryParameters: {if (warehouseId != null) 'warehouse_id': warehouseId});
      return ResponseNormalizer.extract(r, PreBookSlots.fromJson);
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  Future<Result<List<PreBooking>>> mine() async {
    try {
      final r = await api.get('/orders/prebooking/my/');
      return ResponseNormalizer.extract(r, (data) {
        final list = data is List ? data : const [];
        return [for (final m in list.whereType<Map>()) PreBooking.fromJson(Map<String, dynamic>.from(m))];
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Pay-on-delivery booking: created straight away.
  Future<Result<PreBooking>> createCash(PreBookRequest req) async {
    try {
      final r = await api.post('/orders/prebooking/', data: req.toJson());
      return ResponseNormalizer.extract(r, (data) => PreBooking.fromJson(Map<String, dynamic>.from(data as Map)));
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// The customer cancels a booking that is still pending the vendor's review. An online payment is refunded by the server.
  Future<Result<PreBooking>> cancel(int id, {String reason = ''}) async {
    try {
      final r = await api.post('/orders/prebooking/$id/cancel/', data: {if (reason.isNotEmpty) 'reason': reason});
      return ResponseNormalizer.extract(r, (data) => PreBooking.fromJson(Map<String, dynamic>.from(data as Map)));
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Online payment, step 1: the server checks the booking and opens a Razorpay order. No booking exists yet.
  Future<Result<PreBookPaymentIntent>> startOnline(PreBookRequest req) async {
    try {
      final r = await api.post('/orders/prebooking/payment/initiate/', data: req.toJson());
      return ResponseNormalizer.extract(r, (data) {
        final m = Map<String, dynamic>.from(data as Map);
        final paise = int.tryParse((m['amount_paise'] ?? '').toString()) ?? 0;
        return PreBookPaymentIntent(
          intentId: int.tryParse((m['intent_id'] ?? '').toString()) ?? 0,
          razorpayOrderId: (m['razorpay_order_id'] ?? m['order_id'] ?? '').toString(),
          keyId: (m['key_id'] ?? '').toString(),
          amountPaise: paise,
          amount: Decimal.tryParse((m['amount'] ?? '0').toString()) ?? Decimal.zero,
        );
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Online payment, step 2: the server checks the Razorpay signature and only then creates the booking.
  Future<Result<PreBooking>> verifyOnline({required int intentId, required String orderId, required String paymentId, required String signature}) async {
    try {
      final r = await api.post('/orders/prebooking/payment/verify/', data: {
        'intent_id': intentId,
        'razorpay_order_id': orderId,
        'razorpay_payment_id': paymentId,
        'razorpay_signature': signature,
      });
      return ResponseNormalizer.extract(r, (data) => PreBooking.fromJson(Map<String, dynamic>.from(data as Map)));
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }
}

final preBookingRepositoryProvider = Provider<PreBookingRepository>((ref) => PreBookingRepository(ref.watch(apiClientProvider)));

/// Is anything open for pre-order? Null until the list was read once. The bottom bar's Pre-order button hides on false.
/// Set by [preBookProductsProvider], so the bar never has to load (or keep alive) the product list itself.
final preOrderOpenProvider = StateProvider<bool?>((ref) => null);

/// Everything the admin made pre-bookable, grouped by category. Empty (never an error) when the feature is off.
final preBookProductsProvider = FutureProvider.autoDispose<List<PreBookCategory>>((ref) async {
  final link = ref.keepAlive();
  final result = await ref.watch(preBookingRepositoryProvider).products();
  switch (result) {
    case Success(:final data):
      Future<void>.delayed(const Duration(minutes: 3), link.close);
      // Keep the Pre Booking basket honest: products the admin removed leave it, changed prices are refreshed.
      Future<void>.microtask(() {
        try {
          ref.read(preOrderOpenProvider.notifier).state = data.any((c) => c.products.isNotEmpty);
          final message = ref.read(preBookCartProvider.notifier).reconcile(data).message;
          if (message != null) ref.read(preBookSyncNoticeProvider.notifier).state = message;
        } catch (_) {} // the provider may already be gone; the basket is then simply left as it was
      });
      debugPrint('[PreBook] products: ${data.length} categories, ids=${[for (final c in data) ...c.products.map((p) => p.sellerProductId)]}');
      return data;
    case Failure(:final error):
      debugPrint('[PreBook] products failed: ${error.message}');
      link.close();
      return const <PreBookCategory>[];
  }
});

/// The customer's own Pre Bookings, newest first.
final myPreBookingsProvider = FutureProvider.autoDispose<List<PreBooking>>((ref) async {
  // Asked again when somebody signs in; a refusal from before the login is not kept.
  final signedIn = ref.watch(signedInUserIdProvider) != null;
  if (ref.watch(authLoadingProvider)) return Completer<List<PreBooking>>().future;
  if (!signedIn) return const <PreBooking>[];
  final result = await ref.watch(preBookingRepositoryProvider).mine();
  switch (result) {
    case Success(:final data):
      return data;
    case Failure(:final error):
      throw error;
  }
});

/// Order numbers of delivery orders that came from a Pre Booking. Those orders carry a "PRE-BOOKED" tag, and their
/// Pre Booking is not listed a second time next to them.
final preBookedOrderNumbersProvider = Provider<Set<String>>((ref) {
  final list = ref.watch(myPreBookingsProvider).valueOrNull ?? const <PreBooking>[];
  return {for (final b in list) if ((b.fulfilledOrderNumber ?? '').isNotEmpty) b.fulfilledOrderNumber!};
});

/// The number the customer knows a pre-booked delivery order by: the Pre Booking number (PBK...), the same one the
/// vendor sees. The delivery order's own MKT... number is only used behind the scenes.
final preBookNumberByOrderProvider = Provider<Map<String, String>>((ref) {
  final list = ref.watch(myPreBookingsProvider).valueOrNull ?? const <PreBooking>[];
  return {for (final b in list) if ((b.fulfilledOrderNumber ?? '').isNotEmpty) b.fulfilledOrderNumber!: b.orderNumber};
});

/// The admin's Pre Booking entry for a Seller Hub product (by its product id), or null when it cannot be pre-booked.
/// Drives the "Pre-order" button on sold-out product cards.
final preBookProductProvider = Provider.autoDispose.family<PreBookProduct?, int>((ref, sellerProductId) {
  final cats = ref.watch(preBookProductsProvider).valueOrNull ?? const <PreBookCategory>[];
  for (final c in cats) {
    for (final p in c.products) {
      if (p.sellerProductId == sellerProductId) return p;
    }
  }
  return null;
});

/// Is this Seller Hub product (by its product id) on the Pre Booking list? Drives the "Pre-book" button on a sold-out
/// product page.
final isPreBookableProvider = Provider.autoDispose.family<bool, int>((ref, sellerProductId) {
  final cats = ref.watch(preBookProductsProvider).valueOrNull ?? const <PreBookCategory>[];
  return cats.any((c) => c.products.any((p) => p.sellerProductId == sellerProductId));
});
