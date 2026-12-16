import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/cart_pill_bar.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/common_widgets.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../booking/domain/booking_models.dart';
import '../../../booking/domain/cart_notifier.dart';
import '../../data/marketplace_catalog_repository.dart';
import '../widgets/delivery_zone_banner.dart';
import '../widgets/product_card.dart';

/// Browse Fresh Vegetables & Fruits by the admin's real Seller Hub category
/// tree ("Superadmin Console → Seller Hub → Categories") — the exact same
/// left-rail-departments + independently-scrolling product-grid UX
/// [SellerHubGroceriesScreen] already uses for packaged groceries, applied
/// to whichever root department in that same tree is Vegetables & Fruits.
///
/// Added 2026-09-30 per explicit request: the admin no longer manages
/// produce through the separate "Vegetable Inventory" module
/// (`inventory.VegetableCategory`, `/api/inventory/vegetable-categories/` —
/// what [CategoryDetailScreen]'s grocery branch and
/// `catalog_providers.vegetableDepartmentsProvider` still read from). Fresh
/// Vegetables & Fruits is now added the same way Groceries is: as its own
/// main category in the Seller Hub tree, with sub-categories and leaf
/// products underneath — so this screen sources from
/// [marketplaceCategoryTreeProvider] / [marketplaceProductsByCategoryProvider]
/// exactly like [SellerHubGroceriesScreen] does, just matched to the
/// "vegetable"/"fruit" root instead of "grocer". [CategoryDetailScreen]'s
/// older Vegetable Inventory-based branch is left in place (unreachable
/// from the UI now that every entry point below routes here) rather than
/// deleted outright, in case the admin ever needs to fall back to it.
class SellerHubVegetablesScreen extends ConsumerStatefulWidget {
  const SellerHubVegetablesScreen({super.key, this.initialCategorySlug});

  final String? initialCategorySlug;

  @override
  ConsumerState<SellerHubVegetablesScreen> createState() => _SellerHubVegetablesScreenState();
}

/// True if [node] or anything in its subtree matches [wantedSlugClean]
/// (already lowercased/underscored) — same deep-link resolution
/// [SellerHubGroceriesScreen] uses.
bool _subtreeContainsSlug(MarketplaceCategory node, String wantedSlugClean) {
  if (node.slug.replaceAll('-', '_').toLowerCase() == wantedSlugClean) return true;
  for (final child in node.children) {
    if (_subtreeContainsSlug(child, wantedSlugClean)) return true;
  }
  return false;
}

class _SellerHubVegetablesScreenState extends ConsumerState<SellerHubVegetablesScreen> {
  int? _selectedRootId;
  int? _selectedSubcategoryId;
  bool _appliedInitialSlug = false;

  /// The AppBar title follows the category shown in the grid (the selected rail item), like the Grocery screen.
  /// Falls back to "Fresh Vegetables & Fruits" while the tree is loading or empty.
  String _screenTitle(List<MarketplaceCategory>? tree) {
    const fallback = 'Fresh Vegetables & Fruits';
    if (tree == null) return fallback;
    final roots = tree.where((r) => r.hasAnyProducts).toList();
    final vegRoot = roots.where((r) {
      final n = r.name.toLowerCase(), s = r.slug.toLowerCase();
      return n.contains('vegetable') || s.contains('vegetable') || n.contains('fruit') || s.contains('fruit');
    }).firstOrNull;
    if (vegRoot == null) return fallback;
    final root = roots.where((r) => r.id == _selectedRootId).firstOrNull ?? vegRoot;
    final subs = root.children.where((c) => c.hasAnyProducts).toList();
    final current = subs.isEmpty
        ? root
        : (subs.where((c) => c.id == _selectedSubcategoryId).firstOrNull ?? subs.first);
    final name = current.name.trim();
    return name.isEmpty ? fallback : name;
  }

