/// Display-only tidy-up of a comma-separated address: drops empty and repeated parts ("05, 05, Bagalur Road" →
/// "05, Bagalur Road") and keeps the first [maxParts] so it fits one or two lines. Never used for storage or quotes.
String compactAddress(String raw, {int maxParts = 3}) {
  final parts = <String>[];
  for (final p in raw.split(',')) {
    final t = p.trim();
    if (t.isEmpty) continue;
    if (parts.isNotEmpty && parts.last.toLowerCase() == t.toLowerCase()) continue;
    if (parts.any((x) => x.toLowerCase() == t.toLowerCase())) continue;
    parts.add(t);
  }
  if (parts.length <= maxParts) return parts.join(', ');
  return parts.take(maxParts).join(', ');
}
