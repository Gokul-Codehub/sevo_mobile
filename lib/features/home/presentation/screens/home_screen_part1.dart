part of 'home_screen.dart';

/// Keyword-matched fallback icon for a quick-access card that has no admin
/// image yet — mirrors the `_styleFor`/`_heroCopyFor` keyword-mapping
/// pattern already used in all_services_screen.dart / category_detail_
/// screen.dart, so a newly admin-added card (anything beyond the original
/// Groceries/Services pair) still gets a sensible icon instead of a blank
/// tile. Falls back to a generic storefront icon for anything unrecognized.
IconData _quickAccessFallbackIcon(String labelOrId) {
  final key = labelOrId.toLowerCase();
  if (key.contains('grocer') || key.contains('vegetable') || key.contains('fresh')) {
    return Icons.eco_rounded;
  }
  if (key.contains('service') || key.contains('repair') || key.contains('appliance')) {
    return Icons.home_repair_service_rounded;
  }
  if (key.contains('clean')) return Icons.cleaning_services_rounded;
  if (key.contains('electric')) return Icons.electrical_services_rounded;
  if (key.contains('plumb')) return Icons.plumbing_rounded;
  if (key.contains('paint')) return Icons.format_paint_rounded;
  return Icons.storefront_rounded;
}

/// Keyword-matched fallback accent color, same mapping rule as
/// [_quickAccessFallbackIcon].
Color _quickAccessFallbackColor(String labelOrId) {
  final key = labelOrId.toLowerCase();
  if (key.contains('grocer') || key.contains('vegetable') || key.contains('fresh')) {
    return AppColors.groceryGreen;
  }
  if (key.contains('clean')) return const Color(0xFF0EA5E9);
  if (key.contains('electric')) return AppColors.warning;
  if (key.contains('plumb')) return AppColors.serviceBlue;
  if (key.contains('paint')) return const Color(0xFFDB2777);
  return AppColors.serviceBlue;
}

/// Resolves a quick-access card's tap destination. Admin-configured `link`
/// wins when present (either a bare category slug/path like
/// "/categories/vegetables_groceries" or a "?category=slug" query shape,
/// both of which the web admin's other link fields already use); otherwise
/// falls back to the original hardcoded behavior for the two built-in ids
/// so existing Groceries/Services taps keep working unchanged.
/// Resolves an admin-entered click-through link (e.g. "?category=cleaning"
/// or a full app path) the same way [_handleQuickAccessTap] does for the
/// quick-access cards — added 2026-09-23 alongside [MobileBestsellerItem]
/// so the Bestsellers tiles' links behave identically instead of each
/// admin-link field growing its own slightly different parsing.
// Fixed 2026-09-28 per explicit report (a Bestseller click-through to
// "/marketplace?category=mkt-dairy-eggs" showing unrelated "random data"
// instead of the Dairy & Eggs products the same URL shows on the website):
// an admin link's `category=<slug>` can belong to either of two completely
// separate catalogs — the Vegetable Inventory tree (`/categories/:slug`,
// CategoryDetailScreen) or the Seller Hub Marketplace tree
// (`/groceries/seller-hub`, SellerHubGroceriesScreen,
// MarketplaceCategory.slug). Sending a marketplace slug to the Vegetable
// Inventory endpoint doesn't fail loudly — the backend just ignores the
// unmatched filter and returns an unrelated default set, which is exactly
// the "random data" that was reported. The two catalogs' slugs aren't
// distinguishable by shape alone, but the admin's marketplace links always
// carry the "/marketplace" path segment (matching the web app's own
// `/marketplace?category=...` route) — checked first, before falling back
// to the Vegetable Inventory route for every other category link.
// Extracted 2026-10-05 into shared/navigation/admin_link_resolver.dart
// (resolveAdminCategoryLinkRoute / handleAdminLinkTap) so the new Banner +
// Product Rail grocery-section CTA (grocery_section_layouts.dart) reuses
// the exact same admin-link interpretation instead of a second copy of
// this regex — these two are now thin wrappers so every call site below
// (and _handleQuickAccessTap's own use of _resolveCategoryLinkRoute)
// keeps working unchanged. The shared version also gained external
// http(s) URL support (url_launcher) that this app didn't have before.
String _resolveCategoryLinkRoute(String link, String slug) =>
    resolveAdminCategoryLinkRoute(link, slug);

