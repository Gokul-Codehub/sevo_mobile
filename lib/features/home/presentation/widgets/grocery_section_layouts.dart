import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/storefront_routes.dart';
import '../../../../shared/layout/responsive.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../../shared/navigation/admin_link_resolver.dart';
import '../../../catalog/domain/catalog_models.dart';
import '../../../catalog/presentation/widgets/product_card.dart';
import '../../../catalog/data/marketplace_catalog_repository.dart';
import '../../data/homepage_repository.dart';
import '../../domain/grocery_section_layout.dart';
import 'studio_title.dart';

part 'grocery_section_layouts_part2.dart';

/// Grocery Home Section Builder — Layout Resolver.
///
/// Added 2026-10-05, extended the same day to all 12 layouts the spec
/// defines. Replaces the old `_CuratedGrocerySectionCarousel` (which only
/// ever knew "horizontal" vs "grid"): this widget is the single place that
/// decides which concrete layout widget renders a given admin section, so a
/// future layout means adding one `case` in [_ProductDrivenSection] or
/// [_CategoryDiscoverySection] below — never growing a single giant
/// widget's conditional branches.
///
/// Every layout falls into exactly one of two data sources, decided once
/// here by [GrocerySectionLayoutX.isCategoryDiscovery]:
///   - PRODUCT-DRIVEN (9 layouts): the section's picked category ids select
///     real Seller Hub Marketplace *products* (merged/deduped across every
///     picked id, same as before). Handled by [_ProductDrivenSection].
///   - CATEGORY-DISCOVERY (2 layouts: Category Tile Grid, Circular Category
///     Rail): the section's picked category ids ARE the things shown — real
///     Seller Hub *departments* (name, admin-uploaded image, real product
///     count), not their products. Handled by [_CategoryDiscoverySection].
/// Both paths share the same admin-configured `title`/`category_ids`/
/// `maxProducts` fields on [MobileGrocerySection] — a category id just means
/// something different depending which data source its layout reads from.
class GrocerySectionResolver extends ConsumerWidget {
  const GrocerySectionResolver({super.key, required this.section});

  final MobileGrocerySection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (section.layout.isCategoryDiscovery) {
      return _CategoryDiscoverySection(section: section);
    }
    return _ProductDrivenSection(section: section);
  }
}

/// Fetching, merge/dedupe across the section's picked category ids, and the
/// loading/error/empty rules are all shared across every product-driven
/// layout, done once here — no layout duplicates this.
class _ProductDrivenSection extends ConsumerWidget {
  const _ProductDrivenSection({required this.section});

  final MobileGrocerySection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Added 2026-10-05 (Phase B, layout-aware config): "Specific Products"
    // source mode resolves an admin-curated, order-preserving id list
    // instead of merging by category — see MobileGrocerySection.productIds'
    // doc comment. Every section saved before this field existed has an
    // empty productIds and falls straight through to the original
    // category-merge path, unchanged.
    final productsAsync = section.usesSpecificProducts
        ? ref.watch(marketplaceProductsByIdsProvider(section.productIds.join(',')))
        : ref.watch(marketplaceMergedProductsProvider(section.categoryIds.join(',')));

