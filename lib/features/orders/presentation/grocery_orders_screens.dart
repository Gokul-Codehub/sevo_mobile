import '../domain/reorder.dart';
import '../../../shared/widgets/cart_fly.dart' show flyToCart;
import '../../../core/refresh/refresh_runner.dart';
import '../../booking/presentation/widgets/book_again_actions.dart';
import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/services/customer_live_updates.dart' show LivePollPace;
import '../../../core/storage/app_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/errors/error_manager.dart';
import '../../../core/navigation/safe_back.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/grocery_theme.dart';
import '../../../shared/utils/app_toast.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../../shared/widgets/bill_details_section.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../data/grocery_orders_repository.dart';
import '../../tracking/data/tracking_service.dart';
import '../../tracking/domain/tracking_models.dart';
import '../../tracking/presentation/widgets/order_live_map.dart';
import 'order_invoices_card.dart';
import 'order_payment_card.dart';
import 'payment_badge.dart';
import 'order_returns.dart';
import '../../prebooking/data/prebooking_models.dart';
import '../../catalog/data/marketplace_catalog_repository.dart' show marketplaceProductDetailProvider;
import '../../prebooking/data/prebooking_repository.dart';
import 'package:calservices_customer/shared/widgets/nav_space.dart';

const _green = AppColors.swatch1B7F4B;
const _greenSoft = Color(0xFFE8F6EE);
const _page = AppColors.swatchF6F8FA;

String _rupees(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';

AppBar _bar(BuildContext context, String title) => AppBar(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy, fontSize: 18)),
      leading: BackButton(onPressed: context.goBack),
      backgroundColor: Colors.white,
      foregroundColor: AppColors.navy,
      elevation: 0,
    );

Color _stageColor(OrderStage s) => switch (s) {
      OrderStage.delivered => _green,
      OrderStage.cancelled => AppColors.red800,
      OrderStage.outForDelivery => const Color(0xFFE65100),
      _ => AppColors.navy,
    };

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.stage, {this.takeaway = false, this.label});
  final OrderStage stage;
  final bool takeaway;

  /// Replaces the stage's own title (the live tracker says "Arrived" while the order is still "On the way").
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = _stageColor(stage);
    final label = this.label ?? stageTitleFor(stage, takeaway: takeaway);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: c.withValues(alpha: 0.12), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (stage == OrderStage.outForDelivery) ...[
          PulseDot(size: 7, color: c),
          const SizedBox(width: 5),
        ],
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Text(
            label,
            key: ValueKey(label),
            style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12),
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────────────── Orders list ─────────────────────────────────

/// Pull-to-refresh for the orders list: waits for the new list (never longer than the shared limit).
Future<void> _reloadOrders(BuildContext context, WidgetRef ref) {
  return RefreshRunner.run(context, [() => ref.refresh(groceryOrdersProvider.future)]);
}

/// Profile -> My grocery orders. Active / Delivered / Cancelled, each order with a live progress bar.
class GroceryOrdersScreen extends ConsumerStatefulWidget {
  const GroceryOrdersScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  ConsumerState<GroceryOrdersScreen> createState() => _GroceryOrdersScreenState();
}

class _GroceryOrdersScreenState extends ConsumerState<GroceryOrdersScreen> with WidgetsBindingObserver {
  Timer? _poll;
  final _pace = LivePollPace();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // QA GAVM06: order progress only moved after a manual refresh. Re-read the list quietly (the old list stays on
    // screen) every 10 s while any order is still in flight.
    _poll = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_pace.due()) return;
      final all = ref.read(groceryOrdersProvider).valueOrNull;
      // Never restart a load that is still running (a slow server would otherwise never finish).
      if (mounted && !ref.read(groceryOrdersProvider).isLoading && (all == null || all.any((o) => o.isActive))) {
        ref.invalidate(groceryOrdersProvider);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !ref.read(groceryOrdersProvider).isLoading) {
      ref.invalidate(groceryOrdersProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(groceryOrdersProvider);
    return GroceryTheme(
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: _page,
          appBar: AppBar(
            title: const Text('My Orders', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy, fontSize: 18)),
            leading: BackButton(onPressed: context.goBack),
            backgroundColor: Colors.white,
            elevation: 0,
            bottom: const TabBar(
              labelColor: AppColors.navy,
              unselectedLabelColor: AppColors.textSecondary,
              indicatorColor: AppColors.navy,
              labelStyle: TextStyle(fontWeight: FontWeight.w800),
              tabs: [Tab(text: 'Active'), Tab(text: 'Delivered'), Tab(text: 'Cancelled')],
            ),
          ),
          body: TabBarView(children: [
            for (final stage in const [0, 1, 2])
              orders.when(
                skipLoadingOnReload: true,
                loading: () => const LoadingState(),
                error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(groceryOrdersProvider)),
                data: (all) => stage == 0
                    ? _OrderList(orders: all.where((o) => o.isActive).toList(), empty: 'No active orders', onRefresh: () => _reloadOrders(context, ref))
                    : stage == 1
                        ? _OrderList(orders: all.where((o) => o.stage == OrderStage.delivered).toList(), empty: 'No delivered orders yet', onRefresh: () => _reloadOrders(context, ref))
                        : _OrderList(orders: all.where((o) => o.stage == OrderStage.cancelled).toList(), empty: 'No cancelled orders', onRefresh: () => _reloadOrders(context, ref)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _OrderList extends StatelessWidget {
  const _OrderList({required this.orders, required this.empty, required this.onRefresh});
  final List<GroceryOrder> orders;
  final String empty;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(children: [
          const SizedBox(height: 80),
          EmptyState(icon: Icons.shopping_bag_outlined, title: empty, body: 'Your grocery orders will show up here.'),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        itemCount: orders.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => FadeSlideIn(
          index: i,
          child: OrderCard(order: orders[i]),
        ),
      ),
    );
  }
}

class OrderCard extends ConsumerStatefulWidget {
  const OrderCard({super.key, required this.order});
  final GroceryOrder order;

  @override
  ConsumerState<OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends ConsumerState<OrderCard> {
  bool _reordering = false;

  /// Adds what can still be bought to the cart at today's price and stock, then opens the cart.
  Future<void> _orderAgain() async {
    setState(() => _reordering = true);
    final plan = await reorderGroceryOrder(ref, widget.order);
    if (!mounted) return;
    setState(() => _reordering = false);
    final text = plan == null ? "We couldn't check today's prices. Please try again." : reorderMessage(plan);
    AppToast.show(context, text, type: (plan == null || plan.isEmpty) ? AppToastType.error : AppToastType.success);
    if (plan != null && !plan.isEmpty) {
      final first = widget.order.items.isEmpty ? null : widget.order.items.first;
      flyToCart(context, imageUrl: first?.image, title: first?.title);
      context.openTab('/cart');
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final o = order;
    final shownNo = ref.watch(preBookNumberByOrderProvider)[o.orderNumber] ?? o.orderNumber;
    return PressScale(
      scale: 0.985,
      child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => context.push('/grocery-orders/${o.orderNumber}'),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('#$shownNo', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFFEFF2F6), borderRadius: BorderRadius.circular(6)),
              child: Text(o.isTakeaway ? 'TAKE AWAY' : 'GROCERY', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
            ),
            if (ref.watch(preBookedOrderNumbersProvider).contains(o.orderNumber)) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(6)),
                child: const Text('PRE-ORDER', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _green)),
              ),
            ],
            PaymentBadge(orderPaymentState(o)),
              ]),
            ),
            const SizedBox(width: 8),
            _StatusChip(o.stage, takeaway: o.isTakeaway),
          ]),
          const SizedBox(height: 10),
          if (o.items.isNotEmpty) ...[
            Row(children: [
              _LineImage(image: o.items.first.image, productId: o.items.first.productId, size: 44, cacheWidth: 140),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  o.items.length > 1 ? '${o.items.first.title} +${o.items.length - 1} more' : o.items.first.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.navy),
                ),
              ),
            ]),
            const SizedBox(height: 10),
          ],
          if (o.stage != OrderStage.cancelled) ...[
            Text(
              o.isTakeaway
                  ? (o.stage == OrderStage.delivered
                      ? 'Picked up'
                      : o.stage == OrderStage.readyForPickup
                          ? 'Ready to collect - show your pickup code at the warehouse'
                          : 'Take Away - collect at the warehouse when it is ready')
                  : o.stage == OrderStage.delivered
                      ? 'Delivered'
                      : (o.slot.isNotEmpty ? 'Delivery slot: ${o.slot}' : 'Estimated delivery will be shared soon'),
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            StageProgressBar(stage: o.stage, compact: true, takeaway: o.isTakeaway),
            const SizedBox(height: 12),
          ],
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Order', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                Text('#$shownNo', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Text('Order total', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              Text(_rupees(o.total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
            ]),
          ]),
          if (o.createdAt != null) ...[
            const SizedBox(height: 8),
            Text('Placed ${formatDmyTime(o.createdAt!)}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          ],
          if ((o.stage == OrderStage.delivered || o.stage == OrderStage.cancelled) && o.items.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerRight, child: AgainButton(label: 'Order again', busy: _reordering, onPressed: _orderAgain)),
          ],
        ]),
      ),
      ),
    );
  }
}

