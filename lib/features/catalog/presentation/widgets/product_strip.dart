import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../domain/catalog_models.dart';
import 'product_card.dart';

/// A row of product cards that scrolls sideways, each with its price and Add button. Used in search: products while typing,
/// "Explore other", and what is popular when nothing was found.
class ProductStrip extends StatelessWidget {
  const ProductStrip({super.key, required this.items, this.cardWidth = 150, this.onOpen});

  final List<ServiceItem> items;
  final double cardWidth;

  /// Called with the position (from 1) before a product opens.
  final void Function(ServiceItem item, int position)? onOpen;

  @override
  Widget build(BuildContext context) {
    final height = ProductCard.groceryCardHeight(
      cardWidth: cardWidth,
      showImage: true,
      showPrice: true,
      showAddButton: true,
    );
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final item = items[i];
          return SizedBox(
            width: cardWidth,
            child: RepaintBoundary(
              key: ValueKey(item.id),
              child: ProductCard(
                service: item,
                onTap: () {
                  onOpen?.call(item, i + 1);
                  context.push('/products/${item.slug.isNotEmpty ? item.slug : 'svc-${item.id}'}', extra: item);
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
