import 'dart:async';

import '../widgets/book_again_actions.dart';
import '../../../../core/refresh/refresh_runner.dart';
import '../../../../core/services/customer_live_updates.dart' show LivePollPace;
import '../../../auth/domain/auth_return.dart';
import '../../../../shared/widgets/login_required_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/image_url_helper.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/app_remote_image.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../auth/domain/auth_notifier.dart';
import '../../domain/booking_models.dart';
import '../../domain/booking_providers.dart';
import '../../domain/mason_rules.dart' show bookingAmountLabel;
import '../../../orders/data/grocery_orders_repository.dart';
import '../../../orders/presentation/grocery_orders_screens.dart' show OrderCard, PreBookingCard;
import '../../../orders/presentation/payment_badge.dart';
import 'booking_detail_screen.dart' show bookingItemImageProvider;
import '../../../../shared/utils/date_utils.dart';
import '../../../prebooking/data/prebooking_models.dart';
import '../../../prebooking/data/prebooking_repository.dart';
import '../../../prebooking/presentation/prebookings_view.dart';

const Color _mbBg = AppColors.swatchF8F4EF;

/// Screen listing customer bookings separated into Upcoming and History tabs.
class MyBookingsScreen extends ConsumerStatefulWidget {
  const MyBookingsScreen({super.key});

