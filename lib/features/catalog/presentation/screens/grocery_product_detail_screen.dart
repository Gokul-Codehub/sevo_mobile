import '../../../booking/domain/cart_warehouse.dart' show kMarketplaceCartIdOffset;
import '../../../prebooking/data/prebooking_repository.dart' show isPreBookableProvider;
import '../../../prebooking/presentation/more_than_stock.dart';
import '../../domain/recently_viewed.dart';
import '../../../../shared/layout/responsive.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/image_url_helper.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../booking/domain/cart_notifier.dart';
import '../../data/marketplace_catalog_repository.dart';
import '../../data/recipe_models.dart';
import '../../domain/catalog_models.dart';
import '../../domain/catalog_providers.dart';
import '../widgets/product_card.dart';
import '../widgets/product_suggestions.dart';
import '../widgets/notify_me_button.dart';
import '../widgets/product_reviews_section.dart';
import '../../../../core/navigation/safe_back.dart';
import 'package:calservices_customer/shared/widgets/nav_space.dart';

part 'grocery_product_detail_screen_part2.dart';

// Product page palette (matches the redesigned cart / bookings / services).
const Color _gpHero = Color(0xFFF4F6F4);
const Color _gpCream = Color(0xFFF4F6F4);
const Color _gpGrey = AppColors.swatch6B7788;
const Color _gpGreen = Color(0xFF157038); // matches the category page Add button
// Offer colors — same golden yellow / amber orange the home page uses.
const Color _gpOfferYellow = AppColors.swatchF9C93A;
const Color _gpOfferOrange = AppColors.warning;
const Color _gpOfferDeep = Color(0xFFD97706);
const Color _gpGreenDark =Color(0xFF10612F); // matches the Go to Cart pill

/// Dedicated product page for groceries, vegetables and fruits —
/// deliberately SEPARATE from [ServiceDetailScreen].
///
/// Added 2026-09-28 per explicit correction: the first pass routed grocery
/// items into [ServiceDetailScreen], which is right for a scheduled service
/// (AC repair, electrician...) but wrong for a packaged product — that
/// screen shows "What's Included" / "How It Works" / "Tools & Products We
/// Use" sections that make no sense for a bag of atta or a kilo of tomatoes.
/// This screen instead follows the quick-commerce product-page convention
/// (Blinkit/Zepto/Amazon-style) the user pointed to: image, rating, title,
/// weight/unit, price with MRP + discount, a category info row, and a
/// "Similar Products" strip below — no service-only sections at all.
///
/// Only ever renders fields the backend actually sent — no fabricated
/// attribute chips (shelf life, milling process, etc.) that this app's data
/// model has no real source for.
class GroceryProductDetailScreen extends ConsumerWidget {
  const GroceryProductDetailScreen({
    super.key,
    required this.productSlug,
    this.initialProduct,
  });

  final String productSlug;
  final ServiceItem? initialProduct;