    return productsAsync.when(
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(section.title, section: section),
          const SizedBox(height: 12),
          const SizedBox(height: 308, child: _HorizontalShimmerRow(height: 308)),
        ],
      ),
      // Catalog API failed for this section — never crash, never show fake
      // data, just hide this one section. The rest of Home keeps working.
      error: (err, st) => const SizedBox.shrink(),
      data: (products) {
        if (products.isEmpty) return const SizedBox.shrink();
        // Performance rule: never render more than the admin's configured
        // cap, however many products the merge turned up.
        final capped = products.length > section.maxProducts
            ? products.sublist(0, section.maxProducts)
            : products;
        final items = capped.map((p) => p.toServiceItem()).toList();

        switch (section.layout) {
          case GrocerySectionLayout.grid3:
            return _ProductGridLayout(
              section: section,
              items: items,
              crossAxisCount: 3,
            );
          case GrocerySectionLayout.grid2:
            return _ProductGridLayout(
              section: section,
              items: items,
              crossAxisCount: 2,
            );
          case GrocerySectionLayout.compactList:
            return _CompactListLayout(section: section, items: items);
          case GrocerySectionLayout.quickAddList:
            return _QuickAddListLayout(section: section, items: items);
          case GrocerySectionLayout.featuredHero:
            return _FeaturedHeroLayout(section: section, items: items);
          case GrocerySectionLayout.dealCards:
            return _DealCardsLayout(section: section, items: items);
          case GrocerySectionLayout.bannerProductRail:
            return _BannerProductRailLayout(section: section, items: items);
          case GrocerySectionLayout.splitFeatured:
            return _SplitFeaturedLayout(section: section, items: items);
          case GrocerySectionLayout.masonry:
            return _MasonryLayout(title: section.title, section: section, items: items);
          case GrocerySectionLayout.horizontalCarousel:
          default:
            // Covers horizontalCarousel plus any future layout this mobile
            // build doesn't know how to render yet (see
            // GrocerySectionLayout.isImplemented) — the section still shows
            // something real rather than disappearing.
            return _HorizontalCarouselLayout(section: section, items: items);
        }
      },
    );
  }
}

/// Where a section's "See All" should go: the browse screen already opened on
/// that section's own department (its picked categories, or — for a
/// "Specific Products" section — the categories of its picked products). It
/// used to always open the general page, which defaults to Grocery & Staples.
/// Falls back to the general page when nothing can be resolved.
String _seeAllRoute(WidgetRef ref, MobileGrocerySection? section) {
  const general = '/groceries/seller-hub';
  if (section == null) return general;
  final tree = ref.read(marketplaceCategoryTreeProvider).valueOrNull;
  if (tree == null) return general;

  var ids = section.categoryIds;
  if (ids.isEmpty && section.productIds.isNotEmpty) {
    final products = ref
        .read(marketplaceProductsByIdsProvider(section.productIds.join(',')))
        .valueOrNull;
    ids = [
      for (final p in products ?? const <MarketplaceProduct>[])
        if (p.categoryId != null) p.categoryId!,
    ];
  }
  final resolved = _resolveSectionCategories(tree, ids);
  if (resolved.isEmpty) return general;
  final first = resolved.first;
  return StorefrontRoutes.groceryCategory(first.category.slug, vegetable: first.isVegetableRoot);
}

/// Blinkit-style "See all products" bar shown under a section's products when
/// the admin ticked "See All link": a full-width pale pill with three small,
/// slightly tilted product photos, the label and an arrow. Opens the section's
/// own category (see [_seeAllRoute]).
class _SeeAllProductsBar extends ConsumerWidget {
  const _SeeAllProductsBar({required this.section, required this.items});

