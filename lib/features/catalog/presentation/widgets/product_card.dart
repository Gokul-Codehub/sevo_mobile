import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'product_image_slider.dart';

import 'product_variant_sheet.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../booking/domain/cart_notifier.dart';
import '../../../booking/domain/marketplace_cart.dart' show sellerProductIdOf;
import '../../../booking/presentation/screens/cart_host_screen.dart' show cartTabProvider;
import '../../../prebooking/data/prebooking_repository.dart' show preBookProductProvider;
import '../../../prebooking/domain/prebooking_cart.dart';
import '../../../../shared/widgets/cart_fly.dart' show flyToCart;
import '../../domain/catalog_models.dart';
import '../../../../shared/widgets/motion.dart';

/// Lets a tapped product card's photo grow into the product page and shrink back on return. Each card on screen
/// has its own tag (the same product can appear in several rails), and the page it opens picks it up once.
class ProductHeroTag {
  ProductHeroTag._();
  static Object? pending;
  static Object? take() {
    final t = pending;
    pending = null;
    return t;
  }
}


/// Amazon/Flipkart-style product tile: the image dominates the top of the
/// card, with a compact name/price/rating block underneath. Used for
/// Home's horizontal "Essential Picks" / "Recommended Services" strips and
/// for the grocery category's 2-column grid — everywhere a denser,
/// image-forward tile fits better than the full-detail [ServiceCard] used
/// in the scheduled-service list view.
///
/// Deliberately sized with no forced/tight height anywhere in its own
/// layout (mainAxisSize.min throughout, no Expanded) so it never overflows
/// regardless of how it's hosted by the caller — the caller only needs to
/// give it a width.
/// Optional look for the grocery card (used by Home Studio's Cut-out Panel).
/// Null = the standard look, so every other screen is unchanged.
class ProductCardStyle {
  const ProductCardStyle({
    this.radius = 18,
    this.fillColor = Colors.white,
    this.borderColor,
    this.borderWidth = 1,
    this.shadow = true,
  });

  final double radius;
  final Color fillColor;
  final Color? borderColor;
  final double borderWidth;
  final bool shadow;
}

/// Lets a screen reuse [ProductCard] with its own basket (Pre Booking): the card keeps its look, and the Add notch
/// reads/writes this instead of the normal cart. A card given this is also always "available" (pre-booking is for
/// items that are out of stock today).
class CardAddOverride {
  const CardAddOverride({required this.quantityOf, required this.setQuantity, this.preOrder = false});

  /// Draws the button as "Pre-order" (its own colour) instead of "Add".
  final bool preOrder;
  final int Function(WidgetRef ref) quantityOf;
  final void Function(WidgetRef ref, int quantity) setQuantity;
}

/// For a sold-out product that the admin put on the Pre Booking list: the control behind its "Pre-order" button, which
/// fills the Pre-book basket. Null for anything in stock or not on that list (the card then stays "OUT OF STOCK").
CardAddOverride? _preOrderControl(BuildContext context, WidgetRef ref, ServiceItem service) {
  if (service.inStock) return null;
  final sellerId = sellerProductIdOf(service);
  if (sellerId == null) return null;
  final product = ref.watch(preBookProductProvider(sellerId));
  if (product == null) return null;
  return CardAddOverride(
    preOrder: true,
    quantityOf: (r) => r.watch(preBookCartProvider.select((m) => m[sellerId]?.quantity ?? 0)),
    setQuantity: (r, quantity) {
      final basket = r.read(preBookCartProvider.notifier);
      final before = basket.quantityOf(sellerId);
      basket.setQuantity(product, quantity);
      if (quantity <= before) return;
      flyToCart(context, imageUrl: service.imageUrl, title: service.title);
      if (before > 0) return;
      // Read now: the card may be gone by the time the customer taps "View".
      final tab = r.read(cartTabProvider.notifier);
      final router = GoRouter.maybeOf(context);
      // The Pre Booking price is set by the admin and can differ from the price on the card, so say it here.
      final price = product.price == null ? '' : ' at ₹${product.price}';
      AppToast.show(
        context,
        '${service.title} added to Pre-order$price. Pick a delivery day in your cart.',
        actionLabel: router == null ? null : 'View',
        onAction: router == null
            ? null
            : () {
                tab.state = 1;
                router.push('/cart');
              },
      );
    },
  );
}

