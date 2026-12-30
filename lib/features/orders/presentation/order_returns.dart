import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/errors/error_manager.dart';
import '../../../core/navigation/safe_back.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/grocery_theme.dart';
import '../../../shared/utils/app_toast.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/widgets/state_widgets.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../data/grocery_orders_repository.dart';
import '../data/order_returns_repository.dart';
import '../data/return_photos.dart';
import '../../feedback/presentation/widgets/review_photo_picker.dart';
import 'package:calservices_customer/shared/widgets/nav_space.dart';

const _green = AppColors.swatch1B7F4B;

String _rupees(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';

Color _stageColor(ReturnStage s) => switch (s) {
      ReturnStage.refunded || ReturnStage.replaced => _green,
      ReturnStage.rejected || ReturnStage.cancelled => AppColors.red800,
      _ => const Color(0xFFE65100),
    };

/// On the order page: the returns already filed (with where each one stands) and, for a delivered order still inside
/// the return window, the "Return items" button.
class OrderReturnsCard extends ConsumerWidget {
  const OrderReturnsCard({super.key, required this.order});
  final GroceryOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final returns = ref.watch(orderReturnsProvider(order.orderNumber)).valueOrNull ?? const <ReturnRequest>[];
    if (returns.isEmpty && !order.canReturn) return const SizedBox.shrink();
    return FadeSlideIn(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Returns & refunds', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.navy)),
          const SizedBox(height: 10),
          for (var i = 0; i < returns.length; i++)
            FadeSlideIn(index: i, child: _ReturnRow(returns[i], orderNumber: order.orderNumber)),
          if (order.canReturn) ...[
            if (returns.isNotEmpty) const SizedBox(height: 6),
            PressScale(
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () async {
                    await context.push('/grocery-orders/${order.orderNumber}/return');
                    ref.invalidate(orderReturnsProvider(order.orderNumber));
                  },
                  icon: const Icon(Icons.assignment_return_outlined, size: 18),
                  label: const Text('Return items'),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Returns are accepted within 7 days of delivery.', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Who is collecting the items, when, and (only while they are at the door) the code to hand over.
class _PickupInfo extends StatelessWidget {
  const _PickupInfo(this.p);
  final ReturnPickup p;

  String _window() {
    final a = p.windowStart, b = p.windowEnd;
    if (a == null) return '';
    return b == null ? formatDmyTime(a) : '${formatDmyTime(a)} - ${formatDmyTime(b)}';
  }

  @override
  Widget build(BuildContext context) {
    final window = _window();
    if (p.partnerName.isEmpty && window.isEmpty && p.otp.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: const [
          Icon(Icons.local_shipping_outlined, size: 16, color: AppColors.navy),
          SizedBox(width: 6),
          Text('Pickup', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppColors.navy)),
        ]),
        if (p.partnerName.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Delivery partner: ${p.partnerName}', style: const TextStyle(fontSize: 12))),
        if (window.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Pickup window: $window', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
        if (p.otp.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFE8F5EE), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Expanded(child: Text('Your partner is here - share this code to hand over the items', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600))),
              const SizedBox(width: 8),
              Text(p.otp, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 3, color: _green)),
            ]),
          ),
      ]),
    );
  }
}

