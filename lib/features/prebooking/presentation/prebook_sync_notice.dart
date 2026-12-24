import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/app_toast.dart';
import '../domain/prebooking_cart.dart';

/// Call at the top of a screen's build: tells the customer, once, when the admin's list changed their Pre Booking basket
/// (an item left it, or a price was updated).
void showPreBookSyncNotice(BuildContext context, WidgetRef ref) {
  if (ref.watch(preBookSyncNoticeProvider) == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final message = ref.read(preBookSyncNoticeProvider);
    if (message == null) return; // another open screen has already shown it
    ref.read(preBookSyncNoticeProvider.notifier).state = null;
    AppToast.show(context, message, type: AppToastType.info);
  });
}
