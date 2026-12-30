import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../storage/app_cache.dart';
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

  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  /// Call once at start-up, before runApp. Never throws and never waits longer than a few seconds.
  static Future<void> runIfUpdated() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = '${info.version}+${info.buildNumber}';
      final last = await _storage.read(key: _lastRunKey);
      if (last == current) return;
      AppLogger.d('[UPDATE]', 'build changed ($last -> $current): clearing caches');
      await AppCache.instance.clearEverything().timeout(const Duration(seconds: 6), onTimeout: () {});
      await _storage.write(key: _lastRunKey, value: current);
    } catch (e) {
      AppLogger.d('[UPDATE]', 'cache reset skipped: $e');
    }
  }
}
