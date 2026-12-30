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

  /// Takes out what was just pre-ordered (seller product id -> quantity). Anything added meanwhile stays.
  void removePurchased(Map<int, int> bought) {
    state = {
      for (final e in state.entries)
        if (e.value.quantity > (bought[e.key] ?? 0)) e.key: PreBookLine(e.value.product, e.value.quantity - (bought[e.key] ?? 0)),
    };
  }

  /// Brings the basket in line with the admin's CURRENT Pre Booking list: a product the admin took off the list is
  /// dropped, and a changed price / name / pack size replaces the old one, so the customer never books something that
  /// is no longer offered or at yesterday's price. Quantities are kept. An empty list (feature off, or the request
  /// failed) changes nothing. Returns what happened, so the customer can be told (see [preBookSyncNoticeProvider]).
  PreBookSyncResult reconcile(List<PreBookCategory> categories) {
    if (categories.isEmpty || state.isEmpty) return const PreBookSyncResult();
    final fresh = {for (final c in categories) for (final p in c.products) p.sellerProductId: p};
    final next = <int, PreBookLine>{};
    final removed = <String>[];
    final repriced = <String>[];
    var relabelled = false;
    for (final e in state.entries) {
      final now = fresh[e.key];
      if (now == null) {
        removed.add(e.value.product.title);
        continue;
      }
      final old = e.value.product;
      if (now.price != old.price) repriced.add(now.title);
      if (now.title != old.title || now.sizeText != old.sizeText) relabelled = true;
      next[e.key] = PreBookLine(now, e.value.quantity);
    }
    if (removed.isNotEmpty || repriced.isNotEmpty || relabelled) state = next;
    return PreBookSyncResult(removed: removed, repriced: repriced);
  }
}

/// What [PreBookCartNotifier.reconcile] changed.
class PreBookSyncResult {
  const PreBookSyncResult({this.removed = const [], this.repriced = const []});
  final List<String> removed;
  final List<String> repriced;
  bool get changed => removed.isNotEmpty || repriced.isNotEmpty;

  /// What to tell the customer; null when nothing they would notice has changed.
  String? get message {
    if (!changed) return null;
    return [
      if (removed.isNotEmpty) '${removed.join(', ')} ${removed.length == 1 ? 'is' : 'are'} no longer available to pre-order and left your basket.',
      if (repriced.isNotEmpty) 'Updated price: ${repriced.join(', ')}.',
    ].join(' ');
  }
}

/// A basket change the customer has not been told about yet. Set after a sync, cleared once it has been shown.
final preBookSyncNoticeProvider = StateProvider<String?>((ref) => null);

final preBookCartProvider = StateNotifierProvider<PreBookCartNotifier, Map<int, PreBookLine>>((ref) => PreBookCartNotifier());

final preBookCartCountProvider = Provider<int>((ref) => ref.watch(preBookCartProvider).values.fold<int>(0, (s, l) => s + l.quantity));

final preBookCartTotalProvider = Provider<Decimal>(
  (ref) => ref.watch(preBookCartProvider).values.fold<Decimal>(Decimal.zero, (s, l) => s + l.lineTotal),
);
