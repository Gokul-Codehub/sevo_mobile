import 'dart:async';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../routing/app_router.dart' show rootNavigatorKey;
import '../push/launch_gate.dart';
import '../push/offer_push.dart';
import '../utils/app_logger.dart';
import '../utils/external_link.dart';

/// A notification button that works without opening the app: "Next" of the product carousel. Runs in the background.
@pragma('vm:entry-point')
Future<void> sevoNotificationAction(NotificationResponse response) async {
  if (response.actionId != OfferPush.nextAction) return;
  final offer = OfferPush.fromPayload(response.payload);
  if (offer == null) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await NotificationService.instance.showOffer(offer.next(), again: true);
}

/// Posts real notifications to the device's system notification center
/// (Android status bar / notification shade, iOS Notification Center) for
/// booking lifecycle events — "Booking Placed", "Booking Confirmed",
/// "Technician Assigned", "Service Completed", etc.
///
/// ── What this is ────────────────────────────────────────────────────────
/// These are LOCAL notifications: triggered entirely from code already
/// running inside this app (immediately on a successful booking-create —
/// see BookingActionController.createBooking — and by periodically
/// re-checking booking statuses while the app is open — see
/// BookingNotificationWatcher). They use the real OS notification API
/// (`flutter_local_notifications`), so they look, sound, and behave
/// exactly like a push notification and appear in the same notification
/// center/tray. They work while the app is in the foreground or
/// backgrounded (but not force-killed).
///
/// ── What this is NOT ────────────────────────────────────────────────────
/// This is not server-sent push (FCM/APNs). It cannot wake the app up or
/// deliver anything once the app process has been fully killed or the
/// device rebooted — there is nothing listening on the device at that
/// point. True always-on push (the "Swiggy/Zomato" experience) needs:
///   1. A device-token registry on the backend (register/unregister an
///      FCM/APNs token per signed-in customer).
///   2. A dispatch hook wired into the booking state machine
///      (backend/service_requests/state_machine.py's apply_transition)
///      that sends a push on every real status change.
///   3. A Firebase project (google-services.json) and, for iOS, an APNs
///      key — both of which only the project owner can create.
/// None of that exists in this backend yet (confirmed: no device-token
/// model, no FCM/APNs integration anywhere in accounts/service_requests).
/// See docs/PUSH_NOTIFICATIONS_BACKEND_SPEC.md for the exact spec to hand
/// to backend engineering when that work is picked up — this local
/// implementation would keep working unchanged alongside it.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  int _nextId = 0;

  /// Event keys already shown on this device, so the same event (a push AND the 45-second inbox poll) never alerts twice.
  final List<String> _recentKeys = [];

  /// True the first time [key] is seen; remembers the last 100.
  bool claim(String? key) {
    if (key == null || key.isEmpty) return true;
    if (_recentKeys.contains(key)) return false;
    _recentKeys.add(key);
    if (_recentKeys.length > 100) _recentKeys.removeAt(0);
    return true;
  }

  static const _channelId = 'booking_updates';
  static const _channelName = 'Booking Updates';
  static const _channelDescription =
      'Booking confirmations, technician assignment, and service status updates';

  Future<void> initialize() async {
    if (_initialized) return;
    // Guard against re-entrant initialize() calls firing concurrently
    // (e.g. the app-root watcher and an early notification both calling
    // it before the first one finishes).
    _initialized = true;

    const androidSettings =
        AndroidInitializationSettings('ic_stat_sevo');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    try {
      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationTapped,
        onDidReceiveBackgroundNotificationResponse: sevoNotificationAction,
      );

      const androidChannel = AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      );
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.createNotificationChannel(androidChannel);
      // Default channel for pushes that name no channel (e.g. Firebase Console campaigns). Without it Android
      // uses its own low-key fallback channel and the notification never pops up at the top of the screen.
      await androidImpl?.createNotificationChannel(const AndroidNotificationChannel(
        'sevo_default',
        'SevoNiq notifications',
        description: 'Offers, news and updates from SevoNiq',
        importance: Importance.high,
      ));
      // Channel named by the server's app-update pushes (FCM falls back to a default channel without it).
      await androidImpl?.createNotificationChannel(const AndroidNotificationChannel(
        'sevo_updates',
        'App updates',
        description: 'Reminders when a new version of SevoNiq is available',
        importance: Importance.defaultImportance,
      ));
      // One channel per kind of notification (matches the channel ids the server sends), so each can be muted alone.
      for (final c in const [
        ('payments', 'Payments & refunds', 'Payment receipts and refund progress', Importance.high),
        ('support_updates', 'Support', 'Replies to your support requests', Importance.high),
        ('promotions', 'Offers & promotions', 'Coupons and deals (only if you opted in)', Importance.low),
      ]) {
        await androidImpl?.createNotificationChannel(
          AndroidNotificationChannel(c.$1, c.$2, description: c.$3, importance: c.$4),
        );
      }
      // Offers that pop up at the top of the screen. The older "promotions" channel is silent and Android never lets an app
      // make a channel louder, so this is a new one. A customer who blocked the old one keeps offers blocked here too.
      final channels = await androidImpl?.getNotificationChannels() ?? const <AndroidNotificationChannel>[];
      final blocked = channels.any((c) => c.id == 'promotions' && c.importance == Importance.none);
      await androidImpl?.createNotificationChannel(AndroidNotificationChannel(
        offersChannelId,
        'Offers and deals',
        description: 'Coupons and deals (only if you want offers)',
        importance: blocked ? Importance.none : Importance.high,
      ));
      // Quiet channel for the always-on "your order is on the way" card: it is updated in place (no repeat sound).
      await androidImpl?.createNotificationChannel(const AndroidNotificationChannel(
        _liveChannelId,
        'Live delivery',
        description: 'Shows your order or booking on the lock screen until it is delivered',
        importance: Importance.defaultImportance,
        playSound: false,
        enableVibration: false,
      ));
      // The Android 13+ permission prompt is NOT shown here any more: at launch it stacked on top of the location
      // prompt, and for a guest it asks for something that does nothing yet. See [requestPermission], called once
      // the customer signs in (the way the big delivery apps do it).
    } catch (e) {
      debugPrint('[NotificationService] Failed to initialize notifications plugin: $e');
    }
  }

  /// Asks for the Android 13+ (API 33) notification permission, which is required before any notification can be
  /// shown; a no-op on older Android and when already granted. Call it at a moment the customer can see the point of
  /// it, for example right after signing in. iOS asks through DarwinInitializationSettings.
  Future<void> requestPermission() async {
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('[NotificationService] Notification permission request failed: $e');
    }
  }

  /// Set by CustomerNotificationWatcher: opens a web link carried by an inbox
  /// notification (payload `web:<claimExpiryMillis>|<web path>`).
  void Function(String webPath, DateTime? claimExpiresAt)? webLinkHandler;

  /// The server names this channel in offers to apps that have it (admin page: "Pop-up offers channel from Android build").
  static const offersChannelId = 'offers_popup';

  /// Set by the push manager: opens an offer, or does what its button says ([actionId] is null for a normal tap).
  static void Function(OfferPush offer, String? actionId)? get onOffer => _onOffer;
  static void Function(OfferPush offer, String? actionId)? _onOffer;
  static (OfferPush, String?)? _earlyOffer; // tapped before the app was ready
  static set onOffer(void Function(OfferPush offer, String? actionId)? handler) {
    _onOffer = handler;
    final early = _earlyOffer;
    if (handler == null || early == null) return;
    _earlyOffer = null;
    handler(early.$1, early.$2);
  }

  bool _launchTapHandled = false;

  /// The app was closed and the customer opened it by tapping a notification the app itself had posted. Android then only
  /// tells us when asked, so without this the tap would just open Home. Call once, after the handlers are set.
  Future<void> handleLaunchTap() async {
    if (_launchTapHandled || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _launchTapHandled = true;
    // Android bringing the app back after closing it in the background repeats the old tap: not a new one.
    if (LaunchGate.wasRestored) return;
    try {
      if (!_initialized) await initialize();
      final details = await _plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp == true && response != null) _onNotificationTapped(response);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'notification_service launch tap $e');
    }
  }

  /// Set by the push manager: counts a campaign tap on the server (campaign id, recipient id).
  static void Function(String campaignId, String recipientId)? onCampaignOpened;

  void _onNotificationTapped(NotificationResponse response) {
    final offer = OfferPush.fromPayload(response.payload);
    if (offer != null) {
      final handler = _onOffer;
      if (handler == null) {
        _earlyOffer = (offer, response.actionId);
      } else {
        handler(offer, response.actionId);
      }
      return;
    }
    var route = response.payload?.replaceAll(_srvMark, '');
    if (route == null || route.isEmpty) return;
    final parts = route.split('\u0001'); // route, then campaign id and recipient id when it came from a campaign
    if (parts.length == 3) {
      route = parts[0];
      onCampaignOpened?.call(parts[1], parts[2]);
      if (route.isEmpty) return;
    }
    if (isExternalLink(route)) {
      // A campaign that points outside the app (website, Play Store, App Store).
      unawaited(openExternalLink(route));
      return;
    }
    if (route.startsWith('web:')) {
      final rest = route.substring(4);
      final bar = rest.indexOf('|');
      if (bar > 0) {
        final ms = int.tryParse(rest.substring(0, bar)) ?? 0;
        webLinkHandler?.call(
          rest.substring(bar + 1),
          ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null,
        );
      }
      return;
    }
    void open(String r) {
      final context = rootNavigatorKey.currentContext;
      if (context == null) return;
      GoRouter.of(context).push(r);
    }

    if (LaunchGate.hold(route, open)) return;
    open(route);
  }

  // ── Always-on delivery card (Blinkit / Swiggy style) ─────────────────────────
  static const _liveChannelId = 'live_delivery';
  static const _liveIdBase = 900000;
  /// Grocery orders use ids from here up (the server computes the same number from the order number), so an order
  /// and a service booking never share one notification slot.
  static const _liveOrderBase = 100000000;
  static const _liveSummaryId = 899999;
  static const _liveGroup = 'sevo_live_tracking';
  /// Added to the payload of a card the SERVER posted (see applyLiveStatus), so the app's own local updates do not
  /// overwrite the server's text (distance, stage) with a plainer one.
  static const _srvMark = '\u0002srv';

  /// Notification id used for the live card with [id]: a booking id, or [liveIdForOrderNumber] for a grocery order.
  static int liveIdFor(int id) => id >= _liveOrderBase ? id : _liveIdBase + (id % 90000);

  /// Live-card id of grocery order [orderNumber] - the same number the server sends as `live_id`
  /// (100000000 + the order's digits).
  static int liveIdForOrderNumber(String orderNumber) {
    final digits = RegExp(r'\d+').allMatches(orderNumber).map((m) => m.group(0)!).toList();
    final n = digits.isNotEmpty ? (int.tryParse(digits.last) ?? 0) : (orderNumber.hashCode & 0x7fffffff);
    return _liveOrderBase + n % 90000000;
  }

  static bool _isLiveId(int id) =>
      (id >= _liveIdBase && id < _liveIdBase + 90000) || (id >= _liveOrderBase && id < _liveOrderBase + 90000000);

  /// True when the card for [id] on screen was posted by the server's tracking push.
  Future<bool> _serverCardActive(int id) async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final shown = await android?.getActiveNotifications() ?? const <ActiveNotification>[];
      final slot = liveIdFor(id);
      return shown.any((n) => n.id == slot && (n.payload ?? '').endsWith(_srvMark));
    } catch (_) {
      return false;
    }
  }

  /// With two or more live cards, shows one summary ("2 on the way") above them; with fewer, removes it.
  Future<void> _syncLiveSummary() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return;
      final cards = (await android.getActiveNotifications()).where((n) => n.id != null && _isLiveId(n.id!)).toList();
      if (cards.length < 2) {
        await _plugin.cancel(_liveSummaryId);
        return;
      }
      await _plugin.show(
        _liveSummaryId,
        '${cards.length} orders and bookings in progress',
        'Tap a card to track it',
        NotificationDetails(
          android: AndroidNotificationDetails(
            _liveChannelId,
            'Live delivery',
            channelDescription: 'Shows your order or booking on the lock screen until it is delivered',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            groupKey: _liveGroup,
            setAsGroupSummary: true,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: false,
            playSound: false,
            enableVibration: false,
            styleInformation: InboxStyleInformation(
              [for (final c in cards) (c.title ?? '').trim()].where((t) => t.isNotEmpty).toList(),
              contentTitle: '${cards.length} orders and bookings in progress',
              summaryText: 'Tap a card to track it',
            ),
          ),
        ),
        payload: '/bookings',
      );
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'notification_service live summary $e');
    }
  }

  final Map<int, String> _liveSig = {};

  /// Shows or updates the sticky card for a booking on its way. Same id every time, so it is replaced in place:
  /// it cannot be swiped away (on Android 13 and older) and makes no sound after the first time, until
  /// [cancelLive] removes it when the order is delivered, cancelled or finished.
  ///
  /// [fromServer] is true for a card built from the server's tracking push (it has the live distance and the real
  /// stage). The app's own local updates then leave that card alone instead of overwriting it with plainer text.
  Future<void> showLive({
    required int bookingId,
    required String title,
    required String body,
    String? routePayload,
    bool fromServer = false,
  }) async {
    final sig = '$title|$body';
    if (_liveSig[bookingId] == sig) return; // unchanged: do not re-post every few seconds
    if (!_initialized) await initialize();
    if (!fromServer && await _serverCardActive(bookingId)) return;
    _liveSig[bookingId] = sig;
    try {
      await _plugin.show(
        liveIdFor(bookingId),
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _liveChannelId,
            'Live delivery',
            channelDescription: 'Shows your order or booking on the lock screen until it is delivered',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: false,
            playSound: false,
            enableVibration: false,
            groupKey: _liveGroup,
            // Safety net: if the "finished" message never reaches this phone, the card still goes away. Every
            // update restarts this timer.
            timeoutAfter: const Duration(hours: 4).inMilliseconds,
            category: AndroidNotificationCategory.progress,
            visibility: NotificationVisibility.public,
            styleInformation: BigTextStyleInformation(body),
          ),
          iOS: const DarwinNotificationDetails(presentSound: false, presentBadge: false),
        ),
        payload: routePayload == null ? null : (fromServer ? '$routePayload$_srvMark' : routePayload),
      );
      await _syncLiveSummary();
    } catch (e) {
      debugPrint('[NotificationService] Failed to show live card: $e');
    }
  }

  Future<void> cancelLive(int bookingId) async {
    _liveSig.remove(bookingId);
    try {
      await _plugin.cancel(liveIdFor(bookingId));
      await _syncLiveSummary();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'notification_service:246 $e'); // best-effort; logged in debug builds only
    }
  }

  /// Removes live cards left behind by an earlier run of the app (it was closed while a delivery was on its way)
  /// for bookings that are not in [activeBookingIds] any more.
  Future<void> pruneLive(Set<int> activeBookingIds) async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final shown = await android?.getActiveNotifications() ?? const <ActiveNotification>[];
      final keep = activeBookingIds.map(liveIdFor).toSet();
      for (final n in shown) {
        final id = n.id;
        // Cards the server posted are removed by the server's own "finished" message (or time out), so they stay.
        if (id != null && _isLiveId(id) && !keep.contains(id) && !(n.payload ?? '').endsWith(_srvMark)) {
          await _plugin.cancel(id);
        }
      }
      await _syncLiveSummary();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'notification_service:262 $e'); // best-effort; logged in debug builds only
    }
  }

  /// Shows one notification. [routePayload], if given, is the in-app route
  /// (e.g. `/bookings/123`) pushed when the customer taps the
  /// notification.
  Future<void> show({
    required String title,
    required String body,
    String? routePayload,
    String? dedupeKey,
    String? imageUrl,
  }) async {
    if (!claim(dedupeKey)) return; // already alerted for this event
    if (!_initialized) await initialize();
    final picture = imageUrl == null ? null : await _downloadPicture(imageUrl);
    try {
      await _plugin.show(
        _nextId++,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: picture == null
                ? null
                : BigPictureStyleInformation(
                    FilePathAndroidBitmap(picture),
                    contentTitle: title,
                    summaryText: body,
                    hideExpandedLargeIcon: true,
                  ),
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: routePayload,
      );
    } catch (e) {
      debugPrint('[NotificationService] Failed to show notification: $e');
    }
  }

  /// Shows an offer the server sent as data: the whole text, picture, buttons, countdown and carousel. [again] is the same
  /// offer with its next picture: it replaces the card without a sound.
  Future<void> showOffer(OfferPush offer, {bool again = false}) async {
    final now = DateTime.now();
    if (offer.ended(now)) return;
    if (!again && !offer.isTest && !claim(offer.eventKey)) return;
    if (!_initialized) await initialize();
    final url = offer.imageUrl;
    final picture = url == null ? null : await _downloadPicture(url);
    final ends = offer.endsAt;
    final slides = offer.slides.length;
    final buttons = offer.buttons;
    try {
      await _plugin.show(
        offer.notificationId,
        offer.title,
        offer.caption,
        NotificationDetails(
          android: AndroidNotificationDetails(
            offer.isNotice ? 'sevo_default' : offersChannelId,
            offer.isNotice ? 'SevoNiq notifications' : 'Offers and deals',
            importance: Importance.high,
            priority: Priority.high,
            onlyAlertOnce: again,
            when: offer.showCountdown ? ends!.millisecondsSinceEpoch : null,
            usesChronometer: offer.showCountdown,
            chronometerCountDown: offer.showCountdown,
            timeoutAfter: ends?.difference(now).inMilliseconds, // gone by itself when the sale is over
            category: AndroidNotificationCategory.promo,
            styleInformation: picture == null
                ? BigTextStyleInformation(offer.caption, contentTitle: offer.title)
                : BigPictureStyleInformation(
                    FilePathAndroidBitmap(picture),
                    contentTitle: offer.title,
                    summaryText: offer.caption,
                    hideExpandedLargeIcon: true,
                  ),
            actions: [
              if (slides > 1)
                AndroidNotificationAction(OfferPush.nextAction, 'Next (${offer.slide % slides + 1}/$slides)', cancelNotification: false),
              for (var i = 0; i < buttons.length; i++) AndroidNotificationAction('b$i', buttons[i].label, showsUserInterface: true),
            ],
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: offer.payload,
      );
    } catch (e) {
      debugPrint('[NotificationService] Failed to show offer: $e');
    }
  }

  /// Downloads a notification picture (https only, 4 s limit, 600 KB cap) to a temp file. Returns null on any
  /// problem, in which case the notification is shown without a picture.
  Future<String?> _downloadPicture(String url) async {
    try {
      if (!url.startsWith('https://')) return null;
      final res = await Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4),
        responseType: ResponseType.bytes,
      )).get<List<int>>(url);
      final bytes = res.data;
      if (bytes == null || bytes.isEmpty || bytes.length > 600 * 1024) return null;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/push_${url.hashCode.abs()}.jpg');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (e) {
      debugPrint('[NotificationService] Picture download failed: $e');
      return null;
    }
  }
}
