import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/app_toast.dart';
import '../../../shared/widgets/cart_fly.dart' show flyToPoint, preBookLanded;
import '../../booking/domain/cart_notifier.dart';
import '../../booking/domain/marketplace_cart.dart';
import '../../booking/presentation/screens/cart_host_screen.dart' show cartTabProvider;
import '../../catalog/data/marketplace_catalog_repository.dart';
import '../data/prebooking_models.dart';
import '../data/prebooking_repository.dart';
import '../domain/prebooking_cart.dart';

const Color _green = Color(0xFF157038);

/// A grocery cart line that is out of stock (or short) AND can be pre-booked.
class _Issue {
  _Issue(this.itemId, this.title, this.wanted, this.available, this.product, this.imageUrl);
  final String? imageUrl;
  final int itemId;
  final String title;
  final int wanted;
  final int available; // 0 = sold out
  final PreBookProduct product;
}

/// Seller products already offered the rescue this session, so the sheet is not shown over and over.
final Set<int> _offered = <int>{};

/// Looks at the grocery cart; if something is out of stock but can be pre-booked, asks the customer what to do.
/// Returns true when nothing is left unresolved (so checkout may continue), false when the customer chose "Not now".
/// [force] ignores the once-per-session memory (used at checkout, where the items must be resolved).
Future<bool> offerPreBookForOutOfStock(BuildContext context, WidgetRef ref, {bool force = false}) async {
  final cats = ref.read(preBookProductsProvider).valueOrNull ?? const <PreBookCategory>[];
  if (cats.isEmpty) return true;
  final byId = {for (final c in cats) for (final p in c.products) p.sellerProductId: p};
  final cart = ref.read(cartProvider);
  final singles = [for (final i in cart) if (i.comboKey == null && !i.isPromotional && marketplaceProductIdOf(i) != null && byId.containsKey(marketplaceProductIdOf(i))) i];
  if (singles.isEmpty) return true;
  final repo = ref.read(marketplaceCatalogRepositoryProvider);
  final fetched = await Future.wait([for (final i in singles) repo.getProductDetail(marketplaceProductIdOf(i)!)]);
  final issues = <_Issue>[];
  for (var n = 0; n < singles.length; n++) {
    final fresh = switch (fetched[n]) {
      Success<MarketplaceProduct>(:final data) => data,
      _ => null,
    };
    if (fresh == null) continue;
    final line = singles[n];
    final pid = marketplaceProductIdOf(line)!;
    final cap = fresh.inStock ? fresh.toServiceItem().maxQuantity : 0;
    if (cap >= line.quantity) continue;
    if (!force && _offered.contains(pid)) continue;
    issues.add(_Issue(line.service.id, line.service.title, line.quantity, cap < 0 ? 0 : cap, byId[pid]!, line.service.imageUrl));
  }
  if (issues.isEmpty || !context.mounted) return true;
  for (final i in issues) {
    _offered.add(i.product.sellerProductId);
  }
  final choice = await showModalBottomSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _RescueSheet(issues: issues),
  );
  if (!context.mounted) return false;
  if (choice == 'move') {
    final pre = ref.read(preBookCartProvider.notifier);
    final grocery = ref.read(cartProvider.notifier);
    for (final i in issues) {
      final move = i.wanted - i.available;
      pre.setQuantity(i.product, pre.quantityOf(i.product.sellerProductId) + move);
      if (i.available > 0) {
        grocery.updateQuantity(i.itemId, i.available);
      } else {
        grocery.removeService(i.itemId);
      }
    }
    ref.read(cartTabProvider.notifier).state = 1;
    // Each moved item leaves the middle of the screen and drops onto the Pre-book tab, which then pops.
    final mq = MediaQuery.of(context);
    final target = Offset(mq.size.width * 0.75, mq.padding.top + kToolbarHeight + 23);
    for (var n = 0; n < issues.length && n < 3; n++) {
      final i = issues[n];
      Future<void>.delayed(Duration(milliseconds: 260 * n), () {
        if (context.mounted) flyToPoint(context, target, imageUrl: i.imageUrl, title: i.title, onLand: () => preBookLanded.value++);
      });
    }
    AppToast.show(context, 'Moved to Pre-order. Pick a delivery day for them.', type: AppToastType.success);
    return true;
  }
  if (choice == 'remove') {
    final grocery = ref.read(cartProvider.notifier);
    for (final i in issues) {
      if (i.available > 0) {
        grocery.updateQuantity(i.itemId, i.available);
      } else {
        grocery.removeService(i.itemId);
      }
    }
    return true;
  }
  return false;
}

class _RescueSheet extends StatelessWidget {
  const _RescueSheet({required this.issues});
  final List<_Issue> issues;

  @override
  Widget build(BuildContext context) {
    final names = issues.map((i) => i.title).join(', ');
    final partial = issues.any((i) => i.available > 0);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          Row(children: [
            const Icon(Icons.inventory_2_outlined, color: Color(0xFFB45309)),
            const SizedBox(width: 8),
            Expanded(child: Text(partial ? 'Not enough stock right now' : 'Out of stock right now', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.navy))),
          ]),
          const SizedBox(height: 10),
          Text(
            partial ? 'Some items in your cart have less stock than you added. Pre-order the rest for a later delivery? You pay online.' : '$names ${issues.length > 1 ? 'are' : 'is'} out of stock. Pre-order for a later delivery instead? You pay online.',
            style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          for (final i in issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(i.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                Text(i.available > 0 ? '${i.available} left • pre-order ${i.wanted - i.available}' : 'Pre-order ${i.wanted}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
              ]),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('move'),
            style: FilledButton.styleFrom(backgroundColor: _green, minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: const Text('Move to Pre-order', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop('remove'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: Text(partial ? 'Keep only what is in stock' : 'Remove from cart'),
          ),
          Center(child: TextButton(onPressed: () => Navigator.of(context).pop('later'), child: const Text('Not now'))),
        ]),
      ),
    );
  }
}

/// Lets a widget test show the out-of-stock sheet without the cart / catalog providers behind it.
/// Each line is (title, how many the customer wants, how many are in stock; 0 = sold out).
@visibleForTesting
Widget stockRescueSheetForTest(List<({String title, int wanted, int available})> lines) => _RescueSheet(
      issues: [for (var n = 0; n < lines.length; n++)
        _Issue(
          n + 1,
          lines[n].title,
          lines[n].wanted,
          lines[n].available,
          PreBookProduct(sellerProductId: n + 1, title: lines[n].title, variantLabel: '', packSize: '', unit: '', price: null, categoryName: ''),
          null,
        )],
    );
