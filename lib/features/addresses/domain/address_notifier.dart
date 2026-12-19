import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/storage/secure_storage.dart';
import '../../auth/domain/auth_notifier.dart' show currentUserProvider;
import '../../booking/domain/cart_notifier.dart' show isUserAuthenticatedProvider;
import '../../logistics/domain/logistics_providers.dart' show customerLocationProvider;
import '../data/address_repository.dart';
import 'address_models.dart';
import '../../../core/utils/app_logger.dart';

/// The server allows at most this many saved addresses per customer.
const int kMaxSavedAddresses = 10;

const String kAddressLimitMessage =
    'You can save up to 10 addresses and you already have 10. Delete one you no longer use, then add the new one.';

/// True when [raw] is the server's "maximum addresses" refusal (any wording / raw Python-dict text).
bool isAddressLimitMessage(String raw) {
  final t = raw.toLowerCase();
  return t.contains('maximum') && t.contains('address');
}

/// Friendly dialog for the address limit. Returns true when the customer chose "Manage addresses".
Future<bool> showAddressLimitDialog(BuildContext context) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Address limit reached'),
      content: const Text(kAddressLimitMessage),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Not now')),
        TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Manage addresses')),
      ],
    ),
  );
  return go == true;
}

/// What the customer last chose to deliver to, as remembered on the phone: a saved address ([id]), or a place they
/// searched / detected ([placeChosen] with no id). Nothing remembered means "use the default address".
class LastDeliveryChoice {
  const LastDeliveryChoice({this.id, this.placeChosen = false});
  final int? id;
  final bool placeChosen;
}

LastDeliveryChoice parseLastDeliveryChoice(String? raw) {
  if (raw == null || raw.isEmpty) return const LastDeliveryChoice();
  try {
    final m = jsonDecode(raw);
    if (m is! Map || !m.containsKey('id')) return const LastDeliveryChoice();
    final id = m['id'];
    return id is int ? LastDeliveryChoice(id: id) : const LastDeliveryChoice(placeChosen: true);
  } catch (_) {
    return const LastDeliveryChoice();
  }
}

/// Picks the address to start with: the one used last if it still exists, else the default, else the first; and
/// nothing at all when the customer last chose a searched / detected place instead of a saved address.
Address? startingAddress(List<Address> all, LastDeliveryChoice last) {
  if (all.isEmpty || last.placeChosen) return null;
  final byLast = last.id == null ? null : all.where((a) => a.id == last.id).firstOrNull;
  return byLast ?? all.firstWhere((a) => a.isDefault, orElse: () => all.first);
}

/// The single way to change what we deliver to from the UI: sets the address (null = a searched / detected place is
/// in use instead) and remembers the choice for the next launch.
Future<void> chooseDeliveryAddress(WidgetRef ref, Address? address) async {
  ref.read(selectedAddressProvider.notifier).state = address;
  // Remember the choice in the background: secure storage can take a few hundred ms on some phones, and the
  // customer must not wait for it before the sheet closes and Home updates.
  final storage = ref.read(secureStorageProvider);
  unawaited(storage.setSelectedAddressJson(jsonEncode({'id': address?.id})).catchError((_) {}));
}

