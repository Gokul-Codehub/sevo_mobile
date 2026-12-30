import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/loading/load_queue.dart';
import '../../../../core/network/api_client.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../../shared/widgets/listing_skeleton.dart';
import '../../../../shared/widgets/motion.dart';
import '../../../../shared/widgets/slow_load_gate.dart';
import '../../data/marketplace_catalog_repository.dart';
import '../../domain/department_products.dart';
import 'product_card.dart';

/// The products of one category in two columns (Groceries and Vegetables browse pages). The first products show after
/// one small request, more are loaded while scrolling, and the next category in the rail is made ready meanwhile.
class DepartmentProductGrid extends ConsumerStatefulWidget {
  const DepartmentProductGrid({super.key, required this.departmentId, this.nextId, this.nextLabel, this.onNext});

  final int departmentId;

  /// The category after this one: its first products are loaded ahead.
  final int? nextId;

  /// Its name and the action that opens it, when pulling past the end moves on to it.
  final String? nextLabel;
  final VoidCallback? onNext;

  @override
  ConsumerState<DepartmentProductGrid> createState() => _DepartmentProductGridState();
}

class _DepartmentProductGridState extends ConsumerState<DepartmentProductGrid> {
  static const _green = Color(0xFF157038);

  /// The cards' data, made once per product and not again at every rebuild.
  List<MarketplaceProduct>? _from;
  List<Widget> _cards = const [];

  List<Widget> _cardsOf(List<MarketplaceProduct> products) {
    if (identical(products, _from)) return _cards;
    _from = products;
    return _cards = [for (final p in products) RepaintBoundary(key: ValueKey(p.id), child: ProductCard(service: p.toServiceItem()))];
  }

  void _loadNextAhead(DepartmentProducts list) {
    final next = widget.nextId;
    if (next == null || list.products.isEmpty) return;
    DepartmentProductsNotifier.loadAhead(ref.read(marketplaceCatalogRepositoryProvider), next);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.departmentId;
    final list = ref.watch(departmentProductsProvider(id));
    final notifier = ref.read(departmentProductsProvider(id).notifier);

    if (list.loading) {
      return SlowLoadGate(
        embedded: true,
        skeleton: const ListingSkeleton(grid: true, showRail: false),
        onRetry: () => ref.invalidate(departmentProductsProvider(id)),
      );
    }
    if (list.error != null) {
      return Center(
        child: ErrorStateWidget(
          message: list.error!.message,
          onRetry: () => ref.invalidate(departmentProductsProvider(id)),
        ),
      );
    }
    if (list.products.isEmpty) {
      final outOfArea = ref.watch(deliveryZoneProvider).valueOrNull?.status == DeliveryZoneStatus.unserviceable;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: EmptyStateWidget(
            title: outOfArea ? 'We do not deliver here yet' : 'Nothing Here Yet',
            subtitle: outOfArea
                ? 'Choose a different delivery address to see what is available.'
                : 'No products in this department right now.',
            emoji: outOfArea ? '📍' : '📦',
          ),
        ),
      );
    }

    // After this frame, and behind anything the customer is waiting for.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadNextAhead(list);
    });

    final cards = _cardsOf(list.products);
    final rows = (cards.length + 1) ~/ 2;
    final atEnd = !list.hasMore;
    // The last line: more on its way, a failed page, or the way to the next category.
    final Widget? tail = list.moreFailed
        ? _MoreFailed(onRetry: notifier.retryMore)
        : !atEnd
            ? const _MoreComing()
            : widget.nextLabel == null
                ? null
                : _nextHint(widget.nextLabel!);

    return RefreshIndicator(
      onRefresh: () {
        ApiClient.bypassSaved();
        return notifier.refresh();
      },
      child: _NextCategoryScroller(
        nextLabel: atEnd ? widget.nextLabel : null,
        onNext: atEnd ? widget.onNext : null,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + MediaQuery.paddingOf(context).bottom),
          itemCount: rows + (tail == null ? 0 : 1),
          itemBuilder: (context, row) {
            if (!atEnd && row * 2 >= cards.length - LoadingRules.loadMoreBefore) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) notifier.loadMore();
              });
            }
            if (row >= rows) return tail!;
            final second = row * 2 + 1;
            return FadeSlideIn(
              index: row,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[row * 2]),
                    const SizedBox(width: 12),
                    Expanded(child: second < cards.length ? cards[second] : const SizedBox.shrink()),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _nextHint(String label) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.keyboard_double_arrow_up_rounded, size: 18, color: _green),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Keep scrolling for $label',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _green),
              ),
            ),
          ],
        ),
      );
}

/// Two grey cards at the end of the list while the next products are on their way.
class _MoreComing extends StatelessWidget {
  const _MoreComing();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Expanded(child: ShimmerCard(height: 190)),
            SizedBox(width: 12),
            Expanded(child: ShimmerCard(height: 190)),
          ],
        ),
      );
}

class _MoreFailed extends StatelessWidget {
  const _MoreFailed({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => RetryWhenOnline(
        onRetry: onRetry,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              const Text(
                'Could not load more products.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      );
}

/// Watches a list for a pull past its end and, when the customer pulls far enough and lets go, calls [onNext].
class _NextCategoryScroller extends StatefulWidget {
  const _NextCategoryScroller({required this.child, this.nextLabel, this.onNext});
  final Widget child;
  final String? nextLabel;
  final VoidCallback? onNext;

  @override
  State<_NextCategoryScroller> createState() => _NextCategoryScrollerState();
}

class _NextCategoryScrollerState extends State<_NextCategoryScroller> {
  double _pull = 0;
  bool _armed = false;

  @override
  Widget build(BuildContext context) {
    if (widget.onNext == null) return widget.child;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth != 0) return false;
        if (n is ScrollStartNotification) {
          _pull = 0;
          _armed = false;
        } else if (n is OverscrollNotification) {
          if (n.overscroll > 0) _pull += n.overscroll;
        } else if (n is ScrollUpdateNotification) {
          final over = n.metrics.pixels - n.metrics.maxScrollExtent;
          if (over > _pull) _pull = over; // bouncing physics (iOS) goes past the end instead of reporting overscroll
        }
        if (!_armed && _pull >= 70) {
          _armed = true;
          HapticFeedback.selectionClick();
        }
        if (n is ScrollEndNotification) {
          final go = _armed;
          _pull = 0;
          _armed = false;
          if (go) widget.onNext?.call();
        }
        return false;
      },
      child: widget.child,
    );
  }
}
