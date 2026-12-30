
import 'dart:async';

import '../../../shared/widgets/cart_fly.dart' show flyToCart;
import '../../booking/presentation/screens/cart_host_screen.dart' show cartTabProvider;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/navigation/safe_back.dart';
import '../../../shared/widgets/app_remote_image.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../../shared/widgets/common_widgets.dart' show ProductCardSkeleton;
import '../../catalog/presentation/widgets/product_card.dart';
import '../../catalog/data/marketplace_catalog_repository.dart' show marketplaceProductDetailProvider;
import 'prebookings_view.dart' show openMyPreBookings;
import '../data/prebooking_models.dart';
import '../data/prebooking_repository.dart';
import '../domain/prebook_search.dart';
import '../domain/prebooking_cart.dart';
import 'prebook_page_banner.dart';
import 'prebook_sync_notice.dart';
import 'package:calservices_customer/shared/widgets/nav_space.dart';

const Color _green = Color(0xFF157038);
const Color _page = Color(0xFFF6F8F6);

/// Step 1 of Pre Booking: the vegetables and fruits the admin opened for booking ahead. [productId] (from a sold-out
/// product page) puts that item in the basket straight away.
class PreBookingScreen extends ConsumerStatefulWidget {
  const PreBookingScreen({super.key, this.productId});
  final int? productId;

  @override
  ConsumerState<PreBookingScreen> createState() => _PreBookingScreenState();
}

class _PreBookingScreenState extends ConsumerState<PreBookingScreen> with TickerProviderStateMixin {
  bool _seeded = false;
  final _reviewKey = GlobalKey();
  late final AnimationController _bump = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  final _scroll = ScrollController();
  final Map<int, GlobalKey> _keys = {};

  final _search = TextEditingController();
  Timer? _debounce;

  /// What is in the search box, and the same a moment later (that one is sent to the server).
  String _typed = '';
  String _asked = '';

