import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../catalog/data/marketplace_catalog_repository.dart';
import '../../catalog/data/basket_models.dart' show MarketplaceBasket;
import '../../catalog/domain/catalog_models.dart';
import 'booking_models.dart';
import 'cart_notifier.dart';
import 'combo_key.dart';
import 'marketplace_cart.dart';

/// Server error codes meaning "what is in your cart no longer matches the shelf" (sold out, price changed, delisted).
const Set<String> kCartStaleCodes = {
  'INSUFFICIENT_STOCK',
  'PRICE_CHANGED',
  'PRODUCT_UNAVAILABLE',
  'ITEM_UNAVAILABLE',
  'CART_VALIDATION_FAILED',
};

/// The server refused the order because a combo offer in the cart has ended (its Seller Hub schedule is over): code
/// `BASKET_OFFER_ENDED`, or its message ("A combo offer ... has ended").
bool isComboEndedError(Object? error) {
  if (error is! ValidationError) return false;
  if ((error.code ?? '').toUpperCase() == 'BASKET_OFFER_ENDED') return true;
  return error.message.toLowerCase().contains('combo offer');
}

/// Removes from the cart every combo whose offer has ended. Asks the server about each combo in the cart (an ended
/// offer answers "not found"); a combo is kept when the answer is only a network problem. Returns how many were removed.
Future<int> removeEndedCombos(WidgetRef ref) async {
  final items = ref.read(cartProvider);
  final keys = <String>{for (final i in items) ?i.comboKey};
  if (keys.isEmpty) return 0;
  final repo = ref.read(marketplaceCatalogRepositoryProvider);
  final notifier = ref.read(cartProvider.notifier);
  var removed = 0;
  for (final key in keys) {
    final id = ComboKey.parse(key)?.basketId;
    if (id == null) continue;
    final r = await repo.getBasketDetail(id);
    if (r is Failure<MarketplaceBasket> && r.error is! NetworkError) {
      notifier.removeCombo(key);
      removed++;
    }
  }
  return removed;
}

bool isCartStaleError(Object? error) => error is ValidationError && kCartStaleCodes.contains((error.code ?? '').toUpperCase());

/// What a refreshed cart line becomes: the fresh product, or null to drop it (no longer sold / out of stock).
/// Pure, so the rule is testable: quantity never exceeds what is in stock now.
({ServiceItem service, int quantity})? refreshedLine(CartItem line, MarketplaceProduct? fresh) {
  if (fresh == null) return (service: line.service, quantity: line.quantity); // could not look it up: leave as is
  if (!fresh.inStock) return null;
  final service = fresh.toServiceItem();
  final cap = service.maxQuantity < 1 ? 1 : service.maxQuantity;
  return (service: service, quantity: line.quantity > cap ? cap : line.quantity);
}

/// Re-reads every single-product line of the cart from the Seller Hub (price, stock) and updates the cart to match.
/// Combo lines keep their bundle price. Returns how many lines changed or were removed.
Future<int> refreshMarketplaceCart(WidgetRef ref) async {
  final items = ref.read(cartProvider);
  final repo = ref.read(marketplaceCatalogRepositoryProvider);
  final singles = [for (final i in items) if (i.comboKey == null && !i.isPromotional && marketplaceProductIdOf(i) != null) i];
  final fetched = await Future.wait([
    for (final i in singles) repo.getProductDetail(marketplaceProductIdOf(i)!),
  ]);
  var changed = 0;
  final notifier = ref.read(cartProvider.notifier);
  for (var n = 0; n < singles.length; n++) {
    final line = singles[n];
    final fresh = switch (fetched[n]) {
      Success<MarketplaceProduct>(:final data) => data,
      _ => null,
    };
    final next = refreshedLine(line, fresh);
    if (next == null) {
      notifier.removeService(line.service.id);
      changed++;
    } else if (next.service.price != line.service.price ||
        next.service.discountedPrice != line.service.discountedPrice ||
        next.service.unit != line.service.unit ||
        next.quantity != line.quantity) {
      notifier.replaceLine(line.service.id, next.service, next.quantity);
      changed++;
    }
  }
  return changed;
}
