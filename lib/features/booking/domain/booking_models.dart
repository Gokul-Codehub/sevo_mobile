import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:equatable/equatable.dart';

import '../../../core/network/response_normalizer.dart';
import '../../../core/utils/image_url_helper.dart';
import '../../addresses/domain/address_models.dart';
import '../../catalog/domain/catalog_models.dart';
import 'booking_status.dart';
import '../../../core/utils/app_logger.dart';

export 'booking_status.dart';

/// Single item in the customer's cart.
class CartItem extends Equatable {
  const CartItem({
    required this.service,
    this.quantity = 1,
    this.customNotes,
    this.comboKey,
    this.comboTitle,
    this.comboUnitQty = 1,
    this.isPromotional = false,
    this.campaignId,
  });

  final ServiceItem service;
  final int quantity;
  final String? customNotes;

  /// A campaign offer line ("Promotions & Campaigns" from the vendor app): the same product at the campaign's special
  /// price, one unit per order, chosen from the offer card in the cart. It is a separate line from the same product
  /// bought normally, and [campaignId] tells the server which campaign it belongs to.
  final bool isPromotional;
  final int? campaignId;

  /// Set when this line is one of the products of a combo offer: every product
  /// of the same combo + selection shares the key, and the cart shows them
  /// together under [comboTitle]. [comboUnitQty] is how many of this product
  /// one combo contains (so the combo count is `quantity / comboUnitQty`).
  /// The order itself is still placed per product.
  final String? comboKey;
  final String? comboTitle;
  final int comboUnitQty;

  bool get isComboLine => comboKey != null;

  Decimal get unitPrice => service.effectivePrice;
  Decimal get totalPrice => unitPrice * Decimal.fromInt(quantity);

  CartItem copyWith({
    ServiceItem? service,
    int? quantity,
    String? customNotes,
  }) =>
      CartItem(
        service: service ?? this.service,
        quantity: quantity ?? this.quantity,
        customNotes: customNotes ?? this.customNotes,
        comboKey: comboKey,
        comboTitle: comboTitle,
        comboUnitQty: comboUnitQty,
        isPromotional: isPromotional,
        campaignId: campaignId,
      );

  Map<String, dynamic> toJson() => {
        'service_id': service.id,
        'service_slug': service.slug,
        'service_title': service.title,
        'quantity': quantity,
        'unit_price': unitPrice.toString(),
        'total_price': totalPrice.toString(),
        if (service.selectedOption != null) ...{
          'option_id': service.selectedOption!.id,
          'option_name': service.selectedOption!.name,
        },
        if (customNotes != null) 'notes': customNotes,
      };

  Map<String, dynamic> toStorageJson() => {
        'service': service.toJson(),
        'quantity': quantity,
        if (customNotes != null) 'custom_notes': customNotes,
        if (comboKey != null) 'combo_key': comboKey,
        if (comboTitle != null) 'combo_title': comboTitle,
        if (comboKey != null) 'combo_unit_qty': comboUnitQty,
        if (isPromotional) 'is_promotional': true,
        if (isPromotional && campaignId != null) 'campaign_id': campaignId,
      };

  factory CartItem.fromStorageJson(Map<String, dynamic> json) {
    final rawSrv = json['service'];
    final Map<String, dynamic> srvMap;
    if (rawSrv is Map) {
      srvMap = Map<String, dynamic>.from(rawSrv);
    } else {
      srvMap = {
        'id': json['service_id'] ?? json['id'] ?? 1,
        'title': json['title'] ?? json['service_title'] ?? 'Service',
        'slug': json['slug'] ?? json['service_slug'] ?? 'service',
        'price': json['price'] ?? json['unit_price'] ?? '0',
        if (json['unit'] != null) 'unit': json['unit'],
      };
    }
    return CartItem(
      service: ServiceItem.fromJson(srvMap),
      quantity: parseInt(json['quantity'], fallback: 1),
      customNotes: json['custom_notes']?.toString() ?? json['notes']?.toString(),
      comboKey: json['combo_key']?.toString(),
      comboTitle: json['combo_title']?.toString(),
      comboUnitQty: parseInt(json['combo_unit_qty'], fallback: 1),
      isPromotional: json['is_promotional'] == true,
      campaignId: json['campaign_id'] == null ? null : int.tryParse(json['campaign_id'].toString()),
    );
  }

  @override
  List<Object?> get props => [service, quantity, customNotes, comboKey, comboTitle, comboUnitQty, isPromotional, campaignId];
}

/// Information about assigned service professional.
class TechnicianInfo extends Equatable {
  const TechnicianInfo({
    required this.id,
    required this.name,
    this.phone,
    this.profilePictureUrl,
    this.rating,
    this.completedJobsCount,
    this.currentLatitude,
    this.currentLongitude,
    this.trackingToken,
    this.vehicleNumber,
    this.vehicleType,
  });

  final int id;
  final String name;
  final String? phone;
  final String? profilePictureUrl;
  // Fixed 2026-08-27: rating/completedJobsCount previously defaulted to a
  // hardcoded 4.9 / 0 whenever the backend omitted them, so every
  // technician looked identically "4.9 stars" regardless of reality.
  // Nullable now — the UI shows these only when the backend actually sent
  // them, instead of inventing a rating no customer gave.
  final double? rating;
  final int? completedJobsCount;
  final double? currentLatitude;
  final double? currentLongitude;
  final String? trackingToken;
  // Goods-transport jobs: the assigned vehicle (Cus detail serializer).
  final String? vehicleNumber;
  final String? vehicleType;

  /// Null when the server has not named anyone yet (blank name, or its generic placeholder labels).
  static TechnicianInfo? tryParse(Map<String, dynamic> json) {
    final raw = '${json['name'] ?? json['full_name'] ?? ''}'.trim();
    final lower = raw.toLowerCase();
    if (raw.isEmpty || lower == 'null' || lower == 'service partner' || lower == 'assigned service professional') {
      return null;
    }
    return TechnicianInfo.fromJson(json);
  }

