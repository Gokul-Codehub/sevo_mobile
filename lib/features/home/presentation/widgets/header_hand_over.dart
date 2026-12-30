import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Puts the compact header ([child]) over the page at the moment the page's own search bar and store tabs reach its
/// place, and takes it away when they come back down. Only one of the two is ever on screen: the compact one covers the
/// page's own completely when it appears, with the store tabs of both exactly on top of each other.
class HeaderHandOver extends StatefulWidget {
  const HeaderHandOver({super.key, required this.anchor, required this.child, this.bottomGap = 0});

  /// Bottom edge of the page's own search bar + store tabs, as a y on the screen.
  final ValueListenable<double> anchor;
  final Widget child;

  /// Empty room below the last row of [child].
  final double bottomGap;

  @override
  State<HeaderHandOver> createState() => _HeaderHandOverState();
}

class _HeaderHandOverState extends State<HeaderHandOver> {
  final _childKey = GlobalKey();
  bool _shown = false;

  /// A finger resting right on the line must not make the header flicker.
  static const _slack = 6.0;

  @override
  void initState() {
    super.initState();
    widget.anchor.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  @override
  void didUpdateWidget(HeaderHandOver old) {
    super.didUpdateWidget(old);
    if (old.anchor != widget.anchor) {
      old.anchor.removeListener(_follow);
      widget.anchor.addListener(_follow);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow()); // its height may have changed (other mode, stores)
  }

  @override
  void dispose() {
    widget.anchor.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    final box = _childKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final line = box.size.height - widget.bottomGap;
    final show = widget.anchor.value <= line + (_shown ? _slack : 0);
    if (show != _shown) setState(() => _shown = show);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !_shown,
        child: ExcludeSemantics(
          excluding: !_shown,
          child: AnimatedOpacity(
            opacity: _shown ? 1 : 0,
            duration: const Duration(milliseconds: 110),
            child: KeyedSubtree(key: _childKey, child: widget.child),
          ),
        ),
      );
}
