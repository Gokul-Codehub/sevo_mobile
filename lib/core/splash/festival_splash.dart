/// A festival splash screen the admin uploaded and scheduled (portal: Mobile App Control > Splash screen).
class FestivalSplash {
  const FestivalSplash({
    required this.id,
    required this.mediaType,
    required this.mediaUrl,
    required this.startsAt,
    required this.endsAt,
    this.mediaSize = 0,
    this.posterUrl = '',
    this.background = 0xFFFFFFFF,
    this.greeting = '',
    this.greetingColor = 0xFFFFFFFF,
    this.mediaPath,
    this.posterPath,
  });

  final int id;

  /// image | video | lottie
  final String mediaType;
  final String mediaUrl;

  /// Bytes; 0 = unknown.
  final int mediaSize;
  final String posterUrl;
  final int background;
  final String greeting;
  final int greetingColor;
  final DateTime startsAt;
  final DateTime endsAt;

  /// The downloaded files. Only a splash that is on the phone is ever shown.
  final String? mediaPath;
  final String? posterPath;

  static const _types = {'image', 'video', 'lottie'};

  static FestivalSplash? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], type = raw['media_type'], url = raw['media_url'], size = raw['media_size'];
    final start = DateTime.tryParse('${raw['starts_at']}'), end = DateTime.tryParse('${raw['ends_at']}');
    if (id is! int || !_types.contains(type) || url is! String || url.isEmpty) return null;
    if (start == null || end == null || !end.isAfter(start)) return null;
    return FestivalSplash(
      id: id,
      mediaType: type as String,
      mediaUrl: url,
      mediaSize: size is int ? size : 0,
      posterUrl: _text(raw['poster_url']),
      background: _color(raw['background']),
      greeting: _text(raw['greeting']),
      greetingColor: _color(raw['greeting_color']),
      startsAt: start.toLocal(),
      endsAt: end.toLocal(),
      mediaPath: raw['media_path'] is String ? raw['media_path'] as String : null,
      posterPath: raw['poster_path'] is String ? raw['poster_path'] as String : null,
    );
  }

  /// Oldest start first. Null when the server does not know this feature: then nothing on the phone is changed.
  static List<FestivalSplash>? parseList(Object? block) {
    if (block is! Map || block['schedules'] is! List) return null;
    return [for (final s in block['schedules'] as List) ?tryParse(s)]
      ..sort((a, b) => a.startsAt != b.startsAt ? a.startsAt.compareTo(b.startsAt) : a.id.compareTo(b.id));
  }

  /// The one that shows at [now]. When two overlap, the one that started last wins (same rule as the server).
  static FestivalSplash? activeAt(List<FestivalSplash> sorted, DateTime now) {
    FestivalSplash? active;
    for (final s in sorted) {
      if (!now.isBefore(s.startsAt) && now.isBefore(s.endsAt)) active = s;
    }
    return active;
  }

  FestivalSplash withFiles({String? media, String? poster}) => FestivalSplash(
        id: id,
        mediaType: mediaType,
        mediaUrl: mediaUrl,
        mediaSize: mediaSize,
        posterUrl: posterUrl,
        background: background,
        greeting: greeting,
        greetingColor: greetingColor,
        startsAt: startsAt,
        endsAt: endsAt,
        mediaPath: media,
        posterPath: poster,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'media_type': mediaType,
        'media_url': mediaUrl,
        'media_size': mediaSize,
        'poster_url': posterUrl,
        'background': _hex(background),
        'greeting': greeting,
        'greeting_color': _hex(greetingColor),
        'starts_at': startsAt.toUtc().toIso8601String(),
        'ends_at': endsAt.toUtc().toIso8601String(),
        'media_path': ?mediaPath,
        'poster_path': ?posterPath,
      };

  static String _text(Object? v) => v is String ? v : '';

  static int _color(Object? v) {
    final hex = v is String && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(v) ? v.substring(1) : 'FFFFFF';
    return 0xFF000000 | int.parse(hex, radix: 16);
  }

  static String _hex(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
