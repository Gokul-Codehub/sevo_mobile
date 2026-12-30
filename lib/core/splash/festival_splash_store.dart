import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';
import '../utils/image_url_helper.dart';
import 'festival_splash.dart';

/// Keeps the scheduled festival splashes on the phone.
///
/// Files are downloaded quietly after the app has opened, days before they are needed. At the next start [loadForLaunch]
/// only reads a small local index, so opening the app never waits for the network. Never throws: any problem means
/// "no festival splash", and the normal SEVONIQ animation plays.
class FestivalSplashStore {
  FestivalSplashStore({
    Future<Directory> Function()? directory,
    Future<void> Function(String url, String path)? download,
    DateTime Function()? clock,
    this.startDelay = const Duration(seconds: 6),
  })  : _directory = directory ?? _defaultDirectory,
        _download = download ?? _defaultDownload,
        _clock = clock ?? DateTime.now;

  static final FestivalSplashStore instance = FestivalSplashStore();

  final Future<Directory> Function() _directory;
  final Future<void> Function(String url, String path) _download;
  final DateTime Function() _clock;

  /// Home's own data goes first.
  final Duration startDelay;

  static const _maxBytes = 5 * 1024 * 1024;
  static const _indexName = 'index.json';

  /// The splash for this start, or null for the normal animation.
  FestivalSplash? forLaunch;

  List<FestivalSplash>? _wanted;
  bool _syncing = false;

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}festival_splash');
  }

  static Future<void> _defaultDownload(String url, String path) async {
    final cancel = CancelToken();
    await Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 60))).download(
      url,
      path,
      cancelToken: cancel,
      onReceiveProgress: (received, total) {
        if (received > _maxBytes || total > _maxBytes) cancel.cancel('too large');
      },
    );
  }

  /// Called once in main(), before the first frame.
  Future<void> loadForLaunch() async {
    if (kIsWeb) return;
    try {
      forLaunch = await _find().timeout(const Duration(milliseconds: 300));
    } catch (_) {
      forLaunch = null;
    }
  }

  Future<FestivalSplash?> _find() async {
    final dir = await _directory();
    final active = FestivalSplash.activeAt(await _readIndex(dir), _clock());
    if (active == null) return null;
    // Only names are saved: iOS moves the app's folder with every update.
    final media = await _existing(dir, active.mediaPath);
    if (media == null) return null;
    return active.withFiles(media: media, poster: await _existing(dir, active.posterPath));
  }

  static Future<String?> _existing(Directory dir, String? name) async {
    if (name == null || name.isEmpty) return null;
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    return await f.exists() && await f.length() > 0 ? f.path : null;
  }

  static Future<List<FestivalSplash>> _readIndex(Directory dir) async {
    final f = File('${dir.path}${Platform.pathSeparator}$_indexName');
    if (!await f.exists()) return const [];
    return FestivalSplash.parseList(jsonDecode(await f.readAsString())) ?? const [];
  }

  /// New schedule list from the server. Null = a server without this feature: keep what is there.
  Future<void> sync(List<FestivalSplash>? wanted) async {
    if (kIsWeb || wanted == null) return;
    _wanted = wanted;
    if (_syncing) return; // the running round picks the newest list up
    _syncing = true;
    try {
      while (_wanted != null) {
        final list = _wanted!;
        _wanted = null;
        await _apply(list);
      }
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'festival_splash sync $e'); // best-effort; logged in debug builds only
    } finally {
      _syncing = false;
    }
  }

  Future<void> _apply(List<FestivalSplash> list) async {
    final dir = await _directory();
    if (!await dir.exists()) {
      if (list.isEmpty) return;
      await dir.create(recursive: true);
    }
    // Dates, texts and cancelled splashes first, so a change counts even when a download fails.
    var ready = <FestivalSplash>[
      for (final s in list)
        s.withFiles(
          media: await _existing(dir, _nameOf(s.id, s.mediaUrl)) == null ? null : _nameOf(s.id, s.mediaUrl),
          poster: await _existing(dir, _nameOf(s.id, s.posterUrl)) == null ? null : _nameOf(s.id, s.posterUrl),
        ),
    ];
    await _writeIndex(dir, ready);

    final missing = ready.any((s) => s.mediaPath == null || (s.posterUrl.isNotEmpty && s.posterPath == null));
    if (missing) {
      await Future<void>.delayed(startDelay);
      final done = <FestivalSplash>[];
      for (final s in ready) {
        done.add(s.withFiles(
          media: s.mediaPath ?? await _fetch(dir, s.id, s.mediaUrl, s.mediaSize),
          poster: s.posterPath ?? await _fetch(dir, s.id, s.posterUrl, 0),
        ));
      }
      ready = done;
      if (_wanted == null) await _writeIndex(dir, ready);
    }
    if (_wanted == null) await _deleteOthers(dir, {_indexName, for (final s in ready) ...[?s.mediaPath, ?s.posterPath]});
  }

  /// Downloads next to the final place and renames, so a half file is never used. Returns the file name, or null.
  Future<String?> _fetch(Directory dir, int id, String url, int size) async {
    final link = url.isEmpty ? null : ImageUrlHelper.resolve(url);
    if (link == null || !link.startsWith('https://')) return null;
    final name = _nameOf(id, url);
    final part = File('${dir.path}${Platform.pathSeparator}$name.part');
    try {
      await _download(link, part.path);
      final length = await part.length();
      if (length == 0 || length > _maxBytes || (size > 0 && length != size)) throw const FileSystemException('incomplete download');
      await part.rename('${dir.path}${Platform.pathSeparator}$name');
      return name;
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'festival_splash download $e'); // tried again at the next start
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      return null;
    }
  }

  /// A new upload has a new URL, so it gets a new file name.
  static String _nameOf(int id, String url) {
    if (url.isEmpty) return '';
    final file = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
    return '${id}_${file.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '')}';
  }

  static Future<void> _writeIndex(Directory dir, List<FestivalSplash> list) async {
    final tmp = File('${dir.path}${Platform.pathSeparator}$_indexName.part');
    await tmp.writeAsString(jsonEncode({'schedules': [for (final s in list) s.toJson()]}), flush: true);
    await tmp.rename('${dir.path}${Platform.pathSeparator}$_indexName');
  }

  static Future<void> _deleteOthers(Directory dir, Set<String> keep) async {
    await for (final e in dir.list()) {
      if (e is! File || keep.contains(e.uri.pathSegments.last)) continue;
      try {
        await e.delete();
      } catch (_) {}
    }
  }
}
