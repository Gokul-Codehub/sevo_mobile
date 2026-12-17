import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/utils/app_logger.dart';
import '../../../shared/theme/app_colors.dart';
import '../../logistics/domain/logistics_providers.dart' show customerLocationProvider;
import '../data/coverage_repository.dart';

/// Search bar for the "Deliver to this location?" pop-up (Blinkit style): type an area, street or pincode, pick a
/// suggestion. A cancel (X) icon at the right of the bar leaves the search. While the bar is in use it tells its parent
/// ([onActiveChanged]) so the pop-up can hide everything else and give the results the room.
class InlineLocationSearch extends ConsumerStatefulWidget {
  const InlineLocationSearch({super.key, required this.onActiveChanged, required this.onPicked});

  final ValueChanged<bool> onActiveChanged;

  /// The chosen place (label, pincode, latitude, longitude).
  final Future<void> Function(String label, String pincode, double lat, double lng) onPicked;

  @override
  ConsumerState<InlineLocationSearch> createState() => _InlineLocationSearchState();
}

class _Hit {
  const _Hit(this.label, this.pincode, this.lat, this.lng);
  final String label;
  final String pincode;
  final double lat;
  final double lng;
}

class _InlineLocationSearchState extends ConsumerState<InlineLocationSearch> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  // One Google "session" per search: the typing and the final pick are billed together.
  String _session = _newSession();
  List<PlaceSuggestion> _suggestions = const [];
  List<_Hit> _hits = const [];
  bool _active = false;
  bool _loading = false;
  bool _busy = false;
  String? _message;

  static String _newSession() =>
      List.generate(24, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[Random.secure().nextInt(36)]).join();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) _setActive(true);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _setActive(bool value) {
    if (_active == value) return;
    setState(() => _active = value);
    widget.onActiveChanged(value);
  }

  /// The cancel icon: empties the bar and leaves the search.
  void _cancel() {
    _debounce?.cancel();
    _query.clear();
    _focus.unfocus();
    setState(() {
      _suggestions = const [];
      _hits = const [];
      _loading = false;
      _message = null;
      _session = _newSession();
    });
    _setActive(false);
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < 3) {
      _session = _newSession();
      setState(() {
        _suggestions = const [];
        _hits = const [];
        _loading = false;
        _message = null;
      });
      return;
    }
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final here = ref.read(customerLocationProvider);
      final r = await ref.read(coverageRepositoryProvider).autocomplete(q, session: _session, lat: here.latitude, lng: here.longitude);
      if (!mounted || _query.text.trim() != q) return; // the customer kept typing
      final list = r is Success<List<PlaceSuggestion>> ? r.data : const <PlaceSuggestion>[];
      setState(() {
        _hits = const [];
        _suggestions = list;
        _loading = list.isEmpty; // keep the spinner while the fallback search runs
        _message = null;
      });
      if (list.isEmpty) await _fallbackSearch(q);
    });
  }

  /// Place search is off or found nothing: use the phone's own address search so typing still finds the place.
  Future<void> _fallbackSearch(String q) async {
    final found = <_Hit>[];
    try {
      final results = await locationFromAddress('$q, India');
      for (final h in results.take(4)) {
        var label = q;
        var pin = '';
        try {
          final pm = await placemarkFromCoordinates(h.latitude, h.longitude);
          if (pm.isNotEmpty) {
            final p = pm.first;
            pin = (p.postalCode ?? '').trim();
            final seen = <String>{};
            final name = <String>[];
            final admin = (p.administrativeArea ?? '').trim();
            for (final v in [p.name, p.thoroughfare, p.subLocality, p.locality]) {
              final t = (v ?? '').trim();
              if (t.isEmpty || RegExp(r'^[0-9A-Z]{4,}\+').hasMatch(t) || !seen.add(t.toLowerCase())) continue;
              name.add(t);
            }
            if (admin.isNotEmpty) name.add(pin.isNotEmpty ? '$admin - $pin' : admin);
            if (name.isNotEmpty) label = name.join(', ');
          }
        } catch (e) {
          AppLogger.d('[SWALLOWED]', 'inline_location_search reverse $e');
        }
        if (!found.any((f) => f.label == label)) found.add(_Hit(label, pin, h.latitude, h.longitude));
      }
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'inline_location_search search $e');
    }
    if (!mounted || _query.text.trim() != q) return;
    setState(() {
      _loading = false;
      _hits = found;
      if (found.isEmpty) _message = "We couldn't find that place. Check the spelling or try the pincode.";
    });
  }

  Future<void> _pickSuggestion(PlaceSuggestion s) async {
    setState(() => _busy = true);
    final r = await ref.read(coverageRepositoryProvider).details(s, session: _session);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Success(:final data):
        await widget.onPicked(data.label, data.pincode, data.lat, data.lng);
      case Failure():
        setState(() => _message = "We couldn't open that place. Try another, or search again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _query.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _query,
          focusNode: _focus,
          textInputAction: TextInputAction.search,
          onChanged: (t) {
            setState(() {}); // the cancel icon follows the text
            _onChanged(t);
          },
          onTap: () => _setActive(true),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.navy),
          cursorColor: AppColors.navy,
          decoration: InputDecoration(
            hintText: 'Search for area, street name or pincode',
            hintStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w400, color: AppColors.textHint),
            prefixIcon: const Icon(Icons.search_rounded, color: AppColors.navy),
            suffixIcon: (_active || hasText)
                ? (_loading
                    ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                    : IconButton(tooltip: 'Cancel', icon: const Icon(Icons.close_rounded, color: AppColors.navy), onPressed: _cancel))
                : null,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFE5E7EB), width: 1.2)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.navy, width: 1.6)),
          ),
        ),
        if (_active) ...[
          if (_message != null)
            Padding(padding: const EdgeInsets.only(top: 10), child: Text(_message!, style: const TextStyle(fontSize: 12.5, color: AppColors.error))),
          for (final s in _suggestions)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined, color: AppColors.navy),
              title: Text(s.main, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: s.secondary.isEmpty ? null : Text(s.secondary, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              onTap: _busy ? null : () => _pickSuggestion(s),
            ),
          for (final h in _hits)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined, color: AppColors.navy),
              title: Text(h.label, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: h.pincode.isEmpty ? null : Text(h.pincode, style: const TextStyle(fontSize: 12)),
              onTap: _busy ? null : () => widget.onPicked(h.label, h.pincode, h.lat, h.lng),
            ),
        ],
      ],
    );
  }
}
