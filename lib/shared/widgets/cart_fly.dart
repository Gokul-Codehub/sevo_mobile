import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'app_remote_image.dart';

/// Marks the Cart icon in the bottom navigation bar: the spot a product "flies" to.
final GlobalKey cartTabKey = GlobalKey(debugLabel: 'cartTabIcon');

/// Bumped when a product lands in the cart; the nav bar's Cart icon pops when it changes.
final ValueNotifier<int> cartLanded = ValueNotifier<int>(0);

/// Add-to-cart animation: a round copy of the product leaves the tapped control, arcs over the page and drops into
/// the Cart icon in the navigation bar, which then pops. Purely visual - the cart itself was already updated.
/// Does nothing when the Cart icon is not on screen (for example on the cart page, or with the bar hidden).
void flyToCart(BuildContext from, {String? imageUrl, String? title}) {
  try {
    final box = from.findRenderObject();
    final targetBox = cartTabKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || targetBox is! RenderBox || !targetBox.attached) return;
    final start = box.localToGlobal(box.size.center(Offset.zero));
    final end = targetBox.localToGlobal(targetBox.size.center(Offset.zero));
    final overlay = Overlay.of(from, rootOverlay: true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _FlyingBubble(
        start: start,
        end: end,
        imageUrl: imageUrl,
        title: title,
        onDone: () {
          entry.remove();
          cartLanded.value++;
        },
      ),
    );
    overlay.insert(entry);
  } catch (_) {
    // A missing overlay / unmounted widget must never break adding to the cart.
  }
}

/// The Bookings icon in the bottom navigation bar, and its pop signal (a Pre Booking was just placed).
final GlobalKey bookingsTabKey = GlobalKey(debugLabel: 'bookingsTabIcon');
final ValueNotifier<int> bookingsLanded = ValueNotifier<int>(0);

/// A round copy of the product flies from [from] into the Bookings icon in the nav bar, which then pops.
void flyToBookings(BuildContext from, {String? imageUrl, String? title}) {
  final targetBox = bookingsTabKey.currentContext?.findRenderObject();
  if (targetBox is! RenderBox || !targetBox.attached) return;
  flyToPoint(from, targetBox.localToGlobal(targetBox.size.center(Offset.zero)),
      imageUrl: imageUrl, title: title, onLand: () => bookingsLanded.value++);
}

/// Bumped when something lands on the Cart page's Pre-book tab; that tab pops when it changes.
final ValueNotifier<int> preBookLanded = ValueNotifier<int>(0);

/// Like [flyToCart], but to a fixed point on screen ([end], in global coordinates) - used for the Pre-book tab at the
/// top of the Cart page. [onLand] runs when the bubble arrives.
void flyToPoint(BuildContext from, Offset end, {String? imageUrl, String? title, VoidCallback? onLand}) {
  try {
    final box = from.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final start = box.localToGlobal(box.size.center(Offset.zero));
    final overlay = Overlay.of(from, rootOverlay: true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _FlyingBubble(
        start: start,
        end: end,
        imageUrl: imageUrl,
        title: title,
        onDone: () {
          entry.remove();
          onLand?.call();
        },
      ),
    );
    overlay.insert(entry);
  } catch (_) {
    // Never let an animation break the action it decorates.
  }
}

class _FlyingBubble extends StatefulWidget {
  const _FlyingBubble({required this.start, required this.end, required this.onDone, this.imageUrl, this.title});
  final Offset start;
  final Offset end;
  final String? imageUrl;
  final String? title;
  final VoidCallback onDone;

  @override
  State<_FlyingBubble> createState() => _FlyingBubbleState();
}

class _FlyingBubbleState extends State<_FlyingBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeInOutCubic);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      HapticFeedback.lightImpact();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.start, e = widget.end;
    final ctrl = Offset(s.dx + (e.dx - s.dx) * 0.2, math.min(s.dy, e.dy) - 130);
    return AnimatedBuilder(
      animation: _t,
      builder: (_, __) {
        final t = _t.value, u = 1 - t;
        final x = u * u * s.dx + 2 * u * t * ctrl.dx + t * t * e.dx;
        final y = u * u * s.dy + 2 * u * t * ctrl.dy + t * t * e.dy;
        final d = 54 - 32 * t;
        return Positioned(
          left: x - d / 2,
          top: y - d / 2,
          child: IgnorePointer(
            child: Opacity(
              opacity: t > 0.9 ? ((1 - t) / 0.1).clamp(0.0, 1.0) : 1,
              child: Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 5))],
                ),
                child: ClipOval(
                  child: (widget.imageUrl ?? '').isEmpty
                      ? const ColoredBox(color: Color(0xFFEAF5EE), child: Icon(Icons.shopping_basket_outlined, size: 22, color: Color(0xFF157038)))
                      : AppRemoteImage(imageUrl: widget.imageUrl, title: widget.title, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Wraps the nav bar's Cart icon so it pops when a product lands in it.
class CartIconPop extends StatefulWidget {
  const CartIconPop({super.key, required this.child, this.signal});
  final Widget child;

  /// What makes the icon pop; the cart's own signal by default.
  final ValueNotifier<int>? signal;

  @override
  State<CartIconPop> createState() => _CartIconPopState();
}

class _CartIconPopState extends State<CartIconPop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.35).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
    TweenSequenceItem(tween: Tween(begin: 1.35, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)), weight: 65),
  ]).animate(_c);

  void _pop() => _c.forward(from: 0);
  late final ValueNotifier<int> _signal = widget.signal ?? cartLanded;

  @override
  void initState() {
    super.initState();
    _signal.addListener(_pop);
  }

  @override
  void dispose() {
    _signal.removeListener(_pop);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _scale, child: widget.child);
}
