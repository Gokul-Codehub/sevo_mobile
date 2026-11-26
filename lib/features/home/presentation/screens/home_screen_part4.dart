part of 'home_screen.dart';

/// A single extra promotional/ad card, admin-managed from "Mobile App ▸
/// Advertisement" — added 2026-09-17 per explicit request ("add a side
/// Cross-sell promo section shown on the Services-mode home page, just
/// below "Recommended Services" — three tiles that route into Goods &
/// Transport (the live logistics category), Fresh Vegetables & Fruits
/// (the Vegetable Inventory tree) and Groceries (the Seller Hub), so a
/// services customer can jump straight into the other two flows without
/// first switching the top Groceries/Services mode switch.
///
/// Added 2026-09-30 per explicit request ("place these with linkage below
/// the Recommended services"), with copy and layout matching the
/// reference screenshot the user shared.
class _CrossSellPromoSection extends StatelessWidget {
  const _CrossSellPromoSection({required this.liveCategories});

  final List<Category> liveCategories;

  @override
  Widget build(BuildContext context) {
    final gtCategory = liveCategories
        .where((c) => c.flowType == CatalogFlowType.logistics && c.isActive)
        .firstOrNull;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFEBF2F9),
              Color(0xFFF3F7FA),
              Color(0xFFE9F1F8),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: AppColors.swatchD6E3F0,
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0x0A0F172A),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            _GoodsTransportCard(
              onTap: () => gtCategory != null
                  ? context.push('/categories/${gtCategory.slug}', extra: gtCategory)
                  : context.push('/categories'),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _FreshProduceCard(
                    // Updated 2026-09-30: Vegetables & Fruits now sources
                    // from the same Seller Hub Marketplace category tree
                    // Groceries uses (main category → sub-category → leaf),
                    // not the old Vegetable Inventory module — see
                    // AppRoutes.sellerHubVegetables's doc comment.
                    onTap: () => context.push('/vegetables/seller-hub'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _GroceriesCard(
                    onTap: () => context.push('/groceries/seller-hub'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-width Goods & Transport banner card using the uploaded delivery truck artwork
class _GoodsTransportCard extends StatelessWidget {
  const _GoodsTransportCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Fixed 2026-10-07 ("device one... looking perfect but device two...
    // overflow" — same root cause as ProductCard._lockTextScale): this
    // banner's fixed `height: 148` was budgeted for the platform's default
    // text scale. A device with a larger system font-size setting renders
    // "Goods & Transport" / "For all your moving needs" taller at the same
    // declared fontSize and busts that fixed height by a few pixels —
    // exactly the "BOTTOM OVERFLOWED BY 9.4 PIXELS" banner reported.
    // Locking this banner's own text scale to 1.0 keeps it deterministic
    // across devices without touching accessibility scaling elsewhere.
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: const TextScaler.linear(1.0),
      ),
      child: GestureDetector(
      onTap: onTap,
      child: Container(
        // Fixed 2026-10-07: bumped 148 -> 156 as a small defensive safety
        // margin on top of the text-scale lock just above — same reasoning
        // as the Recommended Services strip's 236 -> 244 bump.
        height: 156,
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.9),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0x100F172A),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/cross_sell_goods_transport.png',
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              errorBuilder: (_, _, _) => Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.swatchF1F6FB, Color(0xFFE2EDF8)],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.92),
                      Colors.white.withValues(alpha: 0.60),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.54, 0.88],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: AppColors.divider.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bolt_rounded,
                                size: 12, color: Color(0xFF1E293B)),
                            SizedBox(width: 3),
                            Text(
                              'FAST MOVERS',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1E293B),
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Goods & Transport',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'For all your moving needs',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.slate600,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 7.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D1B2A),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0x350D1B2A),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Book now',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(Icons.arrow_forward_rounded,
                            size: 13, color: Colors.white),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

/// Half-width Fresh Vegetables & Fruits card using the farm produce artwork
class _FreshProduceCard extends StatelessWidget {
  const _FreshProduceCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 166,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.9),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0x100F172A),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/cross_sell_vegetables.jpg',
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              errorBuilder: (_, _, _) => Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.groceryGreenLight, AppColors.groceryGreenTint],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.88),
                      Colors.white.withValues(alpha: 0.45),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.58, 0.92],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color:
                              AppColors.groceryGreenTint.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: const Color(0xFF86EFAC), width: 0.8),
                        ),
                        child: const Text(
                          'FARM FRESH',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.groceryGreenDark,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Fresh Vegetables\n& Fruits',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          height: 1.15,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Farm fresh everyday',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.groceryGreenDark,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.groceryGreenDark,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0x3515803D),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Shop now',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 3),
                        Icon(Icons.arrow_forward_rounded,
                            size: 12, color: Colors.white),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Half-width Groceries card using the uploaded groceries basket artwork
