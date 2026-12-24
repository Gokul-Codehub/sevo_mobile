part of 'grocery_product_detail_screen.dart';

/// A long paragraph clamped to a few lines with "Read more" / "Show less".
class _ExpandableText extends StatefulWidget {
  const _ExpandableText({required this.text, required this.style});
  final String text;
  final TextStyle style;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > 220;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.topCenter,
        child: Text(
          widget.text,
          style: widget.style,
          maxLines: (!long || _open) ? null : 4,
          overflow: (!long || _open) ? TextOverflow.visible : TextOverflow.fade,
        ),
      ),
      if (long)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_open ? 'Show less' : 'Read more',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gpGreen)),
          ),
        ),
    ]);
  }
}

/// "Choose unit" section: every real unit/size of this product (e.g. 500g,
/// 1kg, 5kg) as a selectable card with its own price. Selecting one swaps
/// the page content in place (see [_GroceryProductDetailBodyState]).
class _UnitSelector extends StatelessWidget {
  const _UnitSelector({
    required this.variants,
    required this.selectedId,
    required this.attributeName,
    required this.onSelect,
  });

  final List<MarketplaceProduct> variants;
  final int selectedId;
  final String? attributeName;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE9EEEA)),
      ),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Select ${(attributeName ?? '').isNotEmpty ? attributeName! : 'pack size'}',
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: AppResponsive.scaledHeight(context, 74),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: variants.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final v = variants[i];
              final selected = v.id == selectedId;
              final out = !v.inStock;
              final label = (v.variantLabel?.isNotEmpty ?? false) ? v.variantLabel! : (v.unit ?? v.title);
              return GestureDetector(
                onTap: out ? null : () => onSelect(v.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  constraints: const BoxConstraints(minWidth: 96),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected ? _gpGreen.withValues(alpha: 0.08) : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected ? _gpGreen : AppColors.swatchE3E8F0,
                      width: selected ? 1.6 : 1.1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: out ? AppColors.textHint : AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (out)
                        const Text('Out of stock', style: TextStyle(fontSize: 11, color: AppColors.error, fontWeight: FontWeight.w700))
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('\u20b9${v.sellingPrice}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                            if (v.hasStrikeThroughMrp) ...[
                              const SizedBox(width: 5),
                              Text(
                                '\u20b9${v.mrp}',
                                style: TextStyle(fontSize: 11, color: AppColors.textHint, decoration: TextDecoration.lineThrough),
                              ),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
      ),
    );
  }
}

/// Swipeable product photo carousel with page dots. Falls back to a single
/// image when the vendor sent only one.
class _ProductGallery extends StatefulWidget {
  const _ProductGallery({super.key, required this.urls, required this.product});

  final List<String> urls;
  final ServiceItem product;

  @override
  State<_ProductGallery> createState() => _ProductGalleryState();
}

class _ProductGalleryState extends State<_ProductGallery> {
  final PageController _controller = PageController();
  int _page = 0;
  Timer? _timer;
  // The tapped card's photo flies into the first picture here (and back when leaving).
  final Object? _heroTag = ProductHeroTag.take();

  /// Photos advance on their own every few seconds; a touch restarts the
  /// countdown so a customer swiping isn't fought by the timer.
  static const _interval = Duration(seconds: 4);

