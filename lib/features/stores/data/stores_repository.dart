import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/app_cache.dart';
import '../../../core/utils/app_logger.dart';
import 'store_icon_cache.dart';

/// One grocery category inside a Store.
class StoreCategory {
  const StoreCategory({required this.id, required this.name, this.slug = '', this.image = ''});

  final String id;
  final String name;
  final String slug;
  final String image;

  int? get intId => int.tryParse(id);

  factory StoreCategory.fromJson(Map<String, dynamic> j) => StoreCategory(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        slug: (j['slug'] ?? '').toString(),
        image: (j['image'] ?? '').toString(),
      );
}

/// A themed mini-storefront (Pooja Store, Gift Store ...) created by the Super Admin. The server only sends stores that
/// are switched on, inside their date window, allowed for this customer and holding sellable products.
class StoreInfo {
  const StoreInfo({
    required this.slug,
    required this.name,
    this.iconUrl = '',
    this.tint = const Color(0xFFE8F5E9),
    this.coverUrl = '',
    this.hasPage = false,
    this.badgeText = '',
    this.badgeColor,
    this.categories = const [],
  });

  final String slug;
  final String name;
  final String iconUrl;
  final Color tint;
  final String coverUrl;

  /// True when the admin published a Home Studio page for this store; otherwise the app builds a default page.
  final bool hasPage;

  /// Optional small tag on this store's tab (e.g. "New"); empty = none. Colour null = the app's default red.
  final String badgeText;
  final Color? badgeColor;
  final List<StoreCategory> categories;

  /// Home Studio page key of this store's own home page.
  String get pageKey => 'store_$slug';

  static Color _tint(dynamic raw) {
    final s = (raw ?? '').toString().replaceFirst('#', '').trim();
    final v = s.length == 6 ? int.tryParse(s, radix: 16) : null;
    return v == null ? const Color(0xFFE8F5E9) : Color(0xFF000000 | v);
  }

  static Color? _optionalColor(dynamic raw) {
    final s = (raw ?? '').toString().replaceFirst('#', '').trim();
    final v = s.length == 6 ? int.tryParse(s, radix: 16) : null;
    return v == null ? null : Color(0xFF000000 | v);
  }