class _GroceriesCard extends StatelessWidget {
  const _GroceriesCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 166,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.9),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0x100F172A),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/cross_sell_groceries.png',
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              errorBuilder: (_, _, _) => Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.serviceBlueLight, AppColors.serviceBlueTint],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.88),
                      Colors.white.withValues(alpha: 0.45),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.58, 0.92],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color:
                              AppColors.serviceBlueTint.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: AppColors.blue300, width: 0.8),
                        ),
                        child: const Text(
                          'DAILY DEALS',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.serviceBlueDark,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Groceries',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Daily essentials at\nyour doorstep',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.serviceBlue,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.serviceBlue,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0x352563EB),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Shop now',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 3),
                        Icon(Icons.arrow_forward_rounded,
                            size: 12, color: Colors.white),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
/// Displays the admin-configured advertisement banner for the current
/// mode ("Home page rendering banner content" — the "Mobile App"
/// section 'Mobile' ... give the access to upload the banners,
/// advertisement, top cards"). Renders nothing when the admin hasn't
/// configured (or has disabled) an ad, rather than showing a placeholder.
///
/// [mode]-matched 2026-09-19 per explicit request ("this too seperate to
/// both services and grocery... give access to admin panel to update
/// dynamically"): picks the first ad the admin explicitly set to this
/// mode via the "Mobile App ▸ Advertisement" tab's "Show On" field
/// (services / groceries / both). Falls back to a `link`-keyword guess,
/// then to the first ad with neither, for any ad saved before this field
/// existed — so nothing already published silently disappears.
class _MobileAdCard extends ConsumerWidget {
  const _MobileAdCard({required this.mode});

  final HomeFlowMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ads =
        ref.watch(homepageConfigProvider).valueOrNull?.mobileAds ?? const [];
    if (ads.isEmpty) return const SizedBox.shrink();

    final wantsGrocery = mode == HomeFlowMode.groceries;
    final explicitMatch = ads.where((a) {
      if (a.flow == 'services') return !wantsGrocery;
      if (a.flow == 'groceries') return wantsGrocery;
      return false;
    }).toList();
    final keywordMatch = ads.where((a) {
      if (a.flow != null) return false; // already covered/excluded above
      final link = (a.link ?? '').toLowerCase();
      if (link.isEmpty) return false;
      final isGrocery = _groceryPromoKeywords.any(link.contains);
      return isGrocery == wantsGrocery;
    }).toList();
    final matched = explicitMatch.isNotEmpty ? explicitMatch : keywordMatch;
    final ad = matched.isNotEmpty ? matched.first : ads.first;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: GestureDetector(
        onTap: () {
          // Fixed 2026-09-21 — root cause of "groceries and vegetables also
          // redirect to the service categories": this unconditionally
          // pushed '/categories' (the SERVICES grid) no matter which ad was
          // actually showing, so a Groceries-mode ad landed the customer on
          // the Services listing instead of Groceries. `wantsGrocery` above
          // already tells us which mode this card is showing for (it's what
          // picked `ad` in the first place) — route to the live grocery
          // category when that's the case, and only fall back to the
          // services grid otherwise. Still never a guessed/dead slug: it
          // reads the real, currently-active category list, same as
          // _PromoBannerSlide._handleTap above.
          // 2026-10-13: the ad's own admin link (Mobile App ▸ Advertisement ▸
          // Link) now decides where it goes; before, it was ignored and every
          // Groceries ad opened the old Farm-Fresh category page, which is
          // empty. No link -> the Seller Hub groceries / the Services grid.
          _handleAdminLinkTap(
            context,
            ad.link,
            fallbackPath: wantsGrocery ? '/groceries/seller-hub' : '/categories',
          );
        },
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: AppColors.navy.withValues(alpha: 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: BannerMedia(
              url: ad.imageUrl,
              mediaType: ad.mediaType,
              title: 'Advertisement',
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
  }
}

class _PromoBannerSlide extends ConsumerWidget {
  const _PromoBannerSlide({super.key, required this.banner, this.blendIntoBackground = false});

  final _PromoBanner banner;

  /// Groceries mode (2026-10-09, "how the video has blended with that theme
  /// without border difference"): instead of an inset rounded card with a
  /// shadow — which always reads as a separate rectangle sitting on the
  /// header — the media runs edge to edge with no radius/shadow, and its top
  /// and bottom edges are feathered to transparent so they dissolve into the
  /// yellow header gradient painted behind it. Same trick Blinkit uses: the
  /// clip's own background matches the header color and its edges fade out.
  final bool blendIntoBackground;

  /// Feathers [media]'s top/bottom edges to transparent (see
  /// [blendIntoBackground]). Uses dstIn so only the media's alpha changes —
  /// whatever is painted behind it (the header gradient) shows through.
  static Widget _feather(Widget media) {
    // Used ONLY by the Home hero video/image (_HomeHeroVideo): its top and
    // bottom edges dissolve into the header gradient so it blends with the
    // background (2026-10-09 request). Carousel banners use [_waveCard].
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
        stops: [0.0, 0.18, 0.82, 1.0],
      ).createShader(rect),
      child: media,
    );
  }

