import 'package:calservices_customer/shared/theme/app_colors.dart';
import 'l10n/app_localizations.dart';
import 'core/l10n/locale_controller.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/services/booking_notification_watcher.dart';
import 'core/services/customer_notification_watcher.dart';
import 'core/utils/app_logger.dart';
import 'core/services/update_cache_reset.dart';
import 'core/storage/app_cache.dart';
import 'core/splash/festival_splash_store.dart';
import 'core/utils/restart_widget.dart';
import 'features/auth/domain/auth_models.dart' show AuthAuthenticated, AuthLoading, AuthState, AuthUnauthenticated;
import 'features/auth/domain/auth_notifier.dart' show authProvider;
import 'core/analytics/analytics_manager.dart';
import 'core/analytics/performance_monitor.dart';
import 'core/foundation/crash_reporting.dart';
import 'core/foundation/error_reporter.dart';
import 'core/foundation/foundation_gate.dart';
import 'core/foundation/in_app_messaging.dart';
import 'core/push/launch_gate.dart';
import 'core/push/push_manager.dart';
import 'features/app_update/presentation/app_update_gate.dart';
import 'features/booking/presentation/widgets/cart_zone_guard.dart';
import 'features/home/data/home_studio_repository.dart' show homeStudioPageProvider;
import 'features/stores/data/stores_repository.dart' show storesProvider;
import 'routing/app_router.dart';
import 'shared/layout/responsive.dart';
import 'shared/theme/app_theme.dart';
import 'shared/widgets/connectivity_gate.dart';
import 'shared/widgets/motion.dart';

/// P0 DIAGNOSTIC INSTRUMENTATION — see docs/CalServices_Cart_Catalog_RootCause_Audit.md
///
/// The reported bug ("category list goes blank after adding a cart item, only
/// the AppBar renders") is consistent with a widget subtree throwing during
/// build and Flutter's *default* ErrorWidget swallowing the exception into a
/// blank/grey box in release builds (this only shows visible red error text
/// in debug mode, by default).
///
/// This override makes that failure VISIBLE instead of blank, in every build
/// mode, so the next reproduction tells us exactly what threw and where —
/// instead of guessing. It does not change app logic, does not catch/hide
/// anything that was previously working, and does not alter what data is
/// fetched or displayed when there is no error. It is intentionally loud:
/// once we have a real stack trace from the device we can fix the actual
/// throwing line and remove this (or leave it, since surfacing build errors
/// instead of blank boxes is strictly better than the framework default).
void _installDiagnosticErrorHandlers() {
  final defaultBuilder = ErrorWidget.builder;
  ErrorWidget.builder = (FlutterErrorDetails details) {
    AppLogger.d('[P0-CRASH]', 'Widget build threw: ${details.exceptionAsString()}');
    AppLogger.d('[P0-CRASH]', 'Library: ${details.library}, context: ${details.context}');
    if (kReleaseMode) {
      // Release: a friendly card (never a stack trace or a blank box). The error is queued and
      // reported to the server (ErrorReporter) when the connection allows.
      ErrorReporter.record(details.exception, screen: details.library ?? '');
      return const Material(
        color: Colors.white,
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded, size: 40, color: AppColors.primary),
                SizedBox(height: 10),
                Text('Something went wrong here',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                SizedBox(height: 6),
                Text('Please go back and try again. We have been notified.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Colors.black54)),
              ],
            ),
          ),
        ),
      );
    }
    return defaultBuilder(details);
  };

  FlutterError.onError = (FlutterErrorDetails details) {
    AppLogger.d('[P0-CRASH]', 'FlutterError: ${details.exceptionAsString()}');
    if (kDebugMode) {
      // Flutter prints only the FIRST of a burst of errors in full and then just "Another exception was thrown".
      // In debug, print every one in full (message, the widget that failed, stack) so a red box can be traced.
      FlutterError.dumpErrorToConsole(details, forceReport: true);
    } else {
      FlutterError.presentError(details);
    }
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    AppLogger.d('[P0-CRASH]', 'Uncaught async error: $error');
    ErrorReporter.record(error, level: 'fatal');
    return true; // handled: prevent OS process crash
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppCache.instance.start();
  // Coming back after Android closed the app in the background is the same visit, not a new launch.
  // At the same time, look for a festival splash already on the phone (a small local file, never the network).
  await Future.wait<void>([LaunchGate.detectRestore(), FestivalSplashStore.instance.loadForLaunch()]);
  // First start after an update: clear cached copies of server data (never the login, cart or address).
  await UpdateCacheReset.runIfUpdated();
  // Release builds must not write auth/API traces to the device log.
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  _installDiagnosticErrorHandlers();
  // Crash reporting (Firebase Crashlytics): wraps the handlers above, in the background, never blocks start-up.
  unawaited(CrashReporting.instance.initFromPlatform().catchError((e) {
    AppLogger.d('[P0-CRASH]', 'CrashReporting init error: $e');
  }));
  // Analytics + API performance (Firebase), also in the background; off in debug builds.
  unawaited(AnalyticsManager.instance.init().then((_) {
    AnalyticsManager.instance.track(AnalyticsEvents.appOpen);
  }).catchError((e) {
    AppLogger.d('[P0-CRASH]', 'Analytics init error: $e');
  }));
  unawaited(PerformanceMonitor.instance.init().catchError((e) {
    AppLogger.d('[P0-CRASH]', 'PerformanceMonitor init error: $e');
  }));
  // Firebase In-App Messaging (pop-ups created in Firebase Console), also in the background.
  unawaited(InAppMessagingManager.instance.init().catchError((e) {
    AppLogger.d('[P0-CRASH]', 'InAppMessaging init error: $e');
  }));

  // Phones stay portrait; tablets / foldables (shortest side >= 600dp) may
  // rotate. Layouts adapt via [AppResponsive] / [AdaptiveWidth].
  final firstView = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
  final isTabletDevice = firstView != null &&
      (firstView.physicalSize.shortestSide / firstView.devicePixelRatio) >=
          AppResponsive.tabletShortestSide;
  SystemChrome.setPreferredOrientations(isTabletDevice
      ? const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]
      : const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);

  // Set system UI overlay style
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(
    const RestartWidget(
      child: ProviderScope(
        child: CalServicesApp(),
      ),
    ),
  );
}

