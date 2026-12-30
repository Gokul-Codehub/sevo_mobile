import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/app_cache.dart';
import '../../../core/utils/image_url_helper.dart';
import '../../addresses/domain/address_notifier.dart' show selectedAddressProvider;
import '../../../core/utils/app_logger.dart';

/// True for the grocery side of the app: Groceries Home and every Store page (`store_<slug>`), which live inside it.
/// Anything else (Services Home) resolves categories, services and links against the services catalog.
bool isGroceryPageKey(String pageKey) => pageKey == 'grocery_home' || pageKey.startsWith('store_');

/// Where a Home Studio banner / link goes when tapped.
class StudioDestination {
  const StudioDestination({this.type = 'none', this.value = '', this.slug = ''});

  final String type;
  final String value;
  final String slug;

  factory StudioDestination.fromJson(dynamic raw) {
    if (raw is! Map) return const StudioDestination();
    return StudioDestination(
      type: (raw['type'] ?? 'none').toString(),
      value: (raw['value'] ?? '').toString().trim(),
      slug: (raw['slug'] ?? '').toString().trim(),
    );
  }
}

/// "Show from / hide after" window of a banner or section. The server already hides what is outside the window when it
/// builds the page; the app checks it again so a banner ends on time even when the phone is showing a saved copy.
class StudioSchedule {
  const StudioSchedule({this.startsAt, this.endsAt});

  final DateTime? startsAt;
  final DateTime? endsAt;

  bool get isEmpty => startsAt == null && endsAt == null;

  bool activeAt(DateTime now) {
    if (startsAt != null && now.isBefore(startsAt!)) return false;
    if (endsAt != null && now.isAfter(endsAt!)) return false;
    return true;
  }

  /// The next moment (after [now]) at which this window opens or closes, or null.
  DateTime? nextChangeAfter(DateTime now) {
    DateTime? best;
    for (final t in [startsAt, endsAt]) {
      if (t != null && t.isAfter(now) && (best == null || t.isBefore(best))) best = t;
    }
    return best;
  }

  factory StudioSchedule.fromJson(dynamic raw) {
    if (raw is! Map) return const StudioSchedule();
    DateTime? p(dynamic v) {
      final s = (v ?? '').toString().trim();
      return s.isEmpty ? null : DateTime.tryParse(s)?.toLocal();
    }

    return StudioSchedule(startsAt: p(raw['starts_at']), endsAt: p(raw['ends_at']));
  }
}

class StudioSlide {
  const StudioSlide({
    required this.id,
    required this.imageUrl,
    this.alt = '',
    this.title = '',
    this.destination = const StudioDestination(),
    this.schedule = const StudioSchedule(),
  });

  final StudioSchedule schedule;

  final String id;
  final String imageUrl;
  final String alt;
  final String title;
  final StudioDestination destination;