  @override
  ConsumerState<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

/// Which booking category the user has selected to view.
enum _BookingCategoryFilter { all, services, groceries, preBookings }

class _MyBookingsScreenState extends ConsumerState<MyBookingsScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabController;
  _BookingCategoryFilter _categoryFilter = _BookingCategoryFilter.all;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  Timer? _poll;
  final _pace = LivePollPace();
  bool _inForeground = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addObserver(this);
    // QA GAVM06: statuses only moved after a manual refresh. Re-read the lists quietly (the old list stays on screen)
    // every 12 s while this screen is open and the app is in the foreground.
    // A list that is still loading is never restarted: on a slow connection that made the load begin again
    // before it could finish, so the screen stayed on its loader (or on empty counts).
    // Server load: only re-read a list while something in it can still change (an open booking / order in flight).
    // Finished, cancelled and closed ones never move again, so a customer with only past orders costs no polling.
    // 8 s (was 30 s): a status the vendor changes shows up within a few seconds.
    _poll = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || !_inForeground || !_pace.due()) return;
      final bookings = ref.read(myBookingsProvider(null));
      final bookingsLive = bookings.valueOrNull?.any((b) => !isBookingFinished(b.status)) ?? true;
      if (bookingsLive && !bookings.isLoading) ref.invalidate(myBookingsProvider(null));
      final orders = ref.read(groceryOrdersProvider);
      final ordersLive = orders.valueOrNull?.any((o) => o.isActive) ?? true;
      if (ordersLive && !orders.isLoading) ref.invalidate(groceryOrdersProvider);
      final pre = ref.read(myPreBookingsProvider);
      final preLive = pre.valueOrNull?.any((b) => b.isActive) ?? true;
      if (preLive && !pre.isLoading) ref.invalidate(myPreBookingsProvider);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  // Fixed 2026-09-17 — the actual reported repro was "book a service, see
  // it as e.g. 'Proof Submitted' in progress, fully leave the app, come
  // back, and this screen still shows an old status like 'Booking
  // Confirmed'". `myBookingsProvider` is now `.autoDispose` (see its own
  // doc comment) so it no longer caches forever, but nothing was forcing
  // a re-fetch specifically on the moment this matters: the app coming
  // back from the background. Explicitly invalidating on resume closes
  // that gap — the very next build reflects the booking's real, current
  // status instead of whatever was last fetched before backgrounding.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      if (!ref.read(myBookingsProvider(null)).isLoading) ref.invalidate(myBookingsProvider(null));
      if (!ref.read(groceryOrdersProvider).isLoading) ref.invalidate(groceryOrdersProvider);
      if (!ref.read(myPreBookingsProvider).isLoading) ref.invalidate(myPreBookingsProvider);
    }
  }

  /// History = the booking's life-cycle is over (completed, ended without
  /// service, cancelled); everything else is still in flight and stays
  /// Active. The rule lives in booking_status.dart so the list, the chip and
  /// the trackers can never disagree about a status again.
  static bool _isActive(Booking b) => !isBookingFinished(b.status);

  static DateTime _when(Booking b) =>
      DateTime.tryParse(b.scheduledDate) ??
      b.createdAt ??
      DateTime.fromMillisecondsSinceEpoch(0);

  /// Active ordering: jobs happening right now first (technician on the way,
  /// arrived, in progress), then accepted / assigned / confirmed jobs, then
  /// everything else still in flight.
  static int _activeRank(Booking b) => bookingActiveRank(b.status);

  /// Splits into (active, history). Active: running jobs first, then
  /// accepted ones, then the rest, each group soonest visit first. History:
  /// most recent first.
  static (List<Booking>, List<Booking>) _partition(List<Booking> all) {
    final active = all.where(_isActive).toList()
      ..sort((a, b) {
        final r = _activeRank(a).compareTo(_activeRank(b));
        return r != 0 ? r : _when(a).compareTo(_when(b));
      });
    final history = all.where((b) => !_isActive(b)).toList()
      ..sort((a, b) => _when(b).compareTo(_when(a)));
    return (active, history);
  }

  /// True when [b] matches the search text: booking number, service or
  /// product name, status, technician, address or date.
  bool _matchesQuery(Booking b) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final haystack = <String>[
      b.requestId,
      b.id.toString(),
      b.status.replaceAll('_', ' '),
      bookingStatusLabel(b.status),
      b.scheduledDate,
      b.scheduledTimeSlot,
      b.technician?.name ?? '',
      b.address?.formattedAddress ?? '',
      for (final i in b.items) i.service.title,
    ].join(' ').toLowerCase();
    return q.split(RegExp(r'\s+')).every(haystack.contains);
  }

  /// Grocery orders placed through the marketplace checkout (the web store's flow) are listed here with the
  /// bookings, split into Active / History by their delivery status. Services have none, so that filter hides them.
  (List<GroceryOrder>, List<GroceryOrder>) _orders() {
    if (_categoryFilter == _BookingCategoryFilter.services || _categoryFilter == _BookingCategoryFilter.preBookings) return (const [], const []);
    final all = ref.watch(groceryOrdersProvider).valueOrNull ?? const <GroceryOrder>[];
    final q = _query.trim().toLowerCase();
    final preBookNos = ref.watch(preBookNumberByOrderProvider);
    bool matches(GroceryOrder o) {
      if (q.isEmpty) return true;
      final haystack = [
        o.orderNumber,
        ?preBookNos[o.orderNumber], // a pre-booked order is found by its PBK number too
        o.stageLabel,
        o.statusLabel,
        o.slot,
        'grocery',
        for (final i in o.items) i.title,
      ].join(' ').toLowerCase();
      return q.split(RegExp(r'\s+')).every(haystack.contains);
    }

    int newestFirst(GroceryOrder a, GroceryOrder b) =>
        (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0));
    final shown = all.where(matches).toList();
    return (shown.where((o) => o.isActive).toList()..sort(newestFirst), shown.where((o) => !o.isActive).toList()..sort(newestFirst));
  }

  List<Booking> _applyFilter(List<Booking> all) {
    final withdrawn = ref.watch(withdrawnBookingIdsProvider);
    final visible = all
        .where((b) => !b.isQuotedWorkBooking && !withdrawn.contains(b.id))
        .where(_matchesQuery)
        .toList();
    return switch (_categoryFilter) {
      _BookingCategoryFilter.all => visible,
      _BookingCategoryFilter.services =>
        visible.where((b) => !b.isGroceryBooking).toList(),
      _BookingCategoryFilter.groceries =>
        visible.where((b) => b.isGroceryBooking).toList(),
      _BookingCategoryFilter.preBookings => const <Booking>[],
    };
  }

  @override
  Widget build(BuildContext context) {
    // "My Pre-bookings" from the Pre Booking screens opens this page on the Pre-bookings pill.
    if (ref.watch(openPreBookingsFilterProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(openPreBookingsFilterProvider.notifier).state = false;
        setState(() => _categoryFilter = _BookingCategoryFilter.preBookings);
      });
    }
    final user = ref.watch(currentUserProvider);
    final bookingsAsync = ref.watch(myBookingsProvider(null));
    final cached = bookingsAsync.valueOrNull;
    // Counts are shown only once BOTH lists have answered: with orders still loading they used to read "(0)".
    final ordersAsync = ref.watch(groceryOrdersProvider);
    final ordersSettled = _categoryFilter == _BookingCategoryFilter.services || _categoryFilter == _BookingCategoryFilter.preBookings || ordersAsync.hasValue || ordersAsync.hasError;
    final counts = (cached == null || !ordersSettled) ? null : _partition(_applyFilter(cached));
    final (activeOrders, pastOrders) = _orders();
    final preAll = ref.watch(myPreBookingsProvider).valueOrNull ?? const <PreBooking>[];
    final listedOrders = {for (final o in ref.watch(groceryOrdersProvider).valueOrNull ?? const <GroceryOrder>[]) o.orderNumber};
    final showPre = _categoryFilter == _BookingCategoryFilter.preBookings || _categoryFilter == _BookingCategoryFilter.all;
    final hide = _categoryFilter == _BookingCategoryFilter.all ? listedOrders : const <String>{};
    final preActive = showPre ? PreBookingsView.select(preAll, active: true, query: _query, hideOrderNumbers: hide).length : 0;
    final preHistory = showPre ? PreBookingsView.select(preAll, active: false, query: _query, hideOrderNumbers: hide).length : 0;

    if (user == null) {
      return Scaffold(
        backgroundColor: AppColors.swatchF7F9FC,
        appBar: AppBar(
          backgroundColor: AppColors.swatchF7F9FC,
          title: const Text('Bookings & Orders'),
        ),
        body: LoginRequiredView(
          title: 'Sign in to view bookings',
          subtitle: 'Please log in to track your service requests and bookings.',
          buttonLabel: 'Login / Sign Up',
          icon: Icons.event_note_rounded,
          onPressed: () => requireLogin(context, ref),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _mbBg,
      appBar: AppBar(
        backgroundColor: _mbBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        title: const Text(
          'Bookings & Orders',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w900,
            fontSize: 17,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Container(
              height: 42,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.blue900.withValues(alpha: 0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: TabBar(
                controller: _tabController,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: AppColors.navy,
                  borderRadius: BorderRadius.circular(11),
                ),
                labelColor: Colors.white,
                unselectedLabelColor: AppColors.textSecondary,
                labelStyle: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w800),
                unselectedLabelStyle: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600),
                tabs: [
                  Tab(
                      text: counts == null
                          ? 'Active'
                          : 'Active (${counts.$1.length + activeOrders.length + preActive})'),
                  Tab(
                      text: counts == null
                          ? 'History'
                          : 'History (${counts.$2.length + pastOrders.length + preHistory})'),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _buildBody(bookingsAsync),
    );
  }


  /// Fixed 2026-10-07 ("the Services page shows the loading indicator
  /// again, even though the user has already visited that page and its
  /// data was previously loaded"): `myBookingsProvider` is no longer
  /// `.autoDispose` (see its doc comment in booking_providers.dart), so
  /// `bookingsAsync.valueOrNull` now survives this screen being torn down
  /// and recreated on a bottom-tab switch, and can be rendered instantly.
  /// Whenever cached data already exists — first load already happened,
  /// this visit or an earlier one — it's rendered immediately; a
  /// background refresh (resume, or after create/cancel/reschedule) shows
  /// only a thin top-of-screen progress bar, never the full-list shimmer
  /// again. The full shimmer is now reserved for the genuine first-ever
  /// load, when there is truly nothing to show yet.
  Widget _buildBody(AsyncValue<List<Booking>> bookingsAsync) {
    final cachedBookings = bookingsAsync.valueOrNull;
    if (cachedBookings != null) {
      return Stack(
        children: [
          _buildBookingsContent(cachedBookings),
          if (bookingsAsync.isLoading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ],
      );
    }

    return bookingsAsync.when(
      loading: () => ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        itemCount: 4,
        separatorBuilder: (context, index) => const SizedBox(height: 14),
        itemBuilder: (context, index) => const _BookingCardSkeleton(),
      ),
      error: (err, stackTrace) => ErrorStateWidget(
        message: err.toString(),
        onRetry: () => ref.refresh(myBookingsProvider(null)),
      ),
      data: (allBookings) => _buildBookingsContent(allBookings),
    );
  }

  Widget _buildBookingsContent(List<Booking> allBookings) {
    // Services & Groceries are the two things this app sells — a
    // scheduled/direct-booked service (AC, electrician, plumbing,
    // cleaning...) versus a grocery-supply order (cart + checkout).
    // Both land here once checked out/booked; this filter just lets
    // the customer narrow the list to one or the other. Derived from
    // real booking data (Booking.isGroceryBooking), never hardcoded.
    // Added 2026-09-26: a Painting/Masonry quotation, once accepted,
    // creates a second "quoted_work" ServiceRequest linked back to the
    // original inspection booking via parent_request — matches the
    // web app's own convention (frontend/src/ui/pages/BookingPage.jsx)
    // of hiding these Stage-2 children from the primary list entirely
    // rather than showing what looks like a duplicate booking; the
    // parent's own detail screen is where its quotation/decision
    // lives, and once converted the customer still reaches the actual
    // work booking through that same parent (ActiveQuoteCard's
    // "accepted" banner references it directly).
    final visibleBookings = allBookings.where((b) => !b.isQuotedWorkBooking).toList();

    final filteredBookings = _applyFilter(visibleBookings);
    final (upcoming, history) = _partition(filteredBookings);
    final (activeOrders, pastOrders) = _orders();
    final preAllList = ref.watch(myPreBookingsProvider).valueOrNull ?? const <PreBooking>[];
    final allMode = _categoryFilter == _BookingCategoryFilter.all;
    final listedNow = {for (final o in [...activeOrders, ...pastOrders]) o.orderNumber};
    final preActiveList = allMode ? PreBookingsView.select(preAllList, active: true, query: _query, hideOrderNumbers: listedNow) : const <PreBooking>[];
    final preHistoryList = allMode ? PreBookingsView.select(preAllList, active: false, query: _query, hideOrderNumbers: listedNow) : const <PreBooking>[];
    final ordersAsync = ref.watch(groceryOrdersProvider);
    final ordersLoading = _categoryFilter != _BookingCategoryFilter.services && _categoryFilter != _BookingCategoryFilter.preBookings && !ordersAsync.hasValue && !ordersAsync.hasError;
    Future<void> refresh() async {
      await RefreshRunner.run(context, [
        () => ref.refresh(myBookingsProvider(null).future),
        () => ref.refresh(groceryOrdersProvider.future),
        () => ref.refresh(myPreBookingsProvider.future),
      ]);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search bookings, services, technician…',
              hintStyle: const TextStyle(fontSize: 13, color: AppColors.gray400),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
        tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    ),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.swatchE3E8F0),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.swatchE3E8F0),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
            children: [
              _CategoryFilterChip(
                label: 'All',
                selected: _categoryFilter == _BookingCategoryFilter.all,
                color: AppColors.navy,
                onTap: () => setState(
                    () => _categoryFilter = _BookingCategoryFilter.all),
              ),
              const SizedBox(width: 8),
              _CategoryFilterChip(
                label: 'Pre-orders',
                selected: _categoryFilter == _BookingCategoryFilter.preBookings,
                color: AppColors.navy,
                onTap: () => setState(() =>
                    _categoryFilter = _BookingCategoryFilter.preBookings),
              ),
              const SizedBox(width: 8),
              _CategoryFilterChip(
                label: 'Services',
                selected:
                    _categoryFilter == _BookingCategoryFilter.services,
                color: AppColors.navy,
                onTap: () => setState(() =>
                    _categoryFilter = _BookingCategoryFilter.services),
              ),
              const SizedBox(width: 8),
              _CategoryFilterChip(
                label: 'Groceries',
                selected:
                    _categoryFilter == _BookingCategoryFilter.groceries,
                color: AppColors.navy,
                onTap: () => setState(() =>
                    _categoryFilter = _BookingCategoryFilter.groceries),
              ),
            ],
          ),
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: _categoryFilter == _BookingCategoryFilter.preBookings
                ? [PreBookingsView(active: true, query: _query), PreBookingsView(active: false, query: _query)]
                : [
              _BookingListView(
                preBookings: preActiveList,
                orders: activeOrders,
                loading: ordersLoading,
                bookings: upcoming,
                emptyTitle: _query.trim().isEmpty ? 'No Active Bookings' : 'No matching bookings',
                emptySubtitle: _query.trim().isEmpty
                    ? 'Book a service today and enjoy hassle-free home maintenance.'
                    : 'Try a different name, booking number or status.',
                onRefresh: refresh,
              ),
              _BookingListView(
                preBookings: preHistoryList,
                orders: pastOrders,
                loading: ordersLoading,
                bookings: history,
                emptyTitle: _query.trim().isEmpty ? 'No Past Bookings' : 'No matching bookings',
                emptySubtitle: _query.trim().isEmpty
                    ? 'Your completed or cancelled bookings will appear here.'
                    : 'Try a different name, booking number or status.',
                onRefresh: refresh,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryFilterChip extends StatelessWidget {
  const _CategoryFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.color = AppColors.navy,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? color : AppColors.swatchE3E8F0,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BookingListView extends StatelessWidget {
  const _BookingListView({
    this.orders = const [],
    this.preBookings = const [],
    this.loading = false,
    required this.bookings,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.onRefresh,
  });

  final List<GroceryOrder> orders;
  final List<PreBooking> preBookings;
  final bool loading;
  final List<Booking> bookings;
  final String emptyTitle;
  final String emptySubtitle;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (bookings.isEmpty && orders.isEmpty && preBookings.isEmpty && loading) {
      // Orders are still on their way: show placeholders, not "No bookings".
      return ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        itemCount: 3,
        separatorBuilder: (context, index) => const SizedBox(height: 14),
        itemBuilder: (context, index) => const _BookingCardSkeleton(),
      );
    }
    if (bookings.isEmpty && orders.isEmpty && preBookings.isEmpty) {
      // Scrollable, so the customer can pull down to refresh even when nothing is listed.
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - MediaQuery.paddingOf(context).bottom).clamp(0.0, double.infinity),
              ),
              child: _emptyView(context),
            ),
          ),
        ),
      );
    }
    return _list(context);
  }

  Widget _emptyView(BuildContext context) {
    {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: FadeSlideIn(
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AttentionPulse(
                maxScale: 1.04,
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: const BoxDecoration(
                    color: AppColors.swatchE8EDF7,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.receipt_long_rounded,
                      size: 40, color: AppColors.navy),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                emptyTitle,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                emptySubtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: AppColors.swatch6B7788,
                ),
              ),
              const SizedBox(height: 22),
              PressScale(
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () => context.go('/'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text('Book a Service',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w800)),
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

  Widget _list(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        itemCount: preBookings.length + orders.length + bookings.length,
        separatorBuilder: (context, index) => const SizedBox(height: 14),
        itemBuilder: (context, index) {
          if (index < preBookings.length) {
            return FadeSlideIn(key: ValueKey('p-${preBookings[index].orderNumber}'), index: index, child: PreBookingCard(b: preBookings[index]));
          }
          index -= preBookings.length;
          if (index < orders.length) {
            return FadeSlideIn(key: ValueKey('o-${orders[index].orderNumber}'), index: index, child: OrderCard(order: orders[index]));
          }
          final booking = bookings[index - orders.length];
          return FadeSlideIn(key: ValueKey('b-${booking.id}'), index: index, child: _BookingCard(booking: booking));
        },
      ),
    );
  }
}

