import 'package:geocoding/geocoding.dart';
import '../domain/gt_assist.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/response_normalizer.dart';
import '../domain/gt_models.dart';
import '../domain/logistics_models.dart';
import '../../../core/utils/app_logger.dart';

/// Repository for serviceability checks and booking slot logistics.
class LogisticsRepository {
  LogisticsRepository({required this.api});

  final ApiClient api;

  // ── Check serviceability via Authoritative Service Zone Endpoint ──────────
  Future<Result<ServiceabilityResult>> checkServiceability({
    required String postalCode,
    double? latitude,
    double? longitude,
    String? serviceSlug,
  }) async {
    // Real coordinates only. A pincode on its own is turned into a point by geocoding; if even that is not possible
    // the honest answer is "could not check". It used to substitute the Hosur hub (or Bengaluru for 560xxx), which
    // judged one place by another's coordinates, and to answer "available" whenever the server could not be reached.
    var lat = latitude;
    var lng = longitude;
    if (lat == null || lng == null) {
      final pin = postalCode.trim();
      if (pin.length == 6) {
        try {
          final hits = await locationFromAddress('$pin, India');
          if (hits.isNotEmpty) {
            lat = hits.first.latitude;
            lng = hits.first.longitude;
          }
        } catch (e) {
          AppLogger.d('[SWALLOWED]', 'logistics_repository:40 $e'); // best-effort; logged in debug builds only
        }
      }
    }
    if (lat == null || lng == null) return Success(ServiceabilityResult.couldNotCheck());

    try {
      final payload = <String, dynamic>{
        'lat': lat,
        'lng': lng,
        if (serviceSlug != null && serviceSlug.trim().isNotEmpty) 'service_slug': _normalizeServiceSlug(serviceSlug),
      };
      final response = await api.post('/settings/service-zones/check/', data: payload);
      return ResponseNormalizer.extract(
        response,
        (data) => ServiceabilityResult.fromJson(data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{}),
      );
    } on Exception {
      // Unreachable or refused (the server answers 503 when it cannot verify): not a "yes", and not a block either.
      return Success(ServiceabilityResult.couldNotCheck());
    }
  }

  static String _normalizeServiceSlug(String slug) {
    final s = slug.toLowerCase().trim().replaceAll('_', '-').replaceAll(' ', '-');
    if (s.contains('ac-')) return 'ac-service-cleaning';
    if (s.contains('veg') || s.contains('groc')) return 'vegetables';
    if (s.contains('clean')) return 'full-house-cleaning';
    if (s.contains('pest')) return 'cockroach-control';
    if (s.contains('electric')) return 'electrician';
    if (s.contains('plumb')) return 'plumbing';
    if (s.contains('carpenter')) return 'carpentry';
    if (s.contains('paint')) return 'interior-painting';
    if (s.contains('truck') || s.contains('transport')) return 'truck';
    if (s.contains('mason') || s.contains('construct')) return 'home-construction';
    return s;
  }

  // ── Get bookable time slots ──────────────────────────────────────────────
  // Fixed 2026-10-06 (AUDIT BUG-003 was a wrong-endpoint bug, not a missing
  // one): `/api/logistics/slots/` was never a real route — it 404'd and this
  // method silently fell back to `_generateDefaultSlots()` on every call, so
  // the customer always saw a generic client-made 09:00–18:00 hourly grid
  // no matter what the admin configured per service in Time Slot Management
  // (durations, hours, capacity — settings_hub's "Time Slot Management"
  // screen, backed by `service_requests/views_time_slots.py`). Submitting
  // one of those fake slots then failed server-side re-validation with
  // "Sorry, this time slot is no longer available" even on a slot nobody
  // had booked, because it was never a real slot to begin with.
  //
  // The real, confirmed customer endpoint is
  // `GET /api/services/<service_id>/time-slots/?date=YYYY-MM-DD`
  // (`CustomerServiceTimeSlotsView`), where `<service_id>` accepts a numeric
  // id, a slug, or the literal `resolve` (which falls back to resolving
  // `service`/`service_id`/`package`/`category` query params instead —
  // used here when [serviceId] is unknown, e.g. a cart with mixed services).
  // Response: `{success, data: {is_open, reason, groups: {morning,
  // afternoon, evening}, all_slots: [...]}}`, each slot item shaped
  // `{time, value, start_time, end_time, available, reason, capacity,
  // booked_count}` — mapped onto [TimeSlot] below (its own `.label`/
  // `.startTime` field names don't match these verbatim).
  Future<Result<List<TimeSlot>>> getTimeSlots({
    required String date,
    String? serviceId,
    String? claimToken,
  }) async {
    final day = await getTimeSlotDay(date: date, serviceId: serviceId, claimToken: claimToken);
    return switch (day) {
      Success(:final data) => Success(data.slots),
      Failure(:final error) => Failure(error),
    };
  }