/// The segmented bar from the shipments reference: one segment per step, filled up to the current one.
class StageProgressBar extends StatelessWidget {
  const StageProgressBar({super.key, required this.stage, this.compact = false, this.takeaway = false});
  final OrderStage stage;
  final bool compact;
  final bool takeaway;

  @override
  Widget build(BuildContext context) {
    final stages = takeaway ? kTakeawayStages : kOrderStages;
    final current = stage == OrderStage.cancelled ? -1 : stages.indexWhere((s) => s.stage == stage).clamp(0, stages.length - 1).toInt();
    return Column(children: [
      Row(children: [
        for (var i = 0; i < stages.length; i++) ...[
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              height: 6,
              decoration: BoxDecoration(
                color: i <= current ? _stageColor(stage == OrderStage.delivered ? OrderStage.delivered : OrderStage.confirmed) : AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          if (i != stages.length - 1) const SizedBox(width: 4),
        ],
      ]),
      if (!compact) ...[
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < stages.length; i++)
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: TextStyle(fontSize: 10.5, fontWeight: i == current ? FontWeight.w800 : FontWeight.w500, color: i <= current ? AppColors.navy : AppColors.textSecondary),
                child: Text(
                  (takeaway ? ['Confirmed', 'Packing', 'Ready', 'Picked up'] : ['Confirmed', 'Packing', 'Ready', 'On the way', 'Delivered'])[i],
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ]),
      ],
    ]);
  }
}

// ───────────────────────────────── Order detail ─────────────────────────────────

class GroceryOrderDetailScreen extends ConsumerStatefulWidget {
  const GroceryOrderDetailScreen({super.key, required this.orderNumber});
  final String orderNumber;

  @override
  ConsumerState<GroceryOrderDetailScreen> createState() => _GroceryOrderDetailScreenState();
}