class ProductCard extends ConsumerWidget {
  const ProductCard({
    super.key,
    required this.service,
    this.onTap,
    this.showImage = true,
    this.showPrice = true,
    this.showDiscount = true,
    this.showAddButton = true,
    this.style,
    this.addOverride,
  });

  final CardAddOverride? addOverride;
  final ProductCardStyle? style;
  final ServiceItem service;
  final VoidCallback? onTap;

  // Added 2026-10-05 for the Grocery Home Section Builder's per-layout
  // "Display" checkboxes (Horizontal Carousel / Grid 3 / Grid 2 in
  // grocery_section_layouts.dart) — every existing call site of this widget
  // (category browse, search, seller-hub grids, product-detail "similar
  // products") constructs it with none of these, so they all default to
  // `true` and render byte-for-byte as before. Only the grocery-styled
  // branch ([_buildGroceryCard]) reads them; the non-grocery/service branch
  // is never reached from a grocery section (ServiceItem.flowType is forced
  // to grocery there) so it's left exactly as it was.
  final bool showImage;
  final bool showPrice;
  final bool showDiscount;
  final bool showAddButton;

  // Reserved height of the grocery card's title block (2 lines @ fontSize
  // 11.5, height 1.2 ≈ 27.6, rounded up) -- see the SizedBox wrapping the
  // Title Text in [_groceryCardBody] below. Kept as one named constant so
  // it can only ever be defined in the one place that also defines the
  // Text style it has to match, rather than as a second number in
  // [groceryCardHeight] that could silently drift from it.
  static const double _titleBlockHeight = 28.0;
  static const double _notchW = 60.0;
  static const double _notchH = 32.0;

  /// Whether the pack selector fits on the Add-notch row (needs ~84px of pill).
  static bool _packInline(double cardWidth) => cardWidth - 16 - (_notchW - 4) >= 84;

  /// Pack text for the selector row; a bare unit ("kg") reads as "1 kg"; no size entered reads "Standard Pack".
  static String _packLabel(ServiceItem s) {
    final u = s.displayUnit.trim();
    if (u.isEmpty || u.toLowerCase() == 'standard pack') return 'Standard Pack';
    return RegExp(r'\d').hasMatch(u) ? u : '1 $u';
  }

  // Added 2026-10-05, fixing the grocery-row sizing bug described above the
  // Title SizedBox in [_groceryCardBody]. This is the SINGLE SOURCE OF
  // TRUTH for how tall a grocery [ProductCard] renders, given only the
  // content toggles that actually change its height -- never a specific
  // product's own data, since [_groceryCardBody]'s title block is now a
  // fixed [_titleBlockHeight] regardless of 1-line vs 2-line names. Any
  // caller that needs to give this card's horizontal/vertical container a
  // height (_ProductCarouselRow in grocery_section_layouts.dart) MUST
  // compute it from here rather than hardcoding its own guess -- that
  // exact drift (one guessed `height: 308` constant reused for every
  // section regardless of its actual showImage/showPrice/showAddButton
  // combination) is what produced both the empty-space-below-card bug and
  // the "BOTTOM OVERFLOWED" render error this fixed. The padding/row/
  // SizedBox figures below are transcribed directly from
  // [_groceryCardBody]'s own tree (fromLTRB(6,4,6,6), the 3px/2px/2px
  // inter-row SizedBoxes, the price row's ~19px text+baseline height, the
  // unit-badge/ADD row's ~26px tallest state) plus an 8px safety margin for
  // ordinary platform font-metric variance -- if that tree changes, this
  // must change with it.
  static double groceryCardHeight({
    required double cardWidth,
    bool showImage = true,
    bool showPrice = true,
    bool showAddButton = true,
  }) {
    double h = 0;
    // Inset rounded photo: 6px padding left/right/top around a square image.
    if (showImage) h += cardWidth - 12 + 6;
    h += 6 + 6; // Padding.fromLTRB(8, 6, 8, 6) -- top + bottom
    h += _titleBlockHeight + 3; // reserved title block + gap
    if (showPrice) h += 19 + 3; // price row + gap
    if (!showImage && showAddButton) h += 28; // ADD has no photo to sit on
    h += 28.0; // selector band beside the Add notch
    h += 8.0; // safety margin for platform font-metric variance
    return h;
  }

