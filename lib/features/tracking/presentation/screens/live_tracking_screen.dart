import '../../data/call_service.dart';
import '../widgets/tracking_history_card.dart';
import '../widgets/work_photos_card.dart';
import '../../../../core/analytics/analytics_manager.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/storage/app_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/widgets/common_widgets.dart';
import '../../../booking/domain/booking_models.dart';
import '../../../booking/domain/booking_status.dart';
import '../../../booking/domain/booking_providers.dart';
import '../../data/routing_service.dart';
import '../../data/tracking_service.dart';
import '../../domain/tracking_models.dart';
import '../widgets/gt_trip_cards.dart';
import '../widgets/tracking_markers.dart';
import '../widgets/rider_glide.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/navigation/safe_back.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../../shared/maps/sevo_map_style.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../../core/utils/app_logger.dart';

/// Route line color — changed 2026-09-16 from AppColors.primary (the app's
/// brand green, 0xFF05A357) to a dedicated blue per explicit request, and
/// matches the technician marker's blue directional pointer.
const Color _kRouteColor = AppColors.serviceBlue;

/// Screen 18: Live Tracking Screen
/// Matches reference screen 18 with GPS route visualizer, technician profile card,
/// direct call/message buttons, real Work-Start / Cash-Payment OTP cards, a
/// server-gated cancel-booking action, and service progress timeline.
class LiveTrackingScreen extends ConsumerStatefulWidget {
  const LiveTrackingScreen({
    super.key,
    required this.identifier,
    this.booking,
  });

  final String identifier;
  // Optional — present when reached from booking detail / my bookings.
  // Supplies the real assigned technician (name/phone/rating/photo), real
  // service address, the tracking token needed to authenticate the
  // WebSocket connection, and `available_actions` for the cancel button.
  final Booking? booking;

  @override
  ConsumerState<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends ConsumerState<LiveTrackingScreen> {
  GoogleMapController? _mapController;
  /// Glides the rider marker between GPS fixes and works out which way he faces (see rider_glide.dart).
  final RiderGlide _glide = RiderGlide();
  bool _startOtpCopied = false;
  bool _paymentOtpCopied = false;
  bool _deliveryOtpCopied = false;

  // Real road-network route (see routing_service.dart) — replaces the old
  // straight line between technician and destination. Re-fetched whenever
  // the technician's position moves meaningfully, throttled the same way
  // the reference web app throttles its own OSRM calls (>=30m moved AND
  // >=10s since the last fetch) so this stays live without hammering the
  // free public OSRM mirrors into a rate-limit.
  List<LatLng> _roadRoute = const [];
  bool _hasRoadGeometry = false;
  LatLng? _lastRouteFetchPos;

  /// Last technician position the camera followed. The camera used to be
  /// re-animated on EVERY rebuild (each poll, each OTP "copied" tick), which
  /// yanked the map back whenever the customer panned or zoomed.
  LatLng? _lastCameraTarget;

  // ── Auto-focus ──
  // The camera frames the driver AND the destination together (and the drawn route), re-framing as the driver
  // moves. Once the customer pans/zooms it stops fighting them; "Re-center" turns auto-focus back on.
  bool _autoFollow = true;
  DateTime _programmaticUntil = DateTime.fromMillisecondsSinceEpoch(0);
  LatLng? _latestTech;
  LatLng? _latestDest;

  Future<void> _autoFocus({bool force = false}) async {
    final controller = _mapController;
    final tech = _latestTech;
    final dest = _latestDest;
    if (controller == null || !mounted || (!force && !_autoFollow)) return;
    final pts = <LatLng>[?tech, ?dest, if (tech != null && dest != null) ..._roadRoute];
    if (pts.isEmpty) return;
    _programmaticUntil = DateTime.now().add(const Duration(milliseconds: 1800));
    try {
      var minLat = pts.first.latitude, maxLat = minLat, minLng = pts.first.longitude, maxLng = minLng;
      for (final q in pts) {
        if (q.latitude < minLat) minLat = q.latitude;
        if (q.latitude > maxLat) maxLat = q.latitude;
        if (q.longitude < minLng) minLng = q.longitude;
        if (q.longitude > maxLng) maxLng = q.longitude;
      }
      final tiny = (maxLat - minLat).abs() < 0.0003 && (maxLng - minLng).abs() < 0.0003; // ~30 m
      if (tiny) {
        await controller.animateCamera(CameraUpdate.newLatLngZoom(pts.first, 16.5));
      } else {
        await controller.animateCamera(CameraUpdate.newLatLngBounds(
          LatLngBounds(southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng)),
          72,
        ));
      }
    } catch (_) {
      // Map not laid out yet (bounds before size) - fall back to following the driver / pin.
      try {
        final t = tech ?? dest;
        if (t != null) await controller.animateCamera(CameraUpdate.newLatLngZoom(t, 15));
      } catch (e) {
        AppLogger.d('[SWALLOWED]', 'live_tracking_screen:117 $e'); // best-effort; logged in debug builds only
      }
    }
  }
  DateTime? _lastRouteFetchTime;
  bool _routeFetchInFlight = false;

