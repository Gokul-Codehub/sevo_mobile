import 'dart:async';
import 'dart:collection';

/// How the app loads, in one place. Every page, list and request follows these numbers.
class LoadingRules {
  LoadingRules._();

  /// A page shows its skeleton (grey shapes of the page itself) this long; only an unusually slow load goes on to the
  /// branded picture.
  static const Duration skeletonFor = Duration(seconds: 6);

  /// After this long the loader says it is still trying and offers "Try again".
  static const Duration slowAfter = Duration(seconds: 20);

  /// Catalogue requests sent at the same time. More than this only makes them slow each other down on a phone network.
  static const int parallel = 6;

  /// Of those, how many may be "load ahead" requests nobody is waiting for yet.
  static const int quietParallel = 2;

  /// Products asked for at a time in a category list.
  static const int productsPerPage = 48;

  /// The next page of a list is asked for when this many products are left below the customer.
  static const int loadMoreBefore = 12;

  /// The same thing is loaded ahead at most this often.
  static const Duration loadAheadEvery = Duration(minutes: 2);
}

/// One waiting or running request.
class LoadTicket<T> {
  LoadTicket._(this._job, this._quiet, this._hurry);

  final Future<T> Function() _job;
  final void Function(LoadTicket<T>) _hurry;
  final _done = Completer<T>();
  final _waiting = Stopwatch()..start();
  bool _quiet;
  bool _started = false;

  Future<T> get future => _done.future;

  /// The customer is now waiting for this one: move it in front of the load-ahead requests.
  void hurry() => _hurry(this);
}

/// Sends the app's catalogue requests in a sensible order: what the customer is looking at goes first, a few at a time;
/// "load ahead" requests only use capacity that is left over.
class LoadQueue {
  LoadQueue({
    this.parallel = LoadingRules.parallel,
    this.quietParallel = LoadingRules.quietParallel,
    this.slotLimit = const Duration(seconds: 4),
    this.quietPatience = const Duration(seconds: 2),
  });

  final int parallel;
  final int quietParallel;

  /// A request slower than this no longer holds the others up (it carries on by itself).
  final Duration slotLimit;

  /// A quiet request never waits longer than this behind visible ones once a place is free.
  final Duration quietPatience;

  final _visible = Queue<LoadTicket<Object?>>();
  final _quiet = Queue<LoadTicket<Object?>>();
  int _running = 0;
  int _runningQuiet = 0;

  int get waiting => _visible.length + _quiet.length;

  LoadTicket<T> add<T>(Future<T> Function() job, {bool quiet = false}) {
    // Runs in the caller's own zone even when a place comes free much later.
    final ticket = LoadTicket<T>._(Zone.current.bindCallback(job), quiet, _hurry);
    (quiet ? _quiet : _visible).add(ticket);
    _next();
    return ticket;
  }

  void _hurry(LoadTicket<Object?> ticket) {
    if (ticket._started || !ticket._quiet) return;
    ticket._quiet = false;
    _quiet.remove(ticket);
    _visible.add(ticket);
    _next();
  }

  void _next() {
    while (_running < parallel) {
      final quietReady = _quiet.isNotEmpty && _runningQuiet < quietParallel;
      final quietWaitedLong = quietReady && _quiet.first._waiting.elapsed > quietPatience;
      if (_visible.isNotEmpty && !quietWaitedLong) {
        _start(_visible.removeFirst());
      } else if (quietReady) {
        _start(_quiet.removeFirst());
      } else {
        return;
      }
    }
  }

  void _start(LoadTicket<Object?> ticket) {
    ticket._started = true;
    final quiet = ticket._quiet;
    _running++;
    if (quiet) _runningQuiet++;
    var held = true;
    void release() {
      if (!held) return;
      held = false;
      _running--;
      if (quiet) _runningQuiet--;
      _next();
    }

    final timer = Timer(slotLimit, release);
    void end() {
      timer.cancel();
      release();
    }

    Future<Object?>.sync(ticket._job).then(
      (value) {
        ticket._done.complete(value);
        end();
      },
      onError: (Object e, StackTrace st) {
        ticket._done.completeError(e, st);
        end();
      },
    );
  }
}

/// Gets the next likely thing ready while the customer is still looking at this one.
class LoadAhead {
  LoadAhead._();

  static const _zoneKey = #sevoLoadAhead;

  /// True inside [run] / [quietly]: requests made here give way to the ones the customer is waiting for.
  static bool get active => Zone.current[_zoneKey] == true;

  /// Requests made by [body] (now or after its awaits) go behind everything the customer is waiting for.
  static T quietly<T>(T Function() body) => runZoned(body, zoneValues: const {_zoneKey: true});

  static final _last = <String, DateTime>{};

  /// Loads [body] quietly, at most once per [LoadingRules.loadAheadEvery] for the same [key]. Never throws.
  static void run(String key, Future<Object?> Function() body, {DateTime Function() clock = DateTime.now}) {
    final now = clock();
    final last = _last[key];
    if (last != null && now.difference(last) < LoadingRules.loadAheadEvery) return;
    if (_last.length > 200) _last.clear();
    _last[key] = now;
    unawaited(quietly(() async {
      try {
        await body();
      } catch (_) {
        _last.remove(key); // not ready after all: may be tried again
      }
    }));
  }

  static void reset() => _last.clear();
}

/// Tells pages that failed because there was no internet that it is back, so they load by themselves.
class BackOnline {
  BackOnline._();
  static final _signal = StreamController<void>.broadcast();
  static Stream<void> get stream => _signal.stream;
  static void announce() => _signal.add(null);
}
