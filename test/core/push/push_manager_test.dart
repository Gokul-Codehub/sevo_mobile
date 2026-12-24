import 'dart:async';

import 'package:calservices_customer/core/push/device_facts.dart';
import 'package:calservices_customer/core/push/push_manager.dart';
import 'package:calservices_customer/core/push/push_messaging.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/app_update/fakes.dart' show FakeInstalledReader, installedApp;

class FakeMessaging implements PushMessaging {
  bool ok = true;
  String? token = 'tok-1';
  bool allowed = true;
  PushMessage? initial;
  final refresh = StreamController<String>.broadcast();
  final foreground = StreamController<PushMessage>.broadcast();
  final opened = StreamController<PushMessage>.broadcast();

  @override
  Future<bool> initialize() async => ok;
  @override
  Future<String?> getToken() async => token;
  @override
  Future<bool> notificationsAllowed() async => allowed;
  @override
  Stream<String> get tokenRefresh => refresh.stream;
  @override
  Stream<PushMessage> get onForegroundMessage => foreground.stream;
  @override
  Stream<PushMessage> get onMessageOpenedApp => opened.stream;
  @override
  Future<PushMessage?> initialMessage() async => initial;
}

class FakeRepo extends PushRepository {
  FakeRepo() : super(api: null);
  final List<Map<String, Object?>> registered = [];
  final List<DeviceFacts> factsSeen = [];
  int detached = 0;
  @override
  Future<bool> register({
    required String? token,
    required bool notificationsEnabled,
    required String version,
    required int build,
    DeviceFacts facts = const DeviceFacts(),
  }) async {
    factsSeen.add(facts);
    registered.add({'token': token, 'enabled': notificationsEnabled, 'version': version, 'build': build});
    return true;
  }

  @override
  Future<bool> detachUser() async {
    detached++;
    return true;
  }
}

