import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/catalog/data/marketplace_catalog_repository.dart' show marketplaceCategoryTreeProvider;
import '../../features/catalog/domain/catalog_providers.dart' show categoriesProvider;
import '../../features/home/data/homepage_repository.dart' show homepageConfigProvider;
import 'api_client.dart';
import '../utils/app_logger.dart';

/// Read once at start-up. When a background refresh finds newer home settings or categories than the saved copy the
/// phone opened with, the matching provider is reloaded (it then reads the fresh saved copy, no second network trip),
/// keeping what is on screen until the new data is ready.
final savedDataRefreshProvider = Provider<void>((ref) {
  final sub = ApiClient.cacheUpdates.listen((path) {
    try {
      if (path.contains('/settings/homepage/')) ref.invalidate(homepageConfigProvider);
      if (path.contains('/catalog/categories/')) ref.invalidate(categoriesProvider);
      if (path.contains('/marketplace/categories/')) ref.invalidate(marketplaceCategoryTreeProvider);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'saved_data_refresh:15 $e'); // best-effort; logged in debug builds only
    }
  });
  ref.onDispose(sub.cancel);
});
