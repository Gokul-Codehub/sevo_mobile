import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/prebooking_models.dart';

class PreBookLine {
  const PreBookLine(this.product, this.quantity);
  final PreBookProduct product;
  final int quantity;

  Decimal get lineTotal => (product.price ?? Decimal.zero) * Decimal.fromInt(quantity);
}

/// The Pre Booking basket. Kept apart from the grocery cart on purpose: its items and prices come only from the
/// admin's Pre Booking list, and it is ordered through its own endpoints.
class PreBookCartNotifier extends StateNotifier<Map<int, PreBookLine>> {
  PreBookCartNotifier() : super(const {});

  static const int maxPerItem = 99;

  int quantityOf(int sellerProductId) => state[sellerProductId]?.quantity ?? 0;

  void setQuantity(PreBookProduct product, int quantity) {
    final next = Map<int, PreBookLine>.from(state);
    if (quantity <= 0) {
      next.remove(product.sellerProductId);
    } else {
      next[product.sellerProductId] = PreBookLine(product, quantity > maxPerItem ? maxPerItem : quantity);
    }
    state = next;
  }

  void increment(PreBookProduct p) => setQuantity(p, quantityOf(p.sellerProductId) + 1);
  void decrement(PreBookProduct p) => setQuantity(p, quantityOf(p.sellerProductId) - 1);
  void clear() => state = const {};
}

final preBookCartProvider = StateNotifierProvider<PreBookCartNotifier, Map<int, PreBookLine>>((ref) => PreBookCartNotifier());

final preBookCartCountProvider = Provider<int>((ref) => ref.watch(preBookCartProvider).values.fold<int>(0, (s, l) => s + l.quantity));

final preBookCartTotalProvider = Provider<Decimal>(
  (ref) => ref.watch(preBookCartProvider).values.fold<Decimal>(Decimal.zero, (s, l) => s + l.lineTotal),
);
