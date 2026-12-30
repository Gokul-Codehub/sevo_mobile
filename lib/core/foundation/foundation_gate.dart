import '../app_icon/app_icon_manager.dart';
import '../app_icon/app_icon_schedule.dart';
import '../l10n/locale_controller.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';

import '../../shared/theme/app_colors.dart';
import '../splash/festival_splash.dart';
import '../splash/festival_splash_store.dart';
import '../../routing/app_router.dart' show appRouterProvider, rootNavigatorKey;
import '../../shared/utils/app_toast.dart';
import '../network/network_state.dart';
import '../network/session_interceptors.dart';
import '../network/api_client.dart' show ApiClient, apiClientProvider;
import '../storage/app_cache.dart';
import '../analytics/analytics_manager.dart';
import 'announcement_host.dart';
import 'crash_reporting.dart';
import 'foundation_controller.dart';
import 'in_app_messaging.dart';
import 'foundation_models.dart' show FoundationConfig, MaintenanceInfo;
import 'foundation_models.dart';
import '../utils/app_logger.dart';

/// Mounted above the routed app (main.dart). Loads the server config at start (cache first,
/// never waiting on the network), refreshes on resume, and covers the app with
/// [MaintenanceScreen] only while the server explicitly says maintenance is on.
class FoundationGate extends ConsumerStatefulWidget {
  const FoundationGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<FoundationGate> createState() => _FoundationGateState();
}

