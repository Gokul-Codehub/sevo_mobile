import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/input_validators.dart';
import '../../domain/auth_notifier.dart';

/// The customer's mobile number for a booking or order. A customer who signed in with an email may not have one yet:
/// it is asked for here, saved to the profile, and returned. Null = the customer closed the sheet, so do not book.
///
/// Technicians and riders call this number. Never book with a made-up one.
Future<String?> ensureMobileNumber(BuildContext context, WidgetRef ref) async {
  final user = ref.read(currentUserProvider);
  if (user != null && user.hasMobileNumber) return user.phone;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => const MobileNumberSheet(),
  );
}

class MobileNumberSheet extends ConsumerStatefulWidget {
  const MobileNumberSheet({super.key});

  @override
  ConsumerState<MobileNumberSheet> createState() => _MobileNumberSheetState();
}

class _MobileNumberSheetState extends ConsumerState<MobileNumberSheet> {
  final _phone = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final phone = _phone.text.trim();
    final problem = InputValidators.indianMobile(phone);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    // The server refuses a number that belongs to another account; its message is shown under the field.
    final error = await ref.read(authProvider.notifier).saveMobileNumber(phone);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(phone);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 22, 20, 20 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Add your mobile number', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.navy)),
          const SizedBox(height: 6),
          const Text(
            'The technician or delivery partner calls this number to reach you.',
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phone,
            autofocus: true,
            enabled: !_saving,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            inputFormatters: [IndianMobileFormatter()],
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Mobile number',
              prefixText: '+91 ',
              prefixIcon: const Icon(Icons.phone_outlined),
              errorText: _error,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save and continue'),
            ),
          ),
        ],
      ),
    );
  }
}
