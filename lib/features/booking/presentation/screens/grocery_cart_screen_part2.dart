part of 'grocery_cart_screen.dart';

/// A single selectable row in [_GroceryCartScreenState._openDeliveryOptionSheet]
/// Date / mode chip used by the inline delivery picker.
class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.label,
    required this.isSelected,
    this.isDisabled = false,
    this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isDisabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final background = isDisabled
        ? AppColors.surfaceVariant
        : isSelected
            ? AppColors.groceryGreen
            : Colors.white;
    final foreground = isDisabled
        ? AppColors.textSecondary
        : isSelected
            ? Colors.white
            : AppColors.textPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isSelected && !isDisabled ? AppColors.groceryGreen : AppColors.border,
            width: isSelected && !isDisabled ? 1.4 : 1,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: foreground,
            decoration: isDisabled ? TextDecoration.lineThrough : null,
          ),
        ),
      ),
    );
  }
}

/// One time-slot tile in the delivery slot grid: centred range label, green
/// tint + check mark when selected, struck through when unavailable.
class _SlotTile extends StatelessWidget {
  const _SlotTile({
    required this.label,
    required this.isSelected,
    this.isDisabled = false,
    this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isDisabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isDisabled
        ? AppColors.surfaceVariant
        : isSelected
            ? AppColors.groceryGreenLight
            : const Color(0xFFF7FAF8);
    final border = isSelected && !isDisabled
        ? AppColors.groceryGreen
        : const Color(0xFFDDE7E0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: isSelected ? 1.4 : 1),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDisabled
                        ? AppColors.textSecondary
                        : isSelected
                            ? AppColors.green900
                            : AppColors.groceryGreen,
                    decoration: isDisabled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ),
            if (isSelected && !isDisabled) ...[
              const SizedBox(width: 6),
              Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: AppColors.groceryGreen,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, size: 12, color: Colors.white),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One tappable payment-method choice (Cash on Delivery / Pay Online) in
/// the grocery cart's bottom summary bar — see the "Added 2026-10-08" doc
/// comment on `_GroceryCartScreenState._paymentMethod` for why this exists.
/// Visually mirrors checkout_screen.dart's `_PaymentMethodOption`.
class _GroceryPaymentMethodOption extends StatelessWidget {
  const _GroceryPaymentMethodOption({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.groceryGreen.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.groceryGreen : AppColors.border,
            width: selected ? 1.4 : 0.8,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? AppColors.groceryGreen : AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: selected ? AppColors.groceryGreen : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle, size: 16, color: AppColors.groceryGreen),
          ],
        ),
      ),
    );
  }
}

