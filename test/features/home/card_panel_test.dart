import 'package:calservices_customer/features/home/data/home_studio_repository.dart';
import 'package:calservices_customer/features/home/presentation/widgets/card_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

StudioSlide card(String label) => StudioSlide(id: label, imageUrl: '', title: label);

Future<void> pump(WidgetTester tester, StudioSection section) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: CardPanel(section: section, pageKey: 'grocery_home')))),
    );

void main() {
  testWidgets('shows only what the admin configured: title, subtitle and every card label', (tester) async {
    await pump(
      tester,
      StudioSection(
        id: 'p1',
        template: 'card_panel',
        settings: const {'title': 'Pick a store', 'subtitle': 'Fresh picks', 'columns': '2'},
        slides: [card('Winter'), card('Travel'), card('Hobby')],
      ),
    );
    expect(find.text('Pick a store'), findsOneWidget);
    expect(find.text('Fresh picks'), findsOneWidget);
    for (final l in ['Winter', 'Travel', 'Hobby']) {
      expect(find.text(l), findsOneWidget);
    }
  });

  testWidgets('no title, subtitle or labels switched off => none of that text is drawn', (tester) async {
    await pump(
      tester,
      StudioSection(
        id: 'p2',
        template: 'card_panel',
        settings: const {'show_labels': false, 'card_style': 'label_top'},
        slides: [card('Hidden label')],
      ),
    );
    expect(find.text('Hidden label'), findsNothing);
  });

  testWidgets('a panel with no cards draws nothing', (tester) async {
    await pump(tester, const StudioSection(id: 'p3', template: 'card_panel', settings: {'title': 'Empty'}));
    expect(find.text('Empty'), findsNothing);
  });

  testWidgets('Store Tile Grid shows only the number of tiles the admin chose', (tester) async {
    final cards = [for (var i = 1; i <= 8; i++) card('Store $i')];
    await pump(
      tester,
      StudioSection(id: 'g1', template: 'store_tile_grid', settings: const {'title': 'Stores in spotlight', 'tile_layout': '6'}, slides: cards),
    );
    expect(find.text('Stores in spotlight'), findsOneWidget);
    expect(find.text('Store 6'), findsOneWidget);
    expect(find.text('Store 7'), findsNothing);
  });

  test('each preset fixes its own card shape and grid', () {
    String style(String t, [Map<String, dynamic> st = const {}]) => CardPanel.styleFor(StudioSection(id: 'x', template: t, settings: st));
    expect(style('festival_panel'), 'framed');
    expect(style('titled_card_row'), 'image_tile');
    expect(style('store_tile_grid'), 'label_top');
    expect(style('card_panel', const {'card_style': 'image_tile'}), 'image_tile');
    expect(style('card_panel'), 'image_top');

    ({int cols, int? limit}) grid(String n) =>
        CardPanel.gridFor(StudioSection(id: 'x', template: 'store_tile_grid', settings: {'tile_layout': n}));
    expect(grid('3'), (cols: 3, limit: 3));
    expect(grid('4'), (cols: 4, limit: 4));
    expect(grid('6'), (cols: 3, limit: 6));
    expect(grid('8'), (cols: 4, limit: 8));
    expect(grid('5'), (cols: 4, limit: 4)); // unknown value falls back to 4
  });
}