  factory StoreInfo.fromJson(Map<String, dynamic> j) => StoreInfo(
        slug: (j['slug'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        iconUrl: (j['icon_url'] ?? '').toString(),
        tint: _tint(j['tint']),
        coverUrl: (j['cover_url'] ?? '').toString(),
        hasPage: j['has_page'] == true,
        badgeText: (j['badge_text'] ?? '').toString().trim(),
        badgeColor: _optionalColor(j['badge_color']),
        categories: j['categories'] is List
            ? (j['categories'] as List)
                .whereType<Map>()
                .map((m) => StoreCategory.fromJson(Map<String, dynamic>.from(m)))
                .where((c) => c.id.isNotEmpty)
                .toList()
            : const [],
      );
}

Map<String, dynamic>? _unwrap(dynamic body) {
  if (body is! Map) return null;
  return Map<String, dynamic>.from(body);
}

const _storesCacheKey = 'sevo_stores_v1';

/// The newest store list seen in this app session. Reading the phone's secure storage can take a few hundred ms on
/// some phones, so only the first load of a session does it; every later refresh starts from this copy.
({List<StoreInfo> stores, String raw})? _memoryStores;
const _secure = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

({List<StoreInfo> stores, String raw}) _parseStores(String raw) {
  final decoded = jsonDecode(raw);
  final list = decoded is List ? decoded : const [];
  final stores = list
      .whereType<Map>()
      .map((m) => StoreInfo.fromJson(Map<String, dynamic>.from(m)))
      .where((s) => s.slug.isNotEmpty && s.name.isNotEmpty)
      .toList();
  return (stores: stores, raw: raw);
}

/// The last store list this phone received, so the tabs can be drawn the instant Home opens (no wait for the network).
Future<({List<StoreInfo> stores, String raw})?> _readSavedStores() async {
  try {
    final raw = await _secure.read(key: _storesCacheKey);
    if (raw == null || raw.isEmpty) return null;
    return _parseStores(raw);
  } catch (_) {
    return null;
  }
}

/// Gets the tabs' icons ready, so they are drawn together with the names.
Future<void> _warmIcons(List<StoreInfo> stores) => StoreIconCache.instance.warm([for (final s in stores) s.iconUrl]);

Future<void> _saveStores(String raw) async {
  try {
    await _secure.write(key: _storesCacheKey, value: raw);
  } catch (e) {
    AppLogger.d('[Stores]', 'could not save list: $e');
  }
}

/// Network fetch of the live store list; null on any failure.
Future<({List<StoreInfo> stores, String raw})?> _fetchStores(ApiClient api) async {
  try {
    final res = await api.get('/stores/').timeout(const Duration(seconds: 7));
    final data = _unwrap(res.data)?['data'];
    if (data is! List) {
      AppLogger.d('[Stores]', 'unexpected list payload: ${res.data.runtimeType}');
      return null;
    }
    return _parseStores(jsonEncode(data));
  } catch (e) {
    AppLogger.d('[Stores]', 'list failed: $e');
    return null;
  }
}

/// Stores for the tab bar. Never throws: a failure means "no stores" (the bar simply is not shown).
///
/// Fast path: the list saved on this phone is returned at once and the network answer is applied quietly when it
/// differs, so the tabs are there the moment Home opens instead of after a round trip. The very first run (nothing
/// saved yet) waits for the network once. Refreshes every 2 minutes so a store switched on in the admin reaches
/// phones that are already open.
final storesProvider = FutureProvider<List<StoreInfo>>((ref) async {
  ref.keepAlive();
  AppCache.inMemory['stores'] = () => _memoryStores = null;
  final timer = Timer(const Duration(minutes: 2), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  var disposed = false;
  ref.onDispose(() => disposed = true);

  // Start the network request first: reading the saved copy must not delay it.
  final fetch = _fetchStores(ref.watch(apiClientProvider));
  // Already seen in this app session (a refresh, or the splash got there first): no storage read at all.
  final saved = _memoryStores ?? await _readSavedStores();

  if (saved == null) {
    final fresh = await fetch;
    if (fresh == null) return const [];
    _memoryStores = fresh;
    unawaited(_warmIcons(fresh.stores));
    await _saveStores(fresh.raw);
    AppLogger.d('[Stores]', 'loaded ${fresh.stores.length} store(s): ${fresh.stores.map((s) => s.slug).join(', ')}');
    return fresh.stores;
  }

  unawaited(_warmIcons(saved.stores));
  unawaited(fetch.then((fresh) async {
    if (fresh == null || disposed || fresh.raw == saved.raw) return;
    // A new or changed icon is fetched first, so the tabs change in one go.
    await _warmIcons(fresh.stores).timeout(const Duration(seconds: 3), onTimeout: () {});
    if (disposed) return;
    _memoryStores = fresh;
    await _saveStores(fresh.raw);
    if (!disposed) ref.invalidateSelf(); // the next run returns the new list straight from the saved copy
  }));
  _memoryStores ??= saved;
  return saved.stores;
});

/// Which store tab is open on Home. null = "All" (the normal Home page).
final selectedStoreSlugProvider = StateProvider<String?>((ref) => null);

/// The store whose tab is open, or null when "All" is open or that store is no longer offered (switched off, ended,
/// out of stock): Home then quietly falls back to "All".
final activeStoreProvider = Provider<StoreInfo?>((ref) {
  final slug = ref.watch(selectedStoreSlugProvider);
  if (slug == null) return null;
  final stores = ref.watch(storesProvider).valueOrNull ?? const <StoreInfo>[];
  for (final s in stores) {
    if (s.slug == slug) return s;
  }
  return null;
});

/// One store with its live categories, or null when it is not available (switched off, ended, no products). Any other
/// problem (no internet, slow server) is an error: the page then says it could not load and tries again, instead of
/// claiming the store has closed until the app is restarted.
final storeDetailProvider = FutureProvider.family<StoreInfo?, String>((ref, slug) async {
  try {
    final res = await ref.watch(apiClientProvider).get('/stores/$slug/').timeout(const Duration(seconds: 7));
    final data = _unwrap(res.data)?['data'];
    if (data is! Map) return null;
    return StoreInfo.fromJson(Map<String, dynamic>.from(data));
  } catch (e) {
    AppLogger.d('[Stores]', 'detail $slug failed: $e');
    if (e is DioException && e.response?.statusCode == 404) return null;
    // Nobody may be on this store's page right now (it is loaded ahead), so forget the failure after a moment.
    final forget = Timer(const Duration(seconds: 10), ref.invalidateSelf);
    ref.onDispose(forget.cancel);
    final reason = e is DioException ? e.error : null;
    if (reason is ApiError) throw reason; // with its plain wording for the customer
    rethrow;
  }
});