/// One combo offer in the cart: its name, then the products it contains, with a
/// stepper for the whole combo and its total. (The order is still placed per
/// product — each at its own price.)
/// The cart line of a chosen campaign offer: the product at its offer price, one unit, with Remove.
class _PromoLineCard extends ConsumerWidget {
  const _PromoLineCard({required this.item});
  final CartItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = item.service;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1FBF5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFBFE8CF)),
      ),
      child: Row(children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: AppRemoteImage(
            imageUrl: s.imageUrl,
            rawPath: s.imageUrl,
            title: s.title,
            categoryName: s.categorySlug,
            slug: s.categorySlug,
            width: 56,
            height: 56,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
            if ((s.unit ?? '').isNotEmpty) Text(s.unit!, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            const SizedBox(height: 2),
            const Text('Campaign offer · limit 1', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('₹${item.totalPrice}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy)),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => ref.read(cartProvider.notifier).removePromoItems(),
            borderRadius: BorderRadius.circular(10),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text('Remove', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFBE123C))),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// A number that counts up (or down) to its new value and gives a small "jump" each time it changes, so the customer
/// sees the progress move when an item is added to the cart.
class _JumpNumber extends StatefulWidget {
  const _JumpNumber({required this.value, required this.style, this.prefix = '', this.suffix = '', this.decimals = 0, this.highlight});

  final double value;
  final TextStyle style;
  final String prefix;
  final String suffix;
  final int decimals;

  /// The colour the text flashes to while it is moving.
  final Color? highlight;

  @override
  State<_JumpNumber> createState() => _JumpNumberState();
}

class _JumpNumberState extends State<_JumpNumber> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late double _from = widget.value;
  late double _to = widget.value;

  double get _current => _from + (_to - _from) * Curves.easeOutCubic.transform(_c.value);

  @override
  void didUpdateWidget(covariant _JumpNumber old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _from = _current;
      _to = widget.value;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final moving = _c.isAnimating;
        final bump = moving ? math.sin(math.pi * t) : 0.0;
        final color = widget.highlight == null ? widget.style.color : Color.lerp(widget.style.color, widget.highlight, bump);
        return Transform.translate(
          offset: Offset(0, -4 * bump),
          child: Transform.scale(
            scale: 1 + 0.22 * bump,
            alignment: Alignment.center,
            child: Text(
              '${widget.prefix}${_current.toStringAsFixed(widget.decimals)}${widget.suffix}',
              style: widget.style.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        );
      },
    );
  }
}

/// "Special offers": the running campaigns, each with an animated progress bar towards its spend target and a Choose
/// button once the cart qualifies. One offer item per order. Everything shown comes from the server's quote.
class _PromoOffersCard extends ConsumerStatefulWidget {
  const _PromoOffersCard({required this.offers, required this.selectedCampaignId});
  final List<PromoOffer> offers;
  final int? selectedCampaignId;

  @override
  ConsumerState<_PromoOffersCard> createState() => _PromoOffersCardState();
}

class _PromoOffersCardState extends ConsumerState<_PromoOffersCard> {
  static const _green = Color(0xFF059669);
  static const _greenDark = Color(0xFF065F46);
  static const _amber = Color(0xFFF59E0B);

  void _choose(PromoOffer o) {
    final service = ServiceItem(
      // Seller Hub products carry this id offset in the cart (see marketplace_cart.dart).
      id: 800000000 + o.productId,
      title: o.title,
      slug: 'offer-${o.campaignId}-${o.productId}',
      price: o.price,
      unit: o.packSize.isEmpty ? null : o.packSize,
      imageUrl: o.imageUrl,
      maxQuantity: 1,
    );
    ref.read(cartProvider.notifier).addPromoItem(service, o.campaignId);
    AppToast.show(context, '${o.title} added for ₹${o.price}.', type: AppToastType.success);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedCampaignId;
    final unlocked = widget.offers.where((o) => o.qualified && o.available && o.reason.isEmpty).length;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: _green.withValues(alpha: 0.10), blurRadius: 18, offset: const Offset(0, 6))],
        border: Border.all(color: const Color(0xFFD1FAE5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFFFFF7E0), Color(0xFFEAFBF2)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: _amber.withValues(alpha: 0.25), blurRadius: 8)]),
              child: const Icon(Icons.local_offer_rounded, size: 19, color: Color(0xFFD97706)),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Special offers for you', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: AppColors.navy)),
                SizedBox(height: 2),
                Text('Reach the spend target to pick one item at a special price', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.25)),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: unlocked > 0 ? _green : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: unlocked > 0 ? _green : const Color(0xFFFDE68A))),
              child: Text(
                selected != null ? 'Added' : (unlocked > 0 ? '$unlocked unlocked' : 'Pick 1'),
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: unlocked > 0 || selected != null ? (unlocked > 0 ? Colors.white : _greenDark) : const Color(0xFFB45309)),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(children: [
            for (final o in widget.offers) ...[
              _offerTile(o, selected),
              const SizedBox(height: 10),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _offerTile(PromoOffer o, int? selected) {
    final isSelected = selected != null && selected == o.campaignId;
    final usable = o.available && o.reason.isEmpty;
    final unlocked = o.qualified && usable;
    final eligible = o.eligibleSubtotal.toDouble();
    final target = o.threshold.toDouble();
    final needed = o.amountNeeded.toDouble();
    final progress = target <= 0 ? 1.0 : (eligible / target).clamp(0.0, 1.0);
    final accent = isSelected || unlocked ? _green : _amber;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFF0FDF6) : (unlocked ? const Color(0xFFF7FEFA) : const Color(0xFFFFFDF7)),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isSelected ? const Color(0xFF6EE7B7) : (unlocked ? const Color(0xFFA7F3D0) : const Color(0xFFFDEFC3)), width: isSelected ? 1.4 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF1F5F9))),
              clipBehavior: Clip.antiAlias,
              child: Opacity(
                opacity: unlocked || isSelected ? 1 : 0.92,
                child: AppRemoteImage(imageUrl: o.imageUrl, rawPath: o.imageUrl, title: o.title, width: 58, height: 58, fit: BoxFit.contain),
              ),
            ),
            if (!unlocked && !isSelected && usable)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 4)]),
                  child: const Icon(Icons.lock_rounded, size: 12, color: Color(0xFFB45309)),
                ),
              ),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.navy, height: 1.2)),
              const SizedBox(height: 5),
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(8)),
                  child: Text('₹${o.price}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _greenDark)),
                ),
                const SizedBox(width: 6),
                const Flexible(child: Text('offer price', style: TextStyle(fontSize: 11, color: AppColors.textSecondary))),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          _action(o, isSelected, unlocked, usable, selected),
        ]),
        if (!isSelected) ...[
          const SizedBox(height: 12),
          // Animated progress bar: it slides to the new value whenever the cart changes.
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: unlocked ? 1.0 : progress.clamp(0.0, 0.985)),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(children: [
                Container(height: 8, color: const Color(0xFFF3F4F6)),
                FractionallySizedBox(
                  widthFactor: v,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [accent.withValues(alpha: 0.75), accent])),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 7),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: unlocked
                  ? const Row(children: [
                      Icon(Icons.check_circle_rounded, size: 15, color: _green),
                      SizedBox(width: 5),
                      Flexible(child: Text('Offer unlocked - tap Choose to add it', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _greenDark))),
                    ])
                  : !usable
                      ? Text(!o.available ? 'This item is currently out of stock' : o.reason, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFBE123C)))
                      : Row(children: [
                          const Text('Add ', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                          _JumpNumber(value: needed, prefix: '₹', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFFB45309)), highlight: _green),
                          const Flexible(child: Text(' more to unlock', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
                        ]),
            ),
            const SizedBox(width: 8),
            _JumpNumber(value: (unlocked ? 100 : (progress * 100).floorToDouble().clamp(0.0, 99.0)), suffix: '%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: unlocked ? _green : const Color(0xFF92400E)), highlight: _green),
          ]),
          if (!unlocked && usable) ...[
            const SizedBox(height: 2),
            Row(children: [
              _JumpNumber(value: eligible, prefix: '₹', decimals: 0, style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary), highlight: _green),
              Text(' of ₹${target.toStringAsFixed(0)} eligible spend', style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
            ]),
          ],
        ],
      ]),
    );
  }

  Widget _action(PromoOffer o, bool isSelected, bool unlocked, bool usable, int? selected) {
    if (isSelected) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_circle_rounded, size: 16, color: _green),
          SizedBox(width: 4),
          Text('Added', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: _greenDark)),
        ]),
        InkWell(
          onTap: () => ref.read(cartProvider.notifier).removePromoItems(),
          borderRadius: BorderRadius.circular(8),
          child: const Padding(padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6), child: Text('Remove', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFBE123C)))),
        ),
      ]);
    }
    if (selected != null) {
      return const Text('One offer\nper order', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary, height: 1.25));
    }
    if (unlocked) {
      return FilledButton(
        onPressed: () => _choose(o),
        style: FilledButton.styleFrom(backgroundColor: _green, minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Choose', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
      );
    }
    return const SizedBox.shrink();
  }
}