class _GroceryOrderDetailScreenState extends ConsumerState<GroceryOrderDetailScreen> with WidgetsBindingObserver {
  Timer? _poll;
  final _pace = LivePollPace();
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Statuses move on their own (seller packs, rider picks up), so keep the page fresh while the order is active.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_pace.due()) return;
      final o = ref.read(groceryOrderProvider(widget.orderNumber)).valueOrNull;
      if (mounted && (o == null || o.isActive)) ref.invalidate(groceryOrderProvider(widget.orderNumber));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) ref.invalidate(groceryOrderProvider(widget.orderNumber));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _cancel(GroceryOrder o) async {
    final reason = await _askCancelReason(context);
    if (reason == null || !mounted) return;
    setState(() => _cancelling = true);
    final r = await ref.read(groceryOrdersRepositoryProvider).cancel(o.orderNumber, reason: reason);
    if (!mounted) return;
    setState(() => _cancelling = false);
    switch (r) {
      case Success():
        AppToast.show(context, 'Order cancelled.', type: AppToastType.success);
        ref.invalidate(groceryOrderProvider(o.orderNumber));
        ref.invalidate(groceryOrdersProvider);
      case Failure(:final error):
        AppToast.show(context, ErrorManager.present(error).body, type: AppToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(groceryOrderProvider(widget.orderNumber));
    // Live status: the order is re-read at once whenever the live tracker's status changes (it used to wait for the
    // next 10-second refresh, so this page lagged behind the tracking screen), and "Arrived" is shown as soon as the
    // tracker says the rider is at the door.
    final current = async.valueOrNull;
    final tracked = current != null &&
        current.isActive &&
        (current.stage == OrderStage.outForDelivery || (current.rider != null && !current.takeaway && !current.cancellationPending));
    var arrived = false;
    if (tracked) {
      final args = TrackingArgs(identifier: widget.orderNumber, trackingToken: null);
      ref.listen<TrackingUpdate>(trackingProvider(args), (prev, next) {
        if (next.status.isNotEmpty && next.status != prev?.status) {
          ref.invalidate(groceryOrderProvider(widget.orderNumber));
        }
      });
      arrived = current.stage == OrderStage.outForDelivery && ref.watch(trackingProvider(args)).hasArrived;
    }
    return GroceryTheme(
      child: Scaffold(
        backgroundColor: _page,
        appBar: _bar(context, 'Order #${ref.watch(preBookNumberByOrderProvider)[widget.orderNumber] ?? widget.orderNumber}'),
        body: async.when(
          skipLoadingOnReload: true,
          loading: () => const LoadingState(),
          error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(groceryOrderProvider(widget.orderNumber))),
          data: (o) => Column(children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: () {
                  ref.invalidate(groceryOrderProvider(widget.orderNumber));
                  return RefreshRunner.run(context, [() => ref.read(groceryOrderProvider(widget.orderNumber).future)]);
                },
                child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + (o.canCancel ? 0 : MediaQuery.paddingOf(context).bottom)), children: [
                  _Header(order: o, arrived: arrived, preBooked: ref.watch(preBookedOrderNumbersProvider).contains(o.orderNumber), shownNumber: ref.watch(preBookNumberByOrderProvider)[o.orderNumber]),
                  const SizedBox(height: 12),
                  if (o.isTakeaway && o.stage != OrderStage.cancelled) _TakeawayCard(order: o),
                  // Cash order: Cash or Online. Near the top, because the customer may need it with the rider at the door.
                  if (o.riderLink != null)
                    RiderPaymentLinkCard(link: o.riderLink!)
                  else if (o.canPayOnline)
                    OrderPaymentChoiceCard(order: o),
                  if (o.showOtp) _OtpCard(otp: o.deliveryOtp!),
                  // Instant (FAST) orders now carry live tracking from the moment a delivery partner is assigned (heading to the
                  // store), not only once the order is out for delivery. The server only sends a rider when tracking is allowed.
                  if (o.stage == OrderStage.outForDelivery ||
                      (o.rider != null && !o.cancellationPending && o.isActive && !o.takeaway))
                    _RiderCard(order: o, arrived: arrived),
                  if (o.stage != OrderStage.cancelled) _ProgressCard(order: o, arrived: arrived) else _CancelledCard(order: o),
                  if (o.sellerLines.length > 1) _SellerLinesCard(lines: o.sellerLines),
                  _ItemsCard(order: o),
                  if (o.stage == OrderStage.delivered) OrderInvoicesCard(orderNumber: o.orderNumber),
                  OrderReturnsCard(order: o),
                  if (!o.isTakeaway) _InfoCard(icon: Icons.location_on_outlined, title: 'Delivery address', body: o.deliveryAddress.isEmpty ? 'Not available' : o.deliveryAddress),
                  if (!o.canPayOnline) _PaymentCard(order: o),
                  _HelpCard(),
                ]),
              ),
            ),
            if (o.canCancel)
              AboveNavBar(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.red800, side: const BorderSide(color: Color(0xFFFFCDD2)), padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: _cancelling ? null : () => _cancel(o),
                      child: _cancelling ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Cancel order'),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Asks why the customer is cancelling; null when they keep the order.
Future<String?> _askCancelReason(BuildContext context, {String title = 'Cancel this order?', String note = 'We will stop preparing it. If you already paid, the amount is refunded.', String keep = 'Keep order', String confirm = 'Cancel order'}) async {
    const reasons = [
      'Ordered by mistake',
      'Want to change items or address',
      'Found a better price elsewhere',
      'Delivery is taking too long',
      'Other',
    ];
    String picked = reasons.first;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(note),
              const SizedBox(height: 10),
              const Text('Why are you cancelling?', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final r in reasons)
                InkWell(
                  onTap: () => setLocal(() => picked = r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Icon(picked == r ? Icons.radio_button_checked : Icons.radio_button_off,
                          size: 20, color: picked == r ? AppColors.red800 : Colors.black45),
                      const SizedBox(width: 8),
                      Expanded(child: Text(r)),
                    ]),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(keep)),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.red800),
              onPressed: () => Navigator.of(ctx).pop(picked),
              child: Text(confirm),
            ),
          ],
        ),
      ),
    );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.margin = const EdgeInsets.only(bottom: 12)});
  final Widget child;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: margin,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: child,
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.sub});
  final String text;
  final String? sub;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.navy)),
          if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
        ]),
      );
}

class _Header extends StatelessWidget {
  const _Header({required this.order, this.arrived = false, this.preBooked = false, this.shownNumber});
  final String? shownNumber;
  final GroceryOrder order;
  final bool arrived;
  final bool preBooked;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return _Card(
      margin: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FadeSlideIn(
          child: Wrap(spacing: 8, runSpacing: 6, children: [
            BounceOnChange(
              value: '${o.stage}|$arrived',
              child: _StatusChip(o.stage, takeaway: o.isTakeaway, label: arrived ? 'Arrived' : null),
            ),
            if (preBooked)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(20)),
                child: const Text('Pre-ordered', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _green)),
              ),
            if (o.paymentStatus.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: AppColors.surfaceVariant, borderRadius: BorderRadius.circular(20)),
                child: Text('Payment: ${_paymentStatusLabel(o)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        FadeSlideIn(
          index: 1,
          child: Text('Order #${shownNumber ?? o.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.navy)),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 14, runSpacing: 2, children: [
          // The warehouse is only named for Take Away, where the customer has to go there.
          if (o.isTakeaway && o.warehouseName.isNotEmpty) _Meta('Collect from', o.warehouseName),
          if (o.slot.isNotEmpty) _Meta('Slot', o.slot),
        ]),
        if (o.createdAt != null) ...[
          const SizedBox(height: 6),
          Text('Placed ${formatDmyTime(o.createdAt!)}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ],
      ]),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.k, this.v);
  final String k;
  final String v;
  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '$k: ', style: const TextStyle(color: AppColors.textSecondary)),
          TextSpan(text: v, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.navy)),
        ]),
        style: const TextStyle(fontSize: 12.5),
      );
}

class _OtpCard extends StatelessWidget {
  const _OtpCard({required this.otp});
  final String otp;