void _handleAdminLinkTap(BuildContext context, String? rawLink, {required String fallbackPath}) =>
    handleAdminLinkTap(context, rawLink, fallbackPath: fallbackPath);

// Fixed 2026-09-28 per explicit report (tapping the admin's "Groceries" /
// "Vegetables & Fruits" quick-access cards — left with no click-through
// link configured, see Card #1/#3 in the admin's "Mobile Quick Access
// Cards" screen — opened an empty page, unlike "Services" which always
// worked): this used to push a hardcoded GUESSED slug
// ('/categories/vegetables_groceries') straight into the router with no
// live data behind it. That guess silently stops matching the moment the
// admin renames or restructures the real category — CategoryDetailScreen
// then can't resolve `currentCategory`, queries the backend with a slug
// nothing recognizes, and correctly comes back empty. Every other
// grocery-aware surface in this app ([Category.flowType]) already
// classifies categories off the LIVE list instead of a fixed slug guess —
// reused here, with the real [Category] passed as `extra` so
// CategoryDetailScreen never has to re-resolve it by slug at all.
void _handleQuickAccessTap(
  BuildContext context,
  MobileTopCardItem card,
  List<Category> liveCategories,
) {
  final link = card.link?.trim() ?? '';
  if (link.isNotEmpty) {
    final categoryMatch = RegExp(r'category=([\w-]+)').firstMatch(link);
    if (categoryMatch != null) {
      context.push(_resolveCategoryLinkRoute(link, categoryMatch.group(1)!));
      return;
    }
    if (link.startsWith('/')) {
      context.push(link);
      return;
    }
  }

  final key = '${card.id} ${card.label}'.toLowerCase();
  if (key.contains('grocer') || key.contains('vegetable') || key.contains('fruit')) {
    // Groceries live in the Seller Hub; the old Farm-Fresh category page is empty.
    context.push('/groceries/seller-hub');
    return;
  }
  context.push('/categories');
}

/// Skeleton placeholder for a horizontal row of product/service cards
/// while their data is loading — added 2026-09-19 per explicit correction
/// ("supposed to be the reloading stating showing in skeleton reload"):
/// pull-to-refresh now re-fetches in place rather than restarting the app,
/// so these loading branches needed a real skeleton instead of a bare
/// centered spinner to actually read as "reloading," not "something
/// broke." Mirrors the 165-wide card shape used once data arrives.
class _HorizontalShimmerRow extends StatelessWidget {
  const _HorizontalShimmerRow({this.height = 228});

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

/// One [SliverToBoxAdapter] rendering every admin-curated Seller Hub
/// department as its own titled, horizontally-scrolling product carousel —
/// see [marketplaceHomeSectionsProvider]'s doc comment for why this
/// replaces "Essential Picks" and how the admin controls it (no separate
/// curation screen: they already manage this tree via "Superadmin Console
/// → Seller Hub → Categories"). Renders nothing while the tree is loading
/// or empty — same "fail open, never blank the whole Home screen"
/// convention as every other optional Home section — so a slow or
/// unreachable vendor never blocks the rest of the page.
class _MarketplaceHomeSections extends ConsumerWidget {
  const _MarketplaceHomeSections();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Added 2026-09-30: the admin's own named, curated sections
    // (config['mobile']['grocerySections'] — see [MobileGrocerySection]
    // doc comment) win whenever at least one is configured, in the exact
    // order the admin set — same "admin data wins, auto-generated is only
    // a fallback" convention already used for Bestsellers above. Only
    // falls back to the auto-generated "one section per real
    // sub-category" list when the admin hasn't curated any yet, so this
    // never blanks out on a fresh install.
    final curatedSections = ref.watch(homepageConfigProvider).valueOrNull?.grocerySections ?? const [];
    if (curatedSections.isNotEmpty) {
      return SliverToBoxAdapter(
        child: Column(
          children: [
            for (final section in curatedSections) ...[
              // 2026-10-05: the Grocery Home Section Builder upgrade moved
              // rendering out of this file and into GrocerySectionResolver
              // (grocery_section_layouts.dart), which now supports 5 layouts
              // (previously only horizontal/grid) and is where every future
              // layout gets added — see that file's doc comment.
              _StaggeredReveal(index: curatedSections.indexOf(section), child: GrocerySectionResolver(section: section)),
              const SizedBox(height: 14),
            ],
          ],
        ),
      );
    }

