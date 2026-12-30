import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../config/env.dart';
import '../../features/auth/domain/auth_notifier.dart';
import '../../features/booking/domain/booking_providers.dart';
import '../../features/orders/data/grocery_orders_repository.dart';
import '../../features/prebooking/data/prebooking_repository.dart' show myPreBookingsProvider;
import '../storage/secure_storage.dart';
import '../utils/app_logger.dart';

/// Live push for the signed-in customer's orders and bookings.
///
/// Connects to the backend's `/ws/orders/?token=<access token>` channel. When an order (status, payment or
/// refund status) or a booking changes, the server sends `order_updated` / `booking_updated` and this
/// refreshes the matching lists and detail screens at once. The previous data stays on screen while the
/// refresh runs (no flicker), and the screens' own polling stays as the fallback, so a dead socket never
/// leaves anything stale for long. Reconnects with back-off, reconnects when the app returns to the
/// foreground, and refreshes everything after a reconnect to catch anything missed while offline.
class CustomerLiveUpdates with WidgetsBindingObserver {
  CustomerLiveUpdates(this._ref);

  final Ref _ref;

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _heartbeat;
  Timer? _reconnect;
  Timer? _debounce;
  int _attempts = 0;
  bool _disposed = false;
  bool _everConnected = false;

  /// The server's channel is open right now: changes arrive by themselves, so the screens may check less often.
  static bool connected = false;

  void start() {
    if (_disposed) return;
    WidgetsBinding.instance.addObserver(this);
    _connect();
  }

  Future<void> _connect() async {
    if (_disposed) return;
    _close();
    try {
      final token = await _ref.read(secureStorageProvider).getAccessToken();
      if (_disposed) return;
      if (token == null || token.isEmpty) {
        _scheduleReconnect();
        return;
      }
      final uri = Uri.parse('${Env.wsBaseUrl}/orders/').replace(queryParameters: {'token': token});
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      // A refused / non-upgraded connection fails `ready`; without a handler that surfaced as an uncaught error.
      channel.ready.then((_) {}, onError: (_) {});
      _sub = channel.stream.listen(
        _onMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
      _heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _channel?.sink.add(jsonEncode({'type': 'ping'}));
        } catch (e) {
          AppLogger.d('[SWALLOWED]', 'customer_live_updates:65 $e'); // best-effort; logged in debug builds only
        }
      });
    } catch (e) {
      debugPrint('[CustomerLive] connect failed: $e');
      _scheduleReconnect();
    }
  }

  void _onMessage(dynamic raw) {
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      switch (decoded['event']) {
        case 'hello':
          // Connected: after a RE-connect, catch up on anything that changed while we were away.
          _attempts = 0;
          connected = true;
          if (_everConnected) _refreshAll();
          _everConnected = true;
        case 'order_updated':
        case 'booking_updated':
          _refreshSoon();
      }
    } catch (e) {
      debugPrint('[CustomerLive] bad message: $e');
    }
  }

  /// A burst of changes (several saves for one action) becomes one refresh.
  void _refreshSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _refreshAll);
  }

  void _refreshAll() {
    if (_disposed) return;
    _ref.invalidate(groceryOrdersProvider);
    _ref.invalidate(groceryOrderProvider);
    _ref.invalidate(myPreBookingsProvider);
    _ref.invalidate(myBookingsProvider);
    _ref.invalidate(bookingDetailProvider);
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _close();
    _reconnect?.cancel();
    // 2s, 4s, 8s ... capped at 60s. A fresh access token is read on every attempt.
    // After six misses it settles at one try every 5 minutes (a missing channel is not hammered every minute).
    final secs = _attempts >= 6 ? 300 : (2 << (_attempts.clamp(0, 5))).clamp(2, 60);
    _attempts++;
    _reconnect = Timer(Duration(seconds: secs), _connect);
  }

  void _close() {
    connected = false;
    _heartbeat?.cancel();
    _heartbeat = null;
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close();
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'customer_live_updates:124 $e'); // best-effort; logged in debug builds only
    }
    _channel = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_disposed) {
      _attempts = 0;
      _reconnect?.cancel();
      _connect();
    }
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _reconnect?.cancel();
    _debounce?.cancel();
    _close();
  }
}

/// Watch once (from the app shell) to keep the live connection open while a customer is signed in.
/// Signing out (or a guest) closes it; signing in opens it.
final customerLiveUpdatesProvider = Provider<CustomerLiveUpdates?>((ref) {
  final signedIn = ref.watch(currentUserProvider.select((u) => u != null && !u.isGuest && u.id != 0));
  if (!signedIn) return null;
  final live = CustomerLiveUpdates(ref)..start();
  ref.onDispose(live.dispose);
  return live;
});

/// Paces a screen's own checks for changes. While the live channel is open they are only a safety net, one in
/// [whileLive] (some vendor-side changes do not come through the channel); without it, or when it drops, every tick
/// checks again. Nothing is checked while the app is in the background: coming back refreshes at once.
class LivePollPace {
  LivePollPace({this.whileLive = const Duration(seconds: 15)});

  final Duration whileLive;
  DateTime? _last;

  bool due({bool? live, DateTime? now, AppLifecycleState? lifecycle}) {
    final state = lifecycle ?? WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed && state != AppLifecycleState.inactive) return false;
    final t = now ?? DateTime.now();
    final last = _last;
    if ((live ?? CustomerLiveUpdates.connected) && last != null && t.difference(last) < whileLive) return false;
    _last = t;
    return true;
  }
}
