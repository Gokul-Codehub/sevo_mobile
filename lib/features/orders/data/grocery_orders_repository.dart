import '../../../core/foundation/crash_reporting.dart';
import '../../catalog/data/pack_label.dart';
import 'dart:typed_data';
import 'package:decimal/decimal.dart';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/response_normalizer.dart';
import '../../booking/domain/booking_models.dart' show CartItem;
import '../../booking/domain/cart_notifier.dart' show cartProvider, isUserAuthenticatedProvider;
import '../../booking/domain/marketplace_cart.dart';
import '../../payment/domain/payment_models.dart' show PaymentOrder;
import 'marketplace_online_payment.dart';

/// Where an online payment is, so the screen can show the customer what is happening instead of a blank wait.
/// [idle] = nothing to show. [confirming] = the gateway said "pending" / the confirmation has not reached us yet: show a
/// spinner and keep waiting (the order is created the moment the gateway confirms). [success] = order placed.
/// [unconfirmed] = we waited a long time without confirmation: tell the customer their money is safe and where to look.
enum PaymentPhase { idle, confirming, success, unconfirmed }

/// The stages of a grocery order, in the order the seller and rider move it through (same five steps as the web
/// order tracker). `cancelled` sits outside the line.
enum OrderStage { confirmed, packing, readyForPickup, outForDelivery, delivered, cancelled }

OrderStage stageFromStatus(String? status) => switch ((status ?? '').toUpperCase()) {
      'PACKING' => OrderStage.packing,
      'READY_FOR_PICKUP' => OrderStage.readyForPickup,
      'OUT_FOR_DELIVERY' => OrderStage.outForDelivery,
      'DELIVERED' => OrderStage.delivered,
      'CANCELLED' => OrderStage.cancelled,
      _ => OrderStage.confirmed,
    };

/// One step of the tracker: its title and the one-line explanation under it.
class StageInfo {
  const StageInfo(this.stage, this.title, this.subtitle, this.icon);
  final OrderStage stage;
  final String title;
  final String subtitle;

  /// Shown in the tracker until the step is done (then it becomes a tick).
  final IconData icon;
}

const List<StageInfo> kOrderStages = [
  StageInfo(OrderStage.confirmed, 'Confirmed', 'Order received', Icons.check_circle_outline),
  StageInfo(OrderStage.packing, 'Being packed', 'Your items are being packed', Icons.inventory_2_outlined),
  StageInfo(OrderStage.readyForPickup, 'Ready for pickup', 'Waiting for courier dispatch', Icons.local_shipping_outlined),
  StageInfo(OrderStage.outForDelivery, 'On the way', 'Out for delivery to your doorstep', Icons.delivery_dining_outlined),
  StageInfo(OrderStage.delivered, 'Delivered', 'Successfully delivered', Icons.home_outlined),
];

/// Take Away orders skip the rider: the customer collects the order at the warehouse counter.
const List<StageInfo> kTakeawayStages = [
  StageInfo(OrderStage.confirmed, 'Confirmed', 'Order received', Icons.check_circle_outline),
  StageInfo(OrderStage.packing, 'Being packed', 'Your items are being packed at the warehouse', Icons.inventory_2_outlined),
  StageInfo(OrderStage.readyForPickup, 'Ready to collect', 'Show your pickup code at the warehouse counter', Icons.storefront_outlined),
  StageInfo(OrderStage.delivered, 'Picked up', 'You collected your order', Icons.shopping_bag_outlined),
];

String stageTitle(OrderStage s) => s == OrderStage.cancelled ? 'Cancelled' : kOrderStages.firstWhere((i) => i.stage == s).title;

/// Title of a stage for this kind of order ("Ready to collect" / "Picked up" for Take Away).
String stageTitleFor(OrderStage s, {required bool takeaway}) =>
    takeaway && s != OrderStage.cancelled ? (kTakeawayStages.where((i) => i.stage == s).firstOrNull?.title ?? stageTitle(s)) : stageTitle(s);

/// The warehouse a Take Away order is collected from.
class PickupLocation {
  const PickupLocation({this.name = '', this.address = '', this.phone = '', this.mapsUrl = '', this.latitude, this.longitude});
  final String name;
  final String address;
  final String phone;
  final String mapsUrl;
  final double? latitude;
  final double? longitude;

  static PickupLocation? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return PickupLocation(
      name: (raw['name'] ?? '').toString(),
      address: (raw['address'] ?? '').toString(),
      phone: (raw['contact_phone'] ?? '').toString(),
      mapsUrl: (raw['maps_url'] ?? '').toString(),
      latitude: _d(raw['latitude']),
      longitude: _d(raw['longitude']),
    );
  }
}

/// Whether the cart can be collected (needs every item from one Sevo warehouse) and where.
/// What the server says these items cost, and whether every line is still available.
class MarketplaceQuote {
  const MarketplaceQuote({
    required this.total,
    required this.valid,
    this.discount,
    this.couponCode = '',
    this.couponsEnabled = false,
    this.message = '',
    this.subtotal,
    this.deliveryFee,
    this.freeDeliveryQualified = false,
    this.freeDeliveryThreshold,
    this.tierLabel = '',
    this.pricingError = '',
    this.distanceKm,
    this.offers = const [],
  });

  /// The campaign offers ("Promotions & Campaigns" set in the vendor app) the server lists for this cart, each marked
  /// with whether the cart qualifies yet. Empty when no campaign is running.
  final List<PromoOffer> offers;

  /// The items' total before delivery and coupon (`subtotal`). Null on an older server.
  final Decimal? subtotal;

  /// The delivery charge THE SERVER worked out from the road distance (`delivery_fee`). Null on an older server.
  final Decimal? deliveryFee;
  final bool freeDeliveryQualified;
  final Decimal? freeDeliveryThreshold;
  final String tierLabel;

  /// Why the delivery charge could not be worked out (for example no exact delivery location). Empty when it could.
  final String pricingError;

  /// Road distance from the store to the delivery address, in km (`delivery_distance_km`).
  final double? distanceKm;

  /// What the customer pays (items + delivery, already reduced by [discount] when a coupon applies).
  final Decimal total;
  final bool valid;

  /// Coupon discount worked out BY THE SERVER (`discount_amount`). The app never calculates one itself.
  final Decimal? discount;
  final String couponCode;

  /// True only when the server supports coupons on grocery orders (`coupons_enabled`). Until then the cart hides
  /// the Apply Coupon row.
  final bool couponsEnabled;
  final String message;

  Decimal get discountOrZero => discount ?? Decimal.zero;

  static MarketplaceQuote? fromData(Map data) {
    final total = Decimal.tryParse((data['total'] ?? '').toString());
    if (total == null) return null;
    return MarketplaceQuote(
      total: total,
      valid: data['valid'] == true,
      discount: Decimal.tryParse((data['discount_amount'] ?? '').toString()),
      couponCode: (data['coupon_code'] ?? '').toString(),
      couponsEnabled: data['coupons_enabled'] == true,
      message: (data['coupon_message'] ?? data['message'] ?? '').toString(),
      subtotal: Decimal.tryParse((data['subtotal'] ?? '').toString()),
      deliveryFee: Decimal.tryParse((data['delivery_fee'] ?? '').toString()),
      freeDeliveryQualified: data['free_delivery_qualified'] == true,
      freeDeliveryThreshold: Decimal.tryParse((data['free_delivery_threshold'] ?? '').toString()),
      tierLabel: (data['tier_label'] ?? '').toString(),
      pricingError: (data['pricing_error'] ?? '').toString(),
      distanceKm: double.tryParse((data['delivery_distance_km'] ?? '').toString()),
      offers: PromoOffer.listFrom(data['promotion']),
    );
  }
}