  @override
  Widget build(BuildContext context) => _Card(
        child: Row(children: [
          const Icon(Icons.verified_user_outlined, color: _green),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('Share this code with the delivery partner when you receive your order.', style: TextStyle(fontSize: 12.5, height: 1.35)),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(10)),
            child: Text(otp, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: 3, color: _green)),
          ),
        ]),
      );
}

/// Take Away: where to collect, how to get there and the pickup code.
class _TakeawayCard extends StatelessWidget {
  const _TakeawayCard({required this.order});
  final GroceryOrder order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final loc = o.pickupLocation;
    final name = (loc?.name ?? '').isNotEmpty ? loc!.name : (o.warehouseName.isNotEmpty ? o.warehouseName : 'SEVONIQ warehouse');
    final address = loc?.address ?? '';
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.storefront_outlined, color: _green, size: 20),
          SizedBox(width: 8),
          Text('Take Away - collect from', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
        ]),
        const SizedBox(height: 6),
        Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
        if (address.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(address, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textSecondary))),
        if ((loc?.mapsUrl ?? '').isNotEmpty || (loc?.phone ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if ((loc?.mapsUrl ?? '').isNotEmpty)
              FilledButton.icon(
                onPressed: () => launchUrl(Uri.parse(loc!.mapsUrl), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.directions_outlined, size: 18),
                label: const Text('Get directions'),
              ),
            if ((loc?.phone ?? '').isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: loc!.phone)),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: const Text('Call warehouse'),
              ),
          ]),
        ],
        const Divider(height: 24),
        if (o.showPickupCode)
          Row(children: [
            const Icon(Icons.key_outlined, color: _green),
            const SizedBox(width: 10),
            const Expanded(child: Text('Pickup code\nShow this at the warehouse counter', style: TextStyle(fontSize: 12.5, height: 1.35))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(10)),
              child: Text(o.pickupCode!, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22, letterSpacing: 3, color: _green)),
            ),
          ])
        else if (o.stage == OrderStage.delivered)
          const Row(children: [
            Icon(Icons.verified_outlined, color: _green, size: 20),
            SizedBox(width: 8),
            Expanded(child: Text('Picked up. Thank you for shopping with us!', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _green))),
          ])
        else
          const Row(children: [
            Icon(Icons.schedule_outlined, size: 20, color: AppColors.textSecondary),
            SizedBox(width: 8),
            Expanded(child: Text('We will notify you when your order is ready. Your pickup code appears here then.', style: TextStyle(fontSize: 12.5, height: 1.35))),
          ]),
        const SizedBox(height: 8),
        const Text('No delivery fee, platform fee or handling fee. Prices include GST.', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ]),
    );
  }
}

class _RiderCard extends StatelessWidget {
  const _RiderCard({required this.order, this.arrived = false});
  final GroceryOrder order;
  final bool arrived;

  @override
  Widget build(BuildContext context) {
    final r = order.rider;
    final eta = r?.etaMinutes;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const CircleAvatar(radius: 20, backgroundColor: _greenSoft, child: Icon(Icons.delivery_dining_rounded, color: _green)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r?.name ?? 'Delivery Partner', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
              Text(
                arrived
                    ? 'Arrived at your doorstep - share the delivery code'
                    : order.stage == OrderStage.outForDelivery
                    ? (eta != null ? 'Arriving in about $eta min' : ((r?.live ?? false) ? 'On the way to you' : 'Waiting for the rider location'))
                    : 'Partner assigned - heading to the store to pick up your order',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ]),
          ),
          if ((r?.phone ?? '').isNotEmpty)
            IconButton.filledTonal(
              tooltip: 'Call delivery partner',
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: r!.phone)),
              icon: const Icon(Icons.call_rounded),
            ),
        ]),
        const SizedBox(height: 12),
        // Live map right here while the order is out for delivery (tap it for the full-screen tracker); before the
        // rider leaves there is nothing to show on a map yet, so the button stays.
        if (order.stage == OrderStage.outForDelivery)
          OrderLiveMap(orderNumber: order.orderNumber)
        else
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
              onPressed: () => context.push('/track/${order.orderNumber}'),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Track live on map'),
            ),
          ),
      ]),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.order, this.arrived = false});
  final GroceryOrder order;
  final bool arrived;

  @override
  Widget build(BuildContext context) {
    // While the rider is at the door the "On the way" step reads "Arrived" (same as the live tracker).
    final stages = [
      for (final st in order.stages)
        if (arrived && st.stage == OrderStage.outForDelivery)
          StageInfo(st.stage, 'Arrived', 'Your delivery partner has arrived - share the delivery code', Icons.home_outlined)
        else
          st,
    ];
    final current = order.stepIndex;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _SectionTitle(order.isTakeaway ? 'Pickup progress' : 'Delivery progress', sub: order.isTakeaway || order.slot.isEmpty ? null : 'Delivery slot: ${order.slot}'),
        for (var i = 0; i < stages.length; i++)
          _TimelineRow(info: stages[i], index: i, done: i < current || order.stage == OrderStage.delivered, current: i == current && order.stage != OrderStage.delivered, last: i == stages.length - 1),
      ]),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.info, required this.index, required this.done, required this.current, required this.last});
  final StageInfo info;
  final int index;
  final bool done;
  final bool current;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final reached = done || current;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 32,
          child: Column(children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: reached ? _green : AppColors.surfaceVariant),
              child: Icon(done ? Icons.check_rounded : info.icon, size: 17, color: reached ? Colors.white : AppColors.textSecondary),
            ),
            if (!last) Expanded(child: Container(width: 2, color: done ? _green : AppColors.border)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 18, top: 3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(info.title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: reached ? _green : AppColors.textSecondary)),
              Text(info.subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// What the customer should read for the payment state. The server marks a cancelled prepaid order "REFUNDED" as soon
/// the payment gateway ACCEPTS the refund, but the money only reaches the bank / UPI app days later - so the app says
/// "initiated" rather than claiming it has already arrived.
String _paymentStatusLabel(GroceryOrder o) {
  final s = o.paymentStatus.toUpperCase();
  final cancelled = o.stage == OrderStage.cancelled;
  switch (s) {
    case 'REFUNDED':
      if (o.refundStatus == 'PROCESSED') return 'Refund sent';
      if (o.refundStatus == 'FAILED') return 'Refund issue - support notified';
      return 'Refund initiated';
    case 'REFUND_PROCESSING':
      return 'Refund processing';
    case 'PAYMENT_CAPTURED_NEEDS_REFUND':
      return 'Refund pending';
    case 'PAID':
      return (cancelled && !o.isCod) ? 'Refund processing' : 'Paid';
    case 'PENDING':
      return cancelled ? 'No payment taken' : 'Pay on ${o.isTakeaway ? 'pickup' : 'delivery'}';
    default:
      return o.paymentStatus;
  }
}

String _cancelledNote(GroceryOrder o) {
  final s = o.paymentStatus.toUpperCase();
  final prepaid = !o.isCod && (s == 'REFUNDED' || s == 'REFUND_PROCESSING' || s == 'PAID' || s == 'PAYMENT_CAPTURED_NEEDS_REFUND');
  if (!prepaid) return 'This order was cancelled. No payment was taken.';
  return 'This order was cancelled. Follow your refund below.';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _shortDate(DateTime d) {
  final l = d.toLocal();
  return '${l.day} ${_months[l.month - 1]}';
}

bool _isPrepaidCancelled(GroceryOrder o) {
  final s = o.paymentStatus.toUpperCase();
  return !o.isCod && (s == 'REFUNDED' || s == 'REFUND_PROCESSING' || s == 'PAID' || s == 'PAYMENT_CAPTURED_NEEDS_REFUND');
}

class _CancelledCard extends StatelessWidget {
  const _CancelledCard({required this.order});
  final GroceryOrder order;

  @override
  Widget build(BuildContext context) => _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.cancel_outlined, color: AppColors.red800),
            const SizedBox(width: 12),
            Expanded(child: Text(_cancelledNote(order), style: const TextStyle(fontSize: 13, height: 1.35))),
          ]),
          if (_isPrepaidCancelled(order)) ...[
            const SizedBox(height: 14),
            _RefundTimeline(order: order),
          ],
        ]),
      );
}