  void _startAutoSlide() {
    _timer?.cancel();
    if (widget.urls.length <= 1) return;
    _timer = Timer.periodic(_interval, (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_page + 1) % widget.urls.length;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _startAutoSlide();
  }

  @override
  void didUpdateWidget(covariant _ProductGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.urls.length != widget.urls.length) {
      if (_page >= widget.urls.length) _page = 0;
      _startAutoSlide();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Widget _image(String? url, {bool first = false}) {
    final p = widget.product;
    final img = _plainImage(url, p);
    final tag = _heroTag;
    return first && tag != null ? Hero(tag: tag, child: img) : img;
  }

  Widget _plainImage(String? url, ServiceItem p) {
    // The whole pack stays visible (contain) with breathing room around it, like quick-commerce product pages.
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 64, 28, 46),
      child: AppRemoteImage(
        imageUrl: url,
        rawPath: url,
        title: p.title,
        categoryName: p.categoryName,
        slug: p.slug,
        semanticIcon: ImageUrlHelper.mapCategoryIcon(p.categoryName, p.slug),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.contain,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    if (urls.length <= 1) return _image(urls.isEmpty ? null : urls.first, first: true);
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: (_) => _startAutoSlide(),
          child: PageView.builder(
            controller: _controller,
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => _image(urls[i], first: i == 0),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 34,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(urls.length, (i) {
              final active = i == _page;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active ? _gpGreen : Colors.black26,
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

/// Section title with a short green accent bar.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 4, height: 18, decoration: BoxDecoration(color: _gpGreen, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 10),
        Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
      ]);
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}

class _SimilarProductsGrid extends StatelessWidget {
  const _SimilarProductsGrid({required this.relatedAsync, required this.currentId});

  final AsyncValue<List<ServiceItem>> relatedAsync;
  final int currentId;

  @override
  Widget build(BuildContext context) {
    return relatedAsync.when(
      loading: () => const SizedBox(
        height: 220,
        child: Row(children: [Expanded(child: ShimmerCard(height: 220)), SizedBox(width: 12), Expanded(child: ShimmerCard(height: 220))]),
      ),
      error: (_, __) => const SizedBox.shrink(),
      data: (items) {
        final others = items.where((i) => i.id != currentId).toList();
        if (others.isEmpty) return const SizedBox.shrink();

        // Fixed 2026-09-28 per reported "BOTTOM OVERFLOWED BY N PIXELS"
        // error: this used to be a GridView with a fixed childAspectRatio,
        // which forces every cell to the same height regardless of
        // ProductCard's own real (variable) content height — ProductCard is
        // deliberately built with no forced height of its own (see its doc
        // comment), so a fixed-ratio cell that's shorter than a given
        // card's actual content overflows. Same class of bug already fixed
        // the same way on CategoryDetailScreen's and SellerHubGroceries-
        // Screen's grocery grids: plain Rows let each row's height adapt to
        // its tallest card instead of forcing one.
        final rows = <Widget>[];
        for (var i = 0; i < others.length; i += 2) {
          final hasSecond = i + 1 < others.length;
          rows.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: ProductCard(service: others[i])),
                  const SizedBox(width: 12),
                  Expanded(
                    child: hasSecond ? ProductCard(service: others[i + 1]) : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }
}

/// Floating white circle button used over the hero photo (back / cart) and in
/// the bottom bar. [badge] > 0 shows a small count bubble.
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.badge = 0,
    this.size = 42,
    this.bordered = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final int badge;
  final double size;
  final bool bordered;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: bordered ? Border.all(color: AppColors.swatchE3E8F0, width: 1.2) : null,
                  boxShadow: bordered
                      ? null
                      : [BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 3))],
                ),
                child: Icon(icon, size: size * 0.5, color: _gpGreen),
              ),
              if (badge > 0)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _gpGreen,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "20% OFF" ribbon that sits on the photo's lower-left edge, just above the
/// white sheet.
class _DiscountTag extends StatelessWidget {
  const _DiscountTag({required this.percent});

  final Object percent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 22, 8),
      decoration: const BoxDecoration(
        // Home page's golden yellow → amber orange.
        gradient: LinearGradient(colors: [_gpOfferYellow, _gpOfferOrange]),
        borderRadius: BorderRadius.only(topRight: Radius.circular(22), bottomRight: Radius.circular(22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: const BoxDecoration(color: AppColors.gray800, shape: BoxShape.circle),
            child: const Icon(Icons.percent_rounded, size: 14, color: _gpOfferYellow),
          ),
          const SizedBox(width: 8),
          Text(
            '$percent% OFF',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.gray800),
          ),
        ],
      ),
    );
  }
}

/// "★ 4.8 (120)" — top-right of the title row.
class _RatingBadge extends StatelessWidget {
  const _RatingBadge({required this.rating, required this.reviewCount});