/// One running campaign offer as the server describes it in the quote's `promotion` block: a product at a special price
/// that unlocks once the eligible spend reaches [threshold]. The server decides everything; the app only displays it.
class PromoOffer {
  const PromoOffer({
    required this.campaignId,
    required this.productId,
    required this.title,
    required this.price,
    required this.threshold,
    required this.eligibleSubtotal,
    required this.amountNeeded,
    required this.progress,
    required this.qualified,
    required this.available,
    this.packSize = '',
    this.imageUrl,
    this.reason = '',
  });

  final int campaignId;
  final int productId;
  final String title;
  final String packSize;
  final String? imageUrl;

  /// The offer price of the one unit.
  final Decimal price;
  final Decimal threshold;
  final Decimal eligibleSubtotal;
  final Decimal amountNeeded;

  /// 0-100.
  final int progress;
  final bool qualified;

  /// False when the offer product is out of stock.
  final bool available;

  /// A reason the offer cannot be used here other than "spend more" (for example another warehouse), if any.
  final String reason;

  String get name => packSize.isEmpty ? title : '$title - $packSize';

  static List<PromoOffer> listFrom(Object? raw) {
    if (raw is! Map || raw['has_active_campaign'] != true) return const [];
    final campaigns = raw['campaigns'];
    final entries = campaigns is List && campaigns.isNotEmpty ? campaigns : [raw];
    return [for (final e in entries) ?_tryParse(e)];
  }

  static PromoOffer? _tryParse(Object? e) {
    if (e is! Map) return null;
    final c = e['campaign'];
    if (c is! Map) return null;
    final p = c['product'];
    if (p is! Map) return null;
    final campaignId = int.tryParse((c['id'] ?? '').toString());
    final productId = int.tryParse((p['id'] ?? '').toString());
    if (campaignId == null || productId == null) return null;
    Decimal d(Object? v, Decimal fallback) => Decimal.tryParse((v ?? '').toString()) ?? fallback;
    final threshold = d(e['min_eligible_subtotal'] ?? c['min_eligible_subtotal'], Decimal.fromInt(500));
    final eligible = d(e['eligible_subtotal'], Decimal.zero);
    final needed = e['amount_needed'] != null
        ? d(e['amount_needed'], Decimal.zero)
        : (threshold > eligible ? threshold - eligible : Decimal.zero);
    final reasons = e['rejection_reasons'];
    final reason = reasons is List
        ? reasons.map((r) => r.toString()).firstWhere((r) => !r.startsWith('Add'), orElse: () => '')
        : '';
    return PromoOffer(
      campaignId: campaignId,
      productId: productId,
      title: (p['title'] ?? 'Offer item').toString(),
      packSize: (p['pack_size'] ?? '').toString(),
      imageUrl: (p['image_url'] ?? '').toString().isEmpty ? null : p['image_url'].toString(),
      price: d(c['promotional_price'], Decimal.one),
      threshold: threshold,
      eligibleSubtotal: eligible,
      amountNeeded: needed,
      progress: (int.tryParse((e['progress_percentage'] ?? '0').toString().split('.').first) ?? 0).clamp(0, 100),
      qualified: e['is_qualified'] == true,
      available: p['is_available'] != false,
      reason: reason,
    );
  }
}

/// Where the order is going, so the server can price the delivery from the road distance. Sent with every quote.
class QuoteDestination {
  const QuoteDestination({required this.type, this.lat, this.lng, this.address = ''});

  /// FAST, SLOT or TAKEAWAY.
  final String type;
  final double? lat;
  final double? lng;
  final String address;

  Map<String, Object?> toJson() => {
        'delivery_type': type,
        if (lat != null) 'delivery_latitude': double.parse(lat!.toStringAsFixed(6)),
        if (lng != null) 'delivery_longitude': double.parse(lng!.toStringAsFixed(6)),
        if (address.isNotEmpty) 'delivery_address': address,
      };

  // The provider key compares the place only to ~11 m (4 decimals), so GPS jitter does not trigger a brand new quote.
  // The real coordinates are still what is sent to the server.
  static double? _r(double? v) => v == null ? null : (v * 10000).roundToDouble() / 10000;

  @override
  bool operator ==(Object other) =>
      other is QuoteDestination && other.type == type && _r(other.lat) == _r(lat) && _r(other.lng) == _r(lng) && other.address == address;

  @override
  int get hashCode => Object.hash(type, _r(lat), _r(lng), address);
}

class PickupAvailability {
  const PickupAvailability({required this.available, this.location});
  final bool available;
  final PickupLocation? location;
}

double? _d(Object? v) => v == null ? null : double.tryParse(v.toString());
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

class OrderLine {
  const OrderLine({required this.title, required this.quantity, required this.unitPrice, required this.amount, this.image, this.pack = '', this.id, this.sellerId, this.productId, this.basketId, this.mrp});

  /// The order item's id (needed to return it) and the seller it came from.
  final int? id;
  final int? sellerId;

  /// The Seller Hub product this line was (to order it again), or the combo offer it belonged to.
  final int? productId;
  final int? basketId;
  final String title;
  final int quantity;
  final double unitPrice;
  final double amount;

  /// The product's MRP for one unit when it was ordered; null when the server did not record one.
  final double? mrp;
  final String? image;
  final String pack;

  static OrderLine? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final title = (raw['product_title'] ?? '').toString();
    if (title.isEmpty) return null;
    final qty = (double.tryParse(raw['quantity']?.toString() ?? '') ?? 1).round();
    final unit = _d(raw['unit_price_snapshot']) ?? 0;
    final img = (raw['product_image'] ?? '').toString();
    return OrderLine(
      id: int.tryParse(raw['id']?.toString() ?? ''),
      sellerId: int.tryParse(raw['seller_id']?.toString() ?? ''),
      productId: int.tryParse(raw['seller_product_id']?.toString() ?? ''),
      basketId: int.tryParse(raw['basket_id']?.toString() ?? ''),
      title: title,
      quantity: qty,
      unitPrice: unit,
      amount: _d(raw['line_amount']) ?? unit * qty,
      mrp: _d(raw['mrp_snapshot']),
      image: img.isEmpty ? null : img,
      pack: groceryPackLabel(raw['pack_size']?.toString(), raw['unit']?.toString()),
    );
  }
}

class OrderEvent {
  const OrderEvent({required this.label, required this.at});
  final String label;
  final DateTime? at;

  static OrderEvent? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final status = (raw['mapped_status'] ?? raw['vendor_status'] ?? raw['event_type'] ?? '').toString();
    if (status.isEmpty) return null;
    final stage = stageFromStatus(status);
    final known = ['CONFIRMED', 'PACKING', 'READY_FOR_PICKUP', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CANCELLED'].contains(status.toUpperCase());
    final label = known ? stageTitle(stage) : status.replaceAll('_', ' ').toLowerCase().replaceFirstMapped(RegExp(r'^.'), (m) => m[0]!.toUpperCase());
    return OrderEvent(label: label, at: _t(raw['occurred_at'] ?? raw['received_at']));
  }
}

