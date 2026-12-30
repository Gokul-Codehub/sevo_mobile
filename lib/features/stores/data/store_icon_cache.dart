import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/image_url_helper.dart';
import '../../../shared/widgets/app_remote_image.dart';

/// The icons of the store tabs, ready before the tabs are drawn: read from the phone (or downloaded once), decoded at
/// the small size they are shown at and kept in memory. The splash screen fills it, so Home's first frame has them.
class StoreIconCache {
  StoreIconCache({Future<Uint8List> Function(String url)? fetch, Future<bool> Function(ImageProvider image)? decode, this.retryAfter = const [Duration(seconds: 1), Duration(seconds: 3)]})
      : _fetch = fetch ?? _fromPhoneOrNetwork,
        _decode = decode ?? _decodeNow;

  static final StoreIconCache instance = StoreIconCache();

  /// Wide enough for the 22 px tab on the sharpest screens; decoding the full upload would only cost time.
  static const _decodeWidth = 128;

  final Future<Uint8List> Function(String url) _fetch;

  /// Gets the icon ready to draw and tells whether it is a one-colour drawing, see [isOneColour].
  final Future<bool> Function(ImageProvider image) _decode;

  /// Pauses before the next try after a failed download.
  final List<Duration> retryAfter;

  final Map<String, ImageProvider> _ready = {};
  final Set<String> _oneColour = {};
  final Map<String, Future<ImageProvider?>> _loading = {};

  /// The icon if it can be drawn right now, without any wait.
  ImageProvider? ready(String url) => _ready[url];

  /// True for a drawing in one colour on a see-through background (all line icons). It can take any colour, so the tab
  /// draws it dark on a light header and light on a dark one. A colourful icon keeps its own colours.
  bool isOneColour(String url) => _oneColour.contains(url);

  /// The icon as soon as it can be drawn; null when it could not be loaded (asked for again next time).
  Future<ImageProvider?> load(String url) {
    final have = _ready[url];
    if (have != null) return Future.value(have);
    return _loading[url] ??= _load(url).whenComplete(() {
      _loading.remove(url); // in a block: returning the removed future would make it wait for itself
    });
  }

  /// Gets all of [urls] ready. Never throws.
  Future<void> warm(Iterable<String> urls) async {
    await Future.wait([for (final u in urls.toSet()) if (u.isNotEmpty) load(u)]);
  }

  Future<ImageProvider?> _load(String url) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final image = ResizeImage(MemoryImage(await _fetch(url)), width: _decodeWidth);
        if (await _decode(image)) _oneColour.add(url);
        return _ready[url] = image;
      } catch (e) {
        AppLogger.d('[Stores]', 'icon not loaded (${attempt + 1}): $e');
        if (attempt >= retryAfter.length) return null;
        await Future<void>.delayed(retryAfter[attempt]);
      }
    }
  }

  static Future<Uint8List> _fromPhoneOrNetwork(String url) async {
    final address = ImageUrlHelper.resolve(url) ?? url;
    final files = AppRemoteImage.imageCache;
    final saved = await files.getFileFromCache(address);
    if (saved != null) {
      // Shown at once even when it is old; the phone's copy is renewed for the next start.
      if (saved.validTill.isBefore(DateTime.now())) {
        unawaited(files.downloadFile(address).then<void>((_) {}, onError: (Object _) {}));
      }
      return saved.file.readAsBytes();
    }
    final file = await files.downloadFile(address).timeout(const Duration(seconds: 12));
    return file.file.readAsBytes();
  }

  /// Looks at the pixels (red, green, blue, alpha): see-through around it, and everything else the same colour.
  @visibleForTesting
  static bool isOneColourDrawing(Uint8List rgba) {
    var clear = 0, solid = 0, r = 0, g = 0, b = 0;
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 16) clear++;
      if (a < 200) continue; // soft edges say nothing about the colour
      solid++;
      r += rgba[i];
      g += rgba[i + 1];
      b += rgba[i + 2];
    }
    // Without see-through parts it is a photo or a tile: in one colour it would be a plain block.
    if (solid == 0 || clear * 4 < rgba.length * 0.15) return false;
    r ~/= solid;
    g ~/= solid;
    b ~/= solid;
    var other = 0;
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      if (rgba[i + 3] < 200) continue;
      if ((rgba[i] - r).abs() > 40 || (rgba[i + 1] - g).abs() > 40 || (rgba[i + 2] - b).abs() > 40) other++;
    }
    return other <= solid * 0.03;
  }

  static Future<bool> _look(ui.Image image) async {
    try {
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      return pixels != null && isOneColourDrawing(pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes));
    } catch (_) {
      return false; // keeps its own colours
    }
  }

  static Future<bool> _decodeNow(ImageProvider image) {
    final done = Completer<bool>();
    final stream = image.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    var answered = false;
    listener = ImageStreamListener((info, _) async {
      if (answered) return info.dispose();
      answered = true;
      stream.removeListener(listener);
      final oneColour = await _look(info.image);
      info.dispose();
      done.complete(oneColour);
    }, onError: (e, _) {
      if (answered) return;
      answered = true;
      stream.removeListener(listener);
      done.completeError(e);
    });
    stream.addListener(listener);
    return done.future;
  }
}
