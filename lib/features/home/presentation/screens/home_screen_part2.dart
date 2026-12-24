part of 'home_screen.dart';

/// The Groceries / Services switcher, the search bar and the category strip,
/// squeezed into a compact bar that is pinned to the top of Home while the
/// customer scrolls down. It unfolds from the top as [collapse] goes 0 -> 1
/// and folds away again (smoothly, driven by the same scroll position) when
/// they return to the top, where the full-size originals are visible.
class _StickyHomeHeader extends StatelessWidget {
  const _StickyHomeHeader({
    required this.collapse,
    required this.flowMode,
    required this.flowTheme,
    required this.adminTheme,
    required this.switcherCards,
    required this.onModeCardTap,
    required this.topCategoryTiles,
  });

  final ValueListenable<double> collapse;
  final HomeFlowMode flowMode;
  final HomeFlowTheme flowTheme;

  /// The admin's colours for this mode — the collapsed header uses the same
  /// panel colours as the full header (it used to hard-code yellow / sky
  /// blue, ignoring the admin's choice).
  final MobileHomeTheme adminTheme;
  final List<MobileTopCardItem> switcherCards;
  final ValueChanged<MobileTopCardItem> onModeCardTap;
  final List<({String label, String? image, String? slug, VoidCallback onTap})> topCategoryTiles;

