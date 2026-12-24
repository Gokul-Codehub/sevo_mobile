import '../features/booking/presentation/screens/cart_host_screen.dart';
import '../features/prebooking/presentation/prebooking_screen.dart';
import '../features/prebooking/presentation/prebooking_review_screen.dart';
import '../features/support/presentation/screens/support_requests_screens.dart';
import '../features/my_payments/presentation/my_payments_screens.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/addresses/domain/address_models.dart';
import '../features/addresses/presentation/screens/add_edit_address_screen.dart';
import '../features/addresses/presentation/screens/address_list_screen.dart';
import '../features/auth/domain/auth_models.dart';
import '../features/auth/presentation/screens/auth_prompt_screen.dart';
import '../features/auth/presentation/screens/location_access_screen.dart';
import '../features/auth/presentation/screens/otp_verify_screen.dart';
import '../features/auth/presentation/screens/phone_auth_screen.dart';
import '../features/auth/presentation/screens/signup_screen.dart';
import '../features/auth/presentation/screens/profile_completion_screen.dart';
import '../features/auth/presentation/screens/splash_screen.dart';
import '../features/booking/domain/booking_models.dart';
import '../features/booking/presentation/screens/booking_detail_screen.dart';
import '../features/booking/presentation/screens/booking_success_screen.dart';
import '../features/booking/presentation/screens/checkout_screen.dart';
import '../features/booking/presentation/screens/my_bookings_screen.dart';
import '../features/catalog/data/basket_models.dart';
import '../features/catalog/domain/catalog_models.dart';
import '../features/catalog/presentation/screens/all_services_screen.dart';
import '../features/catalog/presentation/screens/basket_detail_screen.dart';
import '../features/catalog/presentation/screens/brand_products_screen.dart';
import '../features/stores/presentation/store_screen.dart';
import '../core/navigation/web_link_mapper.dart';
import '../core/push/launch_gate.dart';
import '../features/catalog/presentation/screens/combo_offers_screen.dart';
import '../features/catalog/presentation/screens/category_detail_screen.dart';
import '../features/catalog/presentation/screens/grocery_product_detail_screen.dart';
import '../features/catalog/presentation/screens/recipe_detail_screen.dart';
import '../features/catalog/presentation/screens/offer_listing_screen.dart';
import '../features/catalog/presentation/screens/search_screen.dart';
import '../features/catalog/presentation/screens/search_results_screen.dart';
import '../features/catalog/domain/search_keywords.dart';
import '../features/catalog/presentation/screens/seller_hub_groceries_screen.dart';
import '../features/catalog/presentation/screens/seller_hub_vegetables_screen.dart';
import '../features/catalog/presentation/screens/service_detail_screen.dart';
import '../features/feedback/presentation/screens/feedback_screen.dart';
import '../features/home/presentation/screens/home_screen.dart';
import '../features/logistics/presentation/screens/drop_location_picker_screen.dart';
import '../features/ac_inspection/presentation/screens/ac_inspection_screen.dart';
import '../features/ac_inspection/domain/ac_inspection_models.dart';
import '../core/analytics/analytics_manager.dart';
import '../core/foundation/feature_guard.dart';
import '../features/account_settings/presentation/account_settings_screens.dart';
import '../features/account_settings/presentation/delete_account_screen.dart';
import '../features/account_settings/presentation/feedback_screen.dart';
import '../features/logistics/presentation/screens/goods_transport_booking_screen.dart';
import '../features/logistics/domain/logistics_models.dart'
    show LogisticsVehicleCategory;
import '../features/logistics/domain/logistics_providers.dart'
    show PickedDropLocation;
import '../features/payment/presentation/screens/payment_screen.dart';
import '../features/profile/presentation/screens/profile_screen.dart';
import '../features/notifications/presentation/screens/notifications_screen.dart';
import '../features/support/presentation/screens/support_screen.dart';
import '../features/tracking/presentation/screens/live_tracking_screen.dart';
import '../features/orders/presentation/grocery_orders_screens.dart';
import '../features/booking/domain/marketplace_cart.dart' show isLegacyGroceryItem;
import '../features/orders/presentation/order_returns.dart' show ReturnRequestScreen;
import '../features/work_extension/presentation/screens/work_extension_screen.dart';
import '../shared/widgets/app_shell.dart';
import '../shared/widgets/motion.dart';
import '../shared/widgets/page_motion.dart';
import '../shared/widgets/status_page.dart';