class CalServicesApp extends ConsumerWidget {
  const CalServicesApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    // The server ended a signed-in session: say so, and start from a clean slate as a guest.
    ref.listen<AuthState>(authProvider, (prev, next) {
      if (next is AuthUnauthenticated && next.sessionExpired) {
        RestartWidget.restartApp(context, skipSplash: true, notice: 'Your session has expired. Please sign in again.');
      }
      // Somebody signed in: pages and stores saved for a guest (or another account) may differ, so ask again.
      final before = prev is AuthAuthenticated ? prev.user.id : null;
      if (prev != null && prev is! AuthLoading && next is AuthAuthenticated && next.user.id != before) {
        unawaited(AppCache.instance.forgetAudience().then((_) {
          if (!context.mounted) return;
          ref.invalidate(homeStudioPageProvider);
          ref.invalidate(storesProvider);
        }));
      }
    });

    return MaterialApp.router(
      title: 'SevoNiq',
      locale: ref.watch(localeProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      scrollBehavior: const AppScrollBehavior(),
      routerConfig: router,
      // Mounted once, above every routed screen, so it keeps watching
      // booking status changes and posting real device notifications
      // (see BookingNotificationWatcher's doc comment) no matter which
      // screen the customer is currently on. ConnectivityGate wraps that in
      // turn so a dropped network connection overlays the branded "No
      // Internet" screen app-wide (see ConnectivityGate's doc comment)
      // instead of customers only discovering they're offline when an
      // individual screen's API call happens to fail.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Keep system text scaling usable on tablets without blowing up phone layouts.
        final scaled = MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler.clamp(
              minScaleFactor: 0.9,
              maxScaleFactor: 1.3,
            ),
          ),
          child: ConnectivityGate(
            child: FoundationGate(
              child: AppUpdateGate(
                child: PushGate(
                  child: BookingNotificationWatcher(
                    child: CustomerNotificationWatcher(
                      // Center + cap width on tablets so phone layouts don't stretch.
                      child: AdaptiveWidth(
                        child: CartZoneGuard(
                          child: child ?? const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return scaled;
      },
    );
  }
}
