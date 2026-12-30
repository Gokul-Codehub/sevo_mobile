import 'package:calservices_customer/features/home/presentation/widgets/header_hand_over.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ValueNotifier<double> anchor;
  var taps = 0;

  Future<void> pumpHeader(WidgetTester tester, double at) async {
    anchor = ValueNotifier<double>(at);
    addTearDown(anchor.dispose);
    taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Stack(children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: HeaderHandOver(
            anchor: anchor,
            bottomGap: 10,
            child: GestureDetector(onTap: () => taps++, child: Container(height: 190, color: Colors.green)),
          ),
        ),
      ]),
    ));
    await tester.pumpAndSettle();
  }

  double opacity(WidgetTester tester) => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

  testWidgets('hidden while the page\'s own search bar is still on screen (it was shown twice)', (tester) async {
    await pumpHeader(tester, 260);
    expect(opacity(tester), 0);
    anchor.value = 200; // close, but the compact header would not cover it yet
    await tester.pumpAndSettle();
    expect(opacity(tester), 0);
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 0);
  });

  testWidgets('takes over once it covers the page\'s own, and gives back on the way up', (tester) async {
    await pumpHeader(tester, 260);
    anchor.value = 180;
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
    anchor.value = 184; // a trembling finger on the line
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
    anchor.value = 259;
    await tester.pumpAndSettle();
    expect(opacity(tester), 0);
  });

  testWidgets('a page opened further down has it from the start', (tester) async {
    await pumpHeader(tester, -400);
    expect(opacity(tester), 1);
  });
}