// ── Route path constants ────────────────────────────────────────────────────
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String locationAccess = '/location-access';
  static const String authPrompt = '/auth-prompt';
  static const String home = '/';
  static const String categories = '/categories';
  static const String search = '/search';
  // Offer landing page driven by a Home Studio "Offers page" destination
  // (percent off / save ₹X / under ₹X), e.g. /offers?mode=percent&v=60.
  static const String offers = '/offers';
  // Results pages for a submitted search, one per mode (see SearchScreen).
  static const String searchServices = '/search/services';
  static const String searchGroceries = '/search/groceries';
  static const String categoryDetail = '/categories/:slug';
  // Added 2026-09-25 — Seller Hub Marketplace grocery department browse
  // (real admin category tree from the vendor's Seller Hub, distinct from
  // categoryDetail's Vegetable Inventory tree and from the flat, no-tree
  // GroceryHubCategoryScreen).
  static const String sellerHubGroceries = '/groceries/seller-hub';
  // Added 2026-09-30 — Fresh Vegetables & Fruits, browsed by the same
  // Seller Hub Marketplace category tree as sellerHubGroceries above (the
  // admin now adds produce as its own main category → sub-category → leaf
  // in that tree, replacing the old, separate Vegetable Inventory module
  // categoryDetail's grocery branch still reads from).
  static const String sellerHubVegetables = '/vegetables/seller-hub';
  static const String serviceDetail = '/services/:slug';
  // Added 2026-09-28 — dedicated product page for groceries/vegetables/
  // fruits, distinct from serviceDetail's scheduled-service layout (see
  // GroceryProductDetailScreen's doc comment for why these can't share a
  // screen).
  static const String groceryProductDetail = '/products/:slug';
  // Recipe page (ingredients with add-to-cart + cooking steps), opened from a
  // product's "Recipes & Meal Ideas" strip.
  static const String recipeDetail = '/recipes/:key';
  // Added 2026-10-08 — Seller Hub combo/bundle offers ("Baskets"); see
  // BasketListScreen/BasketDetailScreen's doc comments.
  static const String baskets = '/baskets';
  // Every product of one brand: /brand/<brand name> (the name is URL-encoded).
  static const String brand = '/brand/:name';
  // A Store (Pooja Store, Gift Store ...): its Home Studio page, or a default page built from its categories.
  static const String store = '/stores/:slug';
  static const String basketDetail = '/baskets/:id';
  static const String cart = '/cart';
  static const String addresses = '/addresses';
  static const String addAddress = '/addresses/add';
  static const String editAddress = '/addresses/edit';
  static const String login = '/login';
  static const String otpVerify = '/login/verify';
  static const String signup = '/login/signup';
  static const String profileComplete = '/login/profile';
  static const String myBookings = '/bookings';
  static const String bookingDetail = '/bookings/:id';
  static const String bookingSuccess = '/bookings/success/:id';
  static const String payment = '/checkout/payment';
  static const String support = '/support';
  static const String notifications = '/notifications';
  static const String devices = '/devices';
  static const String supportRequests = '/support/requests';
  static const String supportNew = '/support/new';
  static const String supportTicket = '/support/tickets/:id';
  static const String myPayments = '/my-payments';
  static const String groceryOrders = '/grocery-orders';
  static const String prebooking = '/prebooking';
  static const String prebookingDetail = '/prebookings/:orderNumber';
  static const String prebookingReview = '/prebooking/review';
  static const String groceryOrderDetail = '/grocery-orders/:orderNumber';
  static const String groceryOrderReturn = '/grocery-orders/:orderNumber/return';
  static const String myRefunds = '/my-refunds';
  static const String deleteAccount = '/delete-account';
  static const String appFeedback = '/send-feedback';
  static const String notificationSettings = '/notification-settings';
  static const String profile = '/profile';
  static const String bookingCheckout = '/checkout';
  // Added 2026-09-19 — see CatalogFlowType.logistics for why this route
  // exists separately from bookingCheckout.
  static const String goodsTransportBooking = '/goods-transport/booking';
  static const String acInspection = '/ac-inspection';
  // Added 2026-09-20 — see DropLocationPickerScreen's doc comment: the
  // customer-web-parity fare engine requires real drop coordinates, which a
  // free-text field cannot supply.
  static const String dropLocationPicker = '/goods-transport/drop-location';
  static const String liveTracking = '/track/:identifier';
  static const String feedback = '/feedback/:token';
  static const String workExtension = '/work-extension/:token';
}

