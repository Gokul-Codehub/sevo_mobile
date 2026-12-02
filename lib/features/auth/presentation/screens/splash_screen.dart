import '../../../../core/utils/restart_widget.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/storage/secure_storage.dart';
import '../../../../routing/app_router.dart';
import '../../../addresses/domain/address_notifier.dart';
import '../../../coverage/domain/location_settle.dart';
import '../../../catalog/domain/catalog_providers.dart';
import '../../../../shared/widgets/banner_media.dart';
import '../../../home/data/home_studio_repository.dart';
import '../../../home/data/homepage_repository.dart';
import '../widgets/sevo_gradient_splash.dart';

/// Screen 1: Splash Screen
///
/// This is the FIRST thing a user sees on every cold start — AppRoutes.splash
/// is the router's initialLocation (see app_router.dart) specifically so
/// nothing else can render before this does.
///
/// Fixed 2026-08-27: the image fills the entire device width and height
/// (BoxFit.cover, no letterboxing/contained sizing), matching the original
/// full-bleed splash design — the earlier revision shrank it into a
/// centered logo on a plain gradient, which wasn't the intent. A
/// three-dot pulsing loader sits inside the bottom of that same image
/// (via a Stack + Positioned, not a separate area below it) so the screen
/// reads as "loading" instead of a static picture, without changing how
/// the image itself is displayed.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _fadeAnim;
  Timer? _navTimer;

  /// The brand splash image always stays up this long (the original 2.2 s) ...
  /// (3.0 s now, so the full intro animation can play.)
  // Must stay >= SevoGradientSplash.duration (2800 ms) so the intro always
  // plays to the end (+400 ms hold). Lowering it cuts the animation short.
  static const _minDisplay = Duration(milliseconds: 3200);

  /// Set once we have navigated (timer or the Continue pill) so only one wins.
  bool _navigated = false;

  /// ... and, if Home's first data is still loading after that, a little
  /// longer — never more than this in total — so Home opens filled in.
  static const _maxWait = Duration(seconds: 7);

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
      animationBehavior: AnimationBehavior.preserve,
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeIn);
    _animController.forward();
    // A restart after logout / session expiry reopens straight on Home: no launch splash again.
    if (RestartWidget.skipSplashOnce) {
      RestartWidget.skipSplashOnce = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(AppRoutes.home);
      });
      return;
    }
    // Added 2026-10-07 ("while loading the splash screen load the entire
    // application fastly atleast home page"): before this, Home's own
    // `ref.watch(homepageConfigProvider)`/`ref.watch(categoriesProvider)`
    // calls in home_screen.dart's build() were the EARLIEST point either
    // ever got read — meaning their network fetch only started AFTER this
    // screen's fixed _displayDuration had already elapsed and navigation
    // to Home had happened, wasting the ~2.2s this screen is shown for
    // anyway. Both are plain (non-`.autoDispose`) FutureProviders, so
    // merely reading them — not awaiting the result — starts their fetch
    // immediately and keeps it cached; doing that here runs the fetch in
    // parallel with the branding timer below, so by the time Home actually
    // builds, its own `ref.watch` calls usually just reuse an
    // already-finished (or much further along) Future instead of starting
    // a fresh one ~2.2s late. Deliberately fire-and-forget: a failure here
    // is not handled specially, since home_screen.dart's own `.when()`
    // error/retry handling already covers it the moment Home itself reads
    // the same provider.
    // Prefetch starts just AFTER the intro's first frames so reading storage
    // and parsing JSON can't make the opening animation stutter.
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      ref.read(homepageConfigProvider);
      ref.read(categoriesProvider);
      // Home Studio pages are what Home actually draws; start both now (they
      // fall back to the copy saved on the phone, so this is usually instant).
      ref.read(homeStudioPageProvider('grocery_home'));
      ref.read(homeStudioPageProvider('services_home'));
      // Fixed 2026-10-08 ("the saved address has cleared automatically...
      // that should be stored in that account"): the address itself was
      // never actually lost on the backend — `selectedAddressProvider`
      // (address_notifier.dart) is a plain in-memory `StateProvider` that
      // always starts `null` on every cold start, and the ONLY code that
      // ever re-populates it from the account's saved addresses is
      // `AddressListNotifier.build()`'s auto-select-default logic — which
      // only runs once something actually reads/watches `addressListProvider`.
      // Nothing did that early: Home and Checkout both only ever watched
      // `selectedAddressProvider` itself, never `addressListProvider`, so
      // unless the customer happened to open the Addresses list screen
      // first, the saved default address never got loaded back in for the
      // rest of the session — reading as "my saved address disappeared"
      // even though it was sitting untouched in their account the whole
      // time. Reading it here (same fire-and-forget pattern as
      // homepageConfigProvider/categoriesProvider just above — a guest
      // session's `build()` returns `const []` immediately and does nothing
      // further) starts that fetch-and-auto-select as early as possible on
      // every cold start, so the account's saved address is back in
      // `selectedAddressProvider` by the time Home/Checkout need it.
      ref.read(addressListProvider);
      // Work out the delivery location while the splash plays, so Home opens with it already known.
      ref.read(appLocationSettledProvider);
    });
    _navTimer = Timer(_minDisplay, () async {
      if (!mounted || _navigated) return;
      // Hold the splash until the data Home needs has arrived, so the
      // customer lands on a filled-in page instead of a wall of skeletons.
      // Errors/timeouts are ignored here — Home handles those itself.
      // Only what the page Home opens on (Groceries) needs is awaited. The Services page keeps loading in the
      // background (it was started above), so a slow Services response no longer delays the app opening.
      try {
        await Future.wait<Object?>([
          ref.read(homepageConfigProvider.future),
          ref.read(categoriesProvider.future),
          ref.read(homeStudioPageProvider('grocery_home').future),
        ]).timeout(_maxWait - _minDisplay);
      } catch (_) {}
      // Hold the splash (the only one: it never replays) until the delivery location is known, bounded so a slow
      // GPS or network cannot keep the customer here for long. Usually already done by now.
      try {
        // Was 8 s: a slow GPS fix could keep the customer on the splash for a long time after the animation ended.
        // 3 s is enough when the location is quick; otherwise Home opens and fills the place in as soon as it is known.
        await ref.read(appLocationSettledProvider.future).timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (!mounted) return;
      // Warm the Home hero video(s) while the splash is still up: Groceries
      // (the default mode) is awaited for at most 2 s, Services downloads in
      // the background. If it isn't ready in time Home opens anyway and the
      // video fades in over its poster later.
      final cfg = ref.read(homepageConfigProvider).valueOrNull;
      final heroG = cfg?.heroVideoGroceries;
      final heroS = cfg?.heroVideoServices;
      if (heroS != null && heroS.mediaType == 'video') {
        BannerMedia.warmUp(heroS.imageUrl);
      }
      if (heroG != null && heroG.mediaType == 'video') {
        try {
          await BannerMedia.warmUp(heroG.imageUrl)
              .timeout(const Duration(milliseconds: 800));
        } catch (_) {}
      }
      if (!mounted || _navigated) return;
      // Fixed 2026-09-19 — this used to go straight to Home on every cold
      // start, which meant OnboardingScreen and LocationAccessScreen
      // (both fully built, both registered routes) were never actually
      // reachable. First launch now goes through them; every launch after
      // that (the flag is set once onboarding finishes) goes straight to
      // Home same as before — this app still supports guest browsing, so
      // there's no login wall added here.
      final hasSeenOnboarding =
          await ref.read(secureStorageProvider).hasSeenOnboarding();
      if (!mounted || _navigated) return;
      _navigated = true;
      // The separate first-launch location screen is gone: every launch (first or not) opens Home, and the
      // "Deliver to this location?" pop-up (AppAccessGate) asks for the delivery place each time, so a first-time
      // customer gets the same single prompt instead of two location screens in a row.
      if (!hasSeenOnboarding) {
        try {
          await ref.read(secureStorageProvider).setOnboardingSeen();
        } catch (_) {}
        if (!mounted) return;
      }
      context.go(AppRoutes.home);
    });
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Blue-to-white launch splash (sevo_gradient_splash.dart). The previous
    // illustrated splash (AnimatedSplashArt + three-dot loader) is no longer
    // shown; its files are left in place.
    return Scaffold(
      backgroundColor: Colors.white,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: const SevoGradientSplash(),
      ),
    );
  }
}

/// Three dots that pulse in a staggered sequence, looping continuously for
/// as long as the splash screen is on screen — the honest "still loading"
/// signal a plain static image can't give. Respects the system's reduced
/// -motion setting by holding the dots at a fixed, even brightness instead
/// of animating them.
class _ThreeDotLoader extends StatefulWidget {
  const _ThreeDotLoader();

  @override
  State<_ThreeDotLoader> createState() => _ThreeDotLoaderState();
}

class _ThreeDotLoaderState extends State<_ThreeDotLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    if (reduceMotion) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(
          3,
          (i) => const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: _Dot(scale: 0.85, opacity: 0.85),
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            // Each dot's pulse is offset by a third of the cycle so they
            // rise and fall in a rolling wave rather than all together.
            final phase = (_controller.value + (i * 0.33)) % 1.0;
            final wave = 1 - (2 * phase - 1).abs(); // 0 -> 1 -> 0 triangle
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _Dot(
                scale: 0.55 + 0.45 * wave,
                opacity: 0.45 + 0.55 * wave,
              ),
            );
          }),
        );
      },
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.scale, required this.opacity});

  final double scale;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: scale,
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: opacity),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 4,
            ),
          ],
        ),
      ),
    );
  }
}