  void _onSearch(String text) {
    final q = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty != _typed.isEmpty && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _typed = q);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _asked = q);
    });
  }

  void _clearSearch() {
    _search.clear();
    _onSearch('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _bump.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A round copy of the product leaves the tapped card and drops into the Cart icon in the bottom bar (the Pre-book
  /// basket lives in the Cart's Pre-book tab), the same animation every other page uses. Purely visual.
  void _fly(BuildContext from, String? imageUrl, String title) {
    if (!mounted) return;
    flyToCart(from, imageUrl: imageUrl, title: title);
  }

  void _seed(List<PreBookCategory> cats) {
    final id = widget.productId;
    if (_seeded || id == null) return;
    _seeded = true;
    for (final c in cats) {
      for (final p in c.products) {
        if (p.sellerProductId == id) {
          // Never write a provider while the tree is building: do it right after this frame.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (ref.read(preBookCartProvider.notifier).quantityOf(id) == 0) {
              ref.read(preBookCartProvider.notifier).setQuantity(p, 1);
            }
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final ctx = _keys[id]?.currentContext;
            if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), alignment: 0.3);
          });
          return;
        }
      }
    }
  }

  /// Three cards in a row, the same on the full list and in the search results.
  Widget _grid(List<PreBookProduct> products) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverLayoutBuilder(
          builder: (context, sc) {
            const spacing = 10.0;
            final cellW = (sc.crossAxisExtent - spacing * 2) / 3;
            final cellH = ProductCard.groceryCardHeight(cardWidth: cellW);
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: spacing,
                mainAxisSpacing: 14,
                childAspectRatio: cellW / cellH,
              ),
              delegate: SliverChildBuilderDelegate(
                (_, i) => RepaintBoundary(
                  key: ValueKey(products[i].sellerProductId),
                  child: _PreBookCard(product: products[i], cellW: cellW, cellH: cellH, onAdded: _fly),
                ),
                childCount: products.length,
              ),
            );
          },
        ),
      );

  /// The page while something is typed: only pre-order products that match.
  List<Widget> _results(List<PreBookCategory> cats, int count) {
    final local = matchPreBook(cats, _typed);
    final async = ref.watch(preBookSearchProvider(_asked));
    // The answer for an earlier text says nothing about this one.
    final server = _asked == _typed ? async.valueOrNull : null;
    final waiting = _typed.length >= 2 && (_asked != _typed || async.isLoading);
    final found = mergePreBookResults(cats, local, server);
    final bottom = SliverToBoxAdapter(child: SizedBox(height: 24 + (count > 0 ? 0 : MediaQuery.paddingOf(context).bottom)));
    if (found.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: waiting
              ? const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator(color: _green, strokeWidth: 2.6)))
              : PreBookNoResults(
                  query: _typed,
                  onShopSearch: () => context.push('/search/groceries?q=${Uri.encodeQueryComponent(_typed)}'),
                  onShowAll: _clearSearch,
                ),
        ),
        bottom,
      ];
    }
    final closest = local.isEmpty && server != null && !server.exact;
    final corrected = local.isEmpty ? server?.didYouMean : null;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        sliver: SliverToBoxAdapter(
          child: Text(
            closest
                ? 'No exact match. The closest items you can pre-order:'
                : '${found.length} ${found.length == 1 ? 'item' : 'items'} to pre-order for "${corrected ?? _typed}"',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
          ),
        ),
      ),
      _grid(found),
      bottom,
    ];
  }

  @override
  Widget build(BuildContext context) {
    showPreBookSyncNotice(context, ref);
    final async = ref.watch(preBookProductsProvider);
    final count = ref.watch(preBookCartCountProvider);
    final total = ref.watch(preBookCartTotalProvider);
    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: BackButton(onPressed: context.goBack),
        title: const Text('Pre-order', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy, fontSize: 18)),
        actions: [
          TextButton(
            onPressed: () => openMyPreBookings(context, ref),
            child: const Text('My pre-orders', style: TextStyle(fontWeight: FontWeight.w800, color: _green)),
          ),
        ],
        // Always in reach while the list scrolls; not shown when there is nothing to search.
        bottom: (async.valueOrNull ?? const []).isEmpty
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(60),
                child: PreBookSearchBox(controller: _search, onChanged: _onSearch, onClear: _clearSearch),
              ),
      ),
      body: async.when(
        loading: () => const LoadingState(),
        error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(preBookProductsProvider)),
        data: (cats) {
          if (cats.isEmpty) {
            return const EmptyState(
              icon: Icons.event_available_outlined,
              title: 'Pre-order is not open right now',
              body: 'Please check back soon. Vegetables and fruits you can order ahead will show up here.',
            );
          }
          _seed(cats);
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(preBookProductsProvider);
              await ref.read(preBookProductsProvider.future);
            },
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: _typed.isNotEmpty ? _results(cats, count) : [
                const SliverToBoxAdapter(child: PreBookPageBanner()),
                SliverToBoxAdapter(child: _Basket()),
                for (final c in cats) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
                    sliver: SliverToBoxAdapter(child: Text(c.name, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.navy))),
                  ),
                  _grid(c.products),
                ],
                SliverToBoxAdapter(child: SizedBox(height: 24 + (count > 0 ? 0 : MediaQuery.paddingOf(context).bottom))),
              ],
            ),
          );
        },
      ),
      bottomNavigationBar: count == 0
          ? null
          : AboveNavBar(
              color: Colors.white,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, -4))]),
                child: ScaleTransition(
                  key: _reviewKey,
                  scale: TweenSequence<double>([
                    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.07).chain(CurveTween(curve: Curves.easeOut)), weight: 40),
                    TweenSequenceItem(tween: Tween(begin: 1.07, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)), weight: 60),
                  ]).animate(_bump),
                  child: FilledButton(
                  onPressed: () {
                    ref.read(cartTabProvider.notifier).state = 1;
                    context.push('/cart');
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text('$count ${count == 1 ? 'item' : 'items'}  •  ₹$total', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Review', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 18),
                    ]),
                  ]),
                ),
                ),
              ),
            ),
    );
  }
}

/// What has been added so far: one round photo per product with its count, in a single row (the full list, with
/// quantities to edit, is on the review page).
class _Basket extends ConsumerWidget {
  const _Basket();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(preBookCartProvider).values.toList();
    if (lines.isEmpty) return const SizedBox(height: 4);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 10),
          child: Row(children: [
            const Icon(Icons.shopping_basket_outlined, size: 19, color: _green),
            const SizedBox(width: 8),
            Text('Added (${lines.length})', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.navy)),
          ]),
        ),
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: lines.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, i) => _BasketBubble(line: lines[i]),
          ),
        ),
      ]),
    );
  }
}

class _BasketBubble extends ConsumerWidget {
  const _BasketBubble({required this.line});
  final PreBookLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(marketplaceProductDetailProvider(line.product.sellerProductId)).valueOrNull;
    final url = d?.thumbnailUrl ?? d?.primaryImage;
    return SizedBox(
      width: 66,
      child: Column(children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: _green, width: 2),
              boxShadow: const [BoxShadow(color: Color(0x1A0F172A), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: ClipOval(child: AppRemoteImage(imageUrl: url, title: line.product.title, fit: BoxFit.cover)),
          ),
          Positioned(
            right: -4,
            top: -4,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(line.quantity),
              tween: Tween(begin: 1.5, end: 1.0),
              duration: const Duration(milliseconds: 360),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Container(
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _green, shape: BoxShape.rectangle, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)),
                child: Text('${line.quantity}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Text(line.product.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
      ]),
    );
  }
}

