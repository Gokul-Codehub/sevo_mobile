part of 'grocery_section_layouts.dart';

/// Layout 7 — Deal Cards: only products carrying a REAL backend-provided
/// discount (`service.hasDiscount`, backed by the actual `discountedPrice`
/// field — never the fabricated `ServiceItem.mrp` getter, which is not used
/// anywhere in this file). If nothing among this section's picked
/// categories currently has a real discount, the section hides itself
/// entirely rather than inventing one — same "never fabricate a discount"
/// rule the rest of the app follows.
class _DealCardsLayout extends StatelessWidget {
  const _DealCardsLayout({required this.section, required this.items});

  final MobileGrocerySection section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context) {
    // Never fabricated -- filters to service.hasDiscount (the real
    // discountedPrice field), same rule as everywhere else in this app.
    // Added 2026-10-05 (Phase B, Section 11): Display checkboxes now reach
    // this layout too (see HomePageCustomizerPage.jsx's Display block,
    // which now also lists 'deal_cards') -- showDiscount hides BOTH the
    // "% OFF" corner badge below and ProductCard's own strike-through MRP,
    // since both are the same "discount" concept to an admin turning it off.
    final deals = items.where((i) => i.hasDiscount).toList();
    if (deals.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section.title, section: section),
        const SizedBox(height: 12),
        SizedBox(
          height: 308,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: deals.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final service = deals[i];
              return SizedBox(
                width: 172,
                child: Stack(
                  children: [
                    RepaintBoundary(
                      child: ProductCard(
                        service: service,
                        showImage: section.showProductImage,
                        showPrice: section.showProductPrice,
                        showDiscount: section.showProductDiscount,
                        showAddButton: section.showAddButton,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Layout 8 — Banner + Product Rail: a styled gradient header card (the
/// section's own title — no fabricated promo copy or image, since admin
/// grocery sections have no banner-image field of their own) followed by
/// the same shared horizontal product rail every carousel layout uses.
class _BannerProductRailLayout extends StatelessWidget {
  const _BannerProductRailLayout({required this.section, required this.items});

  final MobileGrocerySection section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context) {
    // No banner configured (every section saved before 2026-10-05, or an
    // admin who picked this layout but hasn't filled in the banner yet) —
    // graceful fallback to a plain rail rather than an empty/broken banner
    // box, per the explicit "banner removed" requirement.
    if (!section.hasBanner) {
      return _HorizontalCarouselLayout(title: section.title, items: items);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Edge to edge: full phone width, no side margin, square corners.
        SizedBox(
          width: double.infinity,
          child: InkWell(
            onTap: section.bannerCtaLink.trim().isEmpty
                ? null
                : () => handleAdminLinkTap(
                      context,
                      section.bannerCtaLink,
                      fallbackPath: '/groceries/seller-hub',
                    ),
            child: Container(
              width: double.infinity,
              // With an uploaded image the banner is just that image at full
              // width and natural height — no green backdrop, no dark scrim,
              // no cropping — so a transparent PNG stays transparent and the
              // page shows through. Without one, the original green card.
              height: section.bannerImageUrl != null ? null : 150,
              constraints: section.bannerImageUrl != null ? const BoxConstraints(minHeight: 120) : null,
              // Container asserts clip needs a decoration; the image banner has none.
              clipBehavior: section.bannerImageUrl != null ? Clip.none : Clip.antiAlias,
              decoration: section.bannerImageUrl != null
                  ? null
                  : const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.groceryGreen, AppColors.groceryGreenDark],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
              child: Stack(
                fit: section.bannerImageUrl != null ? StackFit.loose : StackFit.expand,
                children: [
                  if (section.bannerImageUrl != null)
                    AppRemoteImage(
                      imageUrl: section.bannerImageUrl,
                      rawPath: section.bannerImageUrl,
                      title: section.bannerTitle.isNotEmpty ? section.bannerTitle : section.title,
                      width: double.infinity,
                      fit: BoxFit.fitWidth,
                    ),
                  if (section.bannerImageUrl == null)
                  // Scrim so white banner text stays legible on the green card.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.black.withValues(alpha: 0.12),
                          Colors.black.withValues(alpha: 0.42),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  if (section.bannerTitle.isNotEmpty || section.bannerSubtitle.isNotEmpty || section.bannerCtaText.isNotEmpty)
                  Positioned.fill(
                    child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (section.bannerTitle.isNotEmpty)
                          Text(
                            section.bannerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w900,
                              color: section.bannerImageUrl != null ? AppColors.navy : Colors.white,
                            ),
                          ),
                        if (section.bannerSubtitle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            section.bannerSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: section.bannerImageUrl != null ? AppColors.navy : Colors.white,
                            ),
                          ),
                        ],
                        if (section.bannerCtaText.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: section.bannerImageUrl != null ? AppColors.groceryGreenDark : Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              section.bannerCtaText,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: section.bannerImageUrl != null ? Colors.white : AppColors.groceryGreenDark,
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
          ),
        ),
        const SizedBox(height: 12),
        _ProductCarouselRow(items: items),
      ],
    );
  }
}

/// Layout 9 — Split Featured: two large side-by-side cards — same
/// [ProductCard], same shared cart/navigation, just given the full row
/// width each instead of a scrolling strip, for a short high-intent pair
/// rather than a browsing list. Shows one card if the section only has one
/// product (never crashes on a short list).
class _SplitFeaturedLayout extends StatelessWidget {
  const _SplitFeaturedLayout({required this.section, required this.items});

  final MobileGrocerySection section;
  final List<ServiceItem> items;

  @override
  Widget build(BuildContext context) {
    // Added 2026-10-05 (Phase B, Section 12): "max 2-3" is now the admin's
    // own Max Products field, clamped to this layout's real visual range --
    // below 2 there's nothing to split, above 3 the side-by-side cards get
    // too narrow to read. Uses [configuredMaxProducts] (null when the admin
    // never touched this field) rather than [maxProducts] (which defaults
    // to the generic 30) specifically so every Split Featured section
    // saved before today keeps showing exactly 2 cards, unchanged, instead
    // of silently jumping to 3. Real catalog products only (never a
    // hardcoded placeholder) -- items already comes from the resolver's
    // real merge/specific-products fetch above.
    final count = (section.configuredMaxProducts ?? 2).clamp(2, 3);
    final featured = items.take(count).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section.title, section: section),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < featured.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: RepaintBoundary(
                    child: ProductCard(
                      service: featured[i],
                      showImage: section.showProductImage,
                      showPrice: section.showProductPrice,
                      showDiscount: section.showProductDiscount,
                      showAddButton: section.showAddButton,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Layout 12 — Masonry: a lightweight two-column staggered grid, built
/// without adding a new staggered-grid-view package dependency — items
/// alternate into two independent, naturally-sized columns (even index →
/// left, odd index → right), so the columns end up uneven heights whenever
/// product titles/units wrap differently, the same visual effect a real
/// masonry grid gives, without needing to measure each card's rendered
/// height up front. This is a deliberate, lower-risk compromise over a true
/// height-aware masonry algorithm — called out as a known limitation in the
/// implementation notes rather than left silent.
class _MasonryLayout extends StatelessWidget {
  const _MasonryLayout({required this.title, required this.items, this.section});

  final String title;
  final List<ServiceItem> items;
  final MobileGrocerySection? section;

  @override
  Widget build(BuildContext context) {
    final left = <ServiceItem>[];
    final right = <ServiceItem>[];
    for (var i = 0; i < items.length; i++) {
      (i.isEven ? left : right).add(items[i]);
    }

    Widget buildColumn(List<ServiceItem> column) {
      return Column(
        children: [
          for (final service in column) ...[
            RepaintBoundary(child: ProductCard(service: service)),
            const SizedBox(height: 10),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(title, section: section),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: buildColumn(left)),
              const SizedBox(width: 10),
              Expanded(child: buildColumn(right)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Loading-state shimmer, copied from the original curated carousel so
/// every product-driven layout's loading state looks the same while it
/// fetches.
class _HorizontalShimmerRow extends StatelessWidget {
  const _HorizontalShimmerRow({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      itemCount: 4,
      separatorBuilder: (_, __) => const SizedBox(width: 10),
      itemBuilder: (context, i) => SizedBox(
        width: 165,
        child: ProductCardSkeleton(height: height, width: 165, borderRadius: 14),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Category-discovery data path (Layouts 10 & 11) — real Seller Hub
// departments, not their products.
// ─────────────────────────────────────────────────────────────────────────

/// One of the section's picked category ids, resolved against the real
/// Seller Hub tree, plus which root it lives under (so tapping it can
/// deep-link into the right browse screen).
class _ResolvedCategory {
  const _ResolvedCategory({required this.category, required this.isVegetableRoot});
  final MarketplaceCategory category;
  final bool isVegetableRoot;
}

/// Resolves the section's picked category ids against the real Seller Hub
/// tree, in the admin's own picked order, keeping only categories that
/// actually have sellable products anywhere in their subtree
/// ([MarketplaceCategory.hasAnyProducts]) — same "don't show an empty tile"
/// rule [marketplaceHomeSectionsProvider] already applies elsewhere in this
/// file's sibling repository. [_ResolvedCategory.isVegetableRoot] mirrors
/// that same provider's root-detection heuristic (root name/slug containing
/// "vegetable"/"fruit") so a tap deep-links into the correct browse screen.
List<_ResolvedCategory> _resolveSectionCategories(
  List<MarketplaceCategory> tree,
  List<int> wantedIds,
) {
  final byId = <int, _ResolvedCategory>{};
  void walk(List<MarketplaceCategory> nodes, bool isVegetableRoot) {
    for (final node in nodes) {
      byId[node.id] = _ResolvedCategory(category: node, isVegetableRoot: isVegetableRoot);
      if (node.children.isNotEmpty) walk(node.children, isVegetableRoot);
    }
  }

  for (final root in tree) {
    final rootKey = '${root.name} ${root.slug}'.toLowerCase();
    final isVeg = rootKey.contains('vegetable') || rootKey.contains('fruit');
    byId[root.id] = _ResolvedCategory(category: root, isVegetableRoot: isVeg);
    if (root.children.isNotEmpty) walk(root.children, isVeg);
  }

  final out = <_ResolvedCategory>[];
  for (final id in wantedIds) {
    final match = byId[id];
    if (match != null && match.category.hasAnyProducts) out.add(match);
  }
  return out;
}

void _openCategoryListing(BuildContext context, _ResolvedCategory resolved) {
  context.push(StorefrontRoutes.groceryCategory(resolved.category.slug, vegetable: resolved.isVegetableRoot));
}

/// Tapping a Category Tile Grid / Circular Category Rail tile ALWAYS opens that category's page (sub-categories in the
/// left rail, products on the right) - even when the category holds a single product. An earlier shortcut sent
/// single-product categories straight to the product page, which made some tiles open a category and others a product.
/// Only product tiles open a product directly.
Future<void> _openCategory(
  BuildContext context,
  WidgetRef ref,
  _ResolvedCategory resolved,
) async {
  _openCategoryListing(context, resolved);
}

class _CategoryDiscoverySection extends ConsumerWidget {
  const _CategoryDiscoverySection({required this.section});

  final MobileGrocerySection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final treeAsync = ref.watch(marketplaceCategoryTreeProvider);
    return treeAsync.when(
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(section.title, section: section),
          const SizedBox(height: 12),
          const SizedBox(height: 108, child: _CategoryShimmerRow()),
        ],
      ),
      // Seller Hub tree failed to load — never crash, never show fake
      // categories, just hide this one section.
      error: (err, st) => const SizedBox.shrink(),
      data: (tree) {
        final resolved = _resolveSectionCategories(tree, section.categoryIds);
        if (resolved.isEmpty) return const SizedBox.shrink();
        final capped = resolved.length > section.maxProducts
            ? resolved.sublist(0, section.maxProducts)
            : resolved;
        return section.layout == GrocerySectionLayout.circularCategoryRail
            ? _CircularCategoryRailLayout(section: section, categories: capped)
            : _CategoryTileGridLayout(section: section, categories: capped);
      },
    );
  }
}

/// Layout 10 — Category Tile Grid: real Seller Hub departments as tappable
/// tiles (admin-uploaded image, real name, real product count) — "shop by
/// category" rather than individual products. Tapping deep-links into the
/// same browse screens (SellerHubGroceriesScreen / SellerHubVegetablesScreen)
/// the rest of the app already uses for this exact tree.
/// Height of the tallest of [names] when each is wrapped to [width] (words that do not fit are broken), so a row
/// can be sized to show every category name in full.
double _tallestLabel(BuildContext context, Iterable<String> names, double width, double fontSize) {
  final scaler = MediaQuery.textScalerOf(context);
  var tallest = 0.0;
  for (final n in names) {
    final tp = TextPainter(
      text: TextSpan(text: n, style: TextStyle(fontSize: fontSize, height: 1.15, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      textScaler: scaler,
    )..layout(maxWidth: width);
    if (tp.height > tallest) tallest = tp.height;
    tp.dispose();
  }
  return tallest + 2;
}

class _CategoryTileGridLayout extends ConsumerWidget {
  const _CategoryTileGridLayout({required this.section, required this.categories});

  final MobileGrocerySection section;
  final List<_ResolvedCategory> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section.title, section: section),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(builder: (context, constraints) {
            // Row height = picture (square) + room for a two-line name (+ the item count), so the full category name
            // always shows instead of being cut with "...".
            final cols = AppResponsive.sectionColumns(context, section.categoryTileColumns);
            final tileW = (constraints.maxWidth - (cols - 1) * 10) / cols;
            final labelH = _tallestLabel(context, categories.map((c) => c.category.name), tileW, 11.5);
            final rowH = (section.showCategoryImage ? tileW : 0) + 6 + labelH + (section.showCategoryProductCount ? 14 : 0);
            return GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: categories.length,
            // Added 2026-10-05 (Phase B, Section 13): admin's "Columns"
            // dropdown, defaulting to 3 (this layout's original hardcoded
            // value) so a section saved before this existed renders an
            // identical grid.
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 10,
              mainAxisSpacing: 14,
              mainAxisExtent: rowH,
            ),
            itemBuilder: (context, i) {
              final resolved = categories[i];
              final category = resolved.category;
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openCategory(context, ref, resolved),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Every picture is the same square size, whatever the length of the name below it.
                    if (section.showCategoryImage)
                      SizedBox(
                        width: tileW,
                        height: tileW,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: _CategoryCoverImage(
                            category: category,
                            width: tileW,
                            height: tileW,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    // The whole name, wrapped onto as many lines as it needs (never cut with "...").
                    Text(
                      category.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11.5, height: 1.15, fontWeight: FontWeight.w700, color: AppColors.navy),
                    ),
                    if (section.showCategoryProductCount)
                      Text(
                        '${category.totalProductCount} items',
                        style: const TextStyle(fontSize: 10, color: AppColors.textHint),
                      ),
                  ],
                ),
              );
            },
          );
          }),
        ),
      ],
    );
  }
}

/// Layout 11 — Circular Category Rail: the same real department data as
/// Category Tile Grid, as a horizontal rail of circular avatars + label —
/// the common "shop by category" strip grocery apps show above the main
/// feed.
class _CircularCategoryRailLayout extends ConsumerWidget {
  const _CircularCategoryRailLayout({required this.section, required this.categories});

  final MobileGrocerySection section;
  final List<_ResolvedCategory> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(section.title, section: section),
        const SizedBox(height: 12),
        SizedBox(
          height: (section.showCategoryImage ? 70 : 0) +
              (section.showCategoryName ? _tallestLabel(context, categories.map((c) => c.category.name), 72, 11) : 0) +
              4,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final resolved = categories[i];
              final category = resolved.category;
              return InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: () => _openCategory(context, ref, resolved),
                child: SizedBox(
                  width: 72,
                  child: Column(
                    children: [
                      if (section.showCategoryImage)
                        ClipOval(
                          child: _CategoryCoverImage(
                            category: category,
                            width: 64,
                            height: 64,
                          ),
                        ),
                      if (section.showCategoryImage) const SizedBox(height: 6),
                      if (section.showCategoryName)
                        Text(
                          category.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w700, color: AppColors.navy),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A category tile's picture: the admin-uploaded category image when there is
/// one, otherwise a photo of one of the category's own products (many Seller
/// Hub categories have no image uploaded, which left empty grey tiles).
class _CategoryCoverImage extends ConsumerWidget {
  const _CategoryCoverImage({
    required this.category,
    required this.width,
    required this.height,
  });

  final MarketplaceCategory category;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = category.image;
    final url = (own != null && own.isNotEmpty)
        ? own
        : ref.watch(marketplaceCategoryCoverImagesProvider).valueOrNull?[category.id];
    // Category pictures are meant to be uploaded SQUARE (1:1), so cover fills
    // the whole tile without bars. Wide photos would be cropped at the sides.
    return AppRemoteImage(
      imageUrl: url,
      rawPath: url,
      title: category.name,
      categoryName: category.name,
      slug: category.slug,
      width: width,
      height: height,
      fit: BoxFit.cover,
    );
  }
}

class _CategoryShimmerRow extends StatelessWidget {
  const _CategoryShimmerRow();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      itemCount: 6,
      separatorBuilder: (_, __) => const SizedBox(width: 14),
      itemBuilder: (context, i) => const ShimmerCircle(size: 64),
    );
  }
}
