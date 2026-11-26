import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../shared/maps/sevo_map_style.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../data/tracking_service.dart';
import '../../domain/tracking_models.dart';
import 'rider_glide.dart';
import 'tracking_markers.dart';

/// The live map shown right on the order page: the rider glides along towards the customer's address, with the ETA on
/// top. Same feed as the full Live Tracking screen (one shared provider per order); the "Full screen" button opens that screen.
/// The map can be panned and pinch-zoomed in place (+ / - buttons too).
class OrderLiveMap extends ConsumerStatefulWidget {
  const OrderLiveMap({super.key, required this.orderNumber, this.height = 240});

  final String orderNumber;
  final double height;

  @override
  ConsumerState<OrderLiveMap> createState() => _OrderLiveMapState();
}

class _OrderLiveMapState extends ConsumerState<OrderLiveMap> {
  final RiderGlide _glide = RiderGlide();
  GoogleMapController? _map;
  BitmapDescriptor? _bike;
  BitmapDescriptor? _pin;
  LatLng? _lastFramed;
  bool _framedOnce = false;
  /// The customer has panned / zoomed: stop re-framing until Re-center is tapped.
  bool _userMoved = false;
  DateTime _programmaticUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _loadIcons();
  }

  Future<void> _loadIcons() async {
    final bike = await TrackingMarkers.technicianIcon();
    final pin = await TrackingMarkers.destinationLollipop();
    if (!mounted) return;
    setState(() {
      _bike = bike;
      _pin = pin;
    });
  }

  @override
  void dispose() {
    _glide.dispose();
    _map?.dispose();
    _map = null;
    super.dispose();
  }

  Future<void> _frame(LatLng? rider, LatLng? dest) async {
    final c = _map;
    if (!mounted || c == null || rider == null) return;
    _programmaticUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    try {
      if (dest == null) {
        await c.animateCamera(CameraUpdate.newLatLngZoom(rider, 15.5));
        return;
      }
      final sw = LatLng(rider.latitude < dest.latitude ? rider.latitude : dest.latitude,
          rider.longitude < dest.longitude ? rider.longitude : dest.longitude);
      final ne = LatLng(rider.latitude > dest.latitude ? rider.latitude : dest.latitude,
          rider.longitude > dest.longitude ? rider.longitude : dest.longitude);
      final tiny = (ne.latitude - sw.latitude).abs() < 0.0003 && (ne.longitude - sw.longitude).abs() < 0.0003;
      await c.animateCamera(tiny
          ? CameraUpdate.newLatLngZoom(rider, 16.5)
          : CameraUpdate.newLatLngBounds(LatLngBounds(southwest: sw, northeast: ne), 56));
    } catch (_) {
      // Map not laid out yet: the next position update frames it again.
      _framedOnce = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = TrackingArgs(identifier: widget.orderNumber, trackingToken: null);
    final t = ref.watch(trackingProvider(args));

    final rider = t.hasLiveData ? LatLng(t.technicianLat!, t.technicianLng!) : null;
    final dest = (t.destinationLat != null && t.destinationLng != null) ? LatLng(t.destinationLat!, t.destinationLng!) : null;
    if (rider != null) _glide.update(rider, serverHeading: t.technicianHeading);

    // Re-frame on first sight, then whenever the rider has moved about 40 m.
    if (rider != null && _map != null && !_userMoved) {
      final last = _lastFramed;
      final moved = last == null ? 999.0 : (rider.latitude - last.latitude).abs() * 111000 + (rider.longitude - last.longitude).abs() * 111000;
      if (!_framedOnce || moved >= 40) {
        _framedOnce = true;
        _lastFramed = rider;
        WidgetsBinding.instance.addPostFrameCallback((_) => _frame(rider, dest));
      }
    }

    final eta = t.etaMinutes;
    final km = t.distanceKm;
    final etaText = eta != null
        ? '${km != null ? '${km.toStringAsFixed(1)} km - ' : ''}$eta min away'
        : (rider != null ? 'On the way to you' : 'Waiting for the rider location');

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            Positioned.fill(
              child: rider == null
                  ? const ColoredBox(
                      color: Color(0xFFEEF1F5),
                      child: Center(child: Icon(Icons.two_wheeler_rounded, size: 34, color: AppColors.textSecondary)),
                    )
                  : ValueListenableBuilder<RiderPose?>(
                      valueListenable: _glide.pose,
                      builder: (context, pose, _) => GoogleMap(
                        style: SevoMap.style,
                        cloudMapId: SevoMap.cloudMapId,
                        initialCameraPosition: CameraPosition(target: rider, zoom: 15),
                        onMapCreated: (c) {
                          _map = c;
                          Future.delayed(const Duration(milliseconds: 400), () {
                            if (!mounted) return;
                            _framedOnce = true;
                            _lastFramed = rider;
                            _frame(rider, dest);
                          });
                        },
                        // Pan and pinch-zoom work inside the card (the map claims the touch, so the page does not scroll
                        // while a finger is on it); + / - buttons are there too.
                        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                          Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
                        },
                        onCameraMoveStarted: () {
                          if (!_userMoved && DateTime.now().isAfter(_programmaticUntil)) setState(() => _userMoved = true);
                        },
                        rotateGesturesEnabled: false,
                        tiltGesturesEnabled: false,
                        myLocationButtonEnabled: false,
                        zoomControlsEnabled: true,
                        mapToolbarEnabled: false,
                        compassEnabled: false,
                        markers: {
                          Marker(
                            markerId: const MarkerId('rider'),
                            position: pose?.position ?? rider,
                            rotation: pose?.heading ?? t.technicianHeading ?? 0,
                            icon: _bike ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
                            anchor: const Offset(0.5, 0.5),
                            flat: true,
                          ),
                          if (dest != null)
                            Marker(
                              markerId: const MarkerId('home'),
                              position: dest,
                              icon: _pin ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
                              anchor: const Offset(0.5, 0.9),
                            ),
                        },
                        polylines: {
                          if (dest != null)
                            Polyline(
                              polylineId: const PolylineId('line'),
                              points: [pose?.position ?? rider, dest],
                              color: AppColors.serviceBlue,
                              width: 4,
                              patterns: [PatternItem.dash(18), PatternItem.gap(10)],
                            ),
                        },
                      ),
                    ),
            ),
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 2))],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.schedule_rounded, size: 15, color: AppColors.navy),
                  const SizedBox(width: 6),
                  Text(etaText, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.navy)),
                ]),
              ),
            ),
            Positioned(
              left: 10,
              bottom: 10,
              child: Material(
                color: AppColors.navy,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => context.push('/track/${widget.orderNumber}'),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.open_in_full_rounded, size: 14, color: Colors.white),
                      SizedBox(width: 6),
                      Text('Full screen', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                  ),
                ),
              ),
            ),
            if (_userMoved && rider != null)
              Positioned(
                right: 10,
                top: 10,
                child: Material(
                  color: Colors.white,
                  elevation: 2,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      setState(() => _userMoved = false);
                      _frame(rider, dest);
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.my_location_rounded, size: 14, color: AppColors.navy),
                        SizedBox(width: 5),
                        Text('Re-center', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.navy)),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
