import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/app_remote_image.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../home/data/home_studio_repository.dart';
import '../../home/data/homepage_repository.dart' show MobileGrocerySection;
import '../../home/domain/grocery_section_layout.dart';
import '../../home/presentation/widgets/grocery_section_layouts.dart' show GrocerySectionResolver;
import '../../home/presentation/widgets/home_studio_block.dart' show StudioSectionView;
import '../data/stores_repository.dart';

/// A Store's own page. When the admin published a Home Studio page for it (`store_<slug>`) that page is shown with the
/// same section renderer as Home. Until then a default page is built from the store's categories (category tiles, then
/// a product rail per category), so a shortcut never leads to an empty screen.
class StoreScreen extends ConsumerWidget {
  const StoreScreen({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(storeDetailProvider(slug));
    final store = async.valueOrNull;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: AppColors.navy,
        title: Text(
          store?.name ?? 'Store',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.navy),
        ),
      ),
      body: async.when(
        loading: () => const ProductGridSkeleton(),
        error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(storeDetailProvider(slug))),
        data: (s) => s == null ? _unavailable(ref) : _StoreBody(store: s),
      ),
    );
  }

  Widget _unavailable(WidgetRef ref) => Center(
        child: EmptyStateWidget(
          title: 'This store is not available',
          subtitle: 'It may have ended or is being updated. Please check back soon.',
          emoji: '🛍️',
          actionLabel: 'Retry',
          action: () => ref.invalidate(storeDetailProvider(slug)),
        ),
      );
}

class _StoreBody extends ConsumerWidget {
  const _StoreBody({required this.store});

  final StoreInfo store;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final StudioPage? page = store.hasPage ? ref.watch(homeStudioPageProvider(store.pageKey)).valueOrNull : null;
    final sections = (page == null || page.useLegacy) ? const <StudioSection>[] : page.sections;
    final designed = sections.isNotEmpty;

    Future<void> refresh() async {
      ref.invalidate(storeDetailProvider(store.slug));
      if (store.hasPage) ref.invalidate(homeStudioPageProvider(store.pageKey));
      try {
        await ref.read(storeDetailProvider(store.slug).future);
      } on Object {
        // The page keeps or shows its own state; the refresh spinner just stops.
      }
    }

    return RefreshIndicator(
      onRefresh: refresh,
      child: designed
          ? ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(top: 12, bottom: 32 + MediaQuery.paddingOf(context).bottom),
              itemCount: sections.length,
              itemBuilder: (context, i) {
                final section = sections[i];
                return StudioSectionView(key: ValueKey(section.id), section: section, pageKey: store.pageKey);
              },
            )
          : _DefaultStorePage(store: store),
    );
  }
}

class _DefaultStorePage extends StatelessWidget {
  const _DefaultStorePage({required this.store});

  final StoreInfo store;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
        children: _defaultStoreChildren(store),
      );
}

const _maxRails = 6;

/// The page built from a store's categories when the admin has not published a designed page: cover, category tiles,
/// then a product rail per category.
List<Widget> _defaultStoreChildren(StoreInfo store) {
  final cats = [for (final c in store.categories) if (c.intId != null) c];
  final ids = [for (final c in cats) c.intId!];
  return [
    if (store.coverUrl.isNotEmpty)
      AspectRatio(aspectRatio: 2, child: AppRemoteImage(imageUrl: store.coverUrl, fit: BoxFit.cover)),
    if (cats.isEmpty)
      const Padding(
        padding: EdgeInsets.only(top: 48),
        child: EmptyStateWidget(
          title: 'Nothing here yet',
          subtitle: 'This store has no products right now. Please check back soon.',
          emoji: '🛒',
        ),
      )
    else ...[
      const SizedBox(height: 12),
      GrocerySectionResolver(
        section: MobileGrocerySection(
          id: 'store-${store.slug}-categories',
          title: 'Shop by category',
          layout: GrocerySectionLayout.categoryTileGrid,
          categoryIds: ids,
          maxProducts: ids.length,
        ),
      ),
      for (final c in cats.take(_maxRails)) ...[
        const SizedBox(height: 14),
        GrocerySectionResolver(
          section: MobileGrocerySection(
            id: 'store-${store.slug}-${c.id}',
            title: c.name,
            layout: GrocerySectionLayout.horizontalCarousel,
            categoryIds: [c.intId!],
            maxProducts: 10,
          ),
        ),
      ],
    ],
  ];
}

/// A store's page as slivers, for Home's store tab (under the "All | Store ..." bar). Same content as [StoreScreen]:
/// the published Home Studio page `store_<slug>` when there is one, else the default category page. The page is tinted
/// with the store's colour. [footer] (Home's closing panel) is added after it.
List<Widget> storeTabSlivers(WidgetRef ref, StoreInfo summary, {Widget? footer}) {
  // The store's details and its designed page are fetched side by side (the list already says whether a page exists),
  // and a designed page is drawn as soon as IT arrives - it does not wait for the details.
  final detail = ref.watch(storeDetailProvider(summary.slug));
  final store = detail.valueOrNull;
  final hasPage = summary.hasPage || (store?.hasPage ?? false); // the saved list can lag behind a fresh publish
  final pageAsync = hasPage ? ref.watch(homeStudioPageProvider(summary.pageKey)) : null;
  final page = pageAsync?.valueOrNull;
  final sections = (page == null || page.useLegacy) ? const <StudioSection>[] : page.sections;

  Widget body;
  if (sections.isNotEmpty) {
    // Lazy, like Home: only the sections near the screen are built and fetch their products.
    body = SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final section = sections[i];
          return StudioSectionView(key: ValueKey(section.id), section: section, pageKey: summary.pageKey);
        },
        childCount: sections.length,
      ),
    );
  } else if (store == null) {
    if (detail.hasError) {
      body = SliverToBoxAdapter(
        child: ErrorState.from(detail.error, onRetry: () => ref.invalidate(storeDetailProvider(summary.slug))),
      );
    } else if (detail.isLoading) {
      body = const SliverToBoxAdapter(child: _StoreTabSkeleton());
    } else {
      body = SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: EmptyStateWidget(
            title: 'This store is not available',
            subtitle: 'It may have ended or is being updated. Please check back soon.',
            emoji: '🛍️',
            actionLabel: 'Retry',
            action: () {
              ref.invalidate(storeDetailProvider(summary.slug));
              ref.invalidate(storesProvider);
            },
          ),
        ),
      );
    }
  } else if (pageAsync != null && page == null && pageAsync.isLoading) {
    body = const SliverToBoxAdapter(child: _StoreTabSkeleton());
  } else {
    body = SliverToBoxAdapter(child: Column(children: _defaultStoreChildren(store)));
  }

  return [
    DecoratedSliver(
      decoration: BoxDecoration(color: summary.tint.withValues(alpha: 0.4)),
      sliver: SliverMainAxisGroup(
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          body,
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
        ],
      ),
    ),
    if (footer != null) SliverToBoxAdapter(child: footer),
  ];
}

class _StoreTabSkeleton extends StatelessWidget {
  const _StoreTabSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            ShimmerBox(height: 150, borderRadius: 14),
            SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
                SizedBox(width: 10),
                Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
                SizedBox(width: 10),
                Expanded(child: ShimmerBox(height: 84, borderRadius: 14)),
              ],
            ),
          ],
        ),
      );
}
