import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'motion.dart' show AnimatedAmount;

/// How one line of the bill is drawn.
enum BillRowKind {
  /// Plain label and amount.
  normal,

  /// Savings (product discount, coupon): label and amount in blue.
  discount,

  /// A free charge, shown as the word FREE in the app's green.
  free,
}

/// One line of [BillDetailsSection].
class BillRow {
  const BillRow(this.label, this.value, {this.kind = BillRowKind.normal, this.note, this.noteIsOffer = false});

  final String label;
  final String value;
  final BillRowKind kind;

  /// A small line under the label (for example "Add ₹59 more for free delivery").
  final String? note;

  /// Draws [note] in green so it reads as an offer.
  final bool noteIsOffer;
}

const Color _discountBlue = Color(0xFF2F6BD8);

/// The "Bill details" block used on the cart and on the order page, so both read the same way:
///
///     Bill details
///     ----------------------------------
///     MRP                        ₹603
///     Product discount           -₹93      (blue)
///     Item total                 ₹510
///     Handling charge            +₹11
///     Delivery charges           FREE
///     ----------------------------------
///     Bill total                 ₹521      (bold)
///
/// Only the rows the caller passes are drawn, so a bill never shows a line the server did not charge.
class BillDetailsSection extends StatelessWidget {
  const BillDetailsSection({
    super.key,
    required this.rows,
    required this.totalLabel,
    required this.totalValue,
    this.title = 'Bill details',
    this.extra,
    this.framed = true,
    this.totalAmount,
    this.updating = false,
  });

  /// When given, the total rolls smoothly to this amount (see [AnimatedAmount]) instead of [totalValue] jumping.
  final double? totalAmount;

  /// The server is re-pricing the bill right now (delivery / coupon): a small spinner sits next to the total.
  final bool updating;

  final List<BillRow> rows;
  final String totalLabel;
  final String totalValue;
  final String title;

  /// Anything that sits between the rows and the total (the cart puts "Apply coupon" here).
  final Widget? extra;

  /// True: a rounded white card with a soft shadow (the cart). False: a plain white block (used inside other cards).
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AppColors.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(
            children: [
              for (final r in rows) _BillLine(row: r),
              if (extra != null) ...[const SizedBox(height: 4), extra!],
            ],
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AppColors.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  totalLabel,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                ),
              ),
              AnimatedOpacity(
                opacity: updating ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.textSecondary),
                  ),
                ),
              ),
              if (totalAmount != null)
                AnimatedAmount(
                  value: totalAmount!,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                )
              else
                Text(
                  totalValue,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                ),
            ],
          ),
        ),
      ],
    );
    if (!framed) return ColoredBox(color: Colors.white, child: body);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.green900.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}

class _BillLine extends StatelessWidget {
  const _BillLine({required this.row});

  final BillRow row;

  @override
  Widget build(BuildContext context) {
    final discount = row.kind == BillRowKind.discount;
    final free = row.kind == BillRowKind.free;
    final labelColor = discount ? _discountBlue : AppColors.textPrimary;
    final valueColor = discount
        ? _discountBlue
        : free
            ? AppColors.groceryGreen
            : AppColors.textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: labelColor)),
                if (row.note != null && row.note!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      row.note!,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: row.noteIsOffer ? FontWeight.w700 : FontWeight.w500,
                        color: row.noteIsOffer ? AppColors.groceryGreen : AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(row.value, style: TextStyle(fontSize: 14, fontWeight: free ? FontWeight.w700 : FontWeight.w500, color: valueColor)),
        ],
      ),
    );
  }
}
