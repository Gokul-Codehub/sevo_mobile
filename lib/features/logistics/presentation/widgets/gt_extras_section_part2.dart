part of 'gt_extras_section.dart';

/// GST invoice details and the e-way bill, asked the way the web booking page asks them:
/// GSTIN is optional and never changes the fare; the 12-digit e-way bill is required from Rs 50,000 of declared value.
class GtGstEwaySection extends ConsumerStatefulWidget {
  const GtGstEwaySection({super.key, required this.declaredValue, this.card = false});

  final double? declaredValue;

  /// Wrap in its own card (used where the section is not already inside the options card).
  final bool card;

  @override
  ConsumerState<GtGstEwaySection> createState() => _GtGstEwaySectionState();
}

class _GtGstEwaySectionState extends ConsumerState<GtGstEwaySection> {
  late final TextEditingController _gstin;
  late final TextEditingController _eway;

  @override
  void initState() {
    super.initState();
    _gstin = TextEditingController(text: ref.read(customerGstinProvider));
    _eway = TextEditingController(
      text: EwayBillFormatter()
          .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: ref.read(ewayBillNumberProvider)))
          .text,
    );
  }

  @override
  void dispose() {
    _gstin.dispose();
    _eway.dispose();
    super.dispose();
  }

  Widget _label(String text, {String? tag, Color? tagColor}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Flexible(child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.navy))),
            if (tag != null) ...[
              const SizedBox(width: 6),
              Text(tag, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: tagColor ?? AppColors.textSecondary)),
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final value = widget.declaredValue ?? 0;
    final required = value >= kEwayBillThreshold;
    final gstin = ref.watch(customerGstinProvider);
    final eway = ref.watch(ewayBillNumberProvider);

    final gstinComplete = gstin.length == 15;
    final gstinValid = gstinComplete && isValidGstin(gstin);
    final gstinError = gstinComplete && !gstinValid ? 'Enter a valid 15-character GSTIN.' : null;

    final ewayError = eway.isEmpty ? null : ewayBillError(eway, required: false);
    final ewayValid = eway.length == 12 && ewayError == null;
    const amber = AppColors.amber700;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.receipt_long_outlined, size: 18, color: AppColors.navy),
            const SizedBox(width: 8),
            const Expanded(child: Text('GST & e-way bill', style: _titleStyle)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (required ? amber : AppColors.textSecondary).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                required ? 'E-way bill required' : 'Optional',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: required ? amber : AppColors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (required)
          GtNoticeCard(
            tone: GtNoticeTone.warning,
            title: 'E-way bill needed for ₹${formatInr(value)} of goods',
            body: 'GST rules need an active 12-digit e-way bill for goods worth ₹50,000 or more. SevoNiq does not create it for '
                'you: generate it on the government e-way bill portal and enter the number below. Keep the bill ready '
                'to show the driver at pickup.',
          )
        else
          const Text(
            'Below ₹50,000 an e-way bill is optional. If you already have one, add it here. '
            'You are responsible for any GST papers your goods need.',
            style: _hintStyle,
          ),
        const SizedBox(height: 14),
        _label('E-way bill number', tag: required ? 'required' : '(optional)', tagColor: required ? amber : null),
        TextField(
          controller: _eway,
          keyboardType: TextInputType.number,
          inputFormatters: [EwayBillFormatter()],
          decoration: _decoration('1234 5678 9012').copyWith(
            errorText: ewayError,
            counterText: eway.isEmpty ? null : '${eway.length}/12',
            suffixIcon: ewayValid ? const Icon(Icons.check_circle, size: 18, color: AppColors.groceryGreen) : null,
          ),
          onChanged: (v) => ref.read(ewayBillNumberProvider.notifier).state = ewayDigits(v),
        ),
        const SizedBox(height: 14),
        _label('GSTIN for the invoice', tag: '(optional)'),
        TextField(
          controller: _gstin,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
            LengthLimitingTextInputFormatter(15),
          ],
          decoration: _decoration('15-character GSTIN').copyWith(
            errorText: gstinError,
            counterText: gstin.isEmpty ? null : '${gstin.length}/15',
            suffixIcon: gstinValid ? const Icon(Icons.check_circle, size: 18, color: AppColors.groceryGreen) : null,
          ),
          onChanged: (v) => ref.read(customerGstinProvider.notifier).state = normalizeGstin(v),
        ),
        const SizedBox(height: 4),
        const Text('Add it if you want your business GSTIN on the tax invoice. It never changes your fare.', style: _hintStyle),
      ],
    );
    return widget.card ? _card(body) : body;
  }
}

