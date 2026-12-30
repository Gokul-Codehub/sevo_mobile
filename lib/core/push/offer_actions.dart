import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/booking/domain/cart_notifier.dart' show cartProvider, isUserAuthenticatedProvider;
import '../../features/catalog/data/marketplace_catalog_repository.dart' show marketplaceProductByKeyProvider;
import '../../routing/app_router.dart' show rootNavigatorKey;
import '../../shared/utils/app_toast.dart';
import '../utils/app_logger.dart';
import 'launch_gate.dart';
import 'offer_push.dart';
import 'push_manager.dart' show PushManager, PushRepository;

/// What happens when the customer taps an offer notification or one of its buttons.
class OfferActions {
  OfferActions({required this.ref, required this.repository, required this.openRoute});
  final Ref ref;
  final PushRepository repository;
  final void Function(String route) openRoute;

  /// Taps that arrived before the sign-in of this start was known; sent by [flushOpened].
  final List<OfferPush> _unreported = [];

  void handle(OfferPush offer, String? actionId) {
    _countOpened(offer);
    final button = offer.buttonFor(actionId);
    void run([String? _]) => unawaited(_run(offer, button));
    // Opened from a closed app: let the launch splash finish first.
    if (LaunchGate.hold('/', run)) return;
    run();
  }

  void _countOpened(OfferPush offer) {
    if (offer.isTest) return;
    if (ref.read(isUserAuthenticatedProvider)) {
      unawaited(repository.reportOpened('${offer.campaignId}', '${offer.recipientId}'));
    } else {
      _unreported.add(offer);
    }
  }

  /// Call when the customer turns out to be signed in.
  void flushOpened() {
    final waiting = [..._unreported];
    _unreported.clear();
    for (final o in waiting) {
      unawaited(repository.reportOpened('${o.campaignId}', '${o.recipientId}'));
    }
  }

  Future<void> _run(OfferPush offer, OfferButton? button) async {
    try {
      switch (button?.action) {
        case 'add_to_cart':
          await _addToCart(button!.productId);
        case 'remind':
          await _remind(offer);
        case 'open':
          _open(button!.route);
        default:
          _open(offer.route);
      }
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'offer_actions $e');
    }
  }

  void _open(String route) {
    final target = PushManager.appRouteFor(route);
    if (target != null) openRoute(target);
  }

  Future<void> _addToCart(int productId) async {
    if (productId <= 0) return;
    final key = 'seller-hub-$productId';
    final product = await ref.read(marketplaceProductByKeyProvider(key).future);
    final item = product?.toServiceItem();
    if (item == null || !item.inStock) {
      // Sold out or gone since the push: the product page says so and offers what is possible.
      openRoute('/products/$key');
      return;
    }
    ref.read(cartProvider.notifier).addService(item);
    openRoute('/cart');
    _say('${item.title} is in your cart');
  }

  Future<void> _remind(OfferPush offer) async {
    if (offer.isTest) {
      _say('Reminder button works (test message)');
      return;
    }
    final at = await repository.remindLater(offer.recipientId);
    _say(at == null ? 'We could not set the reminder. The offer is in your notifications.' : 'We will remind you ${_when(at)}', ok: at != null);
  }

  static String _when(DateTime at) {
    final t = at.toLocal(), now = DateTime.now();
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final clock = '$hour:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
    return t.day == now.day && t.month == now.month ? 'at $clock' : 'tomorrow at $clock';
  }

  void _say(String text, {bool ok = true}) {
    // After the frame, so the message sits on top of the screen that was just opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final overlay = rootNavigatorKey.currentState?.overlay;
      if (overlay != null) AppToast.show(overlay.context, text, type: ok ? AppToastType.success : AppToastType.info, overlayOverride: overlay);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}
