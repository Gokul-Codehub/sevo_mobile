import '../../../../shared/utils/address_text.dart';
import '../../../../core/utils/restart_widget.dart';
import '../../../../core/loading/load_queue.dart';
import '../../../../core/refresh/refresh_runner.dart';
import '../../data/home_studio_repository.dart';
import '../../../../shared/utils/app_toast.dart';
import '../widgets/home_load_gate.dart';
import '../../../stores/data/stores_repository.dart'
    show StoreInfo, activeStoreProvider, selectedStoreSlugProvider, storeDetailProvider, storesProvider;
import '../../../stores/presentation/store_screen.dart' show storeTabSlivers;
import '../../../stores/presentation/store_tab_bar.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import '../../../notifications/presentation/widgets/notification_bell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/utils/image_url_helper.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/theme/color_contrast.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/banner_media.dart';
import '../../../../shared/widgets/common_widgets.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../../shared/widgets/sevo_logo.dart';
import '../../../../shared/navigation/admin_link_resolver.dart';
import '../../../addresses/presentation/widgets/location_sheet.dart';
import '../../../coverage/presentation/not_served_view.dart';
import '../../../booking/data/coupon_repository.dart';
import '../../../booking/domain/booking_models.dart';
import '../../../booking/domain/booking_providers.dart';
import '../../../catalog/data/grocery_hub_repository.dart';
import '../../../catalog/data/marketplace_catalog_repository.dart';
import '../../../catalog/domain/catalog_models.dart';
import '../../../catalog/domain/catalog_providers.dart';
import '../../../catalog/presentation/widgets/product_card.dart';
import '../../../catalog/presentation/screens/grocery_hub_category_screen.dart';
import '../../../logistics/domain/logistics_providers.dart';
import '../../../../shared/layout/responsive.dart';
import '../../../../shared/providers/bottom_nav_visibility_provider.dart';
import '../../../../core/services/home_live_updates.dart';
import '../../data/homepage_repository.dart';
import '../../domain/home_flow_mode.dart';
import '../widgets/grocery_section_layouts.dart';
import '../widgets/book_again_section.dart';
import '../widgets/home_studio_block.dart';
import '../widgets/header_hand_over.dart';
import '../widgets/home_flow_theme.dart';

part 'home_screen_part1.dart';
part 'home_screen_part2.dart';
part 'home_screen_part3.dart';
part 'home_screen_part4.dart';


/// Sevo Home Studio owns everything BELOW the wave banner. When true, the old
/// homepage-builder sections (grocery sections, bestsellers, popular services,
/// book-again rows …) are never rendered or loaded there. Only the legacy
/// "Mobile app banners" (hero video + promo banners) and "Mobile Quick Access
/// Cards" (mode switcher + top cards) above it still come from the old config.
/// Set to false to restore the old fallback sections.
const bool _kHomeContentFromStudioOnly = true;


/// Awaits [future] but swallows any error — used by Home's pull-to-refresh
/// (see `onRefresh` in `_HomeScreenState.build`) so one section failing to
/// refresh (e.g. a network blip on the coupons call) never stops the
/// `RefreshIndicator` from completing or blocks the other sections' own
/// refreshed data from showing.
Future<void> _refreshIgnoringErrors(Future<dynamic> future) =>
    future.then((_) {}, onError: (_) {});

/// Which [HomeFlowMode] a quick-access card represents, if any — matches
/// [_quickAccessFallbackIcon]/[_quickAccessFallbackColor]'s existing
/// keyword convention. A card that matches switches Home's mode in place
/// instead of navigating away (see [_HomeScreenState.build]'s quick-access
/// onTap); a card that matches neither (any extra admin-added card beyond
/// the original Groceries/Services pair) keeps the old navigate-away
/// behavior via [_handleQuickAccessTap].
HomeFlowMode? _flowModeForCard(MobileTopCardItem card) {
  final key = '${card.id} ${card.label}'.toLowerCase();
  if (key.contains('grocer') || key.contains('vegetable') || key.contains('fresh')) {
    return HomeFlowMode.groceries;
  }
  if (key.contains('service') || key.contains('repair') || key.contains('appliance')) {
    return HomeFlowMode.services;
  }
  return null;
}

