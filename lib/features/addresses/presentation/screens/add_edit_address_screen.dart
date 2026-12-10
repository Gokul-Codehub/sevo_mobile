import '../widgets/place_suggestions_panel.dart';
import '../../../../core/permissions/permission_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../logistics/domain/logistics_providers.dart';
import '../../../coverage/data/coverage_repository.dart';
import '../../domain/address_models.dart';
import '../../domain/place_search.dart';
import '../../domain/address_notifier.dart';
import '../../../../core/navigation/safe_back.dart';
import '../../../../shared/utils/focus_first_error.dart';
import '../../../../shared/maps/sevo_map_style.dart';
import '../../../../shared/widgets/map_lollipop_pin.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../../../shared/utils/app_toast.dart';

/// Screen to create or edit a customer address with live map pin & service zone check.
class AddEditAddressScreen extends ConsumerStatefulWidget {
  const AddEditAddressScreen({
    super.key,
    this.initialAddress,
    this.fromCurrentLocation = false,
    this.startLat,
    this.startLng,
  });

  final Address? initialAddress;

  /// Where the pin starts for a new address (checkout passes the phone's current position).
  final double? startLat;
  final double? startLng;

  /// Opened from checkout's "Use your current location": the pin starts exactly on the place the customer chose when
  /// the app opened (not a fresh GPS read), the details are filled in from it, and the saved address is selected for
  /// the booking.
  final bool fromCurrentLocation;

  @override
  ConsumerState<AddEditAddressScreen> createState() =>
      _AddEditAddressScreenState();
}