  // Real road-network distance/ETA from the same OSRM route used for the
  // polyline. Fixed 2026-09-16: the backend's own distance/ETA
  // (`_build_tracking_payload` -> `get_route_eta`) silently falls back to a
  // straight-line haversine + assumed-speed estimate whenever its Google
  // Maps call fails (missing/misconfigured server-side key, network error,
  // bad status — see that function's own comment) — a straight line is
  // always shorter than the real road route, which is exactly the "shows
  // 0.8 km / 2 min instead of Google's actual 1.5 km / 4 min" gap reported.
  // OSRM computes a real routed distance/duration along actual roads, so it
  // is preferred here whenever a road route has been resolved.
  double? _roadRouteDistanceKm;
  int? _roadRouteEtaMinutes;

  // Rapido-style vehicle badge (rotates via Marker.rotation to match live
  // heading) and a "lollipop" pin for the customer's exact address —
  // rendered once and reused for every position update.
  BitmapDescriptor? _bikeIcon;
  BitmapDescriptor? _lollipopIcon;
  BitmapDescriptor? _pickupIcon;

  @override
  void initState() {
    super.initState();
    AnalyticsManager.instance.track(AnalyticsEvents.trackingOpened);
    _loadMarkerIcons();
  }

  Future<void> _loadMarkerIcons() async {
    final bike = await TrackingMarkers.technicianIcon();
    final lollipop = await TrackingMarkers.destinationLollipop();
    final pickup = await TrackingMarkers.pickupIcon();
    if (!mounted) return;
    setState(() {
      _bikeIcon = bike;
      _lollipopIcon = lollipop;
      _pickupIcon = pickup;
    });
  }

  @override
  void dispose() {
    _mapController?.dispose();
    _glide.dispose();
    super.dispose();
  }

  /// Keeps the always-on notification card in step with what this screen shows (partner name and ETA).
  void _refreshLiveCard(TrackingUpdate t) {
    final id = widget.booking?.id;
    if (id == null || id <= 0 || t.isTerminal || t.hasArrived) return;
    if (!kTrackingTransitStatuses.contains(normalizeTrackingStatus(t.status))) return;
    final eta = _roadRouteEtaMinutes ?? t.etaMinutes;
    final grocery = !t.isLogistics && (t.isGrocery || _isGroceryNumber || (widget.booking?.isGroceryBooking ?? false));
    final name = t.technicianName ?? widget.booking?.technician?.name;
    NotificationService.instance.showLive(
      bookingId: id,
      title: name != null && name.isNotEmpty
          ? '$name is on the way'
          : (grocery ? 'Your order is on the way' : 'Your professional is on the way'),
      body: eta != null ? 'Arriving in about $eta min - tap to track' : 'Tap to track live',
      routePayload: '/bookings/$id',
    );
  }

  Future<void> _maybeFetchRoute(TrackingUpdate tracking, double? destLat, double? destLng) async {
    if (!tracking.hasLiveData || destLat == null || destLng == null || tracking.isTerminal) {
      if (_hasRoadGeometry) {
        setState(() {
          _roadRoute = const [];
          _hasRoadGeometry = false;
          _roadRouteDistanceKm = null;
          _roadRouteEtaMinutes = null;
        });
      }
      return;
    }
    if (_routeFetchInFlight) return;

    final techLat = tracking.technicianLat!;
    final techLng = tracking.technicianLng!;
    final now = DateTime.now();
    final lastPos = _lastRouteFetchPos;

    var shouldFetch = lastPos == null;
    if (!shouldFetch) {
      final movedM = RoutingService.distanceMeters(lastPos.latitude, lastPos.longitude, techLat, techLng);
      final elapsedS = _lastRouteFetchTime == null
          ? 999.0
          : now.difference(_lastRouteFetchTime!).inMilliseconds / 1000.0;
      if (movedM >= 30 && elapsedS >= 10) shouldFetch = true;
    }
    if (!shouldFetch) return;

    _routeFetchInFlight = true;
    _lastRouteFetchPos = LatLng(techLat, techLng);
    _lastRouteFetchTime = now;
    try {
      final route = await RoutingService.fetchRoadRoute(
        originLat: techLat,
        originLng: techLng,
        destLat: destLat,
        destLng: destLng,
      );
      if (!mounted) return;
      if (route != null && route.points.length > 1) {
        setState(() {
          _roadRoute = route.points;
          _hasRoadGeometry = true;
          _roadRouteDistanceKm = route.distanceKm;
          _roadRouteEtaMinutes = route.etaMinutes;
        });
        if (_autoFollow) _autoFocus();
      } else if (_hasRoadGeometry) {
        setState(() {
          _hasRoadGeometry = false;
          _roadRouteDistanceKm = null;
          _roadRouteEtaMinutes = null;
        });
      }
    } finally {
      _routeFetchInFlight = false;
    }
  }

  TrackingArgs get _trackingArgs => TrackingArgs(
        identifier: widget.identifier,
        // Booking.trackingIdentifier reads the backend's `tracking_token`
        // (see Booking.fromJson) — TechnicianInfo has its own unrelated
        // `trackingToken` field that isn't populated from this endpoint.
        trackingToken: widget.booking?.trackingIdentifier,
      );

  /// Grocery / marketplace orders are numbered MKT...; knowing that up front avoids a flash of the Technician wording
  /// while the first tracking data is still loading.
  bool get _isGroceryNumber => widget.identifier.toUpperCase().startsWith('MKT');