class _ComboCartGroup extends ConsumerWidget {
  const _ComboCartGroup({required this.members});

  final List<CartItem> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (members.isEmpty) return const SizedBox.shrink();
    final first = members.first;
    final cart = ref.read(cartProvider.notifier);
    final count = (first.quantity / first.comboUnitQty).round().clamp(1, 99);
    final total = comboGroupTotal(members);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.surfaceVariant),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.redeem_rounded, size: 19, color: AppColors.groceryGreen),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.comboTitle ?? 'Combo offer',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.navy),
                    ),
                    Text(
                      'Combo \u00b7 ${members.length} ${members.length == 1 ? 'item' : 'items'}',
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove combo',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.textSecondary),
                onPressed: () => cart.removeCombo(first.comboKey!),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < members.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: AppRemoteImage(
                            imageUrl: members[i].service.imageUrl,
                            rawPath: members[i].service.imageUrl,
                            title: members[i].service.title,
                            categoryName: members[i].service.categorySlug,
                            slug: members[i].service.categorySlug,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                members[i].service.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary),
                              ),
                              Text(
                                [
                                  if ((members[i].service.unit ?? '').trim().isNotEmpty)
                                    members[i].service.unit!.trim(),
                                  '\u00d7 ${members[i].quantity}',
                                ].join(' \u00b7 '),
                                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '\u20b9${members[i].totalPrice}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () => cart.setComboCount(first.comboKey!, count - 1),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.remove, size: 18, color: AppColors.groceryGreen),
                      ),
                    ),
                    SizedBox(
                      width: 26,
                      child: Text('$count',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    ),
                    InkWell(
                      onTap: () => cart.setComboCount(first.comboKey!, count + 1),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.add, size: 18, color: AppColors.groceryGreen),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const Text('Combo total  ',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
              Text(
                '\u20b9$total',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Round icon badge used by the Instant / Take Away explainer cards in the delivery picker.
class _ModeBadge extends StatelessWidget {
  const _ModeBadge({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
        child: Icon(icon, size: 20, color: color),
      );
}

/// Small rounded "benefit" tag (e.g. "No delivery fee").
class _ModePill extends StatelessWidget {
  const _ModePill({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.swatchE3E8F0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: AppColors.groceryGreen),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ],
        ),
      );
}


/// "Add ₹X more for FREE delivery": how close the cart is to the server's free-delivery amount. The bar fills as items
/// are added, a little truck rides along it (and bobs while it waits), the rupee amount counts down, and a burst plays
/// when free delivery unlocks. Shown only when the server's quote has a free-delivery threshold.
class _FreeDeliveryNudge extends StatefulWidget {
  const _FreeDeliveryNudge({required this.subtotal, required this.threshold});

  final Decimal subtotal;
  final Decimal threshold;

  @override
  State<_FreeDeliveryNudge> createState() => _FreeDeliveryNudgeState();
}

class _FreeDeliveryNudgeState extends State<_FreeDeliveryNudge> with SingleTickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    _bob.repeat(reverse: true);
  }

  @override
  void dispose() {
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final threshold = widget.threshold.toDouble();
    final subtotal = widget.subtotal.toDouble();
    final unlocked = subtotal >= threshold;
    final fraction = threshold <= 0 ? 1.0 : (subtotal / threshold).clamp(0.0, 1.0);
    final still = prefersReducedMotion(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: AppColors.green900.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 4)),
        ],
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        alignment: Alignment.topCenter,
        child: unlocked
            ? BounceOnChange(
                value: unlocked,
                child: const Row(
                  children: [
                    CelebrationBurst(
                      size: 26,
                      color: AppColors.groceryGreen,
                      child: Icon(Icons.local_shipping_rounded, size: 18, color: AppColors.groceryGreen),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'You unlocked FREE delivery!',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.groceryGreen),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: BounceOnChange(
                          alignment: Alignment.centerLeft,
                          value: (widget.threshold - widget.subtotal).toString(),
                          child: RichText(
                            text: TextSpan(
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary, fontWeight: FontWeight.w700),
                              children: [
                                const TextSpan(text: 'Add '),
                                TextSpan(
                                  text: '₹${widget.threshold - widget.subtotal}',
                                  style: const TextStyle(color: AppColors.groceryGreen, fontWeight: FontWeight.w900),
                                ),
                                const TextSpan(text: ' more for '),
                                const TextSpan(
                                  text: 'FREE delivery',
                                  style: TextStyle(color: AppColors.groceryGreen, fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Text(
                        '₹${widget.subtotal}/₹${widget.threshold}',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LayoutBuilder(
                    builder: (context, c) {
                      const truck = 20.0;
                      return TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: fraction),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (context, f, _) => SizedBox(
                          height: 26,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 2,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: f,
                                    minHeight: 7,
                                    backgroundColor: AppColors.surfaceVariant,
                                    color: AppColors.groceryGreen,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: ((c.maxWidth - truck) * f).clamp(0.0, c.maxWidth),
                                bottom: 6,
                                child: AnimatedBuilder(
                                  animation: _bob,
                                  builder: (context, child) => Transform.translate(
                                    offset: Offset(0, still ? 0 : -1.5 * Curves.easeInOut.transform(_bob.value)),
                                    child: child,
                                  ),
                                  child: const Icon(Icons.local_shipping_rounded, size: truck, color: AppColors.groceryGreen),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
      ),
    );
  }
}