  Widget _notFound(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Column(
        children: [
          AppBar(backgroundColor: Colors.white, foregroundColor: AppColors.textPrimary, elevation: 0.5),
          Expanded(
            child: Center(
              // A product the store has hidden (no sellable stock yet) answers "not found"; to a customer that reads as
              // a broken link, so say plainly that it is unavailable and point to the shop.
              child: EmptyStateWidget(
                title: 'Currently unavailable',
                subtitle: "This product isn't available right now. It may be out of stock. Please check back soon or browse other items.",
                emoji: '🛒',
                actionLabel: 'Browse groceries',
                action: () => context.go('/groceries'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Every grocery/vegetable/fruit product this app shows anywhere is
    // already fully loaded client-side (Vegetable Inventory, Grocery Hub
    // bestsellers, and Seller Hub Marketplace items are all fetched as full
    // lists, never lazily by slug) — the `extra: service` navigation always
    // carries the real object, so there is no separate detail fetch here,
    // matching how ServiceDetailScreen already treats `initialService` as
    // authoritative once present.
    final product = initialProduct;
    if (product == null) {
      // A Home Studio / banner tap carries only the product's key (id or slug), not the product itself: look it up.
      final looked = ref.watch(marketplaceProductByKeyProvider(productSlug));
      return looked.when(
        loading: () => Container(
          color: Colors.white,
          child: Column(
            children: [
              AppBar(backgroundColor: Colors.white, foregroundColor: AppColors.textPrimary, elevation: 0.5),
              const Expanded(child: ProductPageSkeleton()),
            ],
          ),
        ),
        error: (_, __) => _notFound(context),
        data: (p) {
          if (p == null) return _notFound(context);
          final item = p.toServiceItem();
          return RecordRecentView(item: item, child: _GroceryProductDetailBody(product: item));
        },
      );
    }
    // Counts as "viewed" for Home's Recently Viewed section.
    return RecordRecentView(item: product, child: _GroceryProductDetailBody(product: product));
  }
}

class _GroceryProductDetailBody extends ConsumerStatefulWidget {
  const _GroceryProductDetailBody({required this.product});

  final ServiceItem product;

  @override
  ConsumerState<_GroceryProductDetailBody> createState() => _GroceryProductDetailBodyState();
}

class _GroceryProductDetailBodyState extends ConsumerState<_GroceryProductDetailBody> {
  /// Which unit/variant of this product is currently shown. Null means the
  /// product the customer opened. Switching units only swaps what this page
  /// renders (price, image, stock, description, cart line) — no navigation.
  int? _selectedVariantId;

  /// Builds the cart/display [ServiceItem] for a sibling unit, borrowing the
  /// category context the (sparser) sibling payload doesn't carry.
  ServiceItem _variantItem(MarketplaceProduct v, ServiceItem base) {
    final s = v.toServiceItem();
    return ServiceItem(
      id: s.id,
      title: s.title,
      slug: s.slug,
      price: s.price,
      discountedPrice: s.discountedPrice,
      unit: s.unit,
      description: s.description,
      rating: base.rating,
      reviewCount: base.reviewCount,
      categoryId: base.categoryId,
      categoryName: base.categoryName ?? s.categoryName,
      categorySlug: s.categorySlug,
      imageUrl: s.imageUrl ?? base.imageUrl,
      inStock: s.inStock,
      maxQuantity: s.maxQuantity,
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.product;

    // Seller Hub detail (variants, full gallery, specs) loads in the
    // background; the page paints instantly from the list data in [base].
    final sellerHubId = base.slug.startsWith('seller-hub-')
        ? int.tryParse(base.slug.substring('seller-hub-'.length))
        : null;
    final detailAsync = sellerHubId != null ? ref.watch(marketplaceProductDetailProvider(sellerHubId)) : null;
    final enrichedProduct = detailAsync?.valueOrNull;
    // True only while the seller's full record is still on its way: the pack size is not known yet, so the page shows
    // a dash instead of flashing "Standard Pack" and then switching to the real size.
    final detailPending = detailAsync != null && detailAsync.isLoading && enrichedProduct == null;
    final hasUnits = enrichedProduct != null && enrichedProduct.hasSelectableVariants;
    MarketplaceProduct? selectedVariant;
    if (hasUnits) {
      final wanted = _selectedVariantId ?? enrichedProduct!.id;
      selectedVariant = enrichedProduct!.variants.where((v) => v.id == wanted).firstOrNull;
    }
    final switched = selectedVariant != null && selectedVariant.id != enrichedProduct!.id;
    final ServiceItem product = switched ? _variantItem(selectedVariant!, base) : base;
    final MarketplaceProduct? activeSource = switched ? selectedVariant : enrichedProduct;
    // The size shown under the name and in the "Pack" cell. The page first paints from the list item (a search card
    // carries no unit), so once the seller's full product has loaded ITS unit / pack size / variant label wins.
    final sourceUnit = (activeSource?.toServiceItem().unit ?? '').trim();
    final packText = sourceUnit.isNotEmpty ? sourceUnit : product.displayUnit;
    // Reviews belong to the real Seller Hub product; any size in the family resolves to the same reviews.
    final int? reviewProductId = activeSource?.id ?? (product.id > 800000000 && product.id <= 899999999 ? product.id - 800000000 : null);
    var galleryUrls = activeSource?.galleryImages ?? const <String>[];
    if (galleryUrls.isEmpty && (product.imageUrl ?? '').isNotEmpty) galleryUrls = [product.imageUrl!];

    // Added 2026-09-28 — temporary diagnostic for a reported "product page
    // shows empty" bug that couldn't be reproduced from code review alone.
    // Debug-only (AppLogger.d is a no-op in release builds): logs exactly
    // which fields this specific product actually arrived with, so the
    // console output from a live repro pinpoints what's null/empty instead
    // of guessing again.
    AppLogger.d('[GROCERY-DETAIL]',
        'id=${product.id} title="${product.title}" slug=${product.slug} '
        'imageUrl=${product.imageUrl} price=${product.price} '
        'discountedPrice=${product.discountedPrice} rating=${product.rating} '
        'categoryId=${product.categoryId} categorySlug=${product.categorySlug} '
        'categoryName=${product.categoryName} inStock=${product.inStock} '
        'maxQuantity=${product.maxQuantity} '
        'descLen=${(product.description ?? '').length} '
        'shortDescLen=${(product.shortDescription ?? '').length}');

    // Fixed 2026-09-28: a product screenshotted mid-bug-report showed a
    // struck-through price and an "Out of Stock" pill but nothing else —
    // proof `initialProduct` WAS non-null (price/stock rendered fine) and
    // the real cause is upstream data missing its title, i.e. a genuinely
    // incomplete catalog record (seed/import data, or one still pending
    // admin completion), not a routing or navigation defect. Rendering the
    // normal layout with an empty title, no image and no description reads
    // exactly like "the page is empty" even though it isn't literally
    // blank. Catching that here and showing one clear, honest state is
    // better than a page that quietly renders almost nothing.
    if (product.title.trim().isEmpty) {
      AppLogger.d('[GROCERY-DETAIL]', 'product id=${product.id} has a blank title — showing incomplete-data state');
      // Deliberately NOT a Scaffold — see the comment on the main return
      // below for why.
      return Container(
        color: Colors.white,
        child: Column(
          children: [
            AppBar(backgroundColor: Colors.white, foregroundColor: AppColors.textPrimary, elevation: 0.5),
            Expanded(
              child: Center(
                child: EmptyStateWidget(
                  title: 'Product Details Unavailable',
                  subtitle: 'This product is missing details right now. Please check back soon.',
                  emoji: '📦',
                ),
              ),
            ),
          ],
        ),
      );
    }

    final cartItems = ref.watch(cartProvider);
    final inCartItem = cartItems.where((i) => i.service.id == product.id).firstOrNull;
    final quantityInCart = inCartItem?.quantity ?? 0;

    // Fixed 2026-10-08 ("the description and all other details of the
    // product has not been shown" — compared against sevo.co.in's own
    // "About this item" card for the same Seller Hub Marketplace product):
    // `initialProduct` only ever carries LIST-endpoint data (see this
    // screen's own doc comment on why there's no separate detail fetch by
    // default) — and the vendor's list endpoint doesn't include the
    // seller's free-form `specs` rows (Health Benefits, Disclaimer,
    // Customer Care Details, Country of Origin, etc.), only the single
    // `GET /marketplace/products/<id>/` detail call does. This fetches
    // that detail in the background — same progressive-enhancement
    // pattern as the "Similar Products" strip below — and swaps in its
    // richer combined description once it arrives, without blocking the
    // instant paint from initialProduct.
    final effectiveDescription = activeSource?.toServiceItem().description ??
        enrichedProduct?.toServiceItem().description ??
        product.description ??
        product.shortDescription;

    // Best-effort "Similar Products" — same catalog-category lookup
    // ServiceDetailScreen already uses. Some grocery sources (Seller Hub
    // Marketplace, Grocery Hub bestsellers) have a categoryId outside this
    // catalog's own id space, so this can legitimately come back empty —
    // the section just doesn't render rather than showing wrong items.
    final rawRelatedAsync = product.categoryId != null
        ? ref.watch(categoryServicesProvider(CategoryServicesParam(
            categoryId: product.categoryId,
            categorySlug: product.categorySlug ?? '',
          )))
        : null;

    // Fixed 2026-09-28 per explicit report ("not all other products/
    // vegetable been shown" — Fenugreek Leaves showing an unrelated
    // packaged item and a melon as "Similar Products"): `categoryId` here
    // is the broad admin Category (the whole "Groceries" bucket this
    // Package sits under), not the specific Vegetable Inventory department
    // (e.g. "Fresh Vegetables") this produce item actually belongs to.
    // Fetching by categoryId alone returns every item in that broad
    // bucket, which is exactly the two visually unrelated products that
    // showed up. When this product carries a real vegetable category,
    // narrow the fetched list down to that same DEPARTMENT (not the exact
    // same leaf category — [vegetableCategorySlug] is this specific
    // product's own narrow leaf node, e.g. "Fenugreek Leaves" itself, so
    // matching it exactly returned nothing else at all, which is why the
    // whole section vanished the first time this was fixed). Matching by
    // [ServiceItem.vegetableDepartmentName] — the same department-level
    // grouping [groupServiceItemsByDepartment] already uses for the
    // Vegetable Inventory browse rail — correctly surfaces other leafy
    // greens instead. Otherwise (Seller Hub Marketplace / Grocery Hub
    // items, which have no vegetable category concept) keep the broader
    // category match as before.
    final relatedAsync = rawRelatedAsync?.whenData((items) {
      final wantedDept = product.vegetableDepartmentName?.trim().toLowerCase();
      if (wantedDept == null || wantedDept.isEmpty) return items;
      return items.where((i) => (i.vegetableDepartmentName?.trim().toLowerCase() ?? '') == wantedDept).toList();
    });

    // Deliberately NOT a Scaffold. Fixed 2026-09-28 — the confirmed root
    // cause of the reported crash log ("RenderBox was not laid out:
    // RenderDecoratedBox... Failed assertion: line 2251 pos 12: 'hasSize'"):
    // this screen sits inside AppShell's own Scaffold via the ShellRoute
    // (every screen under the ShellRoute does), and it was ALSO building a
    // second, nested Scaffold of its own here — two Scaffolds means two
    // competing FAB-slot RenderObjects in the same tree, which is the exact
    // "RenderBox was not laid out" / "Cannot hit test a render box that has
    // never been laid out" race already diagnosed and fixed on
    // CategoryDetailScreen (see that screen's matching doc comment) and
    // applied to SellerHubGroceriesScreen — just never applied here until
    // now. The failed layout throws mid-build, which is exactly why the
    // page LOOKED empty even when real product data (price, stock status)
    // had already rendered — the crash took down the rest of the subtree
    // after those first widgets painted. SliverAppBar only needs a
    // Navigator (for the back button), not a Scaffold, so it still works
    // exactly the same inside a plain CustomScrollView.
    final cartCount = cartItems.fold<int>(0, (sum, i) => sum + i.quantity);
    final showTag = product.hasDiscount && product.discountPercent != null;
    final categoryLabel = (product.categoryName ?? '').trim();

    // Stat strip cells — only real fields the backend actually sent.
    final statCells = <({String value, String label})>[
      (value: packText.isEmpty ? (detailPending ? '—' : 'Standard Pack') : packText, label: 'Pack'),
      if (showTag) (value: '${product.discountPercent}%', label: 'Discount'),
      (value: product.inStock ? 'In stock' : 'Sold out', label: 'Availability'),
    ];

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 360,
                  pinned: true,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  backgroundColor: _gpHero,
                  surfaceTintColor: Colors.transparent,
                  automaticallyImplyLeading: false,
                  leadingWidth: 64,
                  leading: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Center(
                      child: _RoundIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back',
                        onTap: () => context.goBack(),
                      ),
                    ),
                  ),
                  // The rounded white sheet that rises over the photo.
                  bottom: PreferredSize(
                    preferredSize: const Size.fromHeight(24),
                    child: Container(
                      height: 24,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                      ),
                    ),
                  ),
                  flexibleSpace: FlexibleSpaceBar(
                    background: Container(
                      color: _gpHero,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Padding(
                            // Photo runs behind the sheet's rounded corners, so the
                            // corners show the photo (not a grey gap).
                            padding: EdgeInsets.zero,
                            child: _ProductGallery(
                              key: ValueKey('gallery-${product.id}'),
                              urls: galleryUrls,
                              product: product,
                            ),
                          ),
                          if (showTag)
                            Positioned(
                              left: 0,
                              bottom: 28,
                              child: _DiscountTag(percent: product.discountPercent!),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title + rating
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                product.title,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                  height: 1.25,
                                ),
                              ),
                            ),
                            if (product.rating > 0) ...[
                              const SizedBox(width: 12),
                              _RatingBadge(rating: product.rating, reviewCount: product.reviewCount),
                            ],
                          ],
                        ),
                        // "More from <brand>": opens the brand-wise grid of every product of this brand.
                        if ((activeSource?.brand ?? '').trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => context.push('/brand/${Uri.encodeComponent(activeSource!.brand!.trim())}'),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'More from ${activeSource!.brand!.trim()}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.groceryGreen),
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.groceryGreen),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (packText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            packText,
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                          ),
                        ],
                        if (categoryLabel.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  categoryLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, color: _gpGrey, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),

                        // Price
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '\u20b9${product.effectivePrice}',
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: _gpGreen),
                            ),
                            if (product.hasDiscount) ...[
                              const SizedBox(width: 10),
                              Text(
                                'MRP \u20b9${product.price}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textHint,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (showTag) ...[
                          const SizedBox(height: 3),
                          Text(
                            '${product.discountPercent}% OFF on MRP',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gpOfferDeep),
                          ),
                        ],
                        const SizedBox(height: 3),
                        const Text(
                          'Inclusive of all taxes',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textHint),
                        ),
                        const SizedBox(height: 16),

                        _StatStrip(cells: statCells),

                        // Stock note
                        if (!product.inStock) ...[
                          const SizedBox(height: 12),
                          _InfoRow(icon: Icons.remove_shopping_cart_outlined, text: 'Currently out of stock', color: AppColors.error),
                        ] else if (product.maxQuantity > 0 && product.maxQuantity <= 5) ...[
                          const SizedBox(height: 12),
                          _InfoRow(icon: Icons.inventory_2_outlined, text: 'Only ${product.maxQuantity} left in stock', color: AppColors.warning),
                          NeedMoreLink(service: product),
                        ],

                        // Choose unit — sibling units of the SAME product live
                        // here, above the description, and switch in place.
                        if (hasUnits) ...[
                          const SizedBox(height: 18),
                          _UnitSelector(
                            variants: enrichedProduct!.variants,
                            selectedId: selectedVariant?.id ?? enrichedProduct.id,
                            attributeName: enrichedProduct.variantAttributeName,
                            onSelect: (id) => setState(() => _selectedVariantId = id),
                          ),
                        ],

                        // Description — real admin/seller-entered copy only.
                        if ((effectiveDescription ?? '').trim().isNotEmpty) ...[
                          const SizedBox(height: 20),
                          const Divider(height: 1, thickness: 1, color: Color(0xFFEEF1EF)),
                          const SizedBox(height: 20),
                          _AboutItemTeaser(
                            text: effectiveDescription!.trim(),
                            onSeeDetails: () => _showAboutSheet(context, product, effectiveDescription!.trim(), galleryUrls),
                          ),
                        ],

                        // Recipes & Meal Ideas — only when the seller enabled it
                        // for this product and recipes actually exist.
                        if (enrichedProduct != null && enrichedProduct.showRecipes && enrichedProduct.recipes.isNotEmpty) ...[
                          const SizedBox(height: 26),
                          _RecipesRail(productTitle: product.title, recipes: enrichedProduct.recipes),
                        ],

                        // Ratings & reviews of the real Seller Hub product (not the cart id, which is offset).
                        if (reviewProductId != null) ...[
                          const SizedBox(height: 26),
                          ProductReviewsSection(productId: reviewProductId),
                        ],

                        if (sellerHubId != null) ...[
                          // Marketplace products: siblings first, then the same brand / seller, then the parent category.
                          if (activeSource != null) ...[
                            const SizedBox(height: 26),
                            const _SectionHeading('You may also like'),
                            const SizedBox(height: 12),
                            ProductSuggestionsGrid(
                              suggestionKey: (
                                productId: product.id,
                                categoryId: activeSource.categoryId,
                                brand: (activeSource.brand ?? '').trim(),
                              ),
                            ),
                          ],
                        ] else if (relatedAsync != null) ...[
                          const SizedBox(height: 26),
                          const _SectionHeading('Similar Products'),
                          const SizedBox(height: 12),
                          _SimilarProductsGrid(relatedAsync: relatedAsync, currentId: product.id),
                        ],
                        const SizedBox(height: 90),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          _buildCartBar(context, ref, product, quantityInCart, cartCount),
        ],
      ),
    );
  }

  Widget _buildCartBar(BuildContext context, WidgetRef ref, ServiceItem product, int quantityInCart, int cartCount) {
    return AboveNavBar(
      color: Colors.white,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [BoxShadow(color: AppColors.green900.withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, -4))],
        ),
        child: _BottomActions(product: product, quantityInCart: quantityInCart, cartCount: cartCount),
      ),
    );
  }
}

