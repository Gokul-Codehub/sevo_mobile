import 'dart:io';

import 'package:calservices_customer/core/foundation/foundation_models.dart';
import 'package:calservices_customer/core/splash/festival_splash.dart';
import 'package:calservices_customer/core/splash/festival_splash_store.dart';
import 'package:calservices_customer/features/auth/presentation/widgets/festival_splash_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2027, 1, 14, 10);

Map<String, Object?> _row(int id, int startDays, int endDays, {String url = 'https://media.test/a.webp', int size = 5, String poster = ''}) => {
      'id': id,
      'media_type': 'image',
      'media_url': url,
      'media_size': size,
      'poster_url': poster,
      'background': '#FF9933',
      'greeting': 'Happy Pongal',
      'greeting_color': 'bad',
      'starts_at': _now.add(Duration(days: startDays)).toUtc().toIso8601String(),
      'ends_at': _now.add(Duration(days: endDays)).toUtc().toIso8601String(),
    };

List<FestivalSplash> _list(List<Map<String, Object?>> rows) => FestivalSplash.parseList({'schedules': rows})!;

void main() {
  group('schedule', () {
    test('an old server that sends nothing changes nothing', () {
      expect(FoundationConfig.tryParse({'config_version': 'a'})!.splashes, isNull);
      expect(FoundationConfig.tryParse({'splash': {'schedules': <Object>[]}})!.splashes, isEmpty);
    });

    test('broken rows are skipped, colours are safe, later start wins', () {
      final rows = FestivalSplash.parseList({
        'schedules': [
          'x',
          {'id': 9},
          {..._row(8, -1, 1), 'media_type': 'gif'},
          _row(2, -1, 1),
          _row(1, -5, 5),
        ],
      })!;
      expect(rows.map((s) => s.id), [1, 2]);
      expect(rows.first.background, 0xFFFF9933);
      expect(rows.first.greetingColor, 0xFFFFFFFF);
      expect(FestivalSplash.activeAt(rows, _now)!.id, 2);
      expect(FestivalSplash.activeAt(rows, _now.add(const Duration(days: 2)))!.id, 1);
      expect(FestivalSplash.activeAt(rows, _now.add(const Duration(days: 9))), isNull);
    });
  });

  group('on the phone', () {
    late Directory dir;
    late List<String> downloads;
    late DateTime clock;
    var online = true;
    var bytes = 5;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('splash');
      downloads = [];
      clock = _now;
      online = true;
      bytes = 5;
    });
    tearDown(() => dir.delete(recursive: true));

    FestivalSplashStore store() => FestivalSplashStore(
          directory: () async => Directory('${dir.path}/festival_splash'),
          clock: () => clock,
          startDelay: Duration.zero,
          download: (url, path) async {
            downloads.add(url);
            if (!online || url.contains('missing')) throw const SocketException('offline');
            await File(path).writeAsBytes(List.filled(bytes, 1));
          },
        );

    Future<FestivalSplash?> nextStart() async {
      final s = store();
      await s.loadForLaunch();
      return s.forLaunch;
    }

    List<String> files() => [for (final f in Directory('${dir.path}/festival_splash').listSync()) f.uri.pathSegments.last]..sort();

    test('downloaded once, then shown from the phone on its dates only', () async {
      expect(await nextStart(), isNull);
      await store().sync(_list([_row(1, 2, 4)]));
      await store().sync(_list([_row(1, 2, 4)]));
      expect(downloads, hasLength(1));
      expect(await nextStart(), isNull); // two days early
      clock = _now.add(const Duration(days: 3));
      final s = await nextStart();
      expect(s!.greeting, 'Happy Pongal');
      expect(File(s.mediaPath!).lengthSync(), 5);
      clock = _now.add(const Duration(days: 5));
      expect(await nextStart(), isNull);
    });

    test('offline or half a file: normal splash, tried again next time', () async {
      online = false;
      await store().sync(_list([_row(1, -1, 1)]));
      expect(await nextStart(), isNull);
      online = true;
      bytes = 3;
      await store().sync(_list([_row(1, -1, 1)]));
      expect(await nextStart(), isNull);
      expect(files(), ['index.json']);
      bytes = 5;
      await store().sync(_list([_row(1, -1, 1)]));
      expect(await nextStart(), isNotNull);
    });

    test('a new upload replaces the file, "back to normal" removes it', () async {
      await store().sync(_list([_row(1, -1, 1)]));
      await store().sync(_list([_row(1, -1, 1, url: 'https://media.test/b.webp')]));
      expect(files(), ['1_b.webp', 'index.json']);
      await store().sync(null);
      expect(await nextStart(), isNotNull);
      await store().sync([]);
      expect(await nextStart(), isNull);
      expect(files(), ['index.json']);
    });

    test('a missing first picture never stops a video splash', () async {
      await store().sync(_list([_row(1, -1, 1, poster: 'https://media.test/missing.webp')]));
      final s = await nextStart();
      expect(s!.mediaPath, isNotNull);
      expect(s.posterPath, isNull);
    });
  });

  group('screen', () {
    Future<List<String>> show(WidgetTester tester, String path, {Duration work = Duration.zero}) async {
      final events = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: FestivalSplashView(
          splash: _list([_row(1, -1, 1)]).single.withFiles(media: path),
          minDuration: const Duration(seconds: 2),
          beforeFinish: () => Future<void>.delayed(work),
          onFinished: () => events.add('finished'),
          onFailed: () => events.add('failed'),
        ),
      ));
      return events;
    }

    testWidgets('stays two seconds, shows the greeting, then opens Home', (tester) async {
      final events = await show(tester, 'assets/images/sevoniq_logo.png');
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.text('Happy Pongal'), findsOneWidget);
      expect(events, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(events, ['finished']);
    });

    testWidgets('waits for the start-up work', (tester) async {
      final events = await show(tester, 'assets/images/sevoniq_logo.png', work: const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump();
      expect(events, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(events, ['finished']);
    });
  });
}
