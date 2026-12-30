import 'dart:async';

import 'package:flutter/material.dart';
import '../../../../core/refresh/refresh_runner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../domain/notification_models.dart';
import '../../domain/notification_providers.dart';
import '../../data/offers_repository.dart';
import '../widgets/offer_card.dart';
import '../../../../core/push/push_manager.dart' show pushRepositoryProvider;
import '../../../../core/utils/external_link.dart';
import '../../../../core/navigation/safe_back.dart';
import '../../../../shared/utils/date_utils.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../../shared/utils/app_toast.dart';

/// The customer's notification inbox (opened from the bell on Home).
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  String? _filter; // null = all

  static const _groups = <(String, String)>[('BOOKING', 'Bookings'), ('PAYMENT', 'Payments'), ('SUPPORT', 'Support'), ('OFFER', 'Offers')];

  /// Orders count as bookings; account notices are shown under All only.
  static String _group(String category) => category == 'ORDER' ? 'BOOKING' : category;

  @override
  void initState() {
    super.initState();
    // Fresh data every time the inbox is opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(notificationsControllerProvider.notifier).refresh(silent: true);
    });
  }

  Future<void> _open(CustomerNotification n) async {
    final controller = ref.read(notificationsControllerProvider.notifier);
    controller.markRead(n.id);
    final target = n.target;
    if (target == null || n.isExpired) return;
    final opened = await openNotificationLink(ref, context, target, claimExpiresAt: n.expiresAt);
    if (!opened && mounted) {
      AppToast.show(context, "There's nothing to open for this notification.", type: AppToastType.info);
    }
  }

  Future<void> _openOffer(CustomerOffer o) async {
    // Counted like a tap on the push.
    if (o.campaignId > 0) unawaited(ref.read(pushRepositoryProvider).reportOpened('${o.campaignId}', '${o.id}'));
    if (isExternalLink(o.route)) {
      await openExternalLink(o.route);
      return;
    }
    if (mounted) await openNotificationLink(ref, context, o.route.isEmpty ? '/offers' : o.route);
  }

  @override
  Widget build(BuildContext context) {
    final offers = ref.watch(customerOffersProvider).valueOrNull ?? const <CustomerOffer>[];
    final state = ref.watch(notificationsControllerProvider);
    final controller = ref.read(notificationsControllerProvider.notifier);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
        tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.navy),
          onPressed: () => context.goBack(),
        ),
        title: const Text(
          'Notifications',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy),
        ),
        actions: [
          if (state.unreadCount > 0)
            TextButton(
              onPressed: controller.markAllRead,
              child: const Text('Mark all read', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => RefreshRunner.run(context, [
          () => controller.refresh(silent: true),
          () async => ref.invalidate(customerOffersProvider),
        ]),
        child: Builder(builder: (context) {
          if (!state.loadedOnce && state.isLoading) {
            return ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
              children: List.generate(
                7,
                (_) => const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShimmerCircle(size: 40),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerLine(width: 160, height: 13),
                            SizedBox(height: 8),
                            ShimmerLine(height: 11),
                            SizedBox(height: 6),
                            ShimmerLine(width: 90, height: 10),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          if (state.items.isEmpty && offers.isEmpty) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.6,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            state.error != null
                                ? Icons.cloud_off_rounded
                                : Icons.notifications_none_rounded,
                            size: 54,
                            color: AppColors.textHint,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            state.error != null ? "Couldn't load notifications" : "You're all caught up",
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            state.error ??
                                'Booking updates, appointment openings and offers will show up here.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                          if (state.error != null) ...[
                            const SizedBox(height: 14),
                            OutlinedButton(
                              onPressed: () => controller.refresh(),
                              child: const Text('Try again'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          }
          final shown = _filter == null ? state.items : state.items.where((n) => _group(n.category) == _filter).toList();
          // Offers have their own tab. With no other notifications at all they also fill the first one.
          final shownOffers = _filter == 'OFFER' || (_filter == null && state.items.isEmpty) ? offers : const <CustomerOffer>[];
          int unread(String group) => state.items.where((n) => !n.isRead && _group(n.category) == group).length;
          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(12, 8, 12, 24 + MediaQuery.paddingOf(context).bottom),
            itemCount: 1 + shownOffers.length + (shown.isEmpty && shownOffers.isEmpty ? 1 : shown.length),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              if (i == 0) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final g in [(null as String?, 'All'), ..._groups])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: PressScale(
                          child: ChoiceChip(
                            key: Key('filter_${g.$1 ?? 'all'}'),
                            label: Text(g.$1 != null && unread(g.$1!) > 0 ? '${g.$2} (${unread(g.$1!)})' : g.$2),
                            selected: _filter == g.$1,
                            selectedColor: AppColors.navy,
                            labelStyle: TextStyle(color: _filter == g.$1 ? Colors.white : AppColors.navy, fontWeight: FontWeight.w700, fontSize: 12.5),
                            onSelected: (_) => setState(() => _filter = g.$1),
                          ),
                        ),
                      ),
                  ]),
                );
              }
              if (i <= shownOffers.length) {
                final o = shownOffers[i - 1];
                return FadeSlideIn(key: ValueKey('offer-${o.id}'), index: i, child: OfferCard(offer: o, onTap: () => _openOffer(o)));
              }
              if (shown.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: FadeSlideIn(
                    child: Center(
                      child: Text('Nothing here yet.', style: TextStyle(color: AppColors.textSecondary)),
                    ),
                  ),
                );
              }
              final n = shown[i - 1 - shownOffers.length];
              return FadeSlideIn(
                key: ValueKey('n-${n.id}'),
                index: i,
                child: _NotificationTile(notification: n, onTap: () => _open(n)),
              );
            },
          );
        }),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onTap});

  final CustomerNotification notification;
  final VoidCallback onTap;

  ({IconData icon, Color color}) get _style {
    final color = switch (notification.level) {
      'SUCCESS' => AppColors.groceryGreen,
      'WARNING' => AppColors.warning,
      'CRITICAL' => AppColors.error,
      _ => AppColors.serviceBlue,
    };
    final icon = switch (notification.category) {
      'BOOKING' => Icons.event_available_rounded,
      'ORDER' => Icons.shopping_bag_rounded,
      'PAYMENT' => Icons.account_balance_wallet_rounded,
      'SUPPORT' => Icons.support_agent_rounded,
      'ACCOUNT' => Icons.shield_rounded,
      'OFFER' => Icons.local_offer_rounded,
      _ => Icons.notifications_rounded,
    };
    return (icon: icon, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final style = _style;
    final expired = n.isExpired;
    final showAction = n.actionLabel.isNotEmpty && n.target != null && !expired;

    return Opacity(
      opacity: expired ? 0.6 : 1,
      child: PressScale(
        scale: 0.985,
        child: Material(
        color: n.isRead ? Colors.white : const Color(0xFFF1F7FF),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: n.requiresAction && !expired ? style.color.withValues(alpha: 0.5) : AppColors.border,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: style.color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(style.icon, size: 21, color: style.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              n.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: n.isRead ? FontWeight.w700 : FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                          if (!n.isRead)
                            const Padding(
                              padding: EdgeInsets.only(left: 8, top: 4),
                              child: PulseDot(size: 8, color: AppColors.primary),
                            ),
                        ],
                      ),
                      if (n.body.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          n.body,
                          style: const TextStyle(
                              fontSize: 12, height: 1.35, color: AppColors.textSecondary),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            expired ? 'Expired' : _ago(n.createdAt),
                            style: TextStyle(
                              fontSize: 11,
                              color: expired ? AppColors.error : AppColors.textHint,
                              fontWeight: expired ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          if (n.requiresAction && !expired && n.expiresAt != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              '· ${_left(n.expiresAt!)}',
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w700, color: style.color),
                            ),
                          ],
                        ],
                      ),
                      if (showAction) ...[
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: onTap,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                          ),
                          child: Text(n.actionLabel),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    if (d.inDays < 7) return '${d.inDays} d ago';
    return formatDmy(t);
  }

  static String _left(DateTime t) {
    final d = t.difference(DateTime.now());
    if (d.inMinutes < 1) return 'less than a minute left';
    if (d.inMinutes < 60) return '${d.inMinutes} min left';
    return '${d.inHours} h left';
  }
}
