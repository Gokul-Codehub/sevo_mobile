import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/env.dart';
import '../../core/storage/secure_storage.dart';
import '../../features/auth/domain/auth_notifier.dart';
import '../../features/app_update/data/app_version_repository.dart' show AppUpdateStore;
import '../loading/load_queue.dart';
import '../storage/disk_get_cache.dart';
import '../analytics/performance_monitor.dart';
import 'auth_interceptor.dart';
import 'error_interceptor.dart';
import 'logging_interceptor.dart';
import 'retry_interceptor.dart';
import 'session_interceptors.dart';

/// Singleton Dio client for CalServices API.
/// All HTTP requests go through this client — never instantiate Dio elsewhere.
class ApiClient {
  ApiClient._build({
    required SecureStorage storage,
    VoidCallback? onAuthFailure,
  }) {
    _dio = Dio(
      BaseOptions(
        baseUrl: Env.mediaBaseUrl,
        // Shorter than before (was 30 s each): a stalled request now fails after 10 / 20 s, so the retry interceptor
        // (0.5 s, 1.5 s, 4.5 s back-offs) gets a real chance instead of one request hanging for half a minute.
        // Uploads keep 30 s of send time. The remote settings (applyTimeouts) can still override all three.
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 30),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _dio.interceptors.addAll([
      // Server ended this session: sign out, no token refresh (must run before AuthInterceptor).
      SessionRevokedInterceptor(storage: storage, onRevoked: onAuthFailure),
      DeviceIdInterceptor(AppUpdateStore().installId),
      AuthInterceptor(
        storage: storage,
        dio: _dio,
        onAuthFailure: onAuthFailure,
      ),
      // Retries GET/HEAD (and writes with an Idempotency-Key) on network/gateway errors, with back-off.
      RetryInterceptor(dio: _dio),
      // API latency per endpoint template in Firebase Performance (no-op until Firebase is up).
      PerformanceInterceptor(),
      ErrorInterceptor(),
      if (kDebugMode) LoggingInterceptor(),
    ]);
  }

  factory ApiClient.create(SecureStorage storage, {VoidCallback? onAuthFailure}) =>
      ApiClient._build(storage: storage, onAuthFailure: onAuthFailure);

  /// Testing constructor allowing mock/recording Dio instance injection.
  ApiClient.withDio(Dio dio) : _dio = dio;

  late final Dio _dio;

  Dio get dio => _dio;

  /// Applies the server-controlled timeouts (remote settings). Out-of-range values are ignored, so a
  /// bad admin entry can never make every request time out instantly or hang for minutes.
  void applyTimeouts({int? connectSeconds, int? receiveSeconds, int? uploadSeconds}) {
    bool ok(int? v) => v != null && v >= 5 && v <= 120;
    if (ok(connectSeconds)) _dio.options.connectTimeout = Duration(seconds: connectSeconds!);
    if (ok(receiveSeconds)) _dio.options.receiveTimeout = Duration(seconds: receiveSeconds!);
    if (ok(uploadSeconds)) _dio.options.sendTimeout = Duration(seconds: uploadSeconds!);
  }

  static String _normalizePath(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    var p = path.trim();
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    if (p.startsWith('api/')) {
      p = p.substring(4);
    }
    return '/api/$p';
  }

  // ── Saved copy of a few public answers (stale-while-revalidate) ───────────
  // The home settings and the category list are the same for everyone and change rarely. A copy is kept on the phone's
  // disk; a cold start answers from it at once and refreshes in the background (see [cacheUpdates]), so closing the app
  // completely no longer means waiting for the whole network round trip again.
  //
  // Every saved path has its own limits. [fresh]: younger than this the saved copy is used without asking the server.
  // [maxStale]: older than this the saved copy is never shown first (the customer waits for the server instead).
  // In between the saved copy is shown at once and refreshed in the background. Prices and stock change quickly, so
  // product lists, product pages and combos may be shown at most 5-10 minutes old; the cart and checkout always ask the
  // server for the real price and stock. Never saved: anything personal (cart, orders, payments, wallet), delivery
  // slots, quotes and reviews.
  static const _policies = <_SavedPolicy>[
    _SavedPolicy('/api/settings/homepage/', Duration(seconds: 30), Duration(days: 7)),
    _SavedPolicy('/api/catalog/categories/', Duration(seconds: 30), Duration(days: 7)),
    _SavedPolicy('/api/marketplace/categories/', Duration(seconds: 30), Duration(days: 7)),
    _SavedPolicy('/api/home/pages/', Duration(seconds: 45), Duration(hours: 12)),
    _SavedPolicy('/api/marketplace/products/', Duration(seconds: 45), Duration(minutes: 5)),
    _SavedPolicy('/api/marketplace/baskets/', Duration(seconds: 60), Duration(minutes: 10)),
    _SavedPolicy('/api/catalog/services/', Duration(seconds: 60), Duration(minutes: 30)),
    _SavedPolicy('/api/settings/catalog/public/packages/', Duration(minutes: 2), Duration(hours: 1)),
    // One store's details. The list itself (/api/stores/) keeps its own saved copy, see stores_repository.dart.
    _SavedPolicy('/api/stores/', Duration(seconds: 60), Duration(minutes: 10)),
  ];
  static const _neverSaved = ['review', 'delivery-slots', 'quote', 'cart', 'order', 'payment', 'wallet', 'nocache'];
  // When the network fails the saved copy is still better than an error page (for at most this long, or the path's own limit).
  static const _offlineMaxAge = Duration(days: 1);
  static int _bypassUntilMs = 0;

  /// Pull-to-refresh and "back to the app after a while" call this: for the next few seconds every read skips the saved
  /// copy and asks the server (the fresh answer is still saved for next time).
  static void bypassSaved([Duration window = const Duration(seconds: 6)]) {
    _bypassUntilMs = DateTime.now().millisecondsSinceEpoch + window.inMilliseconds;
  }

  static final _cacheUpdates = StreamController<String>.broadcast();

  /// Emits the request path whenever a background refresh brought newer data than the saved copy.
  static Stream<String> get cacheUpdates => _cacheUpdates.stream;

  final _refreshing = <String>{};

  static _SavedPolicy? _policyFor(String path) {
    final lower = path.toLowerCase();
    if (_neverSaved.any(lower.contains) || path == '/api/stores/') return null;
    for (final p in _policies) {
      if (path.startsWith(p.prefix)) return p;
    }
    return null;
  }

  static String _savedKey(String path, Map<String, dynamic>? query) {
    final q = query == null || query.isEmpty
        ? ''
        : (query.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join('&');
    return '$path?$q';
  }

  Future<void> _refreshSaved(String path, Map<String, dynamic>? query, String key, dynamic old) async {
    if (!_refreshing.add(key)) return;
    try {
      final r = await _ask(path, query, key, fresh: true, quiet: true);
      final data = r.data;
      if (r.statusCode == 200 && (data is Map || data is List)) {
        await DiskGetCache.write(key, data);
        if (!sameAnswer(data, old)) _cacheUpdates.add(path);
      }
    } catch (_) {
      // Keep showing the saved copy.
    } finally {
      _refreshing.remove(key);
    }
  }

  /// Whether two decoded answers say the same. Stops at the first difference and builds nothing (comparing the two as
  /// text froze the screen for a moment on a long product list).
  @visibleForTesting
  static bool sameAnswer(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final e in a.entries) {
        if (!b.containsKey(e.key) || !sameAnswer(e.value, b[e.key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!sameAnswer(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  // ── Sending ──────────────────────────────────────────────────────────────
  // Catalogue requests go through one queue: what the customer is looking at first, a few at a time. Home, a list and a
  // background refresh often want the very same thing at the same moment; then it is sent once and shared.
  final _queue = LoadQueue();
  final _asking = <String, LoadTicket<Response<dynamic>>>{};

  /// [fresh]: asked for on purpose (pull to refresh), so only another fresh request may answer it.
  Future<Response<dynamic>> _ask(String path, Map<String, dynamic>? query, String key, {required bool fresh, required bool quiet}) {
    final id = fresh ? '!$key' : key;
    final running = _asking['!$key'] ?? (fresh ? null : _asking[key]);
    if (running != null) {
      if (!quiet) running.hurry();
      return running.future;
    }
    final ticket = _queue.add(() => _dio.get<dynamic>(path, queryParameters: query), quiet: quiet);
    _asking[id] = ticket;
    return ticket.future.whenComplete(() => _asking.remove(id));
  }

  static Response<T> _as<T>(Response<dynamic> r) => r is Response<T>
      ? r
      : Response<T>(
          data: r.data as T?,
          requestOptions: r.requestOptions,
          statusCode: r.statusCode,
          statusMessage: r.statusMessage,
          headers: r.headers,
          extra: r.extra,
          isRedirect: r.isRedirect,
          redirects: r.redirects,
        );

  // ── GET ──────────────────────────────────────────────────────────────────
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final full = _normalizePath(path);
    final policy = options != null ? null : _policyFor(full);
    if (policy == null || (queryParameters?.containsKey('nocache') ?? false)) {
      return _dio.get<T>(full, queryParameters: queryParameters, options: options);
    }
    final key = _savedKey(full, queryParameters);
    final saved = await DiskGetCache.read(key);
    final skipSaved = DateTime.now().millisecondsSinceEpoch < _bypassUntilMs;
    Response<T>? fromSaved() {
      if (saved == null) return null;
      try {
        return Response<T>(
          data: saved.body as T,
          statusCode: 200,
          requestOptions: RequestOptions(path: full, queryParameters: queryParameters),
        );
      } catch (_) {
        return null;
      }
    }

    if (saved != null && !skipSaved) {
      final age = DateTime.now().millisecondsSinceEpoch - saved.savedAt;
      if (age >= 0 && age < policy.maxStale.inMilliseconds) {
        final answer = fromSaved();
        if (answer != null) {
          if (age > policy.fresh.inMilliseconds) {
            unawaited(_refreshSaved(full, queryParameters, key, saved.body));
          }
          return answer;
        }
      }
    }
    try {
      final r = await _ask(full, queryParameters, key, fresh: skipSaved, quiet: LoadAhead.active);
      final data = r.data;
      if (r.statusCode == 200 && (data is Map || data is List)) unawaited(DiskGetCache.write(key, data));
      return _as<T>(r);
    } catch (_) {
      final limit = policy.maxStale > _offlineMaxAge ? policy.maxStale : _offlineMaxAge;
      final age = saved == null ? -1 : DateTime.now().millisecondsSinceEpoch - saved.savedAt;
      final stale = age >= 0 && age < limit.inMilliseconds ? fromSaved() : null;
      if (stale != null) return stale;
      rethrow;
    }
  }

  // ── POST ─────────────────────────────────────────────────────────────────
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) =>
      _dio.post<T>(
        _normalizePath(path),
        data: data,
        queryParameters: queryParameters,
        options: options,
      );

  // ── PUT ──────────────────────────────────────────────────────────────────
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) =>
      _dio.put<T>(
        _normalizePath(path),
        data: data,
        queryParameters: queryParameters,
        options: options,
      );

  // ── PATCH ────────────────────────────────────────────────────────────────
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Options? options,
  }) =>
      _dio.patch<T>(_normalizePath(path), data: data, options: options);

  // ── DELETE ───────────────────────────────────────────────────────────────
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Options? options,
  }) =>
      _dio.delete<T>(_normalizePath(path), data: data, options: options);
}

/// How long a saved answer for one path prefix counts as fresh, and how old it may be and still be shown first.
class _SavedPolicy {
  const _SavedPolicy(this.prefix, this.fresh, this.maxStale);
  final String prefix;
  final Duration fresh;
  final Duration maxStale;
}

// ── Provider ────────────────────────────────────────────────────────────────
final apiClientProvider = Provider<ApiClient>((ref) {
  final storage = ref.watch(secureStorageProvider);
  return ApiClient._build(
    storage: storage,
    // On refresh failure: immediately emit AuthUnauthenticated so the router
    // guard redirects to login instead of silently showing "Session expired".
    onAuthFailure: () {
      try {
        ref.read(authProvider.notifier).forceUnauthenticated();
      } catch (_) {
        // Provider may be disposed during teardown — safe to ignore
      }
    },
  );
});
