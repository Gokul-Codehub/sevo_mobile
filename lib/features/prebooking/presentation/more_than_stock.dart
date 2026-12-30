import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/app_toast.dart';
import '../../../shared/widgets/app_remote_image.dart';
import '../../booking/domain/cart_notifier.dart';
import '../../booking/domain/marketplace_cart.dart' show sellerProductIdOf;
import '../../booking/presentation/screens/cart_host_screen.dart' show cartTabProvider;
import '../../catalog/domain/catalog_models.dart';
import '../data/prebooking_models.dart';
import '../data/prebooking_repository.dart';
import '../domain/prebooking_cart.dart';

const Color _green = Color(0xFF157038);

/// What the customer chose when they want more than there is in stock.
enum MoreThanStockChoice { preOrderAll, split, keep }

/// How many go into the grocery cart and how many into the Pre-order basket. [wanted] is the total the customer needs,
/// [available] what can be delivered now.
({int cart, int preOrder}) splitForChoice(MoreThanStockChoice choice, {required int wanted, required int available, int alreadyPreOrdered = 0}) =>
    switch (choice) {
      MoreThanStockChoice.preOrderAll => (cart: 0, preOrder: wanted),
      MoreThanStockChoice.split => (cart: available, preOrder: wanted - available),
      MoreThanStockChoice.keep => (cart: available, preOrder: alreadyPreOrdered),
    };

/// Can this product be pre-ordered? Watches the list, so a "+" at the stock limit can stay lit and a hint can show.
bool canPreOrderMore(WidgetRef ref, ServiceItem service) {
  final id = sellerProductIdOf(service);
  return id != null && ref.watch(preBookProductProvider(id)) != null;
}

/// Called by every "+" that has reached the stock limit. If the admin opened this product for pre-order the customer is
/// asked: pre-order all of it, take what is there and pre-order the rest, or keep only what is there. Otherwise it just
/// says how many there are. [available] is the limit the calling screen knows (the cart may have a fresher one), [wanted]
/// how many the customer already asked for.
Future<void> askForMoreThanStock(BuildContext context, WidgetRef ref, ServiceItem service, {int? available, int wanted = 0, bool onCartPage = false}) async {
  final cap = available ?? service.maxQuantity;
  final id = sellerProductIdOf(service);
  PreBookProduct? product;
  if (id != null) {
    final cats = await ref.read(preBookProductsProvider.future);
    product = [for (final c in cats) for (final p in c.products) p].where((p) => p.sellerProductId == id).firstOrNull;
  }
  if (!context.mounted) return;
  if (product == null || cap <= 0) {
    AppToast.show(context, cap <= 0 ? 'Out of stock' : 'Only $cap in stock', type: AppToastType.error);
    return;
  }
  final chosen = product;
  final basket = ref.read(preBookCartProvider.notifier);
  final cart = ref.read(cartProvider.notifier);
  final tab = ref.read(cartTabProvider.notifier);
  final router = GoRouter.maybeOf(context);
  final already = basket.quantityOf(chosen.sellerProductId);
  final inCart = ref.read(cartProvider).where((i) => i.service.id == service.id && !i.isComboLine && !i.isPromotional).firstOrNull?.quantity ?? 0;
  final atLeast = cap + already + 1;
  HapticFeedback.selectionClick();
  final answer = await showModalBottomSheet<({MoreThanStockChoice choice, int wanted})>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => MoreThanStockSheet(product: chosen, available: cap, startWith: wanted > atLeast ? wanted : atLeast, inCart: inCart, imageUrl: service.imageUrl),
  );
  if (answer == null) return;
  final to = splitForChoice(answer.choice, wanted: answer.wanted, available: cap, alreadyPreOrdered: already);
  if (answer.choice == MoreThanStockChoice.keep) {
    if (inCart > cap) cart.updateQuantity(service.id, cap);
    return;
  }
  if (inCart > 0) {
    cart.updateQuantity(service.id, to.cart); // 0 takes the line out
  } else if (to.cart > 0) {
    cart.addService(service, quantity: to.cart);
  }
  basket.setQuantity(chosen, to.preOrder);
  if (!context.mounted) return;
  final all = answer.choice == MoreThanStockChoice.preOrderAll;
  if (onCartPage && all) tab.state = 1;
  AppToast.show(
    context,
    all
        ? '${to.preOrder} × ${chosen.title} moved to Pre-order. Pick a delivery day.'
        : '${to.cart} in your cart, ${to.preOrder} in Pre-order. Pick a delivery day for those.',
    actionLabel: router == null || (onCartPage && all) ? null : 'View',
    onAction: router == null || (onCartPage && all)
        ? null
        : () {
            tab.state = 1;
            if (!onCartPage) router.push('/cart');
          },
  );
}