// ── Light PTL (Part Truck Load) ─────────────────────────────────────────────

class GtPtlSection extends ConsumerStatefulWidget {
  const GtPtlSection({
    super.key,
    required this.city,
    required this.tier,
    this.pickupLatitude,
    this.pickupLongitude,
    this.dropLatitude,
    this.dropLongitude,
  });

  final String city;
  final LogisticsTier? tier;
  final double? pickupLatitude;
  final double? pickupLongitude;
  final double? dropLatitude;
  final double? dropLongitude;

  @override
  ConsumerState<GtPtlSection> createState() => _GtPtlSectionState();
}

class _GtPtlSectionState extends ConsumerState<GtPtlSection> {
  final _weightController = TextEditingController();
  Timer? _weightDebounce;

  @override
  void dispose() {
    _weightDebounce?.cancel();
    _weightController.dispose();
    super.dispose();
  }

  /// Param for [ptlQuoteProvider], or null until everything is known.
  PtlQuoteParam? buildParam(WidgetRef ref) {
    final weight = ref.read(ptlWeightKgProvider);
    if (widget.tier == null ||
        weight == null ||
        weight <= 0 ||
        widget.pickupLatitude == null ||
        widget.pickupLongitude == null ||
        widget.dropLatitude == null ||
        widget.dropLongitude == null) {
      return null;
    }
    return PtlQuoteParam(
      tierId: widget.tier!.id,
      declaredWeightKg: weight,
      pickupLatitude: widget.pickupLatitude!,
      pickupLongitude: widget.pickupLongitude!,
      dropLatitude: widget.dropLatitude!,
      dropLongitude: widget.dropLongitude!,
      laneId: ref.read(selectedGtLaneProvider)?.id,
      loadAssist: ref.read(ptlLoadAssistProvider),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfgAsync = ref.watch(ptlConfigProvider(widget.city));
    return cfgAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => const SizedBox.shrink(),
      data: (cfg) {
        if (!cfg.enabled) return const SizedBox.shrink();
        final on = ref.watch(ptlModeProvider);
        ref.watch(ptlWeightKgProvider); // rebuild on change; read in buildParam
        final assist = ref.watch(ptlLoadAssistProvider);
        final lane = ref.watch(selectedGtLaneProvider);
        final tier = widget.tier;
        final eligible = tier == null || cfg.tiers.any((t) => t.id == tier.id);

        PtlQuoteParam? param;
        if (on) {
          // Watching the providers above already rebuilds on change.
          param = buildParam(ref);
        }

        return _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Part Truck Load', style: _titleStyle),
                subtitle: Text(
                  'Pay per kg for part of a truck'
                  '${cfg.ratePerKg != null ? ' (₹${cfg.ratePerKg!.toStringAsFixed(2)}/kg)' : ''}. '
                  'Booked in advance'
                  '${cfg.minAdvanceDays != null && cfg.minAdvanceDays! > 0 ? ' (at least ${cfg.minAdvanceDays} day(s) ahead)' : ''}.',
                  style: _hintStyle,
                ),
                value: on,
                onChanged: (v) {
                  ref.read(ptlModeProvider.notifier).state = v;
                  // Slots differ between spot and PTL — force a re-pick.
                  ref.read(selectedTimeSlotProvider.notifier).state = null;
                },
              ),
              if (on) ...[
                if ((cfg.loadingNotice ?? '').isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(cfg.loadingNotice!, style: _hintStyle),
                ],
                if (!eligible) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Pick one of these vehicles for Part Truck Load: '
                    '${cfg.tiers.map((t) => t.name).join(', ')}.',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.error, height: 1.4),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _weightController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _decoration(
                    'Cargo weight in kg'
                    '${cfg.minimumChargeableWeightKg != null ? ' (min. ${cfg.minimumChargeableWeightKg!.toStringAsFixed(0)} kg billed)' : ''}',
                  ),
                  onChanged: (v) {
                    _weightDebounce?.cancel();
                    _weightDebounce = Timer(const Duration(milliseconds: 600), () {
                      if (!mounted) return;
                      ref.read(ptlWeightKgProvider.notifier).state =
                          double.tryParse(v.trim());
                    });
                  },
                ),
                if (cfg.lanes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int?>(
                    value: lane?.id,
                    isExpanded: true,
                    decoration: _decoration('Route (optional)'),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Any route')),
                      for (final l in cfg.lanes)
                        DropdownMenuItem<int?>(
                          value: l.lane.id,
                          child: Text(
                            '${l.lane.displayLabel} · ₹${l.ratePerKg.toStringAsFixed(2)}/kg',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) => ref.read(selectedGtLaneProvider.notifier).state =
                        id == null
                            ? null
                            : cfg.lanes.firstWhere((l) => l.lane.id == id).lane,
                  ),
                ],
                if (cfg.loadAssistOffered)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      'Add load assist'
                      '${cfg.loadAssistFee != null ? ' (+₹${cfg.loadAssistFee!.toStringAsFixed(0)})' : ''}',
                      style: _titleStyle,
                    ),
                    value: assist,
                    onChanged: (v) => ref.read(ptlLoadAssistProvider.notifier).state = v,
                  ),
                const SizedBox(height: 10),
                if (param == null)
                  const Text(
                    'Enter the weight, vehicle, pickup and drop to see the fare.',
                    style: _hintStyle,
                  )
                else
                  Consumer(
                    builder: (context, ref, _) {
                      final q = ref.watch(ptlQuoteProvider(param!));
                      return q.when(
                        loading: () => const LinearProgressIndicator(minHeight: 2),
                        error: (e, _) => Text(
                          _msg(e),
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.error, height: 1.4),
                        ),
                        data: (quote) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Part Truck Load fare',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '₹${quote.total.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w900,
                                color: AppColors.navy,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ── Quote notices: supply hint + estimated-distance consent ─────────────────

/// Shown under the spot fare. `supply` is informational only (never blocks);
/// the estimated-distance checkbox is required by the backend when road
/// routing is unavailable and Admin policy is ESTIMATE_WITH_CONSENT.
class GtQuoteNotices extends ConsumerWidget {
  const GtQuoteNotices({super.key, required this.quote});

  final LogisticsQuote quote;

  /// True when booking this quote needs the customer's explicit consent.
  static bool needsEstimateConsent(LogisticsQuote q) =>
      q.isEstimate && q.pricingMode != 'lane_fixed';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consent = ref.watch(acceptEstimatedDistanceProvider);
    final supplyMsg = quote.supplyMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (quote.noVehicleNearby && (supplyMsg ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.amber700),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  supplyMsg!,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.amber700, height: 1.4),
                ),
              ),
            ],
          ),
        ],
        if (needsEstimateConsent(quote))
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: consent,
            onChanged: (v) =>
                ref.read(acceptEstimatedDistanceProvider.notifier).state = v ?? false,
            title: Text(
              (quote.estimateNotice ?? '').isNotEmpty
                  ? quote.estimateNotice!
                  : 'This fare uses an estimated distance. I accept the estimate.',
              style: _hintStyle,
            ),
          ),
      ],
    );
  }
}

