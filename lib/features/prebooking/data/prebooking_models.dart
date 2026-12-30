import 'package:decimal/decimal.dart';

Decimal _money(Object? v) => Decimal.tryParse((v ?? '0').toString()) ?? Decimal.zero;
int _int(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;

/// One product the admin made available for Pre Booking.
class PreBookProduct {
  const PreBookProduct({
    required this.sellerProductId,
    required this.title,
    required this.variantLabel,
    required this.packSize,
    required this.unit,
    required this.price,
    required this.categoryName,
  });

  final int sellerProductId;
  final String title;
  final String variantLabel;
  final String packSize;
  final String unit;
  final Decimal? price;
  final String categoryName;

  /// "500 g", "1 kg" ... whichever size text the seller gave.
  String get sizeText {
    for (final s in [packSize, variantLabel, unit]) {
      if (s.trim().isNotEmpty) return s.trim();
    }
    return '';
  }

  factory PreBookProduct.fromJson(Map<String, dynamic> j, String categoryName) => PreBookProduct(
        sellerProductId: _int(j['seller_product_id']),
        title: (j['title'] ?? '').toString(),
        variantLabel: (j['variant_label'] ?? '').toString(),
        packSize: (j['pack_size'] ?? '').toString(),
        unit: (j['unit'] ?? '').toString(),
        price: j['price'] == null ? null : _money(j['price']),
        categoryName: categoryName,
      );
}

class PreBookCategory {
  const PreBookCategory({required this.id, required this.name, required this.products});
  final int id;
  final String name;
  final List<PreBookProduct> products;

  static List<PreBookCategory> parseList(dynamic data) {
    final list = data is List ? data : const [];
    return [
      for (final c in list.whereType<Map>())
        () {
          final m = Map<String, dynamic>.from(c);
          final name = (m['category_name'] ?? '').toString();
          final products = [
            for (final p in (m['products'] is List ? m['products'] as List : const []).whereType<Map>())
              PreBookProduct.fromJson(Map<String, dynamic>.from(p), name),
          ];
          return PreBookCategory(id: _int(m['category_id']), name: name, products: products);
        }(),
    ].where((c) => c.products.isNotEmpty).toList();
  }
}

class PreBookSlot {
  const PreBookSlot({required this.id, required this.label, required this.timeWindow});
  final int id;
  final String label;
  final String timeWindow;
  String get display => timeWindow.isNotEmpty ? timeWindow : label;
}

class PreBookDay {
  const PreBookDay({required this.date, required this.isToday, required this.slots});
  final DateTime date;
  final bool isToday;
  final List<PreBookSlot> slots;
}

class PreBookSlots {
  const PreBookSlots({required this.warehouseId, required this.days, required this.sameDayEnabled, this.codEnabled = false});
  final int? warehouseId;
  final List<PreBookDay> days;
  final bool sameDayEnabled;

  /// Pay on delivery is allowed for pre-orders (admin: Remote settings > preorder_cod_enabled). Off unless the server says so.
  final bool codEnabled;

  factory PreBookSlots.fromJson(dynamic data) {
    final m = data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};
    final days = <PreBookDay>[];
    for (final d in (m['dates'] is List ? m['dates'] as List : const []).whereType<Map>()) {
      final date = DateTime.tryParse((d['date'] ?? '').toString());
      if (date == null) continue;
      final slots = [
        for (final s in (d['slots'] is List ? d['slots'] as List : const []).whereType<Map>())
          PreBookSlot(
            id: _int(s['delivery_slot_id']),
            label: (s['label'] ?? '').toString(),
            timeWindow: (s['time_window'] ?? '').toString(),
          ),
      ].where((s) => s.id > 0).toList();
      days.add(PreBookDay(date: date, isToday: d['is_today'] == true, slots: slots));
    }
    return PreBookSlots(
      warehouseId: int.tryParse((m['warehouse_id'] ?? '').toString()),
      days: days,
      sameDayEnabled: m['same_day_slots_enabled'] == true,
      codEnabled: m['cod_enabled'] == true,
    );
  }
}

class PreBookingItem {
  const PreBookingItem({this.sellerProductId, required this.title, required this.sizeText, required this.quantity, required this.lineAmount});
  final int? sellerProductId;
  final String title;
  final String sizeText;
  final int quantity;
  final Decimal lineAmount;
}

/// A Pre Booking the customer already made.
class PreBooking {
  const PreBooking({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.statusLabel,
    required this.total,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.paymentStatusLabel,
    required this.deliveryAddress,
    required this.date,
    required this.slotWindow,
    required this.rejectionReason,
    required this.fulfilledOrderNumber,
    required this.items,
    required this.createdAt,
  });

  final int id;
  final String orderNumber;
  final String status;
  final String statusLabel;
  final Decimal total;
  final String paymentMethod;
  final String paymentStatus;
  final String paymentStatusLabel;
  final String deliveryAddress;
  final DateTime? date;
  final String slotWindow;
  final String rejectionReason;
  final String? fulfilledOrderNumber;
  final List<PreBookingItem> items;
  final DateTime? createdAt;

  bool get isOnline => paymentMethod.toUpperCase() == 'ONLINE';
  bool get isRejected => status.toUpperCase() == 'REJECTED';
  bool get isCancelled => status.toUpperCase() == 'CANCELLED';
  bool get isFulfilled => status.toUpperCase() == 'FULFILLED';

  /// Still waiting for, or moving through, the seller.
  bool get isActive => !isRejected && !isCancelled && !isFulfilled;

  factory PreBooking.fromJson(Map<String, dynamic> j) => PreBooking(
        id: _int(j['id']),
        orderNumber: (j['order_number'] ?? '').toString(),
        status: (j['status'] ?? '').toString(),
        statusLabel: (j['status_label'] ?? j['status'] ?? '').toString(),
        total: _money(j['total_amount']),
        paymentMethod: (j['payment_method'] ?? '').toString(),
        paymentStatus: (j['payment_status'] ?? '').toString(),
        paymentStatusLabel: (j['payment_status_label'] ?? '').toString(),
        deliveryAddress: (j['delivery_address'] ?? '').toString(),
        date: DateTime.tryParse((j['requested_delivery_date'] ?? '').toString()),
        slotWindow: (j['slot_time_window'] ?? j['delivery_slot_label'] ?? '').toString(),
        rejectionReason: (j['rejection_reason'] ?? '').toString(),
        fulfilledOrderNumber: j['fulfilled_order_number']?.toString(),
        createdAt: DateTime.tryParse((j['created_at'] ?? '').toString()),
        items: [
          for (final i in (j['items'] is List ? j['items'] as List : const []).whereType<Map>())
            PreBookingItem(
              sellerProductId: int.tryParse((i['seller_product_id'] ?? '').toString()),
              title: (i['product_title'] ?? '').toString(),
              sizeText: [i['pack_size'], i['variant_label'], i['unit']]
                  .map((e) => (e ?? '').toString().trim())
                  .firstWhere((s) => s.isNotEmpty, orElse: () => ''),
              quantity: _int(i['quantity']),
              lineAmount: _money(i['line_amount']),
            ),
        ],
      );
}

/// What the server hands back to start an online payment.
class PreBookPaymentIntent {
  const PreBookPaymentIntent({required this.intentId, required this.razorpayOrderId, required this.keyId, required this.amountPaise, required this.amount});
  final int intentId;
  final String razorpayOrderId;
  final String keyId;
  final int amountPaise;
  final Decimal amount;
}
