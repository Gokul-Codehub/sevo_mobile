import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../shared/theme/app_colors.dart';
import '../push/launch_gate.dart';
import '../utils/app_logger.dart';
import 'app_icon_schedule.dart';

/// Shows the scheduled festival icon on the phone's home screen.
///
/// * Android: the schedule is handed to `AppIconSwitcher.kt`, which changes the icon by itself once the customer has left
///   the app (changing it closes the app, so it must never happen while they are using it).
/// * iPhone: only the open app may change the icon, and iOS always shows its own short message. So it happens on the
///   Home screen, after asking the customer when the admin wants that.
///
/// Any failure leaves the icon as it is.
class AppIconManager {
  AppIconManager({MethodChannel? channel, FlutterSecureStorage? storage, DateTime Function()? clock, this.ask = _askDialog, this.settle = const Duration(seconds: 2)})
      : _channel = channel ?? const MethodChannel('sevoniq/app_icon'),
        _storage = storage ?? const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true)),
        _clock = clock ?? DateTime.now;

  static final AppIconManager instance = AppIconManager();
  static const _declinedKey = 'sevo_app_icon_declined';

  final MethodChannel _channel;
  final FlutterSecureStorage _storage;
  final DateTime Function() _clock;

  /// Asks the customer; null = the question could not be shown.
  final Future<bool?> Function(BuildContext context, AppIconSchedule schedule) ask;

  /// Home must stay in front this long before anything is shown (never on top of something that is just opening).
  final Duration settle;

  /// Set by the app: the navigator to show the question on.
  GlobalKey<NavigatorState>? navigatorKey;

  List<AppIconSchedule>? _schedules;
  bool _onHome = false;
  bool _working = false;
  bool _again = false;
  int? _askedThisRun;

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Icon showing now and the festival icons inside this app version. Null when unknown.
  Future<({String current, List<String> supported})?> status() async {
    if (!_isAndroid && !_isIos) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('status').timeout(const Duration(milliseconds: 500));
      final current = raw?['current'], supported = raw?['supported'];
      if (current is! String || supported is! List) return null;
      return (current: current, supported: supported.whereType<String>().toList());
    } catch (_) {
      return null;
    }
  }

  /// New schedule list from the server (or the saved copy of it).
  Future<void> setSchedules(List<AppIconSchedule>? schedules) async {
    if (schedules == null) return;
    _schedules = schedules;
    if (_isIos) return refresh();
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>(
        'setSchedules',
        jsonEncode([
          for (final s in schedules)
            {'icon': s.icon, 'start': s.startsAt.millisecondsSinceEpoch, 'end': s.endsAt.millisecondsSinceEpoch},
        ]),
      );
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'app_icon setSchedules $e'); // best-effort; logged in debug builds only
    }
  }

  void setLocation(String path) {
    _onHome = path == '/';
    if (_onHome) unawaited(refresh());
  }

  bool get _homeIsFree =>
      _onHome && LaunchGate.splashDone && navigatorKey?.currentContext != null && navigatorKey?.currentState?.canPop() == false;

  /// iPhone: bring the icon in line with the schedule, if this is a good moment.
  Future<void> refresh() async {
    final schedules = _schedules;
    if (!_isIos || schedules == null || !_homeIsFree) return;
    if (_working) {
      _again = true; // something changed meanwhile: look once more afterwards
      return;
    }
    _working = true;
    try {
      if (settle > Duration.zero) await Future<void>.delayed(settle);
      final now = await status();
      if (now == null || !_homeIsFree) return;
      final active = AppIconSchedule.activeAt(schedules, _clock());
      var wanted = active != null && now.supported.contains(active.icon) ? active.icon : AppIconSchedule.normal;
      if (wanted == now.current) return;
      if (active != null && wanted != AppIconSchedule.normal && active.askFirst) {
        if (_askedThisRun == active.id) return;
        if (await _storage.read(key: _declinedKey) == '${active.id}') {
          wanted = AppIconSchedule.normal;
        } else {
          final context = navigatorKey?.currentContext;
          if (context == null || !context.mounted) return;
          _askedThisRun = active.id;
          final yes = await ask(context, active);
          if (yes == null) return;
          if (!yes) {
            await _storage.write(key: _declinedKey, value: '${active.id}');
            wanted = AppIconSchedule.normal;
          }
        }
        if (wanted == now.current) return;
      }
      await _channel.invokeMethod<void>('set', wanted);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'app_icon refresh $e'); // best-effort; logged in debug builds only
    } finally {
      _working = false;
      if (_again) {
        _again = false;
        unawaited(refresh());
      }
    }
  }

  static Future<bool?> _askDialog(BuildContext context, AppIconSchedule s) => showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(s.title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(21),
                child: Image.asset(
                  'assets/images/app_icons/${s.icon}.webp',
                  width: 92,
                  height: 92,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                s.message.isNotEmpty ? s.message : 'Show our ${s.title} icon on your home screen?',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
              child: const Text('Yes, show it'),
            ),
          ],
        ),
      ).then((v) => v ?? false);
}