  Widget _pill(BuildContext context, MobileTopCardItem card, bool selected, Color ink) {
    final mode = _flowModeForCard(card);
    final asset = mode == HomeFlowMode.groceries
        ? 'assets/images/top_card_groceries_icon.webp'
        : 'assets/images/top_card_services_icon.webp';
    return Expanded(
      child: GestureDetector(
        onTap: () => onModeCardTap(card),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          height: 36,
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.white.withValues(alpha: 0.38),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? flowTheme.accent : Colors.transparent,
              width: 1.4,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: AppRemoteImage(
                  imageUrl: card.imageUrl,
                  rawPath: card.imageUrl,
                  title: card.label,
                  fit: BoxFit.contain,
                  fallbackWidget: Image.asset(asset, fit: BoxFit.contain),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  card.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    // The selected pill is always WHITE, so its label must be
                    // dark; [ink] is chosen against the (possibly dark) panel
                    // and was white-on-white here.
                    color: selected
                        ? (flowMode == HomeFlowMode.groceries
                            ? AppColors.swatch1A1A1A
                            : AppColors.navy)
                        : ink,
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
    final colors = HomeFlowTheme.panelColors(flowMode, adminTheme);
    // Admin's text colour if set (nudged only if unreadable); otherwise
    // dark ink on light panels, white on dark ones.
    final ink = adminTheme.cardTextColor != null
        ? ColorContrast.readable(adminTheme.cardTextColor!, ColorContrast.middle(colors))
        : ColorContrast.inkOn(
            ColorContrast.middle(colors),
            dark: isGroceries ? AppColors.swatch1A1A1A : AppColors.navy,
          );
    final groceriesCard = switcherCards.firstWhere(
      (c) => _flowModeForCard(c) == HomeFlowMode.groceries,
      orElse: () => switcherCards.first,
    );
    final servicesCard = switcherCards.firstWhere(
      (c) => _flowModeForCard(c) == HomeFlowMode.services,
      orElse: () => switcherCards.last,
    );

    final bar = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
        boxShadow: const [
          BoxShadow(color: Color(0x290F172A), blurRadius: 14, offset: Offset(0, 4)),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 8, bottom: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  _pill(context, groceriesCard, isGroceries, ink),
                  const SizedBox(width: 8),
                  _pill(context, servicesCard, !isGroceries, ink),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: GestureDetector(
                onTap: () => context.push('/search?mode=${isGroceries ? 'groceries' : 'services'}'),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, color: flowTheme.accent, size: 21),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          flowTheme.searchPlaceholder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textHint),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Search by voice',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => context.push('/search?mode=${isGroceries ? 'groceries' : 'services'}&voice=1'),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.mic_none_rounded, color: flowTheme.accent, size: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Store tabs ("All | Store 1 | ...") stay reachable while scrolling; they take the place of the category
            // chips once a store is live (nothing shows here until then). Same icon-over-label look with an underline
            // as the bar under Home's search box (the slim chip version, compact: true, is still available).
            if (isGroceries) Padding(padding: const EdgeInsets.only(top: 2), child: StoreTabBar(ink: ink)),
            if (topCategoryTiles.isNotEmpty)
              HideWhenStoresExist(
                active: isGroceries,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
              const SizedBox(height: 8),
              SizedBox(
                height: AppResponsive.scaledHeight(context, 34),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: topCategoryTiles.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final tile = topCategoryTiles[i];
                    return GestureDetector(
                      onTap: tile.onTap,
                      child: Container(
                        padding: const EdgeInsets.only(left: 5, right: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: ClipOval(
                                child: (tile.image != null && tile.image!.isNotEmpty)
                                    ? AppRemoteImage(
                                        imageUrl: tile.image,
                                        rawPath: tile.image,
                                        title: tile.label,
                                        fit: BoxFit.cover,
                                        fallbackWidget: Icon(
                                          ImageUrlHelper.mapCategoryIcon(tile.label, tile.slug),
                                          size: 16,
                                          color: flowTheme.accent,
                                        ),
                                      )
                                    : Icon(
                                        ImageUrlHelper.mapCategoryIcon(tile.label, tile.slug),
                                        size: 16,
                                        color: flowTheme.accent,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              tile.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    // Solid (no fade): a see-through bar let the page's own header show through mid-scroll, doubling the search box.
    return _SlideReveal(anchor: collapse, child: bar);
  }
}

/// Slides [child] down from above the top edge in lock-step with the scroll: fully hidden while the page's own
/// search bar (whose bottom edge is [anchor], in screen y) is still lower than the child's height, fully shown once
/// that edge has scrolled off the top. 1 px of scroll = 1 px of movement, so it never jumps or lags the content.
class _SlideReveal extends StatefulWidget {
  const _SlideReveal({required this.anchor, required this.child});

  final ValueListenable<double> anchor;
  final Widget child;

  @override
  State<_SlideReveal> createState() => _SlideRevealState();
}

class _SlideRevealState extends State<_SlideReveal> {
  final _childKey = GlobalKey();
  double _height = 0;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: widget.anchor,
      builder: (context, anchor, _) {
        // Never read a size while building (the render object is not laid out yet): measure after the frame.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final ro = _childKey.currentContext?.findRenderObject();
          if (ro is RenderBox && ro.attached && ro.hasSize) {
            final measured = ro.size.height;
            if (measured > 0 && (measured - _height).abs() > 0.5) setState(() => _height = measured);
          }
        });
        final h = _height > 0 ? _height : 190.0;
        final shown = (h - anchor).clamp(0.0, h);
        return Offstage(
          // Offstage still lays the bar out (so it can be measured) but paints nothing - no shadow leaking at the top.
          offstage: shown <= 0.5,
          child: IgnorePointer(
            ignoring: shown < h * 0.7,
            child: Transform.translate(
              offset: Offset(0, shown - h),
              child: SizedBox(key: _childKey, child: widget.child),
            ),
          ),
        );
      },
    );
  }
}

/// Closing panel at the very bottom of Home, in SEVO's own look: a soft tint
/// of the active mode's header colour with rounded top corners, the SEVO logo
/// and one friendly line, the four "why SEVO" promises as icon tiles, and a
/// small assurance + copyright strip. Tall bottom padding keeps it clear of the
/// floating nav bar and cart pill.
class _HomeFooter extends StatelessWidget {
  const _HomeFooter({required this.mode, required this.theme});

  final HomeFlowMode mode;
  final HomeFlowTheme theme;

  @override
  Widget build(BuildContext context) {
    final groceries = mode == HomeFlowMode.groceries;
    final tagline = groceries
        ? 'Fresh groceries, delivered fast'
        : 'Trusted home services, at your doorstep';
    // Same two hues as the header gradient, lightened so the panel reads as
    // part of the page rather than a second header.
    final tint = groceries
        ? const [Color(0xFFFFF3BF), Color(0xFFFFFBEA)]
        : const [Color(0xFFDCEBFB), Color(0xFFF3F8FE)];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      // Clearance for the floating nav pill only (Scaffold.extendBody lets the
      // page run behind it) — not a fixed 130px blank band.
      padding: EdgeInsets.fromLTRB(20, 26, 20, 16 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: tint,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SevoLogo(height: 28),
          const SizedBox(height: 8),
          Text(
            tagline,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < theme.trustBadges.length; i++) ...[
                Expanded(
                  child: _WhyChooseItem(
                    icon: theme.trustBadges[i].$1,
                    label: theme.trustBadges[i].$2,
                    index: i,
                    color: theme.accent,
                  ),
                ),
                if (i != theme.trustBadges.length - 1) const SizedBox(width: 6),
              ],
            ],
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.accent.withValues(alpha: 0.35), width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.verified_rounded, size: 14, color: theme.accent),
                const SizedBox(width: 6),
                Text(
                  '100% assured \u00b7 Secure payments \u00b7 Real support',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: theme.accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '\u00a9 ${DateTime.now().year} SevoNiq. All rights reserved.',
            style: const TextStyle(fontSize: 10.5, color: AppColors.textHint),
          ),
        ],
      ),
    );
  }
}

/// Clips a widget so its bottom edge is a continuous sine wave (see
/// [_PromoBannerSlide._waveCard]). The wave occupies the bottom ~2x[amplitude]
/// pixels; everything above is a normal rectangle.
class _WaveBottomClipper extends CustomClipper<Path> {
  const _WaveBottomClipper({
    this.amplitude = defaultAmplitude,
    this.periods = defaultPeriods,
  });

  /// Shared with the Home header panel's bottom edge so the two waves match.
  static const double defaultAmplitude = 7;
  static const double defaultPeriods = 5;

  /// Horizontal inset of the banner this clipper shapes (see
  /// `_PromoBannerSlide._waveCard`).
  static const double bannerInset = 16;

  final double amplitude;
  final double periods;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()..moveTo(0, 0)..lineTo(w, 0);
    // Walk the bottom edge right -> left sampling a sine wave that stays
    // within [h - 2*amplitude, h].
    double yAt(double x) =>
        h - amplitude + amplitude * math.sin(2 * math.pi * periods * x / w);
    path.lineTo(w, yAt(w));
    for (double x = w; x >= 0; x -= 2) {
      path.lineTo(x, yAt(x));
    }
    path.lineTo(0, yAt(0));
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _WaveBottomClipper old) =>
      old.amplitude != amplitude || old.periods != periods;
}

/// Dedicated admin-uploaded hero video (or image) for the active Home mode,
/// shown flush inside the header gradient with feathered top/bottom edges
/// so it blends in instead of reading as a boxed card. Renders nothing
/// when the admin hasn't uploaded one for this mode.
class _HomeHeroVideo extends ConsumerWidget {
  const _HomeHeroVideo({required this.mode, required this.aspectRatio});

