import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/foundation/foundation_controller.dart' show remoteConfigProvider;
import '../../../shared/widgets/app_remote_image.dart';

/// The 14:5 banner at the top of the Pre-order page: why to pre-order and how it works. The admin can switch it off or
/// replace the picture (Mobile foundation > Remote settings, preorder_banner_*); without one the built-in picture shows,
/// also while offline.
class PreBookPageBanner extends ConsumerWidget {
  const PreBookPageBanner({super.key});

  static const double ratio = 14 / 5;
  static const String builtIn = 'assets/images/preorder_page_banner.webp';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(remoteConfigProvider);
    if (!config.boolSetting('preorder_banner_enabled')) return const SizedBox.shrink();
    final url = config.stringSetting('preorder_banner_image').trim();
    final own = Image.asset(
      builtIn,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Semantics(
        image: true,
        // The admin's own picture may say something else, so only the built-in one is read out in full.
        label: url.isEmpty
            ? 'Why pre-order? Book today, get it on the day you need. For bulk orders and sold-out items. '
                'One, pick your items. Two, choose day and time. Three, pay online.'
            : 'Pre-order banner',
        excludeSemantics: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: AspectRatio(
            aspectRatio: ratio,
            child: url.startsWith('https://')
                ? CachedNetworkImage(
                    imageUrl: url,
                    cacheManager: AppRemoteImage.imageCache,
                    fit: BoxFit.cover,
                    placeholder: (_, __) => const ColoredBox(color: Color(0xFFDDF3D8)),
                    errorWidget: (_, __, ___) => own,
                  )
                : own,
          ),
        ),
      ),
    );
  }
}