/// State notifier for customer addresses list.
class AddressListNotifier extends AsyncNotifier<List<Address>> {
  @override
  Future<List<Address>> build() async {
    // Fixed 2026-09-19 per explicit bug report ("even i doesnot login with
    // any account... it is showig 'Hosur, Tamilnadu' even i am in different
    // city"): a guest has no real saved addresses, but this used to call
    // the addresses API regardless — whatever it returned for a guest
    // session (however that resolved server-side) could get auto-selected
    // below and silently override Home's live GPS-detected location with a
    // stale/default address. Guests now always get an empty address list
    // client-side, with no request sent and nothing ever auto-selected, so
    // Home's location pill can only ever reflect the real, live GPS fix
    // (or an address the user explicitly picked after signing in).
    //
    // Fixed 2026-10-08 ("the saved address has cleared automatically...
    // that should be stored in that account"): this used to `ref.read`
    // `isUserAuthenticatedProvider`, a one-off snapshot. On a cold start
    // this provider is very often read for the first time (now from
    // splash_screen.dart, to kick the fetch off as early as possible)
    // WHILE `authProvider` is still `AuthLoading` — the real session is
    // only restored from secure storage a moment later, asynchronously
    // (see AuthNotifier._checkStoredSession). A one-off `ref.read` at that
    // instant saw "not authenticated yet", permanently cached an empty
    // address list for this provider, and never looked again — so even
    // though the address was sitting untouched in the account the whole
    // time, the app behaved as if it had vanished for the rest of the
    // session. `ref.watch` instead makes this provider reactive to auth
    // state: the moment `isUserAuthenticatedProvider` flips from false to
    // true (auth restore finishing), `build()` re-runs, fetches the real
    // saved addresses, and auto-selects the default — same as if the
    // customer had just signed in.
    final isAuthenticated = ref.watch(isUserAuthenticatedProvider);
    if (!isAuthenticated) return const [];
    // Remember every change of the selected address (address pickers elsewhere set the provider directly).
    ref.listen<Address?>(selectedAddressProvider, (prev, next) {
      ref.read(secureStorageProvider).setSelectedAddressJson(jsonEncode({'id': next?.id})).catchError((_) {});
      _rememberPlace(next);
    });
    // Keep a copy of the list on the phone after every change, so the next launch can show it at once.
    ref.listenSelf((prev, next) {
      final list = next.valueOrNull;
      if (list != null && !next.isLoading) _writeCache(list);
    });
    // Like Blinkit / Swiggy: show the copy from the phone immediately and refresh from the server in the background,
    // instead of making the customer wait for the network (3-5 s on a slow connection) every launch.
    final sw = Stopwatch()..start();
    final cached = await _readCache();
    AppLogger.d('[Addr]', 'saved-address copy on phone: ${cached == null ? 'none' : '${cached.length} addresses'} after ${sw.elapsedMilliseconds} ms');
    if (cached != null) {
      _autoSelect(cached);
      unawaited(Future<void>.delayed(const Duration(milliseconds: 50), () async {
        try {
          await refreshQuietly();
        } catch (e) {
          AppLogger.d('[SWALLOWED]', 'address_notifier background refresh $e'); // the copy on screen stays
        }
      }));
      return cached;
    }
    final fetched = await _fetchAddresses();
    AppLogger.d('[Addr]', 'saved addresses fetched from server in ${sw.elapsedMilliseconds} ms');
    return fetched;
  }

  String get _cacheOwner => (ref.read(currentUserProvider)?.id ?? '').toString();