  final double rating;
  final int reviewCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: _gpGreen, borderRadius: BorderRadius.circular(6)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  rating.toStringAsFixed(1),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.star_rounded, size: 13, color: Colors.white),
              ],
            ),
          ),
          if (reviewCount > 0) ...[
            const SizedBox(height: 3),
            Text('$reviewCount ratings', style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

/// Soft rounded stat strip (value over label, thin dividers between cells).
class _StatStrip extends StatelessWidget {
  const _StatStrip({required this.cells});

  final List<({String value, String label})> cells;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(color: _gpCream, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) Container(width: 1, height: 30, color: AppColors.swatchE3E8F0),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      cells[i].value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _gpGreen),
                    ),
                    const SizedBox(height: 3),
                    Text(cells[i].label, style: const TextStyle(fontSize: 11.5, color: _gpGrey)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bottom action bar — cart shortcut + Add to Cart, or (once in the cart) a
/// quantity stepper + Go to Cart. Same cartProvider calls as before.
class _BottomActions extends ConsumerWidget {
  const _BottomActions({required this.product, required this.quantityInCart, required this.cartCount});

  final ServiceItem product;
  final int quantityInCart;
  final int cartCount;

  static const double _h = 54;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!product.inStock) debugPrint('[PreBook] product page: item id=${product.id} (seller id ${product.id - kMarketplaceCartIdOffset})');
    if (!product.inStock && product.id >= kMarketplaceCartIdOffset && ref.watch(isPreBookableProvider(product.id - kMarketplaceCartIdOffset))) {
      final sellerId = product.id - kMarketplaceCartIdOffset;
      final preBook = FilledButton.icon(
        onPressed: () => context.push('/prebooking?product=$sellerId'),
        icon: const Icon(Icons.event_available_rounded, size: 19),
        label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Pre-order', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF157038),
          foregroundColor: Colors.white,
          minimumSize: Size.fromHeight(_h),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_h / 2)),
        ),
      );
      // Both choices side by side: wait for it to come back, or book it ahead.
      if (!NotifyMeButton.supports(product)) return preBook;
      return Row(children: [
        Expanded(child: NotifyMeButton(product: product, height: _h, compact: true)),
        const SizedBox(width: 10),
        Expanded(child: preBook),
      ]);
    }
    if (!product.inStock && NotifyMeButton.supports(product)) return NotifyMeButton(product: product, height: _h);
    if (!product.inStock) {
      return Container(
        height: _h,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.swatchEDF0F5, borderRadius: BorderRadius.circular(_h / 2)),
        child: const Text(
          'Out of Stock',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textHint),
        ),
      );
    }

    final ctaShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(_h / 2));

    if (quantityInCart == 0) {
      return Row(
        children: [
          _RoundIconButton(
            icon: Icons.shopping_bag_outlined,
            tooltip: 'Cart',
            badge: cartCount,
            size: _h,
            bordered: true,
            onTap: () => context.push('/cart'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: () {
                ref.read(cartProvider.notifier).addService(product);
                AppToast.addedToCart(context, product.title, imageUrl: product.imageUrl);
              },
              style: FilledButton.styleFrom(
                backgroundColor: _gpGreen,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, _h),
                shape: ctaShape,
              ),
              child: Text(
                'Add to Cart  •  ₹${product.effectivePrice}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      );
    }

    final atMax = quantityInCart >= product.maxQuantity;
    return Row(
      children: [
        Container(
          height: _h,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: const Color(0xFFE6F2EA), borderRadius: BorderRadius.circular(_h / 2)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepButton(
                icon: Icons.remove_rounded,
                filled: false,
                onTap: () => ref.read(cartProvider.notifier).updateQuantity(product.id, quantityInCart - 1),
              ),
              SizedBox(
                width: 36,
                child: Text(
                  '$quantityInCart',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _gpGreen),
                ),
              ),
              _StepButton(
                icon: Icons.add_rounded,
                filled: true,
                dimmed: atMax,
                onTap: atMax
                    ? () => AppToast.show(context, 'Only ${product.maxQuantity} in stock', type: AppToastType.error)
                    : () {
                        ref.read(cartProvider.notifier).updateQuantity(product.id, quantityInCart + 1);
                        AppToast.addedToCart(context, product.title, imageUrl: product.imageUrl);
                      },
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            onPressed: () => context.openTab('/cart'),
            icon: const Icon(Icons.shopping_bag_outlined, size: 20),
            label: const Text('Go to Cart', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(
              backgroundColor: _gpGreen,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, _h),
              shape: ctaShape,
            ),
          ),
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.filled, required this.onTap, this.dimmed = false});

  final IconData icon;
  final bool filled;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: filled ? (dimmed ? _gpGreen.withValues(alpha: 0.4) : _gpGreen) : Colors.white,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: filled ? Colors.white : _gpGreen),
      ),
    );
  }
}

/// "Recipes & Meal Ideas" strip on a product page: curated recipes that use
/// this product. Tapping one opens the recipe page, where every ingredient
/// can be added to the cart.
class _RecipesRail extends StatelessWidget {
  const _RecipesRail({required this.productTitle, required this.recipes});

