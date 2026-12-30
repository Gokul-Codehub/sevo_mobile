import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/layout/responsive.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../data/marketplace_catalog_repository.dart';
import '../widgets/product_card.dart';

/// Every product of ONE brand ("Narasu's", "Aashirvaad"...) in a single grid - the brand-wise twin of the Grocery Hub
/// category grid. Reached from a brand link on the product page (`/brand/<name>`) or from any Home Studio / chatbot
/// link to it. In-stock products come first, sold-out ones last (the catalog repository sorts them).
class BrandProductsScreen extends ConsumerWidget {
  const BrandProductsScreen({super.key, required this.brand});

  final String brand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = brand.trim();
    final async = ref.watch(marketplaceProductsByBrandProvider(name));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: AppColors.navy,
        title: Text(
          name.isEmpty ? 'Brand' : name,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.navy),
        ),
      ),
      body: async.when(
        loading: () => const ProductGridSkeleton(),
        error: (_, __) => Center(
          child: EmptyStateWidget(
            title: 'Could not load products',
            subtitle: 'Please check your connection and try again.',
            emoji: '📡',
            actionLabel: 'Retry',
            action: () => ref.invalidate(marketplaceProductsByBrandProvider(name)),
          ),
        ),
        data: (page) {
          final products = page.products;
          if (products.isEmpty) {
            return const Center(
              child: EmptyStateWidget(
                title: 'No products right now',
                subtitle: 'Nothing from this brand is available at the moment. Please check back soon.',
                emoji: '🛒',
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(marketplaceProductsByBrandProvider(name));
              await ref.read(marketplaceProductsByBrandProvider(name).future);
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = AppResponsive.productColumns(constraints.maxWidth);
                return GridView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 24 + MediaQuery.paddingOf(context).bottom),
                  itemCount: products.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.62,
                  ),
                  itemBuilder: (context, i) => RepaintBoundary(
                    child: ProductCard(service: products[i].toServiceItem()),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
