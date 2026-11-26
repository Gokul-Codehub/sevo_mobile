part of 'gt_extras_section.dart';

class _CustomLineTile extends StatelessWidget {
  const _CustomLineTile({required this.line, required this.onRemove});

  final CargoLine line;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final flags = [
      if (line.isFragile) 'Fragile',
      if (line.isLiquid) 'Liquid',
      if (line.isPerishable) 'Perishable',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.swatchECFDF5.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF6EE7B7)),
      ),
      child: Row(children: [
        if (line.photoPath != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(File(line.photoPath!), width: 32, height: 32, fit: BoxFit.cover),
            ),
          ),
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(
              text: '${line.quantity}× ${line.customName}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
            TextSpan(
              text: ' · ${line.weightKg == null ? '' : kgUp(line.weightKg!)} kg each'
                  '${line.declaredValue == null ? '' : ' · ₹${_n(line.declaredValue!)}'}'
                  '${flags.isEmpty ? '' : ' · ${flags.join(', ')}'}',
              style: _hintStyle,
            ),
          ])),
        ),
        IconButton(
        tooltip: 'Delete',
          onPressed: onRemove,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.swatchE11D48),
        ),
      ]),
    );
  }
}

/// "List your goods" for a Part Truck Load or a Packers & Movers booking: the same typed-goods entry the truck and
/// bike bookings have, kept apart from the catalogue cargo and sent as `declared_goods`. Optional for a move (the
/// declared value alone is enough); the values listed here count toward the declared value.
class GtDeclaredGoodsSection extends ConsumerWidget {
  const GtDeclaredGoodsSection({super.key, required this.partLoad});

  /// Part Truck Load: the listed values ARE the declared value and the listed weight has to match the cargo weight.
  final bool partLoad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(declaredGoodsProvider);
    final categories = ref.watch(goodsCategoriesProvider).valueOrNull?.map((c) => c.name).toList() ?? const <String>[];
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(partLoad ? 'List your goods' : 'List your goods (optional)', style: _titleStyle),
        const SizedBox(height: 2),
        Text(
          partLoad
              ? 'What you are sending, how many, how heavy and what each is worth. The total value becomes the declared value.'
              : 'Add valuables or special items so the crew knows about them. Their value counts toward the declared value.',
          style: _hintStyle,
        ),
        const SizedBox(height: 10),
        _CustomCargoForm(
          twoWheeler: false,
          categoryNames: categories,
          onAdd: (line) => ref.read(declaredGoodsProvider.notifier).state = [...lines, line],
        ),
        if (lines.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final l in lines)
            _CustomLineTile(
              line: l,
              onRemove: () => ref.read(declaredGoodsProvider.notifier).state = lines.where((x) => !identical(x, l)).toList(),
            ),
        ],
      ],
    ));
  }
}

/// Extra helpers + add-on services for a Packers & Movers booking (web
/// `Extra Helpers` stepper and `PMAddOnPicker`). Everything here is only a
/// request: the server re-prices helpers and add-ons at booking time.
class PmExtrasSection extends ConsumerWidget {
  const PmExtrasSection({super.key, required this.city});

  final String city;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maxHelpers = ref.watch(pmMaxHelpersProvider(city)).valueOrNull ?? 0;
    final helpers = ref.watch(pmHelpersRequestedProvider);
    final addOns = ref.watch(pmAddOnsProvider(city)).valueOrNull ?? const <PmAddOn>[];
    final selected = ref.watch(pmAddOnsSelectedProvider);
    if (maxHelpers <= 0 && addOns.isEmpty) return const SizedBox.shrink();

    void setHelpers(int v) =>
        ref.read(pmHelpersRequestedProvider.notifier).state = v.clamp(0, maxHelpers);

    void toggle(PmAddOn a) {
      final next = Map<String, int>.from(selected);
      if (next.containsKey(a.code)) {
        next.remove(a.code);
      } else {
        next[a.code] = 1;
      }
      ref.read(pmAddOnsSelectedProvider.notifier).state = next;
    }

    void setQty(PmAddOn a, int q) {
      final next = Map<String, int>.from(selected);
      next[a.code] = q.clamp(1, a.maxQuantity < 1 ? 1 : a.maxQuantity);
      ref.read(pmAddOnsSelectedProvider.notifier).state = next;
    }