// ── Policies + FAQs ─────────────────────────────────────────────────────────

class GtPoliciesSection extends ConsumerWidget {
  const GtPoliciesSection({
    super.key,
    required this.serviceCategory,
    required this.faqCategory,
    this.city,
  });

  /// goods_transport_truck | goods_transport_two_wheeler | packers_movers
  final String serviceCategory;

  /// truck | two_wheeler | packers_movers (GTFaq.category)
  final String faqCategory;
  final String? city;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policies = ref.watch(gtPoliciesProvider(ref.watch(ptlModeProvider) ? '$serviceCategory#ptl' : serviceCategory));
    final faqs = ref.watch(gtFaqsProvider((category: faqCategory, city: city?.toLowerCase())));

    final terms = policies.valueOrNull?.terms ?? const <String>[];
    final faqList = faqs.valueOrNull ?? const <GtFaq>[];
    if (terms.isEmpty && faqList.isEmpty) return const SizedBox.shrink();

    return _card(
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Column(
          children: [
            if (terms.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text('Cancellation & booking terms', style: _titleStyle),
                children: [
                  for (final t in terms)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 5, right: 8),
                            child: Icon(Icons.circle, size: 5, color: AppColors.textSecondary),
                          ),
                          Expanded(child: Text(t, style: _hintStyle)),
                        ],
                      ),
                    ),
                ],
              ),
            if (faqList.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text('FAQs', style: _titleStyle),
                children: [
                  for (final f in faqList)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      title: Text(
                        f.question,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                      expandedAlignment: Alignment.centerLeft,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(f.answer, style: _hintStyle)],
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ── Packers & Movers inventory (same side-by-side layout as cargo) ──────────

/// Rooms / categories on the left, the items of the chosen room on the right,
/// in one frame. Reads and writes [pmSelectedQuantitiesProvider] directly, so
/// the quote and booking code that already uses it is unchanged.
class PmInventoryPicker extends ConsumerStatefulWidget {
  const PmInventoryPicker({super.key, required this.categories});

  final List<PmGoodsCategory> categories;

  @override
  ConsumerState<PmInventoryPicker> createState() => _PmInventoryPickerState();
}

class _PmInventoryPickerState extends ConsumerState<PmInventoryPicker> {
  int? _selectedId;

  void _setQty(Map<int, int> current, int itemId, int qty) {
    final next = Map<int, int>.from(current);
    if (qty <= 0) {
      next.remove(itemId);
    } else {
      next[itemId] = qty;
    }
    ref.read(pmSelectedQuantitiesProvider.notifier).state = next;
  }

  @override
  Widget build(BuildContext context) {
    final qty = ref.watch(pmSelectedQuantitiesProvider);
    final cats = widget.categories;
    if (cats.isEmpty) return const SizedBox.shrink();

    PmGoodsCategory selected = cats.first;
    for (final c in cats) {
      if (c.id == _selectedId) selected = c;
    }
    final total = qty.values.fold<int>(0, (s, q) => s + q);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(flex: 5, child: _fieldLabel('Rooms & categories')),
            const SizedBox(width: 10),
            Expanded(flex: 6, child: _fieldLabel('Select items')),
          ],
        ),
        Container(
          height: 380,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: _kPanelBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border, width: 0.8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 5,
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: cats.length,
                  itemBuilder: (context, i) {
                    final c = cats[i];
                    final isSel = c.id == selected.id;
                    final count = c.items.fold<int>(0, (s, it) => s + (qty[it.id] ?? 0));
                    return InkWell(
                      onTap: () => setState(() => _selectedId = c.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                        decoration: BoxDecoration(
                          color: isSel
                              ? AppColors.navy.withValues(alpha: 0.10)
                              : Colors.transparent,
                          border: Border(
                            left: BorderSide(
                              color: isSel ? AppColors.navy : Colors.transparent,
                              width: 3,
                            ),
                            bottom: const BorderSide(color: AppColors.border, width: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.name,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.25,
                                  fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                                  color: isSel ? AppColors.navy : AppColors.navy,
                                ),
                              ),
                            ),
                            if (count > 0)
                              Container(
                                margin: const EdgeInsets.only(left: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.navy,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$count',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const VerticalDivider(width: 1, thickness: 0.8),
              Expanded(
                flex: 6,
                child: Container(
                  color: Colors.white,
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: selected.items.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1, thickness: 0.6),
                    itemBuilder: (context, i) {
                      final it = selected.items[i];
                      return _PmRow(
                        item: it,
                        qty: qty[it.id] ?? 0,
                        onQty: (q) => _setQty(qty, it.id, q),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        if (total > 0) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.inventory_2_outlined, size: 15, color: AppColors.navy),
              const SizedBox(width: 6),
              Text(
                '$total item${total == 1 ? '' : 's'} selected',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PmRow extends StatelessWidget {
  const _PmRow({required this.item, required this.qty, required this.onQty});

  final PmGoodsItem item;
  final int qty;
  final ValueChanged<int> onQty;

  @override
  Widget build(BuildContext context) {
    final active = qty > 0;
    return Opacity(
      opacity: item.configured ? 1.0 : 0.55,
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
            const SizedBox(height: 8),
            if (!item.configured)
              const Text(
                'Contact us to quote',
                style: TextStyle(
                  fontSize: 10.5,
                  fontStyle: FontStyle.italic,
                  color: AppColors.textHint,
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
    );
  }
}
