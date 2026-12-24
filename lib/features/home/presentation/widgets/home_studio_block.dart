import 'book_again_section.dart';
import 'card_panel.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/storefront_routes.dart';
import '../../../../shared/layout/responsive.dart';
import '../../../../shared/navigation/admin_link_resolver.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/banner_media.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../catalog/data/marketplace_catalog_repository.dart';
import '../../../catalog/domain/catalog_models.dart';
import '../../../catalog/domain/catalog_providers.dart';
import '../../../catalog/presentation/screens/combo_offers_screen.dart' show ComboOfferCard;
import '../../../catalog/presentation/widgets/product_card.dart';
import '../../../stores/presentation/store_shortcuts_row.dart';
import '../../data/home_studio_repository.dart';
import '../../data/homepage_repository.dart';
import '../../domain/grocery_section_layout.dart';
import 'grocery_section_layouts.dart';
import 'home_layout_skeleton.dart';
import 'offers_rail.dart';
import 'studio_title.dart';
import 'tabbed_showcase.dart';

part 'home_studio_block_part2.dart';


/// The part of Home that Sevo Home Studio controls (everything under the
/// search bar and rotating greeting: hero video, banners, rails …).
///
/// While the page loads it reserves the banner height so nothing jumps.
/// Whenever Studio has nothing to show — flag off, nothing published,
/// network failure with no cached copy — it renders [fallback], which is the
/// exact legacy layout, so Home can never end up blank.
class HomeStudioBlock extends ConsumerWidget {
  const HomeStudioBlock({
    super.key,
    required this.pageKey,
    required this.aspectRatio,
    required this.fallback,
  });

  final String pageKey;
  final double aspectRatio;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(homeStudioPageProvider(pageKey));
    return async.when(
      skipLoadingOnReload: true,
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(aspectRatio: aspectRatio, child: const ShimmerBox(borderRadius: 0)),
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
        ],
      ),
      error: (_, __) => fallback,
      data: (page) {
        if (page == null || page.useLegacy || page.sections.isEmpty) return fallback;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final section in page.sections) ...[
              StudioSectionView(key: ValueKey(section.id), section: section, pageKey: pageKey),
            ],
          ],
        );
      },
    );
  }
}

/// Slivers for the area BELOW the wave banner, or `null` when Studio has
/// nothing to show (flag off, nothing published, still loading with no cache,
/// network failure) so the caller renders the legacy sections instead.
List<Widget>? homeStudioContentSlivers(WidgetRef ref, String pageKey, {Widget? footer}) {
  final async = ref.watch(homeStudioPageProvider(pageKey));
  final page = async.valueOrNull;
  // First load with nothing saved: show a skeleton of the page instead of
  // flashing the old layout and then jumping to the new one.
  if (page == null && async.isLoading) {
    return [
      SliverToBoxAdapter(child: HomeSectionsSkeleton(pageKey: pageKey)),
      if (footer != null) SliverToBoxAdapter(child: footer),
    ];
  }
  if (page == null || page.useLegacy || page.sections.isEmpty) return null;
  return [
    // A lazy list, not one big Column: only the sections on screen (plus the scroll view's cacheExtent ahead) are
    // built, so only THEIR products and images are requested. Sections further down load as the customer scrolls
    // toward them. A Column inside a SliverToBoxAdapter built every section at once, so Home fired every request
    // on the page together and the visible part had to wait in the same queue.
    SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final section = page.sections[i];
          return StudioSectionView(key: ValueKey(section.id), section: section, pageKey: pageKey);
        },
        childCount: page.sections.length,
      ),
    ),
    const SliverToBoxAdapter(child: SizedBox(height: 14)),
    if (footer != null) SliverToBoxAdapter(child: footer),
  ];
}

// ───────────────────────── destinations ─────────────────────────

void openStudioDestination(BuildContext context, StudioDestination d, String pageKey) {
  final grocery = isGroceryPageKey(pageKey);
  final v = d.value;
  switch (d.type) {
    case 'url':
      handleAdminLinkTap(context, v, fallbackPath: '/');
    case 'route':
      handleAdminLinkTap(context, v.startsWith('/') || v.startsWith('http') ? v : '/$v', fallbackPath: '/');
    case 'category':
    case 'product':
    case 'service':
    case 'package':
    case 'collection':
    case 'search':
      // One decision point for category vs product (see StorefrontRoutes): a category ALWAYS opens its category page.
      final path = StorefrontRoutes.forDestination(type: d.type, value: v, slug: d.slug, grocery: grocery);
      if (path != null) context.push(path);
    case 'offer':
      context.push(_offerPath(v, grocery));
    default:
      break; // none: nothing to open
  }
}