  Future<List<Address>?> _readCache() async {
    try {
      final owner = _cacheOwner;
      if (owner.isEmpty) return null;
      final raw = await ref.read(secureStorageProvider).getAddressesCacheJson();
      if (raw == null || raw.isEmpty) return null;
      final m = jsonDecode(raw);
      if (m is! Map || m['owner'].toString() != owner || m['items'] is! List) return null; // another account's copy
      final list = [for (final e in m['items'] as List) if (e is Map) Address.fromJson(Map<String, dynamic>.from(e))];
      return list.isEmpty ? null : list;
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'address_notifier cache read $e');
      return null;
    }
  }

  void _writeCache(List<Address> list) {
    final owner = _cacheOwner;
    if (owner.isEmpty) return;
    try {
      final json = jsonEncode({'owner': owner, 'items': [for (final a in list) a.toJson()]});
      unawaited(ref.read(secureStorageProvider).setAddressesCacheJson(json).catchError((_) {}));
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'address_notifier cache write $e');
    }
  }

  AddressRepository get _repo => ref.read(addressRepositoryProvider);

  /// Remembers where the last used saved address is ON THE PHONE (label + coordinates), like Blinkit / Swiggy do, so
  /// the next launch knows the delivery location at once from local storage instead of waiting for the address list
  /// to come back from the server. The saved address itself still wins as soon as it loads.
  void _rememberPlace(Address? a) {
    if (a == null || a.latitude == null || a.longitude == null) return;
    final full = a.formattedAddress;
    final label = full.isNotEmpty ? full : a.city;
    if (label.isEmpty) return;
    ref.read(customerLocationProvider.notifier).setManualLocation(
          label,
          a.postalCode,
          latitude: a.latitude!,
          longitude: a.longitude!,
        );
  }

  Future<List<Address>> _fetchAddresses() async {
    final result = await _repo.getAddresses();
    return switch (result) {
      Success(:final data) => () {
          _autoSelect(data);
          return data;
        }(),
      Failure(:final error) => throw error,
    };
  }

  /// Picks the address to start with (see [startingAddress]) once a list is known, unless one is already in use.
  void _autoSelect(List<Address> data) {
    if (data.isEmpty) return;
    Future.microtask(() async {
      final currentSelected = ref.read(selectedAddressProvider);
      if (currentSelected != null && data.any((a) => a.id == currentSelected.id)) return;
      // Like Swiggy / Zomato: start from what the customer used last, not always the default.
      String? raw;
      try {
        raw = await ref.read(secureStorageProvider).getSelectedAddressJson();
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'address_notifier:152 $e'); // best-effort; logged in debug builds only
      }
      if (ref.read(selectedAddressProvider) != null) return; // chosen while we were reading
      final start = startingAddress(data, parseLastDeliveryChoice(raw));
      if (start != null) ref.read(selectedAddressProvider.notifier).state = start;
    });
  }

  // ── Refresh list ──────────────────────────────────────────────────────────
  Future<void> refresh() async {
    // Keep the saved addresses on screen while reloading (a bare loading state would blank the list).
    state = const AsyncLoading<List<Address>>().copyWithPrevious(state);
    state = await AsyncValue.guard(_fetchAddresses);
  }

  /// Pull-to-refresh: keeps the saved addresses on screen while reloading, and keeps them if the reload fails.
  Future<void> refreshQuietly() async {
    final next = await AsyncValue.guard(_fetchAddresses);
    if (next.hasValue || !state.hasValue) state = next;
  }

  // ── Add new address ───────────────────────────────────────────────────────
  Future<String?> addAddress(Address address) async {
    if ((state.valueOrNull?.length ?? 0) >= kMaxSavedAddresses) return kAddressLimitMessage;
    final result = await _repo.createAddress(address);
    switch (result) {
      case Success(:final data):
        final current = state.valueOrNull ?? [];
        if (data.isDefault) {
          state = AsyncValue.data([
            data,
            ...current.map((a) => a.copyWith(isDefault: false)),
          ]);
        } else {
          state = AsyncValue.data([...current, data]);
        }
        // Also auto-select the newly created address
        ref.read(selectedAddressProvider.notifier).state = data;
        return null;
      case Failure(:final error):
        return isAddressLimitMessage(error.message) ? kAddressLimitMessage : error.message;
    }
  }

  // ── Update address ────────────────────────────────────────────────────────
  Future<String?> updateAddress(Address address) async {
    final result = await _repo.updateAddress(address);
    switch (result) {
      case Success(:final data):
        final current = state.valueOrNull ?? [];
        state = AsyncValue.data(
          current.map((a) {
            if (a.id == data.id) return data;
            if (data.isDefault) return a.copyWith(isDefault: false);
            return a;
          }).toList(),
        );
        if (ref.read(selectedAddressProvider)?.id == data.id) {
          ref.read(selectedAddressProvider.notifier).state = data;
        }
        return null;
      case Failure(:final error):
        return error.message;
    }
  }

  // ── Delete address ────────────────────────────────────────────────────────
  Future<String?> deleteAddress(int id) async {
    final result = await _repo.deleteAddress(id);
    switch (result) {
      case Success():
        final current = state.valueOrNull ?? [];
        state = AsyncValue.data(current.where((a) => a.id != id).toList());
        if (ref.read(selectedAddressProvider)?.id == id) {
          final remaining = state.valueOrNull ?? [];
          ref.read(selectedAddressProvider.notifier).state =
              remaining.isNotEmpty ? remaining.first : null;
        }
        return null;
      case Failure(:final error):
        return error.message;
    }
  }

  // ── Set default address ───────────────────────────────────────────────────
  Future<String?> setDefault(int id) async {
    final result = await _repo.setDefaultAddress(id);
    switch (result) {
      case Success(:final data):
        final current = state.valueOrNull ?? [];
        state = AsyncValue.data(
          current.map((a) {
            return a.copyWith(isDefault: a.id == id);
          }).toList(),
        );
        ref.read(selectedAddressProvider.notifier).state = data;
        return null;
      case Failure(:final error):
        return error.message;
    }
  }
}

// ── Providers ─────────────────────────────────────────────────────────────────
final addressListProvider =
    AsyncNotifierProvider<AddressListNotifier, List<Address>>(
  AddressListNotifier.new,
);

/// Currently selected address for active booking (independent StateProvider).
final selectedAddressProvider = StateProvider<Address?>((ref) => null);
