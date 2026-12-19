import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/cart_pill_bar.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/common_widgets.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../../shared/widgets/slow_load_gate.dart';
import '../../../booking/domain/booking_models.dart';
import '../../../booking/domain/cart_notifier.dart';
import '../../data/marketplace_catalog_repository.dart';
import '../widgets/delivery_zone_banner.dart';
import '../widgets/product_card.dart';

/// Browse the vendor's real Seller Hub grocery catalog by its admin-managed
/// department tree ("Superadmin Console → Seller Hub → Categories") — the
/// same left-rail-departments + scrolling-product-grid UX this app already
/// uses for Vegetable Inventory produce (see CategoryDetailScreen), applied
/// to packaged groceries (Oils & Ghee, Dairy & Beverages, Pantry, etc.)
/// sourced from [marketplaceCategoryTreeProvider] /
/// [marketplaceProductsByCategoryProvider] instead of the Vegetable
/// Inventory tree.
///
/// Added 2026-09-25. Deliberately separate from [GroceryHubCategoryScreen]
/// (the flat, hierarchy-less Bestsellers-tile browse screen) — both stay in
/// the app; this is the new, real-category-tree entry point.
///
/// Simplified 2026-09-28 per explicit correction ("remove the top 'Main
/// categories' — if i get into Groceries -> list sub categories in left
/// side and inside every sub category list the leaf/products"): a prior
/// pass added a horizontal strip of every root category above this screen,
/// but the real ask is simpler — this screen IS the "Groceries" main
/// category's own page. It now goes straight to Groceries' own real
/// subcategories (its direct children — "Dairy & Eggs", "Oil", "Flour" —
/// each with its own real uploaded photo) in the left rail, and the grid
/// shows that subcategory's products. [MarketplaceCatalogRepository.
/// getProducts]'s own doc comment confirms the products endpoint already
/// aggregates "one department (and everything under it)" server-side, so
/// selecting "Oil" correctly shows SunFlower/Groundnut/Gold Winner oil
/// products together without this screen re-flattening the tree itself.
/// Product approval stays entirely server-side (`SellerProduct`, "APPROVED
/// + in-stock only") — nothing here re-filters or second-guesses that.
class SellerHubGroceriesScreen extends ConsumerStatefulWidget {
  const SellerHubGroceriesScreen({super.key, this.initialCategorySlug});

  final String? initialCategorySlug;

  @override
  ConsumerState<SellerHubGroceriesScreen> createState() => _SellerHubGroceriesScreenState();
}

/// True if [node] or anything in its subtree matches [wantedSlugClean]
/// (already lowercased/underscored) — used only to resolve a deep-linked
/// slug (e.g. a Bestseller tile's leaf-level link) to the direct-child
/// subcategory that contains it, since the rail itself only ever shows one
/// level (direct children), never the full flattened leaf list.
bool _subtreeContainsSlug(MarketplaceCategory node, String wantedSlugClean) {
  if (node.slug.replaceAll('-', '_').toLowerCase() == wantedSlugClean) return true;
  for (final child in node.children) {
    if (_subtreeContainsSlug(child, wantedSlugClean)) return true;
  }
  return false;
}

class _SellerHubGroceriesScreenState extends ConsumerState<SellerHubGroceriesScreen> {
  int? _selectedRootId;
  int? _selectedSubcategoryId;
  /// Ids of the categories the shopper drilled into (below the main category).
  /// While non-empty the rail shows ONLY the children of the last one.
  final List<int> _drill = [];
  bool _appliedInitialSlug = false;

  /// Same lookup the body does once on its first build, as a pure function,
  /// so the AppBar can show the right title on the very first frame.
  int? _rootIdForSlug(List<MarketplaceCategory> roots, String? rawSlug) {
    final slug = rawSlug?.trim();
    if (slug == null || slug.isEmpty) return null;
    final wanted = slug.replaceAll('-', '_').toLowerCase();
    for (final root in roots) {
      if (root.slug.replaceAll('-', '_').toLowerCase() == wanted) return root.id;
      for (final child in root.children) {
        if (_subtreeContainsSlug(child, wanted)) return root.id;
      }
    }
    return null;
  }

