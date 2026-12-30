import 'dart:convert';

/// One button of an offer notification.
class OfferButton {
  const OfferButton({required this.label, required this.action, this.route = '', this.productId = 0});
  final String label;

  /// `open` | `add_to_cart` | `remind`.
  final String action;
  final String route;
  final int productId;

  static OfferButton? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final label = '${raw['label'] ?? ''}'.trim();
    final action = '${raw['action'] ?? ''}';
    if (label.isEmpty || !const {'open', 'add_to_cart', 'remind'}.contains(action)) return null;
    return OfferButton(label: label, action: action, route: '${raw['route'] ?? ''}'.trim(), productId: int.tryParse('${raw['product_id'] ?? ''}') ?? 0);
  }
}

/// One picture of the product carousel.
class OfferSlide {
  const OfferSlide({required this.image, required this.text, required this.route});
  final String image;
  final String text;
  final String route;

  static OfferSlide? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final image = '${raw['image'] ?? ''}'.trim();
    if (!image.startsWith('https://')) return null;
    return OfferSlide(image: image, text: '${raw['text'] ?? ''}'.trim(), route: '${raw['route'] ?? ''}'.trim());
  }
}

/// A marketing push the app draws itself (`type=rich_campaign`): text, picture, up to two buttons, an optional countdown and
/// an optional carousel. Everything comes from the server's data block, so nothing here is fixed in the app.
class OfferPush {
  const OfferPush._(this._data, this.slide);

  final Map<String, String> _data;

  /// Which carousel picture is showing.
  final int slide;

  static const payloadPrefix = 'offer:';
  static const nextAction = 'next';

  /// Null when there is nothing to show (no title).
  static OfferPush? fromData(Map<String, String> data) =>
      (data['title'] ?? '').trim().isEmpty ? null : OfferPush._(Map.unmodifiable(data), 0);

  /// Reads back what [payload] wrote; null for any other kind of notification.
  static OfferPush? fromPayload(String? payload) {
    if (payload == null || !payload.startsWith(payloadPrefix)) return null;
    try {
      final raw = jsonDecode(payload.substring(payloadPrefix.length));
      if (raw is! Map || raw['d'] is! Map) return null;
      final data = {for (final e in (raw['d'] as Map).entries) '${e.key}': '${e.value}'};
      return (data['title'] ?? '').trim().isEmpty ? null : OfferPush._(Map.unmodifiable(data), raw['s'] is int ? raw['s'] as int : 0);
    } catch (_) {
      return null;
    }
  }

  /// Travels with the notification, so a tap (or Next) on a closed app still knows everything.
  String get payload => '$payloadPrefix${jsonEncode({'d': _data, 's': slide})}';

  String get title => _data['title']!.trim();
  String get body => _data['body'] ?? '';
  String get eventKey => (_data['event_key'] ?? '').trim();
  int get campaignId => int.tryParse(_data['campaign_id'] ?? '') ?? 0;
  int get recipientId => int.tryParse(_data['recipient_id'] ?? '') ?? 0;

  /// A test from the admin page: never counted, and shown every time.
  bool get isTest => recipientId == 0;

  /// An app update or service message, not an offer.
  bool get isNotice => eventKey.startsWith('app_notice');

  /// End of the sale; null when there is none.
  DateTime? get endsAt {
    final ms = int.tryParse(_data['ends_at'] ?? '') ?? 0;
    return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  bool get showCountdown => _data['countdown'] == '1' && endsAt != null;
  bool ended(DateTime now) => endsAt != null && !endsAt!.isAfter(now);

  List<OfferButton> get buttons => [for (final b in _list('buttons')) ?OfferButton.tryParse(b)].take(2).toList();
  List<OfferSlide> get slides => [for (final s in _list('slides')) ?OfferSlide.tryParse(s)];

  OfferSlide? get _current {
    final all = slides;
    return all.length < 2 ? null : all[slide % all.length];
  }

  String? get imageUrl {
    final u = _current?.image ?? (_data['image_url'] ?? '').trim();
    return u.startsWith('https://') ? u : null;
  }

  /// Text under the picture: the product of this slide, else the message.
  String get caption => _current == null || _current!.text.isEmpty ? body : _current!.text;

  /// Where a tap goes: the product on show, else the campaign's own link.
  String get route {
    final own = _current?.route ?? '';
    return own.isNotEmpty ? own : (_data['route'] ?? '').trim();
  }

  OfferPush next() => OfferPush._(_data, slides.length < 2 ? 0 : (slide + 1) % slides.length);

  /// Always the same number for one offer, so Next replaces the card instead of adding one. Away from the numbers of the
  /// live tracking cards (900000 and 100000000 to 190000000).
  int get notificationId => 500000000 + (isTest ? campaignId : recipientId) % 90000000;

  /// `b0` / `b1` -> the button; null for a tap on the notification itself or for Next.
  OfferButton? buttonFor(String? actionId) {
    final i = actionId == null || !actionId.startsWith('b') ? null : int.tryParse(actionId.substring(1));
    final all = buttons;
    return i == null || i < 0 || i >= all.length ? null : all[i];
  }

  List<Object?> _list(String key) {
    try {
      final v = jsonDecode(_data[key] ?? '[]');
      return v is List ? v : const [];
    } catch (_) {
      return const [];
    }
  }
}