/// "Offers page" destination -> /offers route. The admin stores the rule as a
/// query string in the destination value (mode=percent&v=60&cat=..&title=..).
String _offerPath(String value, bool grocery) {
  var q = value.trim();
  if (q.startsWith('?')) q = q.substring(1);
  if (!q.contains('scope=')) q = '${q.isEmpty ? '' : '$q&'}scope=${grocery ? 'grocery' : 'services'}';
  return '/offers?$q';
}

/// Home Studio destination -> the raw link string the legacy banner CTA
/// (MobileGrocerySection.bannerCtaLink) already understands.
String _destinationLink(StudioDestination d, {required bool grocery}) {
  final v = d.value;
  switch (d.type) {
    case 'url':
      return v;
    case 'route':
      return v.startsWith('/') || v.startsWith('http') ? v : '/$v';
    case 'category':
      final slug = d.slug.isNotEmpty ? d.slug : v;
      if (slug.isEmpty) return '';
      return grocery ? '/marketplace?category=$slug' : '?category=$slug';
    case 'product':
      return v.isEmpty ? '' : '/products/$v';
    case 'service':
    case 'package':
      return v.isEmpty ? '' : '/services/$v';
    case 'collection':
      return v.isEmpty ? '' : '/baskets/$v';
    case 'search':
      return '/search?mode=${grocery ? 'groceries' : 'services'}${v.isEmpty ? '' : '&q=${Uri.encodeQueryComponent(v)}'}';
    case 'offer':
      return _offerPath(v, grocery);
    default:
      return '';
  }
}

// ───────────────────────── section dispatcher ─────────────────────────

class StudioSectionView extends ConsumerWidget {
  const StudioSectionView({super.key, required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (section.template == 'grocery_section' && section.settings['layout'] == 'cutout_panel') {
      return _spaced(_CutoutPanel(section: section, pageKey: pageKey));
    }
    switch (section.template) {
      case 'ad_carousel':
      case 'single_banner':
        return _spaced(StudioBannerCarousel(section: section, pageKey: pageKey));
      case 'quick_access_cards':
        return _spaced(_QuickAccessCards(section: section, pageKey: pageKey));
      // The presets are Card Panel with a different starting look; the server sends the full settings.
      case 'card_panel':
      case 'festival_panel':
      case 'titled_card_row':
      case 'store_tile_grid':
        return _spaced(CardPanel(section: section, pageKey: pageKey));
      case 'banner_product_rail':
        return _spaced(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (section.slides.isNotEmpty) StudioBannerCarousel(section: section, pageKey: pageKey),
            if (section.slides.isNotEmpty) const SizedBox(height: 10),
            _GroceryDriven(section: section),
          ],
        ));
      case 'festival_showcase':
        return _spaced(_FestivalShowcase(section: section, pageKey: pageKey));
      case 'offers_rail':
        return _spaced(OffersRail(section: section));
      case 'combo_offers':
        return _spaced(_ComboOffers(section: section));
      case 'tabbed_showcase':
        return _spaced(TabbedShowcase(section: section, pageKey: pageKey));
      case 'bestseller_tiles':
        return _spaced(_BestsellerTiles(section: section, pageKey: pageKey));
      // Personal sections draw nothing (not even a gap) until the customer has something to show.
      case 'store_shortcuts':
        return StoreShortcutsRow(section: section); // draws nothing (not even a gap) when no store is live
      case 'book_again':
        return StudioBookAgain(section: section, pageKey: pageKey);
      case 'recently_viewed':
        return StudioRecentlyViewed(section: section, pageKey: pageKey);
      case 'service_category_grid':
        return _spaced(_ServiceCategoryGrid(section: section, pageKey: pageKey));
      case 'service_collection':
      case 'service_packages':
        return _spaced(_ServiceDriven(section: section, pageKey: pageKey));
      default:
        final type = (section.content['type'] ?? '').toString();
        if (type == 'manual_services' || type == 'service_category') {
          return _spaced(_ServiceDriven(section: section, pageKey: pageKey));
        }
        // Services page: category rails/grids must resolve against SERVICE
        // categories, never the grocery (Seller Hub) category tree.
        if (!isGroceryPageKey(pageKey) &&
            (type == 'manual_categories' || type == 'all_categories' || type == 'category' || type.isEmpty) &&
            _isCategoryTemplate(section.template)) {
          return _spaced(_ServiceCategoryGrid(
            section: section,
            pageKey: pageKey,
            circular: section.template == 'circular_category_rail',
          ));
        }
        return _spaced(_GroceryDriven(section: section));
    }
  }

  Widget _spaced(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 14), child: child);
}