enum _StepState { done, active, failed, waiting }

/// Cancelled -> Refund initiated -> Refund sent: where the customer's money is. Driven by the server's refund status,
/// so it moves on its own (live updates) when the gateway reports the refund as sent.
class _RefundTimeline extends StatelessWidget {
  const _RefundTimeline({required this.order});
  final GroceryOrder order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final amount = _rupees(o.refundAmount ?? o.total);
    final failed = o.refundStatus == 'FAILED';
    final sent = o.refundStatus == 'PROCESSED';
    final initiated = sent || failed || o.refundStatus == 'INITIATED' || o.paymentStatus.toUpperCase() == 'REFUNDED';
    final expected = o.refundInitiatedAt?.add(const Duration(days: 7));

    final steps = <(_StepState, String, String)>[
      (_StepState.done, 'Order cancelled', 'Your payment of ${_rupees(o.total)} is being returned.'),
      (
        initiated ? _StepState.done : _StepState.active,
        initiated ? 'Refund initiated' : 'Refund being arranged',
        initiated
            ? '$amount sent to your original payment method${o.refundInitiatedAt != null ? ' on ${_shortDate(o.refundInitiatedAt!)}' : ''}.'
            : 'We are starting your refund of $amount. This page updates by itself.',
      ),
      if (failed)
        (_StepState.failed, 'Refund needs attention', 'Your bank did not accept it. Our team is fixing this - contact support with order #${o.orderNumber} if it takes long.')
      else if (sent)
        (
          _StepState.done,
          'Refund sent to your bank',
          'It can take 5-7 working days to show in your account${o.refundProcessedAt != null ? ' (sent ${_shortDate(o.refundProcessedAt!)})' : ''}.'
        )
      else
        (
          initiated ? _StepState.active : _StepState.waiting,
          'Money reaches your account',
          expected != null ? 'Usually by ${_shortDate(expected)} (5-7 working days).' : 'Usually within 5-7 working days.',
        ),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < steps.length; i++)
        _RefundStep(state: steps[i].$1, title: steps[i].$2, body: steps[i].$3, last: i == steps.length - 1),
      if (o.refundId.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 32, top: 2),
          child: Text('Refund reference: ${o.refundId}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ),
    ]);
  }
}

class _RefundStep extends StatelessWidget {
  const _RefundStep({required this.state, required this.title, required this.body, required this.last});
  final _StepState state;
  final String title;
  final String body;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (state) {
      _StepState.done => (Icons.check_circle, Colors.green.shade700),
      _StepState.active => (Icons.timelapse_rounded, AppColors.navy),
      _StepState.failed => (Icons.error_outline_rounded, AppColors.red800),
      _StepState.waiting => (Icons.radio_button_unchecked, Colors.black38),
    };
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 24,
          child: Column(children: [
            Icon(icon, size: 20, color: color),
            if (!last) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 2), color: Colors.black12)),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 4 : 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: state == _StepState.waiting ? Colors.black45 : color)),
              const SizedBox(height: 2),
              Text(body, style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.textSecondary)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _SellerLinesCard extends StatelessWidget {
  const _SellerLinesCard({required this.lines});
  final List<SellerLine> lines;

  @override
  Widget build(BuildContext context) => _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _SectionTitle('Shipments in this order'),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(child: Text('Shipment ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
                _StatusChip(lines[i].stage),
              ]),
            ),
        ]),
      );
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order});
  final GroceryOrder order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Column(children: [
      _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _SectionTitle('Items in this order (${o.items.length})'),
        for (final i in o.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              _LineImage(image: i.image, productId: i.productId),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                  Text('${i.pack.isEmpty ? '' : '${i.pack} · '}Qty ${i.quantity}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                ]),
              ),
              Text(_rupees(i.amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            ]),
          ),
      ]),
      ),
      Padding(padding: const EdgeInsets.only(bottom: 12), child: _bill(o)),
    ]);
  }

  Widget _bill(GroceryOrder o) => BillDetailsSection(
        rows: groceryBillRows(o),
        totalLabel: groceryBillTotalLabel(o),
        totalValue: _rupees(o.total),
      );
}

