import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navigation/safe_back.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/app_toast.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../notifications/data/offers_repository.dart';

/// Notification settings -> Choose your offers: subjects, how often, language and reminders.
class OfferPreferencesScreen extends ConsumerStatefulWidget {
  const OfferPreferencesScreen({super.key});

  @override
  ConsumerState<OfferPreferencesScreen> createState() => _OfferPreferencesScreenState();
}

class _OfferPreferencesScreenState extends ConsumerState<OfferPreferencesScreen> {
  OfferPreferences? _saved; // the server's answer to the last change
  bool _busy = false;

  Future<void> _change(Map<String, Object> changes) async {
    AppHaptics.selection();
    setState(() => _busy = true);
    final now = await ref.read(offersRepositoryProvider).save(changes);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _saved = now ?? _saved;
    });
    if (now == null) AppToast.show(context, 'Could not save that change. Check your connection.', type: AppToastType.error);
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy)),
      );

  Widget _switch({required String title, String? hint, required bool value, required ValueChanged<bool> onChanged}) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeThumbColor: AppColors.navy,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: hint == null ? null : Text(hint, style: const TextStyle(fontSize: 12)),
        value: value,
        onChanged: _busy ? null : onChanged,
      );

  Widget _form(OfferPreferences p) => ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          _heading('Send me offers about'),
          for (final t in p.topics)
            _switch(
              title: t.name,
              value: !p.mutedTopics.contains(t.key),
              onChanged: (on) => _change({'muted_topics': [for (final k in {...p.mutedTopics, if (!on) t.key}) if (!on || k != t.key) k]}),
            ),
          _heading('How often'),
          _switch(title: 'Fewer offers', hint: 'At most one every three days', value: p.fewer, onChanged: (on) => _change({'frequency': on ? 'less' : 'normal'})),
          _heading('Reminders'),
          _switch(title: 'Items left in my cart', value: p.cartReminders, onChanged: (on) => _change({'cart_reminders': on})),
          _switch(title: 'Price drops and back in stock', value: p.priceAlerts, onChanged: (on) => _change({'stock_price_alerts': on})),
          _heading('Language of offers'),
          Wrap(spacing: 8, children: [
            for (final l in p.languages)
              ChoiceChip(
                label: Text(l.name),
                selected: p.language == l.code,
                selectedColor: AppColors.navy,
                labelStyle: TextStyle(color: p.language == l.code ? Colors.white : AppColors.navy, fontWeight: FontWeight.w700, fontSize: 12.5),
                onSelected: _busy || p.language == l.code ? null : (_) => _change({'language': l.code}),
              ),
          ]),
          const Padding(
            padding: EdgeInsets.only(top: 14),
            child: Text('Updates about your orders and bookings always reach you.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(offerPreferencesProvider);
    final p = _saved ?? loaded.valueOrNull;
    return Scaffold(
      backgroundColor: AppColors.swatchF6F8FA,
      appBar: AppBar(
        title: const Text('Choose your offers', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy, fontSize: 18)),
        leading: BackButton(onPressed: context.goBack),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.navy,
        elevation: 0,
      ),
      body: p != null
          ? _form(p)
          : loaded.isLoading
              ? const LoadingState()
              : Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('We could not load your choices.', style: TextStyle(color: AppColors.textSecondary)),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: () => ref.invalidate(offerPreferencesProvider), child: const Text('Try again')),
                  ]),
                ),
    );
  }
}
