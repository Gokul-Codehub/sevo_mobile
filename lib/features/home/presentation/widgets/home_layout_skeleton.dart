import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/layout/responsive.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../addresses/domain/address_notifier.dart' show selectedAddressProvider;
import '../../../catalog/presentation/widgets/product_card.dart' show ProductCard;
import '../../data/home_studio_repository.dart';
import '../../domain/home_flow_mode.dart';

/// Loading placeholders that copy the Home page the admin published in Home Studio.
///
/// The last published page is saved on the phone, so while the new answer is on its way the skeleton can have the SAME
/// sections, in the SAME order, with the same banner shapes, rail card sizes and grid columns as the real page. When
/// the real data lands nothing jumps. The very first launch (nothing saved yet) uses a generic page shape instead.

/// The last Home Studio page saved on this phone (null when none). Only used to shape the skeleton.
final homeLayoutHintProvider = FutureProvider.family<StudioPage?, String>((ref, pageKey) async {
  final city = ref.watch(selectedAddressProvider.select((a) => (a?.city ?? '').trim()));
  return ref.watch(homeStudioRepositoryProvider).peekSaved(pageKey, city);
});

/// The Home Studio page key for the mode the customer is on.
String homePageKeyFor(HomeFlowMode mode) => mode == HomeFlowMode.groceries ? 'grocery_home' : 'services_home';

/// Skeleton of the Home Studio sections (everything under the search bar and greeting).
class HomeSectionsSkeleton extends ConsumerWidget {
  const HomeSectionsSkeleton({super.key, required this.pageKey});

  final String pageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(homeLayoutHintProvider(pageKey)).valueOrNull;
    final page = saved?.visibleAt(DateTime.now());
    final sections = (page?.sections ?? const <StudioSection>[]).where((s) => _showsSomething(s, pageKey)).toList();
    if (sections.isEmpty) return const _GenericHomeSkeleton();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in sections) _SectionSkeleton(section: s),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// Skeleton of the WHOLE Home screen: the fixed parts of the app (location bar, Groceries/Services switch, search bar,
/// category strip) and then the admin's sections. Used while nothing at all has loaded yet, so the customer sees the
/// shape of Home straight away instead of an empty splash.
class HomeScreenSkeleton extends ConsumerWidget {
  const HomeScreenSkeleton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(homeFlowModeProvider);
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Location bar: logo / place on the left, round buttons on the right.
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(
              children: [
                ShimmerBox(width: 36, height: 36, borderRadius: 10),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShimmerLine(width: 120, height: 11),
                      SizedBox(height: 6),
                      ShimmerLine(width: 190, height: 10),
                    ],
                  ),
                ),
                SizedBox(width: 10),
                ShimmerCircle(size: 36),
              ],
            ),
          ),
          // Groceries / Services switch.
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: ShimmerBox(height: 48, borderRadius: 14)),
                SizedBox(width: 10),
                Expanded(child: ShimmerBox(height: 48, borderRadius: 14)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Search bar.
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: ShimmerBox(height: 46, borderRadius: 14),
          ),
          const SizedBox(height: 12),
          // Category strip (icon over a short label).
          SizedBox(
            height: AppResponsive.scaledHeight(context, 78),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: 6,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (_, __) => const Column(
                children: [
                  ShimmerCircle(size: 52),
                  SizedBox(height: 6),
                  ShimmerLine(width: 44, height: 8),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          HomeSectionsSkeleton(pageKey: homePageKeyFor(mode)),
        ],
      ),
    );
  }
}

// ───────────────────────── one section ─────────────────────────

const _drivenSources = {'manual_categories', 'all_categories', 'category', 'manual', 'manual_services', 'service_category'};

/// Mirrors what the real section does: personal sections draw nothing until the customer has something, banner sections
/// need a banner, and product sources the app cannot resolve are hidden - so the skeleton never shows a block that the
/// real page then removes.
bool _showsSomething(StudioSection s, String pageKey) {
  final t = s.template;
  if (t == 'book_again' || t == 'recently_viewed') return false;
  if (t == 'ad_carousel' || t == 'single_banner' || t == 'quick_access_cards') return s.slides.isNotEmpty;
  const alwaysShown = {
    'festival_showcase',
    'offers_rail',
    'combo_offers',
    'tabbed_showcase',
    'bestseller_tiles',
    'service_category_grid',
    'service_collection',
    'service_packages',
  };
  if (alwaysShown.contains(t)) return true;
  final type = (s.content['type'] ?? '').toString();
  if (_drivenSources.contains(type)) return true;
  // Services page category rails / grids resolve against the service categories even without an explicit source.
  return pageKey != 'grocery_home' && (type.isEmpty || type == 'all_categories') && t.contains('category');
}

double _aspectOf(String? key) {
  switch (key) {
    case 'wide':
      return 14 / 5;
    case 'square':
      return 1;
    case 'portrait':
      return 4 / 5;
    default:
      return 2;
  }
}

