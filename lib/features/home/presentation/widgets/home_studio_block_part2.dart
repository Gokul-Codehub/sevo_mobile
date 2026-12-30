part of 'home_studio_block.dart';

// ───────────────────────── cut-out panel (grocery section layout) ─────────────────────────

/// Grocery Section layout "Cut-out Panel": a transparent PNG on a gradient
/// panel with the chosen products listed below (grid or multi-row rail), and
/// fully admin-styled cards. Products are live, never frozen into the page.
class _CutoutPanel extends ConsumerWidget {
  const _CutoutPanel({required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = section.settings;
    final c = section.content;
    final type = (c['type'] ?? '').toString();
    final ids = _ints(c['ids']);
    if (ids.isEmpty || (type != 'manual' && type != 'manual_categories')) return const SizedBox.shrink();
    final limit = (int.tryParse((c['limit'] ?? '').toString()) ?? 12).clamp(1, 60).toInt();

    final productsAsync = type == 'manual'
        ? ref.watch(marketplaceProductsByIdsProvider(ids.join(',')))
        : ref.watch(marketplaceMergedProductsProvider(ids.join(',')));

    int iv(String k, int d, int lo, int hi) => (int.tryParse(st[k]?.toString() ?? '') ?? d).clamp(lo, hi).toInt();

    final c1 = _hexColor(st['panel_color'], AppColors.warning);
    final c2 = _hexColor(st['panel_color_end'], c1);
    final dir = (st['panel_gradient'] ?? 'vertical').toString();
    final begin = dir == 'horizontal' ? Alignment.centerLeft : (dir == 'diagonal' ? Alignment.topLeft : Alignment.topCenter);
    final end = dir == 'horizontal' ? Alignment.centerRight : (dir == 'diagonal' ? Alignment.bottomRight : Alignment.bottomCenter);
    final dark = (st['text_color'] ?? 'light').toString() == 'dark';
    final fg = dark ? AppColors.gray800 : Colors.white;
    final pad = iv('panel_padding', 14, 0, 32).toDouble();
    final heroH = iv('hero_height', 170, 80, 320).toDouble();
    final gap = iv('item_gap', 10, 4, 24).toDouble();
    final vertical = (st['list_orientation'] ?? 'horizontal').toString() == 'vertical';
    final cols = AppResponsive.sectionColumns(context, iv('grid_columns', 2, 2, 5));
    final rows = iv('rail_rows', 1, 1, 5);
    final cardW = iv('card_width', 150, 100, 220).toDouble();

    final fill = (st['card_color'] ?? '').toString().trim().isEmpty ? Colors.white : _hexColor(st['card_color'], Colors.white);
    final borderRaw = (st['card_border_color'] ?? '').toString().trim();
    final style = ProductCardStyle(
      radius: iv('card_radius', 18, 0, 32).toDouble(),
      fillColor: fill,
      borderColor: borderRaw.isEmpty ? null : _hexColor(borderRaw, AppColors.divider),
      borderWidth: iv('card_border_width', 1, 0, 4).toDouble(),
      shadow: section.flag('card_shadow', fallback: true),
    );
    final showImage = section.flag('show_image', fallback: true);
    final showPrice = section.flag('show_price', fallback: true);
    final showDiscount = section.flag('show_discount', fallback: true);
    final showAdd = section.flag('show_add_button', fallback: true);

    final hero0 = section.slides.isNotEmpty ? section.slides.first : null;
    final hero = (hero0 != null && section.titleImage.trim().isNotEmpty && hero0.imageUrl.trim() == section.titleImage.trim()) ? null : hero0;
    final title = section.title.isNotEmpty ? section.title : (hero0?.title ?? '');

    Widget card(ServiceItem it) => RepaintBoundary(
          child: ProductCard(
            service: it,
            style: style,
            showImage: showImage,
            showPrice: showPrice,
            showDiscount: showDiscount,
            showAddButton: showAdd,
          ),
        );

    Widget list(List<ServiceItem> items) {
      if (vertical) {
        return LayoutBuilder(builder: (context, cons) {
          final w = (cons.maxWidth - gap * (cols - 1)) / cols;
          final h = ProductCard.groceryCardHeight(cardWidth: w, showImage: showImage, showPrice: showPrice, showAddButton: showAdd);
          return GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: gap,
              mainAxisSpacing: gap,
              mainAxisExtent: h,
            ),
            itemBuilder: (_, i) => card(items[i]),
          );
        });
      }
      final cardH = ProductCard.groceryCardHeight(cardWidth: cardW, showImage: showImage, showPrice: showPrice, showAddButton: showAdd);
      final usedRows = rows.clamp(1, items.length).toInt();
      return SizedBox(
        height: usedRows * cardH + (usedRows - 1) * gap + 6,
        child: GridView.builder(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.zero,
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: usedRows,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: cardW,
          ),
          itemBuilder: (_, i) => card(items[i]),
        ),
      );
    }

    final dest = hero?.destination ?? const StudioDestination();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(iv('panel_radius', 22, 0, 40).toDouble()),
        gradient: LinearGradient(begin: begin, end: end, colors: [c1, c2]),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hero != null)
            GestureDetector(
              onTap: dest.type == 'none' ? null : () => openStudioDestination(context, dest, pageKey),
              child: SizedBox(height: heroH, child: AppRemoteImage(imageUrl: hero.imageUrl, fit: BoxFit.contain)),
            ),
          if (title.isNotEmpty || section.titleImage.isNotEmpty || (st['banner_subtitle'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title.isNotEmpty || section.titleImage.isNotEmpty) StudioTitle(text: title, imageUrl: section.titleImage, font: section.titleFont, maxLines: 3, imageHeight: 40, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, height: 1.1, color: fg)),
                  if ((st['banner_subtitle'] ?? '').toString().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(st['banner_subtitle'].toString(), style: TextStyle(fontSize: 12.5, color: fg.withOpacity(0.9))),
                    ),
                ],
              ),
            )
          else
            const SizedBox(height: 10),
          productsAsync.when(
            loading: () => Container(
              height: 160,
              decoration: BoxDecoration(color: fg.withOpacity(0.12), borderRadius: BorderRadius.circular(14)),
            ),
            error: (_, __) => const SizedBox.shrink(),
            data: (products) {
              if (products.isEmpty) return const SizedBox.shrink();
              final items = products.take(limit).map((p) => p.toServiceItem()).toList();
              return list(items);
            },
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── bestseller tiles ─────────────────────────

/// Products in the category's leaf sub-categories, added up (the products a customer can actually reach by opening
/// it). A category without sub-categories counts its own products. When the server sent no per-leaf counts, falls
/// back to the category's own total.
int _leafProductCount(MarketplaceCategory c) {
  int walk(MarketplaceCategory n) {
    if (n.children.isEmpty) return n.productCount > 0 ? n.productCount : (n.hasChildren ? 0 : n.totalProductCount);
    var sum = 0;
    for (final k in n.children) {
      sum += walk(k);
    }
    return sum;
  }

  final leaves = walk(c);
  if (leaves > 0) return leaves;
  return c.totalProductCount > 0 ? c.totalProductCount : c.productCount;
}

MarketplaceCategory? _findCategory(List<MarketplaceCategory> nodes, String id) {
  for (final n in nodes) {
    if (n.id.toString() == id) return n;
    final hit = _findCategory(n.children, id);
    if (hit != null) return hit;
  }
  return null;
}

/// Bestsellers: the same tile as the old Mobile Bestsellers (title, 2x2 photo
/// grid, "+N more" badge) but the four photos are the live photos of products
/// the admin picked inside the tile's category, and "+N more" is worked out
/// from the category's real product count.
class _BestsellerTiles extends ConsumerWidget {
  const _BestsellerTiles({required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = section.settings['tiles'];
    final tiles = raw is List
        ? [for (final t in raw) if (t is Map && t['enabled'] != false) Map<String, dynamic>.from(t)]
        : <Map<String, dynamic>>[];
    if (tiles.isEmpty) return const SizedBox.shrink();
    final cols = AppResponsive.sectionColumns(context, section.intSetting('columns', 3).clamp(2, 4));
    final tree = ref.watch(marketplaceCategoryTreeProvider).valueOrNull ?? const <MarketplaceCategory>[];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: StudioTitle(
              text: section.title.isNotEmpty ? section.title : 'Bestsellers',
              imageUrl: section.titleImage,
              font: section.titleFont,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.navy),
            ),
          ),
          GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tiles.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 10,
              mainAxisSpacing: 14,
              childAspectRatio: AppResponsive.scaledAspect(context, cols == 2 ? 0.86 : (cols >= 4 ? 0.66 : 0.78)),
            ),
            itemBuilder: (context, i) => _BestsellerTileCard(
              key: ValueKey('studio-bestseller-${tiles[i]['id'] ?? i}'),
              tile: tiles[i],
              tree: tree,
              pageKey: pageKey,
            ),
          ),
        ],
      ),
    );
  }
}