/// Requested -> approved -> picked up -> received -> checked -> refunded, as the server reports it.
class _ReturnTimeline extends StatelessWidget {
  const _ReturnTimeline(this.steps);
  final List<ReturnStep> steps;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(children: [
        for (var i = 0; i < steps.length; i++)
          FadeSlideIn(
            index: i,
            offset: 8,
            duration: const Duration(milliseconds: 320),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Icon(
                    steps[i].failed
                        ? Icons.cancel_rounded
                        : (steps[i].done
                            ? Icons.check_circle_rounded
                            : (steps[i].current
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded)),
                    key: ValueKey('${steps[i].label}-${steps[i].done}-${steps[i].current}-${steps[i].failed}'),
                    size: 17,
                    color: steps[i].failed
                        ? AppColors.red800
                        : (steps[i].done || steps[i].current ? _green : const Color(0xFFB0B8C4)),
                  ),
                ),
                if (i < steps.length - 1)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    width: 2,
                    height: 16,
                    color: steps[i].done && !steps[i].current ? _green : AppColors.border,
                  ),
              ]),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: steps[i].current ? FontWeight.w800 : FontWeight.w500,
                      color: steps[i].done || steps[i].current ? AppColors.textPrimary : AppColors.textSecondary,
                    ),
                    child: Text(
                      steps[i].at != null && steps[i].done
                          ? '${steps[i].label} · ${formatDmyTime(steps[i].at!)}'
                          : steps[i].label,
                    ),
                  ),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _ReturnRow extends StatelessWidget {
  const _ReturnRow(this.r, {required this.orderNumber});
  final ReturnRequest r;
  final String orderNumber;

  @override
  Widget build(BuildContext context) {
    final c = _stageColor(r.stage);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.swatchF6F8FA, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Return #${r.returnNumber}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Text(r.trackingLabel.isNotEmpty ? r.trackingLabel : (r.statusLabel.isEmpty ? r.stage.name : r.statusLabel),
                style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 11)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            if (r.isClaim) 'Product claim',
            r.reasonLabel,
            if (r.isReplacement) 'Replacement, no extra charge' else if (r.refundAmount > 0 && r.stage != ReturnStage.cancelled) _rupees(r.refundAmount),
          ].where((s) => s.isNotEmpty).join(' · '),
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        if (!r.isReplacement && r.changedToRefundReason.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('You get a refund instead of a replacement: ${r.changedToRefundReason}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
        if (r.refundNote.isNotEmpty) Text(r.refundNote, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: r.refundStatus.toUpperCase() == 'REFUNDED' ? _green : AppColors.amber700)),
        if (r.stage == ReturnStage.rejected && r.rejectionReason.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('Reason: ${r.rejectionReason}', style: const TextStyle(fontSize: 12, color: AppColors.red800))),
        if (r.pickup != null) _PickupInfo(r.pickup!),
        if (r.timeline.length > 1) _ReturnTimeline(r.timeline),
        if (r.createdAt != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Requested ${formatDmyTime(r.createdAt!)}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary))),
        if (r.canCancel) _CancelReturnButton(returnNumber: r.returnNumber, orderNumber: orderNumber),
      ]),
    );
  }
}

/// "Cancel return", shown until the items are collected.
class _CancelReturnButton extends ConsumerStatefulWidget {
  const _CancelReturnButton({required this.returnNumber, required this.orderNumber});
  final String returnNumber;
  final String orderNumber;

  @override
  ConsumerState<_CancelReturnButton> createState() => _CancelReturnButtonState();
}

class _CancelReturnButtonState extends ConsumerState<_CancelReturnButton> {
  bool _busy = false;

  Future<void> _cancel() async {
    final reason = await _askCancelReturnReason(context);
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    final result = await ref.read(orderReturnsRepositoryProvider).cancel(widget.returnNumber, reason: reason);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Success():
        AppToast.show(context, 'Your return is cancelled. Please keep the items.', type: AppToastType.success);
      case Failure(:final error):
        AppToast.show(context, ErrorManager.present(error).body, type: AppToastType.error);
    }
    // Also after a refusal: the items may have been collected meanwhile, so show where the return really is.
    ref.invalidate(orderReturnsProvider(widget.orderNumber));
    ref.invalidate(groceryOrderProvider(widget.orderNumber));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.red800,
              side: const BorderSide(color: Color(0xFFFFCDD2)),
              minimumSize: const Size(0, 42),
            ),
            onPressed: _busy ? null : _cancel,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Cancel return'),
          ),
        ),
      );
}

/// Asks why; null when the customer keeps the return.
Future<String?> _askCancelReturnReason(BuildContext context) {
  const reasons = ['I changed my mind', 'The item is fine', 'I chose the wrong item', 'I cannot be home for the pickup', 'Other'];
  var picked = reasons.first;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('Cancel this return?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('You keep the items and there will be no refund. You can ask for a return again while the return period is open.'),
              const SizedBox(height: 10),
              const Text('Why are you cancelling?', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final r in reasons)
                InkWell(
                  onTap: () => setLocal(() => picked = r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Icon(picked == r ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: AppColors.navy),
                      const SizedBox(width: 8),
                      Expanded(child: Text(r)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Keep return')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.red800),
            onPressed: () => Navigator.of(ctx).pop(picked),
            child: const Text('Yes, cancel return'),
          ),
        ],
      ),
    ),
  );
}