/// Renders the combined "About this product" text (real description +
/// specs + storage + shelf life — see [MarketplaceProduct._combinedDescription])
/// with seller-entered label lines (e.g. "Health Benefits", "Shelf Life",
/// "Country of Origin") shown bold, and their value line(s) right after
/// shown in a lighter/regular weight — added 2026-10-08 per feedback that
/// the flat text lost that label/value structure entirely.
class _ProductAboutSection extends StatelessWidget {
  const _ProductAboutSection({required this.text, this.showHeading = true});

  final String text;
  final bool showHeading;

  static const Set<String> _knownLabels = {
    'health benefits',
    'description',
    'unit',
    'shelf life',
    'disclaimer',
    'customer care details',
    'country of origin',
    'storage',
    'storage temperature',
    'product details',
    'key features',
    'features',
    'key benefits',
    'benefits',
    'how to use',
    'directions',
    'usage',
    'safety information',
    'safety',
    'precautions',
    'warnings',
    'ingredients',
    'nutritional information',
    'nutrition',
    'specifications',
    'manufacturer',
    'care instructions',
  };

  /// Sections whose lines are a list of points (each line gets its own marker).
  static const Set<String> _listLabels = {
    'key features', 'features', 'key benefits', 'benefits', 'health benefits',
    'safety information', 'safety', 'precautions', 'warnings',
  };

