import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/utils/app_logger.dart';
import '../data/auth_repository.dart';
import '../domain/auth_models.dart';

/// Auth state notifier — the single source of truth for authentication.
class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    _checkStoredSession();
    return const AuthLoading();
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  // ── Bootstrap ─────────────────────────────────────────────────────────────
  /// Checks stored session on app startup.
  ///
  /// The flow:
  ///   1. Read local secure storage — if no token or user, emit AuthUnauthenticated.
  ///   2. If token & user found, immediately emit AuthAuthenticated to prevent UI flicker
  ///      and allow instant offline/fast startup.
  ///   3. In the background, fetch the latest profile from /api/auth/me/ to sync user info.
  ///      If background sync fails due to network/offline, the authenticated session remains
  ///      intact. If token is expired, subsequent requests will trigger AuthInterceptor refresh.
  Future<void> _checkStoredSession() async {
    AppLogger.d('[P0-AUTH]', 'APP_START: checking stored session...');
    try {
      var user = await _repo.restoreSession();
      // One more look before declaring "signed out": a transient storage miss on cold start
      // must never flip a signed-in customer to the sign-in screen.
      if (user == null) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        user = await _repo.restoreSession();
      }
      if (user == null) {
        AppLogger.d('[P0-AUTH]', 'AUTH_STATE_AFTER: unauthenticated (no valid session in storage)');
        state = const AuthUnauthenticated();
        return;
      }

      // Immediately establish authenticated state from valid stored credentials.
      // Phone number is intentionally not logged — user id is enough to trace the flow.
      AppLogger.d('[P0-AUTH]', 'AUTH_STATE_AFTER: authenticated (user id=${user.id}, isGuest=${user.isGuest})');
      state = AuthAuthenticated(user: user);

      // Background profile revalidation (non-destructive)
      final updatedUser = await _repo.fetchProfile();
      if (updatedUser != null) {
        AppLogger.d('[P0-AUTH]', 'PROFILE_LOAD: updated profile from /api/auth/me/ (id=${updatedUser.id})');
        state = AuthAuthenticated(user: updatedUser);
      }
    } catch (e) {
      AppLogger.d('[P0-AUTH]', 'Session check error: $e');
      if (state is AuthLoading) {
        AppLogger.d('[P0-AUTH]', 'AUTH_STATE_AFTER: unauthenticated (fallback from loading)');
        state = const AuthUnauthenticated();
      }
    }
  }

  // ── OTP Request ───────────────────────────────────────────────────────────
  /// Requests an OTP. Returns (error: null, resendAfterSeconds: N) on success,
  /// (error: "message", resendAfterSeconds: 60) on failure.
  Future<({String? error, int resendAfterSeconds})> requestOtp({
    required String identifier,
    required String channel,
  }) async {
    final result = await _repo.requestOtp(
      identifier: identifier,
      channel: channel,
    );
    return switch (result) {
      Success(:final data) => (
          error: null,
          resendAfterSeconds: (data['resend_after_seconds'] as num?)?.toInt() ?? 60,
        ),
      Failure(:final error) => (
          error: error.message,
          // Fixed 2026-10-01: a too-soon resend hits the backend's rate
          // limit (RateLimitError, HTTP 429) and the real wait time comes
          // back as `resend_after_seconds` in the error body (see
          // ErrorInterceptor's `extra` map) — e.g. "wait 42s" rather than
          // always showing a flat 60s countdown no matter how long is
          // actually left.
          resendAfterSeconds: error is ValidationError
              ? (error.extra['resend_after_seconds'] as num?)?.toInt() ?? 60
              : 60,
        ),
    };
  }

  // ── OTP Verify ────────────────────────────────────────────────────────────
  /// Returns null error on success, error message on failure.
  Future<({String? error, bool isNewUser})> verifyOtp({
    required String identifier,
    required String otp,
    required String channel,
  }) async {
    final result = await _repo.verifyOtp(
      identifier: identifier,
      otp: otp,
      channel: channel,
    );
    switch (result) {
      case Success(:final data):
        await _repo.saveVerifyResult(data);
        state = AuthAuthenticated(user: data.user);
        return (error: null, isNewUser: data.isNewUser);
      case Failure(:final error):
        return (error: error.message, isNewUser: false);
    }
  }

  // ── Email + password accounts ─────────────────────────────────────────────
  int _resendSeconds(Object error) => error is ValidationError
      ? (error.extra['resend_after_seconds'] as num?)?.toInt() ?? 60
      : 60;

  /// Step 1 of signup: sends the email code. Success gives the masked email + resend wait.
  Future<({String? error, int resendAfterSeconds, String emailMasked})> signupRequest({
    required String fullName,
    required String email,
    required String mobile,
    required String password,
    required String confirmPassword,
  }) async {
    final result = await _repo.signupRequest(
      fullName: fullName,
      email: email,
      mobile: mobile,
      password: password,
      confirmPassword: confirmPassword,
    );
    return switch (result) {
      Success(:final data) => (
          error: null,
          resendAfterSeconds: (data['resend_after_seconds'] as num?)?.toInt() ?? 60,
          emailMasked: (data['email_masked'] ?? '').toString(),
        ),
      Failure(:final error) => (error: error.message, resendAfterSeconds: _resendSeconds(error), emailMasked: ''),
    };
  }

  /// Step 2 of signup: checks the code, creates the account and signs the customer in.
  Future<({String? error, bool isNewUser})> verifySignup({required String email, required String otp}) async {
    final result = await _repo.signupVerify(email: email, otp: otp);
    switch (result) {
      case Success(:final data):
        await _repo.saveVerifyResult(data);
        state = AuthAuthenticated(user: data.user);
        return (error: null, isNewUser: true);
      case Failure(:final error):
        return (error: error.message, isNewUser: false);
    }
  }

  Future<({String? error, int resendAfterSeconds})> resendSignup({required String email}) async {
    final result = await _repo.signupResend(email: email);
    return switch (result) {
      Success(:final data) => (error: null, resendAfterSeconds: (data['resend_after_seconds'] as num?)?.toInt() ?? 60),
      Failure(:final error) => (error: error.message, resendAfterSeconds: _resendSeconds(error)),
    };
  }

  /// Email / mobile / username + password. Returns null on success, else the message to show.
  Future<String?> passwordLogin({required String identifier, required String password}) async {
    final result = await _repo.passwordLogin(identifier: identifier, password: password);
    switch (result) {
      case Success(:final data):
        await _repo.saveVerifyResult(data);
        state = AuthAuthenticated(user: data.user);
        return null;
      case Failure(:final error):
        return error.message;
    }
  }

  /// For customers who have no password yet (older accounts). Returns null on success.
  Future<String?> setPassword({required String newPassword, required String confirmPassword}) async {
    final result = await _repo.setPassword(newPassword: newPassword, confirmPassword: confirmPassword);
    return switch (result) {
      Success() => null,
      Failure(:final error) => error.message,
    };
  }

  // ── Profile Complete / Edit ───────────────────────────────────────────────
  /// Used by both the post-signup "Complete Profile" screen and the
  /// Profile tab's "Edit Profile" sheet.
  ///
  /// Fixed 2026-10-01: this used to call AuthRepository.completeProfile(),
  /// which 400s for any customer with no phone on file (every email-only
  /// signup) — see the detailed note on AuthRepository.updateProfile. Now
  /// routes through that phone-agnostic endpoint instead, so entering a
  /// name here actually sticks instead of silently failing and leaving the
  /// screen showing the auto-generated `cust_...` username.
  Future<String?> completeProfile({required String name, String? email, String? phone}) async {
    final result = await _repo.updateProfile(
      name: name,
      email: email,
      phone: phone,
    );
    switch (result) {
      case Success(:final data):
        state = AuthAuthenticated(user: data);
        return null;
      case Failure(:final error):
        return error.message;
    }
  }

  /// Saves only the mobile number (a customer who signed in with an email and is about to book). Null = saved.
  Future<String?> saveMobileNumber(String phone) async {
    switch (await _repo.updateProfile(phone: phone)) {
      case Success(:final data):
        state = AuthAuthenticated(user: data);
        return null;
      case Failure(:final error):
        return error.message;
    }
  }

  // ── Update Avatar ─────────────────────────────────────────────────────────
  /// Uploads a new profile photo from a local file path. Returns null error
  /// on success, error message on failure — same contract as completeProfile.
  Future<String?> updateAvatar(String imagePath) async {
    final result = await _repo.updateAvatar(imagePath);
    switch (result) {
      case Success(:final data):
        state = AuthAuthenticated(user: data);
        return null;
      case Failure(:final error):
        return error.message;
    }
  }

  // ── Force unauthenticated (called by auth interceptor on refresh failure) ──
  void forceUnauthenticated() {
    // Only a signed-in customer has a session to lose; a guest's rejected request is not an "expiry".
    state = AuthUnauthenticated(sessionExpired: state is AuthAuthenticated);
  }

  // ── Logout ────────────────────────────────────────────────────────────────
  Future<void> logout() async {
    await _repo.logout();
    state = const AuthUnauthenticated();
  }

  // ── Delete Account ────────────────────────────────────────────────────────
  /// Sends the account-deletion confirmation code (see [AuthRepository.requestAccountDeletion]).
  Future<Result<DeletionCodeInfo>> requestAccountDeletion() => _repo.requestAccountDeletion();

  /// Confirms the deletion with the code. Only on success is the customer signed out locally.
  Future<Result<bool>> confirmAccountDeletion(String otp) async {
    final result = await _repo.confirmAccountDeletion(otp);
    if (result is Success<bool>) state = const AuthUnauthenticated();
    return result;
  }
}

// ── Providers ─────────────────────────────────────────────────────────────────
final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

/// Current authenticated user, or null if not logged in.
final currentUserProvider = Provider<UserProfile?>((ref) {
  return switch (ref.watch(authProvider)) {
    AuthAuthenticated(:final user) => user,
    _ => null,
  };
});

/// Whose personal lists to load: the signed-in customer's id, null for a guest. A provider that shows something personal
/// watches this, so it asks the server again the moment somebody signs in, and never keeps an answer from before.
final signedInUserIdProvider = Provider<int?>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null || user.isGuest ? null : user.id;
});

/// True while auth state is still being determined.
final authLoadingProvider = Provider<bool>((ref) {
  return ref.watch(authProvider) is AuthLoading;
});