  /// Like [getTimeSlots] but keeps the day-level facts (closed reason, whether a
  /// future date is full). [claimToken] is a held availability claim — the
  /// backend counts it as that customer's own space on a full day.
  Future<Result<TimeSlotDay>> getTimeSlotDay({
    required String date,
    String? serviceId,
    String? claimToken,
    double? latitude,
    double? longitude,
  }) async {
    final first = await _getTimeSlotDayAt(
      date: date,
      serviceId: serviceId,
      claimToken: claimToken,
      latitude: latitude,
      longitude: longitude,
    );
    if (first is Failure && serviceId != null && serviceId.trim().isNotEmpty) {
      // The service's own slot endpoint failed (unknown slug, 4xx envelope...).
      // Fall back to the default slot rules instead of a dead-end error.
      final retry = await _getTimeSlotDayAt(
        date: date,
        serviceId: null,
        claimToken: claimToken,
        latitude: latitude,
        longitude: longitude,
      );
      if (retry is Success) return retry;
    }
    return first;
  }

  Future<Result<TimeSlotDay>> _getTimeSlotDayAt({
    required String date,
    String? serviceId,
    String? claimToken,
    double? latitude,
    double? longitude,
  }) async {
    try {
      final path = (serviceId != null && serviceId.trim().isNotEmpty)
          ? '/services/${Uri.encodeComponent(serviceId.trim())}/time-slots/'
          : '/services/resolve/time-slots/';
      final qp = <String, dynamic>{
          'date': date,
          if (serviceId != null && serviceId.trim().isNotEmpty)
            'service': serviceId.trim(),
          if (claimToken != null && claimToken.isNotEmpty) 'claim_token': claimToken,
          // Same-day availability is checked against the technician pool near
          // the service address, so the server needs the address coordinates
          // (the web sends them too). Without them same-day slots come back
          // as "Select a service address ...".
          if (latitude != null && longitude != null && (latitude != 0 || longitude != 0)) ...{
            'latitude': latitude,
            'longitude': longitude,
          },
        };
      dynamic response;
      try {
        response = await api.get(path, queryParameters: qp);
      } on Exception {
        // The booked service's slug may not be a slot-configurable service
        // (e.g. a package slug -> 404). Rather than showing "Unable to load
        // slots", fall back to the default slot rules like checkout does.
        if (path == '/services/resolve/time-slots/') rethrow;
        qp.remove('service');
        response = await api.get('/services/resolve/time-slots/', queryParameters: qp);
      }
      return ResponseNormalizer.extract(response, (data) {
        final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        final isOpen = map['is_open'];
        final remaining = int.tryParse('${map['future_daily_remaining'] ?? ''}');
        final limit = int.tryParse('${map['future_daily_limit'] ?? map['future_daily_booking_limit'] ?? ''}');
        final advanceDays = int.tryParse('${map['advance_booking_days'] ?? ''}');
        final minNotice = int.tryParse('${map['minimum_notice_minutes'] ?? ''}');
        final sameDay = map['same_day_booking'] is bool ? map['same_day_booking'] as bool : true;
        final closedWeekdays = map['closed_weekdays'] is List
            ? (map['closed_weekdays'] as List).map((e) => int.tryParse('$e')).whereType<int>().toList()
            : const <int>[];
        if (isOpen == false) {
          // Closed for this date (day off, holiday override, booking
          // disabled) — an empty list renders as "No Available Slots" in
          // SlotPickerWidget, which is the correct customer-facing state.
          return TimeSlotDay(
            slots: const <TimeSlot>[],
            isOpen: false,
            reason: map['reason']?.toString(),
            futureRemaining: remaining,
            futureLimit: limit,
            sameDayBooking: sameDay,
            advanceBookingDays: advanceDays,
            closedWeekdays: closedWeekdays,
            minNoticeMinutes: minNotice,
          );
        }

        final groups = map['groups'] is Map ? Map<String, dynamic>.from(map['groups']) : const {};
        final allSlots = map['all_slots'] is List
            ? map['all_slots'] as List
            : [
                ...(groups['morning'] is List ? groups['morning'] as List : const []),
                ...(groups['afternoon'] is List ? groups['afternoon'] as List : const []),
                ...(groups['evening'] is List ? groups['evening'] as List : const []),
              ];

        final slots = allSlots.whereType<Map>().map((raw) {
          final m = Map<String, dynamic>.from(raw);
          final start = (m['start_time'] ?? m['value'] ?? '').toString();
          final end = (m['end_time'] ?? '').toString();
          return TimeSlot(
            id: start.isNotEmpty ? '${date}_$start' : '${date}_${m['time']}',
            date: date,
            startTime: start,
            endTime: end,
            label: (m['time'] ?? (start.isNotEmpty ? start : '')).toString(),
            isAvailable: m['available'] == true,
            reason: m['available'] == true ? null : (m['reason'] ?? '').toString().trim().isEmpty ? null : m['reason'].toString(),
          );
        }).toList();
        return TimeSlotDay(
          slots: slots,
          reason: map['reason']?.toString(),
          futureRemaining: remaining,
          futureLimit: limit,
          sameDayBooking: sameDay,
          advanceBookingDays: advanceDays,
          closedWeekdays: closedWeekdays,
          minNoticeMinutes: minNotice,
        );
      });
    } catch (e) {
      // Like the web: show "could not load slots" with a retry instead of
      // inventing a slot grid the server would reject at booking time.
      return Failure(_toError(e));
    }
  }