  /// The AppBar title: the name of the category currently shown in the grid
  /// (the selected rail item, or the drilled-into parent), e.g. "Oil & Ghee".
  /// Falls back to "Groceries" while the tree is still loading or empty.
  String _screenTitle(List<MarketplaceCategory>? tree) {
    const fallback = 'Groceries';
    if (tree == null) return fallback;
    final roots = tree.where((r) => r.hasAnyProducts).toList();
    if (roots.isEmpty) return fallback;
    final defaultRoot = roots.firstWhere(
      (r) => r.name.toLowerCase().contains('grocer') || r.slug.toLowerCase().contains('grocer'),
      orElse: () => roots.first,
    );
    final id = _selectedRootId ??
        (_appliedInitialSlug ? null : _rootIdForSlug(roots, widget.initialCategorySlug)) ??
        defaultRoot.id;
    final root = roots.firstWhere((r) => r.id == id, orElse: () => defaultRoot);

    // Follow the same path the body renders: drill down, then pick the
    // category highlighted in the rail, so the title always names exactly
    // what the product grid is showing.
    var parent = root;
    for (final d in _drill) {
      final next = parent.children.where((c) => c.id == d).firstOrNull;
      if (next == null) break;
      parent = next;
    }
    final subs = parent.children.where((c) => c.hasAnyProducts).toList();
    var current = parent;
    if (subs.isNotEmpty) {
      current = subs.firstWhere(
        (c) => c.id == _selectedSubcategoryId,
        orElse: () => subs.first,
      );
    }
    final name = current.name.trim();
    return name.isEmpty ? fallback : name;
  }

