import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/state_widgets.dart';
import '../../orders/presentation/grocery_orders_screens.dart' show PreBookingCard;
import '../data/prebooking_models.dart';
import '../data/prebooking_repository.dart';


/// Set to true to open the Bookings & Orders page on its "Pre-bookings" pill (from the Pre Booking screens).
final openPreBookingsFilterProvider = StateProvider<bool>((ref) => false);

/// Opens Bookings & Orders on the Pre-bookings pill.
void openMyPreBookings(BuildContext context, WidgetRef ref) {
  ref.read(openPreBookingsFilterProvider.notifier).state = true;
  context.go('/bookings');
}

/// Pre-bookings inside Bookings & Orders. [active] true = still in progress, false = finished (fulfilled / rejected /
/// cancelled). [query] is the page's search text.
class PreBookingsView extends ConsumerWidget {
  const PreBookingsView({super.key, required this.active, this.query = ''});
  final bool active;
  final String query;

  /// [hideOrderNumbers]: Pre Bookings whose delivery order is one of these are left out (the order stands in for them).
  static List<PreBooking> select(List<PreBooking> all, {required bool active, String query = '', Set<String> hideOrderNumbers = const {}}) {
    final q = query.trim().toLowerCase();
    return all.where((b) {
      if (hideOrderNumbers.contains(b.fulfilledOrderNumber)) return false;
      if (b.isActive != active) return false;
      if (q.isEmpty) return true;
      final hay = [b.orderNumber, b.statusLabel, b.slotWindow, 'pre booking prebooking pre-order preorder pre order', for (final i in b.items) i.title].join(' ').toLowerCase();
      return q.split(RegExp(r'\s+')).every(hay.contains);
    }).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myPreBookingsProvider);
    Future<void> reload() async {
      ref.invalidate(myPreBookingsProvider);
      await ref.read(myPreBookingsProvider.future).catchError((_) => <PreBooking>[]);
    }

    return async.when(
      skipLoadingOnReload: true,
      loading: () => const LoadingState(),
      error: (e, _) => ErrorState.from(e, onRetry: () => ref.invalidate(myPreBookingsProvider)),
      data: (all) {
        final list = select(all, active: active, query: query);
        if (list.isEmpty) {
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(children: [
              const SizedBox(height: 80),
              EmptyState(
                icon: Icons.event_available_outlined,
                title: active ? 'No active pre-orders' : 'No past pre-orders',
                body: active ? 'Order vegetables and fruits ahead and pick your delivery slot.' : 'Your fulfilled or cancelled pre-orders will appear here.',
                actionLabel: active ? 'Pre-order now' : null,
                onAction: active ? () => context.push('/prebooking') : null,
              ),
            ]),
          );
        }
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => PreBookingCard(b: list[i]),
          ),
        );
      },
    );
  }
}
