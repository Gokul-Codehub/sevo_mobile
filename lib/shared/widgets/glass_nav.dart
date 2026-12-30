import 'dart:async' show Timer;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'motion.dart' show prefersReducedMotion;

/// Height of the floating navigation bar and of the round button next to it.
const double kGlassNavHeight = 60;

/// Space between the bar and the bottom edge (above the phone's own gesture area).
const double kGlassNavGap = 10;

/// Used when the admin's colour is missing or cannot be read. Dark enough for the white label inside the circle.
const Color kNavActionFallback = Color(0xFFE03440);

/// "#E03440" (or "E03440") from the admin portal; anything else is [fallback].
Color navActionColor(String raw, {Color fallback = kNavActionFallback}) {
  final hex = raw.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return fallback;
  return Color(0xFF000000 | int.parse(hex, radix: 16));
}

/// The frosted-glass capsule: what is behind it shows through, blurred. With "high contrast" switched on in the
/// phone's settings it is a solid bar, so the icons always stay readable.
class GlassCapsule extends StatelessWidget {
  const GlassCapsule({super.key, required this.child, this.height = kGlassNavHeight});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = MediaQuery.highContrastOf(context);
    final base = dark ? const Color(0xFF12293D) : const Color(0xFFEDF1F6);
    final radius = BorderRadius.circular(height / 2);
    final content = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [base.withValues(alpha: solid ? 1 : 0.74), base.withValues(alpha: solid ? 1 : 0.58)],
        ),
      ),
      child: CustomPaint(
        foregroundPainter: _RimPainter(radius: height / 2, dark: dark),
        child: SizedBox(height: height, child: child),
      ),
    );
    return CustomPaint(
      painter: _OuterShadowPainter(radius: height / 2),
      child: ClipRRect(
        borderRadius: radius,
        child: solid ? content : BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: content),
      ),
    );
  }
}

/// A shadow around the capsule only. A normal BoxShadow would also lie under the glass and make it look dirty.
class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter({required this.radius});
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(48))
      ..addRRect(shape));
    canvas.drawRRect(
      shape.shift(const Offset(0, 8)),
      Paint()
        ..color = const Color(0x2E0B2337)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawRRect(
      shape.shift(const Offset(0, 1)),
      Paint()
        ..color = const Color(0x1F0B2337)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter old) => old.radius != radius;
}

/// The bright edge of the glass: strong at the top, fading towards the bottom.
class _RimPainter extends CustomPainter {
  const _RimPainter({required this.radius, required this.dark});
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 1.4;
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(w / 2), Radius.circular(radius - w / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0x66FFFFFF), Color(0x1AFFFFFF)]
              : const [Color(0xF2FFFFFF), Color(0x80FFFFFF)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.dark != dark;
}

/// The highlight behind the selected tab. It moves like a drop: the front edge runs ahead, the back edge follows and
/// it gets a little thinner while stretched. Must be a child of a [Stack].
class FluidPill extends StatefulWidget {
  const FluidPill({super.key, required this.left, required this.width, required this.color, this.inset = 6, this.visible = true});

  final double left;
  final double width;
  final double inset;
  final Color color;

  /// False fades it out (no tab is selected).
  final bool visible;

  @override
  State<FluidPill> createState() => _FluidPillState();
}

class _FluidPillState extends State<FluidPill> {
  bool _toRight = true;

  @override
  void didUpdateWidget(FluidPill old) {
    super.didUpdateWidget(old);
    if (old.left != widget.left) _toRight = widget.left > old.left;
  }

