import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../config/env.dart';
import '../../../core/network/api_client.dart';
import '../domain/tracking_models.dart';
import '../../../core/utils/app_logger.dart';

/// Service managing WebSocket connection with heartbeat, backoff, and an
/// always-on REST polling safety net.
///
/// Rewritten 2026-09-16 — three verified bugs fixed against the real
/// backend (service_requests/consumers.py `TrackingConsumer` +
/// service_requests/views.py `_build_tracking_payload`):
///
/// 1. The WS connect URL never appended `?token=`. Flutter's
///    `WebSocketChannel` cannot set an `Authorization` header (calservices-
///    mobile skill guardrail #8), and `TrackingConsumer._is_authorized`
///    only accepts an anonymous/guest connection when the tracking token is
///    supplied as a query parameter — otherwise the socket is closed
///    (code 4003) immediately after connecting. Every booking reached
///    without a logged-in session (guest booking is a supported feature —
///    guardrail #5) silently never received a single WS message.
/// 2. `_handleWsMessage` checked `map['type']`, but this consumer always
///    sends `{"event": ..., "data": ...}` — never a `type` key at the top
///    level. The heartbeat pong check and the actual payload parsing both
///    silently no-op'd on every message; worse, the WHOLE wrapper object
///    (not `data`) was being parsed as a tracking snapshot.
/// 3. REST polling only ever started after 3 consecutive WS failures. A WS
///    connection that opens at the transport level but is then closed by
///    the server for auth reasons, or one that connects fine but the
///    consumer never pushes an update, left the screen with no data
///    indefinitely. REST polling now always runs as a safety net, exactly
///    like the reference web app's `useCustomerTracking` hook (WS is an
///    enhancement for low-latency pushes, REST is the source of truth).
///
/// 2026-10-28: auto-disposed. It used to be a plain family provider, so the
/// WebSocket, heartbeat and 2.5 s REST poll for every booking ever opened
/// kept running after the customer left the tracking screen — for the rest
/// of the session, one set per booking viewed (battery, data, server load).
class TrackingNotifier extends AutoDisposeFamilyNotifier<TrackingUpdate, TrackingArgs> {
  WebSocketChannel? _channel;
  StreamSubscription? _channelSub;
  Timer? _heartbeatTimer;
  Timer? _pollingTimer;
  Timer? _reconnectTimer;

  int _reconnectAttempts = 0;
  bool _isDisposed = false;

  /// Last time any WebSocket frame arrived. While frames are flowing the REST
  /// safety net backs off (it only needs to run at full speed when the socket
  /// is quiet or down).
  DateTime? _lastWsFrame;

  /// When a WebSocket frame last CHANGED the status. A REST answer that was requested before that moment is older
  /// than the status already on screen, so it must not push the status back (a late reply used to flip
  /// "on the way" back to "assigned" for a few seconds).
  DateTime? _lastWsStatusChange;
  int _pollTick = 0;

  /// Stops REST polling while the app is in the background (battery/data) and
  /// refreshes once on resume.
  late final _LifecycleHook _lifecycle;

  @override
  TrackingUpdate build(TrackingArgs arg) {
    _isDisposed = false;
    _reconnectAttempts = 0;
    _lastWsFrame = null;
    _pollTick = 0;

    _lifecycle = _LifecycleHook(
      onPause: () => _pollingTimer?.cancel(),
      onResume: () {
        if (_isDisposed || state.isTerminal) return;
        _pollOnce(arg);
        _startRestPolling(arg);
        // After time in the background the socket is often dead without ever saying so: open a fresh one.
        final last = _lastWsFrame;
        if (last == null || DateTime.now().difference(last) > const Duration(seconds: 20)) {
          _reconnectTimer?.cancel();
          _connectWebSocket(arg);
        }
      },
    );
    WidgetsBinding.instance.addObserver(_lifecycle);

    ref.onDispose(() {
      _isDisposed = true;
      WidgetsBinding.instance.removeObserver(_lifecycle);
      _cleanupAll();
    });

    // REST is the authoritative source of truth and always runs; WS is a
    // best-effort low-latency enhancement layered on top of it.
    // Started AFTER build returns: these read `state`, which does not exist
    // until build() has returned its initial value ("Tried to read the state
    // of an uninitialized provider").
    Future.microtask(() {
      if (_isDisposed) return;
      _pollOnce(arg);
      _startRestPolling(arg);
      _connectWebSocket(arg);
    });

    return TrackingUpdate.initial();
  }