  final HomeFlowMode mode;
  final double aspectRatio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(homepageConfigProvider).valueOrNull;
    // A Store's tab has its own Home video (Mobile App Banners -> Show for: Store); "All" and Services are unchanged.
    final storeSlug = mode == HomeFlowMode.groceries ? ref.watch(activeStoreProvider)?.slug : null;
    final item = storeSlug != null
        ? cfg?.storeHero[storeSlug]
        : (mode == HomeFlowMode.groceries ? cfg?.heroVideoGroceries : cfg?.heroVideoServices);
    final aspectRatio = storeSlug != null ? (cfg?.storeVideoAspect(storeSlug) ?? this.aspectRatio) : this.aspectRatio;
    if (item == null) {
      // Config still loading: keep the hero's space with a soft glow so the header doesn't pop open later.
      if (ref.watch(homepageConfigProvider).isLoading) {
        return AspectRatio(
          aspectRatio: aspectRatio,
          child: _PromoBannerSlide._feather(const BannerMedia(url: '', mediaType: 'video', quietPlaceholder: true)),
        );
      }
      return const SizedBox.shrink();
    }
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: _PromoBannerSlide._feather(
        BannerMedia(
          url: item.imageUrl,
          mediaType: item.mediaType,
          title: 'Home video',
          fit: BoxFit.cover,
          poster: item.posterUrl,
          quietPlaceholder: true,
        ),
      ),
    );
  }
}

/// Rotating "IT'S TIME TO <word>" hero line — added 2026-10-06 per explicit
/// request, from a reference screen recording of Swiggy's own rotating hero
/// text cycling every couple of seconds between the search bar and the
/// promo banner ("place a video like the uploaded video with choosen words
/// which is applicable to our app"). This isn't a literal embedded video
/// file — it's that same cycling-text effect, rebuilt with words that
/// actually fit this app instead of the reference's dining-out ones
/// ("Dine"/"Book").
///
/// REVISED same day per explicit follow-up ("make it different font bold
/// text and animation... apply same like this to services"):
/// generalized off its Groceries-only original (`_RotatingGroceryGreeting`)
/// into a [words]/[accentColor]-parameterized widget so BOTH modes can use
/// it with their own word list, given a bolder display font (GoogleFonts
/// Baloo 2 — already an app dependency via [AppTheme], no new package) and
/// a punchier scale+fade transition in place of the plain fade+slide.
/// Self-contained (owns its own Timer, cancelled in dispose) so it doesn't
/// need to touch _HomeScreenState's own lifecycle.
class _RotatingHeroGreeting extends StatefulWidget {
  const _RotatingHeroGreeting({
    super.key,
    required this.words,
    required this.accentColor,
    this.textColor = Colors.white,
  });

