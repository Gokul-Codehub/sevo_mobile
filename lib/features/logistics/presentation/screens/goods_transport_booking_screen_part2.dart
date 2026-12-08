part of 'goods_transport_booking_screen.dart';

/// Renders a [LogisticsQuote] the same way the real customer web app's
/// booking pages do: a prominent total plus a itemised breakdown of the
/// components the backend actually charged for
/// (`LogisticsFareBreakdown` in `service_requests/services/logistics_pricing.py`)
/// — never a client-invented number.
class _FareQuoteView extends StatelessWidget {
  const _FareQuoteView({required this.quote});

  final LogisticsQuote quote;

  /// Mirrors the web booking page's "Fare Breakdown" panel line for line
  /// (`MiniTruckBookingHosurPage.jsx`): Route Distance, Base Fare (incl. first
  /// X km), Distance Charge (X km beyond base x rate), Loading & Unloading,
  /// Extra helpers, Stairs carrying, Additional Stops, Surge, the minimum-fare
  /// note, then Amount Payable. Zero lines are hidden, as on the web.
  static double? _num(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static bool _positive(double? v) => v != null && v > 0;

  @override
  Widget build(BuildContext context) {
    final b = quote.breakdown;
    final distanceKm = _num(b?['distance_km']) ?? _num(b?['route_distance_km']) ?? 0;
    final freeKm = _num(b?['free_km']);
    final chargeableKm = _num(b?['chargeable_km']);
    final ratePerKm = _num(b?['rate_per_km']);
    final distanceCharge = _num(b?['distance_charge']);
    final surge = _num(b?['surge_multiplier']) ?? 1;
    final stops = b?['additional_stops'];
    final floors = _num(b?['carry_floors'])?.round() ?? 0;
    final helpers = _num(b?['extra_helpers'])?.round() ?? 0;
    final gstIncluded = _num(b?['gst_included']);
    final hasBreakdown = b != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Fare Breakdown',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy),
        ),
        if (quote.isEstimate && (quote.estimateNotice ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            quote.estimateNotice!,
            style: const TextStyle(fontSize: 11, color: AppColors.warning, fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 8),
        if (hasBreakdown) ...[
          _FareTextRow('Route Distance', '${distanceKm.toStringAsFixed(2)} km', bold: true),
          _FareRow(
            _positive(freeKm) ? 'Base Fare (incl. first ${freeKm!.toStringAsFixed(1)} km)' : 'Base Fare',
            _num(b['base_fare']) ?? 0,
          ),
          if (distanceCharge != null)
            _FareRow(
              chargeableKm != null && ratePerKm != null
                  ? (chargeableKm > 0
                      ? 'Distance Charge (${chargeableKm.toStringAsFixed(2)} km${_positive(freeKm) ? ' beyond base' : ''} \u00d7 \u20b9${ratePerKm.toStringAsFixed(0)}/km)'
                      : 'Distance Charge (0.00 km chargeable)')
                  : 'Distance Charge',
              distanceCharge,
            ),
          // Loading & unloading help: charged when asked for.
          if (_positive(_num(b['loading_unloading'])))
            _FareRow('Loading & unloading help', _num(b['loading_unloading'])!)
          else if (b['loading_help'] == true)
            const _FareTextRow('Loading & unloading help', 'Included'),
          // Extra helpers beyond the driver.
          if (_positive(_num(b['helper_charge'])))
            _FareRow('Extra helpers ($helpers \u00d7 \u20b9${(_num(b['helper_charge'])! / (helpers == 0 ? 1 : helpers)).toStringAsFixed(0)})', _num(b['helper_charge'])!)
          else if (helpers > 0)
            _FareTextRow('Extra helpers ($helpers)', 'Included'),
          // Stairs carrying: per floor, only for an end with no working lift.
          if (_positive(_num(b['carry_charge'])))
            _FareRow('Carrying by stairs ($floors floor${floors == 1 ? '' : 's'} \u00d7 \u20b9${(_num(b['carry_charge'])! / (floors == 0 ? 1 : floors)).toStringAsFixed(0)})', _num(b['carry_charge'])!),
          if (_positive(_num(b['special_handling_charge'])))
            _FareRow('Special handling (fragile / heavy items)', _num(b['special_handling_charge'])!),
          if (_positive(_num(b['additional_stop_charge'])))
            _FareRow('Additional stops (${stops ?? ''})', _num(b['additional_stop_charge'])!),
          if (surge != 1 && _positive(_num(b['subtotal'])))
            _FareRow('Surge (${surge.toStringAsFixed(2)}\u00d7)', (_num(b['subtotal'])! * (surge - 1))),
          if (b['minimum_fare_applied'] == true)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Minimum fare applied for this trip.',
                style: TextStyle(fontSize: 10.5, color: AppColors.warning),
              ),
            ),
        ] else
          _FareRow('Trip Fare', quote.total),
        const Divider(height: 18, color: AppColors.border),
        if (_positive(gstIncluded))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _FareTextRow('GST included in the fare', '\u20b9${gstIncluded!.toStringAsFixed(2)}'),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Amount Payable',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy),
            ),
            Text(
              '\u20b9${quote.total.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy),
            ),
          ],
        ),
      ],
    );
  }
}

