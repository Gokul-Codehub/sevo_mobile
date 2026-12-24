import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_remote_image.dart';
import '../../data/home_studio_repository.dart';
import 'home_studio_block.dart' show openStudioDestination;
import 'studio_title.dart';

/// Home Studio "Card Panel" and its three presets (festival_panel, titled_card_row, store_tile_grid).
///
/// Nothing in it is built in: the title, subtitle, colours, background / decoration / footer images, every card's
/// image + label and every link come from the admin (section settings + slides). A card with no link is simply not
/// tappable. The presets differ only in the card shape, which the template key fixes:
///   festival_panel   -> framed cards, label on top (Christmas-style block)
///   titled_card_row  -> picture tiles with the label under each tile
///   store_tile_grid  -> coloured tiles, label top-left, picture bottom-right; 3 / 4 / 6 / 8 tiles
/// A plain card_panel uses the admin's `card_style` setting.
class CardPanel extends StatelessWidget {
  const CardPanel({super.key, required this.section, required this.pageKey});

  final StudioSection section;
  final String pageKey;

  static Color? _hex(dynamic raw) {
    final h = (raw ?? '').toString().trim().replaceAll('#', '');
    if (h.length != 6 && h.length != 8) return null;
    final v = int.tryParse(h, radix: 16);
    if (v == null) return null;
    return Color(h.length == 6 ? (0xFF000000 | v) : v);
  }

  static String _url(dynamic raw) => (raw ?? '').toString().trim();

  /// Card shape: fixed by the preset, or the admin's choice on a plain Card Panel.
  static String styleFor(StudioSection s) {
    switch (s.template) {
      case 'festival_panel':
        return 'framed';
      case 'titled_card_row':
        return 'image_tile';
      case 'store_tile_grid':
        return 'label_top';
      default:
        return (s.settings['card_style'] ?? 'image_top').toString();
    }
  }

  /// Columns and the number of tiles shown. Store Tile Grid: 3 / 4 -> one row, 6 -> 2x3, 8 -> 2x4.
  static ({int cols, int? limit}) gridFor(StudioSection s) {
    if (s.template == 'store_tile_grid') {
      final n = int.tryParse('${s.settings['tile_layout'] ?? 4}') ?? 4;
      final count = const [3, 4, 6, 8].contains(n) ? n : 4;
      return (cols: (count == 3 || count == 6) ? 3 : 4, limit: count);
    }
    return (cols: (int.tryParse('${s.settings['columns'] ?? 4}') ?? 4).clamp(2, 4), limit: null);
  }