  @override
  Widget build(BuildContext context) {
    final tracking = ref.watch(trackingProvider(_trackingArgs));
    final grocery = !tracking.isLogistics && (tracking.isGrocery || _isGroceryNumber || (widget.booking?.isGroceryBooking ?? false));
    final hasLiveData = tracking.hasLiveData;
    final techPos = hasLiveData
        ? LatLng(tracking.technicianLat!, tracking.technicianLng!)
        : null;

    // Real service-address coordinates — prefer the live tracking payload's
    // own destination (authoritative, and correct for multi-stop logistics
    // jobs — see `_build_tracking_payload`'s TripStop handling), falling
    // back to the booking's saved address when the feed hasn't sent one yet.
    final bookingAddress = widget.booking?.address;
    final destLat = tracking.destinationLat ?? bookingAddress?.latitude;
    final destLng = tracking.destinationLng ?? bookingAddress?.longitude;
    final destPos = (destLat != null && destLng != null) ? LatLng(destLat, destLng) : null;

    // Re-fetch the real road route whenever a new tracking snapshot arrives
    // (throttled inside _maybeFetchRoute) — this is what keeps the drawn
    // route live as the technician actually moves, instead of a route
    // computed once at screen-open.
    ref.listen<TrackingUpdate>(trackingProvider(_trackingArgs), (previous, next) {
      _maybeFetchRoute(next, destLat, destLng);
      _refreshLiveCard(next);
    });
    // Also kick off a fetch for the very first frame using the current
    // snapshot, since ref.listen only fires on subsequent changes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeFetchRoute(tracking, destLat, destLng);
    });

    // Technician identity/contact/rating prefer the live tracking feed
    // (authoritative, current) and fall back to the Booking snapshot passed
    // in via navigation.
    final technician = widget.booking?.technician;
    final technicianName = tracking.technicianName ?? technician?.name;
    final technicianPhone = tracking.technicianPhone ?? technician?.phone;
    final technicianRating = tracking.technicianRating ?? technician?.rating;
    final technicianJobsCount = tracking.technicianJobsCompleted ?? technician?.completedJobsCount;
    final technicianPhoto = tracking.technicianPhoto ?? technician?.profilePictureUrl;

    // Terminal bookings (cancelled / completed) keep their normal view even if no partner was ever assigned.
    final waitingForPartner = !tracking.hasDriver && !tracking.isTerminal;
    _latestTech = techPos;
    if (techPos != null) _glide.update(techPos, serverHeading: tracking.technicianHeading);
    _latestDest = destPos;
    // Re-frame when the driver has moved ~20 m (or first appears), unless the customer took over the map.
    if (_autoFollow && _mapController != null && techPos != null) {
      final last = _lastCameraTarget;
      final moved = last == null
          ? 999.0
          : RoutingService.distanceMeters(last.latitude, last.longitude, techPos.latitude, techPos.longitude);
      if (moved >= 20) {
        _lastCameraTarget = techPos;
        WidgetsBinding.instance.addPostFrameCallback((_) => _autoFocus());
      }
    }

    final effectiveStatus = normalizeTrackingStatus(tracking.status.isNotEmpty
        ? tracking.status
        : (widget.booking?.status ?? 'new_request'));
    // Inside the 35 m arrival radius (or the server says "arrived"): the
    // "On the Way" step reads "Arrived".
    final arrived = tracking.hasArrived ||
        (kTrackingTransitStatuses.contains(effectiveStatus) &&
            !tracking.locationLost &&
            techPos != null &&
            destPos != null &&
            haversineMeters(techPos.latitude, techPos.longitude, destPos.latitude,
                    destPos.longitude) <=
                kArrivalRadiusMeters);
    // Shared stage table (booking_status.dart) — the same one the booking
    // chip, list and detail tracker use, so the two trackers always agree.
    final currentStep = switch (bookingStageOf(effectiveStatus)) {
      BookingStage.requested => 0,
      BookingStage.confirmed || BookingStage.assigned => 1,
      BookingStage.onTheWay => 2,
      BookingStage.inProgress => 3,
      BookingStage.completed => 4,
      BookingStage.ended || BookingStage.cancelled => -1,
    };

    // Cancel visibility is driven strictly by the server's `available_actions`
    // on the Booking passed into this screen (calservices-mobile skill
    // guardrail #9) — never derived from status here, and only offered when
    // a real Booking (with a real numeric id) is available.
    //
    // 2026-10-28: the Booking handed over by navigation is a snapshot from
    // whenever the customer tapped Track, so "Cancel Booking" stayed on
    // screen after the technician accepted and was on the way (the server
    // then refuses the cancel). The fresh, self-refreshing booking detail is
    // used when available, and cancel is never offered once a technician has
    // accepted according to the live feed.
    final bookingId = widget.booking?.id;
    final freshBooking = (bookingId != null && bookingId > 0)
        ? ref.watch(bookingDetailProvider(bookingId)).valueOrNull
        : null;
    final actionBooking = freshBooking ?? widget.booking;
    // 2026-10-29 (Cus): cancelling is allowed any time before the work /
    // trip starts — after the free window the server applies its fee (the
    // cancel dialog shows the fee/refund preview first).
    const lockedLegs = {
      'LOADING', 'IN_TRANSIT', 'EN_ROUTE_DROP', 'DROP_ARRIVED', 'UNLOADING',
      'DELIVERED', 'COMPLETED', 'PACKING', 'DISMANTLING',
    };
    final canCancel = actionBooking != null &&
        actionBooking.canCancel &&
        bookingStageOf(effectiveStatus).index < BookingStage.inProgress.index &&
        !lockedLegs.contains((tracking.logisticsLeg ?? '').toUpperCase());

    return Scaffold(
      backgroundColor: AppColors.swatchF8F4EF,
      appBar: AppBar(
        centerTitle: false,
        title: const Text(
          'Live Tracking',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        backgroundColor: AppColors.swatchF8F4EF,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
        tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.navy),
          onPressed: () => context.goBack(),
        ),
        actions: [
          // Share a link so family can follow the booking too.
          if (!tracking.isTerminal)
            IconButton(
              tooltip: 'Share tracking',
              icon: const Icon(Icons.share_rounded, color: AppColors.navy, size: 20),
              onPressed: () {
                final id = (widget.booking?.trackingIdentifier ?? '').isNotEmpty ? widget.booking!.trackingIdentifier! : widget.identifier;
                Share.share(trackingShareText(id), subject: 'Track my SevoNiq booking');
              },
            ),
          Container(
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: tracking.isLiveWs
                  ? AppColors.swatchE8EDF7
                  : AppColors.warningLight,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: tracking.isLiveWs
                    ? AppColors.navy.withValues(alpha: 0.25)
                    : AppColors.warning,
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PulseDot(
                  size: 7,
                  color: tracking.isLiveWs
                      ? AppColors.navy
                      : AppColors.warning,
                ),
                const SizedBox(width: 6),
                FadeThrough(
                  duration: const Duration(milliseconds: 220),
                  child: Text(
                    tracking.isLiveWs ? 'LIVE GPS' : 'SYNCING',
                    key: ValueKey(tracking.isLiveWs),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: tracking.isLiveWs
                          ? AppColors.navy
                          : AppColors.amber800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // ── 1. Map Visualizer Canvas ──
          Expanded(
            flex: 4,
            child: Stack(
              children: [
                // 2026-10-28: without a live technician position the map is
                // still shown when the service address is known (pin only,
                // no technician marker / route), with the status on top.
                // The full-screen waiting state is only for bookings with
                // no usable address coordinates.
                // Every service: no map until a technician / driver / delivery partner has accepted - show "searching".
                if (waitingForPartner || (!hasLiveData || techPos == null) && destPos == null)
                  // No real position has arrived yet — show an honest
                  // waiting state rather than a fake pin.
                  Container(
                    color: AppColors.surfaceVariant,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SearchingPulse(
                            size: 130,
                            icon: tracking.hasDriver ? Icons.engineering_rounded : Icons.person_search_rounded,
                            color: AppColors.primary,
                          ),
                          const SizedBox(height: 12),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              tracking.messageFor(grocery: grocery),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ValueListenableBuilder<RiderPose?>(
                    valueListenable: _glide.pose,
                    builder: (context, pose, _) => GoogleMap(
                    // SEVO map look (or the cloud Map ID when one is set).
                    style: SevoMap.style,
                    cloudMapId: SevoMap.cloudMapId,
                    initialCameraPosition: CameraPosition(
                      target: techPos ?? destPos!,
                      zoom: techPos != null ? 15.0 : 14.5,
                    ),
                    onMapCreated: (controller) {
                      _mapController = controller;
                      // Frame everything once the map has its size.
                      Future.delayed(const Duration(milliseconds: 400), () => _autoFocus(force: true));
                    },
                    onCameraMoveStarted: () {
                      // A move we did not start = the customer panning/zooming: stop auto-focus until Re-center.
                      if (_autoFollow && DateTime.now().isAfter(_programmaticUntil)) {
                        setState(() => _autoFollow = false);
                      }
                    },
                    markers: {
                      if (techPos != null)
                      Marker(
                        markerId: const MarkerId('technician'),
                        position: pose?.position ?? techPos,
                        // Rapido-style vehicle badge that rotates to face the
                        // real live heading; `flat: true` also tilts it with
                        // the camera like a real ground-facing vehicle icon.
                        icon: (TrackingMarkers.usesPickupIcon(
                                    tracking.serviceCategory ??
                                        widget.booking?.serviceCategory)
                                ? _pickupIcon
                                : _bikeIcon) ??
                            BitmapDescriptor.defaultMarkerWithHue(
                              BitmapDescriptor.hueOrange,
                            ),
                        rotation: pose?.heading ?? tracking.technicianHeading ?? 0,
                        anchor: const Offset(0.5, 0.5),
                        flat: true,
                        infoWindow: InfoWindow(
                          title: technicianName ??
                              (tracking.isLogistics ? 'Driver' : (grocery ? 'Delivery partner' : 'Technician')),
                          snippet: (_roadRouteEtaMinutes ?? tracking.etaMinutes) != null
                              ? '${_roadRouteEtaMinutes ?? tracking.etaMinutes} mins away'
                              : 'On the way',
                        ),
                      ),
                      if (destPos != null)
                        Marker(
                          markerId: const MarkerId('destination'),
                          position: destPos,
                          // "Lollipop" drop-pin for the exact service
                          // address — a circle-on-a-stem marker, not a
                          // generic teardrop pin.
                          icon: _lollipopIcon ??
                              BitmapDescriptor.defaultMarkerWithHue(
                                BitmapDescriptor.hueAzure,
                              ),
                          anchor: const Offset(0.5, 0.9),
                          infoWindow: InfoWindow(
                            title: tracking.isLogistics ? 'Destination' : 'Service Address',
                            snippet: tracking.isLogistics ? 'Trip destination' : 'Your scheduled service location',
                          ),
                        ),
                    },
                    // Arrival "radar": the same 35 m geofence the web map
                    // draws; turns solid green once the technician is in.
                    circles: {
                      if (destPos != null && !tracking.isTerminal)
                        Circle(
                          circleId: const CircleId('arrival-radius'),
                          center: destPos,
                          radius: kArrivalRadiusMeters,
                          strokeWidth: 2,
                          strokeColor: AppColors.success,
                          fillColor: AppColors.success
                              .withValues(alpha: arrived ? 0.30 : 0.15),
                        ),
                    },
                    polylines: {
                      // Real road-network route, refetched live as the
                      // technician moves (see _maybeFetchRoute) — falls back
                      // to a dashed straight line only while no route has
                      // been resolved yet (first few seconds, or if every
                      // routing mirror is unreachable).
                      if (techPos != null && _hasRoadGeometry && _roadRoute.length > 1)
                        Polyline(
                          polylineId: const PolylineId('road-route'),
                          points: _roadRoute,
                          // Changed 2026-09-16 from AppColors.primary (green,
                          // 0xFF05A357) to a dedicated route blue per
                          // explicit request — matches the blue accent
                          // already used on the technician marker's pointer.
                          color: _kRouteColor,
                          width: 5,
                          jointType: JointType.round,
                          startCap: Cap.roundCap,
                          endCap: Cap.roundCap,
                        )
                      else if (techPos != null && destPos != null)
                        Polyline(
                          polylineId: const PolylineId('fallback-route'),
                          points: [techPos, destPos],
                          color: _kRouteColor,
                          width: 4,
                          patterns: [PatternItem.dash(20), PatternItem.gap(12)],
                        ),
                    },
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                  ),
                  ),

                // Re-center: turns auto-focus back on after the customer moved the map.
                if (!_autoFollow && (techPos != null || destPos != null))
                  Positioned(
                    right: 14,
                    bottom: 14,
                    child: Material(
                      color: Colors.white,
                      elevation: 3,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          setState(() => _autoFollow = true);
                          _lastCameraTarget = techPos;
                          _autoFocus(force: true);
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.my_location_rounded, size: 16, color: AppColors.navy),
                              SizedBox(width: 6),
                              Text('Re-center', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.navy)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                // Map shown with only the address pin: say why there is no
                // technician / driver marker yet (waiting, or signal lost).
                if ((!hasLiveData || techPos == null) && destPos != null && !waitingForPartner)
                  Positioned(
                    top: 14,
                    left: 20,
                    right: 20,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [
                          BoxShadow(color: Color(0x1A0F172A), blurRadius: 12, offset: Offset(0, 4)),
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(
                            tracking.locationLost
                                ? Icons.location_disabled_rounded
                                : (tracking.hasDriver
                                    ? Icons.engineering_rounded
                                    : Icons.person_search_rounded),
                            size: 20,
                            color: tracking.locationLost ? AppColors.warning : AppColors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tracking.messageFor(grocery: grocery),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Floating ETA / Distance Banner. Prefers the OSRM
                // road-route's own distance/ETA (real road-network figures,
                // matching what Google Maps would show) over the backend's
                // `tracking.distanceKm`/`etaMinutes` — fixed 2026-09-16: the
                // backend value silently falls back to a straight-line
                // haversine estimate whenever its own Google Maps call
                // fails, which is always shorter than the real route (e.g.
                // showing "0.8 km / 2 min" when the actual road distance is
                // "1.5 km / 4 min"). Falls back to the backend figures only
                // until a road route has been resolved.
                if (hasLiveData &&
                    !(tracking.isLogistics && tracking.isPostDelivery) &&
                    ((_roadRouteDistanceKm ?? tracking.distanceKm) != null ||
                        (_roadRouteEtaMinutes ?? tracking.etaMinutes) != null))
                  Positioned(
                    top: 14,
                    left: 20,
                    right: 20,
                    child: FadeSlideIn(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.blue900
                                  .withValues(alpha: 0.12),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            AttentionPulse(
                              enabled: (_roadRouteEtaMinutes ?? tracking.etaMinutes) != null,
                              maxScale: 1.06,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _kRouteColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.schedule_rounded,
                                  color: _kRouteColor,
                                  size: 20,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Estimated Arrival',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  BounceOnChange(
                                    value: '${_roadRouteEtaMinutes ?? tracking.etaMinutes}|${_roadRouteDistanceKm ?? tracking.distanceKm}',
                                    child: Text(
                                      [
                                        if ((_roadRouteDistanceKm ?? tracking.distanceKm) != null)
                                          '${(_roadRouteDistanceKm ?? tracking.distanceKm)!.toStringAsFixed(1)} km',
                                        if ((_roadRouteEtaMinutes ?? tracking.etaMinutes) != null)
                                          '${_roadRouteEtaMinutes ?? tracking.etaMinutes} mins away',
                                      ].join(' · '),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // ── 2. Technician Card & Timeline Bottom Sheet ──
          Expanded(
            flex: 6,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
              decoration: const BoxDecoration(
                color: AppColors.swatchF8F4EF,
                borderRadius:
                    BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 16,
                    offset: Offset(0, -6),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Work Start OTP — the real value from the backend,
                    // only ever populated once the technician has accepted
                    // AND the booking is active (never a client-side guess;
                    // see TrackingUpdate.fromJson / _build_tracking_payload).
                    // Goods Transport / Packers & Movers: the same server code is
                    // the PICKUP OTP, and is hidden once the goods are loaded
                    // (matches the Booking Details screen).
                    if (tracking.startOtp != null &&
                        !(tracking.isLogistics &&
                            const {'in_progress', 'started', 'service_started', 'proof_submitted'}
                                .contains(tracking.status.toLowerCase()))) ...[
                      _OtpCard(
                        label: tracking.isLogistics ? 'PICKUP OTP' : (grocery ? 'DELIVERY OTP' : 'WORK START OTP'),
                        hint: tracking.isLogistics
                            ? 'Share this code with the driver at pickup to start the trip'
                            : (grocery
                                ? 'Share this code with the delivery partner when you receive your order'
                                : 'Share this code with the technician to begin service'),
                        otp: tracking.startOtp!,
                        color: AppColors.amber800,
                        background: AppColors.warningLight,
                        border: AppColors.amber200,
                        copied: _startOtpCopied,
                        onCopy: () => _copyOtp(tracking.startOtp!, isPayment: false),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Cash Payment Confirmation OTP — only for cash-on-
                    // service bookings awaiting collection confirmation.
                    if (tracking.paymentConfirmationOtp != null) ...[
                      _OtpCard(
                        label: 'CASH PAYMENT OTP',
                        hint: tracking.isLogistics
                            ? 'Share with the driver to confirm cash collection'
                            : 'Share with technician to confirm cash collection',
                        otp: tracking.paymentConfirmationOtp!,
                        color: AppColors.navy,
                        background: AppColors.swatchE8EDF7,
                        border: AppColors.swatchD5DCE8,
                        copied: _paymentOtpCopied,
                        onCopy: () => _copyOtp(tracking.paymentConfirmationOtp!, isPayment: true),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Photos the technician / driver submitted when the work was done.
                    WorkPhotosCard(proofs: tracking.completionProofs),
                    // Every status change with its time.
                    TrackingHistoryCard(events: tracking.history),

                    // Goods Transport / Packers & Movers items (server-driven;
                    // each card hides itself when the payload has nothing).
                    if (!tracking.isTerminal) ...[
                      if ((tracking.bookingId ?? widget.booking?.id) != null)
                        PmSurveyDecisionCard(
                          bookingId: (tracking.bookingId ?? widget.booking?.id)!,
                          trackingToken: widget.booking?.trackingIdentifier,
                        ),
                      if (tracking.balanceDue != null &&
                          (tracking.bookingId ?? widget.booking?.id) != null)
                        GtBalanceDueCard(
                          bookingId: (tracking.bookingId ?? widget.booking?.id)!,
                          amount: tracking.balanceDue!,
                        ),
                      if (tracking.extraCharges.isNotEmpty)
                        GtExtraChargesCard(charges: tracking.extraCharges),
                      if (tracking.deliveryException != null)
                        GtDeliveryExceptionCard(exception: tracking.deliveryException!),
                      // Loading-time cargo mismatch: approve / reject the revised fare.
                      if ((tracking.bookingId ?? widget.booking?.id) != null && tracking.deliveryException != null)
                        GtCargoAdjustmentCard(
                          bookingId: (tracking.bookingId ?? widget.booking?.id)!,
                          trackingToken: widget.booking?.trackingIdentifier,
                        ),
                      // En-route drop change: single-drop Goods Transport,
                      // live trip, accepted by a driver (same rule as the web).
                      if ((tracking.bookingId ?? widget.booking?.id) != null &&
                          tracking.isAccepted &&
                          !tracking.hasPtl &&
                          RegExp(r'goods_transport_(truck|two_wheeler)')
                              .hasMatch((tracking.serviceCategory ?? '').toLowerCase()) &&
                          tracking.intermediateStops.isEmpty &&
                          !const {'proof_submitted', 'unable_to_complete'}
                              .contains(tracking.status.toLowerCase()))
                        GtChangeDropCard(
                          bookingId: (tracking.bookingId ?? widget.booking?.id)!,
                        ),
                      // Light PTL: pre-dispatch quote revision (eligibility
                      // is decided by the server).
                      if ((tracking.bookingId ?? widget.booking?.id) != null &&
                          tracking.ptlRequoteEligible)
                        GtPtlRequoteCard(
                          bookingId: (tracking.bookingId ?? widget.booking?.id)!,
                          currentWeightKg: tracking.ptlWeightKg,
                        ),
                      if (tracking.deliveryOtp != null) ...[
                        _OtpCard(
                          label: 'DELIVERY OTP',
                          hint:
                              'Share this code with the driver only after your goods have been delivered',
                          otp: tracking.deliveryOtp!,
                          color: AppColors.navy,
                          background: AppColors.swatchE8EDF7,
                          border: AppColors.swatchD5DCE8,
                          copied: _deliveryOtpCopied,
                          onCopy: () => _copyDeliveryOtp(tracking.deliveryOtp!),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],

                    // In-app chat with the driver / technician (every service,
                    // once someone has accepted; hidden if the viewer is not
                    // the booking's owner).
                    if ((tracking.bookingId ?? widget.booking?.id) != null &&
                        tracking.isAccepted &&
                        !const {'cancelled', 'rejected'}
                            .contains(tracking.status.toLowerCase()))
                      BookingChatCard(
                        bookingId: (tracking.bookingId ?? widget.booking?.id)!,
                        trackingToken: widget.booking?.trackingIdentifier,
                        isLogistics: tracking.isLogistics ||
                            (widget.booking?.isLogistics ?? false),
                      ),

                    // Goods trips: how the trip is paid, from the persisted
                    // booking (web "Payment" receipt line).
                    if (tracking.isLogistics && tracking.gtPaymentLabel != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('PAYMENT',
                                style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.slate600)),
                            const SizedBox(height: 2),
                            Text(
                              '${tracking.totalAmount != null ? '₹${tracking.totalAmount!.toStringAsFixed(tracking.totalAmount! % 1 == 0 ? 0 : 2)} · ' : ''}${tracking.gtPaymentLabel}',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy),
                            ),
                          ],
                        ),
                      ),

                    // Delivered Goods & Transport trips get a rating token from
                    // the server; show the rate card for it.
                    if (tracking.feedbackToken != null)
                      GtRateTripCard(
                        token: tracking.feedbackToken!,
                        submitted: tracking.feedbackSubmitted,
                        rating: tracking.feedbackRating,
                      ),

                    if (tracking.startOtp == null && tracking.paymentConfirmationOtp == null)
                      const SizedBox.shrink()
                    else
                      const SizedBox(height: 4),

                    // Technician Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.blue900
                                .withValues(alpha: 0.06),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          ClipOval(
                            child: (technicianPhoto != null && technicianPhoto.isNotEmpty)
                                ? CachedNetworkImage(
                                    imageUrl: technicianPhoto,
                                    cacheManager: AppCache.personalPictures,
                                    memCacheWidth: 200,
                                    width: 48,
                                    height: 48,
                                    fit: BoxFit.cover,
                                    placeholder: (context, url) =>
                                        const ShimmerBox(width: 48, height: 48, shape: BoxShape.circle),
                                    errorWidget: (context, url, error) =>
                                        _TechAvatarFallback(name: technicianName),
                                  )
                                : _TechAvatarFallback(name: technicianName),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  technicianName ??
                                      (tracking.isLogistics
                                          ? 'Driver not yet assigned'
                                          : (grocery ? 'Delivery partner not yet assigned' : 'Technician not yet assigned')),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                    color: AppColors.navy,
                                  ),
                                ),
                                // Only shown when the backend actually sent a
                                // rating — never a hardcoded placeholder.
                                if (technicianRating != null) ...[
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.star_rounded,
                                          size: 15, color: AppColors.star),
                                      const SizedBox(width: 3),
                                      Text(
                                        technicianJobsCount != null
                                            ? '${technicianRating.toStringAsFixed(1)} ($technicianJobsCount+ services)'
                                            : technicianRating.toStringAsFixed(1),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          // Call Button — only shown with a real technician
                          // number, never a fallback support line.
                          if (technicianPhone != null &&
                              technicianPhone.isNotEmpty &&
                              !isBookingFinished(tracking.status.isNotEmpty ? tracking.status : widget.booking?.status))
                            IconButton(
        tooltip: 'Call',
                              onPressed: () => callProfessional(
                                context,
                                ref,
                                bookingId: tracking.bookingId ?? widget.booking?.id,
                                directNumber: technicianPhone,
                              ),
                              icon: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: const BoxDecoration(
                                  color: AppColors.navy,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.call_rounded,
                                    color: Colors.white, size: 18),
                              ),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Progress Timeline (card)
                    Container(
                     width: double.infinity,
                     padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                     decoration: BoxDecoration(
                       color: Colors.white,
                       borderRadius: BorderRadius.circular(18),
                       boxShadow: [
                         BoxShadow(
                           color: AppColors.blue900
                               .withValues(alpha: 0.06),
                           blurRadius: 16,
                           offset: const Offset(0, 4),
                         ),
                       ],
                     ),
                     child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    FadeThrough(
                      child: Text(
                        tracking.isLogistics ? 'Trip Status' : (grocery ? 'Order Status' : 'Service Status'),
                        key: ValueKey(effectiveStatus),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    FadeSlideIn(
                      child: _TimelineStep(
                        title: grocery ? 'Order Confirmed' : 'Booking Confirmed',
                        subtitle: grocery ? 'Your order has been placed' : 'Your request has been placed',
                        isCompleted: currentStep > 0,
                        isActive: currentStep == 0,
                      ),
                    ),
                    FadeSlideIn(
                      index: 1,
                      child: _TimelineStep(
                        title: tracking.isLogistics ? 'Driver Assigned' : (grocery ? 'Packed & Partner Assigned' : 'Technician Assigned'),
                        subtitle: (currentStep == 1 && !tracking.hasDriver)
                            ? (tracking.isLogistics
                                ? 'Finding the nearest available driver'
                                : (grocery ? 'Packing your items and finding a delivery partner' : 'Finding the nearest available professional'))
                            : (tracking.isLogistics
                                ? 'A driver and vehicle are allocated'
                                : (grocery ? 'A delivery partner is allocated' : 'Expert professional allocated')),
                        isCompleted: currentStep > 1,
                        isActive: currentStep == 1,
                      ),
                    ),
                    FadeSlideIn(
                      index: 2,
                      child: _TimelineStep(
                        title: arrived ? 'Arrived' : 'On the Way',
                        subtitle: arrived
                            ? (tracking.isLogistics
                                ? 'Driver has reached the pickup point'
                                : (grocery ? 'Delivery partner has reached your address' : 'Technician has reached your address'))
                            : (tracking.isLogistics
                                ? 'Driver is on the way to the pickup'
                                : (grocery ? 'Delivery partner is bringing your order' : 'Technician is en route to your address')),
                        isCompleted: currentStep > 2,
                        isActive: currentStep == 2,
                      ),
                    ),
                    FadeSlideIn(
                      index: 3,
                      child: _TimelineStep(
                        title: tracking.isLogistics ? 'Goods in Transit' : (grocery ? 'Handing Over' : 'Service in Progress'),
                        subtitle: tracking.isLogistics
                            ? 'Pickup OTP verified, goods on the way'
                            : (grocery ? 'Share the delivery code to receive your order' : 'OTP verification & work begins'),
                        isCompleted: currentStep > 3,
                        isActive: currentStep == 3,
                      ),
                    ),
                    FadeSlideIn(
                      index: 4,
                      child: _TimelineStep(
                        title: tracking.isLogistics || grocery ? 'Delivered' : 'Completed',
                        subtitle: tracking.isLogistics
                            ? 'Goods delivered & payment settled'
                            : (grocery ? 'Order delivered' : 'Service finished & final invoice'),
                        isCompleted: currentStep >= 4,
                        isActive: currentStep == 4,
                        isLast: true,
                      ),
                    ),
                      ],
                     ),
                    ),

                    if (canCancel) ...[
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: AppColors.errorLight),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: () => _showCancelDialog(context, ref, actionBooking!),
                          icon: const Icon(Icons.cancel_outlined),
                          label: const Text('Cancel Booking'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _copyOtp(String otp, {required bool isPayment}) {
    Clipboard.setData(ClipboardData(text: otp));
    setState(() {
      if (isPayment) {
        _paymentOtpCopied = true;
      } else {
        _startOtpCopied = true;
      }
    });
    Future.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        if (isPayment) {
          _paymentOtpCopied = false;
        } else {
          _startOtpCopied = false;
        }
      });
    });
  }

  void _copyDeliveryOtp(String otp) {
    Clipboard.setData(ClipboardData(text: otp));
    setState(() => _deliveryOtpCopied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _deliveryOtpCopied = false);
    });
  }

  // Mirrors booking_detail_screen.dart's _showCancelDialog exactly — same
  // controller, same endpoint (`POST /booking/<id>/cancel/`), same
  // confirmation copy, so cancelling from the tracking screen behaves
  // identically to cancelling from booking details.
  void _showCancelDialog(BuildContext context, WidgetRef ref, Booking booking) {
    final reasonController = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Booking'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Are you sure you want to cancel this booking? If advance was paid, refund will be initiated.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(
                labelText: 'Reason for cancellation',
                hintText: 'e.g. Plans changed / Booked by mistake',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep Booking'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(ctx);
              final error = await ref
                  .read(bookingActionControllerProvider.notifier)
                  .cancelBooking(
                    booking.id,
                    reasonController.text.trim().isNotEmpty
                        ? reasonController.text.trim()
                        : 'Customer requested cancellation',
                  );
              if (error != null && context.mounted) {
                AppToast.show(context, error, type: AppToastType.error);
              } else if (context.mounted) {
                AppToast.show(context, 'Booking cancelled.', type: AppToastType.info);
                context.goBack();
              }
            },
            child: const Text('Confirm Cancel'),
          ),
        ],
      ),
    );
  }
}

class _OtpCard extends StatelessWidget {
  const _OtpCard({
    required this.label,
    required this.hint,
    required this.otp,
    required this.color,
    required this.background,
    required this.border,
    required this.copied,
    required this.onCopy,
  });

  final String label;
  final String hint;
  final String otp;
  final Color color;
  final Color background;
  final Color border;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Row(
        children: [
          Icon(Icons.key_rounded, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: color,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  hint,
                  style: TextStyle(fontSize: 10.5, color: color.withValues(alpha: 0.85)),
                ),
                const SizedBox(height: 2),
                Text(
                  otp,
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onCopy,
            icon: Icon(copied ? Icons.check_rounded : Icons.copy_rounded, size: 18, color: color),
            tooltip: 'Copy',
          ),
        ],
      ),
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.title,
    required this.subtitle,
    required this.isCompleted,
    required this.isActive,
    this.isLast = false,
  });

  final String title;
  final String subtitle;
  final bool isCompleted;
  final bool isActive;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: isActive ? 24 : 22,
              height: isActive ? 24 : 22,
              decoration: BoxDecoration(
                color: (isCompleted || isActive)
                    ? AppColors.navy
                    : AppColors.divider,
                shape: BoxShape.circle,
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: AppColors.navy.withValues(alpha: 0.28),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: isCompleted
                      ? const Icon(Icons.check_rounded,
                          key: ValueKey('done'),
                          size: 14, color: Colors.white)
                      : (isActive
                          ? const PulseDot(
                              key: ValueKey<String>('active'),
                              size: 8,
                              color: Colors.white,
                            )
                          : const SizedBox.shrink(key: ValueKey<String>('idle'))),
                ),
              ),
            ),
            if (!isLast)
              AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                width: 2,
                height: 32,
                color: isCompleted
                    ? AppColors.navy
                    : AppColors.divider,
              ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isCompleted || isActive
                      ? AppColors.navy
                      : AppColors.textSecondary,
                ),
                child: Text(title),
              ),
              FadeThrough(
                duration: const Duration(milliseconds: 220),
                child: Text(
                  subtitle,
                  key: ValueKey(subtitle),
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (!isLast) const SizedBox(height: 14),
            ],
          ),
        ),
      ],
    );
  }
}

class _TechAvatarFallback extends StatelessWidget {
  const _TechAvatarFallback({this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final initial = (name != null && name!.trim().isNotEmpty)
        ? name!.trim()[0].toUpperCase()
        : 'T';
    return Container(
      width: 48,
      height: 48,
      color: AppColors.navy,
      child: Center(
        child: Text(
          initial,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
