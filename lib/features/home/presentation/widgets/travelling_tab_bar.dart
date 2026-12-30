import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../shared/theme/app_colors.dart';

/// The line of a tab row as ONE stroke: from the left edge, up and around the open tab ([tab], open at the bottom), and on
/// to the right edge.
Path tabLinePath(double width, double baseline, Rect tab, {double radius = 12, double foot = 6}) {
  final r = math.min(radius, tab.width / 2);
  return Path()
    ..moveTo(math.min(0, tab.left - foot - 1), baseline)
    ..lineTo(tab.left - foot, baseline)
    ..quadraticBezierTo(tab.left, baseline, tab.left, baseline - foot)
    ..lineTo(tab.left, tab.top + r)
    ..arcToPoint(Offset(tab.left + r, tab.top), radius: Radius.circular(r))
    ..lineTo(tab.right - r, tab.top)
    ..arcToPoint(Offset(tab.right, tab.top + r), radius: Radius.circular(r))
    ..lineTo(tab.right, baseline - foot)
    ..quadraticBezierTo(tab.right, baseline, tab.right + foot, baseline)
    ..lineTo(math.max(width, tab.right + foot + 1), baseline);
}

/// Text tabs with a line that runs the full width and wraps around the open tab. Choosing another tab moves the tab's
/// shape over to it while the line is drawn anew, travelling from the left edge to the right edge.
class TravellingTabBar extends StatefulWidget {
  const TravellingTabBar({super.key, required this.labels, required this.index, required this.accent, required this.onSelect});

  final List<String> labels;
  final int index;
  final Color accent;
  final ValueChanged<int> onSelect;

  @override
  State<TravellingTabBar> createState() => _TravellingTabBarState();
}

class _TravellingTabBarState extends State<TravellingTabBar> with SingleTickerProviderStateMixin {
  static const _sidePad = 16.0;
  static const _gap = 6.0;
  static const _textPad = 14.0;
  static const _textStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w800);

  final _scroll = ScrollController();
  late final _travel = AnimationController(vsync: this, duration: const Duration(milliseconds: 750), value: 1);
  late final _move = CurvedAnimation(parent: _travel, curve: const Interval(0, 0.4, curve: Curves.easeOutCubic));
  late final _draw = CurvedAnimation(parent: _travel, curve: const Interval(0.08, 1, curve: Curves.easeInOutCubic));

  /// Left and right edge of every tab in the row, and where the shape set off from.
  List<({double left, double right})> _spans = const [];
  ({double left, double right})? _from;

  ({double left, double right}) get _now {
    final to = _spans[widget.index];
    final from = _from ?? to;
    final t = _move.value;
    return (left: from.left + (to.left - from.left) * t, right: from.right + (to.right - from.right) * t);
  }

  @override
  void didUpdateWidget(TravellingTabBar old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index || _spans.isEmpty || old.index >= _spans.length) return;
    // From wherever the shape is right now, also when the customer taps again before it has arrived.
    final to = _spans[old.index];
    final from = _from ?? to;
    final t = _move.value;
    _from = (left: from.left + (to.left - from.left) * t, right: from.right + (to.right - from.right) * t);
    if (MediaQuery.disableAnimationsOf(context)) {
      _travel.value = 1;
    } else {
      _travel.forward(from: 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _bringIntoView());
  }

  /// A tab at the edge moves towards the middle, so the next ones can be seen.
  void _bringIntoView() {
    if (!mounted || !_scroll.hasClients || widget.index >= _spans.length) return;
    final s = _spans[widget.index];
    final p = _scroll.position;
    final target = ((s.left + s.right - p.viewportDimension) / 2).clamp(0.0, p.maxScrollExtent);
    if ((target - p.pixels).abs() < 1) return;
    unawaited(_scroll.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    _move.dispose();
    _draw.dispose();
    _travel.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The tabs keep the width of their bold label, so nothing shifts when another one is chosen.
  void _measure(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(_textStyle);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var x = _sidePad;
    _spans = [
      for (final label in widget.labels)
        () {
          final painter = TextPainter(text: TextSpan(text: label, style: style), textDirection: direction, textScaler: scaler, maxLines: 1)..layout();
          final w = painter.width.ceilToDouble() + 1 + _textPad * 2;
          painter.dispose();
          final span = (left: x, right: x + w);
          x += w + _gap;
          return span;
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.labels.isEmpty) return const SizedBox.shrink();
    _measure(context);
    return CustomPaint(
      painter: _TabLinePainter(
        repaint: Listenable.merge([_travel, _scroll]),
        tab: () => _now,
        drawn: () => _draw.value,
        scrolled: () => _scroll.hasClients ? _scroll.offset : 0,
        accent: widget.accent,
      ),
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(_sidePad, 1, _sidePad, 1),
        child: Row(
          children: [
            for (final (i, label) in widget.labels.indexed)
              Padding(
                padding: EdgeInsets.only(right: i == widget.labels.length - 1 ? 0 : _gap),
                child: Semantics(
                  button: true,
                  selected: i == widget.index,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onSelect(i),
                    child: Container(
                      width: _spans[i].right - _spans[i].left,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.center,
                        style: _textStyle.copyWith(
                          fontWeight: i == widget.index ? FontWeight.w800 : FontWeight.w600,
                          color: i == widget.index ? widget.accent : AppColors.swatch1A1A1A,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabLinePainter extends CustomPainter {
  _TabLinePainter({required Listenable repaint, required this.tab, required this.drawn, required this.scrolled, required this.accent})
      : super(repaint: repaint);

  final ({double left, double right}) Function() tab;
  final double Function() drawn;
  final double Function() scrolled;
  final Color accent;

  static const _stroke = 1.5;

  /// How strong the line still is at the left and right edge; around the open tab it has its full colour.
  static const _edgeStrength = 0.3;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final t = tab();
    final dx = scrolled();
    final baseline = size.height - _stroke / 2;
    final rect = Rect.fromLTRB(t.left - dx, _stroke / 2, t.right - dx, baseline);
    final line = tabLinePath(size.width, baseline, rect);
    canvas.drawPath(line, Paint()..color = Colors.white.withValues(alpha: 0.85));

    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: accent.a * 0.25);
    canvas.drawPath(line, pen); // the way the line is about to take
    // Full colour around the tab, fading towards both edges.
    final left = (rect.left / size.width).clamp(0.0, 1.0);
    final right = (rect.right / size.width).clamp(left, 1.0);
    final edge = accent.withValues(alpha: accent.a * _edgeStrength);
    pen
      ..color = Colors.black // the shader brings the colour
      ..shader = LinearGradient(colors: [edge, accent, accent, edge], stops: [0, left, right, 1]).createShader(Offset.zero & size);
    final part = drawn();
    if (part >= 1) {
      canvas.drawPath(line, pen);
    } else if (part > 0) {
      for (final m in line.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * part), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_TabLinePainter old) => true; // rebuilt only when the tabs, the choice or the colour change
}
