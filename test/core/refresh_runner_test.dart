import 'package:calservices_customer/core/refresh/refresh_runner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<BuildContext> _pumpContext(WidgetTester tester) async {
  late BuildContext ctx;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })),
  ));
  return ctx;
}

void main() {
  testWidgets('a job that fails once is retried and the refresh succeeds', (tester) async {
    final ctx = await _pumpContext(tester);
    var calls = 0;
    late bool ok;
    await tester.runAsync(() async {
      ok = await RefreshRunner.run(ctx, [
        () async {
          calls++;
          if (calls == 1) throw Exception('flaky');
        },
      ]);
    });
    expect(ok, isTrue);
    expect(calls, 2);
  });

  testWidgets('a job that keeps failing returns false and shows no message', (tester) async {
    final ctx = await _pumpContext(tester);
    late bool ok;
    await tester.runAsync(() async {
      ok = await RefreshRunner.run(ctx, [() async => throw Exception('down')]);
    });
    await tester.pump();
    expect(ok, isFalse);
    expect(find.text(RefreshRunner.failedMessage), findsNothing);
  });
}
