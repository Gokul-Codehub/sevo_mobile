import 'package:flutter/material.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../domain/category_search.dart';

/// One category in the search suggestions: its picture, its name and the levels above it. With [showBelow] the levels
/// inside it follow as small buttons, so "beauty" leads straight to Hair, Grooming or Bath & Body.
class CategoryMatchTile extends StatelessWidget {
  const CategoryMatchTile({super.key, required this.match, required this.accent, required this.onOpen, this.showBelow = false});

  final CategoryMatch match;
  final Color accent;
  final ValueChanged<CategoryMatch> onOpen;
  final bool showBelow;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(Icons.grid_view_rounded, size: 19, color: accent);
    final image = (match.imageUrl ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => onOpen(match),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
                  child: image.isEmpty ? icon : AppRemoteImage(imageUrl: image, width: 40, height: 40, fit: BoxFit.cover, fallbackWidget: icon),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(match.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy)),
                      if (match.parents.isNotEmpty)
                        Text('in ${match.trail}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
        if (showBelow && match.below.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(68, 0, 12, 6),
            child: Row(
              children: [
                for (final b in match.below)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(b.name),
                      labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: accent),
                      backgroundColor: Colors.white,
                      side: BorderSide(color: accent.withValues(alpha: 0.35)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onOpen(b),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Snacks and Drinks › Chips" above the results: the levels they stand in, one tap to the whole category.
class CategoryTrailLink extends StatelessWidget {
  const CategoryTrailLink({super.key, required this.match, required this.onOpen});

  final CategoryMatch match;
  final ValueChanged<CategoryMatch> onOpen;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: () => onOpen(match),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Row(
          children: [
            Icon(Icons.grid_view_rounded, size: 14, color: primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text.rich(
                TextSpan(children: [
                  if (match.parents.isNotEmpty) TextSpan(text: '${match.trail}$kLevelSeparator'),
                  TextSpan(text: match.name, style: TextStyle(fontWeight: FontWeight.w800, color: primary)),
                ]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 17, color: primary),
          ],
        ),
      ),
    );
  }
}