    Widget stepBtn(IconData icon, VoidCallback? onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: onTap == null ? AppColors.border : AppColors.navy,
              ),
            ),
            child: Icon(icon,
                size: 16, color: onTap == null ? AppColors.textHint : AppColors.navy),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (maxHelpers > 0)
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Extra helpers',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy)),
                    SizedBox(height: 2),
                    Text('Additional hands for loading & shifting', style: _hintStyle),
                  ],
                ),
              ),
              stepBtn(Icons.remove_rounded, helpers <= 0 ? null : () => setHelpers(helpers - 1)),
              SizedBox(
                width: 30,
                child: Text('$helpers',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              ),
              stepBtn(Icons.add_rounded,
                  helpers >= maxHelpers ? null : () => setHelpers(helpers + 1)),
            ],
          ),
        if (addOns.isNotEmpty) ...[
          if (maxHelpers > 0) const SizedBox(height: 14),
          const Text('Add-on services',
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.navy)),
          const SizedBox(height: 8),
          for (final a in addOns)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected.containsKey(a.code) ? AppColors.navy : AppColors.border,
                ),
                color: selected.containsKey(a.code)
                    ? AppColors.navy.withValues(alpha: 0.05)
                    : Colors.white,
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: selected.containsKey(a.code),
                    onChanged: (_) => toggle(a),
                    visualDensity: VisualDensity.compact,
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => toggle(a),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.name,
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w800)),
                          Text(
                            '${a.description.isNotEmpty ? a.description : (a.isLabourOnly ? 'Helper travels with your vehicle' : '')} ${a.priceLabel}'
                                .trim(),
                            style: _hintStyle,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (selected.containsKey(a.code) &&
                      a.pricingMode == 'PER_UNIT' &&
                      a.maxQuantity > 1) ...[
                    stepBtn(Icons.remove_rounded,
                        (selected[a.code] ?? 1) <= 1 ? null : () => setQty(a, (selected[a.code] ?? 1) - 1)),
                    SizedBox(
                      width: 28,
                      child: Text('${selected[a.code]}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                    stepBtn(Icons.add_rounded,
                        (selected[a.code] ?? 1) >= a.maxQuantity ? null : () => setQty(a, (selected[a.code] ?? 1) + 1)),
                  ],
                ],
              ),
            ),
          const Text(
            'Add-on prices are confirmed by the server when you book.',
            style: _hintStyle,
          ),
        ],
      ],
    );
  }
}

/// Cash / Pay online / SEVO wallet for Goods Transport and Packers & Movers
/// (web `GTPaymentMethodPicker`). Options come from the server
/// (`/payment/config/`) and the customer's real wallet balance.
class GtPaymentMethodPicker extends ConsumerWidget {
  const GtPaymentMethodPicker({super.key, required this.total});

  /// Server-quoted fare (null while unknown).
  final double? total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(gtPaymentConfigProvider).valueOrNull;
    final wallet = ref.watch(gtWalletBalanceProvider).valueOrNull;
    final value = ref.watch(gtPaymentMethodProvider);

    final onlineOk = cfg?.onlineAvailable ?? false;
    final walletEnough = wallet != null && total != null && total! > 0 && wallet >= total!;
    final canSplit = (cfg?.walletPartPayment ?? false) && onlineOk && wallet != null && wallet > 0;

    final options = <({String id, String label, String hint, bool enabled})>[
      (
        id: 'cod',
        label: 'Cash on delivery',
        hint: 'Pay the driver at the end of the trip',
        enabled: true
      ),
      (
        id: 'online',
        label: 'Pay online',
        hint: 'UPI, cards, netbanking',
        enabled: onlineOk
      ),
      if (wallet != null && wallet > 0)
        (
          id: 'wallet',
          label: 'SevoNiq wallet (₹${wallet.toStringAsFixed(wallet % 1 == 0 ? 0 : 2)})',
          hint: walletEnough
              ? 'Pay the full fare from your wallet'
              : canSplit
                  ? 'Use your wallet, pay the rest online'
                  : 'Balance is lower than the fare',
          enabled: walletEnough || canSplit
        ),
    ];

