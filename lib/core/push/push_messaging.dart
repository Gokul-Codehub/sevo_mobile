import '../../features/app_update/domain/store_info.dart';
import 'dart:async';

import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:firebase_messaging/firebase_messaging.dart';

import '../foundation/firebase_bootstrap.dart';
import '../services/notification_service.dart';
import '../utils/external_link.dart';

/// A push message reduced to plain Dart (the manager never sees Firebase types, so it is testable
/// and the rest of the app does not depend on the Firebase SDK).
class PushMessage {
  const PushMessage({this.title, this.body, this.data = const {}});
  final String? title;
  final String? body;
  final Map<String, String> data;

  String get type => data['type'] ?? '';
  /// Optional picture for the notification (server sends `image_url`). Only https links are used.
  String? get imageUrl {
    final u = (data['image_url'] ?? '').trim();
    return u.startsWith('https://') ? u : null;
  }

  /// `route` wins. Otherwise a product campaign can send just `product_slug` (optionally `type=product`).
  String? get route {
    final r = data['route'];
    if (r != null && r.trim().isNotEmpty) return r;
    final slug = (data['product_slug'] ?? '').trim();
    if (slug.isNotEmpty && RegExp(r'^[A-Za-z0-9_.~%-]+$').hasMatch(slug)) return '/products/$slug';
    return null;
  }
}

/// Seam over Firebase Cloud Messaging.
abstract class PushMessaging {
  /// Starts Firebase. False when Firebase is unavailable (no config, no Play services...): push is then off.
  Future<bool> initialize();
  Future<String?> getToken();
  Future<bool> notificationsAllowed();
  Stream<String> get tokenRefresh;
  Stream<PushMessage> get onForegroundMessage;
  Stream<PushMessage> get onMessageOpenedApp;
  Future<PushMessage?> initialMessage();
}

/// Runs in a background isolate when a message arrives while the app is closed. The system already
/// shows the notification (the server sends a notification block), so there is nothing to do here.
@pragma('vm:entry-point')
Future<void> sevoFirebaseBackgroundHandler(RemoteMessage message) async {
  // Live delivery / technician card: the server sends these as data-only messages (no notification block),
  // so the system shows nothing by itself and this handler posts or updates the sticky card.
  final data = {for (final e in message.data.entries) e.key: e.value?.toString() ?? ''};
  if (data['type'] == 'live_status') await applyLiveStatus(data);
  if (data['type'] == 'rich_campaign') await applyRichCampaign(data);
}

/// Shows a marketing push the server sent as data only (`type=rich_campaign`): title, a multi-line body (one offer per
/// line), an optional banner `image_url` (https) and a `route`. Built here so the whole text and the banner are shown
/// together, like the big grocery apps. `event_key` stops the same campaign showing twice.
/// The tap handler needs to know which campaign message was tapped (to count opens): ids ride along after the route,
/// separated by \u0001. Test sends (recipient 0) are not counted.
String? _withCampaignIds(String route, Map<String, String> data) {
  final c = int.tryParse(data['campaign_id'] ?? '') ?? 0;
  final r = int.tryParse(data['recipient_id'] ?? '') ?? 0;
  if (c <= 0 || r <= 0) return route.isEmpty ? null : route;
  return '$route\u0001$c\u0001$r';
}

Future<void> applyRichCampaign(Map<String, String> data) async {
  final title = (data['title'] ?? '').trim();
  if (title.isEmpty) return;
  final image = (data['image_url'] ?? '').trim();
  final route = (data['route'] ?? '').trim();
  final key = (data['event_key'] ?? '').trim();
  await NotificationService.instance.show(
    title: title,
    body: data['body'] ?? '',
    routePayload: _withCampaignIds((route.startsWith('/') || isExternalLink(route)) ? route : '', data),
    dedupeKey: key.isEmpty ? null : key,
    imageUrl: image.startsWith('https://') ? image : null,
  );
}

/// Posts, updates or removes the always-on tracking card from a `live_status` push.
/// Data keys: `live_id` (unique number per order/booking), `action` (`update` | `cancel`), `title`, `body`, `route`.
/// Used both by the background handler and by the foreground path.
Future<void> applyLiveStatus(Map<String, String> data) async {
  final id = int.tryParse(data['live_id'] ?? '');
  if (id == null) return;
  final service = NotificationService.instance;
  if (data['action'] == 'cancel') {
    await service.cancelLive(id);
    return;
  }
  final title = (data['title'] ?? '').trim();
  if (title.isEmpty) return;
  final route = (data['route'] ?? '').trim();
  await service.showLive(
    bookingId: id,
    title: title,
    body: data['body'] ?? '',
    routePayload: route.startsWith('/') ? route : null,
    fromServer: true,
  );
}

PushMessage _convert(RemoteMessage m) => PushMessage(
      title: m.notification?.title,
      body: m.notification?.body,
      data: {for (final e in m.data.entries) e.key: e.value?.toString() ?? ''},
    );

class FirebasePushMessaging implements PushMessaging {
  const FirebasePushMessaging();

  @override
  Future<bool> initialize() async {
    try {
      if (!await FirebaseBootstrap.ensure() || Firebase.apps.isEmpty) return false;
      FirebaseMessaging.onBackgroundMessage(sevoFirebaseBackgroundHandler);
      if (StoreInfo.isIos) {
        // iOS: let the system banner show while the app is open (Android shows a local notification instead).
        await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> getToken() async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> notificationsAllowed() async {
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<String> get tokenRefresh => FirebaseMessaging.instance.onTokenRefresh;

  @override
  Stream<PushMessage> get onForegroundMessage => FirebaseMessaging.onMessage.map(_convert);

  @override
  Stream<PushMessage> get onMessageOpenedApp => FirebaseMessaging.onMessageOpenedApp.map(_convert);

  @override
  Future<PushMessage?> initialMessage() async {
    try {
      final m = await FirebaseMessaging.instance.getInitialMessage();
      return m == null ? null : _convert(m);
    } catch (_) {
      return null;
    }
  }
}
