import 'package:calservices_customer/core/services/customer_live_updates.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2027, 1, 1, 10);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));
  const open = AppLifecycleState.resumed;

  test('live connection open: one check in 15 seconds', () {
    final pace = LivePollPace();
    final checks = [for (var s = 0; s <= 30; s += 3) if (pace.due(live: true, now: at(s), lifecycle: open)) s];
    expect(checks, [0, 15, 30]);
  });

  test('no live connection: every tick checks', () {
    final pace = LivePollPace();
    final checks = [for (var s = 0; s <= 9; s += 3) if (pace.due(live: false, now: at(s), lifecycle: open)) s];
    expect(checks, [0, 3, 6, 9]);
  });

  test('the connection drops: the next tick checks at once', () {
    final pace = LivePollPace();
    expect(pace.due(live: true, now: at(0), lifecycle: open), isTrue);
    expect(pace.due(live: true, now: at(3), lifecycle: open), isFalse);
    expect(pace.due(live: false, now: at(6), lifecycle: open), isTrue);
  });

  test('nothing is checked while the app is in the background', () {
    final pace = LivePollPace();
    expect(pace.due(live: false, now: at(0), lifecycle: AppLifecycleState.paused), isFalse);
    expect(pace.due(live: false, now: at(3), lifecycle: AppLifecycleState.hidden), isFalse);
    expect(pace.due(live: false, now: at(6), lifecycle: open), isTrue);
  });
}
