import 'package:calservices_customer/features/home/presentation/widgets/travelling_tab_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host extends StatefulWidget {
  const _Host(this.labels);
  final List<String> labels;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int index = 0;
  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: TravellingTabBar(labels: widget.labels, index: index, accent: Colors.indigo, onSelect: (i) => setState(() => index = i)),
        ),
      );
}

void main() {
  test('the line is one stroke from the left edge, around the tab, to the right edge', () {
    final line = tabLinePath(400, 38, const Rect.fromLTRB(16, 1, 90, 38));
    final m = line.computeMetrics().toList();
    expect(m.length, 1);
    final start = m.single.getTangentForOffset(0)!.position;
    final end = m.single.getTangentForOffset(m.single.length)!.position;
    expect((start.dx <= 0, start.dy), (true, 38));
    expect((end.dx >= 400, end.dy), (true, 38));
    expect(line.getBounds().top, 1); // it goes over the tab
  });

  test('a tab scrolled out on either side keeps the line whole', () {
    for (final tab in const [Rect.fromLTRB(-60, 1, 20, 38), Rect.fromLTRB(380, 1, 470, 38)]) {
      final b = tabLinePath(400, 38, tab).getBounds();
      expect(b.left <= 0 && b.right >= 400, isTrue);
    }
  });

  testWidgets('a tap opens the tab, also in the middle of the animation', (tester) async {
    await tester.pumpWidget(const _Host(['Curd', 'Paneer', 'Butter']));
    final host = tester.state<_HostState>(find.byType(_Host));
    await tester.tap(find.text('Butter'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Paneer'));
    await tester.pumpAndSettle();
    expect(host.index, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('choosing a tab does not shift the others', (tester) async {
    await tester.pumpWidget(const _Host(['Curd', 'Paneer', 'Butter']));
    final before = tester.getCenter(find.text('Butter'));
    await tester.tap(find.text('Paneer'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Butter')).dx, moreOrLessEquals(before.dx, epsilon: 0.5));
  });

  testWidgets('a tab at the edge of a long row comes into view', (tester) async {
    await tester.pumpWidget(const _Host(['Curd and yogurt', 'Paneer and tofu', 'Butter and ghee', 'Cheese slices', 'Fresh milk', 'Idli batter', 'Eggs', 'Bread']));
    // Half cut off by the right edge: the customer taps the part that can be seen.
    final tab = find.text('Cheese slices');
    final cut = tester.getRect(tab);
    expect(cut.left < 790 && cut.right > 800, isTrue, reason: '$cut');
    await tester.tapAt(Offset(cut.left + 5, cut.center.dy));
    await tester.pumpAndSettle();
    expect(tester.state<_HostState>(find.byType(_Host)).index, 3);
    final box = tester.getRect(tab);
    expect(box.left >= 0 && box.right <= 800, isTrue, reason: '$box');
  });
}