  @override
  Widget build(BuildContext context) {
    final treeAsync = ref.watch(marketplaceCategoryTreeProvider);
    final cartItems = ref.watch(cartProvider);

    // Deliberately NOT a Scaffold — this screen sits inside AppShell's own
    // Scaffold via the ShellRoute (see CategoryDetailScreen's matching
    // comment: two Scaffolds means two competing
    // _ScaffoldSlot.floatingActionButton layout/hit-test cycles in the same
    // tree, which is the confirmed root cause of that screen's "RenderBox
    // was not laid out" crash whenever its bottomNavigationBar toggled
    // between null and a widget as cart contents changed — exactly what
    // this screen's own cart bar does below). AppBar works standalone; it
    // only needs a Navigator for the back button, not a Scaffold.
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          AppBar(
            title: Text(_screenTitle(treeAsync.valueOrNull)),
            // Drilled into a sub-category: the back arrow goes up one level.
            leading: _drill.isNotEmpty
                ? IconButton(
        tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => _selectedSubcategoryId = _drill.removeLast()),
                  )
                : null,
            backgroundColor: Colors.white,
            foregroundColor: AppColors.textPrimary,
            elevation: 0.5,
            actions: [
              // Added 2026-10-08 ("the grocery developer has implemented
              // another feature something like Basket could you get into
              // our app?") — the only entry point into the new Seller Hub
              // combo/bundle offers; see BasketListScreen's doc comment.
              // 2026-10-15: the text button became the supplied "Combo Offer"
              // ribbon (assets/images/combo_offer.svg); same destination.
              Semantics(
                button: true,
                label: 'Combo offers',
                child: InkWell(
                  onTap: () => context.push('/baskets'),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: SvgPicture.asset(
                      'assets/images/combo_offer.svg',
                      height: 34,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const DeliveryZoneBanner(),
          Expanded(
            child: treeAsync.when(
        loading: () => const SlowLoadGate(
          embedded: true,
          skeleton: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              children: [
                ShimmerCard(height: 100),
                SizedBox(height: 12),
                ShimmerCard(height: 100),
                SizedBox(height: 12),
                ShimmerCard(height: 100),
              ],
            ),
          ),
        ),
        error: (err, st) => Center(
          child: ErrorStateWidget(
            message: 'Could not load the grocery catalog. Please try again.',
            onRetry: () => ref.invalidate(marketplaceCategoryTreeProvider),
          ),
        ),
        data: (tree) {
          final roots = tree.where((r) => r.hasAnyProducts).toList();
          if (roots.isEmpty) {
            return const Center(
              child: EmptyStateWidget(
                title: 'No Groceries Right Now',
                subtitle: 'The grocery catalog is empty at the moment — check back soon.',
                emoji: '🛒',
              ),
            );
          }

          // The "Groceries" main category itself — matched by real name/
          // slug the same keyword-based way the rest of this app already
          // classifies flow types (never a hardcoded id), falling back to
          // the first available root if the admin ever renames it away
          // from anything containing "grocer".
          final defaultRoot = roots.firstWhere(
            (r) => r.name.toLowerCase().contains('grocer') || r.slug.toLowerCase().contains('grocer'),
            orElse: () => roots.first,
          );

          // Resolve a deep-linked/click-through slug (e.g. a Bestseller
          // tile's "?category=<slug>" link) to whichever ROOT and DIRECT
          // CHILD subcategory actually contains it, exactly once — a later
          // manual tap always wins from then on. A miss (the slug isn't in
          // this catalog) is never retried on rebuild.
          if (!_appliedInitialSlug) {
            final initialSlug = widget.initialCategorySlug?.trim();
            if (initialSlug != null && initialSlug.isNotEmpty) {
              final wanted = initialSlug.replaceAll('-', '_').toLowerCase();
              outer:
              for (final root in roots) {
                if (root.slug.replaceAll('-', '_').toLowerCase() == wanted) {
                  _selectedRootId = root.id;
                  break;
                }
                for (final child in root.children) {
                  if (_subtreeContainsSlug(child, wanted)) {
                    _selectedRootId = root.id;
                    _selectedSubcategoryId = child.id;
                    // Walk down to the linked node; each level we pass
                    // through is "drilled into" so the rail shows only that
                    // level's categories.
                    var node = child;
                    while (node.slug.replaceAll('-', '_').toLowerCase() != wanted) {
                      MarketplaceCategory? next;
                      for (final c in node.children) {
                        if (_subtreeContainsSlug(c, wanted)) {
                          next = c;
                          break;
                        }
                      }
                      if (next == null) break;
                      _drill.add(node.id);
                      _selectedSubcategoryId = next.id;
                      node = next;
                    }
                    if (node.children.any((c) => c.hasAnyProducts)) {
                      _drill.add(node.id);
                      _selectedSubcategoryId = null; // first of its categories
                    }
                    break outer;
                  }
                }
              }
            }
            _appliedInitialSlug = true;
            // The title above was worked out before this deep link picked its category; draw it again now that it has,
            // otherwise the header keeps naming the first category while the rail highlights another one.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() {});
            });
          }

          final effectiveRootId = _selectedRootId ?? defaultRoot.id;
          final selectedRoot = roots.firstWhere(
            (r) => r.id == effectiveRootId,
            orElse: () => defaultRoot,
          );

          // The rail is the selected main category's own DIRECT children
          // ("Dairy & Eggs", "Oil", "Flour"...) — never flattened further.
          // A root with no subcategories of its own (already a leaf) falls
          // back to treating itself as the sole entry, so the screen still
          // works for a main category that has no further nesting.
          // Drilled in: only the children of the last drilled category.
          var railParent = selectedRoot;
          for (final id in _drill) {
            final next = railParent.children.where((c) => c.id == id).firstOrNull;
            if (next == null) break;
            railParent = next;
          }
          final subcategories = railParent.children.where((c) => c.hasAnyProducts).toList();
          final railItems = subcategories.isNotEmpty ? subcategories : [railParent];

          if (railItems.isEmpty) {
            return const Center(
              child: EmptyStateWidget(
                title: 'Nothing Here Yet',
                subtitle: 'No approved products in this category right now.',
                emoji: '📦',
              ),
            );
          }

          final effectiveSubcategoryId = _selectedSubcategoryId ?? railItems.first.id;
          final selectedSubcategory = railItems.firstWhere(
            (c) => c.id == effectiveSubcategoryId,
            orElse: () => railItems.first,
          );

          final gridId = selectedSubcategory.id;

          final railTiles = <Widget>[];
          for (final dept in railItems) {
            final hasNext = dept.id != railParent.id && dept.children.any((c) => c.hasAnyProducts);
            railTiles.add(_DepartmentRailTile(
              label: dept.name,
              image: dept.image,
              selected: dept.id == effectiveSubcategoryId,
              onTap: () => setState(() {
                if (hasNext) {
                  // Has another level: show only its categories on the left.
                  _drill.add(dept.id);
                  _selectedSubcategoryId = null; // first of its categories
                } else {
                  _selectedSubcategoryId = dept.id;
                }
              }),
            ));
          }

          // Scrolling past the end of this category's products moves on to the next category in the rail.
          final selIdx = railItems.indexWhere((c) => c.id == effectiveSubcategoryId);
          final nextDept = (selIdx >= 0 && selIdx + 1 < railItems.length) ? railItems[selIdx + 1] : null;
          final canAdvance = nextDept != null && !(nextDept.id != railParent.id && nextDept.children.any((c) => c.hasAnyProducts));

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 78,
                color: Colors.white,
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: railTiles,
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  ),
                  child: _DepartmentProductGrid(
                    key: ValueKey(gridId),
                    departmentId: gridId,
                    nextLabel: canAdvance ? nextDept.name : null,
                    onNext: canAdvance ? () => setState(() => _selectedSubcategoryId = nextDept.id) : null,
                  ),
                ),
              ),
            ],
          );
        },
            ),
          ),
          ?_buildCartBar(context, cartItems),
        ],
      ),
    );
  }

  Widget? _buildCartBar(BuildContext context, List<CartItem> cartItems) {
    int itemCount = 0;
    Decimal subtotal = Decimal.zero;
    for (final item in cartItems) {
      itemCount += item.quantity;
      subtotal += item.totalPrice;
    }
    if (itemCount == 0) return null;

    return CartPillBar(itemCount: itemCount, subtotal: subtotal.toString());
  }
}