// Added 2026-09-19 so code outside the widget tree — specifically a local
// notification's tap callback in notification_service.dart, which fires
// from the OS with no BuildContext of its own — can still navigate (e.g.
// to a booking's detail screen). Not used for anything else; every normal
// in-app navigation keeps using its own local `context`.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Where an old in-house grocery / vegetable category link should go instead (null for every other category).
String? legacyGroceryCategoryRoute(String slug) {
  final s = slug.toLowerCase().replaceAll('-', '_');
  if (s.contains('vegetable') || s.contains('fruit')) return AppRoutes.sellerHubVegetables;
  if (s.contains('grocer') || s == 'farm_fresh') return AppRoutes.sellerHubGroceries;
  return null;
}

/// Navigator inside the bottom-nav shell: sheets shown on it (e.g. Ask Apta)
/// open above the page but leave the bottom navigator visible.
final shellNavigatorKey = GlobalKey<NavigatorState>();

// ── Router provider ─────────────────────────────────────────────────────────
final appRouterProvider = Provider<GoRouter>((ref) {
  CardOrigin.listen(); // so a page can grow out of whatever was tapped to open it
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    observers: [AnalyticsRouteObserver()],
    // The splash route (SplashScreen) renders the SEVO brand image first on
    // every cold start, then hands off to Home itself after a fixed delay —
    // see splash_screen.dart.
    initialLocation: AppRoutes.splash,
    // Cold start from a website link (https://sevo.co.in/...): the app must still open with the splash (it loads
    // Home's data and the delivery location). The link is parked and opened on top of Home once the splash is done -
    // the same way a tapped notification is (LaunchGate).
    redirect: (context, state) {
      if (LaunchGate.splashDone) return null;
      final path = state.uri.path;
      if (path == AppRoutes.splash) return null;
      if (path != AppRoutes.home) {
        LaunchGate.hold(state.uri.toString(), (route) {
          final ctx = rootNavigatorKey.currentContext;
          if (ctx != null) GoRouter.of(ctx).push(route);
        });
      }
      return AppRoutes.splash;
    },
    debugLogDiagnostics: kDebugMode,
    routes: [
      // ── Onboarding / Welcome routes (no bottom nav — pre-shell) ───────────
      GoRoute(
        path: AppRoutes.splash,
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.locationAccess,
        name: 'location-access',
        builder: (context, state) => const LocationAccessScreen(),
      ),
      GoRoute(
        path: AppRoutes.authPrompt,
        name: 'auth-prompt',
        builder: (context, state) => const AuthPromptScreen(),
      ),

      // ── App shell (persistent bottom nav) ─────────────────────────────────
      // Every screen the customer browses day-to-day — catalog, checkout,
      // addresses, booking detail — lives under this single ShellRoute so
      // the bottom tab bar (Home/Bookings/Cart/Support/Profile) never
      // disappears while navigating deeper than one level. Only the
      // pre-auth flow (splash/onboarding/login) and tokenized deep links
      // that can be opened without ever seeing app chrome stay outside it.
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.home,
            name: 'home',
            pageBuilder: (context, state) => tabRootPage(state: state, child: const HomeScreen()),
          ),
          GoRoute(
            path: AppRoutes.myBookings,
            name: 'my-bookings',
            pageBuilder: (context, state) => tabRootPage(state: state, child: const MyBookingsScreen()),
          ),
          GoRoute(
            path: AppRoutes.cart,
            name: 'cart',
            // Grocery routes are wrapped in GroceryTheme (green), everything else
            // uses the app default (Services navy/blue) — colour code 2026-10-27.
            pageBuilder: (context, state) => tabRootPage(state: state, child: const GuardedGroceryTheme(child: CartHostScreen())),
          ),
          GoRoute(
            path: AppRoutes.notifications,
            name: 'notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: AppRoutes.appFeedback,
            name: 'app-feedback',
            builder: (context, state) => AppFeedbackScreen(bookingRef: state.uri.queryParameters['booking']),
          ),
          GoRoute(
            path: AppRoutes.deleteAccount,
            name: 'delete-account',
            builder: (context, state) => const DeleteAccountScreen(),
          ),
          GoRoute(
            path: AppRoutes.groceryOrders,
            name: 'grocery-orders',
            builder: (context, state) => GroceryOrdersScreen(initialTab: 0),
          ),
          GoRoute(
            path: AppRoutes.prebookingDetail,
            name: 'prebooking-detail',
            pageBuilder: (context, state) => cardOpenPage(state: state, child: PreBookingDetailScreen(orderNumber: state.pathParameters['orderNumber'] ?? '')),
          ),
          GoRoute(
            path: AppRoutes.prebooking,
            name: 'prebooking',
            routes: [
              GoRoute(
                path: 'review',
                name: 'prebooking-review',
                builder: (context, state) => const PreBookingReviewScreen(),
              ),
            ],
            builder: (context, state) => PreBookingScreen(productId: int.tryParse(state.uri.queryParameters['product'] ?? '')),
          ),
          GoRoute(
            path: AppRoutes.groceryOrderReturn,
            name: 'grocery-order-return',
            builder: (context, state) => ReturnRequestScreen(orderNumber: state.pathParameters['orderNumber'] ?? ''),
          ),
          GoRoute(
            path: AppRoutes.groceryOrderDetail,
            name: 'grocery-order-detail',
            pageBuilder: (context, state) => cardOpenPage(state: state, child: GroceryOrderDetailScreen(orderNumber: state.pathParameters['orderNumber'] ?? '')),
          ),
          GoRoute(
            path: AppRoutes.myPayments,
            name: 'my-payments',
            builder: (context, state) => const PaymentHistoryScreen(),
          ),
          GoRoute(
            path: AppRoutes.myRefunds,
            name: 'my-refunds',
            builder: (context, state) => const RefundsScreen(),
          ),
          GoRoute(
            path: AppRoutes.supportRequests,
            name: 'support-requests',
            builder: (context, state) => const SupportRequestsScreen(),
          ),
          GoRoute(
            path: AppRoutes.supportNew,
            name: 'support-new',
            builder: (context, state) => NewSupportRequestScreen(
              topic: state.uri.queryParameters['topic'],
              bookingId: state.uri.queryParameters['booking'],
              bookingRef: state.uri.queryParameters['ref'],
            ),
          ),
          GoRoute(
            path: AppRoutes.supportTicket,
            name: 'support-ticket',
            builder: (context, state) => SupportTicketScreen(id: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(
            path: AppRoutes.devices,
            name: 'devices',
            builder: (context, state) => const DevicesScreen(),
          ),
          GoRoute(
            path: AppRoutes.notificationSettings,
            name: 'notification-settings',
            builder: (context, state) => const NotificationSettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.support,
            name: 'support',
            builder: (context, state) => const SupportScreen(),
          ),
          GoRoute(
            path: AppRoutes.profile,
            name: 'profile',
            pageBuilder: (context, state) => tabRootPage(state: state, child: const ProfileScreen()),
          ),

          // ── Catalog routes ────────────────────────────────────────────────
          GoRoute(
            path: AppRoutes.search,
            name: 'search',
            builder: (context, state) {
              final screen = SearchScreen(
                mode: SearchModeX.fromWire(state.uri.queryParameters['mode']),
                startVoice: state.uri.queryParameters['voice'] == '1',
                initialQuery: state.uri.queryParameters['q'] ?? '',
              );
              return screen.mode == SearchMode.groceries
                  ? GuardedGroceryTheme(child: screen)
                  : screen;
            },
          ),
          GoRoute(
            path: AppRoutes.offers,
            name: 'offers',
            builder: (context, state) => OfferListingScreen(params: state.uri.queryParameters),
          ),
          GoRoute(
            path: AppRoutes.searchServices,
            name: 'search-services',
            builder: (context, state) => ServiceSearchResultsScreen(
              query: state.uri.queryParameters['q'] ?? '',
            ),
          ),
          GoRoute(
            path: AppRoutes.searchGroceries,
            name: 'search-groceries',
            builder: (context, state) => GuardedGroceryTheme(
              child: GrocerySearchResultsScreen(
                query: state.uri.queryParameters['q'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.categories,
            name: 'all-services',
            builder: (context, state) => const AllServicesScreen(),
          ),
          GoRoute(
            path: AppRoutes.categoryDetail,
            name: 'category-detail',
            // The old in-house grocery / vegetable categories are not sold any more: send those links (old
            // notifications, bookmarks) to the Seller Hub store, which is what the web store shows.
            redirect: (context, state) => legacyGroceryCategoryRoute(state.pathParameters['slug'] ?? ''),
            pageBuilder: (context, state) {
              final slug = state.pathParameters['slug'] ?? '';
              final extra = state.extra;
              return cardOpenPage(
                state: state,
                child: CategoryDetailScreen(
                  categorySlug: slug,
                  initialCategory: extra is Category ? extra : null,
                  initialSubcategorySlug: state.uri.queryParameters['sub'],
                ),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.sellerHubGroceries,
            name: 'seller-hub-groceries',
            // Fixed 2026-09-28: accepts an optional `?category=<slug>` so an
            // admin marketplace click-through link (e.g. Home's Bestsellers
            // tiles, via _handleAdminLinkTap in home_screen.dart) can open
            // straight into the right department instead of always
            // defaulting to the first one.
            pageBuilder: (context, state) => cardOpenPage(
              state: state,
              child: GuardedGroceryTheme(
                child: SellerHubGroceriesScreen(
                  initialCategorySlug: state.uri.queryParameters['category'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.sellerHubVegetables,
            name: 'seller-hub-vegetables',
            // Same `?category=<slug>` deep-link support as
            // seller-hub-groceries above.
            pageBuilder: (context, state) => cardOpenPage(
              state: state,
              child: GuardedGroceryTheme(
                child: SellerHubVegetablesScreen(
                  initialCategorySlug: state.uri.queryParameters['category'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.serviceDetail,
            name: 'service-detail',
            redirect: (context, state) {
              final extra = state.extra;
              return extra is ServiceItem && isLegacyGroceryItem(extra) ? AppRoutes.sellerHubGroceries : null;
            },
            pageBuilder: (context, state) {
              final slug = state.pathParameters['slug'] ?? '';
              final extra = state.extra;
              debugPrint(
                  '[AppRouter] Navigating to serviceDetail with slug: "$slug", extra: ${extra.runtimeType}');
              return cardOpenPage(
                state: state,
                child: ServiceDetailScreen(
                  serviceSlug: slug,
                  initialService: extra is ServiceItem ? extra : null,
                ),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.groceryProductDetail,
            name: 'grocery-product-detail',
            pageBuilder: (context, state) {
              final slug = state.pathParameters['slug'] ?? '';
              final extra = state.extra;
              return cardOpenPage(
                state: state,
                child: GuardedGroceryTheme(
                  child: GroceryProductDetailScreen(
                    productSlug: slug,
                    initialProduct: extra is ServiceItem ? extra : null,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.recipeDetail,
            name: 'recipe-detail',
            builder: (context, state) => GuardedGroceryTheme(
              child: RecipeDetailScreen(
                recipeKey: state.pathParameters['key'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.brand,
            name: 'brand-products',
            pageBuilder: (context, state) => cardOpenPage(
              state: state,
              child: GuardedGroceryTheme(child: BrandProductsScreen(brand: state.pathParameters['name'] ?? '')),
            ),
          ),
          GoRoute(
            path: AppRoutes.store,
            name: 'store',
            pageBuilder: (context, state) => cardOpenPage(
              state: state,
              child: GuardedGroceryTheme(child: StoreScreen(slug: state.pathParameters['slug'] ?? '')),
            ),
          ),
          GoRoute(
            path: AppRoutes.baskets,
            name: 'baskets',
            builder: (context, state) => const GuardedGroceryTheme(child: ComboOffersScreen()),
          ),
          GoRoute(
            path: AppRoutes.basketDetail,
            name: 'basket-detail',
            pageBuilder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              final extra = state.extra;
              return cardOpenPage(
                state: state,
                child: GuardedGroceryTheme(
                  child: BasketDetailScreen(
                    basketId: id,
                    initialBasket: extra is MarketplaceBasket ? extra : null,
                  ),
                ),
              );
            },
          ),

          GoRoute(
            path: AppRoutes.bookingSuccess,
            name: 'booking-success',
            pageBuilder: (context, state) {
              final idString = state.pathParameters['id'] ?? '0';
              final id = int.tryParse(idString) ?? 0;
              final extra = state.extra;
              return softFadeSlidePage(
                key: state.pageKey,
                child: BookingSuccessScreen(
                  bookingId: id,
                  initialBooking: extra is Booking ? extra : null,
                ),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.bookingDetail,
            name: 'booking-detail',
            pageBuilder: (context, state) {
              final idString = state.pathParameters['id'] ?? '0';
              final id = int.tryParse(idString) ?? 0;
              final extra = state.extra;
              return cardOpenPage(
                state: state,
                child: BookingDetailScreen(
                  bookingId: id,
                  initialBooking: extra is Booking ? extra : null,
                ),
              );
            },
          ),
        ],
      ),

      // ── Task flows: OUTSIDE the shell, so no bottom bar ───────────────────────
      // Picking / adding an address, checkout, payment and the Goods & Transport and AC inspection
      // booking forms are tasks to finish, not places to browse. They open above the shell (go_router only
      // allows that for top-level routes), so a tab tap cannot abandon a half-done task and the first-launch
      // location step stays a closed flow. Browsing screens stay inside the shell and keep the bar.
      GoRoute(
        path: AppRoutes.addresses,
        name: 'addresses',
        builder: (context, state) {
          final selectMode = state.uri.queryParameters['select'] == 'true';
          return AddressListScreen(isSelectionMode: selectMode);
        },
      ),
      GoRoute(
        path: AppRoutes.addAddress,
        name: 'add-address',
        // ?from=checkout: start from the location chosen when the app opened, and use the saved address for the
        // booking straight away.
        builder: (context, state) => AddEditAddressScreen(
          fromCurrentLocation: state.uri.queryParameters['from'] == 'checkout',
          startLat: double.tryParse(state.uri.queryParameters['lat'] ?? ''),
          startLng: double.tryParse(state.uri.queryParameters['lng'] ?? ''),
        ),
      ),
      GoRoute(
        path: AppRoutes.editAddress,
        name: 'edit-address',
        builder: (context, state) {
          final extra = state.extra;
          return AddEditAddressScreen(
            initialAddress: extra is Address ? extra : null,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.bookingCheckout,
        name: 'checkout',
        pageBuilder: (context, state) {
          final serviceSlug = state.uri.queryParameters['service'];
          final extra = state.extra;
          return softFadeSlidePage(
            key: state.pageKey,
            child: CheckoutScreen(
              initialServiceSlug: serviceSlug,
              initialService: extra is ServiceItem ? extra : null,
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.acInspection,
        name: 'ac-inspection',
        builder: (context, state) => AcInspectionScreen(
          category: InspectionCategory.fromKey(state.uri.queryParameters['category']),
        ),
      ),
      GoRoute(
        path: AppRoutes.goodsTransportBooking,
        name: 'goods-transport-booking',
        builder: (context, state) {
          // Updated 2026-09-20: this screen no longer books a single
          // tapped ServiceItem/package — it's the consolidated Goods &
          // Transport flow (pickup, drop-on-map, date/slot, vehicle
          // category + tier, live fare) — so no extra is required at
          // all. An optional Category is still accepted (from
          // CategoryDetailScreen's redirect) purely for page branding.
          final extra = state.extra;
          final catParam = state.uri.queryParameters['category'];
          final initialVehicleCat = switch (catParam) {
            'truck' => LogisticsVehicleCategory.truck,
            'two_wheeler' || 'two-wheeler' => LogisticsVehicleCategory.twoWheeler,
            'packers_movers' || 'packers-movers' => LogisticsVehicleCategory.packersMovers,
            _ => null,
          };
          // Server-controlled kill switch / module maintenance (flag "goods_transport").
          return FeatureGuard(
            flag: 'goods_transport',
            label: 'Goods & Transport',
            child: GoodsTransportBookingScreen(
              category: extra is Category ? extra : null,
              initialVehicleCategory: initialVehicleCat,
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.payment,
        name: 'payment',
        builder: (context, state) {
          final bookingIdString = state.uri.queryParameters['booking'] ?? '0';
          final bookingId = int.tryParse(bookingIdString) ?? 0;
          final type = state.uri.queryParameters['type'] ?? 'advance';
          return PaymentScreen(
            bookingId: bookingId,
            paymentType: type,
            fromCheckout: state.uri.queryParameters['from'] == 'checkout',
          );
        },
      ),

      // ── Auth flow (no bottom nav — pre-authentication) ────────────────────
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => const PhoneAuthScreen(),
        routes: [
          GoRoute(
            path: 'verify',
            name: 'otp-verify',
            builder: (context, state) {
              final extra = state.extra;
              if (extra is OtpVerifyArgs) {
                return OtpVerifyScreen(
                  identifier: extra.identifier,
                  channel: extra.channel,
                  resendAfterSeconds: extra.resendAfterSeconds,
                  signup: extra.signup,
                );
              }
              final identifier =
                  state.uri.queryParameters['identifier'] ?? '';
              final channel =
                  state.uri.queryParameters['channel'] ?? 'sms';
              final resendAfter =
                  int.tryParse(state.uri.queryParameters['resend_after'] ?? '') ?? 60;
              return OtpVerifyScreen(
                identifier: identifier,
                channel: channel,
                resendAfterSeconds: resendAfter,
              );
            },
          ),
          GoRoute(
            path: 'signup',
            name: 'signup',
            builder: (context, state) => const SignupScreen(),
          ),
          GoRoute(
            path: 'profile',
            name: 'profile-complete',
            builder: (context, state) => const ProfileCompletionScreen(),
          ),
        ],
      ),

      // ── Fullscreen map picker (no bottom nav) ────────────────────────────
      GoRoute(
        path: AppRoutes.dropLocationPicker,
        name: 'goods-transport-drop-location',
        builder: (context, state) {
          final extra = state.extra;
          return DropLocationPickerScreen(
            initial: extra is PickedDropLocation ? extra : null,
          );
        },
      ),

      // A shared website product link (https://sevo.co.in/marketplace/product/<id>) opened by Android's app-link
      // handling arrives as that exact path: send it to the app's own product page.
      GoRoute(
        path: '/marketplace/product/:id',
        name: 'web-product-link',
        redirect: (context, state) => '/products/${state.pathParameters['id'] ?? ''}',
        builder: (context, state) => const SizedBox.shrink(),
      ),
      // ── Deep links (tokenized, no auth wall, no bottom nav) ───────────────
      GoRoute(
        path: AppRoutes.liveTracking,
        name: 'live-tracking',
        // Grocery / vegetable orders have no map: their tracking is the order status page.
        redirect: (context, state) {
          final extra = state.extra;
          return extra is Booking && extra.isGroceryBooking ? '/bookings/${extra.id}' : null;
        },
        builder: (context, state) => LiveTrackingScreen(
          identifier: state.pathParameters['identifier'] ?? '',
          // Present when navigated from booking detail / my bookings — lets
          // the tracking screen show the real assigned technician and
          // service address instead of relying only on the live-location
          // feed for that data (see live_tracking_screen.dart).
          booking: state.extra is Booking ? state.extra as Booking : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.feedback,
        name: 'feedback',
        builder: (context, state) => FeedbackScreen(
          token: state.pathParameters['token'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.workExtension,
        name: 'work-extension',
        builder: (context, state) => WorkExtensionScreen(
          token: state.pathParameters['token'] ?? '',
        ),
      ),
    ],

    // ── Error route ──────────────────────────────────────────────────────────
    errorBuilder: (context, state) => _NotFoundScreen(error: state.error, uri: state.uri),
  );
});


// Rebranded 2026-10-01 — this used to be the raw go_router/Material default
// look (a bare 🔍 emoji, default AppBar, no brand color anywhere), which
// stood out as visibly off-brand against every other screen in the app the
// moment a customer hit a bad/stale deep link. Matches the same AppColors
// tokens and rounded-pill button shape used everywhere else (see
// NoInternetScreen for the sibling "something's wrong" state).
class _NotFoundScreen extends StatefulWidget {
  const _NotFoundScreen({this.error, this.uri});
  final Exception? error;
  final Uri? uri;

  @override
  State<_NotFoundScreen> createState() => _NotFoundScreenState();
}

class _NotFoundScreenState extends State<_NotFoundScreen> {
  @override
  void initState() {
    super.initState();
    // A website link (https://sevo.co.in/...) opened the app with a path the app does not have: map it to the
    // matching app screen the same way notification / chatbot links are mapped, instead of "Page not found".
    final uri = widget.uri;
    if (uri == null) return;
    final link = resolveWebLink(uri.toString());
    final target = link.route ?? (link.groceriesHome ? AppRoutes.home : null);
    if (target != null && target != uri.path) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(target);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusScreen(
      page: StatusPage(
        kind: StatusKind.notFound,
        title: 'Page not found',
        message: "The page you're looking for doesn't exist or may have moved.",
        actionLabel: 'Go home',
        onAction: () => context.go(AppRoutes.home),
      ),
    );
  }
}
