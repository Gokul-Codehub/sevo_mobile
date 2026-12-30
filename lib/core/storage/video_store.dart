import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';

/// Banner videos on the phone. The player used to stream the same video again at every start of the app; now it is saved
/// once, after it has been playing for a while, and played from the phone from then on.
class VideoStore {
  VideoStore({Future<Directory> Function()? directory, Future<void> Function(String url, String path)? download, this.wait = const Duration(seconds: 20)})
      : _directory = directory ?? _defaultDirectory,
        _download = download ?? _defaultDownload;

  static final VideoStore instance = VideoStore();

  static const folder = 'banner_videos';
  static const maxFiles = 6;
  static const maxTotalBytes = 40 * 1024 * 1024;
  static const _maxOneBytes = 15 * 1024 * 1024;

  final Future<Directory> Function() _directory;
  final Future<void> Function(String url, String path) _download;

  /// The page's own pictures go first; somebody who only looks in briefly downloads nothing extra.
  final Duration wait;

  Directory? _dir;
  final Set<String> _names = {};
  final Set<String> _saving = {};

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}$folder');

  static Future<void> _defaultDownload(String url, String path) async {
    final cancel = CancelToken();
    await Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 60))).download(
      url,
      path,
      cancelToken: cancel,
      onReceiveProgress: (received, total) {
        if (received > _maxOneBytes || total > _maxOneBytes) cancel.cancel('too large');
      },
    );
  }

  /// One readable, unique file name per address.
  static String nameFor(String url) {
    var a = 0x811c9dc5;
    var b = 5381;
    for (final c in url.codeUnits) {
      a = ((a ^ c) * 0x01000193) & 0xFFFFFFFF;
      b = (b * 33 + c) & 0xFFFFFFFF;
    }
    return '${a.toRadixString(16)}${b.toRadixString(16)}.mp4';
  }

  /// Reads which videos are there. Until then, and whenever something is wrong, videos are simply streamed.
  Future<void> load() async {
    try {
      final dir = await _directory();
      await dir.create(recursive: true);
      _names.clear();
      await for (final f in dir.list()) {
        if (f is! File) continue;
        final name = f.uri.pathSegments.last;
        name.endsWith('.mp4') ? _names.add(name) : await f.delete(); // the rest of a broken download
      }
      _dir = dir;
    } catch (e) {
      AppLogger.d('[Cache]', 'videos not read: $e');
    }
  }

  /// The saved file of [url], or null.
  File? fileFor(String url) {
    final dir = _dir;
    final name = nameFor(url);
    return dir == null || !_names.contains(name) ? null : File('${dir.path}${Platform.pathSeparator}$name');
  }

  /// Saves [url] for the next time. Never throws.
  Future<void> save(String url) async {
    final name = nameFor(url);
    if (_dir == null || _names.contains(name) || !_saving.add(name)) return;
    try {
      await Future<void>.delayed(wait);
      final dir = _dir;
      if (dir == null) return;
      final part = File('${dir.path}${Platform.pathSeparator}$name.part');
      await _download(url, part.path);
      if (!await part.exists() || await part.length() == 0) return;
      await part.rename('${dir.path}${Platform.pathSeparator}$name');
      _names.add(name);
      await _prune(keep: name);
    } catch (e) {
      AppLogger.d('[Cache]', 'video not saved: $e');
    } finally {
      _saving.remove(name);
    }
  }

  /// The saved file cannot be played: stream it again.
  Future<void> forget(String url) async {
    final file = fileFor(url);
    _names.remove(nameFor(url));
    try {
      await file?.delete();
    } catch (e) {
      AppLogger.d('[Cache]', 'video not removed: $e');
    }
  }

  Future<void> _prune({required String keep}) async {
    final files = <({File file, String name, DateTime at, int bytes})>[];
    for (final name in _names) {
      final f = File('${_dir!.path}${Platform.pathSeparator}$name');
      final s = await f.stat();
      files.add((file: f, name: name, at: s.modified, bytes: s.size));
    }
    // The new one first, then the others from new to old.
    files.sort((x, y) => x.name == keep ? -1 : (y.name == keep ? 1 : y.at.compareTo(x.at)));
    var count = 0;
    var bytes = 0;
    for (final f in files) {
      count++;
      bytes += f.bytes;
      if (f.name == keep || (count <= maxFiles && bytes <= maxTotalBytes)) continue;
      _names.remove(f.name);
      await f.file.delete();
    }
  }

  Future<void> clear() async {
    final dir = _dir ?? await _directory();
    _names.clear();
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    _dir = dir;
  }
}
