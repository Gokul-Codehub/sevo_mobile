import 'dart:async';

import '../../../prebooking/data/prebooking_repository.dart' show preBookProductsProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/saved_data_refresh.dart';
import '../../../../core/push/launch_gate.dart';
import '../../../../core/splash/festival_splash.dart';
import '../../../../core/splash/festival_splash_store.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../../../core/utils/restart_widget.dart';
import '../../../../routing/app_router.dart';
import '../../../../shared/widgets/banner_media.dart';
import '../../../addresses/domain/address_notifier.dart';
import '../../../catalog/domain/catalog_providers.dart';
import '../../../coverage/domain/location_settle.dart';
import '../../../coverage/presentation/app_access_gate.dart' show launchDeviceLocationReadyProvider;
import '../../../home/data/home_studio_repository.dart';
import '../../../home/data/homepage_repository.dart';
import '../../../stores/data/store_icon_cache.dart';
import '../../../stores/data/stores_repository.dart' show storesProvider;
import '../widgets/festival_splash_view.dart';
import '../widgets/sevoniq_splash.dart';
import '../../../../core/utils/app_logger.dart';

/// Screen 1: Splash Screen.
///
/// The FIRST thing a user sees on every cold start - AppRoutes.splash is the router's initialLocation (see
/// app_router.dart) so nothing else can render before it.
///
/// The picture is the SEVONIQ colour-flow animation ([SevoniqSplash]), or the admin's festival splash on its dates
/// ([FestivalSplashView]). This screen does the start-up work WHILE that
/// animation plays (so the wait overlaps instead of adding to it): it starts Home's data, then holds the splash, for a
/// bounded time, until Home's first data and the delivery location are ready. Then it opens Home.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  /// The whole intro animation plays in this time. It is timed in proportions of this duration, so a shorter value plays
  /// the SAME complete animation faster - nothing is cut off. Was 3.2 s, which felt long on every launch.
  static const _minDisplay = Duration(milliseconds: 2000);

  /// How long Home's first data and the delivery location may hold the splash, in total, counted from when the
  /// work starts. Home shows its saved copy and its own loading states, so waiting longer only delays the customer.
  static const _dataWait = Duration(milliseconds: 1600);

  bool _navigated = false;

  /// Festival splash of this start; cleared when it cannot be shown, which brings the normal animation.
  FestivalSplash? _festival = FestivalSplashStore.instance.forLaunch;

  /// The start-up work runs once, also when the festival splash hands over to the normal one.
  Future<void>? _prepared;

  @override
  void initState() {
    super.initState();
    // A restart after logout / session expiry reopens straight on Home: no launch splash again.
    if (RestartWidget.skipSplashOnce) {
      RestartWidget.skipSplashOnce = false;
      _festival = null; // straight to Home: do not flash it
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Mark the launch done BEFORE leaving: the router sends every page to the splash until it is.
        LaunchGate.splashDone = true;
        if (mounted) context.go(AppRoutes.home);
        LaunchGate.release();
      });
    }
  }

  /// Start-up work, run in parallel with the animation. Errors and time-outs are ignored: Home handles them itself.
  Future<void> _prepare() async {
    // Start just AFTER the first animation frames so reading storage and parsing JSON cannot make the opening stutter.
    // Saved addresses and the Pre Booking list only read storage / the network, so start them with the first frame.
    ref.read(addressListProvider);
    ref.read(preBookProductsProvider);
    // The Store tabs under Home's search bar: start loading them now (saved copy first, then the network) instead of
    // when Home opens, so the bar is already there on Home's first frame.
    ref.read(storesProvider);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;
    // Reloads Home's settings / categories when the background refresh finds newer data than the saved copy.
    ref.read(savedDataRefreshProvider);
    ref.read(homepageConfigProvider);
    ref.read(categoriesProvider);
    // Home Studio pages are what Home actually draws; they fall back to the copy saved on the phone.
    ref.read(homeStudioPageProvider('grocery_home'));
    ref.read(homeStudioPageProvider('services_home'));
    // The account's saved address is only loaded back in once something reads this, so read it at start-up.
    ref.read(addressListProvider);
    // Work out the delivery location while the splash plays, so Home opens with it already known.
    ref.read(appLocationSettledProvider);
    ref.read(launchDeviceLocationReadyProvider);

    // Hold for the data the page Home opens on (Groceries) needs. Services keeps loading in the background.
    // Home's data and the delivery location are awaited TOGETHER (they used to be one after the other: up to 3.8 s +
    // 2 s), under one bounded wait.
    try {
      await Future.wait<Object?>([
        ref.read(homepageConfigProvider.future),
        ref.read(categoriesProvider.future),
        ref.read(homeStudioPageProvider('grocery_home').future),
        ref.read(appLocationSettledProvider.future),
        // Whether the phone's location is on and allowed: lets Home and the location pop-up appear together.
        ref.read(launchDeviceLocationReadyProvider.future),
      ]).timeout(_dataWait);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'splash_screen:83 $e'); // best-effort; logged in debug builds only
    }
    if (!mounted) return; // the splash was closed while waiting: `ref` can no longer be used
    // The Store tabs normally come from the saved copy in a few ms; give them a short bounded wait so they are drawn
    // together with Home, and never hold the customer here if the very first load is slow.
    try {
      final stores = await ref.read(storesProvider.future).timeout(const Duration(milliseconds: 500));
      // ... with their icons: a few ms from the phone; on the very first start they get a short head start here.
      await StoreIconCache.instance.warm([for (final s in stores) s.iconUrl]).timeout(const Duration(milliseconds: 700), onTimeout: () {});
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'splash_screen:stores $e'); // best-effort; logged in debug builds only
    }
    // ... and for the delivery location, bounded so a slow GPS cannot keep the customer here.
    try {
      await ref.read(appLocationSettledProvider.future).timeout(const Duration(milliseconds: 200));
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'splash_screen:87 $e'); // best-effort; logged in debug builds only
    }
    if (!mounted) return;
    // Warm the Home hero video(s): Groceries (the default mode) for at most 0.3 s, Services in the background.
    final cfg = ref.read(homepageConfigProvider).valueOrNull;
    final heroG = cfg?.heroVideoGroceries;
    final heroS = cfg?.heroVideoServices;
    if (heroS != null && heroS.mediaType == 'video') {
      BannerMedia.warmUp(heroS.imageUrl);
    }
    if (heroG != null && heroG.mediaType == 'video') {
      try {
        await BannerMedia.warmUp(heroG.imageUrl).timeout(const Duration(milliseconds: 300));
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'splash_screen:99 $e'); // best-effort; logged in debug builds only
      }
    }
  }

  Future<void> _finish() async {
    if (!mounted || _navigated) return;
    // First launch goes through onboarding's one-time flag; every launch after that goes straight to Home. The app
    // still supports guest browsing, so there is no login wall here.
    var seen = true;
    try {
      seen = await ref.read(secureStorageProvider).hasSeenOnboarding();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'splash_screen:110 $e'); // best-effort; logged in debug builds only
    }
    if (!mounted || _navigated) return;
    _navigated = true;
    if (!seen) {
      try {
        await ref.read(secureStorageProvider).setOnboardingSeen();
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'splash_screen:116 $e'); // best-effort; logged in debug builds only
      }
      if (!mounted) return;
    }
    // Mark the launch done BEFORE leaving: the router sends every page to the splash until it is.
    LaunchGate.splashDone = true;
    context.go(AppRoutes.home);
    // A notification or website link that launched the app waits for the splash; open it now, on top of Home.
    WidgetsBinding.instance.addPostFrameCallback((_) => LaunchGate.release());
  }

  @override
  Widget build(BuildContext context) {
    // Restart after logout: Home is already on its way (initState); show only a blank page meanwhile.
    if (_navigated) return const Scaffold(backgroundColor: Colors.white);
    final festival = _festival;
    if (festival != null) {
      return FestivalSplashView(
        splash: festival,
        minDuration: _minDisplay,
        beforeFinish: () => _prepared ??= _prepare(),
        onFinished: _finish,
        onFailed: () => setState(() => _festival = null),
      );
    }
    return SevoniqSplash(
      minDuration: _minDisplay,
      beforeFinish: () => _prepared ??= _prepare(),
      onFinished: _finish,
    );
  }
}