  ApiClient get _api => ref.read(apiClientProvider);

  // ── 1. WebSocket Connection ───────────────────────────────────────────────
  void _connectWebSocket(TrackingArgs arg) {
    if (_isDisposed || state.isTerminal) return;
    _cleanupWs();

    final token = (arg.trackingToken ?? '').trim();
    final query = token.isNotEmpty ? '?token=${Uri.encodeQueryComponent(token)}' : '';
    final baseWs = '${Env.wsBaseUrl}/tracking/${arg.identifier}/$query';
    final wsUri = Uri.parse(baseWs);

    try {
      debugPrint('[Tracking WS] Connecting to $wsUri...');
      _channel = WebSocketChannel.connect(wsUri);

      _channelSub = _channel!.stream.listen(
        (message) {
          _reconnectAttempts = 0; // Reset on successful message
          _lastWsFrame = DateTime.now();
          _handleWsMessage(message);
        },
        onError: (error) {
          debugPrint('[Tracking WS] Error: $error');
          _scheduleReconnect(arg);
        },
        onDone: () {
          debugPrint('[Tracking WS] Connection closed');
          _scheduleReconnect(arg);
        },
      );

      _startHeartbeat();
    } catch (e) {
      debugPrint('[Tracking WS] Connect failed: $e');
      _scheduleReconnect(arg);
    }
  }

  void _handleWsMessage(dynamic raw) {
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);
      // TrackingConsumer always keys the message type as "event", not
      // "type" (see consumers.py — every send_json call uses {"event": ...}).
      final event = map['event']?.toString();

      if (event == 'pong') {
        return; // Heartbeat response
      }