  factory TechnicianInfo.fromJson(Map<String, dynamic> json) {
    final named = '${json['name'] ?? ''}'.trim();
    final fullName = '${json['full_name'] ?? ''}'.trim();
    return TechnicianInfo(
      id: parseInt(json['id']),
      name: named.isNotEmpty ? named : (fullName.isNotEmpty ? fullName : 'Assigned Professional'),
      phone: json['phone']?.toString() ?? json['phone_number']?.toString(),
      profilePictureUrl: ImageUrlHelper.resolve(
        json['profile_picture']?.toString() ?? json['avatar']?.toString(),
      ),
      rating: parseDoubleOrNull(json['rating']),
      completedJobsCount: parseIntOrNull(json['completed_jobs_count']),
      currentLatitude: parseDoubleOrNull(json['latitude'] ?? json['current_lat']),
      currentLongitude: parseDoubleOrNull(json['longitude'] ?? json['current_lng']),
      trackingToken: json['tracking_token']?.toString() ?? json['token']?.toString(),
      vehicleNumber: _nonEmpty(json['vehicle_number']),
      vehicleType: _nonEmpty(json['vehicle_type']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (phone != null) 'phone': phone,
        if (profilePictureUrl != null) 'profile_picture': profilePictureUrl,
        if (rating != null) 'rating': rating,
        if (completedJobsCount != null) 'completed_jobs_count': completedJobsCount,
        if (currentLatitude != null) 'latitude': currentLatitude,
        if (currentLongitude != null) 'longitude': currentLongitude,
        if (trackingToken != null) 'tracking_token': trackingToken,
        if (vehicleNumber != null) 'vehicle_number': vehicleNumber,
        if (vehicleType != null) 'vehicle_type': vehicleType,
      };

  @override
  List<Object?> get props => [
        id,
        name,
        phone,
        profilePictureUrl,
        rating,
        completedJobsCount,
        currentLatitude,
        currentLongitude,
        trackingToken,
        vehicleNumber,
        vehicleType,
      ];
}

String? _nonEmpty(Object? v) {
  final t = v?.toString().trim();
  return (t == null || t.isEmpty) ? null : t;
}

/// One line item on a Painting/Masonry/AC-Inspection quotation
/// (`PaintingQuoteItemSerializer` / the vendor `workforce_quote_item` shape).
/// Field names are read defensively across both sources since they don't
/// share a serializer.
class QuoteLineItem extends Equatable {
  const QuoteLineItem({
    required this.description,
    this.category,
    this.quantity = 1,
    this.rate,
    this.amount,
    this.section,
  });

  final String description;
  final String? category;

  /// MATERIAL (spare parts, paid directly to the technician) or LABOUR / SERVICE (paid online), upper-cased.
  final String? section;

  bool get isMaterial => section == 'MATERIAL';
  final num quantity;
  final Decimal? rate;
  final Decimal? amount;

  factory QuoteLineItem.fromJson(Map<String, dynamic> json) {
    return QuoteLineItem(
      description: (json['description'] ??
              json['name'] ??
              json['title'] ??
              json['item'] ??
              'Item')
          .toString(),
      category: json['category']?.toString() ?? json['categoryName']?.toString(),
      quantity: num.tryParse(json['quantity']?.toString() ?? '') ?? 1,
      rate: parseMoneyOrNull(json['rate'] ?? json['final_rate'] ?? json['unit_price']),
      amount: parseMoneyOrNull(json['amount'] ?? json['total'] ?? json['line_total'] ?? json['total_amount'] ?? json['price']),
      section: (json['section'] ?? '').toString().trim().isEmpty ? null : json['section'].toString().trim().toUpperCase(),
    );
  }

  @override
  List<Object?> get props => [description, category, quantity, rate, amount, section];
}

/// A quotation attached to an ESTIMATION/inspection booking — Painting,
/// Masonry, and AC Inspection all funnel through this same shape on the
/// booking detail/list payload (`ServiceRequestSerializer.get_quote()` /
/// `get_quotation_history()` on the CUS backend), sourced from either the
/// backend's own `PaintingQuote` table or a cross-database read of the
/// vendor's `workforce_quote` table — this app never needs to know which.
///
/// [decisionToken] is what `QuoteRepository` uses against
/// `/api/workforce/quotes/decision/<token>/` (`WorkforceQuoteDecisionBridgeView`
/// — built explicitly for "the Customer Quotation Decision Page", the exact
/// endpoint the web app's own quote card already calls) to re-fetch the
/// latest state or record Accept/Decline/Request Changes. Per the backend
/// integration prompt this app was audited against: the socket/notification
/// is only ever a signal to refetch — this object (and a fresh GET) is the
/// only thing ever treated as authoritative.
class QuoteSummary extends Equatable {
  const QuoteSummary({
    required this.status,
    this.id,
    this.quoteNumber,
    this.quoteVersion,
    this.decisionToken,
    this.statusDisplay,
    this.canDecide = false,
    this.validUntil,
    this.subtotal,
    this.discountAmount,
    this.taxAmount,
    this.totalAmount,
    this.netPayable,
    this.advanceAmount,
    this.balanceAmount,
    this.inspectionFee,
    this.declineReason,
    this.customerNotes,
    this.items = const [],
    this.isWithoutPrice = false,
    this.requiresAdvance = false,
    this.advancePercent,
    this.alreadyPaidAdvance,
    this.additionalAdvanceDue,
    this.advanceFullyCovered = false,
    this.workStartDate,
    this.workStartTime,
    this.workEndDate,
    this.workEndTime,
    this.pendingAdminApproval = false,
    this.isPeConfirmation = false,
    this.hasMaterials = false,
    this.hasService = false,
    this.materialsTotal,
    this.serviceTotal,
    this.materialsApproved = false,
    this.serviceApproved = false,
    this.materialsAcknowledged = false,
    this.directMaterialCollected = false,
    this.materialReceipt,
  });

  // ── Electrician / Plumbing estimate (two parts, the same as the website's "dual estimate" work sheet) ──
  /// Estimate A = spare parts / materials: approved here, bought by the technician and PAID DIRECTLY to them on site.
  /// Never part of the app's online bill. Estimate B = additional service work: added to the final online bill.
  final bool isPeConfirmation;
  final bool hasMaterials;
  final bool hasService;
  final Decimal? materialsTotal;
  final Decimal? serviceTotal;
  final bool materialsApproved;
  final bool serviceApproved;
  final bool materialsAcknowledged;
  final bool directMaterialCollected;

  /// The technician's receipt for the materials the customer paid them directly (to acknowledge in the app).
  final DirectMaterialReceipt? materialReceipt;

  /// Quotations of Rs 5,000 or more (or with auto-approval switched off) must be approved by our team before the
  /// customer can respond (`pending_admin_approval` / status PENDING_ADMIN_APPROVAL).
  final bool pendingAdminApproval;

  /// The technician's estimated work window (`estimated_work_start_date` ... or `estimation_schedule.*` / `schedule.*`,
  /// the same keys the website reads). Plain strings as sent: "2026-11-12" and "09:30" / "09:30 AM".
  final String? workStartDate;
  final String? workStartTime;
  final String? workEndDate;
  final String? workEndTime;

  bool get hasWorkSchedule => [workStartDate, workStartTime, workEndDate, workEndTime].any((s) => (s ?? '').trim().isNotEmpty);

  /// Scope-approval quotation (no prices yet): the customer approves the work
  /// and the priced quotation follows.
  final bool isWithoutPrice;

  /// Advance rules exactly as the server quoted them (`pricing_summary` on the web).
  final bool requiresAdvance;
  final Decimal? advancePercent;
  final Decimal? alreadyPaidAdvance;

  /// What is still to pay now (the advance minus what the customer already paid).
  final Decimal? additionalAdvanceDue;

  /// An earlier payment (e.g. the inspection fee) already covers the advance.
  final bool advanceFullyCovered;

  static Map<String, dynamic> _ps(Map<String, dynamic> json) =>
      json['pricing_summary'] is Map ? Map<String, dynamic>.from(json['pricing_summary'] as Map) : const {};

  static bool _truthy(Object? v) => v == true || v?.toString().toLowerCase() == 'true' || v?.toString() == '1';

  final String status; // upper-cased: SENT_TO_CUSTOMER, CUSTOMER_ACCEPTED, DECLINED, CHANGE_REQUESTED, EXPIRED, SUPERSEDED, CONVERTED, DRAFT...
  final int? id;
  final String? quoteNumber;
  final int? quoteVersion;
  final String? decisionToken;
  final String? statusDisplay;
  final bool canDecide;
  final DateTime? validUntil;
  final Decimal? subtotal;
  final Decimal? discountAmount;
  final Decimal? taxAmount;
  final Decimal? totalAmount;
  final Decimal? netPayable;
  final Decimal? advanceAmount;
  final Decimal? balanceAmount;
  final Decimal? inspectionFee;
  final String? declineReason;
  final String? customerNotes;
  final List<QuoteLineItem> items;

  /// Never trust a client-computed total — this only exists as a fallback
  /// display when the backend genuinely omitted every total field.
  Decimal get displayTotal => netPayable ?? totalAmount ?? subtotal ?? Decimal.zero;

  bool get isSentToCustomer =>
      canDecide ||
      const {'SENT_TO_CUSTOMER', 'SENT', 'PENDING', 'PENDING_APPROVAL', 'PENDING_REVIEW', 'NEW'}
          .contains(status);
  bool get isAccepted =>
      const {'CUSTOMER_ACCEPTED', 'APPROVED', 'ADMIN_APPROVED', 'CONVERTED'}.contains(status);
  bool get isDeclined => status.contains('DECLIN');
  bool get isChangesRequested => status.contains('CHANGE');
  bool get isExpired => status == 'EXPIRED';
  bool get isSuperseded => status == 'SUPERSEDED';
  bool get isConversionPending => status == 'CONVERSION_PENDING';

  factory QuoteSummary.fromJson(Map<String, dynamic> json) {
    final es = json['estimation_schedule'] is Map ? Map<String, dynamic>.from(json['estimation_schedule'] as Map) : const <String, dynamic>{};
    final sch = json['schedule'] is Map ? Map<String, dynamic>.from(json['schedule'] as Map) : const <String, dynamic>{};
    String? pick(List<Object?> candidates) {
      for (final c in candidates) {
        final s = c?.toString().trim() ?? '';
        if (s.isNotEmpty && s != 'null') return s;
      }
      return null;
    }

    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((m) => QuoteLineItem.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <QuoteLineItem>[];
    return QuoteSummary(
      id: parseIntOrNull(json['id'] ?? json['quote_id']),
      quoteNumber: json['quote_number']?.toString(),
      quoteVersion: parseIntOrNull(json['quote_version']),
      decisionToken: json['decision_token']?.toString() ?? json['customer_decision_token']?.toString(),
      status: (json['status'] ?? 'DRAFT').toString().trim().toUpperCase(),
      statusDisplay: json['status_display']?.toString(),
      canDecide: json['can_decide'] == true,
      validUntil: json['valid_until'] != null ? DateTime.tryParse(json['valid_until'].toString()) : null,
      subtotal: parseMoneyOrNull(json['subtotal'] ?? json['subtotal_amount']),
      discountAmount: parseMoneyOrNull(json['discount_amount'] ?? json['discount']),
      taxAmount: parseMoneyOrNull(json['tax_amount'] ?? json['tax']),
      totalAmount: parseMoneyOrNull(json['total_amount'] ?? json['grand_total']),
      netPayable: parseMoneyOrNull(json['net_payable']),
      advanceAmount: parseMoneyOrNull(json['advance_amount'] ?? _ps(json)['advance_amount']),
      balanceAmount: parseMoneyOrNull(json['balance_amount'] ?? _ps(json)['balance_amount']),
      isWithoutPrice: _truthy(json['is_without_price']) ||
          json['has_price'] == false ||
          (json['quotation_mode'] ?? json['pricing_mode'] ?? json['quote_mode'] ?? '').toString().toUpperCase() ==
              'WITHOUT_PRICE',
      requiresAdvance: _truthy(_ps(json)['requires_50_percent_advance'] ??
          _ps(json)['requires_advance_payment'] ??
          json['requires_50_percent_advance'] ??
          json['requires_advance_payment']),
      advancePercent: parseMoneyOrNull(_ps(json)['advance_percent'] ?? json['advance_percent']),
      alreadyPaidAdvance: parseMoneyOrNull(_ps(json)['already_paid_advance'] ?? json['already_paid_advance']),
      additionalAdvanceDue: parseMoneyOrNull(_ps(json)['additional_advance_due'] ?? json['additional_advance_due']),
      advanceFullyCovered: _truthy(_ps(json)['advance_fully_covered'] ?? json['advance_fully_covered']),
      pendingAdminApproval: _truthy(json['pending_admin_approval']) ||
          (json['status'] ?? '').toString().trim().toUpperCase() == 'PENDING_ADMIN_APPROVAL',
      workStartDate: pick([json['estimated_work_start_date'], es['estimated_work_start_date'], sch['start_date']]),
      workStartTime: pick([json['estimated_work_start_time'], es['estimated_work_start_time'], sch['start_time']]),
      workEndDate: pick([json['estimated_work_end_date'], es['estimated_work_end_date'], sch['end_date']]),
      workEndTime: pick([json['estimated_work_end_time'], es['estimated_work_end_time'], sch['end_time']]),
      inspectionFee: parseMoneyOrNull(json['inspection_fee']),
      declineReason: json['decline_reason']?.toString(),
      customerNotes: json['customer_notes']?.toString(),
      items: items,
      isPeConfirmation: _truthy(json['is_plumbing_electrician_confirmation']),
      hasMaterials: _truthy(json['has_materials']) ||
          (json['has_materials'] == null && items.any((i) => i.section == 'MATERIAL')),
      hasService: _truthy(json['has_service']) ||
          (json['has_service'] == null &&
              items.any((i) => const {'LABOUR', 'LABOR', 'SERVICE'}.contains(i.section))),
      materialsTotal: parseMoneyOrNull(json['materials_total']),
      serviceTotal: parseMoneyOrNull(json['service_total']),
      materialsApproved: _truthy(json['materials_approved']),
      serviceApproved: _truthy(json['service_approved']),
      materialsAcknowledged: _truthy(json['customer_acknowledged_direct_material']),
      directMaterialCollected: _truthy(json['direct_material_collected']),
      materialReceipt: json['direct_material_receipt'] is Map
          ? DirectMaterialReceipt.fromJson(Map<String, dynamic>.from(json['direct_material_receipt'] as Map))
          : null,
    );
  }

  @override
  List<Object?> get props => [
        status,
        id,
        quoteNumber,
        quoteVersion,
        decisionToken,
        canDecide,
        validUntil,
        subtotal,
        discountAmount,
        taxAmount,
        totalAmount,
        netPayable,
        items,
        isWithoutPrice,
        requiresAdvance,
        additionalAdvanceDue,
        advanceFullyCovered,
        workStartDate,
        workStartTime,
        workEndDate,
        workEndTime,
        pendingAdminApproval,
        isPeConfirmation,
        hasMaterials,
        hasService,
        materialsTotal,
        serviceTotal,
        materialsApproved,
        serviceApproved,
        materialsAcknowledged,
        directMaterialCollected,
        materialReceipt,
      ];
}

/// Additional work (or replacement parts) the technician asked for during the visit. The customer approves or declines
/// it on the work-extension page; approved work is added to the booking's final bill by the server.
class WorkExtensionSummary extends Equatable {
  const WorkExtensionSummary({
    required this.token,
    this.status = '',
    this.statusDisplay = '',
    this.reason = '',
    this.estimate,
    this.approvedAmount,
  });

  final String token;
  final String status;
  final String statusDisplay;
  final String reason;
  final Decimal? estimate;
  final Decimal? approvedAmount;

  /// Our team has approved the request; the customer can now accept or decline it.
  bool get awaitingCustomer => status.toLowerCase() == 'admin_approved';

  /// Our team is still reviewing the technician's request.
  bool get underReview => status.toLowerCase() == 'pending_admin_review';

  /// What the customer is asked to approve: the amount our team approved, else the technician's estimate.
  Decimal? get amount =>
      (approvedAmount != null && approvedAmount! > Decimal.zero) ? approvedAmount : estimate;

  factory WorkExtensionSummary.fromJson(Map<String, dynamic> json) => WorkExtensionSummary(
        token: (json['decision_token'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
        statusDisplay: (json['status_display'] ?? '').toString(),
        reason: (json['reason'] ?? '').toString(),
        estimate: parseMoneyOrNull(json['technician_estimate']),
        approvedAmount: parseMoneyOrNull(json['admin_approved_amount']),
      );

  @override
  List<Object?> get props => [token, status, statusDisplay, reason, estimate, approvedAmount];
}

/// Receipt the technician records for materials the customer paid them directly (Estimate A). The customer confirms it
/// from the app; it is never part of the online payment.
class DirectMaterialReceipt extends Equatable {
  const DirectMaterialReceipt({
    required this.id,
    this.receiptNumber = '',
    this.total,
    this.paymentMethod = '',
    this.acknowledged = false,
  });

  final int id;
  final String receiptNumber;
  final Decimal? total;
  final String paymentMethod;
  final bool acknowledged;

  factory DirectMaterialReceipt.fromJson(Map<String, dynamic> json) => DirectMaterialReceipt(
        id: parseInt(json['id']),
        receiptNumber: (json['receipt_number'] ?? '').toString(),
        total: parseMoneyOrNull(json['material_total']),
        paymentMethod: (json['payment_method'] ?? '').toString(),
        acknowledged: json['customer_acknowledged'] == true || json['customer_acknowledged']?.toString() == 'true',
      );

  @override
  List<Object?> get props => [id, receiptNumber, total, paymentMethod, acknowledged];
}

/// Full Booking / Service Request model driven by `available_actions`.
class Booking extends Equatable {
  const Booking({
    required this.id,
    required this.requestId,
    required this.status,
    required this.totalAmount,
    required this.advanceAmount,
    required this.balanceAmount,
    this.paymentStatus = 'pending',
    this.paymentOrderId,
    this.availableActions = const [],
    this.hasServerActions = false,
    this.rescheduleStatus,
    this.items = const [],
    this.address,
    required this.scheduledDate,
    required this.scheduledTimeSlot,
    this.specialInstructions,
    this.technician,
    this.cancellationReason,
    this.cancelledByPersona,
    this.activeExtension,
    this.createdAt,
    this.trackingIdentifier,
    this.requestKind,
    this.parentRequestId,
    this.quoteNumber,
    this.quote,
    this.quotationHistory = const [],
    this.serviceCategory,
    this.paymentMethod,
    this.startOtp,
    this.deliveryOtp,
    this.paymentConfirmationOtp,
    this.dropAddress,
    this.fareBreakdown,
    this.logisticsTierName,
    this.logisticsLaneName,
  });

  /// Electrician / Plumbing bookings are confirmed by a part-payment taken ONLINE at booking (the server decides
  /// the amount and forces online payment); the rest is paid after the service. The numbers come from
  /// `fare_breakdown` - the app never works them out itself.
  bool get needsConfirmationPayment => fareBreakdown?['confirmation_required'] == true;
  double get confirmationCharge => needsConfirmationPayment ? _fbNum(fareBreakdown?['confirmation_charge']) : 0;
  double get balanceAfterService => needsConfirmationPayment ? _fbNum(fareBreakdown?['balance_after_service']) : 0;

  /// Server `service_category` slug (e.g. `goods_transport_truck`, `plumbing`).
  final String? serviceCategory;
  final String? paymentMethod; // 'COD' | 'ONLINE'

  /// Owner-only codes from the booking detail endpoint: the job/pickup start
  /// OTP, the goods Delivery OTP (only while a trip is at the drop) and the
  /// cash-collection confirmation code. Null whenever the server omits them.
  final String? startOtp;
  final String? deliveryOtp;
  final String? paymentConfirmationOtp;

  /// Goods Transport / Packers & Movers: where the goods go (`drop_address`).
  final String? dropAddress;

  /// Server fare breakdown of a logistics booking (`fare_breakdown`, a JSON
  /// object — sometimes sent as a JSON string). Null for other bookings.
  final Map<String, dynamic>? fareBreakdown;

  /// Goods Transport: the vehicle tier and lane the server priced
  /// (`logistics_tier_name` / `logistics_lane_name`, Cus 2026-10-28).
  final String? logisticsTierName;
  final String? logisticsLaneName;

  /// Truck / two-wheeler fares are quoted GST-inclusive with no platform
  /// fee (web 2026-10-27): GST is shown as "included", never added on top.
  bool get isGtFareInclusive => const {
        'goods_transport_truck',
        'goods_transport_two_wheeler',
      }.contains((serviceCategory ?? '').toLowerCase());

  static double _fbNum(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse(v?.toString() ?? '') ?? 0);

  /// Nested Packers & Movers / PTL quote pricing (`fare_breakdown.pricing`).
  Map<String, dynamic>? get _fbPricing {
    final p = fareBreakdown?['pricing'];
    return p is Map ? Map<String, dynamic>.from(p) : null;
  }

  /// Route length of the trip in km (0 when unknown). Web gtTripSummary
  /// (Cus 2026-10-28): falls back to `route.distance_km`, then the
  /// chargeable km.
  double get tripDistanceKm {
    final f = fareBreakdown;
    if (f == null) return 0;
    final route = f['route'] is Map ? f['route'] as Map : const {};
    for (final v in [f['distance_km'], route['distance_km'], f['chargeable_km']]) {
      final n = _fbNum(v);
      if (n > 0) return n;
    }
    return 0;
  }

  /// Stops on the way. A vehicle fare's `stops` counts pickup + drop too; a
  /// P&M / PTL quote's `pricing.additional_stops` is already the extra ones.
  int get tripExtraStops {
    final p = _fbPricing;
    if (p != null) {
      return _fbNum(fareBreakdown?['stops'] ?? p['additional_stops']).round();
    }
    final n = _fbNum(fareBreakdown?['stops']).round();
    return n > 2 ? n - 2 : 0;
  }

  /// GST already included in a GST-inclusive goods fare (0 when none).
  double get gstIncluded => _fbNum(fareBreakdown?['gst_included']);

  /// Vehicle tier / lane the server priced (Cus 2026-10-28 serializers).
  String? get vehicleLabel => logisticsTierName ?? technician?.vehicleType;

  /// "How this fare was calculated" lines (label, rupees), only the
  /// non-zero ones — same rows and order as the web booking card.
  // Updated 2026-10-28 to the web's new gtFareLineRows: the distance label
  // copes with a missing km/rate, and Packers & Movers / PTL quotes (nested
  // `pricing`) are itemised too (packing, labour, dismantling, surcharges).
  List<(String, double)> get gtFareLines {
    final f = fareBreakdown;
    if (f == null) return const [];
    final rows = <(String, double)>[];
    void add(String label, dynamic v) {
      final n = _fbNum(v);
      if (n > 0) rows.add((label, n));
    }

    // Fixed lane fare (Cus 2026-10-29) comes first when the route has one.
    if (_fbNum(f['lane_fixed_fare']) > 0) {
      final lane = _bkText(f['lane_label']) ?? '';
      add(lane.isEmpty ? 'Route fixed fare' : 'Lane fixed fare ($lane)', f['lane_fixed_fare']);
    }
    add('Base fare', f['base_fare']);
    if (_fbNum(f['distance_charge']) > 0) {
      final km = _fbNum(f['chargeable_km'] ?? f['distance_km']);
      final rate = _fbNum(f['rate_per_km']);
      add(
        km > 0 && rate > 0
            ? 'Distance (${km.toStringAsFixed(1)} km chargeable × ₹${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2)}/km)'
            : 'Distance charge',
        f['distance_charge'],
      );
    }
    add('Additional stops (${_fbNum(f['additional_stops']).round()})', f['additional_stop_charge']);
    add('Loading / unloading', f['loading_unloading']);
    add('Extra helpers (${_fbNum(f['extra_helpers']).round()})', f['helper_charge']);
    add('Stairs carrying (${_fbNum(f['carry_floors']).round()} floors)', f['carry_charge']);
    add('Special handling', f['special_handling_charge'] ?? f['special_handling']);

    final p = _fbPricing;
    if (p != null) {
      final hasBase = _fbNum(f['base_fare']) > 0;
      final hasDistance = _fbNum(f['distance_charge']) > 0;
      if (!hasBase) add('Transport base fare', p['transport_base_fare']);
      if (!hasDistance) add('Transport distance charge', p['transport_distance_charge']);
      if (!hasBase && !hasDistance && _fbNum(p['transport_base_fare']) <= 0) {
        add('Transport charge', p['transport_total']);
      }
      add('Packing (${p['packing_label'] ?? p['packing_tier'] ?? 'Standard'})', p['packing_charge']);
      add('Base labor charge', p['base_labor_charge']);
      add('Floor / stairs labor charge', p['floor_labor_charge']);
      if (_fbNum(p['base_labor_charge']) <= 0 && _fbNum(p['floor_labor_charge']) <= 0) {
        add('Labor & handling', p['labor_total']);
      }
      add('Furniture dismantling & reassembly', p['dismantling_charge']);
      add('Unpacking charge', p['unpacking_charge']);
      if (_fbNum(f['additional_stop_charge']) <= 0) {
        add('Additional stops (${_fbNum(p['additional_stops']).round()})', p['additional_stops_charge']);
      }
      add('Date / weekend surcharge', p['date_surcharge']);
      add('Intercity permit / fee', p['intercity_fee']);
      add('Toll allowance', p['toll_allowance']);
    }
    if (rows.isEmpty) {
      final total = _fbNum(f['total'] ?? f['subtotal']);
      if (total > 0) rows.add(('Standard transport fare', total));
    }
    return rows;
  }

  bool get minimumFareApplied => fareBreakdown?['minimum_fare_applied'] == true;

  /// Goods Transport / Packers & Movers booking (driver wording, trip OTPs).
  /// Same broad match as the web's isGtVehicleCategory (Cus 2026-10-28):
  /// any goods / truck / two-wheeler / packers / movers / PTL category.
  bool get isLogistics {
    final c = (serviceCategory ?? '').trim().toLowerCase();
    return c.startsWith('goods') ||
        c.startsWith('gt') ||
        c == 'ptl' ||
        c == 'logistics' ||
        c.contains('truck') ||
        c.contains('wheeler') ||
        c.contains('packer') ||
        c.contains('mover') ||
        c.contains('relocation');
  }

  final int id;
  final String requestId; // e.g. "CAL-20260822-104"
  final String status; // 'new_request' | 'confirmed' | 'assigned' | 'in_progress' | 'completed' | 'cancelled' | 'refund_requested'
  final Decimal totalAmount;
  final Decimal advanceAmount;
  final Decimal balanceAmount;
  final String paymentStatus; // 'pending' | 'partially_paid' | 'paid' | 'refunded'
  final String? paymentOrderId; // Razorpay order ID
  final List<String> availableActions; // 'cancel', 'reschedule', 'pay', 'track', 'give_feedback', 'request_refund'

  /// The server sent an `available_actions` block (even if every flag was
  /// false). When it did, it is the only authority for action buttons.
  final bool hasServerActions;

  /// Status of the latest reschedule request (`latest_reschedule.status`), if one exists.
  final String? rescheduleStatus;

  /// A reschedule was asked for and staff have not decided yet.
  bool get hasPendingReschedule => (rescheduleStatus ?? '').toLowerCase().startsWith('pending');
  final List<CartItem> items;
  final Address? address;
  final String scheduledDate;
  final String scheduledTimeSlot;
  final String? specialInstructions;
  final TechnicianInfo? technician;
  final String? cancellationReason;

  /// Who cancelled: `customer`, `admin` (SEVONIQ), `employee` (service partner / technician), or null (automatic).
  final String? cancelledByPersona;

  /// Additional work the technician asked for during the visit, still waiting for the customer (`active_extension`).
  final WorkExtensionSummary? activeExtension;
  final DateTime? createdAt;
  final String? trackingIdentifier;

  // ── Quotation / multi-stage booking fields ──────────────────────────────
  // Added 2026-09-26 to consume `ServiceRequestSerializer`'s `request_kind`,
  // `parent_request`, `quote_number`, `quote` and `quotation_history` fields
  // — already returned by the existing booking detail/list endpoints and,
  // until now, completely unread by this app. See QuoteSummary's doc
  // comment for the full backend contract this was audited against
  // (Painting/Masonry/AC-Inspection quotation flow).
  final String? requestKind; // 'standard' | 'inspection' | 'estimation' | 'quoted_work'
  final int? parentRequestId; // set on a Stage-2 "quoted_work" booking, points back to its Stage-1 inspection booking
  final String? quoteNumber;
  final QuoteSummary? quote; // the currently-active quote for this booking, if any
  final List<QuoteSummary> quotationHistory; // superseded/older versions, newest first

  bool get isEstimationBooking {
    final k = (requestKind ?? '').toLowerCase();
    return k == 'estimation' || k == 'inspection';
  }

  bool get isQuotedWorkBooking => (requestKind ?? '').toLowerCase() == 'quoted_work';
  bool get hasActiveQuote => quote != null;

  // Action helpers driven strictly by available_actions
  /// Cancel as the server allows it - and always for a booking still waiting for its online payment: it is not
  /// placed yet, so the customer may withdraw it (the payment page does the same on "Leave").
  bool get canCancel =>
      availableActions.contains('cancel') ||
      ((status == 'waiting_for_payment' || status == 'pending_payment') &&
          paymentStatus.toLowerCase() != 'paid');
  bool get canReschedule => availableActions.contains('reschedule');
  bool get canPayAdvance => availableActions.contains('pay_advance');
  bool get canPayBalance => availableActions.contains('pay_balance');
  // Fixed 2026-10-28 (status audit): `canTrack` was `... || technician !=
  // null`, so every completed and cancelled booking that still carried its
  // technician snapshot showed a Track button. `canRate` checked for a
  // 'rate' action the server never sends (it sends `can_give_feedback`) and
  // fell back to `status == 'completed'`, so a booking already rated still
  // offered "Rate". The server flags win whenever they were sent; the status
  // fallbacks only cover payloads without an actions block.
  bool get canTrack {
    if (isBookingFinished(status)) return false;
    if (availableActions.contains('track')) return true;
    if (hasServerActions) return technician != null && isBookingTrackable(status);
    return isBookingTrackable(status);
  }

  bool get canRate {
    if (availableActions.contains('give_feedback') || availableActions.contains('rate')) {
      return true;
    }
    return !hasServerActions && bookingStageOf(status) == BookingStage.completed;
  }

  BookingStage get stage => bookingStageOf(status);
  String get statusLabel => bookingStatusLabel(status);

  bool get isUpcoming => !isBookingFinished(status);
  bool get isCompleted => stage == BookingStage.completed;

  /// Whether this booking is a grocery-supply order rather than a scheduled
  /// service (AC, electrician, plumbing, cleaning, etc). Derived from the
  /// items actually on the booking — never hardcoded per booking, so it
  /// stays correct however many item types a booking has. A booking with no
  /// items resolves to "service" (the more common case for a single
  /// scheduled visit that may not echo back cart items).
  ///
  /// Fixed 2026-10-07 ("Grocery delivery is showing as service"): this used
  /// to check `item.service.flowType == CatalogFlowType.grocery` directly.
  /// [ServiceItem.flowType] is a pure category-slug/name keyword match, and
  /// a booking's own echoed `cart_data` (the schemaless JSONField this
  /// screen's items are actually parsed from — see [Booking.fromJson]
  /// above) frequently omits `category_slug`/`category_name` entirely, so a
  /// genuine grocery item (e.g. "Green Chilli (Hari Mirch)") rebuilt from it
  /// silently resolved to [CatalogFlowType.serviceBooking] and the My
  /// Bookings list tagged it "SERVICE" instead of "GROCERY". This is the
  /// exact same class of bug already fixed for the Home screen's "Book
  /// Again" tiles and for `cartSummaryProvider`'s fee calculation
  /// (2026-10-06/07) by switching to [ServiceItem.isGroceryFlow], which
  /// falls back to the vegetable-category fields and the grocery cart-id
  /// offset when the keyword match alone is inconclusive. Using that same
  /// getter here fixes this screen too, from the one place the signal is
  /// actually derived.
  bool get isGroceryBooking =>
      items.isNotEmpty && items.every((i) => i.service.isGroceryFlow);
  bool get isCancelled => isBookingCancelled(status);

  /// The booking was cancelled or declined by SEVONIQ or the service partner (not by the customer).
  bool get cancelledByOthers =>
      isCancelled &&
      (cancelledByPersona == 'admin' ||
          cancelledByPersona == 'employee' ||
          (cancelledByPersona == null && status == 'rejected'));

  /// "Cancelled by ..." line for a cancelled booking; null when it is not cancelled.
  String? get cancelledByLabel {
    if (!isCancelled) return null;
    final declined = status == 'rejected';
    switch (cancelledByPersona) {
      case 'customer':
        return 'You cancelled this booking';
      case 'admin':
        return declined ? 'Declined by SEVONIQ' : 'Cancelled by SEVONIQ';
      case 'employee':
        return isGroceryBooking ? 'Cancelled by the store' : 'Cancelled by the service partner';
    }
    return declined ? 'Declined by SEVONIQ' : 'Booking cancelled';
  }

  factory Booking.fromJson(Map<String, dynamic> json) {
    // 1. Extract available_actions strictly according to Django DRF & Web reference
    final List<dynamic> rawActions;
    final actionsObj = json['available_actions'] ?? json['actions'];
    if (actionsObj is List) {
      rawActions = actionsObj;
    } else if (actionsObj is Map) {
      // Map format from get_customer_available_actions(): {"can_cancel": true, "can_reschedule": false}
      rawActions = actionsObj.entries
          .where((e) => e.value == true || e.value == 'true' || e.value == 1)
          .map((e) => e.key.replaceFirst(RegExp(r'^can_'), ''))
          .toList();
    } else if (actionsObj is String) {
      rawActions = actionsObj.split(',').map((s) => s.trim()).toList();
    } else {
      rawActions = const [];
    }

    // 2. Extract items / services / cart_items / cart_data safely
    final List<dynamic> rawItems = [];
    final itemsObj = json['items'];
    final servicesObj = json['services'] ?? json['service'];
    final cartItemsObj = json['cart_items'] ?? json['cart_data'];

    if (itemsObj is List) {
      rawItems.addAll(itemsObj);
    } else if (itemsObj is Map) {
      if (itemsObj['results'] is List) {
        rawItems.addAll(itemsObj['results'] as List);
      } else if (itemsObj['items'] is List) {
        rawItems.addAll(itemsObj['items'] as List);
      } else {
        rawItems.add(itemsObj);
      }
    }

    if (cartItemsObj is List) {
      rawItems.addAll(cartItemsObj);
    } else if (cartItemsObj is String && cartItemsObj.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(cartItemsObj);
        if (decoded is List) {
          rawItems.addAll(decoded);
        } else if (decoded is Map) {
          rawItems.add(decoded);
        }
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'booking_models:807 $e'); // best-effort; logged in debug builds only
      }
    }

    if (servicesObj is List) {
      rawItems.addAll(servicesObj);
    } else if (servicesObj is Map && rawItems.isEmpty) {
      if (servicesObj['results'] is List) {
        rawItems.addAll(servicesObj['results'] as List);
      } else {
        rawItems.add(servicesObj);
      }
    }

    // Fixed 2026-08-27: this previously fell back to a hardcoded ₹599 when
    // none of total_amount/total/price were present — silently showing a
    // fake bill amount instead of reflecting what was actually charged.
    // Falls back to 0 now, which reads honestly as "amount unavailable"
    // rather than a plausible-looking wrong number.
    final total = parseMoney(
      json['total_amount'] ?? json['total'] ?? json['price'] ?? 0,
    );
    final paymentStatusValue =
        (json['payment_status'] ?? 'pending').toString().toLowerCase();
    // Fixed 2026-09-17 — this booking's real complaint: the detail screen
    // showed "Advance Paid: ₹X" for every single booking, X being a
    // fabricated 20% of the total, EVEN WHEN `payment_status` was
    // 'pending' and the customer had made no payment at all. The backend
    // has no advance/deposit concept anywhere in its API (confirmed: no
    // such field exists in the booking payload) — `advance_amount`/
    // `balance_amount` were never real fields, just this 20%-of-total
    // guess presented as if it were a real charged amount. Now this only
    // ever claims the full amount was paid when `payment_status` itself
    // says 'paid' — every other status (pending, partially_paid without an
    // explicit real figure, refunded, failed) gets an honest ₹0 advance
    // rather than an invented number, so the UI (booking_detail_screen.dart)
    // shows "Payment Pending" instead of a fake receipt. `payment_status`
    // itself (not this derived split) is still the source of truth for
    // whether a payment is partial.
    final advance = parseMoneyOrNull(json['advance_amount'] ?? json['advance']) ??
        (paymentStatusValue == 'paid' ? total : Decimal.zero);
    final balance = parseMoneyOrNull(json['balance_amount'] ?? json['balance']) ??
        (total - advance);

    var parsedItems = rawItems.whereType<Map>().map((itemJson) {
      final itemMap = Map<String, dynamic>.from(itemJson);
      final serviceJson = itemMap['service'] is Map
          ? Map<String, dynamic>.from(itemMap['service'] as Map)
          : itemMap;
      return CartItem(
        service: ServiceItem.fromJson(serviceJson),
        quantity: parseInt(itemMap['quantity'] ?? itemMap['qty'], fallback: 1),
        customNotes: itemMap['notes']?.toString() ?? itemMap['custom_notes']?.toString(),
      );
    }).toList();

    // If items list is empty, but booking has top-level service metadata (DRF single-service booking shape)
    if (parsedItems.isEmpty && (json['service_id'] != null || json['issue_title'] != null || json['service_name'] != null)) {
      parsedItems = [
        CartItem(
          service: ServiceItem(
            id: parseInt(json['service_id'] ?? json['id']),
            categoryId: parseIntOrNull(json['service_category'] ?? json['category_id']),
            title: (json['issue_title'] ?? json['service_name'] ?? json['title'] ?? 'Service').toString(),
            slug: (json['service_slug'] ?? json['slug'] ?? 'service').toString(),
            price: total,
            durationMinutes: parseInt(json['duration_minutes'] ?? json['duration'], fallback: 60),
          ),
          quantity: 1,
          customNotes: json['special_instructions']?.toString(),
        ),
      ];
    }

    return Booking(
      id: parseInt(json['id']),
      requestId: (json['request_id'] ?? json['booking_id'] ?? json['code'] ?? 'CAL-${json['id']}').toString(),
      // Normalised once here so every screen compares the same spelling.
      status: normalizeBookingStatus(json['status'] ?? 'new_request'),
      totalAmount: total,
      advanceAmount: advance,
      balanceAmount: balance,
      paymentStatus: paymentStatusValue,
      paymentOrderId: json['payment_order_id']?.toString() ?? json['razorpay_order_id']?.toString(),
      availableActions: rawActions.map((a) => a.toString().toLowerCase()).toList(),
      hasServerActions: actionsObj != null,
      rescheduleStatus: json['latest_reschedule'] is Map ? (json['latest_reschedule'] as Map)['status']?.toString() : null,
      items: parsedItems,
      address: json['address'] is Map
          ? Address.fromJson(Map<String, dynamic>.from(json['address'] as Map))
          : (json['address'] != null && json['address'].toString().trim().isNotEmpty
              // A service booking stores its address as one line of text, with no type: keep it as it is.
              // (This used to add a made-up "delivery" type and a fixed "Hosur, Tamil Nadu - 635109", so every
              // address read "..., Hosur, Tamil Nadu - 635109, Hosur, Tamil Nadu - 635109".)
              ? Address(
                  id: 0,
                  addressType: '',
                  addressLine1: json['address'].toString().trim(),
                  city: '',
                  state: '',
                  postalCode: '',
                )
              : null),
      scheduledDate: (json['scheduled_date'] ?? json['date'] ?? json['preferred_date'] ?? '').toString(),
      scheduledTimeSlot: (json['scheduled_time_slot'] ?? json['time_slot'] ?? json['preferred_time_slot'] ?? json['preferred_time'] ?? json['slot'] ?? '').toString(),
      specialInstructions: json['special_instructions']?.toString() ?? json['notes']?.toString() ?? json['description']?.toString(),
      // The server sends a technician object as soon as a job is dispatched, with an EMPTY name until someone accepts
      // it. A nameless technician is "not assigned yet": no card, no blank name next to a "T" avatar.
      technician: json['technician'] is Map
          ? TechnicianInfo.tryParse(Map<String, dynamic>.from(json['technician'] as Map))
          : null,
      // The server now sends a clean, customer-friendly label (cancellation_reason_display) - the same wording the
      // website and the admin dashboards show - so prefer it over the raw code ("CHANGE_OF_PLANS", "[UNSERVICEABLE_SAFETY]...").
      cancellationReason: ((json['cancellation_reason_display'] ?? '').toString().trim().isNotEmpty
              ? json['cancellation_reason_display']
              : json['cancellation_reason'])
          ?.toString(),
      activeExtension: json['active_extension'] is Map
          ? WorkExtensionSummary.fromJson(Map<String, dynamic>.from(json['active_extension'] as Map))
          : null,
      cancelledByPersona: (json['cancelled_by_persona'] ?? '').toString().trim().toLowerCase().isEmpty
          ? null
          : json['cancelled_by_persona'].toString().trim().toLowerCase(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      trackingIdentifier: json['tracking_identifier']?.toString() ??
          json['tracking_token']?.toString() ??
          json['identifier']?.toString(),
      requestKind: json['request_kind']?.toString(),
      parentRequestId: parseIntOrNull(json['parent_request']),
      quoteNumber: json['quote_number']?.toString(),
      quote: json['quote'] is Map
          ? QuoteSummary.fromJson(Map<String, dynamic>.from(json['quote'] as Map))
          : null,
      quotationHistory: json['quotation_history'] is List
          ? (json['quotation_history'] as List)
              .whereType<Map>()
              .map((m) => QuoteSummary.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : const [],
      serviceCategory: _bkStr(json['service_category']),
      paymentMethod: _bkStr(json['payment_method']),
      startOtp: _bkStr(json['start_otp']),
      deliveryOtp: _bkStr(json['delivery_otp']),
      paymentConfirmationOtp: _bkStr(json['payment_confirmation_otp']),
      dropAddress: _bkStr(json['drop_address']),
      fareBreakdown: _bkMap(json['fare_breakdown']),
      logisticsTierName: _bkText(json['logistics_tier_name']),
      logisticsLaneName: _bkText(json['logistics_lane_name']),
    );
  }

  static Map<String, dynamic>? _bkMap(dynamic v) {
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is String && v.trim().startsWith('{')) {
      try {
        final d = jsonDecode(v);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'booking_models:954 $e'); // best-effort; logged in debug builds only
      }
    }
    return null;
  }

  static String? _bkStr(dynamic v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty || s == 'null') ? null : s;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'request_id': requestId,
        'status': status,
        'total_amount': totalAmount.toString(),
        'advance_amount': advanceAmount.toString(),
        'balance_amount': balanceAmount.toString(),
        'payment_status': paymentStatus,
        if (paymentOrderId != null) 'payment_order_id': paymentOrderId,
        'available_actions': availableActions,
        'items': items.map((i) => i.toJson()).toList(),
        if (address != null) 'address': address!.toJson(),
        'scheduled_date': scheduledDate,
        'scheduled_time_slot': scheduledTimeSlot,
        if (specialInstructions != null) 'special_instructions': specialInstructions,
        if (technician != null) 'technician': technician!.toJson(),
        if (cancellationReason != null) 'cancellation_reason': cancellationReason,
        if (cancelledByPersona != null) 'cancelled_by_persona': cancelledByPersona,
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
        if (trackingIdentifier != null) 'tracking_identifier': trackingIdentifier,
        if (requestKind != null) 'request_kind': requestKind,
        if (parentRequestId != null) 'parent_request': parentRequestId,
        if (quoteNumber != null) 'quote_number': quoteNumber,
        if (serviceCategory != null) 'service_category': serviceCategory,
        if (paymentMethod != null) 'payment_method': paymentMethod,
        if (dropAddress != null) 'drop_address': dropAddress,
        if (fareBreakdown != null) 'fare_breakdown': fareBreakdown,
        if (logisticsTierName != null) 'logistics_tier_name': logisticsTierName,
        if (logisticsLaneName != null) 'logistics_lane_name': logisticsLaneName,
        // OTPs are deliberately not cached.
      };

  @override
  List<Object?> get props => [
        id,
        requestId,
        status,
        totalAmount,
        advanceAmount,
        balanceAmount,
        paymentStatus,
        paymentOrderId,
        availableActions,
        hasServerActions,
        items,
        address,
        scheduledDate,
        scheduledTimeSlot,
        specialInstructions,
        technician,
        cancellationReason,
        cancelledByPersona,
        createdAt,
        trackingIdentifier,
        requestKind,
        parentRequestId,
        quoteNumber,
        quote,
        quotationHistory,
        serviceCategory,
        paymentMethod,
        startOtp,
        deliveryOtp,
        paymentConfirmationOtp,
        dropAddress,
        fareBreakdown,
        logisticsTierName,
        logisticsLaneName,
      ];
}

String? _bkText(Object? v) {
  final t = v?.toString().trim();
  return (t == null || t.isEmpty || t == 'null') ? null : t;
}
