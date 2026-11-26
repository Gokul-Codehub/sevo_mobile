import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Where the rider marker is drawn right now and which way it faces.
@immutable
class RiderPose {
  const RiderPose(this.position, this.heading);
  final LatLng position;
  final double heading; // degrees clockwise from north, 0..360
}

/// Smooths a rider's GPS fixes (which arrive every few seconds) into continuous movement, and works out the
/// direction the rider faces from where he is actually going.
///
///  * Position: instead of jumping to each new fix, the marker glides from the last drawn spot to the new fix over about
///    the time that separated the last two fixes, so it keeps moving until the next one arrives.
///  * Heading: taken from the movement (bearing from the previous fix to the new one). The server's heading is only a
///    fallback, because it is often missing (then the scooter always pointed north) or stale. It turns smoothly the
///    short way round, and is left alone while the rider is standing still, so it does not spin from GPS noise.
///
/// Listen to [pose]; it is only written from a timer, never from inside a widget build.
class RiderGlide {
  RiderGlide({this.minGlide = const Duration(milliseconds: 1500), this.maxGlide = const Duration(milliseconds: 5000)});

  final Duration minGlide;
  final Duration maxGlide;
  final ValueNotifier<RiderPose?> pose = ValueNotifier<RiderPose?>(null);

  static const _tick = Duration(milliseconds: 66); // ~15 frames per second is plenty for a marker
  static const _minMoveMeters = 4.0; // below this a fix is GPS jitter: no new heading
  static const _jumpMeters = 400.0; // further than this the rider "teleported" (reconnect): no glide

  LatLng? _from;
  LatLng? _to;
  DateTime? _startedAt;
  DateTime? _lastFixAt;
  Duration _glide = const Duration(milliseconds: 3000);
  double _heading = 0;
  double _targetHeading = 0;
  bool _hasHeading = false;
  Timer? _timer;
  bool _disposed = false;

  /// Feed every tracking snapshot. Cheap when the position has not changed.
  void update(LatLng fix, {double? serverHeading}) {
    if (_disposed) return;
    final now = DateTime.now();
    final shown = pose.value?.position ?? _to;

    if (_to == null || shown == null) {
      _from = fix;
      _to = fix;
      _startedAt = now;
      _lastFixAt = now;
      if (serverHeading != null) {
        _heading = _targetHeading = _norm(serverHeading);
        _hasHeading = true;
      }
      _start();
      return;
    }

    final moved = _meters(_to!, fix);
    if (moved < 1) {
      // Same spot. A server heading may still arrive; use it only until the movement gives us a better one.
      if (!_hasHeading && serverHeading != null) {
        _targetHeading = _norm(serverHeading);
        _hasHeading = true;
        _start();
      }
      return;
    }

    final since = _lastFixAt == null ? _glide : now.difference(_lastFixAt!);
    _lastFixAt = now;
    _glide = since < minGlide ? minGlide : (since > maxGlide ? maxGlide : since);

    if (moved >= _jumpMeters) {
      _from = fix;
    } else {
      _from = shown;
    }
    final heading = _bearing(_to!, fix);
    if (moved >= _minMoveMeters) {
      _targetHeading = heading;
      if (!_hasHeading) _heading = heading; // first known direction: face it at once
      _hasHeading = true;
    } else if (!_hasHeading && serverHeading != null) {
      _targetHeading = _norm(serverHeading);
      _hasHeading = true;
    }
    _to = fix;
    _startedAt = now;
    _start();
  }

  void _start() {
    _timer ??= Timer.periodic(_tick, (_) => _step());
    _step();
  }

  void _step() {
    if (_disposed || _from == null || _to == null || _startedAt == null) return;
    final elapsed = DateTime.now().difference(_startedAt!).inMilliseconds;
    final t = (elapsed / _glide.inMilliseconds).clamp(0.0, 1.0);
    final lat = _from!.latitude + (_to!.latitude - _from!.latitude) * t;
    final lng = _from!.longitude + (_to!.longitude - _from!.longitude) * t;

    var diff = _targetHeading - _heading;
    while (diff > 180) {
      diff -= 360;
    }
    while (diff < -180) {
      diff += 360;
    }
    _heading = diff.abs() < 1 ? _targetHeading : _norm(_heading + diff * 0.3);

    pose.value = RiderPose(LatLng(lat, lng), _heading);

    if (t >= 1 && (_targetHeading - _heading).abs() < 1) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    pose.dispose();
  }

  static double _norm(double d) => ((d % 360) + 360) % 360;

  static double _rad(double d) => d * math.pi / 180;

  static double _meters(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = _rad(b.latitude - a.latitude);
    final dLng = _rad(b.longitude - a.longitude);
    final h = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_rad(a.latitude)) * math.cos(_rad(b.latitude)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(h.toDouble()));
  }

  /// Initial bearing from [a] to [b], degrees clockwise from north.
  static double _bearing(LatLng a, LatLng b) {
    final p1 = _rad(a.latitude), p2 = _rad(b.latitude), dl = _rad(b.longitude - a.longitude);
    final y = math.sin(dl) * math.cos(p2);
    final x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl);
    return _norm(math.atan2(y, x) * 180 / math.pi);
  }
}
