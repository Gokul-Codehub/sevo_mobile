import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';
import 'disk_get_cache.dart';
import 'secure_storage.dart';
import 'video_store.dart';

/// The one place that decides what the app keeps as a copy, how much of it, and when it goes.
///
/// | What                                   | Kept                                   | Goes                                   |
/// |----------------------------------------|----------------------------------------|----------------------------------------|
/// | Pictures of shop, services, banners    | [pictures]: 1000 files, 30 days        | app update, admin, "Free up space"     |
/// | Pictures of people and their homes     | [personalPictures]: 120 files, 7 days  | sign-out, and all of the above         |
/// | Banner videos                          | [VideoStore]: 6 files, 40 MB           | app update, admin, "Free up space"     |
/// | Server answers (home, categories ...)  | DiskGetCache, limits per address       | sign-in / sign-out, and all of the above |
/// | Decoded pictures in memory             | [memoryLimitMb], by screen size        | app in the background, memory short    |
/// | Opened invoices, notification pictures | one day                                | sign-out, and all of the above         |
///
/// Never touched from here: the login, cart, addresses, language and other choices of the customer.
class AppCache with WidgetsBindingObserver {
  AppCache._();
  static final AppCache instance = AppCache._();

  static final CacheManager pictures =
      CacheManager(Config('sevoImages', stalePeriod: const Duration(days: 30), maxNrOfCacheObjects: 1000));

  /// Faces and photos taken at a customer's home: apart from the shop's pictures, so signing out can remove them.
  static final CacheManager personalPictures =
      CacheManager(Config('sevoPersonalImages', stalePeriod: const Duration(days: 7), maxNrOfCacheObjects: 120));

  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static const _adminVersionKey = 'sevo_cache_version';

  /// Saved copies in secure storage that depend on who is signed in (pages and stores can be "signed-in only").
  static const _audienceKeys = ['sevo_home_studio_v1_', 'sevo_stores_v1'];

  /// What the person did or typed. The cart and the address in use are removed by [SecureStorage.clearAll] itself.
  static const _personKeys = ['sevo_recent_searches_', 'calservices_addresses_cache'];

  /// Copies held in memory by a feature, by name; called whenever the saved copies are dropped.
  static final Map<String, void Function()> inMemory = {};

  /// Set by the banner player: closes the videos nobody is looking at.
  static void Function()? releaseIdleVideos;

  bool _started = false;
  int _adminMemoryMb = 0;