  // Fixed 2026-08-27: guards against a ServiceItem whose slug came back
  // empty (e.g. one built from a booking's own echoed item JSON, which
  // often omits slug entirely, unlike the full catalog payload) — pushing
  // '/services/' with nothing after it doesn't match the '/services/:slug'
  // route and falls through to go_router's "Page Not Found" screen.
  // ServiceDetailScreen renders straight from the ServiceItem passed as
  // `extra` when one is provided, so the URL segment itself just needs to
  // be non-empty for the route to match at all.
  String get _safeSlug =>
      service.slug.isNotEmpty ? service.slug : 'svc-${service.id}';

  // Fixed 2026-10-07 ("in at device one... looking perfect but in at device
  // two there appearing the overflow by certain pixel issue... in future
  // this kind of bug should not arise even in different sized screen
  // devices"): every fixed-pixel height budget in this file (groceryCardHeight,
  // _titleBlockHeight, the image AspectRatios) was computed assuming the
  // platform's default text scale (1.0x). A second device with a larger
  // system font-size/accessibility setting renders the SAME text taller at
  // the SAME declared fontSize, which silently busts those budgets by a few
  // pixels — exactly the "BOTTOM OVERFLOWED BY N PIXELS" banners reported,
  // and exactly why it only showed up on one of the two devices even though
  // the code and screen size were identical. Dense catalog-card grids like
  // this one (fixed image aspect ratios, hard-coded title/price row heights)
  // cannot reflow sensibly at arbitrary text scale anyway, so — matching the
  // standard pattern other catalog apps use for the same reason — every
  // render of this card locks its own text scale to exactly 1.0 regardless
  // of the device's accessibility font-size setting. This never touches
  // body text, forms or any other screen's accessibility scaling — only the
  // text inside this one pixel-budgeted card.
  Widget _lockTextScale(BuildContext context, Widget child) {
    return MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: const TextScaler.linear(1.0)),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGrocery = service.flowType == CatalogFlowType.grocery;
    final cartItems = ref.watch(cartProvider);
    final inCartItem = cartItems
        .where((i) => i.service.id == service.id)
        .firstOrNull;
    final quantityInCart = inCartItem?.quantity ?? 0;
    final accent = isGrocery ? AppColors.groceryGreen : AppColors.serviceBlue;

    if (isGrocery) {
      return _lockTextScale(
        context,
        _buildGroceryCard(context, ref, quantityInCart, accent),
      );
    }

