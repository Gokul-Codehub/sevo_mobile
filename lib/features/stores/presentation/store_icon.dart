import 'dart:async';

import 'package:flutter/material.dart';

import '../data/store_icon_cache.dart';

/// A store's own icon and nothing else: no stand-in picture while it loads, only its empty place. Normally it is there
/// from the first frame, see [StoreIconCache].
///
/// A one-colour drawing takes the colour of the tab's text (the surrounding [IconTheme]): dark on a light theme, light on
/// a dark one. A colourful icon stays as it was uploaded.
class StoreIcon extends StatefulWidget {
  const StoreIcon({super.key, required this.url, this.cache});

  final String url;

  /// For tests; the app always uses the shared one.
  final StoreIconCache? cache;

  @override
  State<StoreIcon> createState() => _StoreIconState();
}

class _StoreIconState extends State<StoreIcon> {
  ImageProvider? _image;

  /// It came after the tab was drawn, so it fades in instead of popping up.
  bool _late = false;
  bool _asking = false;

  StoreIconCache get _cache => widget.cache ?? StoreIconCache.instance;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(StoreIcon old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _image = null;
      _asking = false;
    }
    if (_image == null && !_asking) _find(); // also another try for one that failed before
  }

  void _find() {
    final url = widget.url;
    _image = _cache.ready(url);
    _late = _image == null;
    if (_image != null) return;
    _asking = true;
    unawaited(_cache.load(url).then((image) {
      if (!mounted || widget.url != url) return;
      _asking = false;
      if (image != null) setState(() => _image = image);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    final icon = Image(
      image: image,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      color: _cache.isOneColour(widget.url) ? IconTheme.of(context).color : null,
      colorBlendMode: BlendMode.srcIn,
      excludeFromSemantics: true, // the tab already says the store's name
      errorBuilder: (_, __, ___) => const SizedBox.expand(),
    );
    if (!_late) return icon;
    return TweenAnimationBuilder<double>(
      key: ValueKey(widget.url),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 160),
      builder: (_, v, child) => Opacity(opacity: v, child: child),
      child: icon,
    );
  }
}