class _SectionSkeleton extends StatelessWidget {
  const _SectionSkeleton({required this.section});

  final StudioSection section;

  bool get _hasTitle => section.title.isNotEmpty || section.titleImage.isNotEmpty;

  Widget _title() => const Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Align(alignment: Alignment.centerLeft, child: ShimmerBox(width: 150, height: 16, borderRadius: 6)),
      );

  /// Banner shape, exactly as the real banner carousel sizes it (edge to edge, admin's aspect).
  Widget _banner(BuildContext context) {
    final ratio = AppResponsive.bannerAspect(context, _aspectOf(section.settings['aspect']?.toString()));
    final dots = section.slides.length > 1 && section.flag('indicators', fallback: true);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(aspectRatio: ratio, child: const ShimmerBox(borderRadius: 0)),
        if (dots) ...[const SizedBox(height: 8), _dots(section.slides.length)],
      ],
    );
  }

  Widget _dots(int n) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < n && i < 8; i++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              height: 6,
              width: i == 0 ? 18 : 6,
              decoration: BoxDecoration(color: const Color(0x22000000), borderRadius: BorderRadius.circular(3)),
            ),
        ],
      );

  /// The peek-style advertisement carousel: centre banner at 66% of the width, neighbours peeking in.
  Widget _coverflow(BuildContext context) {
    final ratio = (AppResponsive.bannerAspect(context, _aspectOf(section.settings['aspect']?.toString())) / 1.38).clamp(0.8, 2.4).toDouble();
    return LayoutBuilder(
      builder: (context, box) {
        final cardW = box.maxWidth * 0.66;
        final cardH = cardW / ratio;
        final side = (box.maxWidth - cardW) / 2;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: cardH,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(left: side - cardW * 0.89 - 4, top: cardH * 0.055, width: cardW * 0.89, height: cardH * 0.89, child: const ShimmerBox(borderRadius: 20)),
                  Positioned(left: side, top: 0, width: cardW, height: cardH, child: const ShimmerBox(borderRadius: 20)),
                  Positioned(left: side + cardW + 4, top: cardH * 0.055, width: cardW * 0.89, height: cardH * 0.89, child: const ShimmerBox(borderRadius: 20)),
                ],
              ),
            ),
            if (section.flag('indicators', fallback: true) && section.slides.length > 1) ...[const SizedBox(height: 8), _dots(section.slides.length)],
          ],
        );
      },
    );
  }

  Widget _productRail(BuildContext context) {
    final showImage = section.flag('show_image', fallback: true);
    final showPrice = section.flag('show_price', fallback: true);
    final showAdd = section.flag('show_add_button', fallback: true);
    final h = ProductCard.groceryCardHeight(cardWidth: 165, showImage: showImage, showPrice: showPrice, showAddButton: showAdd);
    return SizedBox(
      height: h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: 4,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, __) => ProductCardSkeleton(height: h, width: 165, borderRadius: 14),
      ),
    );
  }

  Widget _productGrid(BuildContext context, int columns) {
    final cols = AppResponsive.sectionColumns(context, columns, max: 5);
    final limit = int.tryParse((section.content['limit'] ?? '').toString()) ?? 6;
    final rows = ((limit.clamp(2, 6)) / cols).ceil().clamp(1, 2);
    final width = MediaQuery.sizeOf(context).width - 32;
    final cellW = (width - 10 * (cols - 1)) / cols;
    final cellH = ProductCard.groceryCardHeight(
      cardWidth: cellW,
      showImage: section.flag('show_image', fallback: true),
      showPrice: section.flag('show_price', fallback: true),
      showAddButton: section.flag('show_add_button', fallback: true),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (var r = 0; r < rows; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  for (var c = 0; c < cols; c++) ...[
                    if (c > 0) const SizedBox(width: 10),
                    Expanded(child: ProductCardSkeleton(height: cellH, width: cellW, borderRadius: 14)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _list() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            for (var i = 0; i < 3; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    ShimmerBox(width: 64, height: 64, borderRadius: 12),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [ShimmerLine(height: 12), SizedBox(height: 8), ShimmerLine(width: 80, height: 10)],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );

  Widget _categoryGrid(BuildContext context, int columns) {
    final cols = (columns >= 2 && columns <= 4) ? columns : 3;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (var r = 0; r < 2; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  for (var c = 0; c < cols; c++) ...[
                    if (c > 0) const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        children: [
                          AspectRatio(aspectRatio: 1, child: ShimmerBox(borderRadius: 14)),
                          SizedBox(height: 6),
                          ShimmerLine(width: 50, height: 9),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _circleRail(BuildContext context) => SizedBox(
        height: AppResponsive.scaledHeight(context, 92),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 6,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, __) => const Column(children: [ShimmerCircle(size: 64), SizedBox(height: 6), ShimmerLine(width: 48, height: 9)]),
        ),
      );

  Widget _quickCards() {
    final n = section.slides.length.clamp(1, 4);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            const Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
          ],
        ],
      ),
    );
  }

  Widget _twoCards(double h) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(child: ShimmerBox(height: h, borderRadius: 20)),
            const SizedBox(width: 12),
            Expanded(child: ShimmerBox(height: h, borderRadius: 20)),
          ],
        ),
      );

  /// A product / category section: which shape depends on the layout the admin picked.
  Widget _driven(BuildContext context) {
    final t = section.template;
    final layout = t == 'grocery_section'
        ? (section.settings['layout'] ?? 'horizontal').toString()
        : t == 'product_grid'
            ? (section.settings['columns']?.toString() == '3' ? 'grid' : 'grid_2')
            : t == 'festival_showcase'
                ? (section.settings['product_layout'] == 'grid' ? 'grid_2' : 'horizontal')
                : const {
                      'compact_product_list': 'compact_list',
                      'quick_add_list': 'quick_add_list',
                      'deal_cards': 'deal_cards',
                      'featured_hero': 'featured_hero',
                      'category_grid': 'category_tile_grid',
                      'circular_category_rail': 'circular_category_rail',
                    }[t] ??
                    'horizontal';
    final columns = int.tryParse(section.settings['columns']?.toString() ?? '') ?? 3;
    switch (layout) {
      case 'grid':
        return _productGrid(context, 3);
      case 'grid_2':
        return _productGrid(context, 2);
      case 'compact_list':
      case 'quick_add_list':
        return _list();
      case 'deal_cards':
        return _twoCards(190);
      case 'featured_hero':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AspectRatio(aspectRatio: 1.25, child: const ShimmerBox(borderRadius: 20)),
        );
      case 'split_featured':
      case 'masonry':
        return _twoCards(220);
      case 'category_tile_grid':
        return _categoryGrid(context, columns);
      case 'circular_category_rail':
        return _circleRail(context);
      default:
        return _productRail(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = section.template;
    final Widget body;
    if (t == 'ad_carousel' && section.slides.length >= 2) {
      body = _coverflow(context);
    } else if (t == 'ad_carousel' || t == 'single_banner') {
      body = _banner(context);
    } else if (t == 'quick_access_cards') {
      body = _quickCards();
    } else if (t == 'combo_offers') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (_hasTitle) _title(), _twoCards(230)]);
    } else if (t == 'bestseller_tiles') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (_hasTitle) _title(), _categoryGrid(context, 3)]);
    } else if (t == 'service_category_grid') {
      final circular = section.settings['layout']?.toString() == 'circular_category_rail';
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [if (_hasTitle) _title(), circular ? _circleRail(context) : _categoryGrid(context, int.tryParse(section.settings['columns']?.toString() ?? '') ?? 3)],
      );
    } else if (t == 'service_collection' || t == 'service_packages') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (_hasTitle) _title(), _productRail(context)]);
    } else if (t == 'banner_product_rail' || (t == 'grocery_section' && section.slides.isNotEmpty)) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_banner(context), const SizedBox(height: 10), if (_hasTitle) _title(), _driven(context)],
      );
    } else if (t == 'festival_showcase' || t == 'offers_rail' || t == 'tabbed_showcase') {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hasTitle) _title(),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: AspectRatio(aspectRatio: 16 / 6, child: const ShimmerBox(borderRadius: 16))),
          const SizedBox(height: 10),
          _productRail(context),
        ],
      );
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (_hasTitle) _title(), _driven(context)]);
    }
    return Padding(padding: const EdgeInsets.only(bottom: 14), child: body);
  }
}