class _AddEditAddressScreenState extends ConsumerState<AddEditAddressScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _line1Controller;
  late final TextEditingController _line2Controller;
  late final TextEditingController _landmarkController;
  late final TextEditingController _cityController;
  late final TextEditingController _stateController;
  late final TextEditingController _pincodeController;

  String _addressType = 'home';
  bool _isDefault = false;
  bool _isLoading = false;
  bool _isLocating = false;

  // Redesigned flow: 0 = map picker, 1 = details form.
  int _stage = 0;
  bool _visitedDetails = false;
  bool _satellite = false;
  bool _searching = false;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  // Place suggestions while typing: from 3 characters, after a 300 ms pause, one session token per search. They come
  // through the customer backend's proxy (the app never holds a Google key); if it fails, the map pin and the
  // address form below keep working exactly as before.
  late final PlaceSearch _places = PlaceSearch(
    autocomplete: (q, session, lat, lng) =>
        ref.read(coverageRepositoryProvider).autocomplete(q, session: session, lat: lat, lng: lng),
    details: (s, session) => ref.read(coverageRepositoryProvider).details(s, session: session),
  );

  /// Set while the map flies to a chosen suggestion, so the camera settling does not overwrite the address that came
  /// with the place with the phone's own reverse geocode.
  bool _skipNextReverse = false;

  /// True while the pinned location is outside the service area (updated from
  /// the live serviceability check; keeps its last value while re-checking so
  /// the sheet doesn't flicker as the map moves).
  bool _outsideArea = false;
  String _placeTitle = '';
  String _placeLine = '';
  String _lastAutoLine2 = '';

  // Hosur city centre (the same fallback the web app uses); a new address replaces it with the customer's own place.
  double _currentLat = 12.7409;
  double _currentLng = 77.8253;
  double _startLat = 12.7409;
  double _startLng = 77.8253;
  // False until the customer (or GPS / a searched place) has actually put the pin somewhere, so an untouched default
  // is never saved as their address.
  bool _pinMoved = false;
  GoogleMapController? _mapController;

  @override
  void initState() {
    super.initState();
    final addr = widget.initialAddress;
    _line1Controller = TextEditingController(text: addr?.addressLine1 ?? '');
    _line2Controller = TextEditingController(text: addr?.addressLine2 ?? '');
    _landmarkController = TextEditingController(text: addr?.landmark ?? '');
    _cityController = TextEditingController(text: addr?.city ?? 'Hosur');
    _stateController = TextEditingController(text: addr?.state ?? 'Tamil Nadu');
    _pincodeController = TextEditingController(text: addr?.postalCode ?? '635109');
    _addressType = addr?.addressType ?? 'home';
    _isDefault = addr?.isDefault ?? false;
    _currentLat = addr?.latitude ?? 12.7409;
    _currentLng = addr?.longitude ?? 77.8253;
    if (addr == null) {
      final here = ref.read(customerLocationProvider);
      if (here.hasLocation) {
        _currentLat = here.latitude!;
        _currentLng = here.longitude!;
      }
      if (widget.startLat != null && widget.startLng != null) {
        _currentLat = widget.startLat!;
        _currentLng = widget.startLng!;
      }
      _startLat = _currentLat;
      _startLng = _currentLng;
      if (widget.fromCurrentLocation && (widget.startLat != null || here.hasLocation)) {
        final lat = _currentLat;
        final lng = _currentLng;
        if (widget.startLat == null && here.pincode.isNotEmpty) _pincodeController.text = here.pincode;
        WidgetsBinding.instance.addPostFrameCallback((_) => _reverseGeocodeAndFillFields(lat, lng));
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => _autoDetectOnOpen());
      }
    } else {
      _pinMoved = true;
    }
    _stage = addr == null ? 0 : 1;
    _visitedDetails = addr != null;
    if (addr != null) {
      _placeLine = addr.formattedAddress;
      _placeTitle = addr.addressLine2 ?? addr.city;
    }
  }

  @override
  void dispose() {
    _mapController?.dispose();
    _places.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _line1Controller.dispose();
    _line2Controller.dispose();
    _landmarkController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  // A NEW address starts from the customer's own place (detected earlier) or the Hosur city centre - never from a
  // fixed business address. It used to start on the Caldim office, so a pin that was never moved was saved (and shown)
  // as "Caldim company, Fairmart, Hosur - 635109". Here we also quietly look for the real GPS position, but only when
  // location permission is ALREADY granted (no prompt on open).
  Future<void> _autoDetectOnOpen() async {
    if (widget.initialAddress != null) return;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (!mounted || _pinMoved) return; // the customer already placed the pin
      setState(() {
        _currentLat = position.latitude;
        _currentLng = position.longitude;
        _pinMoved = true;
      });
      await _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(position.latitude, position.longitude), 17),
      );
    } catch (_) {
      // No fix: the map stays on the city centre and the customer places the pin.
    }
  }

  // ── Use current location ──────────────────────────────────────────────────
  // Added 2026-08-27: previously there was no way to auto-fill this form from
  // the device's actual GPS position — every address had to be typed and
  // pinned by hand. This fetches the real device location (with proper
  // permission handling) and reverse-geocodes it into the address fields,
  // instead of leaving them at the hardcoded Hosur default.
  Future<void> _handleUseCurrentLocation() async {
    setState(() => _isLocating = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _showLocationError(
          'Location services are turned off. Please enable GPS and try again.',
        );
        return;
      }

      // Explain -> ask -> recover (Open settings), never a dead end.
      if (!mounted) return;
      if (!await PermissionManager.instance.ensure(context, AppPermission.location)) {
        _showLocationError('Location access is off. You can enter your address manually.');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      if (!mounted) return;
      setState(() {
        _currentLat = position.latitude;
        _currentLng = position.longitude;
        _pinMoved = true;
      });
      _mapController?.animateCamera(
        CameraUpdate.newLatLng(LatLng(position.latitude, position.longitude)),
      );

      await _reverseGeocodeAndFillFields(position.latitude, position.longitude);

      if (mounted) {
        setState(() {});
        AppToast.show(context, 'Location detected. Please confirm the details below.', type: AppToastType.success);
      }
    } catch (e) {
      _showLocationError('Could not detect your location. Please try again.');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  // Fixed 2026-10-06: this reverse-geocode (coordinates -> City/State/PIN
  // Code text fields) used to run only after "Use Current Location" — not
  // when the customer tapped or dragged the pin directly on the map, which
  // is the most common way to place it. That left the PIN Code field (and
  // so the serviceability banner below, keyed off it) stuck on whatever it
  // last held — the default Hosur PIN code on a brand new address — no
  // matter where the pin actually moved to. Extracted so onTap/onDragEnd
  // (see the GoogleMap below) can call the same logic. Best-effort: on
  // failure (no network, no result) the pinned coordinates are still kept —
  // only the text fields are left for the customer to fill in by hand.
  /// Counts pin moves, so a slow answer for an earlier position never overwrites the fields of the current one.
  int _reverseSeq = 0;
  String _lastAutoLine1 = '';

  /// A "plus code" such as `7JMF+X8` is not an address a customer would write.
  static final _plusCode = RegExp(r'^[A-Z0-9]{4,}\+[A-Z0-9]{2,}', caseSensitive: false);

  static String _clean(String? s) {
    final t = (s ?? '').trim();
    return t.isEmpty || _plusCode.hasMatch(t) ? '' : t;
  }

  /// The phone's geocoder often returns several results for one spot, the first one sometimes sparse: take the most complete.
  static Placemark _bestPlacemark(List<Placemark> all) {
    int score(Placemark p) =>
        [p.street, p.subLocality, p.locality, p.administrativeArea, p.postalCode, p.name].where((v) => _clean(v).isNotEmpty).length;
    var best = all.first;
    for (final p in all.take(4)) {
      if (score(p) > score(best)) best = p;
    }
    return best;
  }

  Future<void> _reverseGeocodeAndFillFields(double lat, double lng) async {
    final seq = ++_reverseSeq;
    try {
      final placemarks = await placemarkFromCoordinates(lat, lng);
      if (!mounted || seq != _reverseSeq || placemarks.isEmpty) return;
      final p = _bestPlacemark(placemarks);
      final streetBits = <String>[];
      for (final v in [_clean(p.street), _clean(p.subLocality)]) {
        if (v.isNotEmpty && !streetBits.contains(v)) streetBits.add(v);
      }
      final street = streetBits.join(', ');
      // Only overwrite a line when it is empty or still holds the previous auto-filled value (never the customer's own text).
      bool mayFill(TextEditingController c, String lastAuto) => c.text.trim().isEmpty || c.text.trim() == lastAuto;
      if (street.isNotEmpty && mayFill(_line2Controller, _lastAutoLine2)) {
        _line2Controller.text = street;
        _lastAutoLine2 = street;
      }
      // House / building line: the building name or door number when the geocoder has one that is not just the street again.
      final building = _clean(p.name);
      final house = _clean(p.subThoroughfare);
      var line1 = '';
      if (building.isNotEmpty && building != _clean(p.postalCode) && !street.contains(building)) {
        line1 = building;
      } else if (house.isNotEmpty) {
        line1 = house;
      }
      if (line1.isNotEmpty && mayFill(_line1Controller, _lastAutoLine1)) {
        _line1Controller.text = line1;
        _lastAutoLine1 = line1;
      }
      final city = _clean(p.locality).isNotEmpty ? _clean(p.locality) : _clean(p.subAdministrativeArea);
      if (city.isNotEmpty) _cityController.text = city;
      if (_clean(p.administrativeArea).isNotEmpty) _stateController.text = _clean(p.administrativeArea);
      if (_clean(p.postalCode).isNotEmpty) _pincodeController.text = _clean(p.postalCode);
      final area = [_clean(p.subLocality), city].where((v) => v.isNotEmpty).toList();
      final line = [
        street,
        if (city.isNotEmpty) city,
        [
          if (_clean(p.administrativeArea).isNotEmpty) _clean(p.administrativeArea),
          if (_clean(p.postalCode).isNotEmpty) _clean(p.postalCode),
        ].join(' - '),
      ].where((v) => v.isNotEmpty).join(', ');
      if (mounted) {
        setState(() {
          _placeTitle = area.isNotEmpty ? area.first : 'Selected location';
          _placeLine = line;
        });
      }
    } catch (_) {
      // Reverse geocoding is best-effort — pinned coordinates are still set.
    }
  }

  void _showLocationError(String message) {
    if (!mounted) return;
    AppToast.show(context, message, type: AppToastType.error);
  }

  Future<void> _handleSave() async {
    if (!validateAndFocus(_formKey)) return;

    setState(() => _isLoading = true);

    final newAddress = Address(
      id: widget.initialAddress?.id ?? 0,
      addressLine1: _line1Controller.text.trim(),
      addressLine2: _line2Controller.text.trim().isEmpty
          ? null
          : _line2Controller.text.trim(),
      landmark: _landmarkController.text.trim().isEmpty
          ? null
          : _landmarkController.text.trim(),
      city: _cityController.text.trim(),
      state: _stateController.text.trim(),
      postalCode: _pincodeController.text.trim(),
      addressType: _addressType,
      latitude: _currentLat,
      longitude: _currentLng,
      isDefault: _isDefault,
    );

    final String? error;
    if (widget.initialAddress == null) {
      error = await ref
          .read(addressListProvider.notifier)
          .addAddress(newAddress);
    } else {
      error = await ref
          .read(addressListProvider.notifier)
          .updateAddress(newAddress);
    }

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (error != null) {
      if (error == kAddressLimitMessage) {
        final manage = await showAddressLimitDialog(context);
        if (!mounted) return;
        if (manage) {
          context.goBack();
          context.push('/addresses');
        }
        return;
      }
      AppToast.show(context, error, type: AppToastType.error);
    } else {
      if (widget.fromCurrentLocation || _isDefault || ref.read(selectedAddressProvider) == null) {
        // Select the saved copy (it has the server's id), falling back to what was typed.
        final saved = ref.read(addressListProvider).valueOrNull ?? const <Address>[];
        Address chosen = newAddress;
        for (final a in saved.reversed) {
          if (a.addressLine1 == newAddress.addressLine1 &&
              (a.latitude == null || (a.latitude! - _currentLat).abs() < 0.00005) &&
              (a.longitude == null || (a.longitude! - _currentLng).abs() < 0.00005)) {
            chosen = a;
            break;
          }
        }
        ref.read(selectedAddressProvider.notifier).state = chosen;
      }
      AppToast.show(context, 'Address saved successfully!', type: AppToastType.success);
      context.goBack();
    }
  }

  // ───────────────────────────────────────────────────────────────────────
  // Redesigned address flow (2026-10-14, per the UI requirement image):
  //   stage 0 — full-screen map with a fixed centre pin, search bar and a
  //             "Confirm your service location" sheet;
  //   stage 1 — "Address details" form with a small map card + Change
  //             Location, address-type pills and bordered fields.
  // New addresses start at stage 0; editing starts at stage 1. All save /
  // geocode / serviceability logic is unchanged.
  // ───────────────────────────────────────────────────────────────────────
  Future<void> _searchPlace(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _searching = true);
    try {
      final results = await locationFromAddress(q);
      if (results.isNotEmpty) {
        final l = results.first;
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(l.latitude, l.longitude), 16),
        );
      } else {
        _showLocationError('No results for "$q".');
      }
    } catch (_) {
      _showLocationError('Could not find that place. Try a different search.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _selectSuggestion(PlaceSuggestion s) async {
    FocusScope.of(context).unfocus();
    setState(() => _searching = true);
    final details = await _places.select(s); // same session token as the typing that found it
    if (!mounted) return;
    setState(() => _searching = false);
    if (details == null) {
      _showLocationError("We couldn't open that place. Move the pin on the map, or type the address in the next step.");
      return;
    }
    _applyPlace(details);
  }

  /// Fills the address form from the chosen place and moves the pin to it. The house / flat line and the landmark are
  /// the customer's own and are never touched; the street line is only replaced if it is empty or was filled automatically.
  void _applyPlace(PlaceDetails d) {
    _skipNextReverse = true;
    Future<void>.delayed(const Duration(seconds: 2), () => _skipNextReverse = false); // if the camera never moves
    _currentLat = d.lat;
    _currentLng = d.lng;
    _pinMoved = true;
    final city = d.cityName;
    if (city.isNotEmpty) _cityController.text = city;
    if (d.state.isNotEmpty) _stateController.text = d.state;
    if (d.pincode.isNotEmpty) _pincodeController.text = d.pincode;
    final street = d.street;
    if (street.isNotEmpty && (_line2Controller.text.trim().isEmpty || _line2Controller.text.trim() == _lastAutoLine2)) {
      _line2Controller.text = street;
      _lastAutoLine2 = street;
    }
    _searchController.clear();
    setState(() {
      _placeTitle = d.name.isNotEmpty ? d.name : (d.locality.isNotEmpty ? d.locality : city);
      _placeLine = withoutCountry(d.address);
    });
    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(d.lat, d.lng), 16));
  }

  Widget _circleButton(IconData icon, VoidCallback onTap, {bool loading = false}) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      shadowColor: Colors.black26,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 46,
          height: 46,
          child: loading
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(icon, color: AppColors.navy, size: 22),
        ),
      ),
    );
  }

  Widget _buildMapStage() {
    final target = LatLng(_currentLat, _currentLng);
    // Live serviceability of the pinned spot (same check the details form uses).
    ref.listen(
      serviceabilityProvider((
        pincode: _pincodeController.text.trim(),
        lat: _currentLat,
        lng: _currentLng,
      )),
      (prev, next) {
        next.whenData((r) {
          final outside = !r.isServiceable;
          if (mounted && outside != _outsideArea) {
            setState(() => _outsideArea = outside);
          }
        });
      },
    );
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Positioned.fill(
            child: GoogleMap(
              // SEVO map look (or the cloud Map ID when one is set).
              style: SevoMap.style,
              cloudMapId: SevoMap.cloudMapId,
              initialCameraPosition: CameraPosition(target: target, zoom: 16),
              onMapCreated: (c) {
                _mapController = c;
                // GPS answered before the map existed: the first camera was the old start point, so move it now.
                if (_currentLat != _startLat || _currentLng != _startLng) {
                  c.moveCamera(CameraUpdate.newLatLngZoom(LatLng(_currentLat, _currentLng), 17));
                }
              },
              mapType: _satellite ? MapType.hybrid : MapType.normal,
              onCameraMove: (pos) {
                _currentLat = pos.target.latitude;
                _currentLng = pos.target.longitude;
                if ((_currentLat - _startLat).abs() > 0.0001 || (_currentLng - _startLng).abs() > 0.0001) {
                  _pinMoved = true;
                }
              },
              onCameraIdle: () {
                if (!mounted) return;
                setState(() {});
                if (_skipNextReverse) {
                  _skipNextReverse = false;
                  return;
                }
                _reverseGeocodeAndFillFields(_currentLat, _currentLng);
              },
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
            ),
          ),

          // Fixed centre lollipop pin + hint (map moves under the stem tip).
          Align(
            alignment: Alignment.center,
            child: IgnorePointer(
              child: FractionalTranslation(
                // Shift up by half the column height so the stem tip (bottom)
                // sits on the exact map coordinate.
                translation: const Offset(0, -0.5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: AppColors.navy,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Text(
                        'Move pin to set your exact location',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const MapLollipopPin(),
                  ],
                ),
              ),
            ),
          ),

          // Back + search
          Positioned(
            top: topPad + 8,
            left: 12,
            right: 12,
            child: Row(
              children: [
                _circleButton(Icons.arrow_back_rounded, () {
                  if (_visitedDetails) {
                    setState(() => _stage = 1);
                  } else {
                    context.goBack();
                  }
                }),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _searchPlace,
                      onChanged: (v) => _places.onChanged(v, lat: _currentLat, lng: _currentLng),
                      style: const TextStyle(fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: 'Search for area, landmark...',
                        hintStyle: const TextStyle(
                            fontSize: 13, color: AppColors.textHint),
                        prefixIcon: const Icon(Icons.search_rounded,
                            color: AppColors.textSecondary),
                        suffixIcon: _searching
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            : null,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Suggestions under the search box
          Positioned(
            top: topPad + 8 + 48 + 6,
            left: 12 + 46 + 10,
            right: 12,
            child: PlaceSuggestionsPanel(search: _places, onPick: _selectSuggestion),
          ),

          // Locate-me / map-type buttons
          Positioned(
            right: 14,
            bottom: (_outsideArea ? 214 : 268) + bottomPad,
            child: Column(
              children: [
                _circleButton(Icons.my_location_rounded,
                    _isLocating ? () {} : _handleUseCurrentLocation,
                    loading: _isLocating),
                const SizedBox(height: 10),
                _circleButton(
                  Icons.layers_rounded,
                  () => setState(() => _satellite = !_satellite),
                ),
              ],
            ),
          ),

          // Confirm sheet
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomPad),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: _outsideArea
                  ? _buildUnavailablePanel()
                  : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.swatchD5DAE1,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Confirm ',
                          style: TextStyle(
                              fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                        ),
                        TextSpan(
                          text: 'your service location',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, color: AppColors.navy),
                        ),
                      ],
                    ),
                    style: TextStyle(fontSize: 15),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            color: AppColors.swatchE6ECF4,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.location_on_rounded,
                              color: AppColors.navy, size: 28),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _placeTitle.isEmpty ? 'Selected location' : _placeTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.navy),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _placeLine.isEmpty
                                    ? '${_currentLat.toStringAsFixed(5)}, ${_currentLng.toStringAsFixed(5)}'
                                    : _placeLine,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _goToDetails,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.navy,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text('Edit',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  PressScale(
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: _goToDetails,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          minimumSize: const Size(88, 54),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        child: const Text('Confirm and add details',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Shown instead of the confirm sheet while the pin is outside the service
  /// area, so the customer finds out right on the map, before filling details.
  Widget _buildUnavailablePanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.swatchD5DAE1,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              height: 52,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Positioned(
                    left: 0,
                    bottom: 0,
                    child: Icon(Icons.location_on_rounded, size: 48, color: AppColors.navy),
                  ),
                  Positioned(
                    right: -2,
                    top: 0,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: const BoxDecoration(color: AppColors.error, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: const Text('!',
                          style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900, height: 1)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("SevoNiq isn't available here",
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.navy)),
                  SizedBox(height: 4),
                  Text("We're expanding our service and hope to reach you soon.",
                      style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            onPressed: () {
              _searchController.clear();
              _searchFocus.requestFocus();
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.navy,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: const Text('Try another location',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  void _goToDetails() {
    if (!_pinMoved) {
      // A brand-new address with the pin still on the default start point: ask for the real spot.
      AppToast.show(context, 'Move the pin to your exact location, search for it, or use your current location.',
          type: AppToastType.error);
      return;
    }
    setState(() {
      _visitedDetails = true;
      _stage = 1;
    });
  }

  InputDecoration _fieldDecoration(String label, IconData icon, {String? hint}) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      prefixIcon: Icon(icon, color: AppColors.textSecondary, size: 22),
      labelStyle: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
      floatingLabelStyle: const TextStyle(
          fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: border(AppColors.border),
      enabledBorder: border(AppColors.border),
      focusedBorder: border(AppColors.navy, 1.5),
      errorBorder: border(AppColors.error),
      focusedErrorBorder: border(AppColors.error, 1.5),
    );
  }

  Widget _typePill(String value, String label, IconData icon) {
    final selected = _addressType == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _addressType = value),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: selected ? AppColors.swatchE6ECF4 : Colors.white,
            borderRadius: BorderRadius.circular(23),
            border: Border.all(
              color: selected ? AppColors.navy : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 19,
                  color: selected ? AppColors.navy : AppColors.textSecondary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: selected ? AppColors.navy : AppColors.navy,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailsStage() {
    final currentPincode = _pincodeController.text.trim();
    // Always check against the live pinned coordinates (see 2026-10-06 note).
    final serviceabilityAsync = ref.watch(serviceabilityProvider((
      pincode: currentPincode,
      lat: _currentLat,
      lng: _currentLng,
    )));
    final target = LatLng(_currentLat, _currentLng);

    return Scaffold(
      backgroundColor: AppColors.swatchF7F9FC,
      appBar: AppBar(
        backgroundColor: AppColors.swatchF7F9FC,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.navy),
          onPressed: () {
            if (widget.initialAddress == null) {
              // Back from the details form re-opens the map as a fresh step
              // (not as "Change Location"), so the map's own back arrow then
              // leaves the screen instead of bouncing back here forever.
              setState(() {
                _visitedDetails = false;
                _stage = 0;
              });
            } else {
              context.goBack();
            }
          },
        ),
        title: Text(
          widget.initialAddress == null ? 'Address details' : 'Edit address',
          style: const TextStyle(
              color: AppColors.navy, fontWeight: FontWeight.w900, fontSize: 16.5),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Map card + chosen location
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 130,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: IgnorePointer(
                                child: GoogleMap(
                                  // SEVO map look (or the cloud Map ID when one is set).
                                  style: SevoMap.style,
                                  cloudMapId: SevoMap.cloudMapId,
                                  key: ValueKey('mini_${_currentLat}_$_currentLng'),
                                  initialCameraPosition:
                                      CameraPosition(target: target, zoom: 15.5),
                                  liteModeEnabled: true,
                                  zoomControlsEnabled: false,
                                  myLocationButtonEnabled: false,
                                  mapToolbarEnabled: false,
                                  compassEnabled: false,
                                  markers: {
                                    Marker(
                                      markerId: const MarkerId('address_pin'),
                                      position: target,
                                    ),
                                  },
                                ),
                              ),
                            ),
                            Positioned(
                              top: 10,
                              right: 10,
                              child: GestureDetector(
                                onTap: () => setState(() => _stage = 0),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(18),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.12),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.edit_rounded,
                                          size: 14, color: AppColors.navy),
                                      SizedBox(width: 5),
                                      Text('Change Location',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.navy)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: const BoxDecoration(
                                color: AppColors.swatchE6ECF4,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.location_on_rounded,
                                  size: 20, color: AppColors.navy),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _placeTitle.isEmpty
                                        ? 'Selected location'
                                        : _placeTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy),
                                  ),
                                  if (_placeLine.isNotEmpty)
                                    Text(
                                      _placeLine,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          height: 1.3,
                                          color: AppColors.textSecondary),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                const Text('Select address type',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _typePill('home', 'Home', Icons.home_rounded),
                    const SizedBox(width: 10),
                    _typePill('work', 'Office', Icons.business_rounded),
                    const SizedBox(width: 10),
                    _typePill('other', 'Other', Icons.location_on_outlined),
                  ],
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _line1Controller,
                  decoration: _fieldDecoration(
                      'Flat / House No., Floor, Building *', Icons.apartment_rounded),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Please enter house/building info'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _line2Controller,
                  decoration: _fieldDecoration(
                      'Street, Sector, Area', Icons.signpost_outlined),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _landmarkController,
                  decoration: _fieldDecoration(
                      'Nearby Landmark (Optional)', Icons.flag_outlined),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cityController,
                        decoration:
                            _fieldDecoration('City *', Icons.location_city_rounded),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _stateController,
                        decoration: _fieldDecoration('State *', Icons.map_outlined),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _pincodeController,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: _fieldDecoration('PIN Code *', Icons.pin_drop_outlined)
                      .copyWith(counterText: ''),
                  onChanged: (v) => setState(() {}),
                  validator: (v) {
                    if (v == null || v.trim().length != 6) {
                      return 'Enter 6-digit PIN';
                    }
                    return null;
                  },
                ),

                // Live serviceability banner (reflects the pinned location).
                const SizedBox(height: 14),
                serviceabilityAsync.when(
                  loading: () => Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text('Checking service availability...',
                            style: TextStyle(fontSize: 11.5)),
                      ],
                    ),
                  ),
                  error: (error, stackTrace) => const SizedBox.shrink(),
                  data: (result) => Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: result.isUnknown
                          ? AppColors.surfaceVariant
                          : result.isServiceable
                              ? AppColors.swatchE6ECF4
                              : AppColors.errorLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          result.isUnknown
                              ? Icons.info_outline_rounded
                              : result.isServiceable
                                  ? Icons.verified_rounded
                                  : Icons.error_outline_rounded,
                          size: 18,
                          color: result.isUnknown
                              ? AppColors.textSecondary
                              : result.isServiceable
                                  ? AppColors.navy
                                  : AppColors.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            result.message,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: result.isUnknown
                                  ? AppColors.textSecondary
                                  : result.isServiceable
                                      ? AppColors.navyDark
                                      : AppColors.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Make this my default address',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: const Text('Used automatically during service checkout',
                        style: TextStyle(
                            fontSize: 11.5, color: AppColors.textSecondary)),
                    value: _isDefault,
                    onChanged: (val) => setState(() => _isDefault = val),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(
            16, 10, 16, 14 + MediaQuery.of(context).padding.bottom),
        color: AppColors.swatchF7F9FC,
        child: PressScale(
          child: SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: _isLoading ? null : _handleSave,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                minimumSize: const Size(88, 54),
                shape:
                    RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: _isLoading
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Save Address',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: (_stage == 0 && !_visitedDetails) ||
          (_stage == 1 && widget.initialAddress != null),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (_stage == 1) {
            // Details -> map, but as a fresh step so the next back leaves.
            _visitedDetails = false;
            _stage = 0;
          } else {
            // Map opened via "Change Location" -> back to the details form.
            _stage = 1;
          }
        });
      },
      child: FadeThrough(
        child: KeyedSubtree(
          key: ValueKey(_stage),
          child: _stage == 0 ? _buildMapStage() : _buildDetailsStage(),
        ),
      ),
    );
  }
}