  /// Groceries carousel banner (2026-10-09): inset 16px on the left and
  /// right, crisp (no blur), with a continuous wave along the bottom edge.
  static Widget _waveCard(Widget media) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipPath(
        clipper: const _WaveBottomClipper(),
        child: media,
      ),
    );
  }

  // Resolves this banner's tap destination against the LIVE, admin-managed
  // category list — never a hardcoded slug. Falls back to the full
  // "Browse Services" grid (a route that always exists) when no currently
  // -active category matches, e.g. the admin hasn't created that category
  // yet or has since removed/renamed it.
  void _handleTap(BuildContext context, List<Category> liveCategories) {
    // The admin's own link wins. Accepted shapes (see admin_link_resolver.dart
    // and web_link_mapper.dart): `?category=<slug>`, `/marketplace?category=<slug>`,
    // an app path such as `/baskets` or `/groceries/seller-hub`, a website path
    // such as `/vegetables` or `/booking/services?category=<slug>`, or a full
    // https:// URL (opens in the browser).
    final link = (banner.link ?? '').trim();
    if (link.isNotEmpty && link != '#') {
      _handleAdminLinkTap(context, link, fallbackPath: '/categories');
      return;
    }
    for (final category in liveCategories) {
      if (!category.isActive) continue;
      final haystack = '${category.slug} ${category.name}'.toLowerCase();
      if (banner.routeKeywords.any((k) => haystack.contains(k))) {
        // The old Farm-Fresh grocery category page is empty; Groceries live in
        // the Seller Hub.
        if (category.flowType == CatalogFlowType.grocery) {
          context.push('/groceries/seller-hub');
        } else {
          context.push('/categories/${category.slug}', extra: category);
        }
        return;
      }
    }
    context.push('/categories');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveCategories = ref.watch(categoriesProvider).valueOrNull ?? const [];
    // Fixed 2026-08-27: this slide used to be laid out for a wide,
    // landscape-ish banner — text on the left with a decorative icon
    // absolutely positioned on the right. Now that the carousel is a
    // taller portrait shape, that old layout would leave most of the
    // height empty. Rebuilt as a plain top-to-bottom Column with a Spacer instead
    // of Positioned/Stack: a Column with a flexible Spacer can never
    // overflow its parent regardless of content length or text-scale
    // setting (the fixed-size children just get less Spacer, never a
    // negative one), which is the actual fix for "bottom being somewhat
    // bigger" — not a scroll-view band-aid over a layout that could still
    // overflow.
    // Real admin-uploaded banner image: rendered exactly like the reference
    // web app's offer cards — the photo IS the banner, full-bleed, tappable,
    // with no code-drawn eyebrow/title/icon/CTA text stacked on top of it
    // (see LandingPage.jsx's own comment: "each card is a single
    // admin-uploaded banner image (like a real ad), no code-drawn
    // discount/countdown/coupon text on top of it"). Falls back to the
    // gradient/icon/text design below whenever this specific offer has no
    // image yet, so the carousel is never a blank/broken tile.
    if (banner.imageUrl != null && banner.imageUrl!.isNotEmpty) {
      if (blendIntoBackground) {
        return GestureDetector(
          onTap: () => _handleTap(context, liveCategories),
          child: SizedBox.expand(
            child: _waveCard(
              BannerMedia(
                url: banner.imageUrl,
                mediaType: banner.mediaType,
                title: banner.title,
                semanticIcon: banner.icon,
                fit: BoxFit.cover,
              ),
            ),
          ),
        );
      }
      return GestureDetector(
        onTap: () => _handleTap(context, liveCategories),
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: BannerMedia(
            url: banner.imageUrl,
            mediaType: banner.mediaType,
            title: banner.title,
            semanticIcon: banner.icon,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    if (banner.assetFallback != null && banner.assetFallback!.isNotEmpty) {
      if (blendIntoBackground) {
        return GestureDetector(
          onTap: () => _handleTap(context, liveCategories),
          child: SizedBox.expand(
            child: _waveCard(
              Image.asset(banner.assetFallback!, fit: BoxFit.cover),
            ),
          ),
        );
      }
      return GestureDetector(
        onTap: () => _handleTap(context, liveCategories),
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Image.asset(
            banner.assetFallback!,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    // Fixed 2026-09-19 — root cause of the logged "RenderFlex overflowed by
    // 123 pixels" crash: this Column was designed for the carousel's OLD
    // tall/portrait banner shape (a 138px icon circle + two Spacers +
    // 3-line title all stacked vertically). When bannerAspectRatio was
    // widened/shortened earlier this session ("reduce the height...
    // occupy the entire width"), the available height shrank to ~150px —
    // far too little for that fixed vertical content to fit even with
    // both Spacers collapsed to zero, which is exactly the overflow the
    // logs caught. Rebuilt as a horizontal Row (icon beside text) to
    // actually fit a short, wide banner shape, with no Spacer relying on
    // height it no longer has.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          colors: banner.gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  banner.eyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: banner.accentColor,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  banner.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () => _handleTap(context, liveCategories),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          banner.ctaLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          size: 15,
                          color: AppColors.navy,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.1),
            ),
            child: Icon(
              banner.icon,
              size: 34,
              color: banner.accentColor,
            ),
          ),
        ],
      ),
    );
  }
}
