import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../shared/widgets/app_remote_image.dart';
import '../storage/disk_get_cache.dart';
import '../utils/app_logger.dart';

/// Clears the app's CACHES the first time it runs after an update (an in-place update, no uninstall).
///
/// Android cannot run app code at the moment of install, so the app remembers which build last ran. On the first start
/// of a different build it throws away everything that is only a cached copy of server data, so an update never
/// shows old images, old home layouts or old data that an earlier build left behind.
///
/// NEVER touched (these are the customer's own data, not caches): the login session, cart, selected address, the
/// remembered location, recently viewed, onboarding flag, and the guest cart id. The customer stays signed in.
class UpdateCacheReset {
  UpdateCacheReset._();

  static const _lastRunKey = 'sevo_last_run_build';

  /// Cached copies of server data that live in secure storage (key prefixes).
  static const _cachedKeyPrefixes = ['sevo_home_studio_v1_'];

  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  /// Call once at start-up, before runApp. Never throws and never waits longer than a few seconds.
  static Future<void> runIfUpdated() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = '${info.version}+${info.buildNumber}';
      final last = await _storage.read(key: _lastRunKey);
      if (last == current) return;
      AppLogger.d('[UPDATE]', 'build changed ($last -> $current): clearing caches');
      await _clearCaches().timeout(const Duration(seconds: 6), onTimeout: () {});
      await _storage.write(key: _lastRunKey, value: current);
    } catch (e) {
      AppLogger.d('[UPDATE]', 'cache reset skipped: $e');
    }
  }

  static Future<void> _clearCaches() async {
    // 1. Pictures: the on-disk image cache, and the pictures held in memory.
    try {
      await DefaultCacheManager().emptyCache();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'update_cache_reset:50 $e'); // best-effort; logged in debug builds only
    }
    try {
      await AppRemoteImage.imageCache.emptyCache();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'update_cache_reset:53 $e'); // best-effort; logged in debug builds only
    }
    try {
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'update_cache_reset:58 $e'); // best-effort; logged in debug builds only
    }

    // 2. Cached server data kept in secure storage (home layout and the like). Only the known cache prefixes.
    try {
      final all = await _storage.readAll();
      for (final key in all.keys) {
        if (_cachedKeyPrefixes.any(key.startsWith)) {
          await _storage.delete(key: key);
        }
      }
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'update_cache_reset:68 $e'); // best-effort; logged in debug builds only
    }

    // 2b. The saved copies of public GET answers (home settings, categories).
    try {
      await DiskGetCache.clear();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'update_cache_reset:73 $e'); // best-effort; logged in debug builds only
    }

    // 3. The app's temporary / cache folder (downloaded files, shared images, leftovers).
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (e) {
            AppLogger.d('[SWALLOWED]', 'update_cache_reset:82 $e'); // best-effort; logged in debug builds only
          }
        }
      }
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'update_cache_reset:85 $e'); // best-effort; logged in debug builds only
    }
  }
}