/// Pick the items (and how many) to return, say why, and send the request.
class ReturnRequestScreen extends ConsumerStatefulWidget {
  const ReturnRequestScreen({super.key, required this.orderNumber, this.pickPhoto});
  final String orderNumber;

  /// Test seam: replaces the camera / gallery.
  final Future<XFile?> Function(ImageSource source)? pickPhoto;

  @override
  ConsumerState<ReturnRequestScreen> createState() => _ReturnRequestScreenState();
}

class _ReturnRequestScreenState extends ConsumerState<ReturnRequestScreen> {
  final Map<int, int> _qty = {}; // order item id -> quantity to return (absent/0 = not returning)
  ReturnReason _reason = ReturnReason.damaged;
  final _notes = TextEditingController();
  ReturnResolution _resolution = ReturnResolution.refund;
  bool _claim = false;
  List<XFile> _photos = const [];
  bool _busy = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit(GroceryOrder o) async {
    final picked = [for (final i in o.items) if (i.id != null && (_qty[i.id] ?? 0) > 0) i];
    if (picked.isEmpty) {
      AppToast.show(context, 'Please select at least one item to return.', type: AppToastType.error);
      return;
    }
    // One request covers one seller: an order with several sellers needs the seller line the items belong to.
    final sellers = {for (final i in picked) i.sellerId};
    int? sellerLineId;
    if (o.sellerLines.length > 1) {
      if (sellers.length > 1) {
        AppToast.show(context, 'Items from different sellers need separate returns. Please select items from one seller at a time.', type: AppToastType.error);
        return;
      }
      sellerLineId = o.sellerLines.where((l) => l.sellerId == sellers.first).firstOrNull?.id;
    }
    // The server may have stopped offering these while the form was open.
    final claim = _claim && o.canClaim;
    final resolution = o.canReplace ? _resolution : ReturnResolution.refund;
    if (claim && _photos.isEmpty) {
      AppToast.show(context, 'Please add at least one photo for a product claim.', type: AppToastType.error);
      return;
    }
    setState(() => _busy = true);
    final sent = await encodeReturnPhotos(o.canClaim || o.canReplace ? _photos : const []);
    if (!mounted) return;
    if (sent.problem != null) {
      setState(() => _busy = false);
      AppToast.show(context, sent.problem!, type: AppToastType.error);
      return;
    }
    final r = await ref.read(orderReturnsRepositoryProvider).create(
          o.orderNumber,
          lines: [for (final i in picked) ReturnLine(i.id!, _qty[i.id]!)],
          reason: _reason,
          notes: _notes.text,
          sellerLineId: sellerLineId,
          resolution: resolution,
          claim: claim,
          photos: sent.photos,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Success(:final data):
        AppToast.show(context, '${claim ? 'Claim' : 'Return'} #${data.returnNumber} submitted.', type: AppToastType.success);
        ref.invalidate(orderReturnsProvider(o.orderNumber));
        ref.invalidate(groceryOrderProvider(o.orderNumber));
        // Normally pushed from the order page; if opened directly (deep link) go to the order instead.
        context.canPop() ? context.pop() : context.go('/grocery-orders/${o.orderNumber}');
      case Failure(:final error):
        AppToast.show(context, ErrorManager.present(error).body, type: AppToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(groceryOrderProvider(widget.orderNumber));
    return GroceryTheme(
      child: Scaffold(
        backgroundColor: AppColors.swatchF6F8FA,
        appBar: AppBar(
          title: const Text('Return items', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy, fontSize: 18)),
          leading: BackButton(onPressed: context.goBack),
          backgroundColor: Colors.white,
          elevation: 0,
        ),
        body: async.when(
          // A live refresh keeps the form as it is (no flash back to the skeleton).
          skipLoadingOnReload: true,
          loading: () => const LoadingState(),
          error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(groceryOrderProvider(widget.orderNumber))),
          data: (o) {
            final refund = [for (final i in o.items) if (i.id != null) i.unitPrice * (_qty[i.id] ?? 0)].fold<double>(0, (a, b) => a + b);
            final replace = o.canReplace && _resolution == ReturnResolution.replacement;
            return Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  FadeSlideIn(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Order #${o.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(height: 4),
                      const Text('Choose what you want to return.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  for (var idx = 0; idx < o.items.length; idx++)
                    if (o.items[idx].id != null)
                      FadeSlideIn(
                        index: idx,
                        child: _ItemPicker(
                          line: o.items[idx],
                          qty: _qty[o.items[idx].id] ?? 0,
                          onChanged: (q) => setState(() => _qty[o.items[idx].id!] = q),
                        ),
                      ),
                  if (o.canReplace) ...[
                    const SizedBox(height: 12),
                    const Text('What would you like?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final r in ReturnResolution.values)
                        PressScale(
                          child: ChoiceChip(label: Text(r.label), selected: _resolution == r, onSelected: (_) => setState(() => _resolution = r)),
                        ),
                    ]),
                    if (_resolution == ReturnResolution.replacement)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('We bring the same item and collect the old one. If it is out of stock, our team offers a refund instead.', style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textSecondary)),
                      ),
                  ],
                  if (o.canClaim)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      value: _claim,
                      onChanged: (v) => setState(() => _claim = v ?? false),
                      title: const Text('This is a product claim', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                      subtitle: const Text('For a serious problem with the product. Our own team checks it. A photo is needed.', style: TextStyle(fontSize: 12)),
                    ),
                  const SizedBox(height: 12),
                  const FadeSlideIn(
                    index: 1,
                    child: Text('Reason', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                  ),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final r in ReturnReason.values)
                      PressScale(
                        child: ChoiceChip(label: Text(r.label), selected: _reason == r, onSelected: (_) => setState(() => _reason = r)),
                      ),
                  ]),
                  const SizedBox(height: 14),
                  FadeSlideIn(
                    index: 2,
                    child: TextField(
                      controller: _notes,
                      maxLines: 3,
                      maxLength: 500,
                      decoration: const InputDecoration(labelText: 'Anything else we should know? (optional)', border: OutlineInputBorder()),
                    ),
                  ),
                  if (o.canClaim || o.canReplace) ...[
                    const SizedBox(height: 6),
                    ReviewPhotoPicker(
                      photos: _photos,
                      max: kReturnPhotosMax,
                      onChanged: (p) => setState(() => _photos = p),
                      pick: widget.pickPhoto ?? pickReturnPhoto,
                      title: _claim && o.canClaim ? 'Add photos (needed)' : 'Add photos (optional)',
                      subtitle: 'Show the problem with the item.',
                    ),
                  ],
                ]),
              ),
              AboveNavBar(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(replace ? 'Replacement' : 'Estimated refund', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                        BounceOnChange(
                          value: replace ? 'replace' : refund,
                          child: Text(replace ? 'No extra charge' : _rupees(refund), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: AppColors.navy)),
                        ),
                      ]),
                    ),
                    PressScale(
                      child: FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 46), padding: const EdgeInsets.symmetric(horizontal: 22)),
                        onPressed: _busy ? null : () => _submit(o),
                        child: _busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(_claim && o.canClaim ? 'Submit claim' : 'Submit return'),
                      ),
                    ),
                  ]),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _ItemPicker extends StatelessWidget {
  const _ItemPicker({required this.line, required this.qty, required this.onChanged});
  final OrderLine line;
  final int qty;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = qty > 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? _green : AppColors.border, width: selected ? 1.5 : 1),
        boxShadow: selected
            ? [BoxShadow(color: _green.withValues(alpha: 0.12), blurRadius: 10, offset: const Offset(0, 3))]
            : null,
      ),
      child: Row(children: [
        Checkbox(value: selected, onChanged: (v) => onChanged(v == true ? 1 : 0)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(line.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
            Text('${_rupees(line.unitPrice)} each · ordered ${line.quantity}', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          ]),
        ),
        if (selected)
          Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
        tooltip: 'Delete',visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove_circle_outline), onPressed: () => onChanged(qty - 1)),
            Text('$qty', style: const TextStyle(fontWeight: FontWeight.w800)),
            IconButton(
        tooltip: 'Add',visualDensity: VisualDensity.compact, icon: const Icon(Icons.add_circle_outline), onPressed: qty < line.quantity ? () => onChanged(qty + 1) : null),
          ]),
      ]),
    );
  }
}