class _FareTextRow extends StatelessWidget {
  const _FareTextRow(this.label, this.value, {this.bold = false, this.color});

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 11.5, color: color ?? AppColors.textSecondary, fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
          ),
          Text(value, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color ?? AppColors.navy)),
        ],
      ),
    );
  }
}

class _FareRow extends StatelessWidget {
  const _FareRow(this.label, this.amount);

  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Text(
            '₹${amount.toStringAsFixed(2)}',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child, this.label, this.anchorKey});

  final Widget child;

  /// Lets the screen scroll to this card (see `_revealFor`).
  final GlobalKey? anchorKey;

  /// Small step caption shown above the card, like the numbered steps of the
  /// service booking flow ("STEP 2 · Package").
  final String? label;

  @override
  Widget build(BuildContext context) {
    final w = FadeSlideIn(child: _content());
    return anchorKey == null ? w : KeyedSubtree(key: anchorKey, child: w);
  }

  Widget _content() {
    final card = _card();
    if (label == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColors.navy,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                label!.toUpperCase(),
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: AppColors.navy,
                ),
              ),
            ],
          ),
        ),
        card,
      ],
    );
  }

  Widget _card() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue900.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// One inventory row in the Packers & Movers "What are you moving?" section.
/// Only a [PmGoodsItem.configured] item gets a quantity stepper — an
/// unconfigured one (no admin-entered CFT/weight) forces the backend into
/// requires_review/requires_survey, which this screen can't turn into an
/// instant booking, so it's shown disabled with an explanation instead of a
/// stepper that would look like it works.
class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled ? Colors.white : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border, width: 0.8),
        ),
        child: Icon(
          icon,
          size: 16,
          color: enabled ? AppColors.navy : AppColors.textHint,
        ),
      ),
    );
  }
}

class _PmChoiceChip extends StatelessWidget {
  const _PmChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.navy : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.navy : AppColors.border,
            width: selected ? 1.5 : 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.navy,
          ),
        ),
      ),
    );
  }
}

/// Yes / No question with no default — null until the customer taps one.
class _PmLiftQuestion extends StatelessWidget {
  const _PmLiftQuestion({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool? value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            _PmChoiceChip(
              label: 'Yes',
              selected: value == true,
              onTap: () => onChanged(true),
            ),
            _PmChoiceChip(
              label: 'No, stairs only',
              selected: value == false,
              onTap: () => onChanged(false),
            ),
          ],
        ),
      ],
    );
  }
}

class _PmFloorStepper extends StatelessWidget {
  const _PmFloorStepper({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _QtyButton(
              icon: Icons.remove_rounded,
              onTap: value > 0 ? () => onChanged(value - 1) : null,
            ),
            SizedBox(
              width: 32,
              child: Text(
                '$value',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
            ),
            _QtyButton(
              icon: Icons.add_rounded,
              onTap: () => onChanged(value + 1),
            ),
          ],
        ),
      ],
    );
  }
}

/// Renders a [PackersMoversQuote] — deliberately more cautious than
/// [_FareQuoteView] because, unlike the distance quote, this one can come
/// back needing a survey/manual review instead of an instant price; that
/// state is surfaced as a blocking notice rather than a number that looks
/// final but can't actually be booked yet (matching the backend's own
/// `verify_packers_movers_quote`, which refuses the booking in that case).
class _PmFareQuoteView extends StatelessWidget {
  const _PmFareQuoteView({
    required this.quote,
    this.onRequestSurvey,
    this.surveyBusy = false,
    this.addOns = const [],
    this.helpers = 0,
  });

