import 'package:calservices_customer/core/foundation/foundation_models.dart';
import 'package:calservices_customer/shared/widgets/glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {bool highContrast = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(360, 640), highContrast: highContrast),
        child: Scaffold(body: Center(child: SizedBox(width: 320, child: child))),
      ),
    );

void main() {
  test('the admin colour is read, anything else falls back', () {
    expect(navActionColor('#157038'), const Color(0xFF157038));
    expect(navActionColor(' 157038 '), const Color(0xFF157038));
    for (final bad in ['', 'red', '#12', '#12345678', '#GGGGGG']) {
      expect(navActionColor(bad), kNavActionFallback, reason: bad);
    }
  });

  test('text stays readable on light and dark colours', () {
    expect(NavActionButton.onColor(kNavActionFallback), Colors.white);
    expect(NavActionButton.onColor(const Color(0xFFFFD54F)), const Color(0xFF0B2337));
  });

  test('the button is on, named Pre-order, until the admin changes it', () {
    const none = FoundationConfig.defaults;
    expect(none.boolSetting('preorder_button_enabled'), isTrue);
    expect(none.stringSetting('preorder_button_label'), 'Pre-order');
    expect(navActionColor(none.stringSetting('preorder_button_color')), kNavActionFallback);
    const off = FoundationConfig(settings: {'preorder_button_enabled': false, 'preorder_button_label': 'Bulk'});
    expect(off.boolSetting('preorder_button_enabled'), isFalse);
    expect(off.stringSetting('preorder_button_label'), 'Bulk');
  });

  testWidgets('round button: shows its label, opens on tap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(Center(
      child: NavActionButton(
        icon: const PreOrderGlyph(badge: kNavActionFallback),
        label: 'Pre-order',
        color: kNavActionFallback,
        onTap: () => taps++,
      ),
    )));
    expect(find.text('Pre-order'), findsOneWidget);
    expect(tester.getSize(find.byType(NavActionButton)), const Size(60, 60));
    await tester.tap(find.byType(NavActionButton));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  group('the little hop', () {
    Widget hop({bool enabled = true, int every = 5, bool reduce = false}) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Center(
              child: LittleHop(
                every: Duration(seconds: every),
                enabled: enabled,
                child: const SizedBox(key: Key('ball'), width: 60, height: 60),
              ),
            ),
          ),
        );
    double top(WidgetTester t) => t.getRect(find.byKey(const Key('ball'))).bottom;

    testWidgets('jumps, lands on the same spot, and jumps again later', (tester) async {
      await tester.pumpWidget(hop());
      final ground = top(tester);
      for (final wait in [const Duration(seconds: 2), const Duration(milliseconds: 4100)]) {
        await tester.pump(wait);
        await tester.pump(); // first frame of the hop
        await tester.pump(const Duration(milliseconds: 310));
        expect(top(tester), lessThan(ground - 8));
        await tester.pump(const Duration(milliseconds: 700));
        expect(top(tester), moreOrLessEquals(ground, epsilon: 0.01));
      }
    });

    testWidgets('stands still on its own page, when switched off, and with reduced motion', (tester) async {
      for (final w in [hop(enabled: false), hop(every: 0), hop(reduce: true)]) {
        await tester.pumpWidget(w);
        final ground = top(tester);
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 300));
          expect(top(tester), ground);
        }
      }
    });
  });

  testWidgets('glass blurs what is behind it; high contrast is a solid bar', (tester) async {
    await tester.pumpWidget(_host(const GlassCapsule(child: SizedBox.expand())));
    expect(find.descendant(of: find.byType(GlassCapsule), matching: find.byType(BackdropFilter)), findsOneWidget);
    expect(tester.getSize(find.byType(GlassCapsule)).height, kGlassNavHeight);
    await tester.pumpWidget(_host(const GlassCapsule(child: SizedBox.expand()), highContrast: true));
    expect(find.descendant(of: find.byType(GlassCapsule), matching: find.byType(BackdropFilter)), findsNothing);
  });

  testWidgets('the pill fades out when no tab is selected', (tester) async {
    Widget at(bool visible) => _host(SizedBox(
          height: kGlassNavHeight,
          child: Stack(children: [FluidPill(left: 0, width: 90, color: Colors.white, visible: visible)]),
        ));
    double opacity() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    await tester.pumpWidget(at(true));
    expect(opacity(), 1);
    await tester.pumpWidget(at(false));
    await tester.pumpAndSettle();
    expect(opacity(), 0);
  });

  testWidgets('the pill stretches on the way and lands exactly on the new tab', (tester) async {
    Widget at(double left) => _host(SizedBox(
          height: kGlassNavHeight,
          child: Stack(children: [FluidPill(left: left, width: 90, color: Colors.white)]),
        ));
    final pill = find.descendant(of: find.byType(FluidPill), matching: find.byType(DecoratedBox));
    await tester.pumpWidget(at(0));
    final start = tester.getRect(pill);
    expect(start.width, 90);
    await tester.pumpWidget(at(150));
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(pill).width, greaterThan(90));
    await tester.pumpAndSettle();
    expect(tester.getRect(pill).left - start.left, moreOrLessEquals(150));
    expect(tester.getRect(pill).width, moreOrLessEquals(90));
  });
}