  final String productTitle;
  final List<RecipeSummary> recipes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.restaurant_menu_rounded, size: 19, color: _gpGreen),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Recipes & Meal Ideas',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: AppColors.surfaceVariant, borderRadius: BorderRadius.circular(20)),
              child: Text(
                '${recipes.length} ${recipes.length == 1 ? 'recipe' : 'recipes'}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _gpGrey),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Cook something delicious with fresh $productTitle',
          style: const TextStyle(fontSize: 12.5, color: _gpGrey, height: 1.35),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: AppResponsive.scaledHeight(context, 218),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: recipes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _RecipeCard(recipe: recipes[i]),
          ),
        ),
      ],
    );
  }
}

class _RecipeCard extends StatelessWidget {
  const _RecipeCard({required this.recipe});

  final RecipeSummary recipe;

  @override
  Widget build(BuildContext context) {
    final dietColor = switch (recipe.diet) {
      RecipeDiet.veg => AppColors.emerald600,
      RecipeDiet.nonVeg => AppColors.swatchE11D48,
      RecipeDiet.egg => AppColors.amber700,
    };
    return GestureDetector(
      onTap: () => context.push('/recipes/${Uri.encodeComponent(recipe.key)}'),
      child: Container(
        width: 168,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 112,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: AppColors.surfaceVariant,
                    child: AppRemoteImage(imageUrl: recipe.coverImage, title: recipe.title, fit: BoxFit.cover),
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: dietColor, width: 1.4),
                      ),
                      child: Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: dietColor, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                  ),
                  if (recipe.cookTimeMinutes > 0)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.schedule_rounded, size: 11, color: Colors.white),
                            const SizedBox(width: 3),
                            Text(
                              '${recipe.cookTimeMinutes} mins',
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.25, color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 3),
                    if (recipe.kcal > 0)
                      Text(
                        '${recipe.kcal} kcal',
                        style: const TextStyle(fontSize: 11, color: _gpGrey, fontWeight: FontWeight.w600),
                      ),
                    const Spacer(),
                    const Row(
                      children: [
                        Text('View Recipe', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _gpGreen)),
                        SizedBox(width: 2),
                        Icon(Icons.chevron_right_rounded, size: 16, color: _gpGreen),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// The short "About this item" card on the product page: a two-line preview and a secondary "See details" button. The
/// full text (highlights, nutrition, storage, seller...) opens in [_showAboutSheet], so the page itself stays short and
/// the products below it come into view sooner.
class _AboutItemTeaser extends StatelessWidget {
  const _AboutItemTeaser({required this.text, required this.onSeeDetails});

  final String text;
  final VoidCallback onSeeDetails;

  /// The first free-form sentence(s) of the description: lines that are not a "Label:" heading.
  String get _preview {
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
    for (final l in lines) {
      if (!l.endsWith(':') && l.length > 12) return l;
    }
    return lines.isEmpty ? '' : lines.first;
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7FAF8),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE6EEE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeading('About this item'),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onSeeDetails,
              icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
              label: const Text('See details', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              style: OutlinedButton.styleFrom(
                foregroundColor: _gpGreen,
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFCFDCD4)),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet with everything about the item - the same look as the delivery-location pop-up: white, rounded top,
/// grab handle, the page dimmed behind it.
Future<void> _showAboutSheet(BuildContext context, ServiceItem product, String text, List<String> gallery) {
  final thumb = gallery.isNotEmpty ? gallery.first : product.imageUrl;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x99000000),
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, controller) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD4D8D6), borderRadius: BorderRadius.circular(2))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  if ((thumb ?? '').isNotEmpty)
                    Container(
                      width: 52,
                      height: 52,
                      margin: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(color: _gpHero, borderRadius: BorderRadius.circular(12)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AppRemoteImage(imageUrl: thumb, rawPath: thumb, title: product.title, width: 52, height: 52, fit: BoxFit.contain),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('About this item', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gpGreen)),
                        const SizedBox(height: 2),
                        Text(
                          product.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary, height: 1.2),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: Color(0xFFEEF1EF)),
            Expanded(
              child: SingleChildScrollView(
                controller: controller,
                padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.of(context).padding.bottom),
                child: _ProductAboutSection(text: text, showHeading: false),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