class _BookingCard extends ConsumerWidget {
  const _BookingCard({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serviceNames = booking.items.isNotEmpty
        ? booking.items.map((i) => i.service.title).join(', ')
        : 'Home Service';

    final first = booking.items.isNotEmpty ? booking.items.first.service : null;
    var imageUrl = first?.imageUrl;
    // While the catalog lookup for the package picture is still running we
    // show a shimmer tile — never the category icon, which used to flash
    // first and then swap to the real photo.
    var imageLoading = false;
    if (first != null && (imageUrl ?? '').trim().isEmpty) {
      final lookup = ref
          .watch(bookingItemImageProvider('${first.id}|${first.title}'));
      imageUrl = lookup.valueOrNull;
      imageLoading = lookup.isLoading;
    }

    const grey = AppColors.swatch6B7788;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue900.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => context.push('/bookings/${booking.id}', extra: booking),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: Request ID, flow tag, payment tag & status chip
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            booking.requestId,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: AppColors.navy,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceVariant,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              booking.isGroceryBooking ? 'GROCERY' : 'SERVICE',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: grey,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                          PaymentBadge(bookingPaymentState(booking)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    BookingStatusChip(status: booking.status, grocery: booking.isGroceryBooking),
                  ],
                ),
                if (booking.hasPendingReschedule) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7E6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.schedule_rounded, size: 14, color: Color(0xFF9A6700)),
                        SizedBox(width: 6),
                        Text(
                          'Reschedule requested - waiting for approval',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF9A6700)),
                        ),
                      ],
                    ),
                  ),
                ],
                // Cancelled by SEVONIQ / the service partner: say so, with their reason, right on the card.
                if (booking.cancelledByOthers) ...[
                  const SizedBox(height: 8),
                  _CancelledByNote(booking: booking),
                ],
                const SizedBox(height: 12),

                // Thumbnail + title / schedule / technician
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 68,
                        height: 68,
                        child: first == null
                            ? Container(
                                color: AppColors.surfaceVariant,
                                child: const Icon(
                                    Icons.home_repair_service_outlined,
                                    color: AppColors.textHint),
                              )
                            : imageLoading
                            ? const ShimmerBox(
                                width: 68, height: 68, borderRadius: 0)
                            : AppRemoteImage(
                                fallbackWidget: Container(
                                  width: 68,
                                  height: 68,
                                  color: AppColors.swatchE8EDF7,
                                  child: Icon(
                                    booking.isGroceryBooking
                                        ? Icons.shopping_basket_outlined
                                        : Icons.home_repair_service_outlined,
                                    color: AppColors.navy,
                                    size: 28,
                                  ),
                                ),
                                imageUrl: imageUrl,
                                rawPath: imageUrl,
                                title: first.title,
                                categoryName: first.categoryName,
                                slug: first.slug,
                                semanticIcon: ImageUrlHelper.mapCategoryIcon(
                                    first.categoryName, first.slug),
                                width: 68,
                                height: 68,
                                fit: BoxFit.cover,
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            serviceNames,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                              height: 1.25,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.calendar_today_outlined,
                                  size: 12.5, color: grey),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  formatDateString(booking.scheduledDate),
                                  style: const TextStyle(
                                      fontSize: 11.5, color: grey),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Icon(Icons.schedule,
                                  size: 12.5, color: grey),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  booking.scheduledTimeSlot,
                                  style: const TextStyle(
                                      fontSize: 11.5, color: grey),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          if (booking.technician != null) ...[
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                const Icon(Icons.person_outline,
                                    size: 13, color: AppColors.navy),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    '${booking.isGroceryBooking ? 'Delivery' : 'Tech'}: ${booking.technician!.name}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.navy,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, thickness: 1, color: AppColors.swatchEDF0F5),
                const SizedBox(height: 12),

                // Footer: price and available actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      bookingAmountLabel(booking),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.navy,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (booking.canTrack) ...[
                          OutlinedButton.icon(
                            onPressed: () {
                              // Grocery orders are tracked on their status page (no map).
                              if (booking.isGroceryBooking) {
                                context.push('/bookings/${booking.id}', extra: booking);
                                return;
                              }
                              final identifier = booking.trackingIdentifier ??
                                  '${booking.id}';
                              context.push('/track/$identifier',
                                  extra: booking);
                            },
                            icon: const Icon(Icons.location_on_outlined,
                                size: 14),
                            label: const Text('Track',
                                style: TextStyle(fontSize: 11.5)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.navy,
                              side: const BorderSide(color: AppColors.swatchD5DCE8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              minimumSize: const Size(0, 34),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        // A finished booking can be booked again in one tap (current price and slots are fetched fresh).
                        if ((booking.isCompleted || booking.isCancelled) && !booking.isGroceryBooking && booking.items.isNotEmpty) ...[
                          AgainButton(label: 'Book again', onPressed: () => openBookingAgain(context, booking)),
                          const SizedBox(width: 8),
                        ],
                        FilledButton(
                          onPressed: () =>
                              context.push('/bookings/${booking.id}'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.navy,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 4),
                            minimumSize: const Size(0, 34),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          child: const Text('Details',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Skeleton that mirrors [_BookingCard]'s layout while bookings first load.
class _CancelledByNote extends StatelessWidget {
  const _CancelledByNote({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final reason = (booking.cancellationReason ?? '').trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEC),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFFB42318)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: booking.cancelledByLabel ?? 'Booking cancelled',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (reason.isNotEmpty) TextSpan(text: ': $reason'),
              ]),
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFB42318), height: 1.3),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingCardSkeleton extends StatelessWidget {
  const _BookingCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue900.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerLine(width: 110, height: 12),
              ShimmerLine(width: 72, height: 22, borderRadius: 8),
            ],
          ),
          SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerBox(width: 68, height: 68, borderRadius: 14),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerLine(width: double.infinity, height: 13),
                    SizedBox(height: 7),
                    ShimmerLine(width: 150, height: 11),
                    SizedBox(height: 10),
                    ShimmerLine(width: 120, height: 10),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 12),
          Divider(height: 1, thickness: 1, color: AppColors.swatchEDF0F5),
          SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerLine(width: 70, height: 16),
              ShimmerLine(width: 78, height: 34, borderRadius: 20),
            ],
          ),
        ],
      ),
    );
  }
}