  @override
  Widget build(BuildContext context) {
    final duration = prefersReducedMotion(context) ? Duration.zero : const Duration(milliseconds: 380);
    const front = Curves.easeOutCubic;
    const back = Curves.easeInOutCubic;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.left),
      duration: duration,
      curve: _toRight ? back : front,
      builder: (context, left, _) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: widget.left + widget.width),
        duration: duration,
        curve: _toRight ? front : back,
        builder: (context, right, _) {
          final width = math.max(widget.inset * 2, right - left);
          final stretch = widget.width <= 0 ? 0.0 : (width / widget.width - 1).clamp(0.0, 1.0);
          final inset = widget.inset + 4 * stretch;
          return Positioned(
            left: left,
            width: width,
            top: inset,
            bottom: inset,
            child: AnimatedOpacity(
              opacity: widget.visible ? 1 : 0,
              duration: duration,
              curve: Curves.easeOut,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(kGlassNavHeight / 2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x1F0B2337), blurRadius: 10, offset: Offset(0, 3)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The separate round button at the right of the navigation bar (Pre-order).
class NavActionButton extends StatefulWidget {
  const NavActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.active = false,
    this.size = kGlassNavHeight,
  });

  final Widget icon;

  /// Short text under the icon; empty shows the icon alone.
  final String label;
  final Color color;
  final VoidCallback onTap;

  /// True while its page is open: a white ring inside the circle.
  final bool active;
  final double size;

  /// White on dark colours, navy on light ones - whatever colour the admin picks stays readable.
  static Color onColor(Color c) => c.computeLuminance() > 0.45 ? const Color(0xFF0B2337) : Colors.white;

  @override
  State<NavActionButton> createState() => _NavActionButtonState();
}

class _NavActionButtonState extends State<NavActionButton> {
  bool _down = false;

  void _press(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    final on = NavActionButton.onColor(c);
    return Semantics(
      button: true,
      selected: widget.active,
      label: widget.label.isEmpty ? 'Pre-order' : widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapCancel: () => _press(false),
        onTapUp: (_) => _press(false),
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOut,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color.lerp(c, Colors.white, 0.14)!, c],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.4),
              boxShadow: [
                BoxShadow(color: c.withValues(alpha: 0.34), blurRadius: 16, offset: const Offset(0, 7)),
              ],
            ),
            child: Container(
              margin: const EdgeInsets.all(2),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: widget.active ? on.withValues(alpha: 0.9) : Colors.transparent, width: 1.6),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: IconTheme(
                  data: IconThemeData(color: on, size: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      widget.icon,
                      if (widget.label.isNotEmpty)
                        Text(
                          widget.label,
                          maxLines: 1,
                          style: TextStyle(color: on, fontSize: 9.5, height: 1.25, fontWeight: FontWeight.w800, letterSpacing: -0.1),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets [child] do a little double hop now and then, to draw the eye. It squashes, jumps, lands and settles in under a
/// second, then stands still until the next time - so it costs nothing in between. Off with [every] zero, while
/// [enabled] is false, and when the phone is set to reduce motion.
class LittleHop extends StatefulWidget {
  const LittleHop({super.key, required this.child, required this.every, this.enabled = true});

  final Widget child;
  final Duration every;
  final bool enabled;

  @override
  State<LittleHop> createState() => _LittleHopState();
}

class _LittleHopState extends State<LittleHop> with SingleTickerProviderStateMixin {
  static const _first = Duration(seconds: 2);

  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 950));

  static TweenSequenceItem<double> _part(double from, double to, Curve curve, double weight) =>
      TweenSequenceItem(tween: Tween(begin: from, end: to).chain(CurveTween(curve: curve)), weight: weight);

  /// Height above the ground.
  late final Animation<double> _up = TweenSequence<double>([
    _part(0, 0, Curves.linear, 12),
    _part(0, 12, Curves.easeOutQuad, 21),
    _part(12, 0, Curves.easeInQuad, 21),
    _part(0, 0, Curves.linear, 6),
    _part(0, 4, Curves.easeOutQuad, 13),
    _part(4, 0, Curves.easeInQuad, 13),
    _part(0, 0, Curves.linear, 14),
  ]).animate(_c);

  /// Below 0 it is squashed on the ground, above 0 stretched in the air.
  late final Animation<double> _stretch = TweenSequence<double>([
    _part(0, -0.09, Curves.easeOut, 12),
    _part(-0.09, 0.05, Curves.easeOut, 21),
    _part(0.05, 0, Curves.easeIn, 21),
    _part(0, -0.07, Curves.easeOut, 6),
    _part(-0.07, 0.02, Curves.easeOut, 13),
    _part(0.02, 0, Curves.easeIn, 13),
    _part(0, -0.03, Curves.easeOut, 5),
    _part(-0.03, 0, Curves.easeInOut, 9),
  ]).animate(_c);

  Timer? _timer;

  bool get _on => widget.enabled && widget.every > Duration.zero && !prefersReducedMotion(context);

  void _plan(Duration wait) {
    _timer?.cancel();
    _timer = null;
    if (!_on) return;
    _timer = Timer(wait, () {
      if (!mounted || !_on) return;
      _c.forward(from: 0);
      _plan(widget.every);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer == null || !_on) _plan(_first);
  }

  @override
  void didUpdateWidget(LittleHop old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled || old.every != widget.every) _plan(_first);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: RepaintBoundary(child: widget.child),
        builder: (context, child) => Transform.translate(
          offset: Offset(0, -_up.value),
          child: Transform.scale(
            alignment: Alignment.bottomCenter,
            scaleX: 1 - _stretch.value * 0.8,
            scaleY: 1 + _stretch.value,
            child: child,
          ),
        ),
      );
}

/// Basket with a small clock: buy now, delivered later.
class PreOrderGlyph extends StatelessWidget {
  const PreOrderGlyph({super.key, required this.badge});

  /// The circle's colour, so the clock is cut out of the basket.
  final Color badge;

  @override
  Widget build(BuildContext context) {
    final on = IconTheme.of(context).color ?? Colors.white;
    return SizedBox(
      width: 30,
      height: 25,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 1, top: 0, child: Icon(Icons.shopping_basket_rounded, size: 24, color: on)),
          Positioned(
            right: 0,
            bottom: -1,
            child: Container(
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(color: badge, shape: BoxShape.circle),
              child: Icon(Icons.watch_later_rounded, size: 12, color: on),
            ),
          ),
        ],
      ),
    );
  }
}
