import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/prebooking_repository.dart';

/// Banner at the top of the grocery cart. Hidden unless the admin has opened Pre Booking products.
class PreBookCartBanner extends ConsumerWidget {
  const PreBookCartBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(preBookProductsProvider).valueOrNull ?? const [];
    if (cats.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: 'Out of stock or need it in bulk? Pre-order fruits and vegetables. Pay after delivery.',
        child: GestureDetector(
          onTap: () => context.push('/prebooking'),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 1208 / 138,
              child: Image.asset(
                'assets/images/preorder_banner_maroon.png',
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
