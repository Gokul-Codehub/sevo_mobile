import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../booking/domain/cart_notifier.dart' show isUserAuthenticatedProvider;
import '../../domain/catalog_models.dart';

const int _marketplaceOffset = 800000000;

/// Shown instead of "Add to cart" on a sold-out grocery product: "Notify me when it is back".
/// The server sends one push when the product is back in stock (and none if the customer taps again to cancel).
class NotifyMeButton extends ConsumerStatefulWidget {
  const NotifyMeButton({super.key, required this.product, this.height = 54, this.compact = false});

  /// Half-width variant (sits beside another button): shorter label.
  final bool compact;

  final ServiceItem product;
  final double height;

  /// Only seller-hub grocery products can be waited for.
  static bool supports(ServiceItem p) => p.id > _marketplaceOffset && p.id < 900000000;

  @override
  ConsumerState<NotifyMeButton> createState() => _NotifyMeButtonState();
}

class _NotifyMeButtonState extends ConsumerState<NotifyMeButton> {
  bool _subscribed = false;
  bool _busy = false;
  static final _opts = Options(sendTimeout: const Duration(seconds: 6), receiveTimeout: const Duration(seconds: 6), extra: {'skipRetry': true});

  int get _pid => widget.product.id - _marketplaceOffset;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!ref.read(isUserAuthenticatedProvider)) return;
    try {
      final res = await ref.read(apiClientProvider).get<dynamic>('/app/product-alerts/', queryParameters: {'ids': '$_pid'}, options: _opts);
      final body = res.data;
      final map = body is Map ? (body['data'] is Map ? body['data'] as Map : body) : const {};
      final list = map['subscribed'];
      if (mounted && list is List) setState(() => _subscribed = list.contains(_pid));
    } catch (e) {
      AppLogger.d('notify_me', 'load failed: $e');
    }
  }

  Future<void> _toggle() async {
    if (_busy) return;
    if (!ref.read(isUserAuthenticatedProvider)) {
      AppToast.show(context, 'Sign in to get a notification when this is back.', type: AppToastType.info);
      context.push('/login');
      return;
    }
    setState(() => _busy = true);
    final api = ref.read(apiClientProvider);
    try {
      if (_subscribed) {
        await api.delete<dynamic>('/app/product-alerts/?seller_product_id=$_pid', options: _opts);
      } else {
        final image = (widget.product.imageUrl ?? '').trim();
        await api.post<dynamic>('/app/product-alerts/',
            data: {'seller_product_id': _pid, 'title': widget.product.title, 'image_url': image.startsWith('https://') ? image : ''},
            options: _opts);
      }
      if (!mounted) return;
      setState(() => _subscribed = !_subscribed);
      AppToast.show(context, _subscribed ? "We'll notify you when it's back." : 'Notification cancelled.', type: AppToastType.info);
    } catch (e) {
      AppLogger.d('notify_me', 'toggle failed: $e');
      if (mounted) AppToast.show(context, 'Could not save that. Please try again.', type: AppToastType.info);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = _subscribed;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _busy ? null : _toggle,
        icon: Icon(on ? Icons.notifications_active : Icons.notifications_none, size: 20),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(on ? (widget.compact ? 'Notifying (cancel)' : "We'll notify you (tap to cancel)") : (widget.compact ? 'Notify me' : 'Notify me when back'),
              style: TextStyle(fontSize: widget.compact ? 14 : 15, fontWeight: FontWeight.w800)),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: on ? AppColors.swatchEDF0F5 : AppColors.primary,
          foregroundColor: on ? AppColors.textPrimary : Colors.white,
          padding: widget.compact ? const EdgeInsets.symmetric(horizontal: 10) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(widget.height / 2)),
        ),
      ),
    );
  }
}