bool _isCategoryTemplate(String t) =>
    t == 'circular_category_rail' || t == 'category_tile_grid' || t == 'category_grid' || t == 'masonry_category_grid' || t.contains('category');

// ───────────────────────── banners ─────────────────────────

double _aspect(String? key) {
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

class StudioBannerCarousel extends StatefulWidget {
  const StudioBannerCarousel({super.key, required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  State<StudioBannerCarousel> createState() => _StudioBannerCarouselState();
}

class _StudioBannerCarouselState extends State<StudioBannerCarousel> {
  late final PageController _controller = PageController();
  Timer? _timer;
  int _index = 0;

  List<StudioSlide> get _slides => widget.section.slides;

  @override
  void initState() {
    super.initState();
    _startAutoplay();
  }

  void _startAutoplay() {
    _timer?.cancel();
    final s = widget.section;
    if (_slides.length < 2 || !s.flag('autoplay', fallback: true)) return;
    final seconds = s.intSetting('interval_seconds', 4).clamp(2, 15);
    _timer = Timer.periodic(Duration(seconds: seconds), (_) {
      if (!mounted || !_controller.hasClients || !TickerMode.getNotifier(context).value) return; // paused while covered
      // Respect the OS "remove animations" setting: still advance, no slide.
      final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      final next = (_index + 1) % _slides.length;
      if (reduce) {
        _controller.jumpToPage(next);
      } else {
        _controller.animateToPage(next, duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_slides.isEmpty) return const SizedBox.shrink();
    // Advertisement Carousel: peek style (centre banner with the previous /
    // next banners showing at the edges). Other banner templates are unchanged.
    if (widget.section.template == 'ad_carousel' && _slides.length >= 2) {
      return _StudioCoverflow(key: ValueKey('cf-${widget.section.id}'), section: widget.section, pageKey: widget.pageKey);
    }
    final ratio = AppResponsive.bannerAspect(context, _aspect(widget.section.settings['aspect']?.toString()));
    final showDots = _slides.length > 1 && widget.section.flag('indicators', fallback: true);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Edge to edge: the banner uses the phone's full width (no side
        // margins, no rounded corners).
        SizedBox(
          width: double.infinity,
          child: ClipRect(
            child: AspectRatio(
              aspectRatio: ratio,
              child: Listener(
                // A touch pauses autoplay until the next page change.
                onPointerDown: (_) => _timer?.cancel(),
                onPointerUp: (_) => _startAutoplay(),
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) {
                    final slide = _slides[i];
                    return Semantics(
                      button: slide.destination.type != 'none',
                      label: slide.alt.isNotEmpty ? slide.alt : slide.title,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => openStudioDestination(context, slide.destination, widget.pageKey),
                        child: BannerMedia(url: slide.imageUrl, title: slide.title.isEmpty ? null : slide.title),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        if (showDots) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _slides.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 6,
                  width: i == _index ? 18 : 6,
                  decoration: BoxDecoration(
                    color: i == _index ? AppColors.swatch1A1A1A : const Color(0x551A1A1A),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ───────────────── peek ad carousel ─────────────────

/// Advertisement Carousel animation: one banner is centred at (almost) full
/// width and the previous / next banners peek in from the left and right
/// edges, all the same size with a small gap and rounded corners. Swiping or
/// autoplay slides the whole row. Loops endlessly.
class _StudioCoverflow extends StatefulWidget {
  const _StudioCoverflow({super.key, required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  State<_StudioCoverflow> createState() => _StudioCoverflowState();
}

class _StudioCoverflowState extends State<_StudioCoverflow> {
  // Measured from the reference design: the centre banner is ~66% of the
  // screen width and the neighbours are ~89% of its size, so a slice of each
  // neighbour peeks in with a small gap and no padding between pages.
  static const double _fraction = 0.66;
  static const double _sideScale = 0.89;

  List<StudioSlide> get _slides => widget.section.slides;
  int get _n => _slides.length;

  late final int _initial = _n * 1000;
  late final PageController _c = PageController(viewportFraction: _fraction, initialPage: _initial);
  late int _cur = _initial;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startAutoplay();
  }

  void _startAutoplay() {
    _timer?.cancel();
    if (!widget.section.flag('autoplay', fallback: true)) return;
    final seconds = widget.section.intSetting('interval_seconds', 4).clamp(2, 15);
    _timer = Timer.periodic(Duration(seconds: seconds), (_) {
      if (!mounted || !_c.hasClients || !TickerMode.getNotifier(context).value) return; // paused while covered
      final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (reduce) {
        _c.jumpToPage(_cur + 1);
      } else {
        _c.nextPage(duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reference card shape is ~1.45:1 for the standard banner size.
    final double ratio = (AppResponsive.bannerAspect(context, _aspect(widget.section.settings['aspect']?.toString())) / 1.38).clamp(0.8, 2.4).toDouble();
    final showDots = widget.section.flag('indicators', fallback: true);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final cardH = box.maxWidth * _fraction / ratio;
            return SizedBox(
              height: cardH,
              child: Listener(
                onPointerDown: (_) => _timer?.cancel(),
                onPointerUp: (_) => _startAutoplay(),
                child: PageView.builder(
                  controller: _c,
                  onPageChanged: (k) => setState(() => _cur = k),
                  itemBuilder: (context, k) {
                    final slide = _slides[k % _n];
                    return Semantics(
                      button: true,
                      label: slide.alt.isNotEmpty ? slide.alt : slide.title,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (k == _cur) {
                            openStudioDestination(context, slide.destination, widget.pageKey);
                          } else {
                            _c.animateToPage(k, duration: const Duration(milliseconds: 450), curve: Curves.easeInOutCubic);
                          }
                        },
                        child: AnimatedBuilder(
                          animation: _c,
                          builder: (context, child) {
                            final page = (_c.hasClients && _c.position.haveDimensions)
                                ? (_c.page ?? _initial.toDouble())
                                : _initial.toDouble();
                            final d = (k - page).abs().clamp(0.0, 1.0).toDouble();
                            return Transform.scale(scale: 1 - (1 - _sideScale) * d, child: child);
                          },
                          child: Padding(
                            padding: EdgeInsets.zero,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: BannerMedia(url: slide.imageUrl, title: slide.title.isEmpty ? null : slide.title),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
        if (showDots && _n > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _n; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 6,
                  width: i == _cur % _n ? 18 : 6,
                  decoration: BoxDecoration(
                    color: i == _cur % _n ? AppColors.swatch1A1A1A : const Color(0x551A1A1A),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ───────────────────────── quick access cards ─────────────────────────

class _QuickAccessCards extends StatelessWidget {
  const _QuickAccessCards({required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  Widget build(BuildContext context) {
    final slides = section.slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (var i = 0; i < slides.length && i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                button: true,
                label: slides[i].alt.isNotEmpty ? slides[i].alt : slides[i].title,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => openStudioDestination(context, slides[i].destination, pageKey),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 40,
                          width: 40,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: AppRemoteImage(imageUrl: slides[i].imageUrl, fit: BoxFit.cover),
                          ),
                        ),
                        if (slides[i].title.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            slides[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.swatch1A1A1A),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── product / category templates ─────────────────────────

const _layoutByTemplate = {
  'product_carousel': 'horizontal',
  'bestsellers': 'horizontal',
  'compact_product_list': 'compact_list',
  'quick_add_list': 'quick_add_list',
  'deal_cards': 'deal_cards',
  'featured_hero': 'featured_hero',
  'banner_product_rail': 'horizontal',
  'category_grid': 'category_tile_grid',
  'circular_category_rail': 'circular_category_rail',
};

Map<String, String> _slugMap(dynamic raw) => raw is Map
    ? {for (final e in raw.entries) e.key.toString(): (e.value ?? '').toString()}
    : const {};

List<int> _ints(dynamic raw) => raw is List
    ? raw.map((v) => int.tryParse(v.toString())).whereType<int>().toList()
    : const <int>[];

/// Renders a Studio product/category section with the app's existing
/// grocery section renderer, so cards, add-to-cart and prices behave exactly
/// like the rest of Home (live data, never copied into the page).
class _GroceryDriven extends ConsumerWidget {
  const _GroceryDriven({required this.section});

  final StudioSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = section.template;
    final c = section.content;
    final type = (c['type'] ?? '').toString();

    var categoryIds = <int>[];
    var productIds = <int>[];
    if (type == 'manual_categories') {
      categoryIds = _ints(c['ids']);
    } else if (type == 'all_categories') {
      final tree = ref.watch(marketplaceCategoryTreeProvider).valueOrNull ?? const [];
      categoryIds = [for (final root in tree) root.id];
    } else if (type == 'category') {
      final id = int.tryParse((c['category_id'] ?? '').toString());
      if (id != null) categoryIds = [id];
    } else if (type == 'manual') {
      productIds = _ints(c['ids']);
    } else {
      // Rule-based sources (bestselling, new arrivals …) are not resolved in
      // the app yet — hide rather than show an arbitrary product list.
      debugPrint('[HomeStudio] source "$type" for ${section.template} not supported in the app yet');
      return const SizedBox.shrink();
    }
    if (categoryIds.isEmpty && productIds.isEmpty) return const SizedBox.shrink();

    var layout = _layoutByTemplate[t];
    if (t == 'product_grid') layout = section.settings['columns']?.toString() == '3' ? 'grid' : 'grid_2';
    // "Grocery Section" template = the same 12 layouts as Mobile Grocery Sections.
    if (t == 'grocery_section') layout = (section.settings['layout'] ?? 'horizontal').toString();
    if (t == 'festival_showcase') layout = section.settings['product_layout'] == 'grid' ? 'grid_2' : 'horizontal';
    layout ??= 'horizontal';

    final limit = int.tryParse((c['limit'] ?? '').toString()) ?? 10;
    final columns = int.tryParse(section.settings['columns']?.toString() ?? '') ?? 3;

    final mapped = MobileGrocerySection(
      id: section.id,
      title: section.title,
      layout: GrocerySectionLayoutX.fromRaw(layout),
      categoryIds: categoryIds,
      productIds: productIds,
      maxProducts: limit > 0 ? limit : 10,
      configuredMaxProducts: limit > 0 ? limit : null,
      showSeeAll: section.flag('see_all'),
      showProductImage: section.flag('show_image', fallback: true),
      showProductPrice: section.flag('show_price', fallback: true),
      showProductDiscount: section.flag('show_discount', fallback: true),
      showAddButton: section.flag('show_add_button', fallback: true),
      titleImageUrl: section.titleImage,
      titleFont: section.titleFont,
      showCategoryImage: section.flag('show_category_image', fallback: true),
      showCategoryName: section.flag('show_category_name', fallback: true),
      showCategoryProductCount: section.flag('show_category_count', fallback: true),
      categoryTileColumns: (columns >= 2 && columns <= 4) ? columns : 3,
      // Banner + Product Rail (Grocery Section template): the banner is the
      // section's slide; subtitle / button text come from its settings.
      bannerImageUrl: (t == 'grocery_section' && section.slides.isNotEmpty) ? section.slides.first.imageUrl : null,
      bannerTitle: (t == 'grocery_section' && section.slides.isNotEmpty) ? section.slides.first.title : '',
      bannerSubtitle: t == 'grocery_section' ? (section.settings['banner_subtitle'] ?? '').toString() : '',
      bannerCtaText: t == 'grocery_section' ? (section.settings['banner_cta_text'] ?? '').toString() : '',
      bannerCtaLink: (t == 'grocery_section' && section.slides.isNotEmpty)
          ? _destinationLink(section.slides.first.destination, grocery: true)
          : '',
    );
    return GrocerySectionResolver(section: mapped);
  }
}

// ───────────────────────── combo offers ─────────────────────────

/// "Combo Offers": the Seller Hub combo (basket) cards on Home, as a swipeable rail or a 2-column grid (admin picks in
/// the section's Layout setting). Uses the same card as the Combo Offers page; "See all" opens that page.
class _ComboOffers extends ConsumerWidget {
  const _ComboOffers({required this.section});

  final StudioSection section;

  static const double _extra = 154; // the card's info panel under its square-ish photo (same rule as the full page)

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(marketplaceBasketsProvider);
    final limit = section.intSetting('limit', 8).clamp(2, 40);
    final title = section.title.isNotEmpty ? section.title : 'Combo Offers';
    final subtitle = (section.settings['subtitle'] ?? '').toString().trim();
    final grid = (section.settings['layout'] ?? 'rail').toString() == 'grid';

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StudioTitle(
                  text: title,
                  imageUrl: section.titleImage,
                  font: section.titleFont,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.swatch1A1A1A),
                ),
                if (subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ),
              ],
            ),
          ),
          if (section.flag('see_all', fallback: true))
            TextButton(
              onPressed: () => context.push('/baskets'),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: const Text('See all', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
            ),
        ],
      ),
    );

    return async.when(
      skipLoadingOnReload: true,
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(child: ShimmerBox(height: 230, borderRadius: 20)),
              SizedBox(width: 10),
              Expanded(child: ShimmerBox(height: 230, borderRadius: 20)),
            ]),
          ),
        ],
      ),
      // A failed load hides the section instead of showing an error in the middle of Home.
      error: (_, __) => const SizedBox.shrink(),
      data: (all) {
        final list = all.take(limit).toList();
        if (list.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (grid)
              LayoutBuilder(builder: (context, c) {
                const pad = 16.0;
                const gap = 10.0;
                final cell = (c.maxWidth - pad * 2 - gap) / 2;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: pad),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisExtent: cell + _extra,
                      crossAxisSpacing: gap,
                      mainAxisSpacing: gap,
                    ),
                    itemCount: list.length,
                    itemBuilder: (_, i) => ComboOfferCard(key: ValueKey('combo-${list[i].id}'), basket: list[i]),
                  ),
                );
              })
            else
              LayoutBuilder(builder: (context, c) {
                // About 2.2 cards visible so the next one peeks in and the rail is obviously swipeable.
                final w = ((c.maxWidth - 16) / 2.2).clamp(140.0, 200.0);
                return SizedBox(
                  height: w + _extra,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) => SizedBox(width: w, child: ComboOfferCard(key: ValueKey('combo-${list[i].id}'), basket: list[i])),
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}

// ───────────────────────── festival showcase ─────────────────────────

Color _hexColor(dynamic raw, Color fallback) {
  final h = (raw ?? '').toString().trim().replaceAll('#', '');
  if (h.length != 6 && h.length != 8) return fallback;
  final v = int.tryParse(h, radix: 16);
  if (v == null) return fallback;
  return Color(h.length == 6 ? (0xFF000000 | v) : v);
}

/// Festive coloured panel: transparent cut-out image(s) stand out of the
/// gradient, with the products / services listed beneath. Products and
/// services are live (resolved by the existing Studio renderers).
class _FestivalShowcase extends StatelessWidget {
  const _FestivalShowcase({required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  @override
  Widget build(BuildContext context) {
    final st = section.settings;
    final start = _hexColor(st['background'], AppColors.warning);
    final end = _hexColor(st['background_end'], AppColors.amber700);
    final dark = (st['text_color'] ?? 'light').toString() == 'dark';
    final fg = dark ? AppColors.gray800 : Colors.white;
    final pos = (st['hero_position'] ?? 'right').toString();
    final title = section.title.isNotEmpty ? section.title : 'Festival Specials';
    final subtitle = (st['subtitle'] ?? '').toString();
    final badge = (st['badge_text'] ?? '').toString();
    final dest = StudioDestination.fromJson(st['see_all_destination']);
    final showSeeAll = section.flag('see_all', fallback: true) && dest.type != 'none';
    // The same picture uploaded as both the title image and the hero would show twice: draw it once, as the title.
    final hero0 = section.slides.isNotEmpty ? section.slides.first : null;
    final hero = (hero0 != null && section.titleImage.trim().isNotEmpty && hero0.imageUrl.trim() == section.titleImage.trim()) ? null : hero0;
    final extras = section.slides.skip(1).take(2).toList();

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (badge.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: fg.withOpacity(0.2), borderRadius: BorderRadius.circular(20)),
            child: Text(badge.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: fg)),
          ),
        StudioTitle(text: title, imageUrl: section.titleImage, font: section.titleFont, maxLines: 3, imageHeight: 40, style: TextStyle(fontSize: 22, height: 1.1, fontWeight: FontWeight.w900, color: fg)),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(fontSize: 12.5, color: fg.withOpacity(0.9))),
        ],
        if (showSeeAll) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => openStudioDestination(context, dest, pageKey),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(20)),
              child: Text('See all', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: dark ? Colors.white : end)),
            ),
          ),
        ],
      ],
    );

    Widget cutout(StudioSlide? s, double h) => s == null
        ? SizedBox(height: h)
        : GestureDetector(
            onTap: s.destination.type == 'none' ? null : () => openStudioDestination(context, s.destination, pageKey),
            child: SizedBox(
              height: h,
              child: AppRemoteImage(imageUrl: s.imageUrl, fit: BoxFit.contain),
            ),
          );

    final heroStack = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        cutout(hero, pos == 'top' ? 150 : 130),
        for (var i = 0; i < extras.length; i++)
          Positioned(
            left: i == 0 ? -14 : null,
            right: i == 1 ? -8 : null,
            bottom: i == 0 ? -4 : null,
            top: i == 1 ? -10 : null,
            child: SizedBox(width: 52, height: 52, child: AppRemoteImage(imageUrl: extras[i].imageUrl, fit: BoxFit.contain)),
          ),
      ],
    );

    final Widget header;
    if (pos == 'top') {
      header = Column(children: [Center(child: heroStack), const SizedBox(height: 10), Align(alignment: Alignment.centerLeft, child: text)]);
    } else {
      final heroBox = SizedBox(width: 128, child: heroStack);
      header = Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: pos == 'left'
            ? [heroBox, const SizedBox(width: 12), Expanded(child: text)]
            : [Expanded(child: text), const SizedBox(width: 12), heroBox],
      );
    }

    // The list reuses the live renderers; title / see-all are drawn by the panel.
    final inner = StudioSection(
      id: section.id,
      template: section.template,
      name: section.name,
      // The panel already drew the title (text or uploaded image); blank it here or the list draws it a second time.
      settings: {...st, 'title': '', 'title_image': '', 'see_all': false},
      slides: const [],
      content: section.content,
    );
    final type = (section.content['type'] ?? '').toString();
    final isService = type == 'manual_services' || type == 'service_category';

    // "Horizontal product rows": the hand-picked products are split into N separate horizontal rails (each scrolls on
    // its own) instead of one long rail. Only for hand-picked products in the rail layout.
    final railRows = (int.tryParse(st['rail_rows']?.toString() ?? '') ?? 1).clamp(1, 5).toInt();
    final pickedIds = _ints(section.content['ids']);
    final cap = int.tryParse((section.content['limit'] ?? '').toString()) ?? pickedIds.length;
    final ids = pickedIds.length > cap && cap > 0 ? pickedIds.sublist(0, cap) : pickedIds;
    final Widget products;
    if (!isService && type == 'manual' && railRows > 1 && ids.length > 1 && st['product_layout'] != 'grid') {
      final per = (ids.length / railRows.clamp(1, ids.length)).ceil();
      products = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < ids.length; i += per)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
              child: _GroceryDriven(
                section: StudioSection(
                  id: '${section.id}-row$i',
                  template: section.template,
                  name: section.name,
                  settings: inner.settings,
                  slides: const [],
                  content: {
                    ...section.content,
                    'ids': ids.sublist(i, i + per > ids.length ? ids.length : i + per),
                    'limit': per,
                  },
                ),
              ),
            ),
        ],
      );
    } else {
      products = isService ? _ServiceDriven(section: inner) : _GroceryDriven(section: inner);
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(14, 16, 0, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [start, end]),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(right: 14), child: header),
          const SizedBox(height: 14),
          products,
        ],
      ),
    );
  }
}
