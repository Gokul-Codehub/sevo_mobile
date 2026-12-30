import '../../domain/auth_return.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../routing/app_router.dart';
import '../../../../shared/theme/app_colors.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../booking/domain/cart_notifier.dart';
import '../../domain/auth_notifier.dart';
import '../../domain/otp_autofill.dart';
import '../../../../shared/utils/app_toast.dart';

/// Screen 5: OTP Verification
/// 6 individual rounded digit boxes with countdown timer and navy Verify CTA matching reference screen 5.
class OtpVerifyScreen extends ConsumerStatefulWidget {
  const OtpVerifyScreen({
    super.key,
    required this.identifier,
    required this.channel,
    this.resendAfterSeconds = 60,
    this.signup = false,
  });

  final String identifier;
  final String channel;
  final int resendAfterSeconds;

  /// True when this code finishes a new-account signup (email + password).
  final bool signup;

  @override
  ConsumerState<OtpVerifyScreen> createState() => _OtpVerifyScreenState();
}

class _OtpVerifyScreenState extends ConsumerState<OtpVerifyScreen> {
  /// One field for the whole code (6 digits). Typing, pasting and SMS autofill all land here.
  final TextEditingController _code = TextEditingController();
  final FocusNode _codeFocus = FocusNode();

  bool _isLoading = false;

  /// Wrong code / refused sign-in, shown under the boxes (not as a pop-up covering the page).
  String? _error;
  int _secondsRemaining = 30;
  Timer? _timer;
  StreamSubscription<String>? _autofillSub;

  /// Kept from the start: `ref` can no longer be used once the page is closing (dispose).
  late final OtpAutofill _autofill;

  @override
  void initState() {
    super.initState();
    _autofill = ref.read(otpAutofillProvider);
    _startCountdown();
    // Open the keyboard once the page has finished sliding in. `autofocus` alone often loses to the page transition
    // (the previous screen had just dropped its focus), so the keyboard never appeared.
    WidgetsBinding.instance.addPostFrameCallback((_) => _showKeyboard(delay: const Duration(milliseconds: 380)));
    // Fills the boxes by itself when an SMS code reader is connected (see otp_autofill.dart). Until then the
    // stream is empty and the code is typed, pasted, or taken from the keyboard's suggestion.
    _startAutofill();
  }