  static String _norm(String line) => line.trim().toLowerCase().replaceAll(RegExp(r':$'), '').trim();
  static bool _isLabelLine(String line) => _knownLabels.contains(_norm(line));

  /// "Brand: Femi9" - a label with its value.
  static final RegExp _leadIn = RegExp(r'^([A-Za-z][A-Za-z0-9 &/().,\-]{1,40}):\s+(.+)$');
  static final RegExp _bullet = RegExp(r'^[-•*]\s+(.+)$');
  static final RegExp _numbered = RegExp(r'^(\d{1,2})[.)]\s+(.+)$');

  static const _body = TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppColors.textSecondary, height: 1.5);
  static const _strong = TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary, height: 1.5);

  static IconData _iconFor(String label) {
    switch (_norm(label)) {
      case 'product details':
      case 'specifications':
        return Icons.inventory_2_outlined;
      case 'key features':
      case 'features':
      case 'key benefits':
        return Icons.auto_awesome_outlined;
      case 'description':
        return Icons.notes_rounded;
      case 'how to use':
      case 'directions':
      case 'usage':
        return Icons.touch_app_outlined;
      case 'safety information':
      case 'safety':
      case 'precautions':
      case 'warnings':
        return Icons.health_and_safety_outlined;
      case 'health benefits':
      case 'benefits':
        return Icons.favorite_border_rounded;
      case 'storage':
      case 'storage temperature':
        return Icons.kitchen_outlined;
      case 'shelf life':
        return Icons.schedule_rounded;
      case 'country of origin':
        return Icons.public_rounded;
      case 'ingredients':
      case 'nutritional information':
      case 'nutrition':
        return Icons.eco_outlined;
      case 'customer care details':
        return Icons.support_agent_rounded;
      case 'disclaimer':
        return Icons.info_outline_rounded;
      default:
        return Icons.label_outline_rounded;
    }
  }

  static Widget _marker(IconData icon, Color color) =>
      Padding(padding: const EdgeInsets.only(top: 3, right: 9), child: Icon(icon, size: 15, color: color));

  Widget _bulletRow(String text, {required bool safety}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _marker(safety ? Icons.info_outline_rounded : Icons.check_circle_rounded, safety ? const Color(0xFFB7791F) : _gpGreen),
          Expanded(child: Text(text, style: _body)),
        ]),
      );

  Widget _stepRow(String n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(right: 10, top: 1),
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: _gpGreen, shape: BoxShape.circle),
            child: Text(n, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          Expanded(child: Text(text, style: _body)),
        ]),
      );

  /// "Label: value" as a small grey label with the value under it - reads cleanly for both short values ("India") and
  /// long ones (a company address) and lines up on one left edge.
  Widget _leadRow(String lead, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            lead.toUpperCase(),
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.textHint, height: 1.3),
          ),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary, height: 1.45)),
        ]),
      );

  /// A short title-like line inside a section ("Flavour", "Seller Details"): shown as a small green sub-heading.
  static bool _isSubheading(String l) {
    if (l.length > 26 || RegExp(r'[.:;,!?\d]').hasMatch(l)) return false;
    final words = l.split(RegExp(r'\s+'));
    return words.length <= 3 && words.every((w) => w.isNotEmpty && w[0] == w[0].toUpperCase());
  }

  Widget _subheading(String l) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Row(children: [
          Container(width: 3, height: 12, decoration: BoxDecoration(color: _gpGreen, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 7),
          Text(l, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _gpGreen, letterSpacing: 0.2)),
        ]),
      );

  /// Label / value pairs as a clean two-column table with hairline dividers.
  Widget _table(List<({String label, String value})> rows) => Column(children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1, thickness: 1, color: Color(0xFFE6EDE8)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 4, child: Text(rows[i].label, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4))),
              const SizedBox(width: 12),
              Expanded(flex: 6, child: Text(rows[i].value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary, height: 1.4))),
            ]),
          ),
        ],
      ]);

  Widget _sectionBody(String label, List<String> body) {
    final key = _norm(label);
    final isList = _listLabels.contains(key);
    final safety = key == 'safety information' || key == 'safety' || key == 'precautions' || key == 'warnings';

    // Every line is "Label: value" -> a table.
    if (body.length >= 2 && body.every((l) => _leadIn.hasMatch(l) && !_bullet.hasMatch(l))) {
      return _table([
        for (final l in body) (label: _leadIn.firstMatch(l)!.group(1)!, value: _leadIn.firstMatch(l)!.group(2)!),
      ]);
    }
    // One long paragraph -> collapsible.
    if (body.length == 1 && !_bullet.hasMatch(body.first) && !_numbered.hasMatch(body.first) && !_leadIn.hasMatch(body.first)) {
      return _ExpandableText(text: body.first, style: _body);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final l in body)
        if (_numbered.hasMatch(l))
          _stepRow(_numbered.firstMatch(l)!.group(1)!, _numbered.firstMatch(l)!.group(2)!)
        else if (_bullet.hasMatch(l))
          _bulletRow(_bullet.firstMatch(l)!.group(1)!, safety: safety)
        else if (isList)
          _bulletRow(l, safety: safety)
        else if (_leadIn.hasMatch(l))
          _leadRow(_leadIn.firstMatch(l)!.group(1)!, _leadIn.firstMatch(l)!.group(2)!)
        else if (body.length > 1 && _isSubheading(l))
          _subheading(l)
        else
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(l, style: _body)),
    ]);
  }

  Widget _card({required IconData icon, required String title, required Widget child}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: const Color(0xFFF6F9F7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE4ECE7)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(color: _gpGreen.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, size: 16, color: _gpGreen),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary))),
          ]),
          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE4ECE7)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    // Lines before the first known heading are free-form description; everything after a heading belongs to it.
    final intro = <String>[];
    final sections = <({String label, List<String> body})>[];
    for (final line in lines) {
      if (_isLabelLine(line)) {
        sections.add((label: line.replaceAll(RegExp(r':$'), '').trim(), body: <String>[]));
      } else if (sections.isEmpty) {
        intro.add(line);
      } else {
        sections.last.body.add(line);
      }
    }

    final quick = <({String label, String value})>[];
    final cards = <Widget>[];
    for (final s in sections) {
      if (s.body.isEmpty) continue;
      final isShort = s.body.length == 1 &&
          s.body.first.length <= 36 &&
          _norm(s.label) != 'description' &&
          !_numbered.hasMatch(s.body.first) &&
          !_bullet.hasMatch(s.body.first);
      if (isShort) {
        quick.add((label: s.label, value: s.body.first));
      } else {
        cards.add(_card(icon: _iconFor(s.label), title: s.label, child: _sectionBody(s.label, s.body)));
      }
    }

    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeading) ...[
            const _SectionHeading('About this item'),
            const SizedBox(height: 12),
          ],
          if (intro.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _sectionBody('intro', intro),
            ),
          if (quick.isNotEmpty) _card(icon: Icons.bolt_rounded, title: 'At a glance', child: _table(quick)),
          ...cards,
        ],
      ),
    );
  }
}
