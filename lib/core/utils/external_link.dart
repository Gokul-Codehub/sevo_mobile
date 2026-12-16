import 'package:url_launcher/url_launcher.dart';

import 'app_logger.dart';

/// Links a push notification may open OUTSIDE the app: websites and the Play Store / App Store.
/// Anything else (javascript:, intent:, file:, tel: ...) is refused.
const _externalSchemes = {'https', 'http', 'market', 'itms-apps'};

bool isExternalLink(String? value) {
  if (value == null) return false;
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !_externalSchemes.contains(uri.scheme.toLowerCase())) return false;
  if (uri.scheme == 'https' || uri.scheme == 'http') return uri.host.isNotEmpty;
  return true;
}

/// Opens a link from [isExternalLink] in the browser or store app. Never throws.
Future<void> openExternalLink(String value) async {
  final raw = value.trim();
  if (!isExternalLink(raw)) return;
  final uri = Uri.parse(raw);
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (e) {
    AppLogger.d('external_link', 'launch failed: $e');
  }
  // market://details?id=... without the Play Store app: use the website form of the same page.
  if (uri.scheme == 'market') {
    try {
      await launchUrl(Uri.https('play.google.com', '/store/apps/details', uri.queryParameters), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}
