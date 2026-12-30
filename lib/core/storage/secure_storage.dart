import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../config/env.dart';
import '../utils/app_logger.dart';

/// Secure token storage backed by Android Keystore.
///
/// SECURITY RULE: This is the ONLY place tokens may be stored.
/// Never use SharedPreferences, Hive (unencrypted), or plain files for tokens.
class SecureStorage {
  SecureStorage() : _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
  );

  final FlutterSecureStorage _storage;

  // Fixed 2026-09-16 — root cause of "logged out every time the app is
  // closed and reopened": `FlutterSecureStorage.read()` on Android's
  // `encryptedSharedPreferences` backend can throw (a wrapped
  // `PlatformException`/`GeneralSecurityException`) instead of returning
  // null on a transient keystore hiccup — a documented failure mode of
  // that plugin, not something this app's code causes. Before this fix,
  // that exception propagated straight out of getAccessToken() into
  // AuthRepository.restoreSession(), which then unconditionally called
  // storage.clearAll() the instant hasAccessToken() came back false/threw
  // — permanently destroying the still-good refresh token and cached user
  // on what may have been a one-off read glitch, guaranteeing every next
  // app open needed a fresh OTP login. Every read below now fails soft
  // (returns null, logs it) instead of throwing, so a single bad read is
  // never treated as "this device was logged out."
  Future<String?> _readSafe(String key) async {
    // Retry a few times: a Keystore hiccup usually clears within milliseconds,
    // and a single failed read must never look like "no session".
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        return await _storage.read(key: key);
      } catch (e) {
        AppLogger.d('[P0-AUTH]', 'SECURE_STORAGE: read($key) failed (attempt ${attempt + 1}): $e');
        if (attempt < 3) await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
      }
    }
    return null;
  }

  // ── Access token ──────────────────────────────────────────────────────────
  // Every API call needs the access token. Reading it from the encrypted Keystore each time added a few to tens of
  // milliseconds per request on low-end phones, so the last value read or written is kept in memory (shared by every
  // SecureStorage instance). Only a value actually found is cached: a failed read still goes back to the Keystore.
  static String? _accessTokenMemo;

  Future<String?> getAccessToken() async {
    final memo = _accessTokenMemo;
    if (memo != null && memo.isNotEmpty) return memo;
    final value = await _readSafe(Env.keyAccessToken);
    if (value != null && value.isNotEmpty) _accessTokenMemo = value;
    return value;
  }

  Future<void> setAccessToken(String token) async {
    await _storage.write(key: Env.keyAccessToken, value: token);
    _accessTokenMemo = token;
  }

  // ── Refresh token ─────────────────────────────────────────────────────────
  Future<String?> getRefreshToken() => _readSafe(Env.keyRefreshToken);

  Future<void> setRefreshToken(String token) =>
      _storage.write(key: Env.keyRefreshToken, value: token);

  // ── User JSON ─────────────────────────────────────────────────────────────
  Future<String?> getUserJson() => _readSafe(Env.keyUserJson);

  Future<void> setUserJson(String json) =>
      _storage.write(key: Env.keyUserJson, value: json);

  // ── Cart Storage (Persistent Offline Basket) ──────────────────────────────
  Future<String?> getCartJson() =>
      _storage.read(key: 'calservices_persistent_cart');

  Future<void> setCartJson(String json) =>
      _storage.write(key: 'calservices_persistent_cart', value: json);

  Future<void> clearCartStorage() =>
      _storage.delete(key: 'calservices_persistent_cart');

  /// Checkouts of which the outcome is not known yet, see CheckoutCleanup. Null forgets them.
  Future<String?> getPendingCheckoutsJson() => _storage.read(key: 'calservices_pending_checkouts');

  Future<void> setPendingCheckoutsJson(String? json) => json == null
      ? _storage.delete(key: 'calservices_pending_checkouts')
      : _storage.write(key: 'calservices_pending_checkouts', value: json);

  // ── Selected Address Storage ──────────────────────────────────────────────
  Future<String?> getSelectedAddressJson() =>
      _storage.read(key: 'calservices_selected_address');

  Future<void> setSelectedAddressJson(String json) =>
      _storage.write(key: 'calservices_selected_address', value: json);

  // ── Saved-addresses copy (so the location pop-up lists them at once; the server copy replaces it a moment later) ──
  Future<String?> getAddressesCacheJson() => _readSafe('calservices_addresses_cache');

  Future<void> setAddressesCacheJson(String json) => _storage.write(key: 'calservices_addresses_cache', value: json);

  Future<void> clearSelectedAddress() =>
      _storage.delete(key: 'calservices_selected_address');

  // ── Recently viewed (services and grocery items the person opened) ──────────
  Future<String?> getRecentlyViewedJson() => _readSafe('calservices_recently_viewed');

  Future<void> setRecentlyViewedJson(String json) =>
      _storage.write(key: 'calservices_recently_viewed', value: json);

  // ── Browsing location (last place chosen / detected) ───────────────────────
  Future<String?> getBrowseLocationJson() => _readSafe('calservices_browse_location');

  Future<void> setBrowseLocationJson(String json) =>
      _storage.write(key: 'calservices_browse_location', value: json);

  // ── Onboarding seen flag ───────────────────────────────────────────────────
  // Added 2026-09-19 — root cause of "onboarding pages don't do anything":
  // SplashScreen unconditionally routed straight to Home on every cold
  // start regardless of first-launch state, so OnboardingScreen and
  // LocationAccessScreen (both fully built, both registered routes) were
  // never once reachable in the app's real user journey. Not sensitive
  // data — stored here anyway rather than adding a whole new
  // (shared_preferences) dependency for one boolean, matching how
  // cart/selected-address already share this same storage for
  // non-secret state.
  Future<bool> hasSeenOnboarding() async {
    final value = await _readSafe('calservices_onboarding_seen');
    return value == 'true';
  }

  Future<void> setOnboardingSeen() =>
      _storage.write(key: 'calservices_onboarding_seen', value: 'true');

  // ── Grocery Hub guest cart id ──────────────────────────────────────────────
  // Added 2026-09-19: the separate Vendor Grocery Hub backend's public cart
  // API (`/api/workforce/public/cart/`) is keyed by an opaque `customer_id`
  // string, not a real account — a guest browsing this new section still
  // needs a stable id so their cart survives navigating between screens
  // (and app restarts) even before signing in. Not sensitive, same
  // reasoning as the onboarding-seen flag above: reusing this existing
  // storage for one small string beats adding a whole new dependency.
  Future<String> getOrCreateGroceryHubGuestId() async {
    final existing = await _readSafe('grocery_hub_guest_id');
    if (existing != null && existing.isNotEmpty) return existing;
    final generated =
        'guest_${DateTime.now().microsecondsSinceEpoch}_${(1000 + (DateTime.now().microsecond % 9000))}';
    await _storage.write(key: 'grocery_hub_guest_id', value: generated);
    return generated;
  }

  // ── Clear all (logout) ────────────────────────────────────────────────────
  Future<void> clearAll() async {
    _accessTokenMemo = null;
    await _storage.delete(key: Env.keyAccessToken);
    await _storage.delete(key: Env.keyRefreshToken);
    await _storage.delete(key: Env.keyUserJson);
    // The cart and the address in use belong to the signed-in person: they never carry over to the next one.
    await _storage.delete(key: 'calservices_persistent_cart');
    await _storage.delete(key: 'calservices_pending_checkouts');
    await _storage.delete(key: 'calservices_selected_address');
    await _storage.delete(key: 'calservices_recently_viewed');
    try {
      await onSignedOut?.call().timeout(const Duration(seconds: 3));
    } catch (e) {
      AppLogger.d('[Cache]', 'copies of the signed-out account not cleared: $e');
    }
  }

  /// Removes the saved copies that belong to the account (set by AppCache); part of every way of signing out.
  static Future<void> Function()? onSignedOut;

  // ── Has active session ────────────────────────────────────────────────────
  Future<bool> hasAccessToken() async {
    final token = await getAccessToken();
    return token != null && token.isNotEmpty;
  }
}

// ── Provider ─────────────────────────────────────────────────────────────────
final secureStorageProvider = Provider<SecureStorage>((_) => SecureStorage());