  factory StudioSlide.fromJson(Map<String, dynamic> j) => StudioSlide(
        id: (j['id'] ?? '').toString(),
        imageUrl: (j['image_url'] ?? '').toString(),
        alt: (j['alt_text'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        destination: StudioDestination.fromJson(j['destination']),
        schedule: StudioSchedule.fromJson(j['schedule']),
      );
}

/// One section of a Home Studio page, as resolved by the server.
class StudioSection {
  const StudioSection({
    required this.id,
    required this.template,
    this.name = '',
    this.settings = const {},
    this.slides = const [],
    this.content = const {},
    this.schedule = const StudioSchedule(),
    this.hadSlides = false,
  });

  final StudioSchedule schedule;

  /// True when the section was published with banners (so it is hidden, not shown empty, once they have all ended).
  final bool hadSlides;

  StudioSection copyWith({List<StudioSlide>? slides}) => StudioSection(
        id: id,
        template: template,
        name: name,
        settings: settings,
        slides: slides ?? this.slides,
        content: content,
        schedule: schedule,
        hadSlides: hadSlides,
      );

  final String id;
  final String template;
  final String name;
  final Map<String, dynamic> settings;
  final List<StudioSlide> slides;

  /// Product / category / service source descriptor (type, ids, category_id,
  /// rule, limit …). Resolved against live catalog data in the app so prices
  /// and stock are never frozen into a published page.
  final Map<String, dynamic> content;

  String get title => (settings['title'] ?? '').toString();

  /// Optional uploaded image shown instead of the title text, and the
  /// admin-chosen title font key (see studio_title.dart).
  String get titleImage => (settings['title_image'] ?? '').toString();
  String get titleFont => (settings['title_font'] ?? '').toString();
  bool flag(String key, {bool fallback = false}) {
    final v = settings[key];
    return v is bool ? v : fallback;
  }

  int intSetting(String key, int fallback) =>
      int.tryParse(settings[key]?.toString() ?? '') ?? fallback;

  factory StudioSection.fromJson(Map<String, dynamic> j) => StudioSection(
        schedule: StudioSchedule.fromJson(j['schedule']),
        hadSlides: j['slides'] is List && (j['slides'] as List).isNotEmpty,
        id: (j['id'] ?? '').toString(),
        template: (j['template'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        settings: j['settings'] is Map ? Map<String, dynamic>.from(j['settings'] as Map) : const {},
        slides: (j['slides'] is List)
            ? (j['slides'] as List)
                .whereType<Map>()
                .map((m) => StudioSlide.fromJson(Map<String, dynamic>.from(m)))
                .where((s) => s.imageUrl.isNotEmpty)
                .toList()
            : const [],
        content: j['content'] is Map ? Map<String, dynamic>.from(j['content'] as Map) : const {},
      );
}

class StudioPage {
  const StudioPage({
    required this.pageKey,
    this.version = 0,
    this.useLegacy = true,
    this.sections = const [],
  });

  final String pageKey;
  final int version;

  /// True when the server says this page is not (yet) served from Home Studio.
  final bool useLegacy;
  final List<StudioSection> sections;

  /// What is visible right now (section + banner ids). The server switches scheduled sections/banners on and off
  /// without changing [version], so this is what tells us the page really changed.
  String get signature => sections.map((s) => '${s.id}:${s.slides.map((x) => x.id).join(',')}').join('|');

  /// The page as it should look at [now]: sections and banners outside their start/end window are removed.
  StudioPage visibleAt(DateTime now) {
    final out = <StudioSection>[];
    for (final sec in sections) {
      if (!sec.schedule.activeAt(now)) continue;
      final live = sec.slides.where((x) => x.schedule.activeAt(now)).toList();
      if (sec.hadSlides && live.isEmpty) continue; // every banner has ended: hide the section
      out.add(live.length == sec.slides.length ? sec : sec.copyWith(slides: live));
    }
    return StudioPage(pageKey: pageKey, version: version, useLegacy: useLegacy, sections: out);
  }

  /// When something on the page next starts or ends (so the app can refresh exactly then), or null.
  DateTime? nextScheduleChange(DateTime now) {
    DateTime? best;
    void consider(DateTime? t) {
      if (t != null && (best == null || t.isBefore(best!))) best = t;
    }

    for (final sec in sections) {
      consider(sec.schedule.nextChangeAfter(now));
      for (final x in sec.slides) {
        consider(x.schedule.nextChangeAfter(now));
      }
    }
    return best;
  }

  factory StudioPage.fromJson(Map<String, dynamic> j) => StudioPage(
        pageKey: (j['page'] ?? '').toString(),
        version: int.tryParse(j['version']?.toString() ?? '') ?? 0,
        useLegacy: j['use_legacy'] != false,
        sections: (j['sections'] is List)
            ? (j['sections'] as List)
                .whereType<Map>()
                .map((m) => StudioSection.fromJson(Map<String, dynamic>.from(m)))
                .where((s) => s.id.isNotEmpty && s.template.isNotEmpty)
                .toList()
            : const [],
      );
}

class HomeStudioRepository {
  HomeStudioRepository({required this.api});

  final ApiClient api;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  // The saved copy is per city: a banner targeted at one city must not be replayed to another.
  String _cacheKey(String pageKey, String city) => 'sevo_home_studio_v1_${pageKey}_${city.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}';

  /// Latest published page. Network first; on any failure falls back to the
  /// last good copy stored on this phone. Returns null when there is nothing
  /// to show, in which case Home keeps its legacy layout.
  Future<StudioPage?> load(String pageKey, {String city = '', void Function()? onLateFresh}) async {
    // Fast path: when a saved copy exists, show it if the network is slow
    // (> 1.5 s) instead of making the customer wait, then refresh quietly
    // once the real answer arrives ([onLateFresh]).
    // Start the network request FIRST: reading the saved copy (encrypted storage) must not delay it.
    final fetch = _fetch(pageKey, city);
    final cached = await _readCache(pageKey, city);
    if (cached == null) {
      return (await fetch) ?? _readCache(pageKey, city);
    }
    try {
      final fresh = await fetch.timeout(const Duration(milliseconds: 1500));
      return fresh ?? cached;
    } on TimeoutException {
      unawaited(fetch.then((fresh) {
        // Only refresh when the server really has something newer.
        if (fresh != null && (fresh.version != cached.version || fresh.signature != cached.signature)) onLateFresh?.call();
      }).catchError((_) {}));
      return cached;
    }
  }

  /// The page saved on this phone by the last successful load, or null. Used to shape the loading skeleton like the
  /// real page; never throws and never touches the network.
  Future<StudioPage?> peekSaved(String pageKey, String city) => _readCache(pageKey, city);

  /// Network fetch; saves/clears the cache. Null on any failure.
  Future<StudioPage?> _fetch(String pageKey, String city) async {
    // One quick retry: the very first request after install often fails while the connection warms up.
    final first = await _fetchOnce(pageKey, city);
    if (first != null) return first;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return _fetchOnce(pageKey, city);
  }

  /// Starts downloading the first banner images into the app's image cache so they are on screen the moment the
  /// sections build, instead of popping in one by one. Fire-and-forget; failures are ignored.
  void _warmImages(StudioPage page) {
    var budget = 8;
    for (final section in page.sections) {
      final urls = <String>[
        if (section.titleImage.isNotEmpty) section.titleImage,
        for (final k in const ['background_image', 'decoration_image', 'footer_image'])
          if ((section.settings[k] ?? '').toString().isNotEmpty) section.settings[k].toString(),
        for (final slide in section.slides) slide.imageUrl,
      ];
      for (final url in urls) {
        if (budget == 0) return;
        if (!url.startsWith('http')) continue;
        budget--;
        // Into the same cache the pictures are shown from. It went into a second one before: downloaded twice, and kept in
        // memory at full size.
        unawaited(AppCache.pictures.getSingleFile(ImageUrlHelper.resolve(url) ?? url).then<void>((_) {}, onError: (Object _) {}));
      }
    }
  }

  Future<StudioPage?> _fetchOnce(String pageKey, String city) async {
    try {
      final response = await api.get('/home/pages/$pageKey/', queryParameters: {if (city.isNotEmpty) 'city': city}).timeout(const Duration(seconds: 7));
      final body = response.data;
      if (body is Map) {
        final inner = body['data'] is Map ? Map<String, dynamic>.from(body['data'] as Map) : Map<String, dynamic>.from(body);
        final page = StudioPage.fromJson(inner);
        if (page.useLegacy) {
          await _clear(pageKey, city);
        } else {
          _warmImages(page);
          // Saving the copy is not needed to show the page - do not make the customer wait for the disk.
          unawaited(_save(pageKey, city, inner));
        }
        return page;
      }
    } catch (e) {
      debugPrint('[HomeStudio] fetch failed for $pageKey: $e');
    }
    return null;
  }

  Future<void> _save(String pageKey, String city, Map<String, dynamic> raw) async {
    try {
      await _storage.write(key: _cacheKey(pageKey, city), value: jsonEncode(raw));
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'home_studio_repository:322 $e'); // best-effort; logged in debug builds only
    }
  }

  Future<void> _clear(String pageKey, String city) async {
    try {
      await _storage.delete(key: _cacheKey(pageKey, city));
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'home_studio_repository:328 $e'); // best-effort; logged in debug builds only
    }
  }

  Future<StudioPage?> _readCache(String pageKey, String city) async {
    try {
      final raw = await _storage.read(key: _cacheKey(pageKey, city));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return StudioPage.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}

final homeStudioRepositoryProvider = Provider<HomeStudioRepository>((ref) {
  return HomeStudioRepository(api: ref.watch(apiClientProvider));
});

/// Home Studio page for `grocery_home` / `services_home`. Never throws: a
/// failure resolves to the cached copy or null, and Home then keeps the
/// layout it already had.
final homeStudioPageProvider =
    FutureProvider.family<StudioPage?, String>((ref, pageKey) async {
  ref.keepAlive();
  // Re-fetch every 90s while the app is open so a page published (or switched
  // on/off) in the admin reaches phones that are already running, instead of
  // keeping the answer from app start. While refreshing, the previous value
  // stays on screen (no flicker).
  var disposed = false;
  ref.onDispose(() => disposed = true);
  // Targeting: the server hides city-targeted sections/banners unless it knows the customer's city.
  final city = ref.watch(selectedAddressProvider.select((a) => (a?.city ?? '').trim()));
  final page = await ref.watch(homeStudioRepositoryProvider).load(
    pageKey,
    city: city,
    onLateFresh: () {
      if (!disposed) ref.invalidateSelf();
    },
  );
  // A failed first load (null: no network answer and nothing saved) must NOT stay for 90 s - that left Home on the
  // old layout until the customer pulled to refresh. Retry quickly (3 s, 6 s, 12 s ...) until it arrives.
  if (page == null) {
    final n = (_studioFailures[pageKey] ?? 0) + 1;
    _studioFailures[pageKey] = n;
    final wait = Duration(seconds: (3 * n).clamp(3, 15));
    final retry = Timer(wait, ref.invalidateSelf);
    ref.onDispose(retry.cancel);
  } else {
    _studioFailures.remove(pageKey);
    // Wake up exactly when a banner / section starts or ends (instead of waiting for the 90 s refresh), so an
    // advertisement disappears at its end time even if the app stays open on Home.
    var wait = const Duration(seconds: 90);
    final next = page.nextScheduleChange(DateTime.now());
    if (next != null) {
      final until = next.difference(DateTime.now()) + const Duration(seconds: 1);
      if (until < wait) wait = until.isNegative ? const Duration(seconds: 1) : until;
    }
    final timer = Timer(wait, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return page?.visibleAt(DateTime.now());
});

final Map<String, int> _studioFailures = {};
