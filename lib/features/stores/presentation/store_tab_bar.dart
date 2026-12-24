import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/app_remote_image.dart';
import '../../home/data/homepage_repository.dart' show MobileHomeTheme;
import '../data/stores_repository.dart';

/// Header colours for a store tab: the store's own tint, a touch deeper at the top easing to almost white, the same
/// "deeper on top, paler below" shape as the Groceries yellow, so the header changes colour with the store.
List<Color> storePanelColors(Color tint) => [
      Color.lerp(tint, Colors.black, 0.10) ?? tint,
      Color.lerp(tint, Colors.white, 0.45) ?? tint,
    ];

/// The Home colours on a Store's tab: the Store's own theme (Mobile App Theme -> Show for: Store) where the admin set a
/// colour, else the store tint for the header and backdrop, else the Groceries theme. [own] is null when the Store has
/// no theme of its own.
MobileHomeTheme storeEffectiveTheme(MobileHomeTheme base, MobileHomeTheme? own, Color tint) {
  final panel = storePanelColors(tint);
  return MobileHomeTheme(
    backgroundColor: own?.backgroundColor ?? panel[0],
    cardColorTop: own?.cardColorTop ?? panel[0],
    cardColorBottom: own?.cardColorBottom ?? panel[1],
    cardOutlineColor: own?.cardOutlineColor ?? base.cardOutlineColor,
    cardTextColor: own?.cardTextColor ?? base.cardTextColor,
    inactiveCardColor: own?.inactiveCardColor ?? base.inactiveCardColor,
    accentColor: own?.accentColor ?? base.accentColor,
    videoSize: base.videoSize,
  );
}

/// "All | Store 1 | Store 2 ..." under Home's search bar. "All" is the normal Home page; every live Store (created in
/// the admin's SEVONIQ Stores) is one more tab and opens that store's page in place, under this bar.
///
/// Draws nothing when there are no stores, so Home is exactly as before until the first store goes live.
/// [compact] is the slim chip version used inside the sticky header that is pinned while the page scrolls.
class StoreTabBar extends ConsumerWidget {
  const StoreTabBar({super.key, required this.ink, this.compact = false});

  /// Label / underline colour, chosen by the caller to read on the header colour behind the bar.
  final Color ink;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stores = ref.watch(storesProvider).valueOrNull ?? const <StoreInfo>[];
    if (stores.isEmpty) return const SizedBox.shrink();
    final selected = ref.watch(activeStoreProvider)?.slug;

    void select(String? slug) {
      if (ref.read(selectedStoreSlugProvider) == slug) return;
      HapticFeedback.selectionClick();
      ref.read(selectedStoreSlugProvider.notifier).state = slug;
    }

    final tabs = <Widget>[
      _StoreTab(
        label: 'All',
        icon: const Icon(Icons.grid_view_rounded),
        selected: selected == null,
        ink: ink,
        compact: compact,
        onTap: () => select(null),
      ),
      for (final s in stores)
        _StoreTab(
          label: s.name,
          icon: s.iconUrl.isEmpty
              ? const Icon(Icons.storefront_rounded)
              : AppRemoteImage(
                  imageUrl: s.iconUrl,
                  rawPath: s.iconUrl,
                  title: s.name,
                  fit: BoxFit.contain,
                  fallbackWidget: const Icon(Icons.storefront_rounded),
                ),
          selected: selected == s.slug,
          ink: ink,
          compact: compact,
          badgeText: s.badgeText,
          badgeColor: s.badgeColor,
          onTap: () => select(s.slug),
        ),
    ];

    final bar = SizedBox(
      height: compact ? 30 : 50,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 6),
        itemCount: tabs.length,
        separatorBuilder: (_, __) => SizedBox(width: compact ? 8 : 2),
        itemBuilder: (_, i) => tabs[i],
      ),
    );
    // The pinned header's bar sits 8px under the search box.
    return compact ? Padding(padding: const EdgeInsets.only(top: 6), child: bar) : bar;
  }
}

class _StoreTab extends StatelessWidget {
  const _StoreTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.ink,
    required this.compact,
    required this.onTap,
    this.badgeText = '',
    this.badgeColor,
  });

  /// Optional tag set by the admin on the Store (e.g. "New"); empty = none.
  final String badgeText;
  final Color? badgeColor;

  final String label;
  final Widget icon;
  final bool selected;
  final Color ink;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      const chipInk = Color(0xFF1A1A1A); // text on the white selected chip
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // Same look as the Groceries / Services pills above: the selected chip is solid white with DARK text,
              // the others are a soft tint of the panel text colour with that colour's text. (`ink` is picked against
              // the panel, so on a dark panel it is white - white text on a white chip was unreadable.)
              color: selected ? Colors.white : ink.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 16, height: 16, child: IconTheme(data: IconThemeData(size: 14, color: selected ? chipInk : ink), child: icon)),
                const SizedBox(width: 5),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 11.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: selected ? chipInk : ink),
                ),
                if (badgeText.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  _Badge(text: badgeText, color: badgeColor),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 56, maxWidth: 92),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: IntrinsicWidth(
              child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(child: IconTheme(data: IconThemeData(size: 20, color: ink), child: icon)),
                        if (badgeText.isNotEmpty)
                          Positioned(top: -7, left: 12, child: _Badge(text: badgeText, color: badgeColor)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: ink),
                ),
                const SizedBox(height: 3),
                // The selected tab's underline, like the reference.
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 2,
                  decoration: BoxDecoration(
                    color: selected ? ink : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [child] only on the "All" tab (or whenever Home is not in Groceries mode, [active] false). While a store tab
/// is open the rest of Home's header (greeting, category strip, banners) steps aside for that store's page.
class HideWhenStoreActive extends ConsumerWidget {
  const HideWhenStoreActive({super.key, required this.child, this.active = true});

  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!active) return child;
    return ref.watch(activeStoreProvider) == null ? child : const SizedBox.shrink();
  }
}

/// Shows [child] only when no store is live: the sticky header's category chips give way to the store tabs.
class HideWhenStoresExist extends ConsumerWidget {
  const HideWhenStoresExist({super.key, required this.child, this.active = true});

  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!active) return child;
    final has = (ref.watch(storesProvider).valueOrNull ?? const <StoreInfo>[]).isNotEmpty;
    return has ? const SizedBox.shrink() : child;
  }
}

/// The small tag on a store tab ("New"). The text and colour are set by the admin on the Store; default colour red.
class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? const Color(0xFFE53935);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: 8.5,
          height: 1.2,
          fontWeight: FontWeight.w800,
          color: ThemeData.estimateBrightnessForColor(bg) == Brightness.dark ? Colors.white : const Color(0xFF1A1A1A),
        ),
      ),
    );
  }
}
