import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/saved_data_refresh.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../../../core/utils/restart_widget.dart';
import '../../../../routing/app_router.dart';
import '../../../../shared/widgets/banner_media.dart';
import '../../../addresses/domain/address_notifier.dart';
import '../../../catalog/domain/catalog_providers.dart';
import '../../../coverage/domain/location_settle.dart';
import '../../../home/data/home_studio_repository.dart';
import '../../../home/data/homepage_repository.dart';
import '../widgets/sevoniq_splash.dart';

/// Screen 1: Splash Screen.
///
/// The FIRST thing a user sees on every cold start - AppRoutes.splash is the router's initialLocation (see
/// app_router.dart) so nothing else can render before it.
///
/// The picture is the SEVONIQ colour-flow animation ([SevoniqSplash]). This screen does the start-up work WHILE that
/// animation plays (so the wait overlaps instead of adding to it): it starts Home's data, then holds the splash, for a
/// bounded time, until Home's first data and the delivery location are ready. Then it opens Home.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  /// The animation always plays at least this long (its intro is built for 3.2 s).
  static const _minDisplay = Duration(milliseconds: 3200);

  /// Home's first data may hold the splash this much longer than the animation, never more.
  static const _dataWait = Duration(milliseconds: 3800);

  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    // A restart after logout / session expiry reopens straight on Home: no launch splash again.
    if (RestartWidget.skipSplashOnce) {
      RestartWidget.skipSplashOnce = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(AppRoutes.home);
      });
    }
  }

  /// Start-up work, run in parallel with the animation. Errors and time-outs are ignored: Home handles them itself.
  Future<void> _prepare() async {
    // Start just AFTER the first animation frames so reading storage and parsing JSON cannot make the opening stutter.
    await Future<void>.delayed(const Duration(milliseconds: 350));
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

    // Hold for the data the page Home opens on (Groceries) needs. Services keeps loading in the background.
    try {
      await Future.wait<Object?>([
        ref.read(homepageConfigProvider.future),
        ref.read(categoriesProvider.future),
        ref.read(homeStudioPageProvider('grocery_home').future),
      ]).timeout(_dataWait);
    } catch (_) {}
    // ... and for the delivery location, bounded so a slow GPS cannot keep the customer here.
    try {
      await ref.read(appLocationSettledProvider.future).timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (!mounted) return;
    // Warm the Home hero video(s): Groceries (the default mode) for at most 0.8 s, Services in the background.
    final cfg = ref.read(homepageConfigProvider).valueOrNull;
    final heroG = cfg?.heroVideoGroceries;
    final heroS = cfg?.heroVideoServices;
    if (heroS != null && heroS.mediaType == 'video') {
      BannerMedia.warmUp(heroS.imageUrl);
    }
    if (heroG != null && heroG.mediaType == 'video') {
      try {
        await BannerMedia.warmUp(heroG.imageUrl).timeout(const Duration(milliseconds: 800));
      } catch (_) {}
    }
  }

  Future<void> _finish() async {
    if (!mounted || _navigated) return;
    // First launch goes through onboarding's one-time flag; every launch after that goes straight to Home. The app
    // still supports guest browsing, so there is no login wall here.
    var seen = true;
    try {
      seen = await ref.read(secureStorageProvider).hasSeenOnboarding();
    } catch (_) {}
    if (!mounted || _navigated) return;
    _navigated = true;
    if (!seen) {
      try {
        await ref.read(secureStorageProvider).setOnboardingSeen();
      } catch (_) {}
      if (!mounted) return;
    }
    context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    // Restart after logout: Home is already on its way (initState); show only a blank page meanwhile.
    if (_navigated) return const Scaffold(backgroundColor: Colors.white);
    return SevoniqSplash(
      minDuration: _minDisplay,
      beforeFinish: _prepare,
      onFinished: _finish,
    );
  }
}