class _FoundationGateState extends ConsumerState<FoundationGate> with WidgetsBindingObserver {
  Listenable? _routerDelegate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SessionNotice.message.addListener(_showSessionNotice);
    AppIconManager.instance.navigatorKey = rootNavigatorKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(foundationControllerProvider.notifier).start());
      // Decode the maintenance animation in the background now so it is already cached if that screen is ever shown.
      unawaited(AssetLottie('assets/animations/maintenance_update.json').load().then<void>((_) {}, onError: (Object _) {}));
      _watchRouteForInAppMessages();
    });
  }

  /// Firebase In-App Messaging is held back on payment, checkout, sign-in and tracking screens.
  void _watchRouteForInAppMessages() {
    try {
      final delegate = ref.read(appRouterProvider).routerDelegate;
      _routerDelegate = delegate;
      delegate.addListener(_onRouteChanged);
      _onRouteChanged();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'foundation_gate:57 $e'); // best-effort; logged in debug builds only
    }
  }

  void _onRouteChanged() {
    try {
      final dynamic config = ref.read(appRouterProvider).routerDelegate.currentConfiguration;
      final dynamic last = config.last;
      // A screen opened with push() keeps its own location inside an "imperative" match.
      final dynamic list = last.runtimeType.toString().contains('Imperative') ? last.matches : config;
      final path = (list.uri as Uri).path;
      InAppMessagingManager.instance.setLocation(path);
      AppIconManager.instance.setLocation(path);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'foundation_gate:67 $e'); // best-effort; logged in debug builds only
    }
  }

  @override
  void dispose() {
    _routerDelegate?.removeListener(_onRouteChanged);
    SessionNotice.message.removeListener(_showSessionNotice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _showSessionNotice() {
    final text = SessionNotice.message.value;
    if (text == null) return;
    SessionNotice.message.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = rootNavigatorKey.currentContext;
      if (mounted && context != null) AppToast.show(context, text, type: AppToastType.error);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) {
      unawaited(ref.read(foundationControllerProvider.notifier).refresh(FoundationRefresh.resume));
      unawaited(AppIconManager.instance.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    // Remote switch: crash_reporting_enabled (consent / emergency off) without a release.
    ref.listen<bool>(
      foundationControllerProvider.select((s) => s.config.boolSetting('crash_reporting_enabled')),
      (previous, next) => CrashReporting.instance.setRemoteEnabled(next),
    );
    // Remote settings that change app behaviour: network timeouts.
    ref.listen<FoundationConfig>(remoteConfigProvider, (previous, next) {
      try {
        ref.read(apiClientProvider).applyTimeouts(
              connectSeconds: next.intSetting('api_connect_timeout_s'),
              receiveSeconds: next.intSetting('api_receive_timeout_s'),
              uploadSeconds: next.intSetting('api_upload_timeout_s'),
            );
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'foundation_gate:110 $e'); // best-effort; logged in debug builds only
      }
      AppCache.instance.setAdminMemory(next.intSetting('image_memory_mb'));
      unawaited(AppCache.instance.applyAdminVersion(next.intSetting('cache_version')).then((cleared) {
        if (cleared) ApiClient.bypassSaved(const Duration(seconds: 10));
      }));
    });
    ref.listen<bool>(
      foundationControllerProvider.select((s) => s.config.boolSetting('analytics_enabled')),
      (previous, next) => AnalyticsManager.instance.setRemoteEnabled(next),
    );
    // Festival app icon on the phone's home screen, on the dates set in the admin portal.
    ref.listen<List<AppIconSchedule>?>(
      foundationControllerProvider.select((s) => s.config.appIcons),
      (previous, next) => unawaited(AppIconManager.instance.setSchedules(next)),
    );
    // Festival splash screens: downloaded now, shown from the next start.
    ref.listen<List<FestivalSplash>?>(
      foundationControllerProvider.select((s) => s.config.splashes),
      (previous, next) => unawaited(FestivalSplashStore.instance.sync(next)),
    );
    // Remote switch for Firebase In-App Messaging (pop-ups made in Firebase Console).
    ref.listen<bool>(
      foundationControllerProvider.select((s) => s.config.boolSetting('in_app_messaging_enabled', fallback: true)),
      (previous, next) => InAppMessagingManager.instance.setRemoteEnabled(next),
    );
    final blocked = ref.watch(foundationControllerProvider.select((s) => s.maintenanceBlocksApp));
    final info = ref.watch(foundationControllerProvider.select((s) => s.config.maintenance));
    // Only the top banner takes space at the top; modal and info announcements are drawn over the app.
    final hasAnnouncement = ref.watch(announcementsOfKindProvider('banner').select((l) => l.isNotEmpty));
    // Not at the first failed check: a slow server is covered by the screens' loaders; only a sustained outage warns.
    final unreachable = ref.watch(serverBannerVisibleProvider) && !ref.watch(fullScreenLoaderActiveProvider);
    final hasBanner = hasAnnouncement || unreachable;
    return PopScope(
      canPop: !blocked,
      child: Stack(
        children: [
          Column(
            children: [
              const AnnouncementBanner(),
              if (unreachable) ServerUnreachableBanner(withSafeArea: !hasAnnouncement),
              Expanded(
                // The banner already covers the status bar, so the app below must not add it again.
                child: hasBanner ? MediaQuery.removePadding(context: context, removeTop: true, child: widget.child) : widget.child,
              ),
            ],
          ),
          const AnnouncementInfoCard(),
          const AnnouncementModal(),
          if (blocked) Positioned.fill(child: MaintenanceScreen(info: info)),
        ],
      ),
    );
  }
}

class MaintenanceScreen extends ConsumerStatefulWidget {
  const MaintenanceScreen({super.key, required this.info});
  final MaintenanceInfo info;

  @override
  ConsumerState<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends ConsumerState<MaintenanceScreen> {
  Timer? _tick;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.info.eta != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String? _countdown(BuildContext context) {
    final eta = widget.info.eta;
    if (eta == null) return null;
    final left = eta.difference(DateTime.now());
    if (left.isNegative) return context.l10n.maintenanceAnyMoment;
    final h = left.inHours, m = left.inMinutes.remainder(60), s = left.inSeconds.remainder(60);
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await ref.read(foundationControllerProvider.notifier).refresh(FoundationRefresh.manual);
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final countdown = _countdown(context);
    final l = context.l10n;
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 240,
                  height: 235,
                  child: Lottie.asset(
                    'assets/animations/maintenance_update.json',
                    fit: BoxFit.contain,
                    repeat: true,
                    // The animation is an image sequence: if it ever fails to load, fall back to the plain icon.
                    errorBuilder: (_, __, ___) => const Icon(Icons.build_circle_outlined, size: 72, color: AppColors.navy),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  info.title.isEmpty ? l.maintenanceTitleDefault : info.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.navy),
                ),
                const SizedBox(height: 10),
                Text(
                  info.message.isEmpty ? l.maintenanceMessageDefault : info.message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, height: 1.4, color: Colors.black54),
                ),
                if (countdown != null) ...[
                  const SizedBox(height: 18),
                  Text(l.maintenanceBackIn, style: TextStyle(fontSize: 12, color: Colors.black45)),
                  Text(countdown, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.navy)),
                ],
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _retrying ? null : _retry,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.navy, minimumSize: const Size.fromHeight(48)),
                    child: Text(_retrying ? l.maintenanceChecking : l.tryAgain),
                  ),
                ),
                const SizedBox(height: 10),
                Text(l.maintenanceAutoCheck, style: TextStyle(fontSize: 12, color: Colors.black45)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Slim bar shown when the phone is online but SEVO's server cannot be reached. The app stays usable.
class ServerUnreachableBanner extends StatelessWidget {
  const ServerUnreachableBanner({super.key, this.withSafeArea = true});
  final bool withSafeArea;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 16, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
            child: Text(context.l10n.serverUnreachable, style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    return Material(
      color: AppColors.swatchB26A00,
      child: withSafeArea ? SafeArea(bottom: false, child: row) : row,
    );
  }
}