  @override
  Widget build(BuildContext context) {
    final treeAsync = ref.watch(marketplaceCategoryTreeProvider);
    final cartItems = ref.watch(cartProvider);

    // Deliberately NOT a Scaffold — same reasoning as
    // SellerHubGroceriesScreen's matching comment (this screen sits inside
    // AppShell's own Scaffold via the ShellRoute; a second Scaffold here
    // would double up on _ScaffoldSlot.floatingActionButton layout/hit-test
    // cycles, the confirmed root cause of an earlier "RenderBox was not
    // laid out" crash elsewhere in this app when a bottomNavigationBar
    // toggled between null and a widget as cart contents changed — exactly
    // what this screen's own cart bar does below).
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          AppBar(
            title: Text(_screenTitle(treeAsync.valueOrNull)),
            backgroundColor: Colors.white,
            foregroundColor: AppColors.textPrimary,
            elevation: 0.5,
          ),
          const DeliveryZoneBanner(),
          Expanded(
            child: treeAsync.when(
              loading: () => const Padding(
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
              error: (err, st) => Center(
                child: ErrorStateWidget(
                  message: 'Could not load Vegetables & Fruits right now. Please try again.',
                  onRetry: () => ref.invalidate(marketplaceCategoryTreeProvider),
                ),
              ),
              data: (tree) {
                final roots = tree.where((r) => r.hasAnyProducts).toList();
                if (roots.isEmpty) {
                  return const Center(
                    child: EmptyStateWidget(
                      title: 'No Vegetables & Fruits Right Now',
                      subtitle: 'The produce catalog is empty at the moment — check back soon.',
                      emoji: '🥦',
                    ),
                  );
                }

                // The "Vegetables & Fruits" main category itself — matched
                // by real name/slug the same keyword-based way the rest of
                // this app already classifies flow types (never a
                // hardcoded id), same convention as
                // SellerHubGroceriesScreen's "grocer" match. Falls back to
                // the first available root only if the admin hasn't
                // created a vegetable/fruit main category in this tree yet.
                final vegetableRoot = roots.where(
                  (r) =>
                      r.name.toLowerCase().contains('vegetable') ||
                      r.slug.toLowerCase().contains('vegetable') ||
                      r.name.toLowerCase().contains('fruit') ||
                      r.slug.toLowerCase().contains('fruit'),
                ).firstOrNull;

                if (vegetableRoot == null) {
                  return const Center(
                    child: EmptyStateWidget(
                      title: 'No Vegetables & Fruits Right Now',
                      subtitle: 'Fresh vegetables and fruits are not available right now. Please check back soon.',
                      emoji: '🥦',
                    ),
                  );
                }
                final defaultRoot = vegetableRoot;

                // Resolve a deep-linked/click-through slug, exactly once —
                // same convention as SellerHubGroceriesScreen.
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

                // The rail is the selected main category's own DIRECT
                // children ("Fresh Vegetables", "Fresh Fruits", "Leafy
                // Greens"...) — never flattened further, same as
                // SellerHubGroceriesScreen.
                final subcategories = selectedRoot.children.where((c) => c.hasAnyProducts).toList();
                final railItems = subcategories.isNotEmpty ? subcategories : [selectedRoot];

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

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 78,
                      color: Colors.white,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: railItems
                            .map(
                              (dept) => _DepartmentRailTile(
                                label: dept.name,
                                image: dept.image,
                                selected: dept.id == effectiveSubcategoryId,
                                onTap: () => setState(() => _selectedSubcategoryId = dept.id),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    Expanded(
                      child: _DepartmentProductGrid(
                        key: ValueKey(selectedSubcategory.id),
                        departmentId: selectedSubcategory.id,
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
  const _DepartmentProductGrid({super.key, required this.departmentId});

  final int departmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageAsync = ref.watch(marketplaceProductsByCategoryProvider(departmentId));

    return pageAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          children: [
            ShimmerCard(height: 140),
            SizedBox(height: 12),
            ShimmerCard(height: 140),
          ],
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
                    Expanded(child: RepaintBoundary(child: ProductCard(service: items[i]))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: hasSecond
                          ? RepaintBoundary(child: ProductCard(service: items[i + 1]))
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
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + MediaQuery.paddingOf(context).bottom),
            children: rows,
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
                              semanticIcon: Icons.eco_rounded,
                            )
                          : const Icon(Icons.eco_rounded, color: AppColors.groceryGreenDark, size: 26),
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
