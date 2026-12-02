import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A small on-disk copy of a few public GET answers (home settings, categories), kept in the app's private folder.
///
/// Why: a plain in-memory cache is lost every time the app is closed completely, so each cold start had to wait for
/// the network before Home could open. With a saved copy the app opens straight away and refreshes in the background.
/// Never throws: any problem reads as "no saved copy".
class DiskGetCache {
  DiskGetCache._();

  static Directory? _dir;

  static Future<Directory> _root() async {
    final d = _dir;
    if (d != null) return d;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}api_get_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    return _dir = dir;
  }

  static String _fileName(String key) {
    // FNV-1a, enough to give each request its own small file.
    var h = 0x811c9dc5;
    for (final c in key.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return '${h.toRadixString(16)}.json';
  }

  static Future<File> _file(String key) async => File('${(await _root()).path}${Platform.pathSeparator}${_fileName(key)}');

  /// The saved copy for [key] and when it was saved (ms since epoch), or null.
  static Future<({int savedAt, dynamic body})?> read(String key) async {
    try {
      final f = await _file(key);
      if (!await f.exists()) return null;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map || decoded['k'] != key) return null;
      final t = decoded['t'];
      if (t is! int) return null;
      return (savedAt: t, body: decoded['b']);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, dynamic body) async {
    try {
      final f = await _file(key);
      await f.writeAsString(jsonEncode({'k': key, 't': DateTime.now().millisecondsSinceEpoch, 'b': body}), flush: true);
    } catch (_) {}
  }

  /// Removes every saved copy (used after an app update, so old-shaped data is never shown).
  static Future<void> clear() async {
    try {
      final d = await _root();
      if (await d.exists()) await d.delete(recursive: true);
      _dir = null;
    } catch (_) {}
  }
}