  /// Call once at start-up. Quick; the tidying runs later, when Home has long been shown.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    SecureStorage.onSignedOut = forgetPerson;
    _applyMemoryLimit();
    unawaited(VideoStore.instance.load());
    Timer(const Duration(seconds: 15), () => unawaited(tidyTemporaryFiles()));
  }

  // ── Memory ────────────────────────────────────────────────────────────────

  /// Room for about ten full screens of pictures: a small phone gets less, a big one more. Flutter's own fixed 100 MB is
  /// too much for a cheap phone, and Android then closes the app in the background - also in the middle of a payment.
  static int memoryLimitMb(double physicalWidth, double physicalHeight) {
    final screens = physicalWidth * physicalHeight * 4 * 10 / (1024 * 1024);
    return screens <= 0 ? 80 : screens.round().clamp(48, 140);
  }

  void _applyMemoryLimit() {
    try {
      final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
      final mb = _adminMemoryMb > 0
          ? _adminMemoryMb.clamp(32, 300)
          : memoryLimitMb(view?.physicalSize.width ?? 0, view?.physicalSize.height ?? 0);
      PaintingBinding.instance.imageCache.maximumSizeBytes = mb * 1024 * 1024;
    } catch (e) {
      AppLogger.d('[Cache]', 'memory limit not set: $e');
    }
  }

  @override
  void didChangeMetrics() => _applyMemoryLimit(); // the screen size is not known in the very first moments

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused) return;
    // In the background: keep a third of the pictures (the ones used last), so the app is not the first to be closed.
    final cache = PaintingBinding.instance.imageCache;
    final limit = cache.maximumSizeBytes;
    cache.maximumSizeBytes = limit ~/ 3; // drops the oldest at once
    cache.maximumSizeBytes = limit;
    releaseIdleVideos?.call();
  }

  @override
  void didHaveMemoryPressure() => releaseIdleVideos?.call(); // Flutter drops the pictures by itself

  // ── Clearing ──────────────────────────────────────────────────────────────

  /// Another account, or none: what was saved for the previous one must not be shown.
  Future<void> forgetAudience() async {
    await _try('answers', DiskGetCache.clear);
    await _try('saved pages', () => _deleteKeys(_audienceKeys));
    for (final forget in [...inMemory.values]) {
      forget();
    }
  }

  /// Signed out: also everything personal.
  Future<void> forgetPerson() async {
    await forgetAudience();
    await _try('personal keys', () => _deleteKeys(_personKeys));
    await _try('personal pictures', personalPictures.emptyCache);
    await tidyTemporaryFiles(olderThan: Duration.zero);
    PaintingBinding.instance.imageCache.clear();
  }

  /// Every copy. The app keeps working and gets things again as they are needed.
  Future<void> clearEverything() async {
    await _try('pictures', pictures.emptyCache);
    await _try('personal pictures', personalPictures.emptyCache);
    await _try('older pictures', DefaultCacheManager().emptyCache); // used by earlier versions of the app
    await _try('videos', VideoStore.instance.clear);
    await tidyTemporaryFiles(olderThan: Duration.zero);
    await forgetAudience();
    PaintingBinding.instance.imageCache.clear();
  }

  /// The admin raised "cache_version": every phone drops its copies once. Returns true when it did.
  Future<bool> applyAdminVersion(int version) async {
    try {
      final seen = int.tryParse(await _storage.read(key: _adminVersionKey) ?? '');
      if (seen != null && version <= seen) return false;
      if (seen != null) await clearEverything(); // a fresh install has nothing old to drop
      await _storage.write(key: _adminVersionKey, value: '$version');
      return seen != null;
    } catch (e) {
      AppLogger.d('[Cache]', 'admin version not applied: $e');
      return false;
    }
  }

  void setAdminMemory(int mb) {
    if (mb == _adminMemoryMb) return;
    _adminMemoryMb = mb;
    _applyMemoryLimit();
  }

  /// Files the app wrote to look at once: opened invoices, notification pictures. Folders belong to the picture caches,
  /// which keep themselves tidy.
  Future<void> tidyTemporaryFiles({Duration olderThan = const Duration(days: 1)}) => _try('temporary files', () async {
        final cutoff = DateTime.now().subtract(olderThan);
        await for (final f in (await getTemporaryDirectory()).list(followLinks: false)) {
          if (f is! File) continue;
          final name = f.uri.pathSegments.last.toLowerCase();
          if (!const ['.pdf', '.jpg', '.jpeg', '.png', '.webp'].any(name.endsWith)) continue;
          await _try(name, () async {
            if ((await f.stat()).modified.isBefore(cutoff)) await f.delete();
          });
        }
      });

  /// How much room the copies take on the phone, in bytes.
  Future<int> size() async {
    var total = 0;
    await _try('size', () async {
      final support = await getApplicationSupportDirectory();
      final sep = Platform.pathSeparator;
      for (final dir in [
        await getTemporaryDirectory(),
        Directory('${support.path}${sep}api_get_cache'),
        Directory('${support.path}$sep${VideoStore.folder}'),
      ]) {
        if (!await dir.exists()) continue;
        await for (final f in dir.list(recursive: true, followLinks: false)) {
          if (f is File) {
            try {
              total += await f.length();
            } catch (_) {} // removed meanwhile
          }
        }
      }
    });
    return total;
  }

  Future<void> _deleteKeys(List<String> prefixes) async {
    final all = await _storage.readAll();
    for (final key in all.keys.where((k) => prefixes.any(k.startsWith)).toList()) {
      await _storage.delete(key: key);
    }
  }

  static Future<void> _try(String what, Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      AppLogger.d('[Cache]', '$what: $e'); // a copy that stays is no reason to stop
    }
  }
}
