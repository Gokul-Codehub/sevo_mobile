import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/app_remote_image.dart';
import '../../home/data/home_studio_repository.dart';
import '../../home/presentation/widgets/studio_title.dart';
import '../data/stores_repository.dart';

/// Where a store opens. One place, so the row, links and tests agree.
String storePath(String slug) => '/stores/${Uri.encodeComponent(slug)}';

/// "Store Shortcuts" Home Studio section: a sideways row of round store icons right under the search bar.
/// The stores come live from the server (switched on, in their date window, with products), so the admin adds or
/// removes one without an app update. Draws nothing - not even a gap - when no store is live.
class StoreShortcutsRow extends ConsumerWidget {
  const StoreShortcutsRow({super.key, required this.section});

  final StudioSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stores = ref.watch(storesProvider).valueOrNull ?? const <StoreInfo>[];
    if (stores.isEmpty) return const SizedBox.shrink();

    final round = section.settings['shape']?.toString() != 'rounded_square';
    final labels = section.flag('show_labels', fallback: true);
    final title = section.title.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty || section.titleImage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: StudioTitle(
                text: title,
                imageUrl: section.titleImage,
                font: section.titleFont,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.navy),
              ),
            ),
          SizedBox(
            height: labels ? 94 : 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: stores.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, i) => _StoreShortcut(store: stores[i], round: round, showLabel: labels),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreShortcut extends StatelessWidget {
  const _StoreShortcut({required this.store, required this.round, required this.showLabel});

  final StoreInfo store;
  final bool round;
  final bool showLabel;

  static const double _size = 62;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(round ? _size / 2 : 18);
    return Semantics(
      button: true,
      label: store.name,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push(storePath(store.slug)),
        child: SizedBox(
          width: 72,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: _size,
                height: _size,
                decoration: BoxDecoration(color: store.tint, borderRadius: radius),
                clipBehavior: Clip.antiAlias,
                child: store.iconUrl.isEmpty
                    ? const Icon(Icons.storefront_rounded, color: AppColors.groceryGreen, size: 28)
                    : Padding(
                        padding: const EdgeInsets.all(8),
                        child: AppRemoteImage(imageUrl: store.iconUrl, fit: BoxFit.contain, borderRadius: radius),
                      ),
              ),
              if (showLabel) ...[
                const SizedBox(height: 6),
                Text(
                  store.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, height: 1.15, fontWeight: FontWeight.w700, color: AppColors.navy),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
