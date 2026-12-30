import 'package:cached_network_image/cached_network_image.dart';
import '../../../../core/storage/app_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../../shared/widgets/motion.dart';
import '../../data/offers_repository.dart';

/// "Ends in 3 h", "Ends in 2 days", or '' when the offer has no end.
String offerEndsText(DateTime? endsAt, DateTime now) {
  if (endsAt == null) return '';
  final left = endsAt.difference(now);
  if (left.isNegative) return 'Ended';
  if (left.inMinutes < 60) return 'Ends in ${left.inMinutes < 1 ? 1 : left.inMinutes} min';
  if (left.inHours < 24) return 'Ends in ${left.inHours} h';
  return 'Ends in ${left.inDays} day${left.inDays == 1 ? '' : 's'}';
}

/// One offer on the notifications page.
class OfferCard extends StatelessWidget {
  const OfferCard({super.key, required this.offer, required this.onTap});
  final CustomerOffer offer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ends = offerEndsText(offer.endsAt, DateTime.now());
    return PressScale(
      scale: 0.985,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (offer.imageUrl != null)
                  AspectRatio(
                    aspectRatio: 2,
                    child: CachedNetworkImage(
                      imageUrl: offer.imageUrl!,
                      cacheManager: AppCache.pictures,
                      memCacheWidth: 1200,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(color: AppColors.background),
                      errorWidget: (_, __, ___) => const ColoredBox(color: AppColors.background, child: Icon(Icons.local_offer_rounded, color: AppColors.textHint)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(offer.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy)),
                      if (offer.body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(offer.body, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textSecondary)),
                      ],
                      if (offer.couponCode.isNotEmpty || ends.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(children: [
                          if (offer.couponCode.isNotEmpty)
                            Flexible(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: offer.couponCode));
                                  AppToast.show(context, 'Coupon ${offer.couponCode} copied');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: Text(offer.couponCode, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.navy, visualDensity: VisualDensity.compact),
                              ),
                            ),
                          const Spacer(),
                          if (ends.isNotEmpty) Text(ends, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning)),
                        ]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
