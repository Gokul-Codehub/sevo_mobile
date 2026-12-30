import 'package:calservices_customer/shared/widgets/glass_nav.dart';
import 'package:calservices_customer/shared/widgets/nav_space.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _space = kGlassNavHeight + kGlassNavGap;

/// The same shape as AppShell: the page fills the screen, the bar lies on top, its room is the bottom padding.
Widget _shell(Widget page) => MaterialApp(
      home: Scaffold(
        extendBody: true,
        body: Builder(builder: (context) {
          final m = MediaQuery.of(context);
          return MediaQuery(
            data: m.copyWith(padding: m.padding.copyWith(bottom: _space), viewPadding: m.viewPadding.copyWith(bottom: _space)),
            child: page,
          );
        }),
        bottomNavigationBar: const SizedBox(key: Key('bar'), height: _space),
      ),
    );

void main() {
  double barTop(WidgetTester t) => t.getRect(find.byKey(const Key('bar'))).top;

  testWidgets('a list runs behind the bar, and its last item scrolls clear of it', (tester) async {
    await tester.pumpWidget(_shell(Builder(
      builder: (context) => ListView(
        padding: EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(context).bottom),
        children: [for (var i = 0; i < 30; i++) SizedBox(height: 80, child: Text('row $i'))],
      ),
    )));
    expect(tester.getRect(find.byType(ListView)).bottom, greaterThan(barTop(tester)));
    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('row 29')).top + 80, lessThanOrEqualTo(barTop(tester)));
  });

  testWidgets("a page's own button bar sits above the bar, its colour continues behind", (tester) async {
    await tester.pumpWidget(_shell(Scaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: AboveNavBar(
        color: Colors.white,
        child: SizedBox(height: 56, child: FilledButton(onPressed: () {}, child: const Text('Pay'))),
      ),
    )));
    expect(tester.getRect(find.byType(FilledButton)).bottom, lessThanOrEqualTo(barTop(tester)));
    expect(tester.getRect(find.byType(AboveNavBar)).bottom, tester.getRect(find.byKey(const Key('bar'))).bottom);
  });

  testWidgets('a floating pill is above the bar and lists get its room too, only while it shows', (tester) async {
    double? inset;
    Widget page(Widget? bar) => _shell(FloatingBarStack(
          bar: bar,
          barHeight: 74,
          child: Builder(builder: (context) {
            inset = MediaQuery.paddingOf(context).bottom;
            return const SizedBox.expand();
          }),
        ));
    await tester.pumpWidget(page(const SafeArea(top: false, child: SizedBox(key: Key('pill'), height: 74))));
    expect(inset, _space + 74);
    expect(tester.getRect(find.byKey(const Key('pill'))).bottom, lessThanOrEqualTo(barTop(tester)));
    await tester.pumpWidget(page(null));
    expect(inset, _space);
  });

  testWidgets('a floating action button stays above the bar', (tester) async {
    await tester.pumpWidget(_shell(Scaffold(
      body: const SizedBox.expand(),
      floatingActionButton: FloatingActionButton(onPressed: () {}, child: const Icon(Icons.add)),
    )));
    expect(tester.getRect(find.byType(FloatingActionButton)).bottom, lessThanOrEqualTo(barTop(tester)));
  });
}