/// The lines of an order's bill, in the same order as the cart: MRP, product discount, item total, delivery, coupon.
/// They always add up to [GroceryOrder.total]. Only what the server recorded is shown; a difference it did not explain
/// is still listed, so the customer never sees numbers that do not add up.
@visibleForTesting
List<BillRow> groceryBillRows(GroceryOrder o) {
  final sub = o.subtotal;
  final fee = o.isTakeaway ? 0.0 : (o.deliveryFee ?? 0.0);
  // MRP is shown only when the item lines really are the whole item total and at least one was sold below its MRP.
  final lineTotal = o.items.fold<double>(0, (s, i) => s + i.amount);
  final mrpTotal = o.items.fold<double>(0, (s, i) => s + ((i.mrp ?? 0) > i.unitPrice ? i.mrp! * i.quantity : i.amount));
  final saving = sub != null && (lineTotal - sub).abs() < 0.01 ? mrpTotal - sub : 0.0;
  final unexplained = sub == null ? 0.0 : o.total - (sub + fee - o.couponDiscount);
  return [
    if (saving > 0.009) BillRow('MRP', _rupees(mrpTotal)),
    if (saving > 0.009) BillRow('Product discount', '-${_rupees(saving)}', kind: BillRowKind.discount),
    if (sub != null) BillRow('Item total', _rupees(sub)),
    if (o.isTakeaway)
      const BillRow('Delivery charges', 'Not applicable')
    else if (o.deliveryFee != null)
      BillRow('Delivery charges', fee == 0 ? 'FREE' : '+${_rupees(fee)}', kind: fee == 0 ? BillRowKind.free : BillRowKind.normal),
    if (o.couponDiscount > 0)
      BillRow(o.couponCode.isEmpty ? 'Coupon discount' : 'Coupon discount (${o.couponCode})', '-${_rupees(o.couponDiscount)}', kind: BillRowKind.discount),
    if (unexplained < -0.009)
      BillRow('Discount', '-${_rupees(-unexplained)}', kind: BillRowKind.discount)
    else if (unexplained > 0.009)
      BillRow('Other charges', '+${_rupees(unexplained)}'),
  ];
}

/// "Total paid" once the money is in, what is still to be paid for cash orders, else "Bill total".
@visibleForTesting
String groceryBillTotalLabel(GroceryOrder o) {
  if (o.paymentStatus.toUpperCase() == 'PAID') return 'Total paid';
  if (o.isCod) return o.isTakeaway ? 'Amount to pay on pickup' : 'Amount to pay on delivery';
  return 'Bill total';
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => _Card(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: AppColors.navy),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 4),
              Text(body, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary)),
            ]),
          ),
        ]),
      );
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.order});
  final GroceryOrder order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final method = o.isCod ? (o.isTakeaway ? 'Cash on Pickup' : 'Cash on Delivery') : (const {'', 'ONLINE', 'RAZORPAY', 'PAYTM'}.contains(o.paymentMethod.toUpperCase()) ? 'Online payment' : o.paymentMethod);
    return _InfoCard(
      icon: Icons.payments_outlined,
      title: 'Payment method',
      body: '$method${o.paymentStatus.isEmpty ? '' : ' (${_paymentStatusLabel(o)})'}',
    );
  }
}

class _HelpCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _Card(
        child: Column(children: [
          const Text('Need help with your order?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
          const SizedBox(height: 4),
          const Text('Our support team is here to help.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: () => context.push('/support'), child: const Text('Contact support')),
        ]),
      );
}


/// Where a Pre Booking stands, in the same words and colours as a normal order. Before an order exists it is
/// "Pending approval" then "Accepted"; once the delivery order exists the order's own stage is shown. [step] is the
/// position on the 7-step line (2 booking steps + the 5 order steps), -1 when rejected / cancelled.
({OrderStage stage, String label, int step}) _preBookState(PreBooking b, GroceryOrder? o) {
  if (o != null) {
    return (stage: o.stage, label: o.stageLabel, step: o.stage == OrderStage.cancelled ? -1 : 2 + o.stepIndex);
  }
  return switch (b.status.toUpperCase()) {
    'ACCEPTED' => (stage: OrderStage.confirmed, label: 'Accepted', step: 1),
    'MOVED_TO_SLOT' => (stage: OrderStage.confirmed, label: 'Scheduled', step: 2),
    'FULFILLED' => (stage: OrderStage.delivered, label: 'Delivered', step: 6),
    'REJECTED' => (stage: OrderStage.cancelled, label: 'Rejected', step: -1),
    'CANCELLED' => (stage: OrderStage.cancelled, label: 'Cancelled', step: -1),
    _ => (stage: OrderStage.confirmed, label: 'Pending approval', step: 0),
  };
}

/// The status pill for a Pre Booking: identical to an order's pill.
class PreBookStatusChip extends ConsumerWidget {
  const PreBookStatusChip({super.key, required this.booking});
  final PreBooking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final number = booking.fulfilledOrderNumber ?? '';
    final order = number.isEmpty ? null : (ref.watch(groceryOrdersProvider).valueOrNull ?? const <GroceryOrder>[]).where((o) => o.orderNumber == number).firstOrNull;
    final st = _preBookState(booking, order);
    return _StatusChip(st.stage, label: st.label);
  }
}

/// A product thumbnail for an order / booking line. Uses the photo the server sent; when it sent none, loads the
/// product's own photo (when the product is known) before settling for the basket icon.
class _LineImage extends ConsumerWidget {
  const _LineImage({this.image, this.productId, this.size = 44, this.cacheWidth = 200});
  final String? image;
  final int? productId;
  final double size;
  final int cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String? url = (image ?? '').isEmpty ? null : image;
    if (url == null && productId != null) {
      final d = ref.watch(marketplaceProductDetailProvider(productId!)).valueOrNull;
      final u = d?.thumbnailUrl ?? d?.primaryImage;
      if (u != null && u.isNotEmpty) url = u;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? Container(color: AppColors.surfaceVariant, child: const Icon(Icons.shopping_basket_outlined, size: 20, color: AppColors.textSecondary))
            : CachedNetworkImage(imageUrl: url, cacheManager: AppCache.pictures, fit: BoxFit.cover, memCacheWidth: cacheWidth, errorWidget: (_, __, ___) => Container(color: AppColors.surfaceVariant)),
      ),
    );
  }
}

