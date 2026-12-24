import 'package:calservices_customer/core/navigation/safe_back.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import 'package:calservices_customer/shared/widgets/page_motion.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _card = Key('card');
const _detail = Key('detail');

GoRouter _router() => GoRouter(routes: [
      GoRoute(
        path: '/',
        pageBuilder: (_, state) => tabRootPage(
          state: state,
          child: Builder(
            builder: (context) => Scaffold(
              body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PressScale(
                  child: GestureDetector(
                    key: _card,
                    onTap: () => context.push('/detail'),
                    child: Container(width: 160, height: 200, color: Colors.green, child: const Text('CARD')),
                  ),
                ),
                TextButton(onPressed: () => context.openTab('/bookings'), child: const Text('bookings tab')),
              ]),
            ),
          ),
        ),
      ),
      GoRoute(path: '/detail', pageBuilder: (_, state) => cardOpenPage(state: state, child: const Scaffold(key: _detail, body: _Counter()))),
      GoRoute(path: '/bookings', pageBuilder: (_, state) => tabRootPage(state: state, child: const Scaffold(body: Text('BOOKINGS')))),
    ]);

/// Fails the "keeps its state" check if the page is ever rebuilt from scratch by its own animation.
class _Counter extends StatefulWidget {
  const _Counter();
  static int created = 0;
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  @override
  void initState() {
    super.initState();
    _Counter.created++;
  }

  @override
  Widget build(BuildContext context) => const Text('DETAIL');
}

Future<GoRouter> _start(WidgetTester tester, {bool reduceMotion = false}) async {
  CardOrigin.listen();
  _Counter.created = 0;
  final router = _router();
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion), child: child!),
  ));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('a page grows out of the tapped card, fills the screen, and closes back into the card', (tester) async {
    final router = await _start(tester);
    final screen = tester.getSize(find.byType(MaterialApp));

    await tester.tap(find.byKey(_card));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final early = tester.getRect(find.byKey(_detail));
    expect(early.width, lessThan(screen.width * 0.9)); // still small, near the card
    expect(early.width, greaterThanOrEqualTo(150));

    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(_detail)), Offset.zero & screen);

    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(find.byKey(_detail)).width, lessThan(screen.width * 0.9));
    await tester.pumpAndSettle();
    expect(find.byKey(_detail), findsNothing);
    expect(find.text('CARD'), findsOneWidget);
    expect(_Counter.created, 1); // the page was never rebuilt from scratch along the way
  });

  testWidgets('hopping between tabs cross-fades in place (no slide)', (tester) async {
    await _start(tester);
    await tester.tap(find.text('bookings tab'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(find.text('BOOKINGS')).dx, 0);
    await tester.pumpAndSettle();
    expect(find.text('BOOKINGS'), findsOneWidget);
    expect(find.text('CARD'), findsNothing);
  });

  testWidgets('reduce motion: the page is simply there', (tester) async {
    await _start(tester, reduceMotion: true);
    final screen = tester.getSize(find.byType(MaterialApp));
    await tester.tap(find.byKey(_card));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(tester.getRect(find.byKey(_detail)), Offset.zero & screen);
    await tester.pumpAndSettle();
  });

  testWidgets('iPhone: swiping from the left edge goes back', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _start(tester);
      await tester.tap(find.byKey(_card));
      await tester.pumpAndSettle();
      expect(find.text('DETAIL'), findsOneWidget);
      await tester.flingFrom(const Offset(5, 300), const Offset(500, 0), 1200);
      await tester.pumpAndSettle();
      expect(find.text('DETAIL'), findsNothing);
      expect(find.text('CARD'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