/// Screen 6: Home Screen
/// Reference-driven UI layout with location header, hero promo, "Essential
/// Picks" / "Recommended Services" strips, "Why Choose SEVO?" trust
/// features, and promotional coupons.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Set when the customer taps the other mode tab so the mode-specific
  /// content below fades in (instead of snapping); stays false on first
  /// paint so the initial load isn't delayed by a fade.
  bool _animateModeContent = false;

  /// How far the page has scrolled, for the header colour wash. A ValueNotifier fed from scroll notifications (never from
  /// the ScrollController itself: it notifies in the middle of layout, and rebuilding from there threw
  /// "dirty widget in the wrong build scope" / "debugNeedsLayout is not true").
  final ValueNotifier<double> _washOffset = ValueNotifier<double>(0);

  void _setWashOffset(double v) {
    if ((v - _washOffset.value).abs() < 0.5) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _washOffset.value = v;
      });
    } else {
      _washOffset.value = v;
    }
  }

  /// The page's position; kept when the customer switches to another tab.
  late final _scroll = ScrollController(initialScrollOffset: _restoredOffset());

  /// Where Home was scrolled to (and in which mode) when the customer switched to another tab. Switching tabs
  /// rebuilds Home, so without this the customer always landed back at the top. Kept for this app run only.
  static double _savedOffset = 0;
  static Object? _savedMode;
  Object? _modeOnScreen;

  double _restoredOffset() {
    final mode = ref.read(homeFlowModeProvider);
    return (_savedMode == mode) ? _savedOffset : 0;
  }

  /// Bottom edge (screen y) of the page's own search bar and store tabs: once they are up there, the compact header
  /// takes their place, see [HeaderHandOver].
  final _collapse = ValueNotifier<double>(100000);
  /// Shows the "Back to top" button once the customer has scrolled well down the page.
  final _showBackToTop = ValueNotifier<bool>(false);
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  DateTime? _lastHomeTapAt;
  /// Reveals the bottom nav after a short idle while hidden.
  Timer? _navIdleTimer;
  static const _navIdleReveal = Duration(milliseconds: 850);
  /// Accumulated scroll deltas so tiny direction flickers don't toggle the nav.
  double _navHideAccum = 0;
  double _navShowAccum = 0;
  static const _navHideThreshold = 14.0;
  static const _navShowThreshold = 8.0;
  static const _navAlwaysShowOffset = 24.0;

  /// Home tab tapped while on Home: 1st tap -> scroll to top; a 2nd tap within
  /// 2 seconds -> scroll to top and reload everything (same as pull-to-refresh).
  void _onHomeTabTap() {
    final now = DateTime.now();
    final isSecond = _lastHomeTapAt != null &&
        now.difference(_lastHomeTapAt!) < const Duration(seconds: 2);
    _lastHomeTapAt = isSecond ? null : now;
    ref.read(bottomNavVisibleProvider.notifier).state = true;
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    }
    if (isSecond) {
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) _refreshKey.currentState?.show();
      });
    }
  }

  /// Marks the page's own header block (mode tabs + search bar ...) so the sticky copy can follow its REAL position.
  final _headerKey = GlobalKey();

  // Layout of the header block: tabs (84) + two 10 px gaps + the search bar row (2 + 48 + 8), then the store tabs (50).
  static const _searchBottomInHeader = 84.0 + 10 + 10 + 58;
  static const _storeTabsHeight = 50.0;

  /// Services: the category tiles under the search bar, which the compact header repeats as chips. Set by build.
  double _tilesUnderSearch = 0;

  bool _headerSyncQueued = false;

  /// Follows the page after every scroll step and every change of its layout. Always AFTER the frame: the controller tells
  /// about a new position before the page has moved, so measuring at once gave the position of the step before. After a
  /// jump (a store tab, "Back to top") that old value stayed, and the search bar and store tabs were on screen twice.
  void _queueHeaderSync() {
    if (_headerSyncQueued) return;
    _headerSyncQueued = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _headerSyncQueued = false;
      if (mounted) _syncHeader();
    });
  }

  void _syncHeader() {
    if (!_scroll.hasClients) return;
    final far = _scroll.offset > 900;
    if (far != _showBackToTop.value) _showBackToTop.value = far;
    final ro = _headerKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return;
    final groceries = ref.read(homeFlowModeProvider) == HomeFlowMode.groceries;
    final storeTabs = groceries && (ref.read(storesProvider).valueOrNull ?? const <StoreInfo>[]).isNotEmpty;
    final y = ro.localToGlobal(Offset.zero).dy +
        _searchBottomInHeader +
        (storeTabs ? _storeTabsHeight : 0) +
        (groceries ? 0 : _tilesUnderSearch);
    if ((y - _collapse.value).abs() > 0.5) _collapse.value = y;
  }

  void _cancelNavIdleReveal() {
    _navIdleTimer?.cancel();
    _navIdleTimer = null;
  }

  void _resetNavScrollAccum() {
    _navHideAccum = 0;
    _navShowAccum = 0;
  }

  void _scheduleNavIdleReveal() {
    _cancelNavIdleReveal();
    _navIdleTimer = Timer(_navIdleReveal, () {
      if (!mounted) return;
      _resetNavScrollAccum();
      final notifier = ref.read(bottomNavVisibleProvider.notifier);
      if (!notifier.state) notifier.state = true;
    });
  }

  void _setBottomNavVisible(bool visible) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(bottomNavVisibleProvider.notifier);
      if (notifier.state != visible) notifier.state = visible;
    });
  }

  void _onHomeNavScroll(ScrollNotification notification) {
    // Ignore horizontal carousels / nested sideways lists.
    if (notification.metrics.axis != Axis.vertical) return;

    // Near the top the bar stays visible so landing / pull-to-refresh never
    // fight a hidden footer.
    if (_scroll.hasClients && _scroll.offset <= _navAlwaysShowOffset) {
      _cancelNavIdleReveal();
      _resetNavScrollAccum();
      _setBottomNavVisible(true);
      return;
    }

    if (notification is ScrollUpdateNotification) {
      final dy = notification.scrollDelta ?? 0;
      if (dy.abs() < 0.5) return;

      if (dy > 0) {
        // Scrolling down → tuck the bar away after a small travel threshold.
        _navHideAccum += dy;
        _navShowAccum = 0;
        if (_navHideAccum >= _navHideThreshold) {
          _cancelNavIdleReveal();
          _setBottomNavVisible(false);
          _navHideAccum = 0;
        }
      } else {
        // Scrolling up → bring it back a bit sooner than hide.
        _navShowAccum += -dy;
        _navHideAccum = 0;
        if (_navShowAccum >= _navShowThreshold) {
          _cancelNavIdleReveal();
          _setBottomNavVisible(true);
          _navShowAccum = 0;
        }
      }
      return;
    }

    if (notification is ScrollEndNotification) {
      _resetNavScrollAccum();
      _scheduleNavIdleReveal();
    }
  }

  @override
  void dispose() {
    _cancelNavIdleReveal();
    _resumeRefresh.detach();
    if (_scroll.hasClients) {
      _savedOffset = _scroll.offset;
      _savedMode = _modeOnScreen; // not ref: Riverpod forbids ref in dispose()
    }
    _scroll.dispose();
    _washOffset.dispose();
    _collapse.dispose();
    _showBackToTop.dispose();
    super.dispose();
  }

  /// Reloads Home the way the big shopping / delivery apps do: the content the customer is looking at (the
  /// published Home page, the top cards, the categories) is awaited, but never for longer than
  /// [RefreshRunner.defaultLimit]; the below-the-fold lists reload in the background and fill in when ready.
  /// The old data stays on screen meanwhile, and a failure is reported instead of swallowed.
  Future<void> _refreshHome(String studioKey, {bool quiet = false}) async {
    ref.invalidate(groceryProduceProvider);
    ref.invalidate(popularServicesProvider);
    ref.invalidate(myBookingsProvider(null));
    ref.invalidate(availableCouponsProvider);
    // The store tabs, and the open store's page, reload with the rest of Home.
    ref.invalidate(storesProvider);
    final openStore = ref.read(selectedStoreSlugProvider);
    if (openStore != null) {
      ref.invalidate(storeDetailProvider(openStore));
      ref.invalidate(homeStudioPageProvider('store_$openStore'));
    }
    await RefreshRunner.run(
      context,
      [
        // `refresh` re-fetches every time it is called, so the runner's quiet retry really retries (a failed
        // provider read would just hand back the same cached error).
        () => ref.refresh(homeStudioPageProvider(studioKey).future),
        () => ref.refresh(homepageConfigProvider.future),
        () => ref.refresh(categoriesProvider.future),
      ],
      quiet: quiet,
    );
  }

  /// Coming back to the app after 5+ minutes away reloads Home quietly (no spinner, no error toast).
  late final ResumeRefresh _resumeRefresh = ResumeRefresh(onStale: () {
    if (!mounted) return;
    final mode = ref.read(homeFlowModeProvider);
    unawaited(_refreshHome(mode == HomeFlowMode.groceries ? 'grocery_home' : 'services_home', quiet: true));
  });

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_queueHeaderSync);
    _resumeRefresh.attach();
    // Fixed 2026-09-21 per explicit bug report ("In starting of the
    // application it request to turn the GPS then detect the current
    // location but it does not fix the current location at all"): GPS
    // detection used to run exactly once, inside LocationAccessScreen
    // during first-time onboarding only. SplashScreen sends every
    // subsequent app open straight past onboarding to Home
    // (hasSeenOnboarding == true), so LocationAccessScreen — the ONLY
    // caller of detectAndSetCurrentLocation() — became unreachable after
    // the first run, permanently freezing customerLocationProvider at
    // whatever it last held (often still the hardcoded default). Home now
    // re-triggers a fresh GPS read itself on every mount, so live location
    // stays current instead of only ever being set once. Runs post-frame
    // (not directly in initState) since it reads/writes provider state and
    // the permission dialog needs a built widget tree behind it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(customerLocationProvider.notifier).autoDetectIfNeeded();
      // Said once after an app reset, for example "Your session has expired. Please sign in again."
      final notice = RestartWidget.noticeAfterRestart;
      if (notice != null) {
        RestartWidget.noticeAfterRestart = null;
        AppToast.show(context, notice, type: AppToastType.info);
      }
      // Added 2026-09-30, fixed 2026-10-01 per crash report ("At least one
      // listener of the StateNotifier instance of 'StateController<bool>'
      // threw... Tried to modify a provider while the widget tree was
      // building"): this write used to run directly in initState(), which
      // Riverpod explicitly forbids — initState is one of the widget
      // life-cycle methods a provider may not be modified from (see the
      // error's own list: build/initState/dispose/didUpdateWidget/
      // didChangeDependencies), because the tree being built in that same
      // frame could inconsistently include or miss the rebuild this
      // triggers. Moved into the same post-frame callback already used
      // for the GPS read just above, for the same reason: by the next
      // frame the tree has finished building, so the write is safe.
      ref.read(bottomNavVisibleProvider.notifier).state = true;
    });
  }

  /// Nothing loaded yet: the branded loader fills the screen. Part loaded: the page, with a skeleton per section.
  @override
  // _buildHome runs INSIDE this build (not in a Builder): ref.watch / ref.listen are only allowed in the screen's own build.
  Widget build(BuildContext context) => CoverageGate(child: HomeLoadGate(child: _buildHome(context)));

  Widget _buildHome(BuildContext context) {
    ref.listen<int>(homeTabTapProvider, (_, __) => _onHomeTabTap());
    // Warm up the first stores (their details and designed page) as soon as the tab list is known, so opening a tab
    // shows its page at once instead of after two round trips. Capped: stores are not limited, requests should be.
    // Quietly: Home's own products go first.
    void warmStores(List<StoreInfo>? stores) => LoadAhead.quietly(() {
      for (final st in (stores ?? const <StoreInfo>[]).take(2)) {
        ref.read(storeDetailProvider(st.slug));
        if (st.hasPage) ref.read(homeStudioPageProvider(st.pageKey));
      }
    });

    ref.listen<AsyncValue<List<StoreInfo>>>(storesProvider, (_, next) => warmStores(next.valueOrNull));
    warmStores(ref.read(storesProvider).valueOrNull);
    // A store tab was picked (possibly from the pinned header, far down the page): start at the top of the new page.
    ref.listen<String?>(selectedStoreSlugProvider, (prev, next) {
      if (prev == next) return;
      if (_scroll.hasClients && _scroll.offset > 0) {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
      }
    });
    final groceryHubCategories = ref.watch(groceryHubCategoriesProvider);
    final popularServicesAsync = ref.watch(popularServicesProvider);
    final myBookingsAsync = ref.watch(myBookingsProvider(null));
    final liveCategories = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final groceryQuickAccessCategory = liveCategories
        .where((c) => c.flowType == CatalogFlowType.grocery)
        .firstOrNull;
    // Fixed 2026-09-19: strict `== serviceBooking` silently dropped Goods &
    // Transport the moment CatalogFlowType.logistics was added as its own
    // value — this is meant to mean "a non-grocery category", not
    // specifically "a serviceBooking category".
    final serviceQuickAccessCategory = liveCategories
        .where((c) => c.flowType != CatalogFlowType.grocery && c.isActive)
        .firstOrNull;
    // Fixed 2026-09-18 per explicit request ("Top cards 'Groceries' and
    // 'Services' could be editable like add new, delete and make text also
    // editable from admin panel"): the fixed groceryTopCard/serviceTopCard
    // pair is gone — the admin's "Mobile App ▸ Top Cards" tab now manages a
    // free-form list (any count, any label) via HomepageConfig.topCards.
    // When the admin hasn't published anything there yet, fall back to the
    // original 2-item Groceries/Services list built from the live catalog,
    // so the row is never empty on a fresh install.
    // Start the live-refresh socket (re-fetches Home when an admin publishes).
    ref.watch(homeLiveUpdatesProvider);
    final homepageConfigForTopCards = ref.watch(homepageConfigProvider).valueOrNull;
    final adminTopCards = homepageConfigForTopCards?.topCards ?? const [];
    final quickAccessCards = adminTopCards.isNotEmpty
        ? adminTopCards
        : [
            MobileTopCardItem(
              id: 'groceries',
              label: 'Groceries',
              imageUrl: null, // bundled artwork shows until admin sets one
              link: '/categories/vegetables_groceries',
            ),
            MobileTopCardItem(
              id: 'services',
              label: 'Services',
              imageUrl: null, // bundled artwork shows until admin sets one
              link: '/categories',
            ),
          ];
    // The Groceries/Services pair (the cards [_flowModeForCard] recognizes)
    // drives Home's mode switch and renders first, at the top of the
    // screen — see _buildTopCardsRow below. Any OTHER admin-added card
    // (one that isn't recognized as either flow) still needs a home, so it
    // keeps its own separate pill row lower down ("Tiles"), just above
    // Banners — see _buildQuickAccessPillRow.
    final switcherCards =
        quickAccessCards.where((c) => _flowModeForCard(c) != null).toList();
    final extraQuickAccessCards =
        quickAccessCards.where((c) => _flowModeForCard(c) == null).toList();
    final screenWidth = MediaQuery.of(context).size.width;

    // Added 2026-09-19 ("like amazon and flipkart... by choosing the top
    // category like Groceries and Services let us render two different
    // home page cards, color theme and all"): the single switch everything
    // below reads from. Tapping the Groceries/Services quick-access card
    // sets this instead of navigating away — see _flowModeForCard and the
    // quick-access onTap below.
    final flowMode = ref.watch(homeFlowModeProvider);
    _modeOnScreen = flowMode;
    // The open store tab (Groceries only). null = the "All" tab, i.e. Home exactly as before.
    final activeStore = flowMode == HomeFlowMode.groceries ? ref.watch(activeStoreProvider) : null;
    // On a Store's tab the Groceries colours are laid over by the Store's own (Mobile App Theme -> Show for: Store),
    // starting from its tint colour. "All" and Services keep exactly the admin's Groceries / Services theme.
    final themeGroceries = activeStore != null
        ? storeEffectiveTheme(
            homepageConfigForTopCards?.themeGroceries ?? MobileHomeTheme.empty,
            homepageConfigForTopCards?.storeTheme[activeStore.slug],
            activeStore.tint,
          )
        : (homepageConfigForTopCards?.themeGroceries ?? MobileHomeTheme.empty);
    final themeServices = homepageConfigForTopCards?.themeServices ?? MobileHomeTheme.empty;
    final adminTheme = flowMode == HomeFlowMode.groceries ? themeGroceries : themeServices;
    final flowTheme = HomeFlowTheme.withAdmin(flowMode, adminTheme);
    final groceryCategoryForShopByCategory = groceryQuickAccessCategory;

    // Added 2026-10-06 per explicit request (reference screenshots: a big
    // "Vanakkam Hosur" / "Welcome, foodie!" headline sitting above the
    // banner on each mode) — admin-authored per-mode greeting text
    // (config.mobile.greetingServices / .greetingGroceries, see
    // HomepageConfig). Empty when the admin hasn't set one for this mode
    // yet, in which case the greeting sliver below renders nothing rather
    // than a blank gap.
    final greetingText = flowMode == HomeFlowMode.groceries
        ? (homepageConfigForTopCards?.greetingGroceries ?? '')
        : (homepageConfigForTopCards?.greetingServices ?? '');

    // Added 2026-09-19 per explicit request ("below the location just show
    // the categories tiles... like the uploaded image" — a reference
    // screenshot of a website nav's icon+label category strip): a compact
    // horizontally-scrolling row of real, live catalog categories (never
    // fabricated ones), icon-on-top/label-below, directly under the
    // location bar. Built from real data only — Services mode uses the
    // live service categories, Groceries mode uses the grocery category's
    // own real subcategories — mirroring exactly what each mode's deeper
    // "Browse/Shop by Category" section already uses.
    final topCategoryTiles = flowMode == HomeFlowMode.groceries
        ? (groceryQuickAccessCategory?.subcategories ?? const [])
            .map((s) => (
                  label: s.name,
                  image: s.image,
                  slug: s.slug,
                  onTap: () => context.push(
                      '/categories/${groceryQuickAccessCategory!.slug}',
                      extra: groceryQuickAccessCategory),
                ))
            .toList()
        // Fixed 2026-09-19: same non-grocery fix as serviceQuickAccessCategory
        // above — Goods & Transport must still appear in this Services-mode
        // category strip.
        : (liveCategories
                .where((c) =>
                    c.isActive && c.flowType != CatalogFlowType.grocery)
                .toList()
              ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder)))
            .map((c) => (
                  label: c.name,
                  image: c.image,
                  slug: c.slug,
                  onTap: () =>
                      context.push('/categories/${c.slug}', extra: c),
                ))
            .toList();
    _tilesUnderSearch = flowMode == HomeFlowMode.services && topCategoryTiles.isNotEmpty ? AppResponsive.scaledHeight(context, 108) : 0;
    _queueHeaderSync(); // also when the page comes back already scrolled down, or another store was opened

    // Resolve display location.
    // Fixed 2026-09-19 per explicit bug report ("even i doesnot login with
    // any account... it is showig 'Hosur, Tamilnadu' even i am in different
    // city") — a saved/selected address is only meaningful once someone is
    // actually signed in with a real account; a guest browsing session
    // should always see their live, current GPS location here, never a
    // saved address (this is now also enforced at the source in
    // AddressListNotifier, which returns no addresses at all for guests —
    // this check is a second, cheap guard against the same class of bug).
    //
    // REVISED 2026-09-21 per explicit follow-up ("eventhough logged in with
    // an acount wich has default addresses the system should give high
    // priority to the currecnt locaiton of the user"): a signed-in
    // customer's saved default address used to always win over live GPS.
    // Now live location is shown first for everyone — signed in or guest —
    // and a saved address is only the fallback for the rare case GPS
    // genuinely can't be read yet (permission just denied, no fix yet on a
    // brand-new device, etc.), never the default choice over a real fix.
    final displayLocation = ref.watch(deliveryPointProvider).label;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Dark-to-light backdrop: the mode's own accent-dark color at the
          // very top, fading down into the screen's normal light
          // background. Used to be a fixed navy — now themed per mode
          // (deep green for Groceries) so the two "home pages" read as
          // visually distinct from the very first pixel, not just their
          // content further down.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            // Sized for the location pill, top cards, search bar and
            // greeting headline. Grown 2026-10-06 (285, from the original
            // 185; went through several values during same-day layout
            // passes, most recently +10 when the tab row itself grew
            // taller) to cover that whole stack now that the top cards sit
            // above the search bar and the greeting sits below it (order
            // matched to the reference: tabs → search → greeting) — the
            // greeting text is white and needs the dark gradient under it,
            // same as the inactive tabs' now-solid accentDark background
            // (see _TopCardBanner's [inactiveColor]), which reads best
            // against this same backdrop rather than past its end. Harmless
            // when greetingText is empty — the gradient just fades a little
            // lower than before.
            height: 340,
            // The colour wash belongs to the top of the page: it moves up with the content instead of staying fixed behind
            // it. Fixed, it showed as a colour band behind every section that scrolled through it.
            child: ValueListenableBuilder<double>(
              valueListenable: _washOffset,
              child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: flowTheme.gradientTop),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeInOutCubic,
              builder: (context, topColor, _) {
                final top = topColor ?? flowTheme.gradientTop;
                return Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        top,
                        top.withValues(alpha: 0.16),
                        AppColors.background,
                      ],
                      stops: const [0.0, 0.65, 1.0],
                    ),
                  ),
                );
              },
            ),
              builder: (context, offset, wash) {
                return Transform.translate(offset: Offset(0, -offset.clamp(0.0, 400.0).toDouble()), child: wash);
              },
            ),
          ),
          // The page runs behind the glass bar; its footer leaves the bar's room at the very end.
          SafeArea(
            bottom: false,
            child: Listener(
              // Any touch while the nav is hidden restarts the idle reveal
              // countdown so a brief pause after interaction brings it back.
              onPointerDown: (_) {
                if (!ref.read(bottomNavVisibleProvider)) {
                  _scheduleNavIdleReveal();
                }
              },
              child: NotificationListener<ScrollMetricsNotification>(
              // Something above or inside the header changed size without any scrolling.
              onNotification: (_) {
                _queueHeaderSync();
                return false;
              },
              child: NotificationListener<ScrollNotification>(
              // Hides on scroll-down, shows on scroll-up, with travel
              // thresholds so micro direction changes don't flicker the bar.
              // Idle / touch pause reveals it again; AppShell animates.
              onNotification: (notification) {
                if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
                  _setWashOffset(notification.metrics.pixels);
                }
                _onHomeNavScroll(notification);
                return false;
              },
              child: RefreshIndicator(
              key: _refreshKey,
              color: flowTheme.accent,
              // A white disc with a soft shadow sits clearly on the coloured header while pulling, and
              // the spinner takes the mode's colour.
              backgroundColor: Colors.white,
              strokeWidth: 2.8,
              displacement: 48,
              elevation: 4,
              // Added 2026-09-19, REDONE same day per explicit feedback
              // ("it supposed to be the reloading stating showing in
              // skeleton reload... after user swipe down") — an earlier
              // version restarted the whole app (flashing the Splash
              // screen), which read as "the app relaunching," not "Home
              // refreshing." This now invalidates every data source Home
              // reads and awaits fresh results while STAYING on Home —
              // each section's own loading state (shimmer skeleton below,
              // or a spinner where a skeleton doesn't fit the shape) shows
              // during that window, then reveals the refreshed content.
              onRefresh: () {
                HapticFeedback.lightImpact();
                return _refreshHome(
                  flowMode == HomeFlowMode.groceries ? 'grocery_home' : 'services_home',
                );
              },
              child: CustomScrollView(
          controller: _scroll,
          // Start loading sections about one screen ahead of the scroll position, so they are ready as they arrive.
          cacheExtent: 800,
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            // ── 0/1. SEVO logo + Location bar (logo inside the pill) ──
            // Combined 2026-09-28 per explicit request, shown via annotated
            // screenshots ("can we place the logo at the place of
            // anotation?"), then refined per direct follow-up ("get it
            // inside the location container" — the logo sitting beside the
            // white pill, on the green backdrop, wasn't what was wanted).
            // The logo is now the first element INSIDE the same white pill
            // as the location pin/text/chevron, sharing its background —
            // one solid container, not two elements side by side. The
            // location pill's own tap target, icon, text and chevron are
            // unchanged. Order is still Logo+Location → Search → Top Cards
            // per the 2026-09-28 section order fix above.
            //
            // The notification bell that used to share this row was
            // removed 2026-09-19 per explicit request — this is now just
            // the location pin/text, nothing else.
            //
            // Fixed 2026-09-19 ("make the location visible"): this row's
            // white-on-dark styling (from when it always sat right under
            // the gradient) is nearly invisible once it lands past the end
            // of the dark gradient backdrop (which only covers the first
            // 260px). It's a self-contained solid pill with its own
            // background and dark navy text, so it reads clearly no matter
            // what's behind it or how the sections above are reordered.
            SliverToBoxAdapter(
              child: FadeSlideIn(
                child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: GestureDetector(
                  onTap: () => showLocationSheet(context),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    // 2026-10-09: white pill/box removed per request
                    // ("remove the container/box around the logo and
                    // location") — logo + location now sit directly on the
                    // header background. Tap target is unchanged.
                    child: Row(
                      children: [
                        const SevoLogo(height: 14),
                        const SizedBox(width: 8),
                        Container(
                          width: 1,
                          height: 18,
                          color: const Color(0x26000000),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: flowTheme.headerIcon.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.location_on_rounded,
                            size: 16,
                            color: flowTheme.headerIcon,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'DELIVERING TO',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                      color: flowTheme.headerAccentText,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 14,
                                    color: flowTheme.headerIcon,
                                  ),
                                ],
                              ),
                              Text(
                                displayLocation.isNotEmpty
                                    ? compactAddress(displayLocation)
                                    : 'Select delivery address',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: flowTheme.headerText,
                                  height: 1.15,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        // Notification bell with the unread count (opens the inbox).
                        NotificationBell(color: flowTheme.headerIcon),
                      ],
                    ),
                  ),
                ),
              ),
              ),
            ),

            // No delivery location yet (skipped, denied, or still unknown): a gentle, non-blocking nudge. Everything stays
            // browsable; the customer sets a place by name / pincode or the current location, and availability follows.
            if (displayLocation.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => showLocationSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            Icon(Icons.location_searching_rounded, size: 18, color: flowTheme.headerIcon),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Set your delivery location to see what is available near you.',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1F2937), height: 1.3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('Set', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: flowTheme.headerIcon)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // ── 2. Top Cards: Groceries / Services quick-access ──
            // Moved 2026-10-06 to sit right under the location pill, ABOVE
            // the search bar — per explicit follow-up ("make it match
            // exactly like image 3 and 4"), the reference's tab switcher
            // sits above its search bar, not below it. Shape/behavior
            // unchanged (rounded-top tabs, active tab lifted — see
            // _TopCardBanner).
            // ── 2. Unified Active Section: Mode Switcher Tabs + Themed Body Container ──
            // Merges the active switcher tab (Groceries / Services) and the
            // body below (Search Bar, Category quick tiles, Promo Banner) into
            // ONE continuous, themed container sharing the active card's
            // background color, exactly matching Swiggy (Images 3 & 4) and
            // the user's annotated layout (Images 1 & 2).
            if (switcherCards.isNotEmpty)
              SliverToBoxAdapter(
                child: FadeSlideIn(
                  index: 1,
                  child: KeyedSubtree(
                    key: _headerKey,
                    child: _UnifiedActiveModeSection(
                    flowMode: flowMode,
                    flowTheme: flowTheme,
                    themeGroceries: themeGroceries,
                    themeServices: themeServices,
                    switcherCards: switcherCards,
                    onModeCardTap: (card) {
                      final mode = _flowModeForCard(card);
                      if (mode != null) {
                        if (mode != flowMode) _animateModeContent = true;
                        ref.read(homeFlowModeProvider.notifier).state = mode;
                      }
                    },
                    greetingText: greetingText,
                    topCategoryTiles: topCategoryTiles,
                    extraQuickAccessCards: extraQuickAccessCards,
                    liveCategories: liveCategories,
                  ),
                  ),
                ),
              ),

            const SliverToBoxAdapter(child: SizedBox(height: 16)),

            // ── 6+ Mode-specific content ──
            // Added 2026-09-19 ("let's redesign from scratch... render two
            // different home page cards, color theme and all"): everything
            // below the search bar now comes from one of two completely
            // separate section lists, per the confirmed plan — Groceries
            // mode never shows service content (Recommended Services,
            // service categories) and vice versa, a clean Amazon/Flipkart
            // -style split rather than one page with both mixed together.
            _ModeContentFade(
              key: ValueKey(flowMode),
              animate: _animateModeContent,
              // Sevo Home Studio: when a page is published AND switched on
              // for this mode, everything configured there renders here,
              // right after the wave banner, in place of the legacy rows.
              // Otherwise (off / unpublished / offline without cache) the
              // legacy sections below render exactly as before.
              slivers: (activeStore != null
                      ? storeTabSlivers(ref, activeStore, footer: _HomeFooter(mode: flowMode, theme: flowTheme))
                      : null) ??
                  homeStudioContentSlivers(
                    ref,
                    flowMode == HomeFlowMode.groceries ? 'grocery_home' : 'services_home',
                    footer: _HomeFooter(mode: flowMode, theme: flowTheme),
                  ) ??
                (_kHomeContentFromStudioOnly
                ? <Widget>[
                    SliverToBoxAdapter(child: _HomeFooter(mode: flowMode, theme: flowTheme)),
                  ]
                : flowMode == HomeFlowMode.groceries
                ? _buildGroceriesContentSlivers(
                    context: context,
                    groceryCategory: groceryCategoryForShopByCategory,
                    groceryHubCategories: groceryHubCategories,
                    adminBestsellers: homepageConfigForTopCards?.bestsellers ?? const [],
                    myBookingsAsync: myBookingsAsync,
                    screenWidth: screenWidth,
                  )
                : _buildServicesContentSlivers(
                    context: context,
                    liveCategories: liveCategories,
                    popularServicesAsync: popularServicesAsync,
                    myBookingsAsync: myBookingsAsync,
                    screenWidth: screenWidth,
                  )),
            ),
          ],
                    ),
                  ),
                ),
              ),
              ),
              ),
          // Compact header: takes over once the real one has scrolled up to its place.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _StickyHomeHeader(
              collapse: _collapse,
              flowMode: flowMode,
              flowTheme: flowTheme,
              adminTheme: adminTheme,
              switcherCards: switcherCards,
              onModeCardTap: (card) {
                final mode = _flowModeForCard(card);
                if (mode != null && mode != flowMode) {
                  _animateModeContent = true;
                  ref.read(homeFlowModeProvider.notifier).state = mode;
                }
              },
              topCategoryTiles: topCategoryTiles,
            ),
          ),
                  // "Back to top": appears after a long scroll, one tap returns to the top of Home.
          Positioned(
            left: 0,
            right: 0,
            bottom: 92,
            child: ValueListenableBuilder<bool>(
              valueListenable: _showBackToTop,
              builder: (context, show, _) => IgnorePointer(
                ignoring: !show,
                child: AnimatedOpacity(
                  opacity: show ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: 'Back to top',
                      child: GestureDetector(
                        onTap: () {
                          if (_scroll.hasClients) {
                            _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
                          }
                          ref.read(bottomNavVisibleProvider.notifier).state = true;
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xE6222222),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 16),
                              SizedBox(width: 6),
                              Text('Back to top', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Renders the Groceries/Services top-cards row as full-bleed photo
  /// -banner cards (the original style, restored 2026-09-19 per explicit
  /// request: "the top card return back to the old") — an image filling
  /// the whole card, a bottom gradient scrim, and the label overlaid in
  /// white, rather than a small centered icon. Each card takes an equal

  /// Renders any admin-added quick-access card that isn't the Groceries
  /// /Services pair as a pill-shaped chip — explicit request ("still it
  /// presentd as pills") — a small circular thumbnail plus label inside a
  /// rounded-full white capsule, with the active one (if any) marked by an
  /// underline beneath the pill rather than a border ring.
  static Widget _buildQuickAccessPillRow({
    required List<MobileTopCardItem> cards,
    required void Function(MobileTopCardItem card) onTap,
    bool Function(MobileTopCardItem card)? isSelected,
    Color? Function(MobileTopCardItem card)? indicatorColor,
  }) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final card = cards[index];
          return _QuickAccessPillTile(
            card: card,
            onTap: () => onTap(card),
            isSelected: isSelected?.call(card) ?? false,
            indicatorColor: indicatorColor?.call(card),
          );
        },
      ),
    );
  }

  /// Services-mode content: category grid (services only), service
  /// -flavored promo carousel, Book Again (services only), "Recommended
  /// Services", and a services-themed trust-badge row. This is what Home
  /// showed before the two-mode redesign, unchanged in substance — just
  /// extracted out of [build] so each mode's section list can be read (and
  /// maintained) independently of the other.
  List<Widget> _buildServicesContentSlivers({
    required BuildContext context,
    required List<Category> liveCategories,
    required AsyncValue<List<ServiceItem>> popularServicesAsync,
    required AsyncValue<List<Booking>> myBookingsAsync,
    required double screenWidth,
  }) {
    const theme = HomeFlowTheme.services;
    return [
      // ── Book Again (Recent Reservations, services only) ──
      // Real reorder history from the customer's own past bookings —
      // filtered to services only so Groceries mode's own Book Again
      // strip doesn't repeat the exact same list.
      myBookingsAsync.when(
        skipLoadingOnReload: true,
        loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
        error: (err, stack) => const SliverToBoxAdapter(child: SizedBox.shrink()),
        data: (bookings) {
          final recentItems = recentBookAgainItems(
            bookings,
            flowFilter: CatalogFlowType.serviceBooking,
          );
          if (recentItems.isEmpty) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }

          final cardWidth = (screenWidth - 32 - 20) / 3.15;

          return SliverToBoxAdapter(
            child: FadeSlideIn(
              index: 2,
              child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Book Again',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'From your recent orders',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.swatchF1F6FB,
                          Color(0xFFEAF1F8),
                          AppColors.swatchF1F6FB,
                        ],
                      ),
                      border: Border(
                        top: BorderSide(
                          color: AppColors.swatchD6E3F0,
                          width: 1.0,
                        ),
                        bottom: BorderSide(
                          color: AppColors.swatchD6E3F0,
                          width: 1.0,
                        ),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < recentItems.length; i++) ...[
                            BookAgainTile(
                              key: ValueKey('book-again-${recentItems[i].id}'),
                              service: recentItems[i],
                              width: cardWidth,
                            ),
                            if (i != recentItems.length - 1)
                              const SizedBox(width: 10),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          );
        },
      ),

      const SliverToBoxAdapter(child: SizedBox(height: 14)),

      // ── Services Advertisement ──
      const SliverToBoxAdapter(
        child: _MobileAdCard(mode: HomeFlowMode.services),
      ),

      // ── Recommended Services ──
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 3.5,
                    height: 16,
                    decoration: BoxDecoration(
                      color: theme.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Recommended Services',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () => context.push('/categories'),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'See all',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: theme.accent,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(Icons.arrow_forward_ios_rounded,
                          size: 10, color: theme.accent),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),

      const SliverToBoxAdapter(child: SizedBox(height: 12)),

      popularServicesAsync.when(
        skipLoadingOnReload: true,
        // Fixed 2026-10-07: bumped 236 -> 244 as a small defensive safety
        // margin on top of ProductCard's own text-scale lock (see
        // ProductCard._lockTextScale) — covers ordinary platform font-metric
        // variance (different OEM default fonts etc.) that the lock alone
        // doesn't account for, without relying on a second guessed constant
        // ever drifting from the card's real content height again.
        loading: () => const SliverToBoxAdapter(
          child: SizedBox(
            height: 244,
            child: _HorizontalShimmerRow(height: 244),
          ),
        ),
        error: (err, stack) => const SliverToBoxAdapter(child: SizedBox.shrink()),
        data: (services) {
          if (services.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

          return SliverToBoxAdapter(
            child: SizedBox(
              height: 244,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: services.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) => SizedBox(
                  width: 168,
                  child: RepaintBoundary(
                    child: ProductCard(service: services[i]),
                  ),
                ),
              ),
            ),
          );
        },
      ),

      const SliverToBoxAdapter(child: SizedBox(height: 14)),

      // ── Cross-sell: Goods & Transport / Fresh Vegetables & Fruits / Groceries ──
      // Added 2026-09-30 per explicit request ("place these with linkage
      // below the Recommended services") — each tile routes into its real
      // flow using the exact same destinations the rest of Home already
      // uses: Goods & Transport into its live logistics category, Fresh
      // Vegetables & Fruits into the Vegetable Inventory tree, and
      // Groceries into the Seller Hub.
      SliverToBoxAdapter(
        child: _CrossSellPromoSection(liveCategories: liveCategories),
      ),

      const SliverToBoxAdapter(child: SizedBox(height: 14)),

      // "Why Shop With SEVO?" now lives inside the footer (the offers/coupon
      // banner was removed).
      SliverToBoxAdapter(
        child: _HomeFooter(mode: HomeFlowMode.services, theme: theme),
      ),
    ];
  }

  /// Groceries-mode content: "Shop by Category" (the grocery category's own
  /// real subcategories — Vegetables, Fruits, Dairy, etc., never a
  /// hardcoded list), a grocery-flavored promo carousel, Book Again
  /// (groceries only), the admin-curated Seller Hub department carousels
  /// ([_MarketplaceHomeSections], replacing the old "Essential Picks"),
  /// and a groceries-themed trust-badge row.
  List<Widget> _buildGroceriesContentSlivers({
    required BuildContext context,
    required Category? groceryCategory,
    required List<GroceryHubCategoryGroup> groceryHubCategories,
    required List<MobileBestsellerItem> adminBestsellers,
    required AsyncValue<List<Booking>> myBookingsAsync,
    required double screenWidth,
  }) {
    const theme = HomeFlowTheme.groceries;

    return [
      // ── Book Again (groceries only) ──
      myBookingsAsync.when(
        skipLoadingOnReload: true,
        loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
        error: (err, stack) => const SliverToBoxAdapter(child: SizedBox.shrink()),
        data: (bookings) {
          final recentItems = recentBookAgainItems(
            bookings,
            flowFilter: CatalogFlowType.grocery,
          );
          if (recentItems.isEmpty) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }

          final cardWidth = (screenWidth - 32 - 20) / 3.15;

          return SliverToBoxAdapter(
            child: FadeSlideIn(
              index: 2,
              child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Book Again',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'From your recent orders',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.swatchF1F6FB,
                          Color(0xFFEAF1F8),
                          AppColors.swatchF1F6FB,
                        ],
                      ),
                      border: Border(
                        top: BorderSide(
                          color: AppColors.swatchD6E3F0,
                          width: 1.0,
                        ),
                        bottom: BorderSide(
                          color: AppColors.swatchD6E3F0,
                          width: 1.0,
                        ),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < recentItems.length; i++) ...[
                            BookAgainTile(
                              key: ValueKey('book-again-${recentItems[i].id}'),
                              service: recentItems[i],
                              width: cardWidth,
                            ),
                            if (i != recentItems.length - 1)
                              const SizedBox(width: 10),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          );
        },
      ),

      const SliverToBoxAdapter(child: SizedBox(height: 14)),

      // ── Browse Groceries by Category (Seller Hub) ──
      // Added 2026-09-25 per explicit request: a real, nested department
      // tree ("Superadmin Console → Seller Hub → Categories" on the
      // vendor's own admin) now exists for packaged groceries, browsable
      // via [SellerHubGroceriesScreen] the same way Vegetable Inventory
      // already is on the catalog screen. This banner is the entry point —
      // it doesn't replace Bestsellers or Essential Picks below, which keep
      // reading their own existing data sources untouched.
      // SliverToBoxAdapter(
      //   child: Padding(
      //     padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      //     child: GestureDetector(
      //       onTap: () => context.push('/groceries/seller-hub'),
      //       child: Container(
      //         padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      //         decoration: BoxDecoration(
      //           color: AppColors.groceryGreenLight,
      //           borderRadius: BorderRadius.circular(12),
      //           border: Border.all(color: AppColors.groceryGreen.withValues(alpha: 0.3)),
      //         ),
      //         child: Row(
      //           children: [
      //             Container(
      //               width: 40,
      //               height: 40,
      //               decoration: const BoxDecoration(
      //                 color: Colors.white,
      //                 shape: BoxShape.circle,
      //               ),
      //               child: const Icon(Icons.storefront_rounded, color: AppColors.groceryGreenDark, size: 22),
      //             ),
      //             const SizedBox(width: 12),
      //             const Expanded(
      //               child: Column(
      //                 crossAxisAlignment: CrossAxisAlignment.start,
      //                 children: [
      //                   Text(
      //                     'Browse Groceries by Category',
      //                     style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy),
      //                   ),
      //                   SizedBox(height: 2),
      //                   Text(
      //                     'Oils, dairy, pantry & more — shop by department',
      //                     style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
      //                   ),
      //                 ],
      //               ),
      //             ),
      //             const Icon(Icons.chevron_right_rounded, color: AppColors.groceryGreenDark),
      //           ],
      //         ),
      //       ),
      //     ),
      //   ),
      // ),

      // ── Bestsellers ──
      // Added 2026-09-19 per the user-supplied Grocery Hub integration
      // guide + reference screenshots ("group like this and present those
      // data into our application aesthetic"): real packaged-grocery
      // products (dairy, chips, bakery, oil, ice cream, etc.) from the
      // separate Vendor Grocery Hub backend, grouped into the same
      // 2x2-thumbnail "+N more" category tiles shown in the reference. This
      // never touches fresh Vegetables & Fruits (still "Essential Picks"
      // below, from the existing catalog) or anything in Services mode.
      //
      // Fixed 2026-09-23 per explicit request ("make the 'Best Seller' has
      // reliable data and the counts... give privilege to admin to update
      // this from the admin panel"): these tiles used to be built ENTIRELY
      // from the auto-grouped vendor feed above, with no admin control over
      // which tiles showed or what count each one displayed. The admin's
      // own "Mobile Bestsellers" list (see [MobileBestsellerItem]) is now
      // preferred whenever it's non-empty; the auto-grouped vendor tiles
      // only render as a fallback while the admin hasn't configured any —
      // so this section still never blanks out.
      if (adminBestsellers.isNotEmpty) ...[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Bestsellers',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, c) {
                final cols = AppResponsive.bestsellerColumns(c.maxWidth);
                return GridView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: adminBestsellers.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 14,
                    childAspectRatio: AppResponsive.scaledAspect(context, 0.78),
                  ),
                  itemBuilder: (context, i) => _AdminBestsellerTile(
                    key: ValueKey('admin-bestseller-${adminBestsellers[i].id}'),
                    item: adminBestsellers[i],
                    onTap: () => _handleAdminLinkTap(
                      context,
                      adminBestsellers[i].link,
                      // Updated 2026-09-30 — see AppRoutes.sellerHubVegetables's
                      // doc comment: Bestsellers with no admin link configured
                      // fall back to the Seller Hub Marketplace tree now, same
                      // as Groceries, instead of the old Vegetable Inventory
                      // module.
                      fallbackPath: '/vegetables/seller-hub',
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
      ] else if (groceryHubCategories.isNotEmpty) ...[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Bestsellers',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, c) {
                final cols = AppResponsive.bestsellerColumns(c.maxWidth);
                return GridView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: groceryHubCategories.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 14,
                    childAspectRatio: AppResponsive.scaledAspect(context, 0.78),
                  ),
                  itemBuilder: (context, i) => _GroceryHubBestsellerTile(
                    key: ValueKey('grocery-hub-bestseller-${groceryHubCategories[i].name}'),
                    group: groceryHubCategories[i],
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => GroceryHubCategoryScreen(
                          group: groceryHubCategories[i],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
      ],

      // ── Groceries & Vegetables Advertisement ──
      const SliverToBoxAdapter(
        child: _MobileAdCard(mode: HomeFlowMode.groceries),
      ),

      // ── Admin-curated department sections (replaces "Essential Picks") ──
      // Removed 2026-09-30 per explicit request: the old "Essential Picks"
      // strip (real Farm-Fresh produce, but from the separate catalog
      // fetch [groceryProduceProvider], not this Seller Hub tree) is gone.
      // In its place: one titled, horizontally-scrolling product carousel
      // per real Seller Hub department — see
      // [MarketplaceHomeSection]/[marketplaceHomeSectionsProvider]'s doc
      // comment for why this already gives the admin full control (they
      // manage this exact tree today via "Superadmin Console → Seller Hub
      // → Categories") without a new curation screen.
      const _MarketplaceHomeSections(),

      const SliverToBoxAdapter(child: SizedBox(height: 14)),

      SliverToBoxAdapter(
        child: _HomeFooter(mode: HomeFlowMode.groceries, theme: theme),
      ),
    ];
  }
}
