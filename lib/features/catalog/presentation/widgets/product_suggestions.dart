import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/api_error.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../data/marketplace_catalog_repository.dart';
import '../../domain/catalog_models.dart';
import 'product_card.dart';

/// What to suggest under a product: [categoryId] is the product's own category (its siblings live there), [brand] its
/// brand (may be empty) and [productId] the cart id of the product being viewed (never suggested to itself).
typedef ProductSuggestionKey = ({int productId, int? categoryId, String brand});

/// Products shown under a product page, in this order, without repeats:
///  1. siblings - other products of the same category,
///  2. the same brand / seller,
///  3. products of the parent category.
/// All three are asked for at the same time; only the order of the result depends on the list above.
final productSuggestionsProvider =
    StreamProvider.autoDispose.family<List<ServiceItem>, ProductSuggestionKey>((ref, key) async* {
  final repo = ref.watch(marketplaceCatalogRepositoryProvider);
  // Remembered for a few minutes, so coming back to a product (or opening the next one in the same family) is instant.
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 3), link.close);
  ref.onDispose(timer.cancel);

  Future<List<MarketplaceProduct>> load(Future<Result<MarketplaceProductPage>>? f) async {
    if (f == null) return const <MarketplaceProduct>[];
    try {
      final r = await f;
      return r is Success<MarketplaceProductPage> ? r.data.products : const <MarketplaceProduct>[];
    } catch (_) {
      return const <MarketplaceProduct>[]; // an optional strip never fails the page
    }
  }

  Future<List<MarketplaceProduct>> parentProducts() async {
    final cid = key.categoryId;
    if (cid == null) return const [];
    try {
      final tree = await ref.watch(marketplaceCategoryTreeProvider.future);
      final parentOf = <int, int?>{};
      void walk(List<MarketplaceCategory> nodes, int? parent) {
        for (final n in nodes) {
          parentOf[n.id] = parent;
          walk(n.children, n.id);
        }
      }

      walk(tree, null);
      final parent = parentOf[cid];
      if (parent == null) return const [];
      return await load(repo.getProducts(categoryId: parent, pageSize: 12));
    } catch (_) {
      return const [];
    }
  }

  // The three lists are asked for at the same time and each one is shown the moment it arrives (siblings usually
  // first), so the grid never waits for the slowest. The ORDER stays siblings -> same brand -> parent category.
  final lists = <List<MarketplaceProduct>?>[null, null, null];
  final changed = StreamController<void>();
  var pending = 3;
  void done(int i, List<MarketplaceProduct> v) {
    lists[i] = v;
    pending--;
    changed.add(null);
  }

  load(key.categoryId == null ? null : repo.getProducts(categoryId: key.categoryId, pageSize: 12)).then((v) => done(0, v));
  load(key.brand.isEmpty ? null : repo.getProducts(brand: key.brand, pageSize: 12)).then((v) => done(1, v));
  parentProducts().then((v) => done(2, v));
  ref.onDispose(changed.close);

  List<ServiceItem> merged() {
    final seen = <int>{key.productId};
    final out = <ServiceItem>[];
    for (final list in lists) {
      for (final p in list ?? const <MarketplaceProduct>[]) {
        if (!p.inStock) continue;
        final item = p.toServiceItem();
        if (seen.add(item.id)) out.add(item);
      }
    }
    return out;
  }

  await for (final _ in changed.stream) {
    final items = merged();
    if (items.isNotEmpty || pending == 0) yield items;
    if (pending == 0) break;
  }
});

/// "You may also like": a 3-across grid of the suggestions above, with a "Show more" button.
class ProductSuggestionsGrid extends ConsumerStatefulWidget {
  const ProductSuggestionsGrid({super.key, required this.suggestionKey});

  final ProductSuggestionKey suggestionKey;

  @override
  ConsumerState<ProductSuggestionsGrid> createState() => _ProductSuggestionsGridState();
}

class _ProductSuggestionsGridState extends ConsumerState<ProductSuggestionsGrid> {
  static const _page = 15;
  int _shown = _page;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(productSuggestionsProvider(widget.suggestionKey));
    return async.when(
      loading: () => const SizedBox(
        height: 200,
        child: Row(children: [
          Expanded(child: ShimmerCard(height: 200)),
          SizedBox(width: 10),
          Expanded(child: ShimmerCard(height: 200)),
          SizedBox(width: 10),
          Expanded(child: ShimmerCard(height: 200)),
        ]),
      ),
      error: (_, __) => const SizedBox.shrink(),
      data: (items) {
        if (items.isEmpty) return const SizedBox.shrink();
        final shown = items.take(_shown).toList();
        const spacing = 10.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(builder: (context, c) {
              final cellW = (c.maxWidth - spacing * 2) / 3;
              final cellH = ProductCard.groceryCardHeight(cardWidth: cellW);
              return GridView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: shown.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: 14,
                  childAspectRatio: cellW / cellH,
                ),
                itemBuilder: (context, i) => RepaintBoundary(child: ProductCard(service: shown[i])),
              );
            }),
            if (items.length > shown.length) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => setState(() => _shown += _page),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.groceryGreen,
                    side: const BorderSide(color: Color(0xFFD5DED8)),
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Show more', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