/// Where the delivery partner is, once the order is on the way.
class RiderInfo {
  const RiderInfo({this.name = 'Delivery Partner', this.phone, this.etaMinutes, this.distanceKm, this.live = false});
  final String name;
  final String? phone;
  final int? etaMinutes;
  final double? distanceKm;
  final bool live;
}

/// The payment link the delivery partner opened at the door. [url] is null while it is still being made.
class RiderPaymentLink {
  const RiderPaymentLink({required this.amount, this.url});
  final double amount;
  final Uri? url;

  static RiderPaymentLink? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final amount = _d(raw['amount']);
    if (amount == null) return null;
    final url = Uri.tryParse((raw['url'] ?? '').toString());
    return RiderPaymentLink(amount: amount, url: url != null && url.isScheme('https') && url.host.isNotEmpty ? url : null);
  }
}

class GroceryOrder {
  const GroceryOrder({
    required this.orderNumber,
    required this.stage,
    required this.statusLabel,
    required this.total,
    required this.createdAt,
    this.sellerName = '',
    this.warehouseName = '',
    this.slot = '',
    this.deliveryAddress = '',
    this.paymentMethod = '',
    this.paymentStatus = '',
    this.subtotal,
    this.deliveryFee,
    this.couponCode = '',
    this.couponDiscount = 0,
    this.deliveryOtp,
    this.items = const [],
    this.events = const [],
    this.sellerLines = const [],
    this.rider,
    this.cancellationPending = false,
    this.canReturn = false,
    this.takeaway = false,
    this.pickupCode,
    this.pickupLocation,
    this.refundStatus = '',
    this.refundId = '',
    this.refundAmount,
    this.refundInitiatedAt,
    this.refundProcessedAt,
    this.canPayOnline = false,
    this.onlineAmount,
    this.riderLink,
    this.canReplace = false,
    this.canClaim = false,
  });

  /// The delivery partner opened a payment link for this cash order. Then that link is the way to pay online.
  final RiderPaymentLink? riderLink;

  /// Returns: the server also offers a replacement / a product claim with photos (`return_options`).
  final bool canReplace;
  final bool canClaim;

  /// Cash order that the server still lets the customer pay online (`cod_payment`), and how much that would be.
  final bool canPayOnline;
  final double? onlineAmount;

  final String orderNumber;
  final OrderStage stage;
  final String statusLabel;

  /// What the customer pays: items + delivery - coupon. The server's `total_amount` is the amount BEFORE the coupon.
  final double total;
  final DateTime? createdAt;
  final String sellerName;
  final String warehouseName;
  final String slot;
  final String deliveryAddress;
  final String paymentMethod;
  final String paymentStatus;
  final double? subtotal;
  final double? deliveryFee;

  /// Coupon used on this order and how much it took off (0 = no coupon).
  final String couponCode;
  final double couponDiscount;
  final String? deliveryOtp;
  final List<OrderLine> items;
  final List<OrderEvent> events;
  final List<SellerLine> sellerLines;
  final RiderInfo? rider;
  final bool cancellationPending;
  final bool canReturn;

  /// Refund tracking from the server: '' (none) | INITIATED | PROCESSED | FAILED.
  final String refundStatus;
  final String refundId;
  final double? refundAmount;
  final DateTime? refundInitiatedAt;
  final DateTime? refundProcessedAt;

  /// Take Away: collected at the warehouse, no rider. [pickupCode] is only sent while the order is ready to collect.
  final bool takeaway;
  final String? pickupCode;
  final PickupLocation? pickupLocation;

  bool get isTakeaway => takeaway;
  List<StageInfo> get stages => takeaway ? kTakeawayStages : kOrderStages;

  /// Position of the current stage on this order's tracker (-1 when cancelled).
  int get stepIndex => stage == OrderStage.cancelled ? -1 : stages.indexWhere((s) => s.stage == stage).clamp(0, stages.length - 1).toInt();

  String get stageLabel => stageTitleFor(stage, takeaway: takeaway);
  bool get showPickupCode => takeaway && stage == OrderStage.readyForPickup && (pickupCode ?? '').isNotEmpty;

  bool get isActive => stage != OrderStage.delivered && stage != OrderStage.cancelled;

  /// 0..1 along the five tracker steps (a cancelled order shows no progress).
  double get progress => stage == OrderStage.cancelled ? 0 : (stepIndex + 1) / stages.length;

  /// Only until the rider has it. Mirrors the server rule: once out for delivery the order can no longer be cancelled.
  bool get canCancel => !cancellationPending && (stage == OrderStage.confirmed || stage == OrderStage.packing || stage == OrderStage.readyForPickup);

  /// The code to give the rider, shown only while the order is on the way.
  bool get showOtp => stage == OrderStage.outForDelivery && (deliveryOtp ?? '').isNotEmpty;

  bool get isCod => paymentMethod.toUpperCase().contains('COD') || paymentMethod.toUpperCase().contains('CASH');

