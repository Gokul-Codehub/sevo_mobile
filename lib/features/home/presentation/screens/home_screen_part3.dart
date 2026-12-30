part of 'home_screen.dart';

/// Pill-shaped quick-access chip for any admin-added card that isn't the
/// Groceries/Services pair — explicit request ("still it presentd as
/// pills"): a small circular thumbnail plus the label inside a
/// rounded-full white capsule. An active card (if the caller ever marks
/// one selected) is indicated by an underline beneath the pill rather
/// than a border ring, keeping the pill's own shape undisturbed.
class _QuickAccessPillTile extends StatelessWidget {
  const _QuickAccessPillTile({
    required this.card,
    required this.onTap,
    this.isSelected = false,
    this.indicatorColor,
  });

  final MobileTopCardItem card;
  final VoidCallback onTap;
  final bool isSelected;
  final Color? indicatorColor;

  @override
  Widget build(BuildContext context) {
    final fallbackColor = _quickAccessFallbackColor('${card.id} ${card.label}');
    final fallbackIcon = _quickAccessFallbackIcon('${card.id} ${card.label}');
    final accent = indicatorColor ?? fallbackColor;

    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: AppRemoteImage(
                      imageUrl: card.imageUrl,
                      rawPath: card.imageUrl,
                      title: card.label,
                      fit: BoxFit.cover,
                      fallbackWidget: Container(
                        color: fallbackColor.withValues(alpha: 0.14),
                        child: Icon(fallbackIcon,
                            size: 14, color: fallbackColor),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  card.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? accent : AppColors.navy,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          // Active indicator: an underline beneath the pill, not a border
          // ring around it — per explicit request ("make it tile
          // active:underline").
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: isSelected ? 20 : 0,
            height: 3,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

/// One tile in the "Browse by Category" grid below the search bar — a small
/// rounded icon (the category's own live catalog image, falling back to a
/// keyword-matched icon exactly like the Services screen does) with the
/// category's real name underneath. Unlike [_TopCardBanner] above, this
/// grid sits below the dark navy-to-light gradient backdrop (past where
/// that gradient ends), so its label uses the app's normal dark navy text
/// rather than white-on-dark.
class _CategoryQuickTile extends StatelessWidget {
  const _CategoryQuickTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.imageUrl,
    this.isViewAll = false,
    this.isActive = false,
    this.labelColor,
    this.indicatorColor,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final String? imageUrl;
  final bool isViewAll;
  final bool isActive;
  final Color? labelColor;
  final Color? indicatorColor;

  @override
  Widget build(BuildContext context) {
    const tileWidth = 66.0;
    const iconBoxSize = 52.0;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: tileWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: iconBoxSize,
              height: iconBoxSize,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isViewAll ? color.withValues(alpha: 0.35) : AppColors.divider,
                  width: 1.0,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: AppColors.cardShadow,
                    blurRadius: 8,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: isViewAll
                    ? Center(
                        child: Icon(
                          Icons.grid_view_rounded,
                          color: color,
                          size: 24,
                        ),
                      )
                    : ((imageUrl != null && imageUrl!.isNotEmpty)
                        ? AppRemoteImage(
                            imageUrl: imageUrl,
                            rawPath: imageUrl,
                            title: label,
                            fit: BoxFit.cover,
                            fallbackWidget: Center(
                              child: Icon(icon, color: color, size: 22),
                            ),
                          )
                        : Center(
                            child: Icon(icon, color: color, size: 22),
                          )),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: labelColor ?? AppColors.navy,
                  shadows: labelColor == Colors.white
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 3,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
              ),
            ),
            if (isViewAll && isActive) ...[
              const SizedBox(height: 2),
              Container(
                width: 32,
                height: 3.5,
                decoration: BoxDecoration(
                  color: indicatorColor ?? color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One "Bestsellers" category card — outer rounded card wraps the 2x2
/// collage AND the title. Centered white "+N more" pill over the images.
class _GroceryHubBestsellerTile extends StatelessWidget {
  const _GroceryHubBestsellerTile({super.key, required this.group, required this.onTap});

  final GroceryHubCategoryGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final products = group.products;
    final previewCount = products.length < 4 ? products.length : 4;
    final remaining = products.length - 4;

    return GestureDetector(
      onTap: onTap,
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
                    child: GridView.builder(
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 4,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 2,
                        mainAxisSpacing: 2,
                      ),
                      itemBuilder: (context, i) {
                        final product = previewCount == 0
                            ? null
                            : products[i % previewCount];
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: ColoredBox(
                            color: Colors.white,
                            child: product == null
                                ? null
                                : Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: AppRemoteImage(
                                      imageUrl: product.image,
                                      title: product.name,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (remaining > 0)
                    Positioned(
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.10),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Text(
                          '+$remaining more',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.swatch6B7280,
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
                group.name,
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

/// Admin-authored Bestsellers tile (config['mobile']['bestsellers']) — the
/// exact same 2x2-thumbnail-grid-plus-"+N more"-badge look as
/// [_GroceryHubBestsellerTile] above, but built from up to 4 admin-uploaded
/// photos ([MobileBestsellerItem.thumbnails]) and a manually-entered count
/// instead of a live grid of real vendor product thumbnails, since the
/// whole point of this tile is that the admin controls exactly what it
/// shows.
///
/// Fixed 2026-09-23 (real-device screenshot vs. the reference screenshot,
/// "the best seller should have been updated like this by the admin"): the
/// first cut of this tile rendered one flat image, not the reference's 2x2
/// grid — see [MobileBestsellerItem.thumbnails] doc comment.
class _AdminBestsellerTile extends StatelessWidget {
  const _AdminBestsellerTile({super.key, required this.item, required this.onTap});

  final MobileBestsellerItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final thumbnails = item.thumbnails ?? const <String>[];
    final previewCount = thumbnails.length < 4 ? thumbnails.length : 4;

    return GestureDetector(
      onTap: onTap,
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
                    child: previewCount == 0
                        ? const Center(
                            child: Icon(
                              Icons.local_grocery_store_rounded,
                              color: AppColors.groceryGreenDark,
                              size: 32,
                            ),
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
                                child: AppRemoteImage(
                                  imageUrl: thumbnails[i % previewCount],
                                  title: item.title,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (item.productCount > 0)
                    Positioned(
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.10),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Text(
                          '+${item.productCount} more',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.swatch6B7280,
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
                item.title,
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


/// Why Choose SEVO item badge
class _WhyChooseItem extends StatelessWidget {
  const _WhyChooseItem({
    required this.icon,
    required this.label,
    this.index = 0,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int index;
  final Color color;

  static const List<List<Color>> _badgeGradients = [
    [AppColors.info, AppColors.serviceBlueDark], // Royal Blue
    [AppColors.success, AppColors.emerald600], // Emerald Green
    [AppColors.warning, Color(0xFFD97706)], // Amber Orange
    [Color(0xFF8B5CF6), Color(0xFF6D28D9)], // Violet Purple
  ];

  @override
  Widget build(BuildContext context) {
    final gradientColors = _badgeGradients[index % _badgeGradients.length];
    final glowColor = gradientColors.first;

    return Column(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: glowColor.withValues(alpha: 0.3),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}

/// Content for one advertisement banner slide. Falls back to this static
/// marketing copy whenever the live homepage CMS (settings_hub's
/// offers.items — see homepage_repository.dart) has nothing published yet,
/// so the carousel is never blank; never touches the carousel widget itself.
///
/// Fixed 2026-09-01: `route` used to be a hardcoded category slug guessed
/// to exist ('ac_appliance', 'electrician_plumbing_carpentry',
/// 'deep-cleaning', 'vegetables_groceries') — those are the same
/// hand-enumerated category names flagged elsewhere as the "hardcoded
/// categories" problem, and if the admin renames or removes that category
/// in the Service Catalog portal, tapping the card pushed a slug that no
/// longer exists anywhere. `routeKeywords` replaces that: at tap time,
/// _PromoBannerSlide looks up the LIVE category list and matches by these
/// keywords, falling back to the "Browse Services" grid (never a guessed,
/// possibly-dead slug) if nothing currently live matches.
class _PromoBanner {
  const _PromoBanner({
    required this.eyebrow,
    required this.title,
    required this.ctaLabel,
    required this.routeKeywords,
    required this.icon,
    required this.gradientColors,
    required this.accentColor,
    this.imageUrl,
    this.mediaType = 'image',
    this.assetFallback,
    this.link,
  });

  /// The click-through link the admin set on this banner (Mobile App ▸ App
  /// Banners ▸ Link). When present it decides where a tap goes; the keyword
  /// guess in [_PromoBannerSlide._handleTap] is only the fallback.
  final String? link;

  final String eyebrow;
  final String title;
  final String ctaLabel;
  final List<String> routeKeywords;
  final IconData icon;
  final List<Color> gradientColors;
  final Color accentColor;

  /// The real admin-uploaded banner image OR video (HomeOffer.imageUrl)
  /// for this slide, when one exists. Null for the static fallback
  /// templates below, and null for a live offer that hasn't had media
  /// uploaded yet — _PromoBannerSlide keeps rendering the gradient/icon/
  /// text design in that case so the carousel is never blank.
  final String? imageUrl;

  /// Added 2026-09-21: 'image' or 'video' — which kind of asset [imageUrl]
  /// points at (see HomeOffer.mediaType / BannerMedia).
  final String mediaType;

  /// Bundled fallback banner asset when no admin banners are published yet
  final String? assetFallback;
}

// Blue gradients = service bookings, Green gradient = grocery bookings —
// same flow-accent rule applied across catalog, checkout & bookings.
const _promoBanners = <_PromoBanner>[
  _PromoBanner(
    eyebrow: 'Reliable. Fast. SevoNiq.',
    title: 'Quality services\nat your doorstep',
    ctaLabel: 'Book Now',
    routeKeywords: ['appliance', 'ac'],
    icon: Icons.engineering_rounded,
    gradientColors: [AppColors.navy, AppColors.serviceBlueDark],
    accentColor: AppColors.blue300,
  ),
  _PromoBanner(
    eyebrow: 'Farm-Fresh, Same Day',
    title: 'Groceries delivered\nfast & fresh',
    ctaLabel: 'Shop Now',
    routeKeywords: ['vegetable', 'grocer', 'farm', 'produce'],
    icon: Icons.eco_rounded,
    gradientColors: [AppColors.green900, AppColors.groceryGreen],
    accentColor: Color(0xFF86EFAC),
  ),
  _PromoBanner(
    eyebrow: 'Certified Professionals',
    title: 'Electrician, plumbing\n& carpentry, on call',
    ctaLabel: 'Book Now',
    routeKeywords: ['electric', 'plumb', 'carpent'],
    icon: Icons.build_rounded,
    gradientColors: [AppColors.navyLight, AppColors.serviceBlue],
    accentColor: AppColors.blue300,
  ),
  _PromoBanner(
    eyebrow: 'Spotless Guarantee',
    title: 'Deep cleaning for\nevery corner of home',
    ctaLabel: 'Book Now',
    routeKeywords: ['clean'],
    icon: Icons.cleaning_services_rounded,
    gradientColors: [AppColors.navy, AppColors.serviceBlueDark],
    accentColor: AppColors.blue300,
  ),
];

/// Added 2026-09-19 as part of the two-themed-home-pages redesign: the same
/// grocery keyword set the static templates already use for their own
/// `routeKeywords`, reused here to classify which static templates (and,
/// by matching their tag/title text, which real admin-uploaded offers)
/// belong in Groceries mode's carousel vs Services mode's. An admin offer
/// whose text matches neither set is treated as flow-neutral and shown in
/// both — there's no per-offer "flow" field in the backend to sort it by,
/// so hiding it from one mode on a guess would risk hiding a real
/// promotion the admin meant everyone to see.
const _groceryPromoKeywords = ['vegetable', 'grocer', 'farm', 'produce', 'fresh'];

bool _looksGroceryText(String text) {
  final lower = text.toLowerCase();
  return _groceryPromoKeywords.any(lower.contains);
}

bool _looksGroceryKeywords(List<String> routeKeywords) =>
    routeKeywords.any((k) => _groceryPromoKeywords.contains(k));

/// Auto-sliding advertisement banner shown on Home below the search bar.
/// Advances one slide every 5 seconds; also swipeable by hand, and the
/// auto-timer resets on manual swipe so it doesn't fight the user.
///
/// Fixed 2026-09-16: the slide copy (eyebrow/headline/CTA) used to be a
/// fully static, hand-written `_promoBanners` list — this file's own
/// earlier comment already flagged that as temporary ("swap this list for
/// a live promotions/banners provider whenever the backend exposes one").
/// That provider now exists (settings_hub's homepage CMS, GET
/// /api/settings/homepage/, offers.items) — when the admin has published
/// real offers there, this carousel shows THAT copy instead, cycling
/// through the same gradient/icon visual templates below. It still falls
/// back to the static copy whenever the live config is loading, errored,
/// or has no offers configured, so the carousel is never blank.
class _PromoBannerCarousel extends ConsumerStatefulWidget {
  const _PromoBannerCarousel({required this.mode, required this.aspectRatio});

  /// Added 2026-09-19: which mode's carousel this is, so it shows only the
  /// grocery-flavored static template (plus grocery-matching real offers)
  /// in Groceries mode, and only the service-flavored ones in Services
  /// mode — part of making the two "home pages" actually feel separate.
  final HomeFlowMode mode;

  /// Added 2026-09-19 — from [HomeFlowTheme.bannerAspectRatio]: each mode
  /// now gets its own banner shape instead of one ratio shared by both.
  final double aspectRatio;

  @override
  ConsumerState<_PromoBannerCarousel> createState() => _PromoBannerCarouselState();
}

class _PromoBannerCarouselState extends ConsumerState<_PromoBannerCarousel> {
  late final PageController _pageController;
  Timer? _autoSlideTimer;
  int _currentPage = 0;
  int _slideCount = _promoBanners.length;

  @override
  void initState() {
    super.initState();
    // Changed 2026-09-19 per explicit request ("occupy the entire width of
    // the user mobile screen") — was 0.88 for a peeking-neighbor-card look;
    // now a full 1.0 so each banner spans the whole device width edge-to
    // -edge, like a real ad banner strip rather than an inset carousel card.
    _pageController = PageController(viewportFraction: 1.0);
    _startAutoSlide();
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_pageController.hasClients || _slideCount == 0 || !TickerMode.getNotifier(context).value) return;
      final next = (_currentPage + 1) % _slideCount;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  /// Real admin offers merged onto the static gradient/icon templates
  /// (cycled by index so there's always a visual regardless of how many
  /// offers the admin has published).
  ///
  /// CHANGED 2026-09-21 per explicit request ("it shows the older
  /// templete/promo banner insteas og skeleton loading so remove those
  /// predefault banners and all"): this used to return [templates]
  /// unchanged whenever there were no live offers — which is exactly what
  /// showed during homepageConfigProvider's brief initial-load window (no
  /// live offers yet because nothing has loaded), reading as stale
  /// hardcoded content instead of a loading state. That load-in-progress
  /// case is now handled separately in build() with a real skeleton, and
  /// this returns an empty list whenever there are no live offers for this
  /// mode — [templates] now only supplies the gradient/icon/color visual
  /// shell for a real admin offer, never content on its own. See build()'s
  /// skeleton/hidden-carousel handling right after this is called.
  List<_PromoBanner> _effectiveBanners(
    List<HomeOffer> liveOffers,
    List<_PromoBanner> templates,
  ) {
    if (liveOffers.isEmpty || templates.isEmpty) return const [];
    return List.generate(liveOffers.length, (i) {
      final offer = liveOffers[i];
      final template = templates[i % templates.length];
      final headline = [
        if (offer.discount.isNotEmpty) offer.discount,
        offer.title,
      ].join('\n');
      return _PromoBanner(
        eyebrow: offer.tag.isNotEmpty ? offer.tag : template.eyebrow,
        title: headline.isNotEmpty ? headline : template.title,
        ctaLabel: offer.cta.replaceAll('→', '').trim().isNotEmpty
            ? offer.cta.replaceAll('→', '').trim()
            : template.ctaLabel,
        routeKeywords: template.routeKeywords,
        icon: template.icon,
        gradientColors: template.gradientColors,
        accentColor: template.accentColor,
        imageUrl: offer.imageUrl,
        mediaType: offer.mediaType,
        link: offer.link,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final homepageConfigAsync = ref.watch(homepageConfigProvider);
    final homepageConfig = homepageConfigAsync.valueOrNull;
    // Fixed 2026-09-17 per explicit request ("add a side section 'Mobile'
    // ... give the access to upload the banners"): the admin's new
    // mobile-only banner uploads now take priority over the web's
    // "Promotional Offers" section for this carousel, falling back to
    // `offers` (previous behavior) and then the static templates so the
    // carousel is never blank at any stage of adoption.
    // Fixed 2026-09-19 per explicit request ("i want separate banner for
    // mobile application even separate for services and groceries...
    // give access to admin panel to update dynamically"): the admin's
    // "Mobile App ▸ App Banners" tab now has a real "Show On" field
    // (services / groceries / both — HomePageCustomizerPage.jsx) instead
    // of the earlier keyword-guess-from-the-link workaround. `title` still
    // carries the link too, purely so the keyword-guess fallback below
    // still works for any banner saved before this field existed.
    // A Store's tab shows that Store's own banners (and nothing else): Mobile App Banners -> Show for: Store.
    final storeSlug = widget.mode == HomeFlowMode.groceries ? ref.watch(activeStoreProvider)?.slug : null;
    final storeItems = storeSlug == null ? const <MobileMediaItem>[] : (homepageConfig?.storeBanners[storeSlug] ?? const <MobileMediaItem>[]);
    final liveOffers = storeSlug != null
        ? storeItems
            .map((m) => HomeOffer(
                  id: m.id,
                  tag: '',
                  discount: '',
                  title: m.link ?? '',
                  cta: '',
                  imageUrl: m.imageUrl,
                  link: m.link,
                  flow: 'groceries',
                  mediaType: m.mediaType,
                ))
            .toList()
        : (homepageConfig?.mobileBanners.isNotEmpty ?? false)
        ? homepageConfig!.mobileBanners
              .map((m) => HomeOffer(
                    id: m.id,
                    tag: '',
                    discount: '',
                    title: m.link ?? '',
                    cta: '',
                    imageUrl: m.imageUrl,
                    link: m.link,
                    flow: m.flow,
                    mediaType: m.mediaType,
                  ))
              .toList()
        // Groceries never falls back to the web "Promotional Offers" list
        // (2026-10-09: removed Groceries banners must not be replaced by
        // other content) — only banners the admin explicitly set for it.
        : (widget.mode == HomeFlowMode.groceries
            ? const <HomeOffer>[]
            : homepageConfig?.offers ?? const []);

    // Added 2026-09-19: mode-filter both the static templates and the real
    // admin offers, so Groceries mode's carousel never shows a service
    // -flavored slide (or vice versa). An offer/template that doesn't
    // clearly match either keyword set is shown in both — see
    // _looksGroceryText's doc comment for why.
    final modeTemplates = _promoBanners
        .where((t) => _looksGroceryKeywords(t.routeKeywords) ==
            (widget.mode == HomeFlowMode.groceries))
        .toList();
    final modeOffers = storeSlug != null ? liveOffers : liveOffers.where((o) {
      // Groceries (2026-10-09, "i removed all the banners for groceries but
      // it shows the services banner inside it"): show ONLY banners whose
      // admin "Show On" is Groceries (or explicitly Both) — never banners
      // with no setting, and never ones guessed from keywords in the link.
      if (widget.mode == HomeFlowMode.groceries) {
        return o.flow == 'groceries' || o.flow == 'both' || o.flow == 'all';
      }
      // The admin's explicit "Show On" choice always wins when set — no
      // guessing needed. Only falls through to the keyword guess below for
      // items with no flow set at all (the web `offers` section, or a
      // mobile banner/ad saved before this field existed).
      if (o.flow == 'services') return widget.mode == HomeFlowMode.services;
      if (o.flow == 'groceries') return widget.mode == HomeFlowMode.groceries;

      final text = '${o.tag} ${o.title}';
      if (text.trim().isEmpty) return true;
      final isGroceryOffer = _looksGroceryText(text);
      final isServiceOffer = _promoBanners
          .where((t) => !_looksGroceryKeywords(t.routeKeywords))
          .any((t) => t.routeKeywords.any((k) => text.toLowerCase().contains(k)));
      if (isGroceryOffer && !isServiceOffer) {
        return widget.mode == HomeFlowMode.groceries;
      }
      if (isServiceOffer && !isGroceryOffer) {
        return widget.mode == HomeFlowMode.services;
      }
      return true;
    }).toList();

    final banners = _effectiveBanners(modeOffers, modeTemplates);
    _slideCount = banners.length;
    if (_currentPage >= _slideCount) _currentPage = 0;

    // Added 2026-09-21 alongside the _effectiveBanners change above: while
    // homepageConfigProvider is still on its very first fetch (no cached
    // value yet at all), show a real loading skeleton instead of any
    // banner content — this is the exact window that used to flash the
    // hardcoded static templates.
    if (homepageConfigAsync.isLoading && homepageConfig == null) {
      // Part of the page is already showing: this section just waits behind a skeleton (the full-screen loader is for
      // when nothing at all has loaded - see HomeLoadGate).
      return AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: const ShimmerCard(borderRadius: 0),
      );
    }

    // Groceries: when the admin has no Groceries banners, show nothing
    // (no built-in fallback banner) — 2026-10-09.
    if (banners.isEmpty && widget.mode == HomeFlowMode.groceries) {
      _slideCount = 0;
      return const SizedBox.shrink();
    }

    // Fallback to mode-themed hero banners (matching Image 1 & 2) when admin hasn't published custom banners yet
    final effectiveBanners = banners.isNotEmpty
        ? banners
        : [
            _PromoBanner(
              eyebrow: widget.mode == HomeFlowMode.services
                  ? 'Expert help for your home'
                  : 'Fresh groceries & vegetables',
              title: widget.mode == HomeFlowMode.services
                  ? 'Expert help\nfor your home'
                  : 'Fresh essentials\nat your doorstep',
              ctaLabel: widget.mode == HomeFlowMode.services ? 'Book now' : 'Order now',
              routeKeywords: widget.mode == HomeFlowMode.services
                  ? const ['appliance', 'ac', 'electric', 'plumb']
                  : const ['vegetable', 'grocer'],
              icon: widget.mode == HomeFlowMode.services
                  ? Icons.engineering_rounded
                  : Icons.eco_rounded,
              gradientColors: widget.mode == HomeFlowMode.services
                  ? const [Color(0xFF0072F5), Color(0xFF0056B3)]
                  : const [Color(0xFF52B700), Color(0xFF2E7D32)],
              accentColor: widget.mode == HomeFlowMode.services
                  ? AppColors.blue300
                  : const Color(0xFF86EFAC),
              assetFallback: widget.mode == HomeFlowMode.services
                  ? 'assets/images/hero_banner_services.webp'
                  : 'assets/images/hero_banner_groceries.webp',
            ),
          ];

    _slideCount = effectiveBanners.length;
    if (_currentPage >= _slideCount) _currentPage = 0;

    return Column(
      children: [
        AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: PageView.builder(
            controller: _pageController,
            itemCount: effectiveBanners.length,
            onPageChanged: (index) {
              setState(() => _currentPage = index);
              _startAutoSlide();
            },
            itemBuilder: (context, index) {
              final banner = effectiveBanners[index];
              return _PromoBannerSlide(
                key: ValueKey(banner.imageUrl ?? banner.assetFallback ?? banner.title),
                banner: banner,
                blendIntoBackground: true,
              );
            },
          ),
        ),
      ],
    );
  }
}
