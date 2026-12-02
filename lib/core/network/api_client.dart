import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/env.dart';
import '../../core/storage/secure_storage.dart';
import '../../features/auth/domain/auth_notifier.dart';
import '../../features/app_update/data/app_version_repository.dart' show AppUpdateStore;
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
  static const _savedPaths = ['/api/settings/homepage/', '/api/catalog/categories/', '/api/marketplace/categories/'];
  static const _savedMaxAge = Duration(days: 7);
  static const _savedFresh = Duration(seconds: 30);
  static final _cacheUpdates = StreamController<String>.broadcast();

  /// Emits the request path whenever a background refresh brought newer data than the saved copy.
  static Stream<String> get cacheUpdates => _cacheUpdates.stream;

  final _refreshing = <String>{};

  static bool _isSaved(String path) => _savedPaths.any(path.startsWith);

  static String _savedKey(String path, Map<String, dynamic>? query) {
    final q = query == null || query.isEmpty
        ? ''
        : (query.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join('&');
    return '$path?$q';
  }

  Future<void> _refreshSaved(String path, Map<String, dynamic>? query, String key, dynamic old) async {
    if (!_refreshing.add(key)) return;
    try {
      final r = await _dio.get<dynamic>(path, queryParameters: query);
      final data = r.data;
      if (r.statusCode == 200 && (data is Map || data is List)) {
        await DiskGetCache.write(key, data);
        if (jsonEncode(data) != jsonEncode(old)) _cacheUpdates.add(path);
      }
    } catch (_) {
      // Keep showing the saved copy.
    } finally {
      _refreshing.remove(key);
    }
  }

  // ── GET ──────────────────────────────────────────────────────────────────
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final full = _normalizePath(path);
    if (options != null || !_isSaved(full)) {
      return _dio.get<T>(full, queryParameters: queryParameters, options: options);
    }
    final key = _savedKey(full, queryParameters);
    final saved = await DiskGetCache.read(key);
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

    if (saved != null) {
      final age = DateTime.now().millisecondsSinceEpoch - saved.savedAt;
      if (age >= 0 && age < _savedMaxAge.inMilliseconds) {
        final answer = fromSaved();
        if (answer != null) {
          if (age > _savedFresh.inMilliseconds) {
            unawaited(_refreshSaved(full, queryParameters, key, saved.body));
          }
          return answer;
        }
      }
    }
    try {
      final r = await _dio.get<T>(full, queryParameters: queryParameters);
      final data = r.data;
      if (r.statusCode == 200 && (data is Map || data is List)) unawaited(DiskGetCache.write(key, data));
      return r;
    } catch (_) {
      final stale = fromSaved();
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
