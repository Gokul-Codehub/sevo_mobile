import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:path_provider/path_provider.dart';
import '../utils/app_logger.dart';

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

  // Long product lists are packed and unpacked on another thread, so scrolling and animations never wait for them.
  static const _bigText = 60 * 1024;
  static Object? _unpack(String text) => jsonDecode(text);
  static String _pack(Map<String, dynamic> copy) => jsonEncode(copy);

  static bool _isBig(dynamic body) {
    dynamic list = body;
    for (var i = 0; i < 3 && list is Map; i++) {
      list = list['results'] ?? list['data'];
    }
    return list is List && list.length > 20;
  }

  /// The saved copy for [key] and when it was saved (ms since epoch), or null.
  static Future<({int savedAt, dynamic body})?> read(String key) async {
    try {
      final f = await _file(key);
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      final decoded = text.length > _bigText ? await compute(_unpack, text) : jsonDecode(text);
      if (decoded is! Map || decoded['k'] != key) return null;
      final t = decoded['t'];
      if (t is! int) return null;
      return (savedAt: t, body: decoded['b']);
    } catch (_) {
      return null;
    }
  }

  static bool _pruned = false;
  static int _writes = 0;

  /// Keeps the folder small: deletes copies older than [maxAge] and, when more than [maxFiles] or [maxBytes] remain, the
  /// oldest ones.
  /// Runs once per app start (from the first write). Never throws.
  static Future<void> prune({int maxFiles = 400, int maxBytes = 25 * 1024 * 1024, Duration maxAge = const Duration(days: 7)}) async {
    try {
      final d = await _root();
      final files = <({File file, DateTime modified, int bytes})>[];
      await for (final e in d.list()) {
        if (e is! File) continue;
        final s = await e.stat();
        files.add((file: e, modified: s.modified, bytes: s.size));
      }
      final cutoff = DateTime.now().subtract(maxAge);
      final keep = <({File file, DateTime modified, int bytes})>[];
      for (final f in files) {
        if (f.modified.isBefore(cutoff)) {
          try {
            await f.file.delete();
          } catch (e) {
            AppLogger.d('[SWALLOWED]', 'disk_get_cache:70 $e'); // best-effort; logged in debug builds only
          }
        } else {
          keep.add(f);
        }
      }
      keep.sort((a, b) => b.modified.compareTo(a.modified)); // the newest first
      var bytes = 0;
      final tooMany = [
        for (final (i, f) in keep.indexed)
          if ((bytes += f.bytes) > maxBytes || i >= maxFiles) f,
      ];
      if (tooMany.isNotEmpty) {
        for (final f in tooMany) {
          try {
            await f.file.delete();
          } catch (e) {
            AppLogger.d('[SWALLOWED]', 'disk_get_cache:80 $e'); // best-effort; logged in debug builds only
          }
        }
      }
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'disk_get_cache:83 $e'); // best-effort; logged in debug builds only
    }
  }

  static Future<void> write(String key, dynamic body) async {
    if (!_pruned) {
      _pruned = true;
      unawaited(prune());
    }
    try {
      final f = await _file(key);
      // Written next to it first and then swapped in, so a read never meets a half-written copy.
      final part = File('${f.path}.${++_writes}.part');
      final copy = {'k': key, 't': DateTime.now().millisecondsSinceEpoch, 'b': body};
      await part.writeAsString(_isBig(body) ? await compute(_pack, copy) : jsonEncode(copy));
      await part.rename(f.path);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'disk_get_cache:94 $e'); // best-effort; logged in debug builds only
    }
  }

  /// Removes every saved copy (used after an app update, so old-shaped data is never shown).
  static Future<void> clear() async {
    try {
      final d = await _root();
      if (await d.exists()) await d.delete(recursive: true);
      _dir = null;
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'disk_get_cache:103 $e'); // best-effort; logged in debug builds only
    }
  }
}