  static GroceryOrder? tryParse(Object? input) {
    if (input is! Map) return null;
    // The orders list nests most fields under `detail`; the order endpoint has them at the top level.
    final raw = <Object?, Object?>{if (input['detail'] is Map) ...(input['detail'] as Map), ...input};
    final number = (raw['order_number'] ?? '').toString();
    if (number.isEmpty) return null;
    final slotRaw = raw['delivery_slot'];
    final slot = slotRaw is Map ? (slotRaw['label'] ?? slotRaw['name'] ?? '').toString() : (slotRaw ?? '').toString();
    final live = raw['live_tracking'];
    RiderInfo? rider;
    if (live is Map && live['technician'] is Map) {
      final t = live['technician'] as Map;
      rider = RiderInfo(
        name: (t['name'] ?? 'Delivery Partner').toString(),
        phone: (t['phone'] ?? '').toString().isEmpty ? null : t['phone'].toString(),
        etaMinutes: int.tryParse(live['eta_minutes']?.toString() ?? ''),
        distanceKm: _d(live['distance_km']),
        live: live['freshness'] == 'LIVE',
      );
    }
    final lines = raw['seller_lines'];
    final beforeCoupon = _d(raw['total_amount']) ?? 0;
    final coupon = (_d(raw['discount_amount']) ?? 0).clamp(0, beforeCoupon).toDouble();
    return GroceryOrder(
      orderNumber: number,
      stage: stageFromStatus(raw['status']?.toString()),
      statusLabel: (raw['status_label'] ?? '').toString(),
      // Rounded to the paisa, so 110.10 - 15.20 does not become 94.89999.
      total: ((beforeCoupon - coupon) * 100).roundToDouble() / 100,
      couponCode: (raw['coupon_code'] ?? '').toString(),
      couponDiscount: coupon,
      createdAt: _t(raw['created_at']),
      sellerName: (raw['seller_name'] ?? '').toString(),
      warehouseName: (raw['warehouse_name'] ?? '').toString(),
      slot: slot,
      deliveryAddress: (raw['delivery_address'] ?? '').toString(),
      paymentMethod: (raw['payment_method'] ?? '').toString(),
      paymentStatus: (raw['payment_status'] ?? '').toString(),
      subtotal: _d(raw['subtotal_amount']),
      deliveryFee: _d(raw['delivery_fee']),
      deliveryOtp: (raw['delivery_otp'] ?? (live is Map ? live['delivery_otp'] : null))?.toString(),
      items: [for (final i in (raw['items'] is List ? raw['items'] as List : const [])) ?OrderLine.tryParse(i)],
      events: [for (final e in (raw['events'] is List ? raw['events'] as List : const [])) ?OrderEvent.tryParse(e)],
      sellerLines: [for (final l in (lines is List ? lines : const [])) ?SellerLine.tryParse(l)],
      rider: rider,
      cancellationPending: raw['cancellation_pending'] == true,
      canReturn: raw['can_return'] == true,
      takeaway: raw['is_takeaway'] == true || (raw['delivery_type'] ?? '').toString().toUpperCase() == 'TAKEAWAY',
      pickupCode: (raw['pickup_code'] ?? '').toString().isEmpty ? null : raw['pickup_code'].toString(),
      pickupLocation: PickupLocation.tryParse(raw['pickup_location']),
      // The server tracks refunds as NONE | INITIATED | PROCESSING | PROCESSED | FAILED; the app shows none / in progress / sent / issue.
      refundStatus: switch ((raw['refund_status'] ?? '').toString().toUpperCase()) {
        'NONE' => '',
        'PROCESSING' => 'INITIATED',
        final v => v,
      },
      refundId: (raw['refund_transaction_id'] ?? raw['refund_id'] ?? '').toString(),
      refundAmount: (_d(raw['refund_amount']) ?? 0) > 0 ? _d(raw['refund_amount']) : null,
      refundInitiatedAt: _t(raw['refund_initiated_at']),
      refundProcessedAt: _t(raw['refund_completed_at'] ?? raw['refund_processed_at']),
      canPayOnline: raw['cod_payment'] is Map && (raw['cod_payment'] as Map)['can_pay_online'] == true,
      onlineAmount: raw['cod_payment'] is Map ? _d((raw['cod_payment'] as Map)['amount']) : null,
      riderLink: raw['cod_payment'] is Map ? RiderPaymentLink.tryParse((raw['cod_payment'] as Map)['rider_link']) : null,
      canReplace: raw['return_options'] is Map && (raw['return_options'] as Map)['replacement'] == true,
      canClaim: raw['return_options'] is Map && (raw['return_options'] as Map)['claims'] == true,
    );
  }
}

/// One seller's part of an order that ships from several sellers.
class SellerLine {
  const SellerLine({required this.sellerName, required this.stage, required this.statusLabel, this.id, this.sellerId});
  final int? id;
  final int? sellerId;
  final String sellerName;
  final OrderStage stage;
  final String statusLabel;

  static SellerLine? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return SellerLine(
      id: int.tryParse(raw['id']?.toString() ?? ''),
      sellerId: int.tryParse(raw['seller_id']?.toString() ?? ''),
      sellerName: (raw['seller_name'] ?? '').toString(),
      stage: stageFromStatus(raw['status']?.toString()),
      statusLabel: (raw['status_label'] ?? '').toString(),
    );
  }
}

/// One statutory document for an order: a tax invoice per seller once delivered, and a credit note if it was reversed.
class OrderInvoice {
  const OrderInvoice({required this.sellerId, required this.sellerName, required this.number, required this.isCreditNote, required this.total});
  final int sellerId;
  final String sellerName;
  final String number;
  final bool isCreditNote;
  final double total;

  static OrderInvoice? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final seller = int.tryParse(raw['seller_id']?.toString() ?? '');
    final number = (raw['invoice_number'] ?? '').toString();
    if (seller == null || number.isEmpty) return null;
    return OrderInvoice(
      sellerId: seller,
      sellerName: (raw['seller_name'] ?? '').toString(),
      number: number,
      isCreditNote: (raw['document_type'] ?? '').toString().toUpperCase().contains('CREDIT'),
      total: double.tryParse(raw['grand_total']?.toString() ?? '') ?? 0,
    );
  }
}

/// Everything the marketplace checkout needs besides the cart (same fields the web store sends).
class MarketplaceCheckout {
  const MarketplaceCheckout({
    required this.address,
    required this.name,
    required this.phone,
    required this.email,
    required this.instant,
    required this.idempotencyKey,
    this.paymentMethod = 'COD',
    this.lat,
    this.lng,
    this.slotId,
    this.slotLabel,
    this.slotDate,
    this.slotStart,
    this.slotEnd,
    this.takeaway = false,
    this.couponCode,
  });

  /// Coupon the customer applied. The server checks it again and works out the discount.
  final String? couponCode;

  /// Take Away: the customer collects at the warehouse (no address, slot or rider).
  final bool takeaway;

  final String address;
  final String name;
  final String phone;
  final String email;
  final double? lat;
  final double? lng;

  /// "Instant" delivery (no slot) versus a scheduled Seller Hub slot.
  final bool instant;
  final int? slotId;
  final String? slotLabel;
  final String? slotDate; // yyyy-MM-dd
  final String? slotStart; // HH:mm
  final String? slotEnd;
  final String idempotencyKey;

  /// `COD` (cash on delivery) or `UPI` (online: the server picks the gateway).
  final String paymentMethod;

  static String _iso(String date, String hhmm) => '${date}T${hhmm.length == 5 ? '$hhmm:00' : hhmm}';
  static double? _six(double? v) => v == null ? null : double.parse(v.toStringAsFixed(6));

  Map<String, Object?> toJson() {
    if (takeaway) {
      return {
        'delivery_address': address,
        'customer_name': name,
        'customer_phone': phone,
        'customer_email': email,
        'payment_method': paymentMethod,
        'fulfilment_type': 'STORE_PICKUP',
        'delivery_type': 'TAKEAWAY',
        'delivery_slot': 'Take Away',
        if ((couponCode ?? '').isNotEmpty) 'coupon_code': couponCode,
        if (_six(lat) != null) 'delivery_latitude': _six(lat),
        if (_six(lng) != null) 'delivery_longitude': _six(lng),
      };
    }
    final scheduled = !instant && slotDate != null;
    return {
      'delivery_address': address,
      'customer_name': name,
      'customer_phone': phone,
      'customer_email': email,
      'payment_method': paymentMethod,
      'fulfilment_type': 'DELIVERY',
      'delivery_type': instant ? 'FAST' : 'SLOT',
      'delivery_slot': instant ? 'Immediate' : (slotLabel ?? ''),
      if ((couponCode ?? '').isNotEmpty) 'coupon_code': couponCode,
      if (scheduled && slotId != null) 'delivery_slot_id': slotId,
      if (scheduled) 'delivery_date': slotDate,
      if (scheduled && slotStart != null) 'delivery_slot_start': _iso(slotDate!, slotStart!),
      if (scheduled && slotEnd != null) 'delivery_slot_end': _iso(slotDate!, slotEnd!),
      if (_six(lat) != null) 'delivery_latitude': _six(lat),
      if (_six(lng) != null) 'delivery_longitude': _six(lng),
    };
  }
}