  @override
  Widget build(BuildContext context) {
    final grid = gridFor(section);
    final all = section.slides;
    final cards = grid.limit == null || all.length <= grid.limit! ? all : all.sublist(0, grid.limit!);
    if (cards.isEmpty) return const SizedBox.shrink();

    final st = section.settings;
    final ink = _hex(st['text_color']) ?? const Color(0xFF1A1A1A);
    final bgTop = _hex(st['background']);
    final bgEnd = _hex(st['background_end']);
    final bgImage = _url(st['background_image']);
    final deco = _url(st['decoration_image']);
    final decoLeft = (st['decoration_position'] ?? 'right').toString() == 'left';
    final centered = (st['header_align'] ?? 'left').toString() == 'center';
    final style = styleFor(section);
    // Labels that sit INSIDE a card (framed / image-top) use their own colour, so light panel text never lands on a light card.
    final cardInk = _hex(st['card_text_color']) ?? ink;
    final palette = (st['card_colors'] ?? '')
        .toString()
        .split(',')
        .map((c) => _hex(c))
        .whereType<Color>()
        .toList();
    final border = _hex(st['card_border_color']);
    final cardRadius = (int.tryParse('${st['card_radius'] ?? 14}') ?? 14).toDouble();
    final gap = (int.tryParse('${st['card_gap'] ?? 10}') ?? 10).toDouble();
    final panelRadius = (int.tryParse('${st['panel_radius'] ?? 18}') ?? 18).toDouble();
    final showLabels = section.flag('show_labels', fallback: true);
    final footerImage = _url(st['footer_image']);
    final footerDest = StudioDestination.fromJson(st['footer_destination']);
    final subtitle = (st['subtitle'] ?? '').toString().trim();
    final title = section.title.trim();

    final hasPanel = bgTop != null || bgImage.isNotEmpty;
    final pad = hasPanel ? (int.tryParse('${st['panel_padding'] ?? 14}') ?? 14).toDouble() : 0.0;
    final hasHeader = title.isNotEmpty || section.titleImage.isNotEmpty || subtitle.isNotEmpty || deco.isNotEmpty;

    Widget titleWidget() {
      if (centered) {
        if (section.titleImage.isNotEmpty) {
          return SizedBox(
            height: 64,
            child: Semantics(
              header: true,
              label: title,
              child: AppRemoteImage(imageUrl: section.titleImage, title: title, fit: BoxFit.contain),
            ),
          );
        }
        return Text(
          title,
          textAlign: TextAlign.center,
          style: studioTitleStyle(TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ink), section.titleFont),
        );
      }
      return StudioTitle(
        text: title,
        imageUrl: section.titleImage,
        font: section.titleFont,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink),
      );
    }

    final header = !hasHeader
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              textDirection: decoLeft ? TextDirection.rtl : TextDirection.ltr,
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title.isNotEmpty || section.titleImage.isNotEmpty) titleWidget(),
                        if (subtitle.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitle,
                              textAlign: centered ? TextAlign.center : TextAlign.start,
                              style: TextStyle(fontSize: 14, color: ink.withValues(alpha: 0.75)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (deco.isNotEmpty)
                  SizedBox(
                    width: 112,
                    height: 76,
                    child: AppRemoteImage(imageUrl: deco, fit: BoxFit.contain),
                  ),
              ],
            ),
          );

    final tiles = LayoutBuilder(
      builder: (context, c) {
        final tileW = (c.maxWidth - gap * (grid.cols - 1)) / grid.cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < cards.length; i++)
              SizedBox(
                width: tileW,
                child: _Tile(
                  slide: cards[i],
                  width: tileW,
                  style: style,
                  fill: palette.isEmpty ? null : palette[i % palette.length],
                  border: border,
                  radius: cardRadius,
                  ink: ink,
                  cardInk: cardInk,
                  showLabel: showLabels,
                  onTap: cards[i].destination.type == 'none'
                      ? null
                      : () => openStudioDestination(context, cards[i].destination, pageKey),
                ),
              ),
          ],
        );
      },
    );

    final footer = footerImage.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: GestureDetector(
              onTap: footerDest.type == 'none' ? null : () => openStudioDestination(context, footerDest, pageKey),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(cardRadius),
                child: CachedNetworkImage(
                  imageUrl: footerImage,
                  cacheManager: AppRemoteImage.imageCache,
                  width: double.infinity,
                  fit: BoxFit.fitWidth,
                  placeholder: (_, __) => const SizedBox(height: 60),
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        padding: EdgeInsets.all(pad),
        decoration: hasPanel
            ? BoxDecoration(
                color: bgEnd == null ? bgTop : null,
                gradient: bgTop != null && bgEnd != null
                    ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bgTop, bgEnd])
                    : null,
                image: bgImage.isEmpty
                    ? null
                    : DecorationImage(
                        image: CachedNetworkImageProvider(bgImage, cacheManager: AppRemoteImage.imageCache),
                        fit: BoxFit.cover,
                      ),
                borderRadius: BorderRadius.circular(panelRadius),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [if (header != null) header, tiles, if (footer != null) footer],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.slide,
    required this.width,
    required this.style,
    required this.fill,
    required this.border,
    required this.radius,
    required this.ink,
    required this.cardInk,
    required this.showLabel,
    required this.onTap,
  });

  final StudioSlide slide;
  final double width;
  final String style;
  final Color? fill;
  final Color? border;
  final double radius;
  final Color ink;
  final Color cardInk;
  final bool showLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = showLabel ? slide.title.trim() : '';
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: border == null ? BorderSide.none : BorderSide(color: border!),
    );

    Widget card(Widget child) => Material(color: fill ?? Colors.white, clipBehavior: Clip.antiAlias, shape: shape, child: child);

    final Widget body;
    switch (style) {
      case 'image_tile':
        // Picture in a coloured tile, label underneath the tile (outside it).
        body = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            card(
              Padding(
                padding: const EdgeInsets.all(8),
                child: AspectRatio(aspectRatio: 1, child: AppRemoteImage(imageUrl: slide.imageUrl, fit: BoxFit.contain)),
              ),
            ),
            if (label.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, color: ink),
              ),
            ],
          ],
        );
        return _tappable(body);
      case 'label_top':
        // Coloured tile: label top-left, picture bottom-right running off the corner.
        body = card(
          SizedBox(
            height: width * 1.08,
            child: Stack(
              children: [
                Positioned(
                  right: -width * 0.05,
                  bottom: -width * 0.05,
                  width: width * 0.88,
                  height: width * 0.88,
                  child: AppRemoteImage(imageUrl: slide.imageUrl, fit: BoxFit.contain),
                ),
                if (label.isNotEmpty)
                  Positioned(
                    left: 10,
                    top: 10,
                    right: 8,
                    child: Text(
                      label,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w600, color: ink),
                    ),
                  ),
              ],
            ),
          ),
        );
        return _tappable(body);
      case 'framed':
        // Framed card: label on top, picture below.
        body = card(
          Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (label.isNotEmpty) ...[
                  Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w700, color: cardInk),
                  ),
                  const SizedBox(height: 6),
                ],
                AspectRatio(aspectRatio: 1, child: AppRemoteImage(imageUrl: slide.imageUrl, fit: BoxFit.contain)),
              ],
            ),
          ),
        );
        return _tappable(body);
      default:
        // image_top: picture first, label below, all inside the card.
        body = card(
          Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(aspectRatio: 1, child: AppRemoteImage(imageUrl: slide.imageUrl, fit: BoxFit.contain)),
                if (label.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w700, color: cardInk),
                  ),
                ],
              ],
            ),
          ),
        );
        return _tappable(body);
    }
  }

  Widget _tappable(Widget body) => Semantics(
        button: onTap != null,
        label: slide.alt.isNotEmpty ? slide.alt : slide.title,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: body,
        ),
      );
}
