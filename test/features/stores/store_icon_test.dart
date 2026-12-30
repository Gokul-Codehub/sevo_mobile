import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:calservices_customer/features/stores/data/store_icon_cache.dart';
import 'package:calservices_customer/features/stores/data/stores_repository.dart';
import 'package:calservices_customer/features/stores/presentation/store_icon.dart';
import 'package:calservices_customer/features/stores/presentation/store_tab_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

StoreIconCache _cache(Future<Uint8List> Function(String) fetch, {bool oneColour = false}) =>
    StoreIconCache(fetch: fetch, decode: (_) async => oneColour, retryAfter: const [Duration.zero, Duration.zero]);

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 22, height: 22, child: child))));

void main() {
  test('each icon is loaded once and then ready without a wait', () async {
    var loads = 0;
    final cache = _cache((_) async {
      loads++;
      return _png;
    });
    await Future.wait([cache.load('a'), cache.load('a'), cache.warm(['a', 'a', ''])]);
    expect(loads, 1);
    expect(cache.ready('a'), isNotNull);
  });

  test('a failed download is tried again, and never throws', () async {
    var tries = 0;
    final shaky = _cache((_) async => ++tries < 3 ? throw Exception('offline') : _png);
    expect(await shaky.load('a'), isNotNull);
    expect(tries, 3);

    final offline = _cache((_) async => throw Exception('offline'));
    await offline.warm(['a']);
    expect(offline.ready('a'), isNull);
  });

  test('a slow icon does not hold the splash screen', () async {
    final cache = _cache((_) => Completer<Uint8List>().future);
    await cache.warm(['a']).timeout(const Duration(milliseconds: 20), onTimeout: () {});
    expect(cache.ready('a'), isNull);
  });

  testWidgets('nothing stands in for the icon while it loads', (tester) async {
    final arrives = Completer<Uint8List>();
    final cache = _cache((_) => arrives.future);
    await tester.pumpWidget(_app(StoreIcon(url: 'a', cache: cache)));
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Image), findsNothing);
    arrives.complete(_png);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('an icon that is ready is drawn on the first frame', (tester) async {
    final cache = _cache((_) async => _png);
    await cache.warm(['a']);
    await tester.pumpWidget(_app(StoreIcon(url: 'a', cache: cache)));
    expect(find.byType(Image), findsOneWidget);
    expect(find.descendant(of: find.byType(StoreIcon), matching: find.byType(Opacity)), findsNothing); // no fade
  });

  testWidgets('a one-colour icon follows the theme, a colourful one keeps its colours', (tester) async {
    Future<Color?> drawn(Color ink, {required bool oneColour}) async {
      final cache = _cache((_) async => _png, oneColour: oneColour);
      await cache.warm(['a']);
      await tester.pumpWidget(_app(IconTheme(data: IconThemeData(color: ink), child: StoreIcon(key: UniqueKey(), url: 'a', cache: cache))));
      return tester.widget<Image>(find.byType(Image)).color;
    }

    expect(await drawn(Colors.white, oneColour: true), Colors.white);
    expect(await drawn(Colors.black, oneColour: true), Colors.black);
    expect(await drawn(Colors.white, oneColour: false), isNull);
  });

  test('tells a line drawing from a colourful picture', () {
    Uint8List pixels(List<List<int>> dots) => Uint8List.fromList([for (final d in dots) ...d]);
    const clear = [0, 0, 0, 0], soft = [90, 90, 90, 100], black = [0, 0, 0, 255], white = [255, 255, 255, 255], red = [230, 30, 30, 255];
    expect(StoreIconCache.isOneColourDrawing(pixels([clear, clear, soft, black, black])), isTrue);
    expect(StoreIconCache.isOneColourDrawing(pixels([clear, white, white, soft])), isTrue);
    expect(StoreIconCache.isOneColourDrawing(pixels([clear, clear, black, red])), isFalse);
    expect(StoreIconCache.isOneColourDrawing(pixels([black, black, black, black])), isFalse); // a full tile
    expect(StoreIconCache.isOneColourDrawing(pixels([clear, clear])), isFalse);
  });

  testWidgets('a store without an uploaded icon keeps the shop symbol', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [storesProvider.overrideWith((ref) async => const [StoreInfo(slug: 'pooja', name: 'Pooja Store')])],
      child: const MaterialApp(home: Scaffold(body: StoreTabBar(ink: Colors.black))),
    ));
    await tester.pump();
    expect(find.text('Pooja Store'), findsOneWidget);
    expect(find.byIcon(Icons.storefront_rounded), findsOneWidget);
  });
}