/// One coupon the customer can see in the cart's "Available coupons" list (`GET /orders/marketplace/coupons/available/`).
/// [applicable] says whether the server accepts it on the cart right now; when not, [message] says why.
class AvailableCoupon {
  const AvailableCoupon({
    required this.code,
    this.description = '',
    this.discountType = 'percent',
    this.discountValue = '',
    this.minOrderAmount = '',
    this.maxDiscountAmount = '',
    this.validUntil,
    this.applicable = false,
    this.discountAmount = '',
    this.message = '',
  });

  final String code;
  final String description;
  final String discountType;
  final String discountValue;
  final String minOrderAmount;
  final String maxDiscountAmount;
  final DateTime? validUntil;
  final bool applicable;
  final String discountAmount;
  final String message;

  static String trimNumber(String v) {
    final d = double.tryParse(v);
    if (d == null) return v;
    return d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(2);
  }

  /// "10% OFF" or "₹50 OFF".
  String get headline => discountType == 'percent' ? '${trimNumber(discountValue)}% OFF' : '₹${trimNumber(discountValue)} OFF';

  static AvailableCoupon? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final code = (raw['code'] ?? '').toString().trim();
    if (code.isEmpty) return null;
    String s(String k) => (raw[k] ?? '').toString();
    return AvailableCoupon(
      code: code,
      description: s('description'),
      discountType: s('discount_type').isEmpty ? 'percent' : s('discount_type'),
      discountValue: s('discount_value'),
      minOrderAmount: s('min_order_amount'),
      maxDiscountAmount: s('max_discount_amount'),
      validUntil: DateTime.tryParse(s('valid_until'))?.toLocal(),
      applicable: raw['applicable'] == true,
      discountAmount: s('discount_amount'),
      message: s('message'),
    );
  }
}

/// Fast Delivery / Take Away operating hours, set by the super admin in the Seller Hub Store Profile
/// (`GET /orders/marketplace/operating-hours/`). Slot Delivery is never limited by these hours.
class StoreHours {
  const StoreHours({
    this.configured = false,
    this.openNow = true,
    this.openingLabel = '',
    this.closingLabel = '',
  });

  final bool configured;
  final bool openNow;
  final String openingLabel;
  final String closingLabel;

  /// True when Fast Delivery and Take Away must be switched off right now.
  bool get closed => configured && !openNow;

  static StoreHours? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return StoreHours(
      configured: raw['configured'] == true,
      openNow: raw['open_now'] != false,
      openingLabel: (raw['opening_label'] ?? '').toString(),
      closingLabel: (raw['closing_label'] ?? '').toString(),
    );
  }
}

/// Codes of a failed online payment: the customer closed the payment screen, or the gateway gave no clear answer (money
/// may still have moved, so the order can turn up later).
const kPaymentCancelled = 'PAYMENT_CANCELLED';
const kPaymentUnclear = 'PAYMENT_UNCLEAR';

class GroceryOrdersRepository {
  GroceryOrdersRepository({required this.api});
  final ApiClient api;