class _BestsellerTileCard extends ConsumerWidget {
  const _BestsellerTileCard({super.key, required this.tile, required this.tree, required this.pageKey});

  final Map<String, dynamic> tile;
  final List<MarketplaceCategory> tree;
  final String pageKey;

  void _open(BuildContext context) {
    final dest = StudioDestination.fromJson(tile['destination']);
    if (dest.type != 'none' && dest.type.isNotEmpty) {
      final link = _destinationLink(dest, grocery: isGroceryPageKey(pageKey));
      if (link.isNotEmpty) {
        handleAdminLinkTap(context, link, fallbackPath: '/');
        return;
      }
    }
    final slug = (tile['category_slug'] ?? '').toString();
    if (slug.isNotEmpty) context.push(StorefrontRoutes.groceryCategory(slug));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = (tile['title'] ?? '').toString();
    final ids = <String>[
      if (tile['product_ids'] is List)
        for (final v in tile['product_ids'] as List) v.toString(),
    ].where((s) => int.tryParse(s) != null).take(4).toList();
    final productsAsync = ids.isEmpty ? null : ref.watch(marketplaceProductsByIdsProvider(ids.join(',')));
    final products = productsAsync?.valueOrNull ?? const <MarketplaceProduct>[];
    // Skeleton until the products answer (a failed request keeps it too); the
    // cart icon is only for "answered, and there is nothing to show".
    final imagesPending = productsAsync != null && !productsAsync.hasValue;
    final thumbs = <String>[
      for (final p in products)
        if (p.galleryImages.isNotEmpty) p.galleryImages.first else if ((p.primaryImage ?? '').isNotEmpty) p.primaryImage!,
    ];
    final cat = _findCategory(tree, (tile['category_id'] ?? '').toString());
    final total = cat == null ? 0 : _leafProductCount(cat);
    // The badge shows the category's whole product count (not "how many are left after the four pictures").

    return GestureDetector(
      onTap: () => _open(context),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(16),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                    child: imagesPending
                        // Same 2x2 layout as the loaded tile, so thumbnails fill cells instead of the tile jumping.
                        ? GridView.builder(
                            padding: EdgeInsets.zero,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: 4,
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 2,
                              mainAxisSpacing: 2,
                            ),
                            itemBuilder: (context, i) => const ClipRRect(
                              borderRadius: BorderRadius.all(Radius.circular(8)),
                              child: ShimmerBox(borderRadius: 0),
                            ),
                          )
                        : thumbs.isEmpty
                            ? const Center(
                                child: Icon(Icons.local_grocery_store_rounded,
                                    color: AppColors.groceryGreenDark, size: 32),
                              )
                            : GridView.builder(
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: 4,
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 2,
                                  mainAxisSpacing: 2,
                                ),
                                itemBuilder: (context, i) => ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: ColoredBox(
                                    color: Colors.white,
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: SizedBox.expand(
                                        // contain: show the whole pack, never a zoomed crop.
                                        child: AppRemoteImage(
                                          imageUrl: thumbs[i % thumbs.length],
                                          title: title,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                  ),
                  // The product count sits on the meeting point of the four pictures, small, so no product is hidden.
                  if (total > 0)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.12),
                                    blurRadius: 3,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: Text(
                                total == 1 ? '1 item' : '$total items',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.swatch6B7280,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.gray900,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── service categories ─────────────────────────

class _ServiceCategoryGrid extends ConsumerWidget {
  const _ServiceCategoryGrid({required this.section, required this.pageKey, this.circular = false});

  final StudioSection section;
  final String pageKey;
  final bool circular;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(categoriesProvider);
    return async.maybeWhen(
      data: (all) {
        final type = (section.content['type'] ?? '').toString();
        final wanted = _ints(section.content['ids']);
        var list = all.where((c) => c.isActive).toList();
        if (type == 'manual_categories' && (wanted.isNotEmpty || _slugMap(section.content['slugs']).isNotEmpty)) {
          // Match by slug first (stable across id spaces), then by id.
          final slugs = _slugMap(section.content['slugs']);
          final picked = <Category>[];
          final rawIds = (section.content['ids'] is List) ? (section.content['ids'] as List) : const [];
          for (final raw in rawIds) {
            final slug = slugs[raw.toString()];
            final hit = (slug != null && slug.isNotEmpty)
                ? list.where((c) => c.slug == slug)
                : list.where((c) => c.id.toString() == raw.toString());
            for (final c in hit) {
              if (!picked.contains(c)) picked.add(c);
            }
          }
          list = picked;
        }
        final limit = int.tryParse((section.content['limit'] ?? '').toString()) ?? 8;
        if (list.length > limit) list = list.sublist(0, limit);
        if (list.isEmpty) return const SizedBox.shrink();
        final cols = AppResponsive.sectionColumns(context, (int.tryParse(section.settings['columns']?.toString() ?? '') ?? 3).clamp(2, 4));
        // Admin "Show on each card" switches.
        final showImage = section.flag('show_category_image', fallback: true);
        final showName = section.flag('show_category_name', fallback: true);
        final showCount = section.flag('show_category_count');
        String? countText(Category c) {
          final n = c.subcategories.length;
          return (showCount && n > 0) ? '$n ${n == 1 ? 'service' : 'services'}' : null;
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (section.title.isNotEmpty || section.titleImage.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: StudioTitle(text: section.title, imageUrl: section.titleImage, font: section.titleFont, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.swatch1A1A1A)),
                ),
              if (circular)
                SizedBox(
                  height: AppResponsive.scaledHeight(context, 104),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, i) {
                      final c = list[i];
                      return InkWell(
                        borderRadius: BorderRadius.circular(40),
                        onTap: () => context.push('/categories/${c.slug}'),
                        child: SizedBox(
                          width: 72,
                          child: Column(
                            children: [
                              if (showImage)
                                ClipOval(
                                  child: SizedBox(
                                    width: 64,
                                    height: 64,
                                    child: (c.image ?? '').isNotEmpty
                                        ? AppRemoteImage(imageUrl: c.image!, fit: BoxFit.cover)
                                        : Container(color: Colors.white, child: const Icon(Icons.category_rounded, color: AppColors.navy)),
                                  ),
                                ),
                              if (showImage && showName) const SizedBox(height: 6),
                              if (showName)
                                Text(c.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.swatch1A1A1A)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                )
              else
              GridView.count(
                padding: EdgeInsets.zero,
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: AppResponsive.scaledAspect(context, 0.9),
                children: [
                  for (final c in list)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => context.push('/categories/${c.slug}'),
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.divider),
                        ),
                        // Image fills the top 3/4 edge to edge (cover); the
                        // name sits in the bottom 1/4.
                        child: Column(
                          children: [
                            if (showImage)
                              Expanded(
                                flex: 3,
                                child: SizedBox.expand(
                                  child: (c.image ?? '').isNotEmpty
                                      ? AppRemoteImage(imageUrl: c.image!, fit: BoxFit.cover)
                                      : Container(
                                          color: AppColors.surfaceVariant,
                                          child: const Icon(Icons.category_rounded, color: AppColors.navy),
                                        ),
                                ),
                              ),
                            if (showName || countText(c) != null)
                              Expanded(
                                flex: showImage ? 1 : 3,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (showName)
                                          Text(c.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, height: 1.15, color: AppColors.swatch1A1A1A)),
                                        if (countText(c) != null)
                                          Text(countText(c)!, style: const TextStyle(fontSize: 9.5, color: AppColors.textHint)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}


// ───────────────────────── services / packages ─────────────────────────

/// Service Collection, Service Packages and Services-page Bestsellers: the
/// admin's picks (or a whole service category) resolved against the live
/// service catalog, so price and availability are always current.
class _ServiceDriven extends ConsumerWidget {
  const _ServiceDriven({required this.section, this.pageKey = 'services_home'});

  final StudioSection section;
  final String pageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = section.content;
    final type = (c['type'] ?? '').toString();
    final limit = int.tryParse((c['limit'] ?? '').toString()) ?? 8;
    final seeAllDest = StudioDestination.fromJson(section.settings['see_all_destination']);
    final showSeeAll = section.flag('see_all') && seeAllDest.type != 'none';
    // Admin "Show on each card" switches (all default on).
    final showImage = section.flag('show_image', fallback: true);
    final showName = section.flag('show_name', fallback: true);
    final showPrice = section.flag('show_price', fallback: true);
    final showButton = section.flag('show_add_button', fallback: true);

    Widget rail(List<_ServiceEntry> entries) {
      if (entries.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (section.title.isNotEmpty || section.titleImage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: StudioTitle(text: section.title, imageUrl: section.titleImage, font: section.titleFont, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.swatch1A1A1A)),
                  ),
                  if (showSeeAll)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => openStudioDestination(context, seeAllDest, pageKey),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Text('See all', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0E7C5A))),
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(
            height: AppResponsive.scaledHeight(context, 196),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: entries.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => entries[i].item != null
                  ? _ServiceCard(item: entries[i].item!, label: entries[i].label, showImage: showImage, showName: showName, showPrice: showPrice, showButton: showButton)
                  : _ServiceCardLoader(slug: entries[i].slug, label: entries[i].label, showImage: showImage, showName: showName, showPrice: showPrice, showButton: showButton),
            ),
          ),
        ],
      );
    }

    if (type == 'service_category') {
      final slug = (c['category_slug'] ?? '').toString();
      if (slug.isEmpty) return const SizedBox.shrink();
      final async = ref.watch(categoryServicesProvider(CategoryServicesParam(
        categoryId: int.tryParse((c['category_id'] ?? '').toString()),
        categorySlug: slug,
      )));
      return async.maybeWhen(
        data: (items) => rail([for (final i in items.take(limit)) _ServiceEntry(slug: i.slug, item: i)]),
        orElse: () => const SizedBox.shrink(),
      );
    }

    final ids = c['ids'] is List ? (c['ids'] as List).map((e) => e.toString()).toList() : <String>[];
    final slugs = c['slugs'] is Map ? Map<String, dynamic>.from(c['slugs'] as Map) : <String, dynamic>{};
    final labels = c['labels'] is Map ? Map<String, dynamic>.from(c['labels'] as Map) : <String, dynamic>{};
    final entries = <_ServiceEntry>[];
    for (final id in ids) {
      final slug = (slugs[id] ?? '').toString();
      if (slug.isEmpty) continue;
      // Packages share their service's page; show the package name on the card.
      final label = section.template == 'service_packages' ? (labels[id] ?? '').toString() : '';
      entries.add(_ServiceEntry(slug: slug, label: label));
    }
    return rail(entries.take(limit).toList());
  }
}

class _ServiceEntry {
  const _ServiceEntry({required this.slug, this.label = '', this.item});
  final String slug;
  final String label;
  final ServiceItem? item;
}

class _ServiceCardLoader extends ConsumerWidget {
  const _ServiceCardLoader({
    required this.slug,
    this.label = '',
    this.showImage = true,
    this.showName = true,
    this.showPrice = true,
    this.showButton = true,
  });
  final String slug;
  final String label;
  final bool showImage;
  final bool showName;
  final bool showPrice;
  final bool showButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(serviceDetailProvider(slug));
    return async.when(
      data: (item) => _ServiceCard(item: item, label: label, showImage: showImage, showName: showName, showPrice: showPrice, showButton: showButton),
      loading: () => Container(
        width: _ServiceCard.cardWidth,
        decoration: BoxDecoration(color: Colors.white54, borderRadius: BorderRadius.circular(26)),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.item,
    this.label = '',
    this.showImage = true,
    this.showName = true,
    this.showPrice = true,
    this.showButton = true,
  });
  final ServiceItem item;
  final String label;
  final bool showImage;
  final bool showName;
  final bool showPrice;
  final bool showButton;

  static const double cardWidth = 172;

  @override
  Widget build(BuildContext context) {
    final isGt = item.isGoodsTransport;
    final title = label.isNotEmpty
        ? label
        : (isGt ? item.goodsTransportLabel : item.title);
    final badge = item.isPopular
        ? 'Best Seller'
        : (item.hasReviews && item.rating >= 4.5 ? 'Top Rated' : '');
    final imageUrl =
        isGt ? (item.goodsTransportImageUrl ?? item.imageUrl) : item.imageUrl;
    final price = '\u20B9${item.effectivePrice.toDouble().toStringAsFixed(0)}';

    final imageStack = Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AppRemoteImage(imageUrl: imageUrl, fit: BoxFit.cover),
        ),
        if (badge.isNotEmpty)
          Positioned(
            left: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(badge,
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white)),
            ),
          ),
      ],
    );

    void open() => isGt
        ? context.push(item.goodsTransportPath)
        : context.push('/services/${item.slug}', extra: item);

    return SizedBox(
      width: cardWidth,
      child: GestureDetector(
        onTap: open,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [
              BoxShadow(color: Color(0x14000000), blurRadius: 14, offset: Offset(0, 5)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showImage)
                isGt
                    ? Expanded(
                        child: SizedBox(width: double.infinity, child: imageStack),
                      )
                    : SizedBox(height: 100, width: double.infinity, child: imageStack),
              if (showName) Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w800, color: Color(0xFF111111))),
                  ],
                ),
              ),
              if (!isGt) const Spacer() else const SizedBox(height: 8),
              if (showPrice || showButton) Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 0),
                child: Row(
                  children: [
                    if (!isGt && showPrice)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0F0F0),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(price,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF111111))),
                          ),
                        ),
                      ),
                    if (isGt) const Spacer() else const SizedBox(width: 6),
                    if (showButton) Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Book Now',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                          SizedBox(width: 6),
                          CircleAvatar(
                            radius: 7,
                            backgroundColor: Colors.white,
                            child: Icon(Icons.arrow_outward_rounded, size: 11, color: Colors.black),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