      // Every event this consumer emits nests the actual tracking snapshot
      // under "data" (initial_state, job_updated, technician_location_updated,
      // technician_assigned, technician_status_updated,
      // otp_verification_success all follow this same {event, data} shape).
      final data = map['data'];
      if (data is Map) {
        // WS frames are often partial (no OTPs, no is_accepted) — merge,
        // never replace; the REST poll stays the authoritative snapshot.
        final update = TrackingUpdate.fromJson(Map<String, dynamic>.from(data), isWs: true);
        if (update.status.isNotEmpty && update.status != state.status) _lastWsStatusChange = DateTime.now();
        state = state.mergedWith(update, partial: true);
      }
    } catch (e) {
      debugPrint('[Tracking WS] Failed to parse message: $e');
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (_channel != null && !_isDisposed) {
        try {
          _channel!.sink.add(jsonEncode({'action': 'ping'}));
        } catch (e) {
          AppLogger.d('[SWALLOWED]', 'tracking_service:189 $e'); // best-effort; logged in debug builds only
        }
      }
    });
  }

  // ── 2. Exponential Reconnect ───────────────────────────────────────────────
  void _scheduleReconnect(TrackingArgs arg) {
    if (_isDisposed) return;
    if (state.isTerminal) return; // booking is finished — nothing left to track
    // onError and onDone usually both fire for one drop: only plan one retry.
    if (_reconnectTimer?.isActive ?? false) return;
    _cleanupWs();

    _reconnectAttempts++;
    // 1, 2, 4, 8, 16, 30 s (capped) plus up to 1 s of jitter so many phones
    // don't hammer the server in lock-step after an outage. Never gives up:
    // a rider's trip can outlast a long tunnel or a network switch.
    final base = (1 << (_reconnectAttempts - 1).clamp(0, 5)).clamp(1, 30);
    final jitterMs = DateTime.now().millisecond; // 0–999
    final delay = Duration(seconds: base) + Duration(milliseconds: jitterMs);
    debugPrint('[Tracking WS] Reconnecting in ${delay.inMilliseconds}ms (attempt $_reconnectAttempts)...');

    _reconnectTimer = Timer(delay, () => _connectWebSocket(arg));
  }

  // ── 3. REST Polling Safety Net ─────────────────────────────────────────────
  void _startRestPolling(TrackingArgs arg) {
    _pollingTimer?.cancel();
    _scheduleNextPoll(arg);
  }

  /// Polling cadence, same as the web tracker (useCustomerTracking.js,
  /// 2026-10-27): while the technician/driver is actually moving the map
  /// refreshes every 3.5 s even with a healthy socket (2.5 s without one),
  /// so the marker moves without delay; otherwise 15 s / 5 s.
  Duration _pollInterval() {
    final last = _lastWsFrame;
    final wsHealthy = last != null && DateTime.now().difference(last) < const Duration(seconds: 20);
    final activeTransit = const {
      'accepted',
      'on_the_way',
      'en_route',
      'arrived',
    }.contains(state.status.toLowerCase());
    // Socket is carrying live positions; REST is only a safety net.
    if (wsHealthy) return Duration(milliseconds: activeTransit ? 8000 : 20000);
    return Duration(milliseconds: activeTransit ? 2500 : 5000);
  }

  void _scheduleNextPoll(TrackingArgs arg) {
    if (_isDisposed) return;
    late final Timer timer;
    timer = Timer(_pollInterval(), () async {
      if (_isDisposed || state.isTerminal) return;
      _pollTick++;
      await _pollOnce(arg);
      // Only the latest chain continues (a restart while this poll was in
      // flight already started a new one).
      if (identical(_pollingTimer, timer)) _scheduleNextPoll(arg);
    });
    _pollingTimer = timer;
  }

  Future<void> _pollOnce(TrackingArgs arg) async {
    if (_isDisposed) return;
    final requestedAt = DateTime.now();
    try {
      final token = (arg.trackingToken ?? '').trim();
      final response = await _api.get(
        '/booking/${arg.identifier}/live-location/',
        queryParameters: token.isNotEmpty ? {'token': token} : null,
      );
      final data = response.data;
      if (_isDisposed) return;
      final wsChanged = _lastWsStatusChange;
      if (wsChanged != null && wsChanged.isAfter(requestedAt)) return; // stale: the socket already moved on
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final inner = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : map;
        // The badge says LIVE GPS while the socket is alive (any frame, pongs included, in the last 40 s), whichever
        // channel carried this snapshot. Before, every REST answer flipped it to SYNCING until the next socket frame.
        final lastFrame = _lastWsFrame;
        final socketAlive = lastFrame != null && DateTime.now().difference(lastFrame) < const Duration(seconds: 40);
        state = state
            .mergedWith(TrackingUpdate.fromJson(inner, isWs: false), partial: false)
            .copyWith(isLiveWs: socketAlive);
      }
    } catch (e) {
      debugPrint('[Tracking REST] Polling error: $e');
    }
  }

  void _cleanupWs() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _channelSub?.cancel();
    _channel?.sink.close();
    _channel = null;
    _channelSub = null;
  }

  void _cleanupAll() {
    _cleanupWs();
    _pollingTimer?.cancel();
    _reconnectTimer?.cancel();
  }
}

class _LifecycleHook with WidgetsBindingObserver {
  _LifecycleHook({required this.onPause, required this.onResume});
  final VoidCallback onPause;
  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      onPause();
    } else if (state == AppLifecycleState.resumed) {
      onResume();
    }
  }
}

// ── Provider ─────────────────────────────────────────────────────────────────
final trackingProvider = NotifierProvider.autoDispose
    .family<TrackingNotifier, TrackingUpdate, TrackingArgs>(
  TrackingNotifier.new,
);
