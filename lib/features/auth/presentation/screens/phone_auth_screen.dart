import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../config/env.dart';
import '../../../../routing/app_router.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/input_validators.dart';
import '../../../../shared/widgets/sevo_logo.dart';
import '../../domain/auth_models.dart';
import '../../domain/auth_notifier.dart';

/// How the customer is signing in. Mobile number + SMS code is the only main way (new numbers get an account
/// automatically); the email code is the fallback when the SMS does not arrive. Password login was removed from the
/// screen on purpose.
enum _LoginMode { mobile, email }

/// Log in or sign up. One job per screen: type a mobile number, get a six-digit code.
/// (Class name kept so the existing '/login' route and imports keep working.)
class PhoneAuthScreen extends ConsumerStatefulWidget {
  const PhoneAuthScreen({super.key});

  @override
  ConsumerState<PhoneAuthScreen> createState() => _PhoneAuthScreenState();
}

class _PhoneAuthScreenState extends ConsumerState<PhoneAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  _LoginMode _mode = _LoginMode.mobile;
  bool _loading = false;

  /// The last problem, shown right under the field it belongs to (not as a pop-up that covers the page).
  String? _error;

  /// The SMS could not be sent (provider down, number blocked): the email option is then offered right away.
  bool _smsFailed = false;

  bool get _phoneOk => RegExp(r'^[6-9][0-9]{9}$').hasMatch(_phone.text.trim());
  bool get _emailOk => InputValidators.email(_email.text.trim()) == null;

  @override
  void initState() {
    super.initState();
    _phone.addListener(_onTyping);
    _email.addListener(_onTyping);
  }

  void _onTyping() {
    // Typing again dismisses the old error; the button follows whether the input is complete.
    if (!mounted) return;
    setState(() => _error = null);
  }

  @override
  void dispose() {
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _switchTo(_LoginMode mode) {
    FocusScope.of(context).unfocus();
    _formKey.currentState?.reset();
    setState(() {
      _mode = mode;
      _error = null;
    });
  }

  void _openOtp(String identifier, String channel, int resendAfterSeconds) {
    final args = OtpVerifyArgs(identifier: identifier, channel: channel, resendAfterSeconds: resendAfterSeconds);
    context.push(
      Uri(path: AppRoutes.otpVerify, queryParameters: {
        'identifier': identifier,
        'channel': channel,
        'resend_after': resendAfterSeconds.toString(),
      }).toString(),
      extra: args,
    );
  }

  /// Sends the SMS code to the typed mobile number, then opens the code screen.
  Future<void> _sendSms() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    final number = _phone.text.trim();
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _smsFailed = false;
      _error = null;
    });
    final result = await ref.read(authProvider.notifier).requestOtp(identifier: number, channel: 'phone');
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.error != null) {
      HapticFeedback.mediumImpact();
      setState(() {
        _error = result.error!;
        // A rate-limit message ("wait 42 seconds") is not an SMS outage; anything else offers the email route.
        _smsFailed = !result.error!.toLowerCase().contains('wait');
      });
      return;
    }
    _openOtp(number, 'phone', result.resendAfterSeconds);
  }

  /// Sends the code to the typed email address, then opens the code screen.
  Future<void> _sendEmail() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    final email = _email.text.trim();
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ref.read(authProvider.notifier).requestOtp(identifier: email, channel: 'email');
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.error != null) {
      HapticFeedback.mediumImpact();
      setState(() => _error = result.error!);
      return;
    }
    _openOtp(email, 'email', result.resendAfterSeconds);
  }

  // ── Small building blocks ───────────────────────────────────────────────────

  Widget _primaryButton(String label, VoidCallback? onPressed) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: _loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          disabledBackgroundColor: _loading ? AppColors.navy : AppColors.navy.withValues(alpha: 0.28),
          disabledForegroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
        child: _loading
            ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
            : Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.2)),
      ),
    );
  }

  Widget _linkButton(String label, VoidCallback onPressed) {
    return Center(
      child: TextButton(
        onPressed: _loading ? null : onPressed,
        style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
        child: Text(label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.navy)),
      ),
    );
  }

  OutlineInputBorder _fieldBorder(Color c, [double w = 1.2]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: w));

  InputDecoration _fieldDecoration({required String hint, Widget? prefix}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400, letterSpacing: 0, color: AppColors.textHint),
      counterText: '',
      filled: true,
      fillColor: AppColors.surfaceVariant,
      prefixIcon: prefix,
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: _fieldBorder(AppColors.border),
      enabledBorder: _fieldBorder(_error != null ? AppColors.error : AppColors.border, _error != null ? 1.6 : 1.2),
      focusedBorder: _fieldBorder(_error != null ? AppColors.error : AppColors.navy, 1.8),
      errorBorder: _fieldBorder(AppColors.error),
      focusedErrorBorder: _fieldBorder(AppColors.error, 1.8),
    );
  }

  /// A problem, in plain words, right under the field.
  Widget _errorNote(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.35)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 18, color: AppColors.error),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.navy, height: 1.35, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }

  Widget _heading(String title, String subtitle) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.navy, letterSpacing: -0.6, height: 1.1)),
      const SizedBox(height: 10),
      Text(subtitle, style: const TextStyle(fontSize: 15, color: AppColors.textSecondary, height: 1.45)),
    ]);
  }

  // ── Forms ───────────────────────────────────────────────────────────────────

  List<Widget> _mobileForm() {
    return [
      _heading('Log in or sign up', 'Enter your mobile number. We will text you a 6-digit code.'),
      const SizedBox(height: 28),
      TextFormField(
        key: const ValueKey('phone_input_field'),
        controller: _phone,
        autofocus: true,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.telephoneNumberNational],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
        onFieldSubmitted: (_) => _phoneOk ? _sendSms() : null,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: AppColors.navy),
        cursorColor: AppColors.navy,
        decoration: _fieldDecoration(
          hint: 'Mobile number',
          prefix: Padding(
            padding: const EdgeInsets.only(left: 16, right: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('🇮🇳', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              const Text('+91', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.navy)),
              const SizedBox(width: 12),
              Container(width: 1, height: 24, color: AppColors.border),
            ]),
          ),
        ),
        validator: (v) =>
            RegExp(r'^[6-9][0-9]{9}$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid 10-digit mobile number',
      ),
      if (_error != null) _errorNote(_error!),
      if (_smsFailed && _error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _loading ? null : () => _switchTo(_LoginMode.email),
              icon: const Icon(Icons.email_outlined, size: 18, color: AppColors.navy),
              label: const Text('Get the code by email instead',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.navy)),
            ),
          ),
        ),
      const SizedBox(height: 18),
      _primaryButton('Continue', _phoneOk ? _sendSms : null),
      const SizedBox(height: 14),
      const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.lock_outline_rounded, size: 14, color: AppColors.textHint),
        SizedBox(width: 6),
        Flexible(
          child: Text('We only use your number to verify it is you.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        ),
      ]),
    ];
  }

  List<Widget> _emailForm() {
    return [
      _heading('Get a code by email', 'We will email you a 6-digit code. Use this if the SMS does not reach you.'),
      const SizedBox(height: 28),
      TextFormField(
        key: const ValueKey('email_input_field'),
        controller: _email,
        autofocus: true,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.email],
        onFieldSubmitted: (_) => _emailOk ? _sendEmail() : null,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.navy),
        cursorColor: AppColors.navy,
        decoration: _fieldDecoration(
          hint: 'Email address',
          prefix: const Padding(
            padding: EdgeInsets.only(left: 16, right: 12),
            child: Icon(Icons.email_outlined, size: 20, color: AppColors.navy),
          ),
        ),
        validator: (v) => InputValidators.email((v ?? '').trim()),
      ),
      if (_error != null) _errorNote(_error!),
      const SizedBox(height: 18),
      _primaryButton('Send code', _emailOk ? _sendEmail : null),
    ];
  }

  Widget _footer() {
    return Column(children: [
      if (_mode == _LoginMode.mobile) ...[
        _linkButton('Use email instead', () => _switchTo(_LoginMode.email)),
        const SizedBox(height: 4),
        _linkButton('Continue as Guest', () => context.go(AppRoutes.home)),
      ] else
        _linkButton('Use mobile number instead', () => _switchTo(_LoginMode.mobile)),
      const SizedBox(height: 14),
      RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.5),
          children: [
            const TextSpan(text: 'By continuing, you agree to our '),
            TextSpan(
              text: 'Privacy Policy',
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.navy, decoration: TextDecoration.underline),
              recognizer: TapGestureRecognizer()
                ..onTap = () => launchUrl(Uri.parse(Env.privacyPolicyUrl), mode: LaunchMode.externalApplication),
            ),
          ],
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final form = _mode == _LoginMode.mobile ? _mobileForm() : _emailForm();
    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.navy),
          onPressed: () {
            if (_mode != _LoginMode.mobile) {
              _switchTo(_LoginMode.mobile);
            } else if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.home);
            }
          },
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              // The footer sits at the bottom of the screen when there is room, and scrolls up with the keyboard when
              // there is not, so there is no big empty white gap under a short form.
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [AppColors.primaryLight, Colors.white],
                          ),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Center(child: SevoLogo(height: 26)),
                      ),
                      const SizedBox(height: 28),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: KeyedSubtree(
                          key: ValueKey(_mode),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: form),
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: 24),
                      _footer(),
                    ],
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
