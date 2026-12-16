import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// The quickest usable device position, the way the big delivery apps do it: never wait for a cold GPS chip when
/// something good enough is already known.
///
///  1. A last-known fix that is fresh enough is used at once (no waiting at all).
///  2. Otherwise a BALANCED fix (Wi-Fi / mobile network, normally 1-3 s) with a short limit.
///  3. Only if that fails and [allowPrecise] is set: a high-accuracy GPS fix with its own limit.
///  4. If every read failed, any last-known fix is better than none.
///
/// Throws [TimeoutException] only when there is truly no position at all. Callers keep their own permission and
/// "location is off" handling; this only reads the position.
Future<Position> quickDevicePosition({
  Duration maxLastKnownAge = const Duration(minutes: 2),
  Duration balancedWait = const Duration(seconds: 4),
  Duration preciseWait = const Duration(seconds: 6),
  bool allowPrecise = true,
}) async {
  Position? last;
  try {
    last = await Geolocator.getLastKnownPosition();
  } catch (_) {
    // not available on this phone: fall through to a live read
  }
  if (last != null && DateTime.now().difference(last.timestamp).abs() <= maxLastKnownAge) return last;

  try {
    return await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: balancedWait),
    );
  } catch (_) {
    // slow network fix: try the precise one below
  }
  if (allowPrecise) {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: preciseWait),
      );
    } catch (_) {
      // no GPS fix either
    }
  }
  if (last != null) return last;
  try {
    last = await Geolocator.getLastKnownPosition();
  } catch (_) {}
  if (last != null) return last;
  throw TimeoutException('No device position available');
}