  Future<void> _showKeyboard({Duration delay = Duration.zero}) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (!mounted) return;
    _codeFocus.requestFocus();
    try {
      await SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } catch (_) {
      // best-effort: the field itself still takes focus
    }
  }

  bool get _isSmsChannel => widget.channel == 'phone' || widget.channel == 'sms';

  /// Starts reading the SMS code (mobile-number sign-in only; an emailed code never arrives by SMS). Called again after
  /// "Resend", because each reading catches one message.
  void _startAutofill() {
    _autofillSub?.cancel();
    _autofillSub = null;
    if (!_isSmsChannel || widget.signup) return;
    _autofillSub = _autofill.listen().listen((code) {
      if (!mounted || _isLoading || code.length != 6) return;
      _fillCode(code);
    });
  }

  /// Keeps only digits, clears an old error, and signs in by itself as soon as the sixth digit is in.
  void _onCodeChanged(String value) {
    if (_error != null) setState(() => _error = null);
    if (mounted) setState(() {});
    if (value.length == 6 && !_isLoading) {
      _codeFocus.unfocus();
      _handleVerify();
    }
  }

  /// A code that arrived by SMS autofill.
  void _fillCode(String code) {
    final digits = code.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length != 6) return;
    _code.text = digits;
    _code.selection = const TextSelection.collapsed(offset: 6);
    _onCodeChanged(digits);
  }

  void _startCountdown() {
    _secondsRemaining = widget.resendAfterSeconds;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        setState(() => _secondsRemaining--);
      } else {
        timer.cancel();
      }
    });
  }

  String _formatTimer(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _getOtpCode() {
    return _code.text.trim();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _autofillSub?.cancel();
    _autofill.stop();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _handleVerify() async {
    final otp = _getOtpCode();
    if (otp.length != 6) {
      AppHaptics.light();
      AppToast.show(context, 'Please enter the 6-digit code we sent you.', type: AppToastType.info);
      return;
    }

    AppHaptics.success();
    setState(() => _isLoading = true);

    final result = widget.signup
        ? await ref.read(authProvider.notifier).verifySignup(email: widget.identifier, otp: otp)
        : await ref.read(authProvider.notifier).verifyOtp(
              identifier: widget.identifier,
              otp: otp,
              channel: widget.channel,
            );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result.error != null) {
      // Wrong or expired code: say so under the boxes, empty them and start again from the first one.
      AppHaptics.light();
      _code.clear();
      setState(() => _error = result.error!);
      _codeFocus.requestFocus();
    } else {
      final user = ref.read(currentUserProvider);
      // Email sign-ins must also give a mobile number (QA CME07 - same rule as
      // the web app's sign-in flow), so they go through profile completion too.
      // A new email+password signup already gave name and mobile number, so it skips profile completion.
      if (!widget.signup &&
          (result.isNewUser ||
              (user != null && (!user.isProfileComplete || !user.hasMobileNumber)))) {
        context.pushReplacement(AppRoutes.profileComplete);
      } else {
        final pendingAction = ref.read(pendingActionProvider);
        if (pendingAction != null) {
          ref.read(returnAfterLoginProvider.notifier).state = false;
          ref.read(pendingActionProvider.notifier).clear();
          ref.read(cartProvider.notifier).addService(
                pendingAction.service,
                quantity: pendingAction.quantity,
                notes: pendingAction.notes,
              );

          if (pendingAction.actionType == PendingCartActionType.buy) {
            context.go(AppRoutes.cart);
          } else {
            final messenger = ScaffoldMessenger.maybeOf(context);
            if (messenger != null) {
              messenger.clearSnackBars();
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    '${pendingAction.service.title} added to cart',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11.5,
                    ),
                  ),
                  backgroundColor: AppColors.primary,
                  duration: const Duration(milliseconds: 1400),
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              );
            }
            final returnTarget = pendingAction.returnPath ?? AppRoutes.home;
            context.go(returnTarget);
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Row(
                children: [
                  CelebrationBurst(
                    size: 28,
                    child: Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                  ),
                  SizedBox(width: 10),
                  Text('Welcome back! You are signed in.'),
                ],
              ),
              backgroundColor: AppColors.success,
            ),
          );
          finishSignIn(context, ref);
        }
      }
    }
  }

  Future<void> _handleResendOtp() async {
    if (_secondsRemaining > 0) return;

    // Fixed 2026-10-08 ("once the user clicks resend OTP the older enterd
    // one should be cleared and let the user to enter newly"): the 6 boxes
    // used to keep whatever digits were typed for the OLD code, so after a
    // resend the customer either had to notice and manually clear each box
    // themselves, or risked submitting a mix of old-code leftovers and the
    // new code's digits. Clear every box and send focus back to the first
    // one, exactly like a fresh arrival at this screen.
    _code.clear();
    _codeFocus.requestFocus();

    setState(() => _isLoading = true);

    final result = widget.signup
        ? await ref.read(authProvider.notifier).resendSignup(email: widget.identifier)
        : await ref.read(authProvider.notifier).requestOtp(
              identifier: widget.identifier,
              channel: widget.channel,
            );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result.error != null) {
      setState(() => _error = result.error!);
    } else {
      setState(() => _error = null);
      _startCountdown();
      _startAutofill();
      AppToast.show(context, 'A new code is on its way.', type: AppToastType.success);
    }
  }

  /// The single 6-digit field: big spaced digits, six dots while empty.
  Widget _codeField() {
    final hasError = _error != null;
    final filled = _code.text.isNotEmpty;
    final Color border = hasError ? AppColors.error : (filled ? AppColors.navy : AppColors.border);
    return TextFormField(
      controller: _code,
      focusNode: _codeFocus,
      onTap: () => _showKeyboard(),
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      textInputAction: TextInputAction.done,
      maxLength: 6,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
      cursorColor: AppColors.navy,
      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.navy, letterSpacing: 14, height: 1.1),
      // Lets the keyboard offer the code from the SMS (Gboard / iOS), no permission needed.
      autofillHints: const [AutofillHints.oneTimeCode],
      onChanged: _onCodeChanged,
      onFieldSubmitted: (_) => _code.text.length == 6 && !_isLoading ? _handleVerify() : null,
      decoration: InputDecoration(
        counterText: '',
        hintText: '\u25CF\u25CF\u25CF\u25CF\u25CF\u25CF',
        hintStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w400, color: Color(0xFFCBD5E1), letterSpacing: 16),
        filled: true,
        fillColor: hasError ? AppColors.error.withValues(alpha: 0.05) : AppColors.surfaceVariant,
        contentPadding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border, width: 1.4)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border, width: 1.4)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: hasError ? AppColors.error : AppColors.navy, width: 2)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSms = _isSmsChannel;
    final displayPhone = isSms ? '+91 ${widget.identifier}' : widget.identifier;
    final complete = _getOtpCode().length == 6;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.navy),
          onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.login),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
          child: FadeSlideIn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Icon badge, title, and where the code went (with a way to correct it) ──
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(16)),
                  child: Icon(isSms ? Icons.sms_outlined : Icons.mark_email_unread_outlined, color: AppColors.navy, size: 26),
                ),
                const SizedBox(height: 18),
                Text(
                  isSms ? 'Verify your number' : 'Verify your email',
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.navy, letterSpacing: -0.6, height: 1.1),
                ),
                const SizedBox(height: 10),
                Text(
                  isSms ? 'We sent a 6-digit code by SMS to' : 'We sent a 6-digit code by email to',
                  style: const TextStyle(fontSize: 15, color: AppColors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(displayPhone,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.navy)),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => context.canPop() ? context.pop() : context.go(AppRoutes.login),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Text('Change',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.primary, decoration: TextDecoration.underline)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),

                // ── One field, six digits ──
                _codeField(),

                // ── Problem, right under the boxes ──
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topCenter,
                  child: _error == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 14),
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
                                child: Text(_error!,
                                    style: const TextStyle(fontSize: 13, color: AppColors.navy, height: 1.35, fontWeight: FontWeight.w600)),
                              ),
                            ]),
                          ),
                        ),
                ),
                const SizedBox(height: 22),

                // ── Verify (waits until all 6 digits are in) ──
                AttentionPulse(
                  enabled: !_isLoading && complete,
                  maxScale: 1.02,
                  child: PressScale(
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: (_isLoading || !complete) ? null : _handleVerify,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: _isLoading ? AppColors.navy : AppColors.navy.withValues(alpha: 0.28),
                          disabledForegroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                        child: _isLoading
                            ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                            : const Text('Verify', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.2)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // ── One line for resend: a countdown, then a real button ──
                Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: _secondsRemaining > 0
                        ? Row(
                            key: const ValueKey('wait'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.timer_outlined, size: 16, color: AppColors.textSecondary),
                              const SizedBox(width: 6),
                              Text('Resend code in ${_formatTimer(_secondsRemaining)}',
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                            ],
                          )
                        : Row(
                            key: const ValueKey('ready'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text("Didn't get it? ", style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
                              TextButton(
                                onPressed: _isLoading ? null : _handleResendOtp,
                                style: TextButton.styleFrom(minimumSize: const Size(48, 44), padding: const EdgeInsets.symmetric(horizontal: 8)),
                                child: const Text('Resend code',
                                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.navy)),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