  /// Places a grocery order the way the web store does: put the cart on the server (`/carts/marketplace/`), then
  /// `POST /orders/marketplace/checkout/`. The server creates the order, reserves Seller Hub stock and hands it to
  /// the seller to pack. Returns the order(s) created (one per fulfilment group).
  Future<Result<List<GroceryOrder>>> place(List<CartItem> items, MarketplaceCheckout checkout) async {
    final entries = marketplaceCartEntries(items);
    if (entries.isEmpty) return const Failure(ValidationError('Your cart has nothing that can be ordered.'));
    try {
      await _putCartOnServer(entries);
      await _ensureAvailable();
      final response = await _step(
        'checkout',
        () => api.post(
          '/orders/marketplace/checkout/',
          data: checkout.toJson(),
          // Placing an order reserves stock and tells the sellers, so it may take longer than an ordinary read: give it a
          // full minute instead of the app's usual 20 s (an order that is placed while the app gives up leaves the cart full).
          options: Options(
            headers: {'Idempotency-Key': checkout.idempotencyKey},
            receiveTimeout: const Duration(seconds: 60),
            sendTimeout: const Duration(seconds: 60),
          ),
        ),
      );
      return ResponseNormalizer.extract(response, (data) {
        final m = data is Map ? data : const {};
        final all = m['orders'] is List && (m['orders'] as List).isNotEmpty ? m['orders'] as List : [m];
        final orders = [for (final o in all) ?GroceryOrder.tryParse(o)];
        if (orders.isEmpty) throw const ParseError();
        return orders;
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Orders this customer placed after [since]. Used when the checkout answer was lost (timeout, bad connection): the
  /// order may well have been placed, and the app must not leave the customer looking at a full cart.
  Future<List<GroceryOrder>> recentOrdersSince(DateTime since) async {
    final r = await myOrders();
    if (r is! Success<List<GroceryOrder>>) return const [];
    return [for (final o in r.data) if (o.createdAt != null && o.createdAt!.isAfter(since)) o];
  }

  /// The server's price for these items right now (`POST /api/carts/marketplace/quote/`). Does not touch the saved
  /// cart. Returns null when the quote could not be fetched, in which case the order simply goes ahead as before.
  Future<MarketplaceQuote?> quote(List<CartItem> items, {String? couponCode, QuoteDestination? destination}) async {
    final entries = marketplaceCartEntries(items);
    if (entries.isEmpty) return null;
    // One quiet retry on a busy / rate-limited / temporarily failing server (429, 5xx, no connection): without it the
    // whole quote - and the Special offers card that rides on it - silently vanished for that cart.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await api.post(
          '/carts/marketplace/quote/',
          data: {
            'items': [for (final e in entries) e.toJson()],
            if ((couponCode ?? '').isNotEmpty) 'coupon_code': couponCode,
            if (destination != null) ...destination.toJson(),
          },
        );
        final body = response.data;
        final data = body is Map ? body['data'] : null;
        if (data is! Map) {
          debugPrint('[Quote] unexpected response shape: ${body.runtimeType}');
          return null;
        }
        final promo = data['promotion'];
        debugPrint('[Quote] ok; promotion=${promo is Map ? 'has_active_campaign=${promo['has_active_campaign']} campaigns=${(promo['campaigns'] as List?)?.length ?? 0}' : promo}');
        return MarketplaceQuote.fromData(data);
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        debugPrint('[Quote] failed (attempt ${attempt + 1}) status=$code body=${e.response?.data}');
        final retryable = code == null || code == 429 || code >= 500;
        if (attempt == 0 && retryable) {
          await Future<void>.delayed(const Duration(milliseconds: 900));
          continue;
        }
        return null;
      } on Exception catch (e) {
        debugPrint('[Quote] failed: $e');
        return null;
      }
    }
    return null;
  }

  /// The Fast Delivery / Take Away hours; null when they could not be fetched (then nothing is switched off).
  Future<StoreHours?> operatingHours() async {
    try {
      final response = await api.get('/orders/marketplace/operating-hours/');
      final result = ResponseNormalizer.extract(response, (data) {
        final h = StoreHours.tryParse(data);
        if (h == null) throw const ParseError();
        return h;
      });
      return result is Success<StoreHours> ? result.data : null;
    } on Exception {
      return null;
    }
  }

  /// The coupons to show in the cart's list, each marked with whether it works on these items. The cart is put on the
  /// server first because the server judges the saved cart.
  Future<Result<List<AvailableCoupon>>> availableCoupons(List<CartItem> items) async {
    final entries = marketplaceCartEntries(items);
    if (entries.isEmpty) return const Failure(ValidationError('Your cart has nothing that can be ordered.'));
    try {
      await _putCartOnServer(entries);
      final response = await api.get('/orders/marketplace/coupons/available/');
      return ResponseNormalizer.extract(response, (data) {
        final m = data is Map ? data : const {};
        final list = m['coupons'] is List ? m['coupons'] as List : const [];
        return [for (final c in list) ?AvailableCoupon.tryParse(c)];
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Asks the server to apply [code] to these items. The server decides whether the coupon is valid and how much it
  /// takes off; a refusal comes back as a [Failure] carrying the server's own message.
  Future<Result<MarketplaceQuote>> applyCoupon(List<CartItem> items, String code, {QuoteDestination? destination}) async {
    final entries = marketplaceCartEntries(items);
    if (entries.isEmpty) return const Failure(ValidationError('Your cart has nothing that can be ordered.'));
    try {
      final response = await api.post(
        '/carts/marketplace/quote/',
        data: {
          'items': [for (final e in entries) e.toJson()],
          'coupon_code': code.trim(),
          if (destination != null) ...destination.toJson(),
        },
      );
      return ResponseNormalizer.extract(response, (data) {
        final q = data is Map ? MarketplaceQuote.fromData(data) : null;
        if (q == null) throw const ParseError();
        return q;
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Take Away: can the cart be collected, and from where? The server reads the cart's warehouse, so the cart is put
  /// on the server first (same as at checkout).
  Future<Result<PickupAvailability>> pickupLocation(List<CartItem> items) async {
    final entries = marketplaceCartEntries(items);
    if (entries.isEmpty) return const Failure(ValidationError('Your cart has nothing that can be ordered.'));
    try {
      await _putCartOnServer(entries);
      final response = await _step('pickup-location', () => api.get('/orders/marketplace/pickup-location/'));
      return ResponseNormalizer.extract(response, (data) {
        final m = data is Map ? data : const {};
        return PickupAvailability(available: m['available'] == true, location: PickupLocation.tryParse(m['location']));
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// `GET /api/orders/my/` - every order family merged; only the grocery (marketplace) ones are kept.
  Future<Result<List<GroceryOrder>>> myOrders() async {
    try {
      final response = await api.get('/orders/my/', queryParameters: const {'type': 'marketplace'});
      return ResponseNormalizer.extract(response, (data) {
        final list = data is List ? data : (data is Map && data['results'] is List ? data['results'] as List : const []);
        final orders = <GroceryOrder>[];
        var dropped = 0;
        for (final o in list) {
          if (o is! Map || o['order_type'] != 'marketplace') continue;
          final parsed = GroceryOrder.tryParse(o);
          if (parsed == null) {
            dropped++;
          } else {
            orders.add(parsed);
          }
        }
        // Orders that could not be read were silently left out of the list; tell Crashlytics so a data-shape bug is
        // seen by us instead of showing up as "my order is missing".
        if (dropped > 0) {
          CrashReporting.instance.recordNonFatal(StateError('myOrders: $dropped of ${list.length} orders could not be parsed'));
        }
        return orders;
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// `GET /api/orders/marketplace/<n>/` - the order with its items, timeline events, OTP and live rider block.
  Future<Result<GroceryOrder>> detail(String orderNumber) async {
    try {
      final response = await api.get('/orders/marketplace/$orderNumber/');
      return ResponseNormalizer.extract(response, (data) => GroceryOrder.tryParse(data) ?? (throw const UnknownError()));
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// Runs one call of the order sequence. A server-side failure (5xx) is turned into a message that says which step
  /// failed and what the server answered, because "our server had a problem" gives nobody anything to act on.
  Future<T> _step<T>(String step, Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      final body = e.response?.data;
      debugPrint('[ORDER] step=$step status=$code body=$body');
      if (code != null && code >= 500) {
        final m = body is Map ? body : const {};
        final said = (m['message'] ?? m['error'] ?? m['detail'] ?? '').toString().trim();
        final tag = (m['code'] ?? '').toString().trim();
        throw ValidationError(
          'We could not place your order right now'
          '${said.isEmpty ? '' : ': $said'}'
          '. Please try again, or contact support and quote: $step $code${tag.isEmpty ? '' : ' $tag'}.',
          code: tag.isEmpty ? null : tag,
        );
      }
      rethrow;
    }
  }

  /// Before any order or payment starts, ask the server whether every line is still available in the quantity asked
  /// for, so the customer hears it now with a clear message instead of a rejected order at the last step. A failure of
  /// this check itself never blocks the order; the checkout still enforces stock.
  ///
  /// For stock shortfalls, [ValidationError.extra] carries `stockCaps`:
  /// `{sellerProductId: availableQty}` so the cart can highlight those lines
  /// instead of only showing a vague banner.
  Future<void> _ensureAvailable() async {
    try {
      final response = await api.post('/carts/marketplace/revalidate/', data: <String, dynamic>{});
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      if (data is Map && data['valid'] == false) {
        final lines = data['items'] is List ? data['items'] as List : const [];
        final stockCaps = <int, int>{};
        var stock = false;
        for (final raw in lines) {
          if (raw is! Map) continue;
          final code = (raw['code'] ?? '').toString().toUpperCase();
          if (code != 'INSUFFICIENT_STOCK') continue;
          stock = true;
          final pid = int.tryParse(
                (raw['seller_product_id'] ?? raw['product_id'] ?? raw['id'] ?? '').toString(),
              ) ??
              0;
          final available = int.tryParse(
                (raw['available_quantity'] ?? raw['available'] ?? raw['stock'] ?? '').toString(),
              ) ??
              0;
          if (pid > 0) stockCaps[pid] = available < 0 ? 0 : available;
        }
        throw ValidationError(
          stock
              ? (stockCaps.isEmpty
                  ? 'Some items exceed what is left in stock. Please reduce the quantity and try again.'
                  : 'Please reduce quantity on the highlighted items — only the in-stock amount can be ordered.')
              : 'Some items in your cart are no longer available. Please remove them and try again.',
          code: stock ? 'INSUFFICIENT_STOCK' : 'PRODUCT_UNAVAILABLE',
          extra: stockCaps.isEmpty ? const {} : {'stockCaps': stockCaps},
        );
      }
    } on DioException {
      // Could not reach the check; carry on and let checkout decide.
    }
  }

  /// Start from an empty server cart so the order is exactly what the customer sees, not what an earlier attempt (or
  /// the website) left behind.
  Future<void> _putCartOnServer(List<MarketplaceCartEntry> entries) async {
    // One request, one transaction: a rejected line leaves the existing cart untouched. Older servers without this
    // endpoint answer 404/405, and then the original clear-and-add-each sequence runs.
    try {
      await _step(
        'cart-replace',
        () => api.post('/carts/marketplace/replace/', data: {'items': [for (final e in entries) e.toJson()]}),
      );
      return;
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 405) rethrow;
    }
    await _step('cart-clear', () => api.post('/carts/marketplace/clear/', data: <String, dynamic>{}));
    for (final e in entries) {
      await _step('cart-add', () => api.post('/carts/marketplace/items/', data: e.toJson()));
    }
  }

  /// Pays online, the way the web store does: the cart goes to the server, the server creates the payment with the
  /// gateway it is configured for, the customer pays in that gateway, and the server verifies and only then creates
  /// the order. If anything fails before verification, no order exists and the cart is untouched.
  Future<Result<List<GroceryOrder>>> payOnline(
    List<CartItem> items,
    MarketplaceCheckout checkout, {
    required PaymentLauncher launcher,
    void Function(PaymentPhase phase)? onPhase,
    Duration confirmTimeout = const Duration(minutes: 6),
    Duration failureCheckTimeout = const Duration(seconds: 45),
    Duration pollInterval = const Duration(seconds: 5),
  }) async {
    // Orders created after this moment can only be the one being paid for now.
    final startedAt = DateTime.now().subtract(const Duration(seconds: 15));
    final entries = marketplaceCartEntries(items);
    if (entries.isEmpty) return const Failure(ValidationError('Your cart has nothing that can be ordered.'));
    PaymentOrder order;
    try {
      await _putCartOnServer(entries);
      await _ensureAvailable();
      final response = await _step('payment-start', () => api.post('/orders/marketplace/checkout/initiate-payment/', data: checkout.toJson()));
      final init = ResponseNormalizer.extract(response, (data) => PaymentOrder.fromJson(data is Map ? Map<String, dynamic>.from(data) : const {}));
      switch (init) {
        case Success(:final data):
          order = data;
        case Failure(:final error):
          return Failure(error);
      }
    } on Exception catch (e) {
      return Failure(_err(e));
    }
    if (order.orderId.isEmpty) return const Failure(ParseError());

    final done = await launcher.launch(order, name: checkout.name, email: checkout.email, phone: checkout.phone);
    if (!done.askServer) {
      // The customer closed the payment screen: nothing was paid, say so straight away.
      if (done.cancelledByUser) {
        // One quick look first: if the payment actually went through just before the screen closed, show the order.
        try {
          final placed = await recentOrdersSince(startedAt);
          if (placed.isNotEmpty) return Success(placed);
        } catch (_) {}
        return Failure(ValidationError(done.message ?? 'Payment was not completed. You have not been charged.', code: kPaymentCancelled));
      }
      // Any other gateway error can still end with money captured (UPI left "pending", bank timeout). Wait briefly and
      // look for an order before telling the customer it failed - and never invite a second payment while unsure.
      onPhase?.call(PaymentPhase.confirming);
      final placed = await _waitForOrders(startedAt, timeout: failureCheckTimeout, interval: pollInterval);
      if (placed.isNotEmpty) {
        onPhase?.call(PaymentPhase.success);
        return Success(placed);
      }
      onPhase?.call(PaymentPhase.idle);
      return Failure(ValidationError('${plainGatewayReason(done.message)} If money was deducted, your order will appear in My Bookings shortly - please check there before paying again.', code: kPaymentUnclear));
    }
    try {
      final response = await api.post('/orders/marketplace/checkout/verify-payment/', data: {
        'order_id': order.orderId,
        'transaction_id': done.paymentId,
        'signature': done.signature,
      });
      return ResponseNormalizer.extract(response, (data) {
        final m = data is Map ? data : const {};
        final all = m['orders'] is List && (m['orders'] as List).isNotEmpty ? m['orders'] as List : [m];
        final orders = [for (final o in all) ?GroceryOrder.tryParse(o)];
        if (orders.isEmpty) throw const ParseError();
        return orders;
      });
    } on Exception catch (e) {
      final err = _err(e);
      // The gateway says the payment is still pending, or the confirmation did not reach us. The customer may have
      // paid: the gateway also tells the server directly, so the order can still appear in a few minutes. Show the
      // customer a "confirming" screen and keep checking, instead of an error they can only guess about.
      onPhase?.call(PaymentPhase.confirming);
      final placed = await _waitForOrders(startedAt, timeout: confirmTimeout, interval: pollInterval);
      if (placed.isNotEmpty) {
        onPhase?.call(PaymentPhase.success);
        return Success(placed);
      }
      onPhase?.call(PaymentPhase.unconfirmed);
      debugPrint('[Payment] still unconfirmed after ${confirmTimeout.inSeconds}s: $err');
      return const Failure(ValidationError('We could not confirm your payment yet. If money was deducted, your order will appear in My Bookings shortly.', code: 'PAYMENT_UNCONFIRMED'));
    }
  }

  /// Pays a Cash on Delivery order online after it was placed: the server opens the payment for what is still due, the
  /// customer pays in the gateway, and the server verifies it. The order stays a cash order until that succeeds.
  Future<Result<GroceryOrder>> payCashOrderOnline(
    String orderNumber, {
    required PaymentLauncher launcher,
    String name = '',
    String email = '',
    String phone = '',
    void Function(PaymentPhase phase)? onPhase,
    Duration confirmTimeout = const Duration(minutes: 3),
    Duration failureCheckTimeout = const Duration(seconds: 30),
    Duration pollInterval = const Duration(seconds: 5),
  }) async {
    PaymentOrder payment;
    try {
      final response = await api.post('/orders/marketplace/$orderNumber/pay-online/', data: const <String, dynamic>{});
      final start = ResponseNormalizer.extract(response, (data) => PaymentOrder.fromJson(data is Map ? Map<String, dynamic>.from(data) : const {}));
      switch (start) {
        case Success(:final data):
          payment = data;
        case Failure(:final error):
          return Failure(error);
      }
    } on Exception catch (e) {
      return Failure(_err(e));
    }
    if (payment.orderId.isEmpty) return const Failure(ParseError());

    final done = await launcher.launch(payment, name: name, email: email, phone: phone);
    if (!done.askServer) {
      if (done.cancelledByUser) {
        // One look first: the payment may have gone through just before the screen was closed.
        if (await _cashOrderPaid(orderNumber)) return Success(await _paidOrder(orderNumber));
        return const Failure(ValidationError('Payment was not completed. You can still pay in cash.', code: kPaymentCancelled));
      }
      onPhase?.call(PaymentPhase.confirming);
      if (await _waitForCashOrderPaid(orderNumber, timeout: failureCheckTimeout, interval: pollInterval)) {
        onPhase?.call(PaymentPhase.success);
        return Success(await _paidOrder(orderNumber));
      }
      onPhase?.call(PaymentPhase.idle);
      return Failure(ValidationError('${plainGatewayReason(done.message)} If money was deducted, this order will show as paid shortly - please check before paying again.', code: kPaymentUnclear));
    }
    try {
      await api.post('/orders/marketplace/checkout/verify-payment/', data: {
        'order_id': payment.orderId,
        'transaction_id': done.paymentId,
        'signature': done.signature,
      });
      return Success(await _paidOrder(orderNumber));
    } on Exception catch (e) {
      final err = _err(e);
      // Paid twice (the rider had just taken the cash) or cancelled meanwhile: the server is sending the money back.
      if (err is ValidationError && err.code == 'PAYMENT_REFUNDED') return Failure(err);
      onPhase?.call(PaymentPhase.confirming);
      if (await _waitForCashOrderPaid(orderNumber, timeout: confirmTimeout, interval: pollInterval)) {
        onPhase?.call(PaymentPhase.success);
        return Success(await _paidOrder(orderNumber));
      }
      onPhase?.call(PaymentPhase.unconfirmed);
      debugPrint('[Payment] cash order $orderNumber still unconfirmed: $err');
      return const Failure(ValidationError('We could not confirm your payment yet. If money was deducted, this order will show as paid shortly.', code: 'PAYMENT_UNCONFIRMED'));
    }
  }

  /// The order after a successful payment. A page that cannot be read right now (weak signal) must never look like a
  /// failed payment, so then only what is certain is returned; the order page loads the rest itself.
  Future<GroceryOrder> _paidOrder(String orderNumber) async {
    final r = await detail(orderNumber);
    if (r is Success<GroceryOrder>) return r.data;
    return GroceryOrder.tryParse({'order_number': orderNumber, 'payment_method': 'ONLINE', 'payment_status': 'PAID'})!;
  }

  /// Asks the server, which asks the gateway. Never throws: no answer counts as "not paid yet".
  Future<bool> _cashOrderPaid(String orderNumber) async {
    try {
      final response = await api.post('/orders/marketplace/$orderNumber/pay-online/check/', data: const <String, dynamic>{});
      final r = ResponseNormalizer.extract(response, (data) => data is Map && data['paid'] == true);
      return r is Success<bool> && r.data;
    } catch (e) {
      debugPrint('[Payment] payment check failed: $e');
      return false;
    }
  }

  Future<bool> _waitForCashOrderPaid(String orderNumber, {required Duration timeout, required Duration interval}) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (await _cashOrderPaid(orderNumber)) return true;
      if (DateTime.now().add(interval).isAfter(deadline)) return false;
      await Future<void>.delayed(interval);
    }
  }

  /// Checks the customer's orders every [interval] until one placed after [since] shows up, or [timeout] passes.
  /// Returns the new orders (empty when none appeared). Never throws: a failed check is just tried again.
  Future<List<GroceryOrder>> _waitForOrders(DateTime since, {required Duration timeout, required Duration interval}) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      try {
        final placed = await recentOrdersSince(since);
        if (placed.isNotEmpty) return placed;
      } catch (e) {
        debugPrint('[Payment] order check failed, will retry: $e');
      }
      if (DateTime.now().add(interval).isAfter(deadline)) return const [];
      await Future<void>.delayed(interval);
    }
  }

  /// `GET /api/orders/marketplace/<n>/invoices/` - the invoices / credit notes issued so far (none before delivery).
  Future<Result<List<OrderInvoice>>> invoices(String orderNumber) async {
    try {
      final response = await api.get('/orders/marketplace/$orderNumber/invoices/');
      return ResponseNormalizer.extract(response, (data) {
        final list = data is List ? data : (data is Map && data['invoices'] is List ? data['invoices'] as List : const []);
        return [for (final i in list) ?OrderInvoice.tryParse(i)];
      });
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// `GET /api/orders/marketplace/<n>/invoice/<seller>/` - the invoice as a PDF.
  Future<Result<Uint8List>> invoicePdf(String orderNumber, int sellerId) async {
    try {
      final response = await api.get<List<int>>(
        '/orders/marketplace/$orderNumber/invoice/$sellerId/',
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data;
      if (data == null || data.isEmpty) return const Failure(ValidationError('The invoice is not available yet.'));
      return Success(Uint8List.fromList(data));
    } on DioException catch (e) {
      // A refusal (e.g. not delivered yet) comes back as a normal JSON error; show its message.
      return Failure(e.error is ApiError ? e.error! as ApiError : const ValidationError('The invoice is not available yet.'));
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  /// `POST /api/orders/marketplace/<n>/cancel/`.
  Future<Result<void>> cancel(String orderNumber, {String reason = 'Customer cancelled order'}) async {
    try {
      final response = await api.post('/orders/marketplace/$orderNumber/cancel/', data: {'cancellation_reason': reason});
      return ResponseNormalizer.extract(response, (_) {});
    } on Exception catch (e) {
      return Failure(_err(e));
    }
  }

  ApiError _err(Object e) {
    if (e is ApiError) return e;
    if (e is DioException && e.error is ApiError) return e.error! as ApiError;
    return const NetworkError();
  }
}

final groceryOrdersRepositoryProvider = Provider<GroceryOrdersRepository>((ref) => GroceryOrdersRepository(api: ref.watch(apiClientProvider)));

/// The server's price for the grocery cart to one destination, delivery charge included. Re-fetches when the cart,
/// address, delivery mode or coupon changes. Null when there is nothing to quote or the quote could not be fetched.
final marketplaceDeliveryQuoteProvider =
    FutureProvider.autoDispose.family<MarketplaceQuote?, ({QuoteDestination destination, String coupon})>((ref, key) async {
  final items = marketplaceLines(ref.watch(cartProvider));
  if (items.isEmpty) return null;
  // Wait a moment first: quick + / - taps rebuild this provider, and only the LAST one should reach the server
  // (before, every tap sent its own full quote).
  var superseded = false;
  ref.onDispose(() => superseded = true);
  // 220 ms: long enough to merge quick + / - taps into one request, short enough that the bill catches up at once.
  await Future<void>.delayed(const Duration(milliseconds: 220));
  if (superseded) return null;
  return ref.read(groceryOrdersRepositoryProvider).quote(
        items,
        couponCode: key.coupon.isEmpty ? null : key.coupon,
        destination: key.destination,
      );
});

/// Fetched each time the cart opens; null (unknown) leaves every delivery mode available.
final storeHoursProvider = FutureProvider.autoDispose<StoreHours?>(
  (ref) => ref.read(groceryOrdersRepositoryProvider).operatingHours(),
);

/// The customer's marketplace orders. Kept alive so coming back to Bookings / Orders paints the last list at once (a
/// background refresh follows); it is rebuilt when the customer signs in or out so one account never sees another's list.
/// A failed fetch is retried once quietly before the error is reported.
final groceryOrdersProvider = FutureProvider<List<GroceryOrder>>((ref) async {
  final signedIn = ref.watch(isUserAuthenticatedProvider);
  if (!signedIn) return const <GroceryOrder>[];
  final repo = ref.watch(groceryOrdersRepositoryProvider);
  var r = await repo.myOrders();
  if (r is Failure<List<GroceryOrder>>) {
    await Future<void>.delayed(const Duration(milliseconds: 800));
    r = await repo.myOrders();
  }
  return switch (r) {
    Success(:final data) => data,
    Failure(:final error) => throw error,
  };
});

final groceryInvoicesProvider = FutureProvider.autoDispose.family<List<OrderInvoice>, String>((ref, number) async {
  final r = await ref.watch(groceryOrdersRepositoryProvider).invoices(number);
  return switch (r) {
    Success(:final data) => data,
    Failure() => const <OrderInvoice>[], // no invoices (yet) is not an error worth showing
  };
});

final groceryOrderProvider = FutureProvider.autoDispose.family<GroceryOrder, String>((ref, number) async {
  final r = await ref.watch(groceryOrdersRepositoryProvider).detail(number);
  return switch (r) {
    Success(:final data) => data,
    Failure(:final error) => throw error,
  };
});
