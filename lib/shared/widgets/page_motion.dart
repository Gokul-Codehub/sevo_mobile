import 'package:flutter/cupertino.dart' show CupertinoPage;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show GestureBinding, PointerDownEvent, PointerEvent;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/navigation/safe_back.dart' show takeTabSwitch;
import 'motion.dart' show prefersReducedMotion;

/// How pages move, in one place:
///  * [cardOpenPage] - a page opened from a card grows out of that card, and shrinks back into it on the way out;
///  * [tabRootPage]  - moving between the bottom-bar tabs is a quick cross-fade (tabs are neighbours, not steps).
/// On iPhone a pushed page keeps the native slide, because that is what gives the swipe-from-the-edge to go back.
/// Everything is skipped when the phone is set to reduce motion.

/// Remembers what the customer touched last, so the page that opens knows where to grow from.
class CardOrigin {
  CardOrigin._();

  static Rect? _card;
  static int? _cardPointer;
  static Offset? _finger;
  static int? _fingerPointer;
  static DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _listening = false;

  /// Longer than any normal tap; a page that opens later than this was not opened by that touch.
  static const _fresh = Duration(milliseconds: 1500);

  /// Starts noting where the finger lands (called once, when the router is created).
  static void listen() {
    if (_listening) return;
    try {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      _listening = true;
    } catch (_) {
      // No gestures yet (a plain unit test): pages simply grow from the middle.
    }
  }

  static void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    _finger = event.position;
    _fingerPointer = event.pointer;
    _at = DateTime.now();
  }

  /// A pressed card reports itself (see PressScale). With cards inside cards the outermost one reports last and wins.
  static void press(BuildContext context, int pointer) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final size = box.size;
    if (size.width < 64 || size.height < 64) return; // a button, not a card
    _card = box.localToGlobal(Offset.zero) & size;
    _cardPointer = pointer;
    _at = DateTime.now();
  }

  /// Where the page opening now should grow from: the pressed card, else the spot that was touched, else null.
  static Rect? take() {
    final card = _card, cardPointer = _cardPointer, finger = _finger, fingerPointer = _fingerPointer;
    _card = null;
    _finger = null;
    if (DateTime.now().difference(_at) > _fresh) return null;
    if (card != null && (fingerPointer == null || cardPointer == fingerPointer)) return card;
    return finger == null ? null : Rect.fromCenter(center: finger, width: 56, height: 56);
  }
}

/// The router asks for a page again on every navigation; what was decided when it first opened must not change.
final Map<LocalKey, Rect?> _origins = {};
final Map<LocalKey, bool> _tabSwitches = {};

T _once<T>(Map<LocalKey, T> memory, LocalKey key, T Function() decide) {
  if (memory.containsKey(key)) return memory[key] as T;
  if (memory.length > 40) memory.remove(memory.keys.first); // pages closed long ago
  return memory[key] = decide();
}

Map<String, String> _arguments(GoRouterState state) => {...state.pathParameters, ...state.uri.queryParameters};

/// A detail page (product, category, order ...): opens out of the card that was tapped and closes back into it.
Page<T> cardOpenPage<T>({required GoRouterState state, required Widget child}) {
  final name = state.name ?? state.path;
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return CupertinoPage<T>(key: state.pageKey, name: name, arguments: _arguments(state), restorationId: state.pageKey.value, child: child);
  }
  final origin = _once(_origins, state.pageKey, CardOrigin.take);
  return CustomTransitionPage<T>(
    key: state.pageKey,
    name: name,
    arguments: _arguments(state),
    restorationId: state.pageKey.value,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        prefersReducedMotion(context) ? child : _CardOpen(animation: animation, origin: origin, child: child),
    child: child,
  );
}

/// A bottom-bar tab. Hopping between tabs cross-fades; the same page opened on top of another one (the cart from a
/// product) moves like any other page.
Page<T> tabRootPage<T>({required GoRouterState state, required Widget child}) {
  final name = state.name ?? state.path;
  if (!_once(_tabSwitches, state.pageKey, takeTabSwitch)) {
    return MaterialPage<T>(key: state.pageKey, name: name, arguments: _arguments(state), restorationId: state.pageKey.value, child: child);
  }
  return CustomTransitionPage<T>(
    key: state.pageKey,
    name: name,
    arguments: _arguments(state),
    restorationId: state.pageKey.value,
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        prefersReducedMotion(context) ? child : FadeTransition(opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)), child: child),
    child: child,
  );
}

class _CardOpen extends StatefulWidget {
  const _CardOpen({required this.animation, required this.origin, required this.child});
  final Animation<double> animation;
  final Rect? origin;
  final Widget child;

  @override
  State<_CardOpen> createState() => _CardOpenState();
}

class _CardOpenState extends State<_CardOpen> {
  late CurvedAnimation _curve = _make();

  // Quick to react to the finger, soft at the end - in both directions.
  CurvedAnimation _make() => CurvedAnimation(parent: widget.animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  @override
  void didUpdateWidget(covariant _CardOpen old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation) {
      _curve.dispose();
      _curve = _make();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  /// The page area on screen (inside the shell it stops above the bottom bar).
  Rect? _pageArea(BuildContext context) {
    try {
      final box = Navigator.maybeOf(context)?.context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) return null;
      return box.localToGlobal(Offset.zero) & box.size;
    } catch (_) {
      return null; // never let an animation break opening a page
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final t = _curve.value.clamp(0.0, 1.0).toDouble();
        final origin = widget.origin;
        final area = t < 1 && origin != null ? _pageArea(context) : null;
        // Defaults = the finished page; also used when there is nothing to grow from (a notification, a link).
        var scale = 0.93 + 0.07 * t;
        var move = Offset.zero;
        var alignment = Alignment.center;
        RRect? window;
        if (area != null && origin != null && !area.isEmpty) {
          final full = Offset.zero & area.size;
          final rect = Rect.lerp(origin.shift(-area.topLeft), full, t)!;
          final byWidth = rect.width / full.width, byHeight = rect.height / full.height;
          scale = byWidth > byHeight ? byWidth : byHeight; // always fills the window it is seen through
          move = Offset(rect.left + (rect.width - full.width * scale) / 2, rect.top);
          alignment = Alignment.topLeft;
          window = RRect.fromRectAndRadius(rect, Radius.circular(18 * (1 - t)));
        }
        // The widgets stay the same from the first to the last frame, so the page never loses its state.
        return Opacity(
          opacity: (t / 0.35).clamp(0.0, 1.0).toDouble(),
          child: ClipRRect(
            clipper: _Window(window),
            clipBehavior: window == null ? Clip.none : Clip.antiAlias,
            child: Transform.translate(
              offset: move,
              child: Transform.scale(scale: scale, alignment: alignment, child: child),
            ),
          ),
        );
      },
    );
  }
}

class _Window extends CustomClipper<RRect> {
  const _Window(this.window);
  final RRect? window;

  @override
  RRect getClip(Size size) => window ?? RRect.fromRectAndRadius(Offset.zero & size, Radius.zero);

  @override
  bool shouldReclip(_Window old) => old.window != window;
}