  final PackersMoversQuote quote;

  /// Selected add-on services with their estimated price (label, amount).
  final List<(String, double)> addOns;

  /// Extra helpers requested (priced by the server when the booking is confirmed).
  final int helpers;
  final VoidCallback? onRequestSurvey;
  final bool surveyBusy;

  @override
  Widget build(BuildContext context) {
    final needsReview =
        !quote.quotable ||
        quote.requiresSurvey ||
        quote.requiresReview ||
        quote.total == null;

    if (needsReview) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: AppColors.warning,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This move needs a quick review before we can confirm an instant price',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            quote.estimateNotice ?? quote.reviewReason ?? 'Some of the selected items need a closer look. Our team will contact you to finalize the price before this can be confirmed as an instant booking.',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          if (quote.unrecognizedItems.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Needs review: ${quote.unrecognizedItems.join(', ')}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (onRequestSurvey != null && (quote.requiresSurvey || quote.requiresReview)) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: surveyBusy ? null : onRequestSurvey,
                icon: surveyBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Request a free pre-move survey'),
              ),
            ),
          ],
        ],
      );
    }

    double? n(String k) {
      final v = quote.pricing?[k];
      if (v == null) return null;
      return v is num ? v.toDouble() : double.tryParse(v.toString());
    }

    bool pos(double? v) => v != null && v > 0;
    final p = quote.pricing;
    final intercity = p?['is_intercity'] == true;
    final addOnSum = addOns.fold<double>(0, (t, e) => t + e.$2);
    final grand = quote.total! + addOnSum;
    final distance = double.tryParse('${quote.route?['distance_km'] ?? ''}');
    final packLabel = (p?['packing_label'] ?? '').toString();

    final rows = <Widget>[
      if (distance != null && distance > 0) _FareTextRow('Route distance', '${distance.toStringAsFixed(1)} km', bold: true),
      if (pos(n('transport_base_fare'))) _FareRow('Vehicle base fare', n('transport_base_fare')!),
      if (pos(n('transport_distance_charge')))
        _FareRow(intercity ? 'Intercity distance (linehaul)' : 'Distance charge', n('transport_distance_charge')!),
      if (pos(n('toll_allowance'))) _FareRow('Toll allowance', n('toll_allowance')!),
      if (pos(n('intercity_fee'))) _FareRow('Intercity fee', n('intercity_fee')!),
      if (pos(n('additional_stops_charge')))
        _FareRow('Additional stops (${p?['additional_stops'] ?? ''})', n('additional_stops_charge')!),
      if (pos(n('packing_charge'))) _FareRow(packLabel.isEmpty ? 'Packing materials' : 'Packing ($packLabel)', n('packing_charge')!),
      if (pos(n('base_labor_charge'))) _FareRow('Labour (loading & unloading crew)', n('base_labor_charge')!),
      if (pos(n('floor_labor_charge')))
        _FareRow('Floor charges (carrying up / down stairs, no lift)', n('floor_labor_charge')!),
      if (pos(n('dismantling_charge'))) _FareRow('Dismantling & re-assembly', n('dismantling_charge')!),
      if (pos(n('unpacking_charge'))) _FareRow('Unpacking', n('unpacking_charge')!),
      if (pos(n('date_surcharge'))) _FareRow('Peak-date surcharge', n('date_surcharge')!),
      if (helpers > 0) _FareTextRow('Extra helpers ($helpers)', 'Added at confirmation'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Fare Breakdown',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy),
            ),
            Text(
              '\u20b9${grand.toStringAsFixed(0)}',
              style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w900, color: AppColors.navy),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...rows,
        if (quote.subtotal != null) ...[
          const Divider(height: 18, color: AppColors.border),
          _FareRow('Subtotal', quote.subtotal!),
        ],
        if (quote.gstAmount != null) _FareRow('GST${p?['gst_rate'] != null ? ' (${p!['gst_rate']})' : ''}', quote.gstAmount!),
        for (final a in addOns) _FareRow(a.$1, a.$2),
        const Divider(height: 18, color: AppColors.border),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Amount Payable', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy)),
            Text('\u20b9${grand.toStringAsFixed(2)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy)),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'This is the same authoritative number the server records — it will not change unexpectedly when you confirm.',
          style: TextStyle(fontSize: 11, color: AppColors.textHint),
        ),
      ],
    );
  }
}

