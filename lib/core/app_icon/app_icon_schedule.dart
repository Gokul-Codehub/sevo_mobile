/// One festival icon the admin scheduled (portal: Mobile App Control > App icon).
///
/// The icon itself is inside the app: Android and iPhone do not accept one from the internet. [icon] only names it.
class AppIconSchedule {
  const AppIconSchedule({
    required this.id,
    required this.icon,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    this.askFirst = true,
    this.message = '',
  });

  /// The app's own icon.
  static const String normal = 'default';

  final int id;
  final String icon;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;

  /// iPhone only: ask before changing the icon.
  final bool askFirst;
  final String message;

  static AppIconSchedule? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], icon = raw['icon'], title = raw['title'], message = raw['message'];
    final start = DateTime.tryParse('${raw['starts_at']}'), end = DateTime.tryParse('${raw['ends_at']}');
    if (id is! int || icon is! String || icon.isEmpty || start == null || end == null || !end.isAfter(start)) return null;
    return AppIconSchedule(
      id: id,
      icon: icon,
      title: title is String && title.isNotEmpty ? title : icon,
      startsAt: start.toLocal(),
      endsAt: end.toLocal(),
      askFirst: raw['ask_first'] != false,
      message: message is String ? message : '',
    );
  }

  /// Oldest start first. Null when the server does not know this feature: then the icon is never touched.
  static List<AppIconSchedule>? parseList(Object? block) {
    if (block is! Map || block['schedules'] is! List) return null;
    return [for (final s in block['schedules'] as List) ?tryParse(s)]
      ..sort((a, b) => a.startsAt != b.startsAt ? a.startsAt.compareTo(b.startsAt) : a.id.compareTo(b.id));
  }

  /// The one that shows at [now]. When two overlap, the one that started last wins (same rule as the server).
  static AppIconSchedule? activeAt(List<AppIconSchedule> sorted, DateTime now) {
    AppIconSchedule? active;
    for (final s in sorted) {
      if (!now.isBefore(s.startsAt) && now.isBefore(s.endsAt)) active = s;
    }
    return active;
  }
}