  final MobileGrocerySection? section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = section;
    if (s == null || !s.showSeeAll || items.isEmpty) return const SizedBox.shrink();
    final thumbs = items.where((i) => (i.imageUrl ?? '').isNotEmpty).take(3).toList();
    const tilt = [-0.18, 0.0, 0.18];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push(_seeAllRoute(ref, s)),
        child: Container(
          height: 58,
          decoration: BoxDecoration(
            color: const Color(0xFFF4F6FB),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE3E7F0), width: 0.8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (thumbs.isNotEmpty) ...[
                SizedBox(
                  width: 34.0 + (thumbs.length - 1) * 20,
                  height: 40,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var i = 0; i < thumbs.length; i++)
                        Positioned(
                          left: i * 20.0,
                          top: 3,
                          child: Transform.rotate(
                            angle: tilt[i],
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFE3E7F0), width: 0.8),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: AppRemoteImage(
                                imageUrl: thumbs[i].imageUrl,
                                rawPath: thumbs[i].imageUrl,
                                title: thumbs[i].title,
                                width: 34,
                                height: 34,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
              ],
              const Text(
                'See all products',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(Icons.arrow_right_rounded, size: 26, color: AppColors.navy),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends ConsumerWidget {
  const _SectionTitle(this.title, {this.showSeeAll = false, this.section});
  final String title;

  /// The section this title belongs to — used to point "See All" at that
  /// section's own department (see [_seeAllRoute]).
  final MobileGrocerySection? section;

  // "See All" display checkbox (Phase B). Opens the browse screen on this
  // section's own category, or the general page when that can't be resolved.
  final bool showSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: StudioTitle(
              text: title,
              imageUrl: section?.titleImageUrl ?? '',
              font: section?.titleFont ?? '',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared horizontal product strip used by both Horizontal Carousel and
/// Banner + Product Rail below — one real ListView of [ProductCard], never
/// duplicated per layout.
class _ProductCarouselRow extends StatelessWidget {
  const _ProductCarouselRow({
    required this.items,
    this.showImage = true,
    this.showPrice = true,
    this.showDiscount = true,
    this.showAddButton = true,
  });

  final List<ServiceItem> items;

  // Fixed 2026-10-05: height is computed from [ProductCard.groceryCardHeight] --
  // the one place that actually knows this card's real content height for a
  // given combination of showImage/showPrice/showAddButton -- so it can never
  // drift out of sync with [ProductCard]'s own layout.
  static const double? height = null;
  static const double cardWidth = 165;
  final bool showImage;
  final bool showPrice;
  final bool showDiscount;
  final bool showAddButton;

  @override
  Widget build(BuildContext context) {
    final resolvedHeight = height ??
        ProductCard.groceryCardHeight(
          cardWidth: cardWidth,
          showImage: showImage,
          showPrice: showPrice,
          showAddButton: showAddButton,
        );
    return SizedBox(
      height: resolvedHeight,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) => SizedBox(
          width: cardWidth,
          child: RepaintBoundary(
            child: ProductCard(
              service: items[i],
              showImage: showImage,
              showPrice: showPrice,
              showDiscount: showDiscount,
              showAddButton: showAddButton,
            ),
          ),
        ),
      ),
    );
  }
}

/// Layout 1 — Horizontal Carousel. Unchanged from the original curated
/// section behavior, just now driven by the resolver above, plus the
/// Display checkboxes and "See All" added 2026-10-05.
class _HorizontalCarouselLayout extends StatelessWidget {
  const _HorizontalCarouselLayout({this.title, this.section, required this.items});

  // `title` alone is kept for the fallback `default:` case in the resolver
  // switch above, which has no [MobileGrocerySection] to hand it (a future
  // mobile-only layout string this build doesn't recognize) — every real
  // call site now passes `section` instead, which wins when both are given.
  final String? title;
  final MobileGrocerySection? section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section?.title ?? title ?? '', showSeeAll: section?.showSeeAll ?? false, section: section),
        const SizedBox(height: 12),
        _ProductCarouselRow(
          items: items,
          showImage: section?.showProductImage ?? true,
          showPrice: section?.showProductPrice ?? true,
          showDiscount: section?.showProductDiscount ?? true,
          showAddButton: section?.showAddButton ?? true,
        ),
        _SeeAllProductsBar(section: section, items: items),
      ],
    );
  }
}

/// Layouts 2 & 3 — Grid 3-Across and Grid 2-Across. Same ProductCard, same
/// grid mechanics the original "grid" layout used; only the column count
/// and card proportions change — a 2-across grid gets noticeably more room
/// per card, matching the "larger cards, more info" brief for that layout.
class _ProductGridLayout extends StatelessWidget {
  const _ProductGridLayout({
    required this.section,
    required this.items,
    required this.crossAxisCount,
  });

  final MobileGrocerySection section;
  final List<ServiceItem> items;
  final int crossAxisCount;

  static const double _crossAxisSpacing = 10;
  static const double _mainAxisSpacing = 14;