    // Fall back to cash when the chosen option stopped being available.
    final current = options.where((o) => o.id == value && o.enabled).isNotEmpty;
    if (!current && value != 'cod') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(gtPaymentMethodProvider.notifier).state = 'cod';
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final o in options)
          Opacity(
            opacity: o.enabled ? 1 : 0.5,
            child: InkWell(
              onTap: o.enabled
                  ? () => ref.read(gtPaymentMethodProvider.notifier).state = o.id
                  : null,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: value == o.id ? AppColors.navy : AppColors.border,
                  ),
                  color: value == o.id
                      ? AppColors.navy.withValues(alpha: 0.05)
                      : Colors.white,
                ),
                child: Row(
                  children: [
                    Icon(
                      value == o.id
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: value == o.id ? AppColors.navy : AppColors.textHint,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(o.label,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: value == o.id
                                      ? AppColors.navy
                                      : AppColors.textPrimary)),
                          Text(
                            o.hint,
                            style: _hintStyle.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "12" for 12.0, "12.5" otherwise.
String _kg(double v) => kgUp(v);

/// Total weight of everything picked so far (listed items x quantity + custom lines), shown above the item table.
class _TotalWeightBar extends ConsumerWidget {
  const _TotalWeightBar({required this.cargo});

  final CargoDeclaration cargo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catId = cargo.goodsCategoryId;
    final listed = catId == null ? const <GoodsItem>[] : (ref.watch(goodsItemsProvider(catId)).valueOrNull ?? const <GoodsItem>[]);
    final byId = {for (final i in listed) i.id: i};
    var total = 0.0;
    for (final l in cargo.items) {
      final w = l.itemId != null ? (byId[l.itemId]?.defaultWeightKg ?? l.weightKg ?? 0) : (l.weightKg ?? 0);
      total += w * l.quantity;
    }
    if (total <= 0) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.swatchECFDF5,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Row(
        children: [
          const Icon(Icons.scale_outlined, size: 16, color: AppColors.emerald700),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Total weight', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF065F46))),
          ),
          Text('${_kg(total)} kg', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Color(0xFF065F46))),
        ],
      ),
    );
  }
}

class _ItemList extends ConsumerWidget {
  const _ItemList({
    required this.categoryId,
    required this.qtyOf,
    required this.onQty,
    this.twoWheeler = false,
    this.onLockedTap,
  });

  final bool twoWheeler;
  final void Function(GoodsItem item)? onLockedTap;
  final int categoryId;
  final int Function(int itemId) qtyOf;
  final void Function(int itemId, int qty) onQty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(goodsItemsProvider(categoryId));
    return items.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(child: PulseDot()),
      ),
      error: (e, _) => const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Could not load items.', style: _hintStyle),
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No listed items for this type. Enter the weight below.',
                textAlign: TextAlign.center,
                style: _hintStyle,
              ),
            ),
          );
        }
        return ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: list.length,
          separatorBuilder: (context, index) => const Divider(height: 1, thickness: 0.6),
          itemBuilder: (context, i) => _ItemRow(
            item: list[i],
            qty: qtyOf(list[i].id),
            onQty: (q) => onQty(list[i].id, q),
            locked: twoWheeler && !list[i].isTwoWheelerCompatible,
            onLockedTap: onLockedTap == null ? null : () => onLockedTap!(list[i]),
          ),
        );
      },
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.qty,
    required this.onQty,
    this.locked = false,
    this.onLockedTap,
  });

  /// Called when a locked (faded) item is tapped.
  final VoidCallback? onLockedTap;

  final GoodsItem item;
  final int qty;
  final ValueChanged<int> onQty;

  /// Cannot be carried by the selected vehicle type (2-wheeler).
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final tags = [
      if (item.isFragile) 'Fragile',
      if (item.isHeavy) 'Heavy',
      if (item.isOversized) 'Oversized',
      if (item.requiresSpecialHandling) 'Special handling',
    ];
    final active = qty > 0 && !locked;
    // Stacked (name, tags, control) because the pane is only about half the
    // card width. A locked item (needs a truck while a 2-wheeler is selected)
    // is faded and cannot be added.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: locked ? onLockedTap : null,
      child: Opacity(
      opacity: locked ? 0.45 : 1.0,
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.name,
            style: TextStyle(
              fontSize: 12,
              height: 1.25,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
          if (locked) ...[
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.local_shipping_outlined,
                    size: 13, color: AppColors.red700),
                const SizedBox(width: 4),
                const Text(
                  'Requires truck',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.red700,
                  ),
                ),
              ],
            ),
          ],
          if ((item.defaultWeightKg ?? 0) > 0) ...[
            const SizedBox(height: 2),
            Text(
              qty > 1 && !locked
                  ? '${_kg(item.defaultWeightKg!)} kg each · ${_kg(item.defaultWeightKg! * qty)} kg total'
                  : '${_kg(item.defaultWeightKg!)} kg',
              style: _hintStyle.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.emerald700,
              ),
            ),
          ],
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(tags.join(' · '), style: _hintStyle.copyWith(fontSize: 10.5)),
          ],
          const SizedBox(height: 8),
          if (locked)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _kPanelBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border, width: 0.8),
              ),
              child: const Text(
                'Not 2W fit',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
            )
          else if (!active)
            GestureDetector(
              onTap: () => onQty(1),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.navy, width: 1),
                ),
                child: const Text(
                  'ADD',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: AppColors.navy,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StepBtn(icon: Icons.remove_rounded, onTap: () => onQty(qty - 1)),
                  SizedBox(
                    width: 26,
                    child: Text(
                      '$qty',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  _StepBtn(icon: Icons.add_rounded, onTap: () => onQty(qty + 1)),
                ],
              ),
            ),
        ],
      ),
      ),
      ),
    );
  }
}