class _PreBookCard extends ConsumerWidget {
  const _PreBookCard({required this.product, required this.cellW, required this.cellH, required this.onAdded});
  final void Function(BuildContext from, String? imageUrl, String title) onAdded;
  final PreBookProduct product;
  final double cellW;
  final double cellH;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(marketplaceProductDetailProvider(product.sellerProductId));
    final item = detail.valueOrNull?.toServiceItem();
    if (item == null) {
      if (detail.hasError || (!detail.isLoading && detail.valueOrNull == null)) {
        // Product details didn't load: still let the customer book it, as a plain card.
        final qty = ref.watch(preBookCartProvider.select((m) => m[product.sellerProductId]?.quantity ?? 0));
        final c = ref.read(preBookCartProvider.notifier);
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.divider)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(product.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
            if (product.sizeText.isNotEmpty) Text(product.sizeText, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            Text(product.price == null ? '' : '₹${product.price}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            SizedBox(
              height: 30,
              width: double.infinity,
              child: qty == 0
                  ? OutlinedButton(onPressed: () => c.increment(product), style: OutlinedButton.styleFrom(padding: EdgeInsets.zero), child: const Text('ADD'))
                  : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      IconButton(padding: EdgeInsets.zero, onPressed: () => c.decrement(product), icon: const Icon(Icons.remove_circle_outline, size: 20)),
                      Text('$qty', style: const TextStyle(fontWeight: FontWeight.w800)),
                      IconButton(padding: EdgeInsets.zero, onPressed: () => c.increment(product), icon: const Icon(Icons.add_circle_outline, size: 20)),
                    ]),
            ),
          ]),
        );
      }
      return ProductCardSkeleton(width: cellW, height: cellH, borderRadius: 18);
    }
    final cart = ref.read(preBookCartProvider.notifier);
    return ProductCard(
      service: item,
      addOverride: CardAddOverride(
        quantityOf: (r) => r.watch(preBookCartProvider.select((m) => m[product.sellerProductId]?.quantity ?? 0)),
        setQuantity: (r, q) {
          HapticFeedback.selectionClick();
          final before = cart.quantityOf(product.sellerProductId);
          cart.setQuantity(product, q);
          if (q > before) {
            final d = detail.valueOrNull;
            onAdded(context, d?.thumbnailUrl ?? d?.primaryImage, product.title);
          }
        },
      ),
    );
  }
}

/// The page's own search box: it only looks through the pre-order products.
class PreBookSearchBox extends StatelessWidget {
  const PreBookSearchBox({super.key, required this.controller, required this.onChanged, required this.onClear});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
        child: SizedBox(
          height: 46,
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            autocorrect: false, // it "repairs" Tamil words typed in English letters
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.navy),
            decoration: InputDecoration(
              hintText: 'Search pre-order items',
              hintStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: AppColors.textHint),
              filled: true,
              fillColor: _page,
              contentPadding: EdgeInsets.zero,
              prefixIcon: const Icon(Icons.search_rounded, size: 21, color: AppColors.textSecondary),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, v, __) => v.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(tooltip: 'Clear search', onPressed: onClear, icon: const Icon(Icons.close_rounded, size: 19, color: AppColors.textSecondary)),
              ),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD9E2DC))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _green, width: 1.5)),
            ),
          ),
        ),
      );
}

/// Nothing on the pre-order list fits. The item may well be in the shop, so that is one tap away.
class PreBookNoResults extends StatelessWidget {
  const PreBookNoResults({super.key, required this.query, required this.onShopSearch, required this.onShowAll});
  final String query;
  final VoidCallback onShopSearch;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 48, 28, 0),
        child: Column(children: [
          const Icon(Icons.search_off_rounded, size: 44, color: AppColors.textHint),
          const SizedBox(height: 12),
          Text('"$query" is not on the pre-order list', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.navy)),
          const SizedBox(height: 6),
          const Text('It may be available today in Groceries.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: onShopSearch,
            style: FilledButton.styleFrom(backgroundColor: _green, minimumSize: const Size(220, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23))),
            child: const Text('Search in Groceries', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          TextButton(onPressed: onShowAll, child: const Text('Show all pre-order items', style: TextStyle(fontWeight: FontWeight.w700, color: _green))),
        ]),
      );
}