/// "Only 1 left today. How many do you need?" with the three ways to go on.
class MoreThanStockSheet extends StatefulWidget {
  const MoreThanStockSheet({super.key, required this.product, required this.available, required this.startWith, this.inCart = 0, this.imageUrl});

  final PreBookProduct product;
  final int available;
  final int startWith;

  /// How many are in the grocery cart now.
  final int inCart;
  final String? imageUrl;

  @override
  State<MoreThanStockSheet> createState() => _MoreThanStockSheetState();
}

class _MoreThanStockSheetState extends State<MoreThanStockSheet> {
  late int _wanted = widget.startWith;

  int get _min => widget.available + 1;

  void _set(int n) {
    if (n < _min || n > PreBookCartNotifier.maxPerItem) return;
    HapticFeedback.selectionClick();
    setState(() => _wanted = n);
  }

  void _choose(MoreThanStockChoice c) => Navigator.of(context).pop((choice: c, wanted: _wanted));

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final have = widget.available;
    final rest = _wanted - have;
    final size = p.sizeText;
    String price(int n) => p.price == null ? '' : '₹${p.price! * Decimal.fromInt(n)} • ';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(width: 56, height: 56, child: AppRemoteImage(imageUrl: widget.imageUrl, title: p.title, fit: BoxFit.cover)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Only $have left today', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.navy)),
                const SizedBox(height: 2),
                Text(size.isEmpty ? p.title : '${p.title} • $size', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(child: Text('How many do you need?', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.navy))),
            _Step(icon: Icons.remove_rounded, label: 'One less', onTap: _wanted > _min ? () => _set(_wanted - 1) : null),
            SizedBox(width: 44, child: Text('$_wanted', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.navy))),
            _Step(icon: Icons.add_rounded, label: 'One more', onTap: _wanted < PreBookCartNotifier.maxPerItem ? () => _set(_wanted + 1) : null),
          ]),
          const SizedBox(height: 16),
          _Option(
            filled: true,
            icon: Icons.event_available_rounded,
            title: 'Pre-order all $_wanted',
            subtitle: '${price(_wanted)}Delivered together on the day you choose. Pay online.',
            onTap: () => _choose(MoreThanStockChoice.preOrderAll),
          ),
          const SizedBox(height: 10),
          _Option(
            icon: Icons.call_split_rounded,
            title: 'Take $have now, pre-order $rest',
            subtitle: 'Two deliveries: $have with this order, $rest on the day you choose.',
            onTap: () => _choose(MoreThanStockChoice.split),
          ),
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              onPressed: () => _choose(MoreThanStockChoice.keep),
              child: Text(widget.inCart == 0 ? 'Not now' : 'No, only ${widget.inCart < have ? widget.inCart : have} in my cart', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        color: _green,
        style: IconButton.styleFrom(backgroundColor: const Color(0xFFE6F2EA), disabledBackgroundColor: const Color(0xFFF1F3F2)),
      );
}

class _Option extends StatelessWidget {
  const _Option({required this.icon, required this.title, required this.subtitle, required this.onTap, this.filled = false});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : AppColors.navy;
    return Material(
      color: filled ? _green : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: filled ? _green : const Color(0xFFCFDCD3))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Icon(icon, color: filled ? Colors.white : _green),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 12, height: 1.35, color: filled ? Colors.white.withValues(alpha: 0.9) : AppColors.textSecondary)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: filled ? Colors.white : AppColors.textHint),
          ]),
        ),
      ),
    );
  }
}

/// A quiet line that tells the customer pre-order exists before they hit the limit: "Need more than 1? Pre-order".
class NeedMoreLink extends ConsumerWidget {
  const NeedMoreLink({super.key, required this.service, this.available, this.wanted = 0, this.onCartPage = false});
  final ServiceItem service;
  final int? available;
  final int wanted;
  final bool onCartPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canPreOrderMore(ref, service)) return const SizedBox.shrink();
    return InkWell(
      onTap: () => askForMoreThanStock(context, ref, service, available: available, wanted: wanted, onCartPage: onCartPage),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.event_available_rounded, size: 15, color: _green),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Need more than ${available ?? service.maxQuantity}? Pre-order',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _green),
            ),
          ),
        ]),
      ),
    );
  }
}
