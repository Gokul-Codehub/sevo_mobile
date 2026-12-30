import 'dart:async';
import 'dart:convert';

import 'package:calservices_customer/core/loading/load_queue.dart';
import 'package:calservices_customer/core/network/api_client.dart';
import 'package:calservices_customer/shared/widgets/slow_load_gate.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers only when told to.
class _Adapter implements HttpClientAdapter {
  final calls = <String>[];
  final _open = <Completer<void>>[];
  void answerAll() {
    for (final c in _open) {
      if (!c.isCompleted) c.complete();
    }
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    calls.add('${options.uri}');
    final c = Completer<void>();
    _open.add(c);
    await c.future;
    return ResponseBody.fromString(jsonEncode({'results': [calls.length]}), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  setUp(LoadAhead.reset);

  group('LoadQueue', () {
    test('sends a few at a time, visible ones before the load-ahead ones', () async {
      final q = LoadQueue(parallel: 2, quietParallel: 1);
      final order = <String>[];
      final gates = <String, Completer<int>>{};
      LoadTicket<int> add(String name, {bool quiet = false}) => q.add(() {
            order.add(name);
            return (gates[name] = Completer<int>()).future;
          }, quiet: quiet);

      add('a');
      add('b');
      add('quiet', quiet: true);
      add('c');
      expect(order, ['a', 'b']);
      gates['a']!.complete(1);
      await _settle();
      expect(order, ['a', 'b', 'c']);
      gates['b']!.complete(1);
      await _settle();
      expect(order, ['a', 'b', 'c', 'quiet']);
      expect(q.waiting, 0);
    });

    test('a load-ahead request the customer now waits for moves to the front', () async {
      final q = LoadQueue(parallel: 1);
      final order = <String>[];
      final gate = Completer<int>();
      q.add(() => gate.future);
      q.add(() async => order.add('quiet 1'), quiet: true);
      final wanted = q.add(() async => order.add('wanted'), quiet: true);
      wanted.hurry();
      gate.complete(1);
      await wanted.future;
      await _settle();
      expect(order, ['wanted', 'quiet 1']);
    });

    test('a slow request does not hold the others up, and a failure frees its place', () async {
      final q = LoadQueue(parallel: 1, slotLimit: const Duration(milliseconds: 30));
      final never = Completer<int>();
      unawaited(q.add(() => never.future).future);
      expect(await q.add(() async => 7).future.timeout(const Duration(seconds: 1)), 7);
      await expectLater(q.add<int>(() async => throw StateError('x')).future, throwsStateError);
      expect(await q.add(() async => 8).future.timeout(const Duration(seconds: 1)), 8);
    });
  });

  group('LoadAhead', () {
    test('marks everything it starts as quiet, also after an await', () async {
      final seen = <bool>[];
      LoadAhead.run('k', () async {
        seen.add(LoadAhead.active);
        await Future<void>.delayed(Duration.zero);
        seen.add(LoadAhead.active);
        return null;
      });
      await _settle();
      expect(seen, [true, true]);
      expect(LoadAhead.active, isFalse);
    });

    test('the same thing is not loaded ahead again right away, but a failed one may be', () async {
      var good = 0, bad = 0;
      for (var i = 0; i < 3; i++) {
        LoadAhead.run('good', () async => good++);
        LoadAhead.run('bad', () async {
          bad++;
          throw StateError('no internet');
        });
        await _settle();
      }
      expect((good, bad), (1, 3));
    });
  });

  group('ApiClient', () {
    test('the same question asked twice at once is sent once', () async {
      final a = _Adapter();
      final api = ApiClient.withDio(Dio(BaseOptions(baseUrl: 'https://example.test'))..httpClientAdapter = a);
      final both = Future.wait([
        api.get('/marketplace/products/', queryParameters: {'category_id': 5, 'page': 1}),
        api.get('/marketplace/products/', queryParameters: {'page': 1, 'category_id': 5}),
      ]);
      final other = api.get('/marketplace/products/', queryParameters: {'category_id': 6, 'page': 1});
      await _settle();
      a.answerAll();
      final r = await both;
      await other;
      expect(a.calls, hasLength(2));
      expect(r[0].data, r[1].data);

      // Afterwards it is a new question again.
      final later = api.get('/marketplace/products/', queryParameters: {'category_id': 5, 'page': 1});
      await _settle();
      a.answerAll();
      await later;
      expect(a.calls, hasLength(3));
    });

    test('personal answers are never shared', () async {
      final a = _Adapter();
      final api = ApiClient.withDio(Dio(BaseOptions(baseUrl: 'https://example.test'))..httpClientAdapter = a);
      final both = Future.wait([api.get('/orders/'), api.get('/orders/')]);
      await _settle();
      a.answerAll();
      await both;
      expect(a.calls, hasLength(2));
    });

    test('knows when a refreshed answer says the same', () {
      final a = {'n': 1, 'l': [1, {'x': null}]};
      expect(ApiClient.sameAnswer(a, jsonDecode(jsonEncode(a))), isTrue);
      expect(ApiClient.sameAnswer(a, {'n': 1, 'l': [1, {'x': 2}]}), isFalse);
      expect(ApiClient.sameAnswer(a, {'n': 1, 'm': a['l']}), isFalse);
      expect(ApiClient.sameAnswer([1], [1, 2]), isFalse);
    });
  });

  group('page loader', () {
    testWidgets('skeleton first, the branded picture only when slow, then "Try again"', (tester) async {
      var retries = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SlowLoadGate(embedded: true, skeleton: const Text('shape of the page'), onRetry: () => retries++)),
      ));
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('shape of the page'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('shape of the page'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      await tester.pump(const Duration(seconds: 14));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(retries, 1);
      expect(find.text('shape of the page'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a page that could not load tries again when the internet is back', (tester) async {
      var retries = 0;
      await tester.pumpWidget(RetryWhenOnline(onRetry: () => retries++, child: const SizedBox()));
      BackOnline.announce();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(retries, 1);
      await tester.pumpWidget(const SizedBox());
      BackOnline.announce();
      await tester.pump(const Duration(seconds: 1));
      expect(retries, 1);
    });
  });
}