class _StepBtn extends StatelessWidget {
  const _StepBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Icon(icon, size: 16, color: Colors.white),
        ),
      );
}

class _FitmentBanner extends ConsumerWidget {
  const _FitmentBanner({required this.city, required this.cargo, required this.tier});

  final String city;
  final CargoDeclaration cargo;
  final LogisticsTier? tier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(cargoFitmentProvider((cargo: cargo, city: city)));
    return async.when(
      loading: () => const LinearProgressIndicator(minHeight: 2),
      error: (e, _) => _note(_msg(e), error: true),
      data: (fit) {
        final summary = fit.cargoSummary;
        final errs = summary['validation_errors'];
        if (errs is List && errs.isNotEmpty && errs.first is Map) {
          return _note(
            (errs.first as Map)['error']?.toString() ?? 'Some cargo details are invalid.',
            error: true,
          );
        }
        if (!fit.hasSuitableVehicle) {
          return _note(
            fit.reason ?? 'No vehicle available in $city can carry this load.',
            error: true,
          );
        }
        final t = tier;
        if (t != null && !fit.suitableTierIds.contains(t.id)) {
          final why = fit.incompatibleReason(t.id) ??
              '${t.name} cannot safely carry this load.';
          final rec = fit.recommendedTier;
          final recId = fit.recommendedTierId;
          final sameCategory = rec != null && rec['category']?.toString() == t.category;
          return _note(
            friendlyFitMessage(why),
            error: true,
            footer: rec == null
                ? null
                : Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Suggested: ${rec['name']}'
                          '${sameCategory ? '' : ' (change transportation type)'}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                      if (sameCategory && recId != null)
                        TextButton(
                          onPressed: () {
                            final tiers = ref
                                .read(logisticsTiersProvider(
                                    ref.read(selectedVehicleCategoryProvider)))
                                .valueOrNull;
                            final match = tiers?.where((x) => x.id == recId).firstOrNull;
                            if (match != null) {
                              ref.read(selectedLogisticsTierProvider.notifier).state = match;
                            }
                          },
                          child: const Text('Switch'),
                        ),
                    ],
                  ),
          );
        }
        if (fit.requiresSurvey) {
          return _note('This load may need a closer look before pricing is final.');
        }
        final wNum = double.tryParse('${summary['total_weight_kg'] ?? ''}');
        final w = wNum == null ? null : kgUp(wNum);
        return _note(
          t != null
              ? '${t.name} can carry this load${w != null ? ' (~$w kg)' : ''}.'
              : 'Select a vehicle to continue.',
          ok: t != null,
        );
      },
    );
  }

  Widget _note(String text, {bool error = false, bool ok = false, Widget? footer}) {
    final color = error
        ? AppColors.error
        : (ok ? AppColors.navy : AppColors.textSecondary);
    final bg = error
        ? const Color(0xFFFEF2F2)
        : (ok ? AppColors.swatchE8EDF7 : _kPanelBg);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                error
                    ? Icons.error_outline_rounded
                    : (ok ? Icons.check_circle_rounded : Icons.info_outline_rounded),
                size: 18,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12,
                    color: color,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (footer != null) ...[const SizedBox(height: 6), footer],
        ],
      ),
    );
  }
}

// ── Options: loading help, insurance, GSTIN / e-way bill ────────────────────

class GtOptionsSection extends ConsumerWidget {
  const GtOptionsSection({super.key, required this.declaredValue});

  /// Parsed declared goods value (null / 0 when blank).
  final double? declaredValue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loadingHelp = ref.watch(loadingHelpProvider);
    final ptl = ref.watch(ptlModeProvider);
    final helpRate = ref.watch(selectedLogisticsTierProvider)?.loadingUnloadingCharge ?? 0;
    final helpPrice = helpRate > 0
        ? ' (+₹${helpRate.toStringAsFixed(helpRate == helpRate.roundToDouble() ? 0 : 2)})'
        : '';

    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!ptl)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Loading help$helpPrice', style: _titleStyle),
              subtitle: const Text(
                'The driver helps load and unload your goods. Turn off if you '
                'will handle loading yourself.',
                style: _hintStyle,
              ),
              value: loadingHelp,
              onChanged: (v) => ref.read(loadingHelpProvider.notifier).state = v,
            ),
          // Transit insurance is sold again (owner decision, Nov 2026, same as the web): the server says whether it is
          // offered for this service and on what terms.
          GtInsuranceSection(declaredValue: declaredValue),
          const SizedBox(height: 12),
          GtGstEwaySection(declaredValue: declaredValue),
        ],
      ),
    );
  }
}