  @override
  Widget build(BuildContext context) {
    final crossAxisCount = AppResponsive.sectionColumns(context, this.crossAxisCount, max: 5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section.title, showSeeAll: section.showSeeAll, section: section),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // Fixed 2026-10-05: this used to take a hardcoded
          // `childAspectRatio` literal (0.62 for Grid 3-Across, 0.72 for
          // Grid 2-Across) that was never actually derived from
          // ProductCard's real content height for this section's
          // showImage/showPrice/showAddButton combination -- the exact
          // same mismatch class that produced "BOTTOM OVERFLOWED" in
          // _ProductCarouselRow (fixed earlier the same day by computing
          // its height from [ProductCard.groceryCardHeight] instead of a
          // guessed constant). A GridView's cell WIDTH depends on the
          // available width divided across `crossAxisCount` columns, which
          // isn't known until layout, so this needs a [LayoutBuilder]
          // (the carousel row didn't, since its card width was already a
          // fixed constant) to compute the real per-cell width first, then
          // derive the aspect ratio from that same single source of truth.
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cellWidth = (constraints.maxWidth -
                      _crossAxisSpacing * (crossAxisCount - 1)) /
                  crossAxisCount;
              final cellHeight = ProductCard.groceryCardHeight(
                cardWidth: cellWidth,
                showImage: section.showProductImage,
                showPrice: section.showProductPrice,
                showAddButton: section.showAddButton,
              );
              return GridView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: _crossAxisSpacing,
                  mainAxisSpacing: _mainAxisSpacing,
                  childAspectRatio: cellWidth / cellHeight,
                ),
                itemBuilder: (context, i) => RepaintBoundary(
                  child: ProductCard(
                    service: items[i],
                    showImage: section.showProductImage,
                    showPrice: section.showProductPrice,
                    showDiscount: section.showProductDiscount,
                    showAddButton: section.showAddButton,
                  ),
                ),
              );
            },
          ),
        ),
        _SeeAllProductsBar(section: section, items: items),
      ],
    );
  }
}

/// Shared row body for Layouts 4 & 5 (Compact List / Quick Add List) — a
/// dense, single-line-per-product list rather than a card grid, for
/// browsing large flat collections (rice, pulses, staples) quickly. Both
/// layouts use the exact same cart control ([QuickAddControl], extracted
/// from [ProductCard]) and the exact same product-detail navigation
/// [ProductCard] itself uses, so there is no second cart or navigation path
/// to keep in sync.
class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.service,
    required this.showImage,
    this.showPrice = true,
    this.showDiscount = true,
    this.showAddButton = true,
  });

  final ServiceItem service;
  final bool showImage;
  final bool showPrice;
  final bool showDiscount;
  final bool showAddButton;

  String get _safeSlug => service.slug.isNotEmpty ? service.slug : 'svc-${service.id}';

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => context.push('/products/$_safeSlug', extra: service),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        child: Row(
          children: [
            if (showImage) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AppRemoteImage(
                  imageUrl: service.imageUrl,
                  rawPath: service.imageUrl,
                  title: service.title,
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    service.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  if (service.displayUnit.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      service.displayUnit,
                      style: const TextStyle(fontSize: 11, color: AppColors.textHint),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (showPrice)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (service.hasDiscount && showDiscount)
                    Text(
                      '₹${service.price}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.textHint,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  Text(
                    '₹${service.effectivePrice}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                ],
              ),
            if (showAddButton) ...[
              const SizedBox(width: 10),
              QuickAddControl(service: service),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProductRowList extends StatelessWidget {
  const _ProductRowList({
    required this.title,
    required this.items,
    required this.showImage,
    this.showPrice = true,
    this.showDiscount = true,
    this.showAddButton = true,
    this.showSeeAll = false,
    this.section,
  });

  final String title;
  final List<ServiceItem> items;
  final bool showImage;
  final bool showPrice;
  final bool showDiscount;
  final bool showAddButton;
  final bool showSeeAll;
  final MobileGrocerySection? section;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(title, showSeeAll: showSeeAll, section: section),
        const SizedBox(height: 8),
        ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.divider),
          itemBuilder: (context, i) => RepaintBoundary(
            child: _ProductRow(
              service: items[i],
              showImage: showImage,
              showPrice: showPrice,
              showDiscount: showDiscount,
              showAddButton: showAddButton,
            ),
          ),
        ),
        _SeeAllProductsBar(section: section, items: items),
      ],
    );
  }
}

/// Layout 4 — Compact List: thumbnail + name/unit + price + Add, for large
/// flat collections (rice, pulses, staples, packaged groceries).
class _CompactListLayout extends StatelessWidget {
  const _CompactListLayout({required this.section, required this.items});

