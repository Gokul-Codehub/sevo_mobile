import 'package:flutter/material.dart';

/// The floating glass bar lies ON TOP of every page of the app shell, so pages show through it instead of ending in a
/// plain strip. The shell tells its pages how much room the bar takes as the normal bottom padding
/// (`MediaQuery.paddingOf(context).bottom`):
///  * a scrolling page adds that to the bottom padding of its list, so the last item can be scrolled clear of the bar;
///  * a page with its own button bar uses [AboveNavBar], or [FloatingBarStack] for a floating pill;
///  * `SafeArea` and floating action buttons already respect it.

/// Lifts a page's own bottom bar above the navigation bar. [color] continues behind the glass, so a solid button panel
/// reaches the bottom of the screen; leave it out for a floating card.
class AboveNavBar extends StatelessWidget {
  const AboveNavBar({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final lifted = Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: MediaQuery.removePadding(context: context, removeBottom: true, child: child),
    );
    final c = color;
    return c == null ? lifted : ColoredBox(color: c, child: lifted);
  }
}

/// A full-height page with a floating bar (such as the cart pill) over it. The page keeps running behind both bars; its
/// lists get the extra room of [barHeight] through the same bottom padding.
class FloatingBarStack extends StatelessWidget {
  const FloatingBarStack({super.key, required this.child, required this.bar, required this.barHeight});

  final Widget child;

  /// Null when there is nothing to show (an empty cart).
  final Widget? bar;
  final double barHeight;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final b = bar;
    return Stack(
      fit: StackFit.expand,
      children: [
        MediaQuery(
          data: b == null ? media : media.copyWith(padding: media.padding.copyWith(bottom: media.padding.bottom + barHeight)),
          child: child,
        ),
        if (b != null) Positioned(left: 0, right: 0, bottom: 0, child: b),
      ],
    );
  }
}
