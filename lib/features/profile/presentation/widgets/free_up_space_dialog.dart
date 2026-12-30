import 'package:flutter/material.dart';

import '../../../../core/storage/app_cache.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_toast.dart';

/// "860 KB", "34 MB", "1.2 GB".
String readableSize(int bytes) {
  const kb = 1024, mb = kb * 1024, gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  return '${(bytes / kb).ceil()} KB';
}

/// Lets the customer remove what the app saved only to be fast. Nothing of their own goes with it.
Future<void> showFreeUpSpaceDialog(BuildContext context) async {
  final size = AppCache.instance.size();
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Free up space', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FutureBuilder<int>(
            future: size,
            builder: (_, s) => Text(
              s.hasData ? 'Saved pictures and pages: ${readableSize(s.data!)}' : 'Saved pictures and pages: checking…',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Your login, cart, addresses and orders stay as they are. Pictures load again as you browse, which uses some mobile data.',
            style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Free up')),
      ],
    ),
  );
  if (yes != true) return;
  await AppCache.instance.clearEverything();
  if (context.mounted) AppToast.show(context, 'Done. The app has more room again.', type: AppToastType.success);
}
