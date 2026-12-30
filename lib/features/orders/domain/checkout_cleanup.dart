import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../core/utils/app_logger.dart';
import '../../auth/domain/auth_notifier.dart' show currentUserProvider;
import '../../booking/domain/booking_models.dart';
import '../../booking/domain/cart_notifier.dart';
import '../../booking/domain/marketplace_cart.dart';
import '../../prebooking/data/prebooking_models.dart';
import '../../prebooking/data/prebooking_repository.dart';
import '../../prebooking/domain/prebooking_cart.dart';
import '../data/grocery_orders_repository.dart';

enum CheckoutKind { grocery, preOrder }

/// A checkout that was started and of which the app does not know yet whether it became an order.
class PendingCheckout {
  const PendingCheckout({
    required this.id,
    required this.kind,
    required this.userId,
    required this.startedAt,
    required this.expiresAt,
    required this.products,
    this.combos = const {},
    this.known,
  });

  final String id;
  final CheckoutKind kind;
  final String userId;
  final DateTime startedAt;
  final DateTime expiresAt;

  /// Seller product id -> quantity in the cart (0 for one that is only there as a campaign offer).
  final Map<int, int> products;

  /// Keys of the combo offers in the cart.
  final Set<String> combos;

  /// Order numbers the customer already had; null when the app did not have that list.
  final Set<String>? known;

  PendingCheckout until(DateTime end) => PendingCheckout(
      id: id, kind: kind, userId: userId, startedAt: startedAt, expiresAt: end, products: products, combos: combos, known: known);

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'user': userId,
        'started': startedAt.millisecondsSinceEpoch,
        'expires': expiresAt.millisecondsSinceEpoch,
        'products': {for (final e in products.entries) '${e.key}': e.value},
        'combos': combos.toList(),
        if (known != null) 'known': known!.toList(),
      };

  static PendingCheckout? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = CheckoutKind.values.where((k) => k.name == raw['kind']).firstOrNull;
    final started = int.tryParse('${raw['started']}');
    final expires = int.tryParse('${raw['expires']}');
    if (kind == null || started == null || expires == null || raw['products'] is! Map) return null;
    return PendingCheckout(
      id: '${raw['id']}',
      kind: kind,
      userId: '${raw['user']}',
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires),
      products: {
        for (final e in (raw['products'] as Map).entries)
          if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): int.tryParse('${e.value}') ?? 0,
      },
      combos: {for (final c in (raw['combos'] is List ? raw['combos'] as List : const [])) '$c'},
      known: raw['known'] is List ? {for (final n in raw['known'] as List) '$n'} : null,
    );
  }

  /// Is an order with this number, time and content the one this checkout was for?
  bool becameOrder({required String number, required DateTime? createdAt, required Set<int> orderProducts, bool hasCombo = false}) {
    if (createdAt == null || (known?.contains(number) ?? false)) return false;
    // The phone's clock and the server's differ a little; with the earlier orders known the margin can be generous.
    final margin = known == null ? const Duration(minutes: 2) : const Duration(hours: 1);
    if (createdAt.isBefore(startedAt.subtract(margin))) return false;
    return orderProducts.any(products.containsKey) || (hasCombo && combos.isNotEmpty);
  }
}

/// Bought products leave the cart, whatever happens to the screen, the app or the connection while the customer pays.
///
/// Before a checkout starts, what is being bought is written down on the phone. When the answer arrives the cart is
/// emptied at once and the note is thrown away. When no clear answer came (the app was closed during a UPI payment, the
/// bank confirmed late, the connection dropped) the note stays, and [check] looks in the customer's orders until the
/// order shows up, then takes exactly those products out of the cart. What was added since stays.
class CheckoutCleanup {
  CheckoutCleanup(this._ref);

  final Ref _ref;

  /// As long as the server itself goes on looking for a paid order.
  static const _keep = Duration(hours: 48);

  /// The customer closed the payment screen. Normally nothing was paid, but a UPI app may still have finished.
  static const _keepCancelled = Duration(minutes: 30);

  List<PendingCheckout>? _open;
  bool _checking = false;

  String? get _userId {
    final user = _ref.read(currentUserProvider);
    return user == null || user.isGuest ? null : '${user.id}';
  }

  Future<List<PendingCheckout>> _load() async {
    final have = _open;
    if (have != null) return have;
    var saved = const <PendingCheckout>[];
    try {
      final raw = await _ref.read(secureStorageProvider).getPendingCheckoutsJson();
      final list = raw == null || raw.isEmpty ? const [] : jsonDecode(raw);
      saved = [for (final m in (list is List ? list : const [])) ?PendingCheckout.tryParse(m)];
    } catch (e) {
      AppLogger.d('[Checkout]', 'pending checkouts not read: $e');
    }
    return _open ??= saved;
  }