    final autoSections = ref.watch(marketplaceHomeSectionsProvider);
    if (autoSections.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

    return SliverToBoxAdapter(
      child: Column(
        children: [
          for (final section in autoSections) ...[
            _StaggeredReveal(index: autoSections.indexOf(section), child: _MarketplaceDepartmentCarousel(section: section)),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

/// Loads Home's product sections top to bottom instead of all at once: the first two start immediately, each later one
/// starts a little after the one above it (placeholder until then). Fewer requests compete at the start, so the part
/// the customer is looking at arrives first; once a section has started it stays built.
class _StaggeredReveal extends StatefulWidget {
  const _StaggeredReveal({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<_StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<_StaggeredReveal> {
  bool _show = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final i = widget.index < 0 ? 0 : widget.index;
    if (i < 2) {
      _show = true;
    } else {
      _timer = Timer(Duration(milliseconds: 350 * (i - 1 > 6 ? 6 : i - 1)), () {
        if (mounted) setState(() => _show = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _show ? widget.child : const SizedBox(height: 308, child: _HorizontalShimmerRow(height: 308));
}

// _CuratedGrocerySectionCarousel was removed 2026-10-05 — its rendering
// moved to GrocerySectionResolver (grocery_section_layouts.dart) as part of
// the Grocery Home Section Builder upgrade, which extended this from 2
// layouts to 5 (Phase 1) without growing this file's conditional branches.

/// One department's title row ("See all" deep-links into
/// [SellerHubGroceriesScreen]/[SellerHubVegetablesScreen], whichever root
/// [MarketplaceHomeSection.isVegetableRoot] says this department belongs
/// to) plus its horizontally-scrolling, real-price/real-stock product
/// strip — same [ProductCard] compact layout "Essential Picks" used.
class _MarketplaceDepartmentCarousel extends ConsumerWidget {
  const _MarketplaceDepartmentCarousel({required this.section});

  final MarketplaceHomeSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageAsync = ref.watch(marketplaceHomeStripProvider(section.category.id));

    return pageAsync.when(
      skipLoadingOnReload: true,
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context),
          const SizedBox(height: 12),
          const SizedBox(height: 308, child: _HorizontalShimmerRow(height: 308)),
        ],
      ),
      error: (err, st) => const SizedBox.shrink(),
      data: (page) {
        if (page.products.isEmpty) return const SizedBox.shrink();
        final items = page.products.map((p) => p.toServiceItem()).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(context),
            const SizedBox(height: 12),
            SizedBox(
              height: 308,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) => SizedBox(
                  width: 165,
                  child: RepaintBoundary(child: ProductCard(service: items[i])),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final route = section.isVegetableRoot ? '/vegetables/seller-hub' : '/groceries/seller-hub';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              section.category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => context.push('$route?category=${section.category.slug}'),
            child: Text(
              'See all',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: HomeFlowTheme.groceries.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Background painter for the unified active container.
///
/// Merges the active switcher tab (Groceries / Services) and the
/// body below (Search Bar, Category quick tiles, Promo Banner) into
/// ONE continuous, themed container sharing the active card's
/// background color, exactly matching Swiggy (Images 3 & 4) and
/// the user's annotated layout (Images 1 & 2).
class _UnifiedActiveBackgroundPainter extends CustomPainter {
  _UnifiedActiveBackgroundPainter({
    required this.progress,
    required this.servicesGradient,
    required this.groceriesGradient,
    required this.tabHeight,
    required this.padX,
    required this.gap,
    required this.servicesShadow,
    required this.groceriesShadow,
    required this.servicesOutline,
    required this.groceriesOutline,
  }) : super(repaint: progress);

  /// 0 = Services tab active (right), 1 = Groceries tab active (left).
  /// Values in between animate the raised tab sliding across; the painter
  /// repaints itself every animation tick without rebuilding any widgets.
  final Animation<double> progress;
  final LinearGradient servicesGradient;
  final LinearGradient groceriesGradient;
  final double tabHeight;
  final double padX;
  final double gap;
  final Color servicesShadow;
  final Color groceriesShadow;

  /// Darker shade of each mode's colour, used for the outline drawn around the
  /// tab section only (the raised tab and its shoulders — never the sides below
  /// it or the wavy bottom edge).
  final Color servicesOutline;
  final Color groceriesOutline;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const rTab = 18.0;
    const rBody = 24.0;
    const rInner = 14.0;
    final tabBoundary = w / 2;
    final t = progress.value.clamp(0.0, 1.0);
    final gradient = LinearGradient.lerp(servicesGradient, groceriesGradient, t)!;
    final shadowColor = Color.lerp(servicesShadow, groceriesShadow, t)!;

    // The raised tab spans [a, b]: Services = [w/2, w], Groceries = [0, w/2].
    final a = tabBoundary * (1 - t);
    final b = w - tabBoundary * t;

    // Corner radii on each side shrink to zero as the tab reaches that
    // outer edge, so the edge stays one straight line there.
    final sl = (a / (rBody + rInner)).clamp(0.0, 1.0);
    final sr = ((w - b) / (rBody + rInner)).clamp(0.0, 1.0);
    final rBodyL = rBody * sl;
    final rInnerL = rInner * sl;
    final rBodyR = rBody * sr;
    final rInnerR = rInner * sr;

    // The tab section's edge: left shoulder, raised tab, right shoulder. Shared
    // by the filled shape and its outline so the two always line up.
    void traceTabEdge(Path p) {
      // Left shoulder + fillet up into the raised tab.
      if (rBodyL > 0.01) {
        p.arcToPoint(Offset(rBodyL, tabHeight), radius: Radius.circular(rBodyL));
      }
      p.lineTo(a - rInnerL, tabHeight);
      p.quadraticBezierTo(a, tabHeight, a, tabHeight - rInnerL);
      p.lineTo(a, rTab);
      p.arcToPoint(Offset(a + rTab, 0), radius: const Radius.circular(rTab));
      // Tab top.
      p.lineTo(b - rTab, 0);
      p.arcToPoint(Offset(b, rTab), radius: const Radius.circular(rTab));
      // Right fillet + shoulder down to the outer right edge.
      p.lineTo(b, tabHeight - rInnerR);
      p.quadraticBezierTo(b, tabHeight, b + rInnerR, tabHeight);
      p.lineTo(w - rBodyR, tabHeight);
      if (rBodyR > 0.01) {
        p.arcToPoint(Offset(w, tabHeight + rBodyR), radius: Radius.circular(rBodyR));
      }
    }

    final path = Path()..moveTo(0, tabHeight + rBodyL);
    traceTabEdge(path);
    // Bottom edge: the SAME sine wave the banner above it is clipped with
    // (see [_WaveBottomClipper]) — same amplitude, same wavelength, same
    // phase (the banner starts [_WaveBottomClipper.bannerInset] in from the
    // left and spans w - 2*inset) — so the two curves run exactly parallel
    // with an even gap between them, instead of a wavy banner sitting in a
    // plain rounded panel.
    const amp = _WaveBottomClipper.defaultAmplitude;
    const inset = _WaveBottomClipper.bannerInset;
    final wavelength = (w - 2 * inset) / _WaveBottomClipper.defaultPeriods;
    double waveY(double x) =>
        h - amp + amp * math.sin(2 * math.pi * (x - inset) / wavelength);
    path.lineTo(w, waveY(w));
    for (double x = w; x >= 0; x -= 2) {
      path.lineTo(x, waveY(x));
    }
    path.lineTo(0, waveY(0));
    path.close();

    // Drop shadow
    canvas.drawShadow(path, shadowColor, 8.0, false);

    // Continuous theme gradient
    final paint = Paint()
      ..shader = gradient.createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, paint);

    // Outline around the tab section only — top and sides of the raised tab
    // and its shoulders, in a darker shade of the active mode's colour. The
    // path is left open, so nothing is drawn down the outer sides or along the
    // bottom.
    final outline = Path()..moveTo(0, tabHeight + rBodyL);
    traceTabEdge(outline);
    // Thin line whose two outer ends fade away, so it dissolves into the page
    // at the left and right edges instead of stopping abruptly.
    final lineColor = Color.lerp(servicesOutline, groceriesOutline, t)!;
    canvas.drawPath(
      outline,
      Paint()
        ..shader = LinearGradient(
          colors: [
            lineColor.withValues(alpha: 0.0),
            lineColor,
            lineColor,
            lineColor.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.14, 0.86, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _UnifiedActiveBackgroundPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.servicesGradient != servicesGradient ||
        oldDelegate.groceriesGradient != groceriesGradient ||
        oldDelegate.tabHeight != tabHeight ||
        oldDelegate.padX != padX ||
        oldDelegate.gap != gap ||
        oldDelegate.servicesShadow != servicesShadow ||
        oldDelegate.groceriesShadow != groceriesShadow ||
        oldDelegate.servicesOutline != servicesOutline ||
        oldDelegate.groceriesOutline != groceriesOutline;
  }
}

/// Cycling search hint animator that cross-fades popular search queries like Swiggy & Blinkit.
class _AnimatedSearchHints extends StatefulWidget {
  const _AnimatedSearchHints({
    super.key,
    required this.hints,
    required this.defaultPlaceholder,
  });

  final List<String> hints;
  final String defaultPlaceholder;

  @override
  State<_AnimatedSearchHints> createState() => _AnimatedSearchHintsState();
}

class _AnimatedSearchHintsState extends State<_AnimatedSearchHints> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.hints.isNotEmpty) {
      _timer = Timer.periodic(const Duration(milliseconds: 2800), (_) {
        // Paused while another page covers Home (TickerMode off): no rebuilds nobody can see.
        if (mounted && TickerMode.getNotifier(context).value) {
          setState(() {
            _index = (_index + 1) % widget.hints.length;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentText = widget.hints.isNotEmpty
        ? widget.hints[_index]
        : widget.defaultPlaceholder;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      // The default layout centres its children; the hint sits at the LEFT of
      // the search bar, right after the search icon.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.0, 0.35),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: Text(
        currentText,
        key: ValueKey<String>(currentText),
        style: const TextStyle(
          fontSize: 12.5,
          color: AppColors.textHint,
          fontWeight: FontWeight.w400,
        ),
        textAlign: TextAlign.left,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// The unified active section: renders the top switcher tabs and the themed
/// container below as one continuous visual unit.
class _UnifiedActiveModeSection extends StatefulWidget {
  const _UnifiedActiveModeSection({
    required this.flowMode,
    required this.flowTheme,
    required this.themeGroceries,
    required this.themeServices,
    required this.switcherCards,
    required this.onModeCardTap,
    required this.greetingText,
    required this.topCategoryTiles,
    required this.extraQuickAccessCards,
    required this.liveCategories,
  });

  final HomeFlowMode flowMode;
  final HomeFlowTheme flowTheme;
  final MobileHomeTheme themeGroceries;
  final MobileHomeTheme themeServices;
  final List<MobileTopCardItem> switcherCards;
  final ValueChanged<MobileTopCardItem> onModeCardTap;
  final String greetingText;
  final List<({String label, String? image, String? slug, VoidCallback onTap})> topCategoryTiles;
  final List<MobileTopCardItem> extraQuickAccessCards;
  final List<Category> liveCategories;

  @override
  State<_UnifiedActiveModeSection> createState() => _UnifiedActiveModeSectionState();
}

/// Drives the Groceries <-> Services switch animation: the raised tab slides
/// across and the container colour cross-fades (see
/// [_UnifiedActiveBackgroundPainter.progress]) instead of snapping.
class _UnifiedActiveModeSectionState extends State<_UnifiedActiveModeSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: widget.flowMode == HomeFlowMode.groceries ? 1.0 : 0.0,
  );
  late final Animation<double> _progress =
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);

  @override
  void didUpdateWidget(covariant _UnifiedActiveModeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flowMode != widget.flowMode) {
      _controller.animateTo(widget.flowMode == HomeFlowMode.groceries ? 1.0 : 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _UnifiedActiveModeBody(
      progress: _progress,
      flowMode: widget.flowMode,
      flowTheme: widget.flowTheme,
      themeGroceries: widget.themeGroceries,
      themeServices: widget.themeServices,
      switcherCards: widget.switcherCards,
      onModeCardTap: widget.onModeCardTap,
      greetingText: widget.greetingText,
      topCategoryTiles: widget.topCategoryTiles,
      extraQuickAccessCards: widget.extraQuickAccessCards,
      liveCategories: widget.liveCategories,
    );
  }
}

class _UnifiedActiveModeBody extends StatelessWidget {
  const _UnifiedActiveModeBody({
    required this.progress,
    required this.flowMode,
    required this.flowTheme,
    required this.themeGroceries,
    required this.themeServices,
    required this.switcherCards,
    required this.onModeCardTap,
    required this.greetingText,
    required this.topCategoryTiles,
    required this.extraQuickAccessCards,
    required this.liveCategories,
  });

  final Animation<double> progress;
  final HomeFlowMode flowMode;
  final HomeFlowTheme flowTheme;
  final MobileHomeTheme themeGroceries;
  final MobileHomeTheme themeServices;
  final List<MobileTopCardItem> switcherCards;
  final ValueChanged<MobileTopCardItem> onModeCardTap;
  final String greetingText;
  final List<({String label, String? image, String? slug, VoidCallback onTap})> topCategoryTiles;
  final List<MobileTopCardItem> extraQuickAccessCards;
  final List<Category> liveCategories;

  Widget _buildSearchBar(BuildContext context) {
    final isGroceries = flowMode == HomeFlowMode.groceries;
    final hints = isGroceries
        ? const [
            "Search 'fresh vegetables & fruits'",
            "Search 'milk, eggs & bread'",
            "Search 'cooking oil & atta'",
            "Search 'snacks & beverages'",
          ]
        : const [
            "Search 'AC service & repair'",
            "Search 'home deep cleaning'",
            "Search 'electrician & plumbing'",
            "Search 'appliance repair'",
          ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: GestureDetector(
        onTap: () => context.push(
          '/search?mode=${isGroceries ? 'groceries' : 'services'}',
        ),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider, width: 1.0),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C0F172A),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded,
                  color: flowTheme.accent, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: _AnimatedSearchHints(
                  key: ValueKey(flowMode),
                  hints: hints,
                  defaultPlaceholder: flowTheme.searchPlaceholder,
                ),
              ),
              const SizedBox(width: 4),
              Semantics(
                button: true,
                label: 'Search by voice',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => context.push('/search?mode=${isGroceries ? 'groceries' : 'services'}&voice=1'),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(Icons.mic_none_rounded, color: flowTheme.accent, size: 22),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isGroceries = flowMode == HomeFlowMode.groceries;
    const tabHeight = 84.0;
    const padX = 10.0;
    const gap = 10.0;

    // Groceries switched 2026-10-09 from green to a warm Blinkit-style yellow
    // ("make this kind of layout and color for the groceries section") —
    // a deeper golden yellow at the top easing to a pale butter yellow, with
    // near-black text on top of it (see [textOnContainer] below).
    final groceriesGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: HomeFlowTheme.panelColors(HomeFlowMode.groceries, themeGroceries),
    );
    // Light-blue Services container (2026-10-09, "shall we use light
    // blue for services as like uploaded reference image?") — replaces
    // the old dark navy gradient. Text drawn on it is dark now; see
    // [textOnContainer] below and _TopCardBanner's matching change.
    final servicesGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: HomeFlowTheme.panelColors(HomeFlowMode.services, themeServices),
    );
    // 2026-10-27: the panel colours are the admin's; text on them is kept
    // readable whatever they pick (ColorContrast keeps the colour as-is
    // when it already reads well).
    final panelMiddle = ColorContrast.middle(
        (isGroceries ? groceriesGradient : servicesGradient).colors);

    final groceriesShadow = const Color(0xFFD99A00).withValues(alpha: 0.28);
    // Darker shade of each mode's header colour — the outline round the tab
    // section (see _UnifiedActiveBackgroundPainter) and the inactive tab's border.
    final groceriesOutline = themeGroceries.cardOutlineColor ?? const Color(0xFFC98F00); // deep amber, from the yellow
    final servicesOutline = themeServices.cardOutlineColor ?? const Color(0xFF3F86D6); // deeper blue, from the sky blue
    // Active tab label: a deeper shade still, so it reads on the coloured tab.
    final activeTheme = isGroceries ? themeGroceries : themeServices;
    final activeLabel = ColorContrast.readable(
      activeTheme.cardTextColor ?? (isGroceries ? const Color(0xFF7A4F00) : const Color(0xFF1D4ED8)),
      panelMiddle,
    );
    final servicesShadow = const Color(0xFF1D6FD6).withValues(alpha: 0.18);

    // Near-black on Groceries' yellow, dark navy on Services' light blue —
    // white text only ever worked on the old dark containers.
    final textOnContainer = activeTheme.cardTextColor != null
        ? ColorContrast.readable(activeTheme.cardTextColor!, panelMiddle)
        : ColorContrast.inkOn(
            panelMiddle,
            dark: isGroceries ? AppColors.swatch1A1A1A : AppColors.navy,
          );

    // Resolve Groceries on left and Services on right
    final groceriesCard = switcherCards.firstWhere(
      (c) => _flowModeForCard(c) == HomeFlowMode.groceries,
      orElse: () => switcherCards.first,
    );
    final servicesCard = switcherCards.firstWhere(
      (c) => _flowModeForCard(c) == HomeFlowMode.services,
      orElse: () => switcherCards.last,
    );

    // ── Greeting Headline ──
    // Added 2026-10-06 per explicit request (reference screen recording of
    // a rotating "IT'S TIME TO <word>" hero line cycling every couple
    // seconds, "with chosen words which is applicable to our app"), then
    // extended the SAME day to both modes per explicit follow-up ("apply
    // same like this to services above the banner with applciaiton texts
    // or words") — [_RotatingHeroGreeting] cycles through each mode's own
    // word list. Position differs by mode per follow-up request: Groceries
    // keeps it directly under the search bar (no category strip there to
    // push it down); Services places it below the category tiles and
    // above the banner carousel.
    //
    // Fixed 2026-10-07 per explicit correction ("I just wanted to allow the
    // customer admin to updated those texts"): the rotation used to always
    // cycle through a fixed word list baked in here, completely ignoring
    // whatever the admin typed into the Services/Groceries "Greeting
    // Headline" fields (HomePageCustomizerPage.jsx -> config.mobile.
    // greetingServices / .greetingGroceries) — those fields had no effect
    // on the app at all. Now the admin's text (comma-separated, e.g. "Shop,
    // Cook, Eat Fresh, Save") drives the rotation when set; the hardcoded
    // lists below are only the fallback for a mode the admin hasn't
    // configured yet.
    final adminWords = greetingText
        .split(',')
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toList();
    // No built-in words any more: the headline appears only once the admin has entered some for this page
    // (Quick Access Cards -> Greeting Headline), and a page with none shows no headline at all.
    final Widget greetingWidget = adminWords.isEmpty
        ? const SizedBox.shrink()
        : _RotatingHeroGreeting(
            key: ValueKey(flowMode),
            words: adminWords,
            // Large headline text — 3:1 is the readability minimum for it.
            accentColor: ColorContrast.readable(flowTheme.accent, panelMiddle, minRatio: 3.0),
            textColor: textOnContainer,
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        return CustomPaint(
          painter: _UnifiedActiveBackgroundPainter(
            progress: progress,
            servicesGradient: servicesGradient,
            groceriesGradient: groceriesGradient,
            tabHeight: tabHeight,
            padX: padX,
            gap: gap,
            servicesShadow: servicesShadow,
            groceriesShadow: groceriesShadow,
            servicesOutline: servicesOutline,
            groceriesOutline: groceriesOutline,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Top Switcher Cards Row ──
              SizedBox(
                height: tabHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: padX),
                  child: Row(
                    children: [
                      // Left card: Groceries
                      Expanded(
                        child: _TopCardBanner(
                          card: groceriesCard,
                          onTap: () => onModeCardTap(groceriesCard),
                          isSelected: isGroceries,
                          currentMode: flowMode,
                          isUnifiedBackground: true,
                          outlineColor: activeLabel,
                          inactiveColor: themeGroceries.inactiveCardColor,
                        ),
                      ),
                      const SizedBox(width: gap),
                      // Right card: Services
                      Expanded(
                        child: _TopCardBanner(
                          card: servicesCard,
                          onTap: () => onModeCardTap(servicesCard),
                          isSelected: !isGroceries,
                          currentMode: flowMode,
                          isUnifiedBackground: true,
                          outlineColor: activeLabel,
                          inactiveColor: themeServices.inactiveCardColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),
              const SizedBox(height: 10),
              // Everything under the tabs cross-fades and the container
              // height eases between the two modes' layouts.
              AnimatedSize(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    fit: StackFit.passthrough,
                    children: [...previous, if (current != null) current],
                  ),
                  child: Column(
                    key: ValueKey(flowMode),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [

                    // ── Search Bar ──
                    _buildSearchBar(context),

                    // ── Store tabs: "All | Store 1 | ..." (nothing until a store is live) ──
                    if (isGroceries) StoreTabBar(ink: textOnContainer),

                    // Groceries: greeting sits under the search bar / store tabs. A Store tab shows that Store's own words.
                    if (isGroceries)
                      _StoreAwareGreeting(
                        all: greetingWidget,
                        accentColor: ColorContrast.readable(flowTheme.accent, panelMiddle, minRatio: 3.0),
                        textColor: textOnContainer,
                      ),
                    // A Store's own quick-access cards (nothing on "All").
                    if (isGroceries) _StoreQuickCards(liveCategories: liveCategories),

                    // ── Category Tiles Strip (in Services mode) ──
                    if (topCategoryTiles.isNotEmpty)
                      HideWhenStoreActive(
                        active: isGroceries,
                        child: SizedBox(
                        height: AppResponsive.scaledHeight(context, 108),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: topCategoryTiles.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 14),
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return _CategoryQuickTile(
                                label: 'View All',
                                icon: Icons.grid_view_rounded,
                                color: isGroceries ? AppColors.groceryGreen : flowTheme.accent,
                                labelColor: textOnContainer,
                                indicatorColor: isGroceries ? AppColors.swatch1A1A1A : flowTheme.accent,
                                isViewAll: true,
                                isActive: true,
                                // Fixed 2026-10-08 ("when i click 'ALL' in the
                                // category listing it shows [Page Not Found]"):
                                // this pushed the literal path '/all-services',
                                // but AllServicesScreen is actually registered in
                                // app_router.dart at AppRoutes.categories
                                // ('/categories') — 'all-services' only exists as
                                // that GoRoute's `name`, never as a real path, so
                                // go_router had nothing to match and fell through
                                // to its errorBuilder. Pushing the real path.
                                onTap: () => context.push(
                                    flowMode == HomeFlowMode.services
                                        ? '/categories'
                                        : '/groceries/seller-hub'),
                              );
                            }
                            final tile = topCategoryTiles[index - 1];
                            return _CategoryQuickTile(
                              label: tile.label,
                              imageUrl: tile.image,
                              icon: ImageUrlHelper.mapCategoryIcon(
                                  tile.label, tile.slug),
                              color: flowTheme.accent,
                              labelColor: textOnContainer,
                              isViewAll: false,
                              onTap: tile.onTap,
                            );
                          },
                        ),
                      ),
                      ),

                    // ── Quick-Access Pills (any extra non-Groceries/Services cards) ──
                    if (extraQuickAccessCards.isNotEmpty)
                      HideWhenStoreActive(
                        active: isGroceries,
                        child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: _HomeScreenState._buildQuickAccessPillRow(
                          cards: extraQuickAccessCards,
                          onTap: (card) => _handleQuickAccessTap(context, card, liveCategories),
                        ),
                      ),
                      ),

                    // Services: greeting sits below the category tiles / quick
                    // access pills, directly above the banner.
                    if (!isGroceries) greetingWidget,

                    // ── Admin hero video (per mode, Mobile App ▸ Home Banners) ──
                    // (On a Store's tab this shows that Store's own video; see _HomeHeroVideo.)
                    _HomeHeroVideo(mode: flowMode, aspectRatio: activeTheme.videoAspectRatio ?? flowTheme.bannerAspectRatio),

                    // ── Promo Banner Carousel ──
                    // (On a Store's tab this shows that Store's own banners; see _PromoBannerCarousel.)
                    _PromoBannerCarousel(
                      mode: flowMode,
                      aspectRatio: flowTheme.bannerAspectRatio,
                    ),

                    const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}


/// Greeting headline: the normal one on "All", or the open Store's own words (Quick Access Cards -> Show for: Store).
/// A Store with no words of its own shows no headline.
class _StoreAwareGreeting extends ConsumerWidget {
  const _StoreAwareGreeting({required this.all, required this.accentColor, required this.textColor});

  final Widget all;
  final Color accentColor;
  final Color textColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(activeStoreProvider);
    if (store == null) return all;
    final text = ref.watch(homepageConfigProvider).valueOrNull?.storeGreeting[store.slug] ?? '';
    final words = text.split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const SizedBox.shrink();
    return _RotatingHeroGreeting(
      key: ValueKey('store-greeting-${store.slug}'),
      words: words,
      accentColor: accentColor,
      textColor: textColor,
    );
  }
}

/// The open Store's own quick-access cards, as the same pill row the extra cards use on "All".
class _StoreQuickCards extends ConsumerWidget {
  const _StoreQuickCards({required this.liveCategories});

  final List<Category> liveCategories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(activeStoreProvider);
    if (store == null) return const SizedBox.shrink();
    final cards = ref.watch(homepageConfigProvider).valueOrNull?.storeCards[store.slug] ?? const <MobileTopCardItem>[];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: _HomeScreenState._buildQuickAccessPillRow(
        cards: cards,
        onTap: (card) => _handleQuickAccessTap(context, card, liveCategories),
      ),
    );
  }
}