  /// Color of both the "IT'S TIME TO" label and the cycling word — white on
  /// Groceries' green container, dark navy on Services' light-blue one.
  final Color textColor;

  /// The cycling words themselves — e.g. Groceries: shop → cook → eat
  /// fresh → save; Services: book → fix → clean → relax. Chosen per mode by
  /// the caller, never fabricated business copy.
  final List<String> words;

  /// Tints the small "IT'S TIME TO" label and the word's drop shadow —
  /// passed in per mode (Groceries green / Services blue) so this widget
  /// never hardcodes either mode's brand color itself.
  final Color accentColor;

  @override
  State<_RotatingHeroGreeting> createState() => _RotatingHeroGreetingState();
}

class _RotatingHeroGreetingState extends State<_RotatingHeroGreeting> {
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 2200), (_) {
      if (!mounted || !TickerMode.getNotifier(context).value) return; // paused while another page covers Home
      setState(() => _index = (_index + 1) % widget.words.length);
    });
  }

  @override
  void didUpdateWidget(covariant _RotatingHeroGreeting oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Switching Groceries ↔ Services swaps the word list out from under an
    // already-running timer — reset back to its first word so a stale
    // index never reads past the new (possibly shorter) list.
    if (oldWidget.words != widget.words) {
      _index = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            "IT'S TIME TO",
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: widget.textColor.withValues(alpha: 0.85),
              letterSpacing: 2.2,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 520),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            // AnimatedSwitcher's default layoutBuilder stacks the old and
            // new child centered relative to each other, so a shorter word
            // (e.g. "Book") and a longer one (e.g. "Eat Fresh") appear to
            // grow out from the middle instead of a fixed left edge. Pin
            // the stack to the left so every word animates in flush with
            // where "IT'S TIME TO" ends.
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.centerLeft,
              children: [
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            // Old word must be fully gone before the new one is visible (opacity only ramps over the
            // second half of the transition), otherwise two words overlap and read as "SaveFresh".
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation.drive(_LateFade()),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.8, end: 1.0).animate(animation),
                alignment: Alignment.centerLeft,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.25),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
            ),
            child: Text(
              widget.words[_index],
              key: ValueKey(_index),
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.baloo2(
                fontSize: 24.5,
                fontWeight: FontWeight.w800,
                color: widget.textColor,
                height: 1.05,
                // The soft accent glow only helps white text on a dark
                // backdrop; on the light-blue Services container it just
                // smears dark text, so it's skipped there.
                shadows: widget.textColor == Colors.white
                    ? [
                        Shadow(
                          color: widget.accentColor.withValues(alpha: 0.6),
                          offset: const Offset(0, 2),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
          ),
        ],
      ),
    );
  }
}

/// Groceries/Services top-cards row tile — redesigned 2026-10-06 per
/// explicit reference (a Swiggy-style Food / Instamart / Dineout mode
/// switcher): a rounded-top capsule tab with a small circular icon badge
/// up top and the label beneath, where the ACTIVE tab alone is rendered
/// white and visually "lifted" (flush with the row's bottom, taller than
/// its inactive neighbors), and every inactive tab sits as a dim
/// Groceries/Services top-cards row tab matching Image 1 & Image 2.
/// - Active Services: Royal blue container with appliances icon and white text.
/// - Active Groceries: Lime-green container with vegetable basket icon and dark text.
/// - Inactive: Off-white rounded tab with respective icon and charcoal/navy text.
///
/// Driven dynamically from backend/admin CMS (card.label and card.imageUrl),
/// falling back to bundled webp icons when not yet configured in admin.
/// Fades a mode's sliver list in when the Groceries/Services tab changes
/// (keyed by mode, so a switch builds a fresh instance that animates 0 -> 1).
class _ModeContentFade extends StatelessWidget {
  const _ModeContentFade({super.key, required this.animate, required this.slivers});

  final bool animate;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    // Soft fade when switching Services ↔ Groceries (keyed by mode).
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: animate ? 0.0 : 1.0, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) =>
          SliverOpacity(opacity: value.clamp(0.0, 1.0), sliver: child!),
      child: SliverMainAxisGroup(slivers: slivers),
    );
  }
}

