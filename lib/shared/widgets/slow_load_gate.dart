import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/loading/load_queue.dart';
import '../theme/app_colors.dart';
import 'branded_loading_screen.dart';

/// THE loading rule of every page (Home follows the same one, see HomeLoadGate):
///  1. at once: [skeleton], grey shapes of the page itself;
///  2. after [LoadingRules.skeletonFor]: the branded picture, for an unusually slow load only;
///  3. after [LoadingRules.slowAfter]: it says it is still trying and, with [onRetry], offers "Try again".
/// Put it in the `loading:` branch of a page.
class SlowLoadGate extends StatefulWidget {
  const SlowLoadGate({
    super.key,
    required this.skeleton,
    this.slowThreshold = LoadingRules.skeletonFor,
    this.stillTryingAfter = LoadingRules.slowAfter,
    this.tagline,
    this.embedded = false,
    this.onRetry,
  });

  /// Use inside a screen that already has its own Scaffold/app bar: shows the branded illustration without a nested
  /// Scaffold (which breaks layout in this app's shell routes).
  final bool embedded;

  final Widget skeleton;
  final Duration slowThreshold;
  final Duration stillTryingAfter;

  /// Optional line under the branded picture.
  final String? tagline;

  /// Asks again (usually `ref.invalidate(provider)`).
  final VoidCallback? onRetry;

  @override
  State<SlowLoadGate> createState() => _SlowLoadGateState();
}

class _SlowLoadGateState extends State<SlowLoadGate> {
  bool _isSlow = false;
  bool _stillTrying = false;
  Timer? _slowTimer;
  Timer? _tryingTimer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _slowTimer?.cancel();
    _tryingTimer?.cancel();
    _slowTimer = Timer(widget.slowThreshold, () {
      if (mounted) setState(() => _isSlow = true);
    });
    _tryingTimer = Timer(widget.stillTryingAfter, () {
      if (mounted) setState(() => _stillTrying = true);
    });
  }

  void _retry() {
    setState(() {
      _isSlow = false;
      _stillTrying = false;
    });
    _start();
    widget.onRetry?.call();
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _tryingTimer?.cancel();
    super.dispose();
  }

  Widget _branded() {
    final loader = BrandedLoader(
      tagline: _stillTrying ? 'Still trying to reach SEVONIQ…\nPlease check your connection.' : widget.tagline ?? BrandedLoader.defaultTagline,
    );
    if (!_stillTrying || widget.onRetry == null) return loader;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(child: loader),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.navy,
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 24),
          ),
          onPressed: _retry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Try again'),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _isSlow
          ? KeyedSubtree(
              key: const ValueKey('slow'),
              child: widget.embedded
                  ? ColoredBox(color: Colors.white, child: _branded())
                  : Scaffold(backgroundColor: Colors.white, body: SafeArea(child: _branded())),
            )
          : KeyedSubtree(key: const ValueKey('skeleton'), child: widget.skeleton),
    );
  }
}

/// Around something that could not load: when the phone's internet comes back it tries again by itself, so the customer
/// does not have to press the button on every page.
class RetryWhenOnline extends StatefulWidget {
  const RetryWhenOnline({super.key, required this.onRetry, required this.child});
  final VoidCallback? onRetry;
  final Widget child;

  @override
  State<RetryWhenOnline> createState() => _RetryWhenOnlineState();
}

class _RetryWhenOnlineState extends State<RetryWhenOnline> {
  late final StreamSubscription<void> _sub;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sub = BackOnline.stream.listen((_) {
      // The connection needs a moment before the first request gets through.
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 700), () {
        if (mounted) widget.onRetry?.call();
      });
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