/// A Pre Booking in a list, laid out exactly like an order's card.
class PreBookingCard extends ConsumerWidget {
  const PreBookingCard({super.key, required this.b});
  final PreBooking b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final number = b.fulfilledOrderNumber ?? '';
    final order = number.isEmpty ? null : (ref.watch(groceryOrdersProvider).valueOrNull ?? const <GroceryOrder>[]).where((o) => o.orderNumber == number).firstOrNull;
    final st = _preBookState(b, order);
    final first = b.items.isEmpty ? null : b.items.first;
    final date = b.date == null ? '' : _shortDate(b.date!);
    final slot = [date, b.slotWindow].where((e) => e.isNotEmpty).join(', ');
    const steps = 7;
    return PressScale(
      scale: 0.985,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/prebookings/${b.orderNumber}'),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('#${b.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFEFF2F6), borderRadius: BorderRadius.circular(6)),
                    child: const Text('GROCERY', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(6)),
                    child: const Text('PRE-ORDER', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _green)),
                  ),
                  PaymentBadge(preBookingPaymentState(b, order)),
                ]),
              ),
              const SizedBox(width: 8),
              _StatusChip(st.stage, label: st.label),
            ]),
            const SizedBox(height: 10),
            if (first != null) ...[
              Row(children: [
                _LineImage(productId: first.sellerProductId, size: 44, cacheWidth: 140),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    b.items.length > 1 ? '${first.title} +${b.items.length - 1} more' : first.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.navy),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
            ],
            if (st.stage != OrderStage.cancelled) ...[
              Text(
                st.stage == OrderStage.delivered ? 'Delivered' : (slot.isNotEmpty ? 'Delivery slot: $slot' : 'Delivery slot will be confirmed soon'),
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Row(children: [
                for (var i = 0; i < steps; i++) ...[
                  Expanded(
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: i <= st.step ? _stageColor(st.stage == OrderStage.delivered ? OrderStage.delivered : OrderStage.confirmed) : AppColors.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  if (i != steps - 1) const SizedBox(width: 4),
                ],
              ]),
              const SizedBox(height: 12),
            ] else if (b.rejectionReason.isNotEmpty || b.isOnline) ...[
              Text(
                [if (b.rejectionReason.isNotEmpty) b.rejectionReason, if (b.isOnline) 'Your payment will be refunded.'].join(' '),
                style: const TextStyle(fontSize: 12.5, color: AppColors.red800, height: 1.35),
              ),
              const SizedBox(height: 12),
            ],
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Pre-order', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  Text('#${b.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(b.isOnline ? 'Paid online' : 'Pay on delivery', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                Text(_rupees(b.total.toDouble()), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.navy)),
              ]),
            ]),
            if (b.createdAt != null) ...[
              const SizedBox(height: 8),
              Text('Placed ${formatDmyTime(b.createdAt!)}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
            ],
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Pre Booking details ─────────────────────────
// Same look as a grocery order's page (header, progress, items + bill, address, payment, help), fed by the Pre Booking.

/// A Pre Booking's page. It is found in the customer's own Pre Booking list (there is no separate detail call).
class PreBookingDetailScreen extends ConsumerStatefulWidget {
  const PreBookingDetailScreen({super.key, required this.orderNumber});
  final String orderNumber;

  @override
  ConsumerState<PreBookingDetailScreen> createState() => _PreBookingDetailScreenState();
}

class _PreBookingDetailScreenState extends ConsumerState<PreBookingDetailScreen> {
  String get orderNumber => widget.orderNumber;
  Timer? _poll;
  final _pace = LivePollPace();
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    // The vendor accepts / schedules it: re-read quietly every 5 s (and the linked order every 5 s once it exists).
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_pace.due()) return;
      final list = ref.read(myPreBookingsProvider);
      final b = list.valueOrNull?.where((x) => x.orderNumber == orderNumber).firstOrNull;
      if ((b == null || b.isActive || !(b.fulfilledOrderNumber ?? '').isNotEmpty) && !list.isLoading) ref.invalidate(myPreBookingsProvider);
      final linked = b?.fulfilledOrderNumber ?? '';
      if (linked.isNotEmpty && !ref.read(groceryOrdersProvider).isLoading) ref.invalidate(groceryOrdersProvider);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Cancels the pre-booking itself while it is still waiting for the vendor (online payments are refunded).
  Future<void> _cancelBooking(PreBooking b) async {
    final reason = await _askCancelReason(
      context,
      title: 'Cancel this pre-order?',
      note: b.isOnline ? 'Your online payment will be refunded to the original payment method.' : 'No payment has been taken.',
      keep: 'Keep booking',
      confirm: 'Cancel pre-order',
    );
    if (reason == null || !mounted) return;
    setState(() => _cancelling = true);
    final r = await ref.read(preBookingRepositoryProvider).cancel(b.id, reason: reason);
    if (!mounted) return;
    setState(() => _cancelling = false);
    switch (r) {
      case Success():
        AppToast.show(context, 'Pre-order cancelled.', type: AppToastType.success);
        ref.invalidate(myPreBookingsProvider);
      case Failure(:final error):
        AppToast.show(context, ErrorManager.present(error).body, type: AppToastType.error);
        ref.invalidate(myPreBookingsProvider);
    }
  }

  /// Cancels the delivery order made from this pre-booking, exactly like cancelling any normal order.
  Future<void> _cancelLinked(GroceryOrder o) async {
    final reason = await _askCancelReason(context);
    if (reason == null || !mounted) return;
    setState(() => _cancelling = true);
    final r = await ref.read(groceryOrdersRepositoryProvider).cancel(o.orderNumber, reason: reason);
    if (!mounted) return;
    setState(() => _cancelling = false);
    switch (r) {
      case Success():
        AppToast.show(context, 'Order cancelled.', type: AppToastType.success);
        ref.invalidate(groceryOrdersProvider);
        ref.invalidate(myPreBookingsProvider);
      case Failure(:final error):
        AppToast.show(context, ErrorManager.present(error).body, type: AppToastType.error);
    }
  }

  // Two Pre Booking steps, then the same five steps every order has.
  static final _lineInfo = <StageInfo>[
    const StageInfo(OrderStage.confirmed, 'Pre-order placed', 'Waiting for our team to approve it', Icons.event_note_outlined),
    const StageInfo(OrderStage.confirmed, 'Pre-order accepted', 'We will arrange your items for the day you chose', Icons.verified_outlined),
    ...kOrderStages,
  ];

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(myPreBookingsProvider);
    final found = async.valueOrNull?.where((b) => b.orderNumber == orderNumber).firstOrNull;
    final linkedNo = found?.fulfilledOrderNumber ?? '';
    final linkedOrder = linkedNo.isEmpty ? null : (ref.watch(groceryOrdersProvider).valueOrNull ?? const <GroceryOrder>[]).where((o) => o.orderNumber == linkedNo).firstOrNull;
    final canCancel = linkedOrder != null ? linkedOrder.canCancel : found?.status.toUpperCase() == 'BOOKED';
    return GroceryTheme(
      child: Scaffold(
        backgroundColor: _page,
        appBar: _bar(context, 'Pre-order #$orderNumber'),
        body: found == null
            ? (async.isLoading
                ? const LoadingState()
                : async.hasError
                    ? ErrorState.from(async.error, onRetry: () => ref.invalidate(myPreBookingsProvider))
                    : const EmptyState(icon: Icons.event_busy_outlined, title: 'Pre-order not found', body: 'It may have been removed. Pull to refresh your bookings.'))
            : Column(children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(myPreBookingsProvider);
                      await ref.read(myPreBookingsProvider.future).catchError((_) => <PreBooking>[]);
                    },
                    child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + (canCancel ? 0 : MediaQuery.paddingOf(context).bottom)), children: _sections(context, found, linkedOrder)),
                  ),
                ),
                if (canCancel)
                  AboveNavBar(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: AppColors.red800, side: const BorderSide(color: Color(0xFFFFCDD2)), padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: _cancelling ? null : () => linkedOrder != null ? _cancelLinked(linkedOrder) : _cancelBooking(found),
                          child: _cancelling
                              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : Text(linkedOrder != null ? 'Cancel order' : 'Cancel pre-order'),
                        ),
                      ),
                    ),
                  ),
              ]),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, PreBooking b, GroceryOrder? o) {
    final st = _preBookState(b, o);
    final dateText = b.date == null ? '' : '${_shortDate(b.date!)}${b.date!.year == DateTime.now().year ? '' : ' ${b.date!.year}'}';
    final slot = [dateText, b.slotWindow].where((e) => e.isNotEmpty).join(', ');
    final linked = b.fulfilledOrderNumber;
    final sub = b.items.fold<double>(0, (a, i) => a + i.lineAmount.toDouble());
    final total = b.total.toDouble();
    final unpaidCod = !b.isOnline && b.paymentStatus.toUpperCase() != 'PAID';
    return [
      _Card(
        margin: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 6, children: [
            _StatusChip(st.stage, label: st.label),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(20)),
              child: const Text('Pre-ordered', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _green)),
            ),
            if (b.paymentStatusLabel.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: AppColors.surfaceVariant, borderRadius: BorderRadius.circular(20)),
                child: Text('Payment: ${b.paymentStatusLabel}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              ),
          ]),
          const SizedBox(height: 10),
          Text('Pre-order #${b.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.navy)),
          if (slot.isNotEmpty) ...[
            const SizedBox(height: 6),
            _Meta('Delivery', slot),
          ],
          if (b.createdAt != null) ...[
            const SizedBox(height: 6),
            Text('Placed ${formatDmyTime(b.createdAt!)}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      if (b.isRejected || b.isCancelled || st.stage == OrderStage.cancelled)
        _Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _SectionTitle(b.isRejected ? 'We could not fulfil this booking' : 'This booking was cancelled'),
            Text(
              [
                if (b.rejectionReason.isNotEmpty) b.rejectionReason,
                if (b.isOnline) 'Your online payment will be refunded to the original payment method.' else 'No payment was taken.',
              ].join(' '),
              style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary),
            ),
          ]),
        )
      else
        _Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _SectionTitle('Booking progress', sub: slot.isEmpty ? null : 'Delivery: $slot'),
            for (var i = 0; i < _lineInfo.length; i++)
              _TimelineRow(
                info: _lineInfo[i],
                index: i,
                done: i < st.step || st.stage == OrderStage.delivered,
                current: i == st.step && st.stage != OrderStage.delivered,
                last: i == _lineInfo.length - 1,
              ),
          ]),
        ),
      // Once the vendor has made the delivery order, tracking is exactly the normal order's: delivery code, the rider
      // with a live map while out for delivery, and the "Track live on map" button before that.
      if (linked != null && linked.isNotEmpty && !b.isRejected && !b.isCancelled && st.stage != OrderStage.cancelled) ...[
        if (o != null && o.showOtp) _OtpCard(otp: o.deliveryOtp!),
        if (o != null && o.isActive && !o.takeaway && !o.cancellationPending && (o.stage == OrderStage.outForDelivery || o.rider != null))
          _RiderCard(
            order: o,
            arrived: o.stage == OrderStage.outForDelivery &&
                ref.watch(trackingProvider(TrackingArgs(identifier: linked, trackingToken: null))).hasArrived,
          )
        else
          _Card(
            child: Row(children: [
              const Icon(Icons.local_shipping_outlined, color: _green),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  o != null && o.stage == OrderStage.delivered ? 'Delivered' : 'Your delivery order is created',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              // The app's default FilledButton is full-width; inside a Row that squeezed the text to nothing.
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => o != null && o.isActive && !o.takeaway
                    ? context.push('/track/$linked')
                    : context.push('/grocery-orders/$linked'),
                child: Text(o != null && o.isActive && !o.takeaway ? 'Track live' : 'View order'),
              ),
            ]),
          ),
      ],
      _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _SectionTitle('Items in this booking (${b.items.length})'),
          for (final i in b.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                _LineImage(productId: i.sellerProductId),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    Text('${i.sizeText.isEmpty ? '' : '${i.sizeText} · '}Qty ${i.quantity}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ]),
                ),
                Text(_rupees(i.lineAmount.toDouble()), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              ]),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: BillDetailsSection(
          rows: [
            BillRow('Item total', _rupees(sub)),
            if ((total - sub).abs() > 0.009) BillRow(total > sub ? 'Other charges' : 'Discount', '${total > sub ? '+' : '-'}${_rupees((total - sub).abs())}', kind: total > sub ? BillRowKind.normal : BillRowKind.discount),
          ],
          totalLabel: unpaidCod ? 'Amount to pay on delivery' : 'Bill total',
          totalValue: _rupees(total),
        ),
      ),
      _InfoCard(icon: Icons.location_on_outlined, title: 'Delivery address', body: b.deliveryAddress.isEmpty ? 'Not available' : b.deliveryAddress),
      _InfoCard(
        icon: Icons.payments_outlined,
        title: 'Payment method',
        body: '${b.isOnline ? 'Paid online' : 'Cash on Delivery'}${b.paymentStatusLabel.isEmpty ? '' : ' (${b.paymentStatusLabel})'}',
      ),
      _HelpCard(),
    ];
  }
}