class _TopCardBanner extends StatelessWidget {
  const _TopCardBanner({
    required this.card,
    required this.onTap,
    this.isSelected = false,
    this.currentMode,
    this.isUnifiedBackground = false,
    this.outlineColor,
    this.inactiveColor,
  });

  /// Admin-chosen colour of this card while it is NOT the selected one.
  final Color? inactiveColor;

  final MobileTopCardItem card;
  final VoidCallback onTap;
  final bool isSelected;
  final HomeFlowMode? currentMode;
  final bool isUnifiedBackground;

  /// Colour of the ACTIVE tab's label (a deeper shade of the mode's colour, to
  /// go with the outline the section's background painter draws round it).
  final Color? outlineColor;

  String? _bundledFallbackAsset() {
    switch (_flowModeForCard(card)) {
      case HomeFlowMode.groceries:
        return 'assets/images/top_card_groceries_icon.webp';
      case HomeFlowMode.services:
        return 'assets/images/top_card_services_icon.webp';
      case null:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = _flowModeForCard(card);
    final isGroceriesCard = mode == HomeFlowMode.groceries;
    final bundledAsset = _bundledFallbackAsset();
    final fallbackIcon = _quickAccessFallbackIcon('${card.id} ${card.label}');

    final Color textColor;
    final Gradient? backgroundGradient;
    final Color? solidBackgroundColor;
    final List<BoxShadow>? shadows;
    final Border? border;

    if (isSelected) {
      if (isUnifiedBackground) {
        // Active tab seamlessly merges into the unified container background painter
        backgroundGradient = null;
        solidBackgroundColor = Colors.transparent;
        textColor = outlineColor ?? (isGroceriesCard ? AppColors.swatch1A1A1A : AppColors.navy);
        shadows = null;
        border = null;
      } else if (isGroceriesCard) {
        // Groceries active — green and yellow color family, white text
        backgroundGradient = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8DC63F), AppColors.groceryGreenDark],
        );
        solidBackgroundColor = null;
        textColor = Colors.white;
        shadows = [
          BoxShadow(
            color: AppColors.groceryGreenDark.withValues(alpha: 0.28),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ];
        border = null;
      } else {
        // Services active — navy blue gradient, white text
        backgroundGradient = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.navyLight, AppColors.navy],
        );
        solidBackgroundColor = null;
        textColor = Colors.white;
        shadows = [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ];
        border = null;
      }
    } else {
      // Inactive tab: clean light surface flush against the header
      backgroundGradient = null;
      solidBackgroundColor = inactiveColor ?? const Color(0xFFF1F6FA);
      textColor = isGroceriesCard ? const Color(0xFF1E293B) : AppColors.slate600;
      shadows = null;
      border = Border.all(color: AppColors.divider, width: 0.8);
    }

    return PressScale(
      scale: 0.97,
      child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        margin: (isUnifiedBackground && !isSelected) ? const EdgeInsets.only(bottom: 4) : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: solidBackgroundColor,
          gradient: backgroundGradient,
          borderRadius: isSelected
              ? const BorderRadius.vertical(
                  top: Radius.circular(18),
                  bottom: Radius.zero,
                )
              : BorderRadius.circular(16),
          border: border,
          boxShadow: shadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              height: 42,
              // Admin-supplied image wins; the bundled Groceries/Services
              // artwork is the fallback when the admin panel returns nothing
              // (or the image fails to load).
              child: (card.imageUrl != null && card.imageUrl!.isNotEmpty)
                  ? AppRemoteImage(
                      imageUrl: card.imageUrl,
                      rawPath: card.imageUrl,
                      title: card.label,
                      fit: BoxFit.contain,
                      fallbackWidget: bundledAsset != null
                          ? Image.asset(bundledAsset, fit: BoxFit.contain)
                          : Icon(fallbackIcon, size: 28, color: textColor),
                    )
                  : (bundledAsset != null
                      ? Image.asset(bundledAsset, fit: BoxFit.contain)
                      : Icon(fallbackIcon, size: 28, color: textColor)),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: isSelected ? 12.0 : 11.0,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
                height: 1.12,
                color: textColor,
              ),
              child: Text(card.label),
            ),
          ],
        ),
      ),
      ),
    );
  }
}


/// Opacity ramp over the second half of a transition. The word switcher uses an overshooting curve (easeOutBack), so
/// its value goes slightly past 1.0 - a plain Interval asserts on that and throws every frame (red screen), so clamp.
class _LateFade extends Animatable<double> {
  static const _interval = Interval(0.5, 1.0);

  @override
  double transform(double t) => _interval.transform(t.clamp(0.0, 1.0).toDouble());
}