    final card = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0x0C0F172A),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: const Color(0x04000000),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.2,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(6),
                  child: ProductImageSlider(
                    service: service,
                    fit: BoxFit.contain,
                  ),
                ),
                if (service.rating > 0)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 12,
                          color: AppColors.star,
                        ),
                        const SizedBox(width: 2.5),
                        Text(
                          service.rating.toStringAsFixed(1),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (service.hasDiscount)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        // Mode colour (green on grocery screens).
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: [
                          BoxShadow(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: const Text(
                        'OFFER',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                if (!service.inStock && addOverride == null)
                  Container(
                    color: Colors.black.withValues(alpha: 0.45),
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'OUT OF STOCK',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppColors.error,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  service.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (service.hasDiscount) ...[
                            Text(
                              '₹${service.price}',
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.textHint,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            const SizedBox(height: 1),
                          ],
                          Text(
                            '₹${service.effectivePrice}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: AppColors.navy,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.25),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Book',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 8,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return _lockTextScale(
      context,
      GestureDetector(
        onTap:
            onTap ?? () => context.push('/services/$_safeSlug', extra: service),
        child: card,
      ),
    );
  }

  Widget _buildGroceryCard(
    BuildContext context,
    WidgetRef ref,
    int quantityInCart,
    Color accent,
  ) {
    // Fixed 2026-09-28 per explicit request ("for every products in
    // groceries, vegetables and fruits if user clicks open the product
    // page... as like amazon and flipkart") and then corrected the same day
    // per explicit feedback with a reference screenshot ("you have added
    // the service listing which is 'What's included','how it works' instead
    // ... makeseperate page as like the uploaded image"): this grocery-
    // styled branch now pushes to GroceryProductDetailScreen
    // (`/products/:slug`), a dedicated page with NO service-only sections
    // (no "What's Included" / "How It Works") — NOT ServiceDetailScreen,
    // which is correct only for scheduled services (see the non-grocery
    // branch above, which still pushes to `/services/:slug`). The ADD /
    // quantity-stepper buttons inside this card have their own InkWell and
    // consume their own taps first, so wrapping the whole card doesn't
    // interfere with them.
    return GestureDetector(
      onTap: onTap ??
          () {
            ProductHeroTag.pending = _heroTag(context);
            context.push('/products/$_safeSlug', extra: service);
          },
      child: PressScale(child: _groceryCardBody(quantityInCart, accent, context, ref)),
    );
  }

  Object _heroTag(BuildContext context) => 'phero-${service.id}-${identityHashCode(context)}';

  Widget _groceryCardBody(
    int quantityInCart,
    Color accent,
    BuildContext context,
    WidgetRef ref,
  ) {
    // The reference design cuts a notch out of the card's bottom-right
    // corner and seats the Add button in it (with a soft white ring).
    // A sold-out card gets a "Pre-order" button in the same place when the product can be pre-booked.
    final control = addOverride ?? (showAddButton ? _preOrderControl(context, ref, service) : null);
    final notch = showAddButton && showImage && (service.inStock || control != null);
    final nW = notch ? _notchW : 0.0;
    // Align first: grids hand the card a tight cell height that is a little
    // taller than its content, which left the notch button (anchored to the
    // Stack's bottom) hanging below the card. Loosening the height makes the
    // Stack exactly as tall as the card, so the button always sits in the notch.
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1.0,
      child: Stack(
      clipBehavior: Clip.none,
      children: [
        CustomPaint(
          painter: _NotchedCardPainter(notch: notch, style: style),
          child: ClipPath(
            clipper: _NotchedCardClipper(notch: notch, radius: style?.radius ?? 18.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Produce Image -- hidden entirely (not just blanked) when
                // showImage is false, so a text-only grocery card doesn't carry a
                // tall empty square above it.
                if (showImage)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: AspectRatio(
                        aspectRatio: 1.0,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              color: AppColors.background,
                              child: Hero(
                                tag: _heroTag(context),
                                child: ProductImageSlider(
                                  service: service,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            // "% OFF" corner badge: every grocery card shows the real discount (only when the MRP is
                            // genuinely higher), so the home rails match the listing and deal cards.
                            if (showDiscount && service.discountPercent != null)
                              Positioned(
                                left: 0,
                                top: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: const BoxDecoration(
                                    color: AppColors.error,
                                    borderRadius: BorderRadius.only(
                                      topRight: Radius.circular(8),
                                      bottomRight: Radius.circular(8),
                                    ),
                                  ),
                                  child: Text(
                                    '${service.discountPercent}% OFF',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            if (service.isPopular)
                              Positioned(
                                left: 6,
                                top: (showDiscount && service.discountPercent != null) ? 30 : 6,
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    5,
                                    2,
                                    7,
                                    2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.groceryGreen,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.eco_rounded,
                                        size: 10,
                                        color: Colors.white,
                                      ),
                                      SizedBox(width: 2),
                                      Text(
                                        'Popular',
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (!service.inStock && addOverride == null)
                              Container(
                                color: Colors.black.withValues(alpha: 0.45),
                                alignment: Alignment.center,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  // Scales down instead of wrapping on the narrow 3-column cards.
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text(
                                          'OUT OF STOCK',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.error,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                        if (control?.preOrder ?? false)
                                          const Text(
                                            'Pre-order it for later',
                                            style: TextStyle(
                                              fontSize: 9,
                                              height: 1.35,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF9A3412),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title -- reserved to a FIXED height for exactly 2 lines
                      // regardless of whether this particular product's name
                      // actually wraps to 1 line or 2. Fixed 2026-10-05: when this
                      // card sat in a horizontal row (_ProductCarouselRow in
                      // grocery_section_layouts.dart) whose outer box used one
                      // hardcoded height for every section, a short 1-line title
                      // left visible empty space below the card, while a longer
                      // 2-line title in another section pushed the card's real
                      // content past that same hardcoded height and produced a
                      // "BOTTOM OVERFLOWED" render error. Making this card's own
                      // height a pure function of its three content toggles (see
                      // [groceryCardHeight] below) — never of a specific product's
                      // title length — is what makes that computed height
                      // trustworthy for every item in the row, not just whichever
                      // one happened to be checked by eye.
                      SizedBox(
                        height: _titleBlockHeight,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            service.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      // Price: bold dark green with the struck-through MRP.
                      if (showPrice || (showAddButton && !showImage))
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (showPrice)
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      '₹${service.effectivePrice}',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.groceryGreenDark,
                                      ),
                                    ),
                                    // The strike-through MRP has its own showDiscount
                                    // flag so an admin can keep the price visible while
                                    // hiding "was ₹X"; [ServiceItem.hasDiscount] still
                                    // decides whether a discount exists at all.
                                    if (service.hasDiscount &&
                                        showDiscount) ...[
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          '₹${service.price}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: AppColors.textHint,
                                            decoration:
                                                TextDecoration.lineThrough,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            else
                              const Spacer(),
                            if (showAddButton && !showImage) ...[
                              const SizedBox(width: 4),
                              _buildGroceryAction(
                                context,
                                ref,
                                quantityInCart,
                                accent,
                              ),
                            ],
                          ],
                        ),
                      const SizedBox(height: 3),
                      // Pack / quantity selector, always on the Add-notch row. On
                      // narrow cards (3-column) it shrinks to a compact pill: tight
                      // label, small chevron.
                      LayoutBuilder(
                        builder: (context, box) {
                          final compact = !ProductCard._packInline(box.maxWidth + 16);
                          final lowStock =
                              service.maxQuantity <= 5 && service.inStock;
                          final pill = GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: service.hasVariantOptions
                                    ? () => showProductVariantSheet(
                                        context,
                                        service,
                                      )
                                    : null,
                                child: Container(
                                  width: double.infinity,
                                  height: 28,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 2 : 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: service.hasVariantOptions
                                        ? const Color(0xFFFFF4E0)
                                        : AppColors.surfaceVariant,
                                    borderRadius: BorderRadius.circular(10),
                                    border: service.hasVariantOptions
                                        ? Border.all(
                                            color: const Color(0xFFF59E0B),
                                            width: 1.2,
                                          )
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          (compact
                                              ? _packLabel(service).replaceAll(' ', '')
                                              : _packLabel(service)) +
                                              (!compact && service.hasVariantOptions
                                                  ? ' · ${service.variantOptions.length} sizes'
                                                  : (!compact && lowStock
                                                      ? ' · ${service.maxQuantity} left'
                                                      : '')),
                                          maxLines: 1,
                                          overflow: TextOverflow.clip,
                                          softWrap: false,
                                          style: TextStyle(
                                            fontSize: compact ? 9.5 : 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: service.hasVariantOptions
                                                ? const Color(0xFFB45309)
                                                : const Color(0xFF334155),
                                          ),
                                        ),
                                      ),
                                      if (service.hasVariantOptions)
                                        Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: compact ? 12 : 18,
                                          color: const Color(0xFFD97706),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                          return Padding(
                            padding: EdgeInsets.only(right: nW > 0 ? nW - 4 : 0),
                            child: pill,
                          );
                        },
                      ),
                      // Recipe badge removed 2026-09-30 per explicit request: the
                      // Recipe feature isn't implemented yet (planned for phase 2,
                      // after launch) — this card no longer advertises a
                      // recipe count that doesn't lead anywhere.
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (notch)
          Positioned(
            right: 0,
            bottom: 0,
            width: _notchW,
            height: _notchH,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: _NotchAddButton(service: service, control: control),
            ),
          ),
      ],
    ),
    );
  }

  Widget _buildGroceryAction(
    BuildContext context,
    WidgetRef ref,
    int quantityInCart,
    Color accent,
  ) {
    // Extracted 2026-10-05 into the public [QuickAddControl] widget below so
    // the new Grocery Home Section layouts (Compact List, Quick Add List)
    // can reuse the exact same add/increment/decrement cart logic instead
    // of a second, parallel implementation — see QuickAddControl's doc
    // comment.
    return QuickAddControl(service: service);
  }
}

/// The add/stepper control grocery [ProductCard]s have always used —
/// pulled out unchanged on 2026-10-05 so the Grocery Home Section Builder's
/// Compact List and Quick Add List layouts (grocery_section_layouts.dart)
/// share this exact cart logic rather than reimplementing it. Behavior is
/// byte-for-byte what [ProductCard] already did: "ADD" when nothing is in
/// the cart, a stepper once something is, "OUT" when out of stock, and a
/// toast when the per-item max quantity is hit. This is also why every
/// grocery layout — card, row, or quick-add list — ends up hitting the
/// exact same [cartProvider], never a second cart implementation.
class QuickAddControl extends ConsumerWidget {
  const QuickAddControl({super.key, required this.service});

  final ServiceItem service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cartItems = ref.watch(cartProvider);
    final quantityInCart =
        cartItems
            .where((i) => i.service.id == service.id)
            .firstOrNull
            ?.quantity ??
        0;

    if (!service.inStock) {
      final preOrder = _preOrderControl(context, ref, service);
      if (preOrder != null) return _NotchAddButton(service: service, control: preOrder);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(18),
        ),
        child: const Text(
          'OUT',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textHint,
          ),
        ),
      );
    }

    // The app-wide Add button: dark-green gradient pill with a cart icon, and
    // the same-styled stepper once the item is in the cart.
    if (quantityInCart == 0) {
      return PressScale(
        scale: 0.92,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            ref.read(cartProvider.notifier).addService(service);
            AppToast.addedToCart(context, service.title, imageUrl: service.imageUrl);
          },
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              gradient: _addGradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33145F2F),
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shopping_cart_outlined, size: 14, color: Colors.white),
                SizedBox(width: 4),
                Text(
                  'Add',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final atMax = quantityInCart >= service.maxQuantity;
    return BounceOnChange(
      value: quantityInCart,
      child: Container(
      height: 28,
      decoration: BoxDecoration(
        gradient: _addGradient,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => ref
                .read(cartProvider.notifier)
                .updateQuantity(service.id, quantityInCart - 1),
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(18),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              child: Icon(Icons.remove, size: 14, color: Colors.white),
            ),
          ),
          Text(
            '$quantityInCart',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 11.5,
            ),
          ),
          InkWell(
            onTap: atMax
                ? () => AppToast.show(
                    context,
                    'Only ${service.maxQuantity} in stock',
                    type: AppToastType.error,
                  )
                : () {
                    ref
                        .read(cartProvider.notifier)
                        .updateQuantity(service.id, quantityInCart + 1);
                    AppToast.addedToCart(context, service.title, imageUrl: service.imageUrl);
                  },
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              child: Icon(
                Icons.add,
                size: 14,
                color: atMax ? Colors.white54 : Colors.white,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

const _addGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF2FA354), Color(0xFF14612F)],
);

/// "Pre-order" (sold out today, booked for a later day) has its own colour so it is never mistaken for "Add".
const _preOrderGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFC2570C), Color(0xFF9A3412)],
);

Path _notchedCardPath(Size s, bool notch, [double radius = 18.0]) {
  final r = radius.clamp(0.0, s.shortestSide / 2).toDouble();
  const rn = 14.0;
  final w = s.width, h = s.height;
  const nw = ProductCard._notchW, nh = ProductCard._notchH;
  final p = Path()..moveTo(r, 0);
  p.lineTo(w - r, 0);
  p.arcToPoint(Offset(w, r), radius: Radius.circular(r));
  if (notch) {
    p.lineTo(w, h - nh - rn);
    p.arcToPoint(Offset(w - rn, h - nh), radius: const Radius.circular(rn));
    p.lineTo(w - nw + rn, h - nh);
    p.arcToPoint(
      Offset(w - nw, h - nh + rn),
      radius: const Radius.circular(rn),
      clockwise: false,
    );
    p.lineTo(w - nw, h - r);
    p.arcToPoint(Offset(w - nw - r, h), radius: Radius.circular(r));
  } else {
    p.lineTo(w, h - r);
    p.arcToPoint(Offset(w - r, h), radius: Radius.circular(r));
  }
  p.lineTo(r, h);
  p.arcToPoint(Offset(0, h - r), radius: Radius.circular(r));
  p.lineTo(0, r);
  p.arcToPoint(Offset(r, 0), radius: Radius.circular(r));
  return p..close();
}

class _NotchedCardClipper extends CustomClipper<Path> {
  const _NotchedCardClipper({required this.notch, this.radius = 18.0});
  final bool notch;
  final double radius;
  @override
  Path getClip(Size size) => _notchedCardPath(size, notch, radius);
  @override
  bool shouldReclip(_NotchedCardClipper old) => old.notch != notch || old.radius != radius;
}

class _NotchedCardPainter extends CustomPainter {
  const _NotchedCardPainter({required this.notch, this.style});
  final bool notch;
  final ProductCardStyle? style;
  @override
  void paint(Canvas canvas, Size size) {
    final st = style;
    final path = _notchedCardPath(size, notch, st?.radius ?? 18.0);
    if (st == null || st.shadow) {
      canvas.drawShadow(path, const Color(0x400F172A), 5, false);
    }
    canvas.drawPath(path, Paint()..color = st?.fillColor ?? Colors.white);
    final bw = st?.borderWidth ?? 1.0;
    if (bw > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = bw
          ..color = st?.borderColor ?? AppColors.divider,
      );
    }
  }

  @override
  bool shouldRepaint(_NotchedCardPainter old) =>
      old.notch != notch ||
      old.style?.radius != style?.radius ||
      old.style?.fillColor != style?.fillColor ||
      old.style?.borderColor != style?.borderColor ||
      old.style?.borderWidth != style?.borderWidth ||
      old.style?.shadow != style?.shadow;
}

/// The Add button seated in the card's notch: a dark-green gradient pill with
/// a cart icon ("Add") inside a soft white ring; once the pack is in the cart
/// it becomes a compact - qty + stepper.
class _NotchAddButton extends ConsumerWidget {
  const _NotchAddButton({required this.service, this.control});
  final ServiceItem service;
  final CardAddOverride? control;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ov = control;
    final qty = ov != null
        ? ov.quantityOf(ref)
        : ref.watch(cartProvider).where((i) => i.service.id == service.id).firstOrNull?.quantity ?? 0;
    // Pre Booking is for items with no stock today, so the shelf stock is no limit there (the basket caps at 99).
    final maxQty = ov != null ? 99 : service.maxQuantity;
    final atMax = qty >= maxQty;
    final preOrder = ov?.preOrder ?? false;
    final gradient = preOrder ? _preOrderGradient : _addGradient;
    Widget inner;
    if (qty == 0) {
      inner = PressScale(
        scale: 0.92,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (ov != null) {
              ov.setQuantity(ref, 1);
              return;
            }
            ref.read(cartProvider.notifier).addService(service);
            AppToast.addedToCart(context, service.title, imageUrl: service.imageUrl);
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              // Keeps "Pre-order" clear of the button's rounded ends on every card width.
              padding: EdgeInsets.symmetric(horizontal: preOrder ? 5 : 0),
              child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // "Pre-order" needs the whole width of the button to stay readable, so it has no icon.
                  if (!preOrder) ...const [
                    Icon(
                      Icons.shopping_cart_outlined,
                      size: 13,
                      color: Colors.white,
                    ),
                    SizedBox(width: 3),
                  ],
                  Text(
                    preOrder ? 'Pre-order' : 'Add',
                    style: TextStyle(
                      fontSize: preOrder ? 9 : 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              ),
            ),
          ),
        ),
      );
    } else {
      Widget btn(IconData i, VoidCallback f, {bool dim = false}) => Expanded(
        child: InkWell(
          onTap: f,
          child: Center(
            child: Icon(
              i,
              size: 14,
              color: dim ? Colors.white54 : Colors.white,
            ),
          ),
        ),
      );
      inner = DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(18),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Row(
            children: [
              btn(
                Icons.remove,
                () => ov != null
                    ? ov.setQuantity(ref, qty - 1)
                    : ref.read(cartProvider.notifier).updateQuantity(service.id, qty - 1),
              ),
              Text(
                '$qty',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5,
                ),
              ),
              btn(
                Icons.add,
                atMax
                    ? () => AppToast.show(
                        context,
                        ov != null ? 'You can book up to $maxQty of one item' : 'Only $maxQty in stock',
                        type: AppToastType.error,
                      )
                    : () {
                        if (ov != null) {
                          ov.setQuantity(ref, qty + 1);
                          return;
                        }
                        ref
                            .read(cartProvider.notifier)
                            .updateQuantity(service.id, qty + 1);
                        AppToast.addedToCart(context, service.title, imageUrl: service.imageUrl);
                      },
                dim: atMax,
              ),
            ],
          ),
        ),
      );
    }
    return BounceOnChange(
      value: qty,
      child: Container(
        width: ProductCard._notchW - 4,
        height: ProductCard._notchH - 2,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(
              color: Color(0x260F172A),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: inner,
      ),
    );
  }
}