/// Whole-trip coverage notice (pickup, drop and every stop, per vehicle class
/// and lane) - same admin rules and messages as the web.
class _CoverageBanner extends ConsumerWidget {
  const _CoverageBanner({required this.param});

  final TripCoverageParam param;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(tripCoverageProvider(param)).valueOrNull;
    if (c == null || c.inCoverage) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.wrong_location_outlined, size: 18, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              c.message ?? 'This trip is outside our service area.',
              style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }
}

/// Live "is this location inside our service area?" notice shown right under
/// the pickup / drop-off cards. Uses the same server zone check as the
/// address screen ([serviceabilityProvider]).
class _ServiceAreaBanner extends ConsumerWidget {
  const _ServiceAreaBanner({
    required this.label,
    required this.pincode,
    required this.lat,
    required this.lng,
  });

  final String label;
  final String pincode;
  final double? lat;
  final double? lng;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      serviceabilityProvider((pincode: pincode, lat: lat, lng: lng)),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: async.when(
        loading: () => const Row(
          children: [
            PulseDot(size: 8),
            SizedBox(width: 10),
            Text('Checking service area…', style: TextStyle(fontSize: 11.5)),
          ],
        ),
        error: (_, __) => const SizedBox.shrink(),
        data: (result) {
          final ok = result.isServiceable;
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ok ? AppColors.swatchE8EDF7 : AppColors.errorLight,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  ok ? Icons.verified_rounded : Icons.error_outline_rounded,
                  size: 18,
                  color: ok ? AppColors.navy : AppColors.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ok
                            ? '$label is within our service area'
                            : '$label location is outside our service area',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: ok ? AppColors.navy : AppColors.error,
                        ),
                      ),
                      if (!ok && result.message.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          result.message,
                          style: const TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: AppColors.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Booking time used for Goods & Transport now that the server has no slots.
const TimeSlot _kImmediateSlot = TimeSlot(
  id: 'immediate',
  date: '',
  startTime: '',
  endTime: '',
  label: 'Immediate',
);
const TimeSlot _kFlexibleSlot = TimeSlot(
  id: 'flexible',
  date: '',
  startTime: '',
  endTime: '',
  label: 'Flexible (Anytime)',
);

/// Truck / 2-Wheeler: the nearest driver is dispatched right away. Scheduling a later date is only for Packers & Movers
/// (and Part Truck Load, which has its own date picker). Shows a notice when today's dispatch has closed.
class _UrgentOrScheduled extends ConsumerWidget {
  const _UrgentOrScheduled({required this.category, required this.city});

  final String category;
  final String? city;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final res = ref.watch(gtSlotsProvider((date: today, category: category, city: city))).valueOrNull;
    final closed = res?.isSameDayClosed ?? false;
    final color = closed ? AppColors.error : AppColors.navy;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: closed ? AppColors.errorLight : AppColors.navy.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1.4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(closed ? Icons.schedule_rounded : Icons.bolt_rounded, size: 22, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  closed ? 'Dispatch closed for today' : 'Immediate dispatch',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color),
                ),
                const SizedBox(height: 3),
                Text(
                  closed
                      ? 'Bookings for today have closed. Please try again tomorrow.'
                      : 'Your nearest driver is sent right away. Choose Packers & Movers if you want to plan a move for a later date.',
                  style: const TextStyle(fontSize: 11.5, height: 1.35, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Max 750 kg" from the admin-set maximum payload; falls back to the admin's capacity label (CFT stripped, whole kg).
String _tierMaxWeightText(LogisticsTier tier) {
  final w = tier.maxWeightKg;
  if (w != null && w > 0) return 'Max ${kgUp(w)} kg';
  final label = (tier.capacityLabel ?? '').trim();
  if (label.isEmpty) return '';
  return roundUpKgText(label.replaceAll(RegExp(r'\s*[•·,]\s*[\d.,]+\s*CFT', caseSensitive: false), ''));
}
