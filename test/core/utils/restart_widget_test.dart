import 'package:calservices_customer/core/utils/restart_widget.dart';
import 'package:calservices_customer/routing/app_router.dart' show rootNavigatorKey, shellNavigatorKey;
import 'package:calservices_customer/shared/widgets/cart_fly.dart' show bookingsTabKey, cartTabKey;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Logging out restarts the whole app in place. On 2026-12-30 that broke the app ("Duplicate GlobalKeys detected:
/// cartTabIcon, bookingsTabIcon"): the new app was built while the old one was still there.
void main() {
  final log = <String>[];
  setUp(log.clear);

  testWidgets('the old app is completely gone before the new one is built', (tester) async {
    await tester.pumpWidget(RestartWidget(child: _Probe(log)));
    expect(log, ['start']);

    RestartWidget.restartApp(tester.element(find.byType(_Probe)));
    await tester.pumpAndSettle();

    expect(log, ['start', 'end', 'start']);
    expect(find.byType(_Probe), findsOneWidget);
  });

  testWidgets('two restarts at the same moment (logout + ended session) build one new app', (tester) async {
    await tester.pumpWidget(RestartWidget(child: _Probe(log)));
    final context = tester.element(find.byType(_Probe));
    RestartWidget.restartApp(context);
    RestartWidget.restartApp(context);
    await tester.pumpAndSettle();
    expect(log, ['start', 'end', 'start']);
  });

  testWidgets('logging out from a page with the bottom bar opens Home again without an error, every time', (tester) async {
    await tester.pumpWidget(const RestartWidget(child: ProviderScope(child: _MiniApp())));
    await tester.pumpAndSettle();

    for (var round = 0; round < 3; round++) {
      await tester.tap(find.text('Profile tab'));
      await tester.pumpAndSettle();
      expect(find.text('Profile page 0'), findsOneWidget);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Profile page 1'), findsOneWidget);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Are you sure?'), findsOneWidget);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Home page'), findsOneWidget);
      expect(find.byKey(cartTabKey), findsOneWidget);
      expect(find.byKey(bookingsTabKey), findsOneWidget);
    }
  });
}

class _Probe extends StatefulWidget {
  const _Probe(this.log);
  final List<String> log;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.log.add('start');
  }

  @override
  void dispose() {
    widget.log.add('end');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The parts of the real app that matter here: the app's own navigator keys and tab keys, a splash that goes to Home,
/// and a bottom bar around the pages. The counter stands for the cart: it must be empty again after a logout.
final _count = StateProvider<int>((_) => 0);

final _router = Provider<GoRouter>((ref) => GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/splash',
      routes: [
        GoRoute(path: '/splash', builder: (_, __) => const _Splash()),
        ShellRoute(
          navigatorKey: shellNavigatorKey,
          builder: (_, __, child) => _Shell(child: child),
          routes: [
            GoRoute(path: '/', builder: (_, __) => const Center(child: Text('Home page'))),
            GoRoute(path: '/profile', builder: (_, __) => const _Profile()),
          ],
        ),
      ],
    ));

class _MiniApp extends ConsumerWidget {
  const _MiniApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(routerConfig: ref.watch(_router));
}

class _Splash extends StatefulWidget {
  const _Splash();

  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go('/');
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        extendBody: true,
        body: Builder(builder: (context) => MediaQuery(data: MediaQuery.of(context), child: child)),
        bottomNavigationBar: SizedBox(
          height: 60,
          child: LayoutBuilder(
            builder: (context, _) => Row(children: [
              KeyedSubtree(key: bookingsTabKey, child: const Icon(Icons.calendar_today)),
              KeyedSubtree(key: cartTabKey, child: const Icon(Icons.shopping_cart)),
              TextButton(onPressed: () => context.go('/profile'), child: const Text('Profile tab')),
            ]),
          ),
        ),
      );
}

class _Profile extends ConsumerWidget {
  const _Profile();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Profile page ${ref.watch(_count)}'),
          TextButton(onPressed: () => ref.read(_count.notifier).state++, child: const Text('Add')),
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Are you sure?'),
                actions: [
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await Future<void>.delayed(const Duration(milliseconds: 50)); // the logout request
                      if (context.mounted) RestartWidget.restartApp(context, skipSplash: true);
                    },
                    child: const Text('Yes'),
                  ),
                ],
              ),
            ),
            child: const Text('Log out'),
          ),
        ],
      );
}
