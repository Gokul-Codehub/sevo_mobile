import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/cart_fly.dart' show preBookLanded;
import '../../../prebooking/data/prebooking_repository.dart';
import '../../../prebooking/domain/prebooking_cart.dart';
import '../../../prebooking/presentation/prebook_sync_notice.dart';
import '../../../prebooking/presentation/prebooking_review_screen.dart';
import '../../domain/cart_notifier.dart';
import 'grocery_cart_screen.dart';

/// Which cart tab the customer last picked this session (null = not chosen yet, so the best one is picked for them).
final cartTabProvider = StateProvider<int?>((ref) => null);

/// Pre Booking is only shown when the admin has opened pre-bookable products, or a pre-book basket already exists.
bool _preBookSeen = false; // remembered for the session so the tabs never pop in late or blink away on a refresh

final cartTabsAvailableProvider = Provider<bool>((ref) {
  final async = ref.watch(preBookProductsProvider);
  final cats = async.valueOrNull;
  if (cats != null && !async.isLoading) _preBookSeen = cats.isNotEmpty;
  return _preBookSeen || ref.watch(preBookCartCountProvider) > 0;
});

/// 0 = Groceries, 1 = Pre-book. Opens on whichever has items (Groceries when both do).
final effectiveCartTabProvider = Provider<int>((ref) {
  final chosen = ref.watch(cartTabProvider);
  if (chosen != null) return chosen;
  final groceries = ref.watch(cartProvider).fold<int>(0, (s, i) => s + i.quantity);
  return groceries == 0 && ref.watch(preBookCartCountProvider) > 0 ? 1 : 0;
});

/// Cart page with two separate baskets: Groceries (delivered now) and Pre-book (delivered on a day the customer picks).
class CartHostScreen extends ConsumerWidget {
  const CartHostScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    showPreBookSyncNotice(context, ref);
    final show = ref.watch(cartTabsAvailableProvider);
    if (!show) return const GroceryCartScreen();
    final tab = ref.watch(effectiveCartTabProvider);
    const bar = CartTabBar();
    return IndexedStack(
      index: tab,
      children: [
        const GroceryCartScreen(tabs: bar),
        if (tab == 1 || ref.watch(preBookCartCountProvider) > 0)
          const PreBookingReviewScreen(embedded: true, tabs: bar)
        else
          const SizedBox.shrink(),
      ],
    );
  }
}

class CartTabBar extends ConsumerWidget implements PreferredSizeWidget {
  const CartTabBar({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(46);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groceries = ref.watch(cartProvider).fold<int>(0, (s, i) => s + i.quantity);
    final preBook = ref.watch(preBookCartCountProvider);
    final sel = ref.watch(effectiveCartTabProvider);
    Widget tab(int i, IconData icon, String label, int n) {
      final on = sel == i;
      final color = on ? const Color(0xFF157038) : AppColors.textSecondary;
      return Expanded(
        child: InkWell(
          onTap: () {
            if (on) return;
            HapticFeedback.selectionClick();
            ref.read(cartTabProvider.notifier).state = i;
          },
          child: Container(
            alignment: Alignment.center,
            child: ValueListenableBuilder<int>(
              valueListenable: preBookLanded,
              builder: (_, landed, child) => i == 1 && landed > 0
                  ? TweenAnimationBuilder<double>(
                      key: ValueKey(landed), // a new arrival restarts the pop
                      tween: Tween(begin: 1.3, end: 1.0),
                      duration: const Duration(milliseconds: 450),
                      curve: Curves.elasticOut,
                      builder: (_, v, c) => Transform.scale(scale: v, child: c),
                      child: child,
                    )
                  : child!,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Text(n > 0 ? '$label ($n)' : label, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: color)),
              ]),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 46,
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border, width: 0.5))),
      child: Stack(children: [
        Row(children: [
          tab(0, Icons.shopping_basket_outlined, 'Groceries', groceries),
          tab(1, Icons.event_available_outlined, 'Pre-order', preBook),
        ]),
        // The green underline glides from one tab to the other.
        AnimatedAlign(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: sel == 0 ? Alignment.bottomLeft : Alignment.bottomRight,
          child: FractionallySizedBox(widthFactor: 0.5, child: Container(height: 3, color: const Color(0xFF157038))),
        ),
      ]),
    );
  }
}