// ───────────────────────── nothing saved yet ─────────────────────────

/// The first launch (no saved page): a typical Home - banner, quick cards, a rail, a category row, a rail.
class _GenericHomeSkeleton extends StatelessWidget {
  const _GenericHomeSkeleton();

  Widget _title() => const Padding(
        padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
        child: Align(alignment: Alignment.centerLeft, child: ShimmerBox(width: 150, height: 16, borderRadius: 6)),
      );

  @override
  Widget build(BuildContext context) {
    final h = ProductCard.groceryCardHeight(cardWidth: 165);
    Widget rail() => SizedBox(
          height: h,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 4,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, __) => ProductCardSkeleton(height: h, width: 165, borderRadius: 14),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(aspectRatio: AppResponsive.bannerAspect(context, 2), child: const ShimmerBox(borderRadius: 0)),
        const SizedBox(height: 16),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
              SizedBox(width: 10),
              Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
              SizedBox(width: 10),
              Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
            ],
          ),
        ),
        _title(),
        rail(),
        _title(),
        SizedBox(
          height: AppResponsive.scaledHeight(context, 84),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 6,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, __) => const ShimmerCircle(size: 64),
          ),
        ),
        _title(),
        rail(),
        const SizedBox(height: 16),
      ],
    );
  }
}
