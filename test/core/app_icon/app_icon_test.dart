import 'dart:convert';

import 'package:calservices_customer/core/app_icon/app_icon_manager.dart';
import 'package:calservices_customer/core/app_icon/app_icon_schedule.dart';
import 'package:calservices_customer/core/foundation/foundation_models.dart';
import 'package:calservices_customer/core/push/launch_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2027, 1, 14, 10);

Map<String, Object?> _row(int id, String icon, int startDays, int endDays, {bool ask = true}) => {
      'id': id,
      'icon': icon,
      'title': 'Pongal',
      'starts_at': _now.add(Duration(days: startDays)).toUtc().toIso8601String(),
      'ends_at': _now.add(Duration(days: endDays)).toUtc().toIso8601String(),
      'ask_first': ask,
      'message': '',
    };

List<AppIconSchedule> _list(List<Map<String, Object?>> rows) => AppIconSchedule.parseList({'schedules': rows})!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('schedule', () {
    test('an old server that sends nothing leaves the icon alone', () {
      expect(FoundationConfig.tryParse({'config_version': 'a'})!.appIcons, isNull);
      expect(FoundationConfig.defaults.appIcons, isNull);
      expect(FoundationConfig.tryParse({'app_icon': {'schedules': <Object>[]}})!.appIcons, isEmpty);
    });

    test('broken rows are skipped', () {
      final rows = AppIconSchedule.parseList({
        'schedules': [
          'x',
          {'id': 1, 'icon': 'pongal'},
          _row(2, 'holi', 3, 1),
          _row(3, 'pongal', -1, 1),
        ],
      })!;
      expect(rows.single.id, 3);
    });

    test('running one is found, and the later start wins', () {
      final rows = _list([_row(3, 'holi', 4, 5), _row(2, 'pongal', -1, 1), _row(1, 'christmas', -5, 5)]);
      expect(AppIconSchedule.activeAt(rows, _now)!.icon, 'pongal');
      expect(AppIconSchedule.activeAt(rows, _now.add(const Duration(days: 2)))!.icon, 'christmas');
      expect(AppIconSchedule.activeAt(rows, _now.add(const Duration(days: 9))), isNull);
    });
  });

  group('phone', () {
    const channel = MethodChannel('sevoniq/app_icon');
    late List<MethodCall> calls;
    late String shown;
    var questions = 0;

    setUp(() {
      calls = [];
      shown = 'default';
      questions = 0;
      LaunchGate.splashDone = true;
      FlutterSecureStorage.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'status') return {'current': shown, 'supported': ['holi', 'pongal']};
        if (call.method == 'set') shown = call.arguments as String;
        return null;
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      LaunchGate.splashDone = false;
    });

    Future<AppIconManager> open(WidgetTester tester, {bool? answer = true}) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const SizedBox()));
      return AppIconManager(
        clock: () => _now,
        settle: Duration.zero,
        ask: (_, __) async {
          questions++;
          return answer;
        },
      )..navigatorKey = key;
    }

    testWidgets('Android gets the dates and changes the icon itself', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final m = await open(tester);
      await m.setSchedules(_list([_row(1, 'pongal', -1, 1)]));
      final sent = jsonDecode(calls.single.arguments as String) as List;
      expect(calls.single.method, 'setSchedules');
      expect(sent.single, {
        'icon': 'pongal',
        'start': _now.add(const Duration(days: -1)).millisecondsSinceEpoch,
        'end': _now.add(const Duration(days: 1)).millisecondsSinceEpoch,
      });
      debugDefaultTargetPlatformOverride = null;
    });

    Future<void> onIphone(WidgetTester tester, AppIconManager m, List<Map<String, Object?>> rows) async {
      m.setLocation('/');
      await m.setSchedules(_list(rows));
      await tester.pumpAndSettle();
    }

    testWidgets('iPhone asks once and then shows it', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final m = await open(tester);
      await onIphone(tester, m, [_row(1, 'pongal', -1, 1)]);
      await m.refresh();
      expect(shown, 'pongal');
      expect(questions, 1);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iPhone: "Not now" is remembered', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await onIphone(tester, await open(tester, answer: false), [_row(1, 'pongal', -1, 1)]);
      await onIphone(tester, await open(tester, answer: false), [_row(1, 'pongal', -1, 1)]); // next app start
      expect(shown, 'default');
      expect(questions, 1);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iPhone: no question when the admin switched it off; normal icon returns without asking', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final m = await open(tester);
      await onIphone(tester, m, [_row(1, 'holi', -1, 1, ask: false)]);
      expect(shown, 'holi');
      await onIphone(tester, m, []);
      expect(shown, 'default');
      expect(questions, 0);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iPhone: never away from Home, and never an icon this version does not have', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final m = await open(tester);
      m.setLocation('/checkout/payment');
      await m.setSchedules(_list([_row(1, 'pongal', -1, 1)]));
      expect(shown, 'default');
      await onIphone(tester, await open(tester), [_row(1, 'onam', -1, 1)]);
      expect(shown, 'default');
      expect(questions, 0);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