  final MobileGrocerySection section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context) {
    return _ProductRowList(
      title: section.title,
      items: items,
      showImage: section.showProductImage,
      showPrice: section.showProductPrice,
      showDiscount: section.showProductDiscount,
      showAddButton: section.showAddButton,
      showSeeAll: section.showSeeAll,
      section: section,
    );
  }
}

/// Layout 5 — Product List + Quick Add: optimized purely for fast repeat
/// purchasing (name, unit, price, add/stepper) — no thumbnail, so even more
/// products fit on screen at once than Compact List. The primary action
/// here IS the Add/stepper control, so showAddButton defaults true the same
/// as every other layout — an admin can still turn it off, but doing so
/// turns this layout into a plain read-only list, which the admin UI should
/// warn about (see the Display checkboxes block in HomePageCustomizerPage.jsx).
class _QuickAddListLayout extends StatelessWidget {
  const _QuickAddListLayout({required this.section, required this.items});

  final MobileGrocerySection section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context) {
    return _ProductRowList(
      title: section.title,
      items: items,
      showImage: false,
      showPrice: section.showProductPrice,
      showDiscount: section.showProductDiscount,
      showAddButton: section.showAddButton,
      showSeeAll: section.showSeeAll,
      section: section,
    );
  }
}

/// Layout 6 — Featured Hero: one large spotlight card for the first product
/// among this section's picked categories (deterministic — whichever
/// product the category merge returns first, never a random or fabricated
/// pick), with a bigger image and prominent price/Add, for a single
/// standout item rather than a browsing strip.
class _FeaturedHeroLayout extends StatelessWidget {
  const _FeaturedHeroLayout({required this.section, required this.items});

  final MobileGrocerySection section;
  final List<ServiceItem> items;

  String _safeSlug(ServiceItem s) => s.slug.isNotEmpty ? s.slug : 'svc-${s.id}';

  @override
  Widget build(BuildContext context) {
    final service = items.first;
    // Added 2026-10-05 (Phase B, Section 2) -- admin-configurable hero
    // framing, reusing the exact same `configuration.image`/`banner_title`/
    // `banner_subtitle`/`banner_cta_text`/`banner_cta_link` keys the Banner
    // + Product Rail layout already uses (see MobileGrocerySection.hasBanner
    // and HomePageCustomizerPage.jsx's shared Hero/Banner config block) --
    // deliberately not a second set of fields for what is the same concept
    // (an admin-uploaded image + promotional caption + optional CTA) on a
    // different layout. The spotlighted PRODUCT's own image/title/price/Add
    // below are never replaced by this -- only the caption overlaid on the
    // image and, optionally, a secondary CTA pill are admin-configurable;
    // the card's own tap target always goes to the real product page,
    // exactly as before this existed.
    final heroImageUrl = section.bannerImageUrl ?? service.imageUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section.title, section: section),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => context.push('/products/${_safeSlug(service)}', extra: service),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AppRemoteImage(
                          imageUrl: heroImageUrl,
                          rawPath: heroImageUrl,
                          title: service.title,
                          categoryName: service.categoryName,
                          slug: service.slug,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.cover,
                        ),
                        if (section.bannerTitle.isNotEmpty || section.bannerSubtitle.isNotEmpty || section.bannerCtaText.isNotEmpty)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.transparent, Color(0xB3000000)],
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (section.bannerTitle.isNotEmpty)
                                    Text(
                                      section.bannerTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  if (section.bannerSubtitle.isNotEmpty)
                                    Text(
                                      section.bannerSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                                    ),
                                  if (section.bannerCtaText.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(20),
                                      onTap: section.bannerCtaLink.trim().isEmpty
                                          ? null
                                          : () => handleAdminLinkTap(
                                                context,
                                                section.bannerCtaLink,
                                                fallbackPath: '/groceries/seller-hub',
                                              ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          section.bannerCtaText,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.groceryGreen,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                service.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy,
                                ),
                              ),
                              if (service.displayUnit.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  service.displayUnit,
                                  style: const TextStyle(fontSize: 11.5, color: AppColors.textHint),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  if (service.hasDiscount) ...[
                                    Text(
                                      '₹${service.price}',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.textHint,
                                        decoration: TextDecoration.lineThrough,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Text(
                                    '₹${service.effectivePrice}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        QuickAddControl(service: service),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