class _DepartmentProductGrid extends ConsumerWidget {
  const _DepartmentProductGrid({super.key, required this.departmentId, this.nextLabel, this.onNext});

  final int departmentId;

  /// Name of the next category and the action that opens it (null on the last category).
  final String? nextLabel;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageAsync = ref.watch(marketplaceProductsByCategoryProvider(departmentId));

    return pageAsync.when(
      loading: () => const SlowLoadGate(
        embedded: true,
        skeleton: Padding(
          padding: EdgeInsets.all(12),
          child: Column(
            children: [
              ShimmerCard(height: 140),
              SizedBox(height: 12),
              ShimmerCard(height: 140),
            ],
          ),
        ),
      ),
      error: (err, st) => Center(
        child: ErrorStateWidget(
          message: 'Could not load this department right now.',
          onRetry: () => ref.invalidate(marketplaceProductsByCategoryProvider(departmentId)),
        ),
      ),
      data: (page) {
        final items = page.products.map((p) => p.toServiceItem()).toList();
        if (items.isEmpty) {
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

        final rows = <Widget>[];
        for (var i = 0; i < items.length; i += 2) {
          final hasSecond = i + 1 < items.length;
          final rowIndex = i ~/ 2;
          rows.add(
            FadeSlideIn(
              index: rowIndex,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: FadeSlideIn(index: i ~/ 2, offset: 18, child: RepaintBoundary(child: ProductCard(service: items[i])))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: hasSecond
                          ? FadeSlideIn(index: i ~/ 2, offset: 18, child: RepaintBoundary(child: ProductCard(service: items[i + 1])))
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(marketplaceProductsByCategoryProvider(departmentId));
            try {
              await ref.read(marketplaceProductsByCategoryProvider(departmentId).future);
            } on Object {
              // The screen's own error state shows the failure; the spinner just stops.
            }
          },
          child: _NextCategoryScroller(
            nextLabel: nextLabel,
            onNext: onNext,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + MediaQuery.paddingOf(context).bottom),
              children: [
                ...rows,
                if (nextLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.keyboard_double_arrow_up_rounded, size: 18, color: Color(0xFF157038)),
                      const SizedBox(width: 6),
                      Flexible(child: Text('Keep scrolling for $nextLabel', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF157038)))),
                    ]),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DepartmentRailTile extends StatelessWidget {
  const _DepartmentRailTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.image,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? image;

  @override
  Widget build(BuildContext context) {
    // Selected: soft green-tinted rounded card + bold green label + accent bar
    // on the right edge. Unselected: just the round picture, no card.
    return PressScale(
      scale: 0.96,
      child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: double.infinity,
              margin: const EdgeInsets.only(left: 6, right: 8),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
              decoration: BoxDecoration(
                color: selected ? AppColors.swatchE3F1E8 : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? AppColors.swatchCFE6D8 : AppColors.groceryGreenLight,
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color: AppColors.groceryGreen.withValues(alpha: 0.22),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: ClipOval(
                      child: (image != null && image!.trim().isNotEmpty)
                          ? AppRemoteImage(
                              imageUrl: image,
                              title: label,
                              fit: BoxFit.cover,
                              semanticIcon: Icons.storefront_rounded,
                            )
                          : const Icon(Icons.storefront_rounded, color: AppColors.groceryGreenDark, size: 26),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? AppColors.groceryGreenDark : AppColors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                right: 0,
                top: 14,
                bottom: 14,
                child: Container(
                  width: 4,
                  decoration: const BoxDecoration(
                    color: AppColors.groceryGreen,
                    borderRadius: BorderRadius.horizontal(left: Radius.circular(4)),
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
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