  Future<void> _save(List<PendingCheckout> list) async {
    _open = list;
    try {
      await _ref
          .read(secureStorageProvider)
          .setPendingCheckoutsJson(list.isEmpty ? null : jsonEncode([for (final p in list) p.toJson()]))
          .timeout(const Duration(seconds: 1));
    } catch (e) {
      AppLogger.d('[Checkout]', 'pending checkouts not saved: $e'); // it still works while the app stays open
    }
  }

  Future<String> _begin(CheckoutKind kind, Map<int, int> products, Set<String> combos, Set<String>? known) async {
    final now = DateTime.now();
    final note = PendingCheckout(
      id: '${kind.name}-${now.microsecondsSinceEpoch}',
      kind: kind,
      userId: _userId ?? '',
      startedAt: now,
      expiresAt: now.add(_keep),
      products: products,
      combos: combos,
      known: known,
    );
    final all = [...await _load(), note];
    await _save(all.length > 6 ? all.sublist(all.length - 6) : all);
    return note.id;
  }

  /// Call right before the order or payment is sent. Returns the note's id for [notPlaced] / [cancelled].
  Future<String> beginGrocery(List<CartItem> items) {
    final products = <int, int>{};
    final combos = <String>{};
    for (final i in items) {
      final id = marketplaceProductIdOf(i);
      if (id == null) continue;
      if (i.comboKey != null) {
        combos.add(i.comboKey!);
      } else {
        products[id] = (products[id] ?? 0) + (i.isPromotional ? 0 : i.quantity);
      }
    }
    final known = _ref.read(groceryOrdersProvider).valueOrNull;
    return _begin(CheckoutKind.grocery, products, combos, known == null ? null : {for (final o in known) o.orderNumber});
  }

  Future<String> beginPreOrder(Map<int, int> products) {
    final known = _ref.read(myPreBookingsProvider).valueOrNull;
    return _begin(CheckoutKind.preOrder, products, const {}, known == null ? null : {for (final o in known) o.orderNumber});
  }

  /// The order is placed and its products have left the cart: nothing to look for any more.
  Future<void> done(CheckoutKind kind) async => _save([for (final p in await _load()) if (p.kind != kind) p]);

  /// The server refused the order; there is no payment that could still become one.
  Future<void> notPlaced(String id) async => _save([for (final p in await _load()) if (p.id != id) p]);

  Future<void> cancelled(String id) async {
    final end = DateTime.now().add(_keepCancelled);
    await _save([for (final p in await _load()) p.id == id ? p.until(end) : p]);
  }

  /// Did an open checkout become an order after all? Costs nothing when there is none. Never throws.
  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      final now = DateTime.now();
      final user = _userId;
      final all = await _load();
      final alive = [for (final p in all) if (p.expiresAt.isAfter(now)) p];
      if (alive.length != all.length) await _save(alive);
      final mine = [for (final p in alive) if (p.userId == user) p];
      if (user == null || mine.isEmpty) return;

      final cart = _ref.read(cartProvider.notifier);
      await cart.loaded; // right after a start the saved cart is still being read
      final grocery = [for (final p in mine) if (p.kind == CheckoutKind.grocery) p];
      final preOrder = [for (final p in mine) if (p.kind == CheckoutKind.preOrder) p];
      final placed = <String>{};

      if (grocery.isNotEmpty) {
        final r = await _ref.read(groceryOrdersRepositoryProvider).myOrders();
        if (r is Success<List<GroceryOrder>>) {
          for (final p in grocery) {
            final hit = r.data.any((o) =>
                o.stage != OrderStage.cancelled &&
                p.becameOrder(
                  number: o.orderNumber,
                  createdAt: o.createdAt,
                  orderProducts: {for (final l in o.items) ?l.productId},
                  hasCombo: o.items.any((l) => l.basketId != null),
                ));
            if (!hit) continue;
            cart.removePurchased(p.products, p.combos);
            placed.add(p.id);
          }
          if (grocery.any((p) => placed.contains(p.id))) _ref.invalidate(groceryOrdersProvider);
        }
      }
      if (preOrder.isNotEmpty) {
        final r = await _ref.read(preBookingRepositoryProvider).mine();
        if (r is Success<List<PreBooking>>) {
          for (final p in preOrder) {
            final hit = r.data.any((o) =>
                !o.isCancelled &&
                p.becameOrder(number: o.orderNumber, createdAt: o.createdAt, orderProducts: {for (final l in o.items) ?l.sellerProductId}));
            if (!hit) continue;
            _ref.read(preBookCartProvider.notifier).removePurchased(p.products);
            placed.add(p.id);
          }
          if (preOrder.any((p) => placed.contains(p.id))) _ref.invalidate(myPreBookingsProvider);
        }
      }
      if (placed.isNotEmpty) await _save([for (final p in await _load()) if (!placed.contains(p.id)) p]);
    } catch (e) {
      AppLogger.d('[Checkout]', 'check failed, will try again: $e');
    } finally {
      _checking = false;
    }
  }
}

final checkoutCleanupProvider = Provider<CheckoutCleanup>(CheckoutCleanup.new);