  // ── Goods & Transport: vehicle tiers / lanes / areas ──────────────────────
  //
  // Added 2026-09-19, REVISED 2026-09-20 once the real `backend/logistics`
  // Django app was actually located and read (see logistics_models.dart's
  // file-level note) — these are confirmed real endpoints now, not a guess.
  static List<dynamic> _unwrapList(dynamic data, {List<String> keys = const []}) {
    if (data is List) return data;
    if (data is Map) {
      for (final key in [...keys, 'results', 'data', 'items']) {
        final v = data[key];
        if (v is List) return v;
      }
    }
    return const [];
  }

  /// GET /api/logistics/tiers/?category=truck|two_wheeler
  ///
  /// [category] should be [LogisticsVehicleCategory.tierCategoryValue]
  /// ("truck" / "two_wheeler") — confirmed against `ServiceTierListView`.
  Future<Result<List<LogisticsTier>>> getTiers({String? category}) async {
    try {
      final response = await api.get(
        '/logistics/tiers/',
        queryParameters: {
          if (category != null && category.isNotEmpty) 'category': category,
        },
      );
      return ResponseNormalizer.extract(response, (data) {
        final list = _unwrapList(data, keys: const ['tiers', 'vehicle_tiers']);
        if (kDebugMode && list.isNotEmpty && list.first is Map) {
          debugPrint(
              '[LogisticsRepository] /logistics/tiers/ raw item keys: ${(list.first as Map).keys.toList()}');
        }
        return list
            .whereType<Map>()
            .map((m) => LogisticsTier.fromJson(Map<String, dynamic>.from(m)))
            .where((t) => t.isActive)
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// POST /api/logistics/quote/ — the authoritative fare for a proposed
  /// Goods & Transport trip, computed server-side (`LogisticsQuoteView` /
  /// `quote_logistics_fare`). See `LogisticsQuote`'s doc comment: the
  /// frontend never computes this number, only renders it.
  ///
  /// [serviceCategory] must be [LogisticsVehicleCategory.serviceCategoryValue]
  /// ("goods_transport_truck" / "goods_transport_two_wheeler") — the
  /// backend's `LOGISTICS_CATEGORIES` / `DISTANCE_PRICED_CATEGORIES` gate on
  /// exactly these strings, never the catalog's "goods_transports" slug.
  Future<Result<LogisticsQuote>> getQuote({
    required int tierId,
    required String serviceCategory,
    required double pickupLatitude,
    required double pickupLongitude,
    required double dropLatitude,
    required double dropLongitude,
    // Added for the updated backend quote contract (all optional, so existing
    // callers are unchanged):
    int? laneId,
    bool? loadingHelp,
    CargoDeclaration? cargo,
    String? customerGstin,
    // Intermediate stops as {lat, lng}; the booking must send the same list.
    List<Map<String, double>>? waypoints,
    // Mini Truck extra helpers / stairs carrying; the booking must echo the same.
    GtAssist? assist,
  }) async {
    try {
      final response = await api.post(
        '/logistics/quote/',
        data: {
          'tier_id': tierId,
          'service_category': serviceCategory,
          'pickup_latitude': pickupLatitude,
          'pickup_longitude': pickupLongitude,
          'drop_latitude': dropLatitude,
          'drop_longitude': dropLongitude,
          'stop_count': 2 + (waypoints?.length ?? 0),
          if (laneId != null) 'lane_id': laneId,
          if (loadingHelp != null) 'loading_help': loadingHelp,
          if (cargo != null) ...cargo.toPayload(),
          if (customerGstin != null && customerGstin.trim().isNotEmpty)
            'customer_gstin': customerGstin.trim(),
          if (waypoints != null && waypoints.isNotEmpty) 'waypoints': waypoints,
          if (assist != null && !assist.isEmpty) 'assist': assist.toJson(),
        },
      );
      return ResponseNormalizer.extract(
        response,
        (data) => LogisticsQuote.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      // The quote endpoint returns structured 4xx error bodies
      // ({success:false, error_code, message}) for expected failures
      // (TIER_NOT_FOUND, COORDINATES_REQUIRED, VEHICLE_CAPACITY_EXCEEDED,
      // etc.) — ResponseNormalizer already surfaces `message` as the
      // Failure's error text via the existing success:false handling, so no
      // special-case parsing is needed here.
      return Failure(_toError(e));
    }
  }

  // ── Packers & Movers: inventory catalog + inventory-based quote ──────────
  //
  // Added 2026-09-20 — a genuinely separate pricing engine from the tier +
  // distance quote above (see logistics_models.dart's file-level note on
  // [PackersMoversQuote]).

  /// GET /api/logistics/packers-movers/inventory/ — the room-by-room goods
  /// catalog for the inventory builder.
  Future<Result<List<PmGoodsCategory>>> getPackersMoversInventory() async {
    try {
      final response = await api.get('/logistics/packers-movers/inventory/');
      return ResponseNormalizer.extract(response, (data) {
        final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        final rawCategories = map['categories'];
        if (rawCategories is! List) return const <PmGoodsCategory>[];
        return rawCategories
            .whereType<Map>()
            .map((m) => PmGoodsCategory.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// POST /api/logistics/packers-movers/quote/ — the authoritative
  /// inventory-based fare. [inventory] must be a list of
  /// `{"goods_item_id": id, "name": name, "quantity": qty}` maps — exactly
  /// what gets re-sent (unchanged) as `cart_data[0].inventory` at booking
  /// time, since the backend's `verify_packers_movers_quote` requires an
  /// exact match against what was quoted.
  Future<Result<PackersMoversQuote>> getPackersMoversQuote({
    required List<Map<String, dynamic>> inventory,
    required double pickupLatitude,
    required double pickupLongitude,
    required double dropLatitude,
    required double dropLongitude,
    required String city,
    int? selectedTierId,
    String packingTier = 'standard',
    bool dismantlingRequired = true,
    bool unpackingRequired = false,
    int pickupFloor = 0,
    bool pickupHasLift = true,
    int dropFloor = 0,
    bool dropHasLift = true,
    String relocationType = 'Within City',
    // Parity with the web quote: move date/time drive the admin peak-day and
    // off-hours surcharges, stops/extra_stops price intermediate stops and
    // lane_id prices a fixed corridor.
    String? moveDate,
    String? moveTime,
    List<Map<String, dynamic>>? stops,
    int? laneId,
  }) async {
    try {
      final response = await api.post(
        '/logistics/packers-movers/quote/',
        data: {
          'pickup_latitude': pickupLatitude,
          'pickup_longitude': pickupLongitude,
          'drop_latitude': dropLatitude,
          'drop_longitude': dropLongitude,
          'inventory': inventory,
          'city': city,
          if (selectedTierId != null) 'selected_tier_id': selectedTierId,
          'packing_tier': packingTier,
          'dismantling_required': dismantlingRequired,
          'unpacking_required': unpackingRequired,
          'pickup_floor': pickupFloor,
          'pickup_has_lift': pickupHasLift,
          'drop_floor': dropFloor,
          'drop_has_lift': dropHasLift,
          'relocation_type': relocationType,
          'extra_stops': stops?.length ?? 0,
          if (laneId != null) 'lane_id': laneId,
          if (stops != null && stops.isNotEmpty) ...{
            'stops': stops,
            'waypoints': stops,
          },
          if (moveDate != null && moveDate.isNotEmpty) 'move_date': moveDate,
          if (moveTime != null && moveTime.isNotEmpty) 'move_time': moveTime,
        },
      );
      return ResponseNormalizer.extract(
        response,
        (data) => PackersMoversQuote.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/packers-movers/inventory/?city= — the admin's
  /// `max_helpers` limit (extra helpers a customer may request).
  Future<int> getPackersMoversMaxHelpers(String city) async {
    try {
      final response = await api.get(
        '/logistics/packers-movers/inventory/',
        queryParameters: {'city': city},
      );
      final res = ResponseNormalizer.extract<int>(response, (data) {
        final map = data is Map ? data : const {};
        return parseIntOrNull(map['max_helpers']) ?? 0;
      });
      return res is Success<int> ? res.data : 0;
    } on Exception {
      return 0;
    }
  }

  /// GET /api/logistics/packers-movers/addons/?city=
  Future<Result<List<PmAddOn>>> getPackersMoversAddOns(String city) async {
    try {
      final response = await api.get(
        '/logistics/packers-movers/addons/',
        queryParameters: {if (city.isNotEmpty) 'city': city},
      );
      return ResponseNormalizer.extract(response, (data) {
        final list = _unwrapList(data, keys: const ['addons', 'results']);
        return list
            .whereType<Map>()
            .map((m) => PmAddOn.fromJson(Map<String, dynamic>.from(m)))
            .where((a) => a.code.isNotEmpty)
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// POST /api/logistics/packers-movers/survey-request/ — records a
  /// pre-move survey lead when the move cannot be priced instantly.
  /// Returns the new request id.
  Future<Result<String>> submitPackersMoversSurveyRequest(
    Map<String, dynamic> payload, {
    String? idempotencyKey,
  }) async {
    try {
      final response = await api.post(
        '/logistics/packers-movers/survey-request/',
        data: {
          ...payload,
          if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
        },
        options: idempotencyKey == null
            ? null
            : Options(headers: {'Idempotency-Key': idempotencyKey}),
      );
      return ResponseNormalizer.extract(response, (data) {
        final map = data is Map ? data : const {};
        final id = (map['request_id'] ?? map['id'] ?? '').toString();
        if (id.isEmpty) {
          throw const ValidationError('The survey request was not confirmed by the server.');
        }
        return id;
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// POST /api/settings/service-zones/check/ for a whole trip. Fails open
  /// (covered) on network errors — the quote and booking endpoints enforce
  /// coverage server-side regardless, exactly like the web client.
  Future<TripCoverage> checkTripCoverage({
    required String serviceSlug,
    double? pickupLat,
    double? pickupLng,
    double? dropLat,
    double? dropLng,
    List<Map<String, double>>? stops,
    String? vehicleClass,
    int? laneId,
    String? point,
  }) async {
    try {
      final single = point != null;
      final lat = single ? (point == 'drop' ? dropLat : pickupLat) : pickupLat;
      final lng = single ? (point == 'drop' ? dropLng : pickupLng) : pickupLng;
      if (lat == null || lng == null) return const TripCoverage();
      if (!single && (dropLat == null || dropLng == null)) return const TripCoverage();
      final response = await api.post(
        '/settings/service-zones/check/',
        data: {
          'lat': lat,
          'lng': lng,
          if (single) 'point': point else ...{'drop_lat': dropLat, 'drop_lng': dropLng},
          'service_slug': serviceSlug,
          if (!single && stops != null && stops.isNotEmpty) 'stops': stops,
          if (vehicleClass != null && vehicleClass.isNotEmpty) 'vehicle_class': vehicleClass,
          if (!single && laneId != null) 'lane_id': laneId,
        },
      );
      final body = response.data;
      final data = body is Map && body['data'] is Map ? body['data'] as Map : (body is Map ? body : const {});
      if (data['in_zone'] == false) {
        return TripCoverage(
          inCoverage: false,
          failedPoint: data['failed_point']?.toString() ?? point,
          failedStopIndex: parseIntOrNull(data['failed_stop_index']),
          message: data['message']?.toString() ??
              (single
                  ? 'This location is outside our service area.'
                  : 'This trip is outside our service area.'),
        );
      }
      return const TripCoverage();
    } on Exception {
      return const TripCoverage();
    }
  }

  Future<Result<List<LogisticsLane>>> getLanes() async {
    try {
      final response = await api.get('/logistics/lanes/');
      return ResponseNormalizer.extract(response, (data) {
        final list = _unwrapList(data, keys: const ['lanes']);
        if (kDebugMode && list.isNotEmpty && list.first is Map) {
          debugPrint(
              '[LogisticsRepository] /logistics/lanes/ raw item keys: ${(list.first as Map).keys.toList()}');
        }
        return list
            .whereType<Map>()
            .map((m) => LogisticsLane.fromJson(Map<String, dynamic>.from(m)))
            .where((l) => l.isActive)
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  Future<Result<List<LogisticsArea>>> getAreas() async {
    try {
      final response = await api.get('/logistics/areas/');
      return ResponseNormalizer.extract(response, (data) {
        final list = _unwrapList(data, keys: const ['areas']);
        if (kDebugMode && list.isNotEmpty && list.first is Map) {
          debugPrint(
              '[LogisticsRepository] /logistics/areas/ raw item keys: ${(list.first as Map).keys.toList()}');
        }
        return list
            .whereType<Map>()
            .map((m) => LogisticsArea.fromJson(Map<String, dynamic>.from(m)))
            .where((a) => a.isActive)
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  // ── Goods & Transport: catalogue, cargo fitment, slots, policies, PTL ────
  //
  // Wired to `backend/logistics/views.py` + `public_policy_views.py`.

  /// GET /api/logistics/goods-categories/
  Future<Result<List<GoodsCategory>>> getGoodsCategories() async {
    try {
      final response = await api.get('/logistics/goods-categories/');
      return ResponseNormalizer.extract(response, (data) {
        return _unwrapList(data)
            .whereType<Map>()
            .map((m) => GoodsCategory.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => !c.isProhibited)
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/goods-items/?category=<id|slug>
  Future<Result<List<GoodsItem>>> getGoodsItems({Object? category}) async {
    try {
      final response = await api.get(
        '/logistics/goods-items/',
        queryParameters: {if (category != null) 'category': category.toString()},
      );
      return ResponseNormalizer.extract(response, (data) {
        return _unwrapList(data)
            .whereType<Map>()
            .map((m) => GoodsItem.fromJson(Map<String, dynamic>.from(m)))
            .where((i) => !i.isProhibited)
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// POST /api/logistics/evaluate-cargo/ — which vehicles can safely carry
  /// the declared load, and the recommended one.
  Future<Result<CargoFitment>> evaluateCargo({
    required CargoDeclaration cargo,
    required String city,
  }) async {
    try {
      final response = await api.post(
        '/logistics/evaluate-cargo/',
        data: {...cargo.toPayload(), 'city': city},
      );
      return ResponseNormalizer.extract(
        response,
        (data) => CargoFitment.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/slots/?date=&category=&city= — server-authoritative
  /// slot availability (cut-off, lead time, capacity). [category] is
  /// "goods_transport_truck" | "goods_transport_two_wheeler" |
  /// "packers_movers" | "ptl".
  Future<Result<GtSlotsResult>> getGtSlots({
    required String date,
    required String category,
    String? city,
  }) async {
    try {
      final response = await api.get(
        '/logistics/slots/',
        queryParameters: {
          'date': date,
          'category': category,
          if (city != null && city.trim().isNotEmpty) 'city': city.trim().toLowerCase(),
        },
      );
      return ResponseNormalizer.extract(
        response,
        (data) => GtSlotsResult.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/faqs/?category=&city=
  Future<Result<List<GtFaq>>> getGtFaqs({String? category, String? city}) async {
    try {
      final response = await api.get(
        '/logistics/faqs/',
        queryParameters: {
          if (category != null && category.isNotEmpty) 'category': category,
          if (city != null && city.isNotEmpty) 'city': city,
        },
      );
      return ResponseNormalizer.extract(response, (data) {
        return _unwrapList(data)
            .whereType<Map>()
            .map((m) => GtFaq.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/policies/?service_category= — cancellation, waiting,
  /// extra-charge, claims and e-way-bill terms to show before booking.
  Future<Result<GtPolicyTerms>> getGtPolicies(String serviceCategory, {String? bookingMode}) async {
    try {
      final response = await api.get(
        '/logistics/policies/',
        // Part Truck Load has its own cancellation / insurance terms: say which mode these are for.
        queryParameters: {'service_category': serviceCategory, if ((bookingMode ?? '').isNotEmpty) 'booking_mode': bookingMode},
      );
      return ResponseNormalizer.extract(
        response,
        (data) => GtPolicyTerms.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/insurance-terms/?service_category=&booking_mode=&declared_value=
  Future<Result<InsuranceTerms>> getInsuranceTerms(
    double declaredValue, {
    required String serviceCategory,
    String? bookingMode,
  }) async {
    try {
      final response = await api.get(
        '/logistics/insurance-terms/',
        queryParameters: {
          'service_category': serviceCategory,
          if ((bookingMode ?? '').isNotEmpty) 'booking_mode': bookingMode,
          'declared_value': declaredValue.toStringAsFixed(2),
        },
      );
      return ResponseNormalizer.extract(
        response,
        (data) => InsuranceTerms.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// GET /api/logistics/ptl/config/?city=
  Future<Result<PtlConfig>> getPtlConfig({String? city}) async {
    try {
      final response = await api.get(
        '/logistics/ptl/config/',
        queryParameters: {if (city != null && city.isNotEmpty) 'city': city},
      );
      return ResponseNormalizer.extract(
        response,
        (data) => PtlConfig.fromJson(
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  /// POST /api/logistics/ptl/quote/ — per-kg quote. Response is
  /// `{success, quote: {...}}` (no `data` wrapper), so the `quote` key is
  /// unwrapped here.
  Future<Result<PtlQuote>> getPtlQuote({
    required int tierId,
    required double declaredWeightKg,
    required double pickupLatitude,
    required double pickupLongitude,
    required double dropLatitude,
    required double dropLongitude,
    int? laneId,
    bool loadAssist = false,
  }) async {
    try {
      final response = await api.post(
        '/logistics/ptl/quote/',
        data: {
          'tier_id': tierId,
          if (laneId != null) 'lane_id': laneId,
          'declared_weight_kg': declaredWeightKg,
          'pickup_latitude': pickupLatitude,
          'pickup_longitude': pickupLongitude,
          'drop_latitude': dropLatitude,
          'drop_longitude': dropLongitude,
          'load_assist': loadAssist,
        },
      );
      return ResponseNormalizer.extract(response, (data) {
        final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        final q = map['quote'];
        return PtlQuote.fromJson(q is Map ? Map<String, dynamic>.from(q) : map);
      });
    } on Exception catch (e) {
      return Failure(_toError(e));
    }
  }

  ApiError _toError(Object e) {
    if (e is ApiError) return e;
    return UnknownError(e.toString());
  }

  List<TimeSlot> _generateDefaultSlots(String date) {
    return [
      TimeSlot(
        id: '${date}_09-10',
        date: date,
        startTime: '09:00',
        endTime: '10:00',
        label: '09:00 AM',
      ),
      TimeSlot(
        id: '${date}_10-11',
        date: date,
        startTime: '10:00',
        endTime: '11:00',
        label: '10:00 AM',
      ),
      TimeSlot(
        id: '${date}_11-12',
        date: date,
        startTime: '11:00',
        endTime: '12:00',
        label: '11:00 AM',
      ),
      TimeSlot(
        id: '${date}_12-13',
        date: date,
        startTime: '12:00',
        endTime: '13:00',
        label: '12:00 PM',
      ),
      TimeSlot(
        id: '${date}_14-15',
        date: date,
        startTime: '14:00',
        endTime: '15:00',
        label: '02:00 PM',
      ),
      TimeSlot(
        id: '${date}_15-16',
        date: date,
        startTime: '15:00',
        endTime: '16:00',
        label: '03:00 PM',
      ),
      TimeSlot(
        id: '${date}_16-17',
        date: date,
        startTime: '16:00',
        endTime: '17:00',
        label: '04:00 PM',
      ),
      TimeSlot(
        id: '${date}_17-18',
        date: date,
        startTime: '17:00',
        endTime: '18:00',
        label: '05:00 PM',
      ),
      TimeSlot(
        id: '${date}_18-19',
        date: date,
        startTime: '18:00',
        endTime: '19:00',
        label: '06:00 PM',
      ),
    ];
  }
}


// ── Provider ─────────────────────────────────────────────────────────────────
final logisticsRepositoryProvider = Provider<LogisticsRepository>((ref) {
  return LogisticsRepository(api: ref.watch(apiClientProvider));
});