void main() {
  late FakeMessaging messaging;
  late FakeRepo repo;
  late int updateChecks;
  late List<String> navigated;
  late List<List<String?>> shown;
  late List<String?> shownKeys;
  late int inboxRefreshes;
  late int forcedLogouts;
  late PushManager manager;

  PushManager make() => PushManager(
        messaging: messaging,
        repository: repo,
        installedReader: FakeInstalledReader(installedApp(10)),
        onAppUpdate: () => updateChecks++,
        onNavigate: navigated.add,
        showLocal: (t, b, r, k) async {
          shown.add([t, b, r]);
          shownKeys.add(k);
        },
        onInboxChanged: () => inboxRefreshes++,
        deviceFacts: _Facts(),
        onForceLogout: () => forcedLogouts++,
      );

  setUp(() {
    messaging = FakeMessaging();
    repo = FakeRepo();
    updateChecks = 0;
    navigated = [];
    shown = [];
    shownKeys = [];
    inboxRefreshes = 0;
    forcedLogouts = 0;
    manager = make();
  });

  tearDown(() => manager.dispose());

  Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 10));

  test('Firebase unavailable: push is off, but the device is still listed (no token, not allowed)', () async {
    messaging.ok = false;
    await manager.start();
    expect(manager.available, isFalse);
    expect(repo.registered.single, {'token': null, 'enabled': false, 'version': '1.0.9', 'build': 10});
    await manager.onSignedIn();
    await manager.onSignedOut();
    expect(repo.detached, 1);
  });

  test('the device name and OS are sent so admins can recognise the phone', () async {
    await manager.start();
    expect(repo.factsSeen.single.model, 'Samsung SM-A546E');
    expect(repo.factsSeen.single.osVersion, 'Android 14');
  });

  test('registers the token with version, build and permission state', () async {
    await manager.start();
    expect(repo.registered.single, {'token': 'tok-1', 'enabled': true, 'version': '1.0.9', 'build': 10});
  });

  test('permission denied is reported, not hidden', () async {
    messaging.allowed = false;
    await manager.start();
    expect(repo.registered.single['enabled'], isFalse);
  });

  test('a refreshed token is registered again', () async {
    await manager.start();
    messaging.token = 'tok-2';
    messaging.refresh.add('tok-2');
    await pump();
    expect(repo.registered.last['token'], 'tok-2');
    expect(repo.registered, hasLength(2));
  });

  test('sign-in re-registers; sign-out detaches the user', () async {
    await manager.start();
    await manager.onSignedIn();
    expect(repo.registered, hasLength(2));
    await manager.onSignedOut();
    expect(repo.detached, 1);
  });

  test('foreground APP_UPDATE triggers an update check and no duplicate notification', () async {
    await manager.start();
    messaging.foreground.add(const PushMessage(title: 'New version', body: 'x', data: {'type': 'APP_UPDATE'}));
    await pump();
    expect(updateChecks, 1);
    expect(shown, isEmpty);
  });

  test('foreground booking push is shown locally with its route', () async {
    await manager.start();
    messaging.foreground.add(const PushMessage(title: 'Technician assigned', body: 'Ravi', data: {'route': '/bookings/42'}));
    await pump();
    expect(shown.single, ['Technician assigned', 'Ravi', '/bookings/42']);
  });

  test('tapping a push opens its route; tapping an update push checks for the update', () async {
    await manager.start();
    messaging.opened.add(const PushMessage(data: {'route': '/bookings/42'}));
    messaging.opened.add(const PushMessage(data: {'type': 'APP_UPDATE'}));
    await pump();
    expect(navigated, ['/bookings/42']);
    expect(updateChecks, 1);
  });

  test('a push that launched the app from a closed state is handled at start', () async {
    messaging.initial = const PushMessage(data: {'route': '/tracking/7'});
    await manager.start();
    expect(navigated, ['/track/7']);
  });

  test('routes are in-app paths or website / store links; nothing else', () {
    expect(PushManager.safeRoute('/bookings/1'), '/bookings/1');
    for (final link in ['https://example.com/offer', 'market://details?id=com.caldim.sevo_customer', 'itms-apps://apps.apple.com/app/id1']) {
      expect(PushManager.safeRoute(link), link); // opened outside the app, never as an app screen
    }
    for (final bad in ['//evil.com', 'intent://evil.com', 'file:///etc/hosts', 'https://', 'bookings/1', r'/a\b', 'javascript:alert(1)', '/x://y', null, '']) {
      expect(PushManager.safeRoute(bad), isNull, reason: '$bad');
    }
  });

  test('a malicious route in a tap is ignored', () async {
    await manager.start();
    for (final bad in ['//evil.com', 'javascript:alert(1)', 'intent://evil.com']) {
      messaging.opened.add(PushMessage(data: {'route': bad}));
    }
    await pump();
    expect(navigated, isEmpty);
  });

  test('a force_logout push signs the user out (running app, and when tapped)', () async {
    await manager.start();
    messaging.foreground.add(const PushMessage(data: {'type': 'force_logout'}));
    messaging.opened.add(const PushMessage(data: {'type': 'force_logout'}));
    await pump();
    expect(forcedLogouts, 2);
    expect(shown, isEmpty);
    expect(navigated, isEmpty);
  });


  test('a foreground push refreshes the inbox and passes its event key for de-duplication', () async {
    await manager.start();
    messaging.foreground.add(const PushMessage(title: 'On the way', body: 'Ravi', data: {'route': '/bookings/42', 'event_key': 'technician_on_the_way'}));
    await pump();
    expect(inboxRefreshes, 1);
    expect(shownKeys, ['technician_on_the_way']);
  });

  test('app screens open as they are; website paths are mapped; unknown ones open nothing', () {
    expect(PushManager.appRouteFor('/bookings/42'), '/bookings/42');
    expect(PushManager.appRouteFor('/support/tickets/7'), '/support/tickets/7');
    expect(PushManager.appRouteFor('/my-refunds'), '/my-refunds');
    expect(PushManager.appRouteFor('/tracking/abc-123'), '/track/abc-123');
    expect(PushManager.appRouteFor('/track/abc-123'), '/track/abc-123');
    expect(PushManager.appRouteFor('/booking/services?category=electrician'), startsWith('/categories'));
    expect(PushManager.appRouteFor('https://example.com/offer'), 'https://example.com/offer'); // opened in the browser
    expect(PushManager.appRouteFor('//evil.com'), isNull);
    expect(PushManager.appRouteFor(null), isNull);
    expect(PushManager.appRouteFor('/totally-unknown-page'), isNull);
  });

  test('start is idempotent', () async {
    await manager.start();
    await manager.start();
    expect(repo.registered, hasLength(1));
  });
}

class _Facts implements DeviceFactsReader {
  @override
  Future<DeviceFacts> read() async => const DeviceFacts(model: 'Samsung SM-A546E', osVersion: 'Android 14');
}
