import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../shared/theme/app_colors.dart';
import 'package:calservices_customer/shared/widgets/motion.dart';
import '../../domain/gt_models.dart';
import '../../domain/gt_providers.dart';
import '../../domain/logistics_models.dart';
import '../../domain/logistics_providers.dart';
import 'gt_compliance.dart';
import 'gt_insurance_section.dart';
import '../../../../shared/utils/app_toast.dart';

part 'gt_extras_section_part1.dart';
part 'gt_extras_section_part2.dart';

// Goods & Transport sections wired to the updated backend:
//   GtCargoSection     goods catalogue + /evaluate-cargo/ vehicle fitment
//   GtOptionsSection   loading help, transit insurance, GSTIN / e-way bill
//   GtPtlSection       Light PTL (Part Truck Load) per-kg booking
//   GtPoliciesSection  /policies/ terms + /faqs/

const _titleStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w800,
  color: AppColors.navy,
);
const _hintStyle = TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.4);

InputDecoration _decoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 12, color: AppColors.textHint),
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.all(12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppColors.border, width: 0.8),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppColors.border, width: 0.8),
      ),
    );

Widget _card(Widget child) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: child,
    );

String _msg(Object err) {
  if (err is Exception) {
    final m = RegExp(r'^[A-Za-z]+Error\(?\s*(.*?)\)?$').firstMatch(err.toString());
    final t = m?.group(1)?.trim() ?? '';
    return t.isNotEmpty ? t : err.toString();
  }
  return err.toString();
}

// ── Cargo + fitment ─────────────────────────────────────────────────────────

const _kPanelBg = AppColors.background;

/// Rounded icon + title + subtitle header used at the top of a card.
class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.required = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool required;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.navy.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: AppColors.navy),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(title, style: _titleStyle.copyWith(fontSize: 14)),
                  if (required)
                    const Text(
                      ' *',
                      style: TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: _hintStyle),
            ],
          ),
        ),
      ],
    );
  }
}

Widget _fieldLabel(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.textSecondary,
          letterSpacing: 0.2,
        ),
      ),
    );

class GtCargoSection extends ConsumerStatefulWidget {
  const GtCargoSection({super.key, required this.city});

  /// Tier city used for the fitment check (the vehicle list is per city).
  final String city;

  @override
  ConsumerState<GtCargoSection> createState() => _GtCargoSectionState();
}

class _GtCargoSectionState extends ConsumerState<GtCargoSection> {
  final _weightController = TextEditingController();
  Timer? _weightDebounce;

  /// "Other / Not listed" selected: the unlisted-goods form is shown.
  bool _otherOpen = false;

  @override
  void dispose() {
    _weightDebounce?.cancel();
    _weightController.dispose();
    super.dispose();
  }

  List<CargoLine> _customLines(CargoDeclaration c) =>
      c.items.where((l) => l.isCustom).toList();

  void _setCargo(CargoDeclaration c) =>
      ref.read(cargoDeclarationProvider.notifier).state = c;

  int _qty(CargoDeclaration c, int itemId) {
    for (final l in c.items) {
      if (!l.isCustom && l.itemId == itemId) return l.quantity;
    }
    return 0;
  }

  void _setQty(CargoDeclaration c, int itemId, int qty) {
    final lines =
        c.items.where((l) => l.isCustom || l.itemId != itemId).toList();
    if (qty > 0) lines.add(CargoLine(itemId: itemId, quantity: qty));
    _setCargo(c.copyWith(items: lines));
  }

  /// Tapped an item a 2-wheeler cannot carry: offer to book a truck instead.
  Future<void> _offerTruck(GoodsItem item, int categoryId) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'This needs a truck',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.navy),
        ),
        content: Text(
          '"${item.name}" cannot be carried on a 2-wheeler.\n\n'
          'Do you want to ship it by mini truck instead?',
          style: const TextStyle(fontSize: 12.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No, continue'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes, book a truck'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;

    final weight = ref.read(cargoDeclarationProvider).declaredWeightKg;
    // Switching the transportation type clears the cargo (the screen's
    // category listener), so re-apply it with this item once that settles.
    ref.read(selectedVehicleCategoryProvider.notifier).state =
        LogisticsVehicleCategory.truck;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(cargoDeclarationProvider.notifier).state = CargoDeclaration(
        goodsCategoryId: categoryId,
        items: [CargoLine(itemId: item.id, quantity: 1)],
        declaredWeightKg: weight,
      );
      AppToast.show(context, 'Switched to Truck. Please pick a vehicle.', type: AppToastType.info);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cargo = ref.watch(cargoDeclarationProvider);
    final categories = ref.watch(goodsCategoriesProvider);
    final tier = ref.watch(selectedLogisticsTierProvider);
    final vehicleCategory = ref.watch(selectedVehicleCategoryProvider);

    // Keep the weight field in step when the provider is reset externally
    // (e.g. a fresh booking).
    if (cargo.declaredWeightKg == null && _weightController.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(cargoDeclarationProvider).declaredWeightKg == null) {
          _weightController.clear();
        }
      });
    }

    final itemCount = cargo.items.fold<int>(0, (s, l) => s + l.quantity);
    final customWeight = cargo.items
        .where((l) => l.isCustom)
        .fold<double>(0, (s, l) => s + (l.weightKg ?? 0) * l.quantity);

    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardHeader(
            icon: Icons.inventory_2_outlined,
            title: 'Cargo details',
            required: true,
            subtitle:
                'Tell us what you are moving so we can check the vehicle '
                'can carry it safely.',
          ),
          const SizedBox(height: 16),
          categories.when(
            loading: () => const LinearProgressIndicator(minHeight: 2),
            error: (e, _) => const Text(
              'Could not load goods types. You can still enter the weight below.',
              style: _hintStyle,
            ),
            data: (cats) {
              final usable = vehicleCategory == LogisticsVehicleCategory.twoWheeler
                  ? cats.where((c) => c.allowsTwoWheeler).toList()
                  : cats;
              if (usable.isEmpty) return const SizedBox.shrink();
              GoodsCategory? selected;
              for (final c in usable) {
                if (c.id == cargo.goodsCategoryId) selected = c;
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TotalWeightBar(cargo: cargo),
                  // Side by side so the type and its items are visible in one
                  // frame; each pane scrolls on its own.
                  Row(
                    children: [
                      Expanded(flex: 5, child: _fieldLabel('Type of goods')),
                      const SizedBox(width: 10),
                      Expanded(flex: 6, child: _fieldLabel('Select items')),
                    ],
                  ),
                  Container(
                    height: 330,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: _kPanelBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border, width: 0.8),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 5,
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            itemCount: usable.length + 1,
                            itemBuilder: (context, i) {
                              // Last row: "Other / Not listed" (custom cargo),
                              // same as the web selector.
                              if (i == usable.length) {
                                return InkWell(
                                  onTap: () {
                                    setState(() => _otherOpen = true);
                                    _setCargo(cargo.copyWith(
                                      clearGoodsCategory: true,
                                      items: _customLines(cargo),
                                    ));
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: _otherOpen
                                          ? AppColors.navy.withValues(alpha: 0.10)
                                          : Colors.transparent,
                                      border: Border(
                                        left: BorderSide(
                                          color: _otherOpen
                                              ? AppColors.navy
                                              : Colors.transparent,
                                          width: 3,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      'Other / Not listed',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.25,
                                        fontStyle: FontStyle.italic,
                                        fontWeight: _otherOpen
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final c = usable[i];
                              final isSel =
                                  !_otherOpen && c.id == cargo.goodsCategoryId;
                              return InkWell(
                                onTap: () {
                                  setState(() => _otherOpen = false);
                                  _setCargo(
                                    isSel
                                        ? cargo.copyWith(
                                            clearGoodsCategory: true,
                                            items: _customLines(cargo),
                                          )
                                        : cargo.copyWith(
                                            goodsCategoryId: c.id,
                                            items: _customLines(cargo),
                                          ),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 12),
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? AppColors.navy.withValues(alpha: 0.10)
                                        : Colors.transparent,
                                    border: Border(
                                      left: BorderSide(
                                        color: isSel
                                            ? AppColors.navy
                                            : Colors.transparent,
                                        width: 3,
                                      ),
                                      bottom: const BorderSide(
                                        color: AppColors.border,
                                        width: 0.5,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    c.name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.25,
                                      fontWeight:
                                          isSel ? FontWeight.w800 : FontWeight.w600,
                                      color: isSel
                                          ? AppColors.navy
                                          : AppColors.navy,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const VerticalDivider(width: 1, thickness: 0.8),
                        Expanded(
                          flex: 6,
                          child: Container(
                            color: Colors.white,
                            child: _otherOpen || selected == null
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Text(
                                        _otherOpen
                                            ? 'Describe your goods in the form below.'
                                            : 'Choose a type of goods to see its items.',
                                        textAlign: TextAlign.center,
                                        style: _hintStyle,
                                      ),
                                    ),
                                  )
                                : _ItemList(
                                    twoWheeler: vehicleCategory ==
                                        LogisticsVehicleCategory.twoWheeler,
                                    categoryId: selected.id,
                                    onLockedTap: (it) => _offerTruck(it, selected!.id),
                                    qtyOf: (id) => _qty(cargo, id),
                                    onQty: (id, q) => _setQty(cargo, id, q),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_otherOpen) ...[
                    const SizedBox(height: 12),
                    _CustomCargoForm(
                      twoWheeler: vehicleCategory == LogisticsVehicleCategory.twoWheeler,
                      categoryNames: categories.valueOrNull?.map((c) => c.name).toList() ?? const [],
                      onAdd: (line) => _setCargo(
                        cargo.copyWith(items: [...cargo.items, line]),
                      ),
                    ),
                  ],
                  if (_customLines(cargo).isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final l in _customLines(cargo))
                      _CustomLineTile(
                        line: l,
                        onRemove: () => _setCargo(cargo.copyWith(
                          items: cargo.items.where((x) => !identical(x, l)).toList(),
                        )),
                      ),
                  ],
                  if (!_otherOpen &&
                      selected != null &&
                      (selected.infoBanner ?? '').isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.amber50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.lightbulb_outline_rounded,
                              size: 16, color: AppColors.amber700),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              selected.infoBanner!,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.amber800,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _fieldLabel('Approximate total weight'),
          TextField(
            controller: _weightController,
            // Whole kilograms only (no decimals).
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: _decoration('e.g. 150').copyWith(
              prefixIcon: const Icon(Icons.monitor_weight_outlined,
                  size: 20, color: AppColors.textSecondary),
              suffixText: 'kg',
              suffixStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            onChanged: (v) {
              // Debounced: the weight is part of the quote key, so every
              // change re-quotes (a billed distance lookup server-side).
              _weightDebounce?.cancel();
              _weightDebounce = Timer(const Duration(milliseconds: 600), () {
                if (!mounted) return;
                final current = ref.read(cargoDeclarationProvider);
                final w = double.tryParse(v.trim());
                _setCargo(
                  (w == null || w <= 0)
                      ? current.copyWith(clearWeight: true)
                      : current.copyWith(declaredWeightKg: w),
                );
              });
            },
          ),
          if (itemCount > 0 || cargo.declaredWeightKg != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (itemCount > 0) _summaryPill(Icons.inventory_2_outlined, '$itemCount item${itemCount == 1 ? '' : 's'}'),
                if (cargo.declaredWeightKg != null)
                  _summaryPill(Icons.scale_outlined, '~${kgUp(cargo.declaredWeightKg!)} kg'),
                if (customWeight > 0)
                  _summaryPill(Icons.scale_outlined,
                      'Unlisted ${kgUp(customWeight)} kg'),
              ],
            ),
          ],
          if (!cargo.isEmpty) ...[
            const SizedBox(height: 14),
            _FitmentBanner(city: widget.city, cargo: cargo, tier: tier),
          ],
        ],
      ),
    );
  }

  Widget _summaryPill(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.navy.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.navy),
            const SizedBox(width: 5),
            Text(
              text,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ],
        ),
      );
}

typedef _SizePreset = ({String label, double w, double c, double l, double wd, double h});

const _kSizePresets = <String, _SizePreset>{
  'small': (label: 'Small (~10 kg): bag, small carton', w: 10, c: 1.5, l: 40, wd: 30, h: 25),
  'medium': (label: 'Medium (~30 kg): carton, chair', w: 30, c: 6, l: 60, wd: 50, h: 45),
  'large': (label: 'Large (~75 kg): sofa, fridge', w: 75, c: 18, l: 90, wd: 75, h: 70),
  'extra_large': (label: 'XL (~150 kg): bed, machine', w: 150, c: 35, l: 120, wd: 90, h: 85),
};

/// Parcel sizes for a Two-Wheeler (payload up to 20 kg), as on the web.
const _kBikePresets = <String, _SizePreset>{
  'doc': (label: 'Doc / Envelope (< 1 kg)', w: 0.5, c: 0.1, l: 30, wd: 22, h: 2),
  'small': (label: 'Small (~3 kg): shoe box, bag', w: 3, c: 0.4, l: 25, wd: 20, h: 15),
  'medium': (label: 'Medium (~8 kg): laptop bag', w: 8, c: 0.8, l: 35, wd: 25, h: 20),
  'large': (label: 'Large (~15 kg): big box', w: 15, c: 1.2, l: 40, wd: 35, h: 30),
};

const _kPacking = <String, String>{
  'original_box': 'Original / manufacturer box',
  'cartons': 'Cartons or crates',
  'wrapped': 'Wrapped or bubble-wrapped',
  'pallet': 'On a pallet',
  'loose': 'Loose / unpacked',
};

/// Quick picks for "what are you sending?", the same lists the web offers.
const _kCommonGoodsTruck = <String>[
  'Sofa / chairs / furniture', 'Bed / mattress / wardrobe', 'Fridge / washing machine / appliances', 'Cartons / boxes',
  'Machine / equipment parts', 'Building material', 'Shop stock / goods for sale', 'Bike / vehicle', 'Documents / small parcel',
];
const _kCommonGoodsBike = <String>[
  'Documents / envelope', 'Food / tiffin', 'Medicines', 'Clothes / garments', 'Electronics / gadgets', 'Books / stationery',
  'Small parcel / box', 'Keys / small items',
];

const double _kBikeMaxKg = 20;
const int _kMaxPhotoBytes = 2000000; // the server refuses photos over ~2 MB

String _n(double v) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toString();

/// "Other / Not listed" goods entry: mirrors the web GoodsCargoSelectorModal form. The customer describes ANY goods:
/// what, how big, how heavy, what they are worth (required, it becomes the booking's declared value), handling flags
/// and how they are packed; photo, exact size, goods type and a handling note are optional.
class _CustomCargoForm extends StatefulWidget {
  const _CustomCargoForm({required this.onAdd, required this.twoWheeler, required this.categoryNames});

  final ValueChanged<CargoLine> onAdd;
  final bool twoWheeler;
  final List<String> categoryNames;

  @override
  State<_CustomCargoForm> createState() => _CustomCargoFormState();
}

class _CustomCargoFormState extends State<_CustomCargoForm> {
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  final _qty = TextEditingController(text: '1');
  final _weight = TextEditingController();
  final _value = TextEditingController();
  final _l = TextEditingController();
  final _w = TextEditingController();
  final _h = TextEditingController();
  final _handling = TextEditingController();
  String? _size;
  bool _fragile = false;
  bool _liquid = false;
  bool _perishable = false;
  bool _hazardous = false;
  String? _packing;
  String? _category;
  String? _photo;
  String? _photoData;
  String? _err;

  /// Fields the customer typed themselves; a size preset never overwrites them
  /// (web QA Pass 7: switching Small -> Medium used to keep Small's numbers).
  final Set<TextEditingController> _edited = {};

  Map<String, _SizePreset> get _presets => widget.twoWheeler ? _kBikePresets : _kSizePresets;

  @override
  void dispose() {
    _nameFocus.dispose();
    for (final c in [_name, _qty, _weight, _value, _l, _w, _h, _handling]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  double get _cftFromDims {
    final l = _num(_l), w = _num(_w), h = _num(_h);
    return l > 0 && w > 0 && h > 0 ? (l * w * h / 28316.85 * 100).round() / 100 : 0;
  }

  void _pickSize(String key) {
    final p = _presets[key]!;
    setState(() {
      _size = key;
      void put(TextEditingController c, double v) {
        if (!(_edited.contains(c) && c.text.trim().isNotEmpty)) c.text = _n(v);
      }

      put(_weight, p.w);
      put(_l, p.l);
      put(_w, p.wd);
      put(_h, p.h);
    });
  }

  Future<void> _pickPhoto() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (src == null) return;
    try {
      final f = await ImagePicker().pickImage(source: src, maxWidth: 1280, imageQuality: 70);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > _kMaxPhotoBytes) {
        setState(() => _err = 'The photo must be under 2 MB. Please choose a smaller one.');
        return;
      }
      final lower = f.path.toLowerCase();
      final mime = lower.endsWith('.png') ? 'image/png' : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      setState(() {
        _photo = f.path;
        _photoData = 'data:$mime;base64,${base64Encode(bytes)}';
        _err = null;
      });
    } catch (_) {
      if (mounted) setState(() => _err = 'Could not open the photo.');
    }
  }

  void _fail(String m) => setState(() => _err = m);

  void _add() {
    final name = _name.text.trim();
    final qty = int.tryParse(_qty.text.trim()) ?? 0;
    var weight = _num(_weight);
    final preset = _size == null ? null : _presets[_size];
    if (name.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length < 2) {
      return _fail('Describe the goods (e.g. clay pots, steel almirah).');
    }
    if (name.length > 120) return _fail('Description can be at most 120 characters.');
    if (qty < 1 || qty > 500) return _fail('Quantity must be between 1 and 500.');
    if (_hazardous) return _fail('We cannot carry hazardous, flammable, explosive or illegal goods.');
    if ((_fragile || _liquid || _perishable) && _packing == null) {
      return _fail('Tell us how these goods are packed; the driver needs it to handle them safely.');
    }
    if (weight <= 0 && preset != null) weight = preset.w;
    if (!(weight > 0 && weight <= 100000)) return _fail('Enter the weight of one unit in kg.');
    final value = _num(_value);
    if (!(value > 0 && value <= 99999999)) return _fail('Enter the declared value of these goods in rupees.');

    var l = _num(_l), w = _num(_w), h = _num(_h);
    final typedDims = [l, w, h].where((d) => d > 0).length;
    if (typedDims != 3) {
      if (preset != null) {
        if (l <= 0) l = preset.l;
        if (w <= 0) w = preset.wd;
        if (h <= 0) h = preset.h;
      } else if (typedDims > 0) {
        return _fail('Enter all three of length, width and height, or leave them blank and pick a size.');
      } else if (!widget.twoWheeler) {
        return _fail('Pick how big one item is (Small, Medium, Large or XL) so the right vehicle can be planned.');
      }
    }
    if ([l, w, h].any((d) => d > 2000)) return _fail('Each dimension must be 2000 cm or less.');
    if (widget.twoWheeler && weight > _kBikeMaxKg) {
      return _fail('This item exceeds the Two-Wheeler weight limit ($_kBikeMaxKg kg). For heavier items, please choose Mini Truck.');
    }

    final dimsTyped = _edited.contains(_l) || _edited.contains(_w) || _edited.contains(_h);
    final cft = dimsTyped || preset == null
        ? (l > 0 && w > 0 && h > 0 ? (l * w * h / 28316.85 * 100).round() / 100 : _cftFromDims)
        : preset.c;
    final category = (_category ?? '').trim();
    final note = _handling.text.trim();

    widget.onAdd(CargoLine(
      quantity: qty,
      customName: name,
      weightKg: weight,
      cft: cft > 0 ? cft : null,
      isFragile: _fragile,
      isLiquid: _liquid,
      isPerishable: _perishable,
      packing: (_fragile || _liquid || _perishable) ? _packing : null,
      declaredValue: value,
      goodsCategoryName: category.isEmpty ? null : (category.length > 60 ? category.substring(0, 60) : category),
      specialHandling: note.isEmpty ? null : (note.length > 200 ? note.substring(0, 200) : note),
      sizeKey: _size,
      photoPath: _photo,
      photoDataUrl: _photoData,
      lengthCm: l > 0 ? l : null,
      widthCm: w > 0 ? w : null,
      heightCm: h > 0 ? h : null,
    ));
    setState(() {
      _name.clear();
      _qty.text = '1';
      _weight.clear();
      _value.clear();
      _l.clear();
      _w.clear();
      _h.clear();
      _handling.clear();
      _size = null;
      _fragile = false;
      _liquid = false;
      _perishable = false;
      _hazardous = false;
      _packing = null;
      _category = null;
      _photo = null;
      _photoData = null;
      _err = null;
      _edited.clear();
    });
  }

  Widget _numField(TextEditingController c, String hint, {bool track = true}) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {
          if (track) _edited.add(c);
        }),
        decoration: _decoration(hint),
      );

  Widget _flag(String label, bool value, ValueChanged<bool> onChanged) => CheckboxListTile(
        value: value,
        onChanged: (v) => setState(() => onChanged(v ?? false)),
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final qty = int.tryParse(_qty.text.trim()) ?? 1;
    final totalW = _num(_weight) * (qty < 1 ? 1 : qty);
    final needsPacking = _fragile || _liquid || _perishable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.swatchECFDF5,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFA7F3D0)),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add what you are sending',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF064E3B))),
              SizedBox(height: 2),
              Text(
                'Tell us what it is and roughly how big it is. You do not need exact measurements; an estimate '
                'is fine and the driver checks at pickup.',
                style: TextStyle(fontSize: 11, color: Color(0xFF065F46), height: 1.35),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _fieldLabel('What are you sending? *'),
        // Quick picks open as a dropdown when the field is focused / typed into.
        RawAutocomplete<String>(
          textEditingController: _name,
          focusNode: _nameFocus,
          optionsBuilder: (TextEditingValue tev) {
            final q = tev.text.trim().toLowerCase();
            final all = widget.twoWheeler ? _kCommonGoodsBike : _kCommonGoodsTruck;
            if (q.isEmpty) return all;
            return all.where((g) => g.toLowerCase().contains(q));
          },
          onSelected: (g) => setState(() => _name.text = g),
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              maxLength: 120,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => onFieldSubmitted(),
              decoration: _decoration(
                widget.twoWheeler ? 'e.g. laptop bag, tiffin box' : 'Tap to choose or type…',
              ).copyWith(
                counterText: '',
                suffixIcon: IconButton(
                  tooltip: 'Suggestions',
                  icon: const Icon(Icons.arrow_drop_down_rounded, color: AppColors.textSecondary),
                  onPressed: () {
                    if (focusNode.hasFocus) {
                      focusNode.unfocus();
                    } else {
                      focusNode.requestFocus();
                    }
                  },
                ),
              ),
            );
          },
          optionsViewBuilder: (context, onSelected, options) {
            final opts = options.toList(growable: false);
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(12),
                color: Colors.white,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: 220,
                    maxWidth: MediaQuery.sizeOf(context).width - 64,
                  ),
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: opts.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final g = opts[i];
                      return ListTile(
                        dense: true,
                        title: Text(g, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        onTap: () => onSelected(g),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        _fieldLabel(widget.twoWheeler ? 'How big is ONE parcel? * (max 20 kg)' : 'How big is ONE item? * (pick the closest)'),
        // Equal-width stacked pills so every size option aligns cleanly.
        Column(
          children: [
            for (final e in _presets.entries)
              Padding(
                padding: EdgeInsets.only(bottom: e.key == _presets.keys.last ? 0 : 6),
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: _size == e.key
                        ? AppColors.navy.withValues(alpha: 0.12)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    child: InkWell(
                      onTap: () => _pickSize(e.key),
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: _size == e.key ? AppColors.navy : AppColors.border,
                            width: _size == e.key ? 1.4 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _size == e.key
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 16,
                              color: _size == e.key ? AppColors.navy : AppColors.textHint,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                e.value.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _size == e.key ? AppColors.navy : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: _decoration('Quantity'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: _numField(_weight, 'Weight of ONE (kg) *')),
        ]),
        if (_num(_weight) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Unit: ${_n(_num(_weight))} kg · Total: ${kgUp(totalW)} kg', style: _hintStyle),
          ),
        if (_num(_weight) >= 50)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'One unit is 50 kg or more: it may need extra helpers. Use the loading-help option on this booking if it is offered.',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.amber800, height: 1.35),
            ),
          ),
        const SizedBox(height: 10),
        _fieldLabel('Roughly what are these goods worth (all units together)? *'),
        TextField(
          controller: _value,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
          onChanged: (_) => setState(() {}),
          decoration: _decoration('Total value in rupees, e.g. 12000').copyWith(prefixText: '₹ '),
        ),
        const SizedBox(height: 8),
        _fieldLabel('Are these goods...'),
        _flag('Fragile / breakable', _fragile, (v) => _fragile = v),
        _flag('A liquid', _liquid, (v) => _liquid = v),
        _flag('Perishable (food, plants, medicines)', _perishable, (v) => _perishable = v),
        _flag('Hazardous, flammable, explosive or illegal', _hazardous, (v) => _hazardous = v),
        if (_hazardous)
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              'We cannot carry hazardous, flammable, explosive or illegal goods.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.error),
            ),
          ),
        if (needsPacking) ...[
          const SizedBox(height: 4),
          _fieldLabel('How are they packed? *'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in _kPacking.entries)
                ChoiceChip(
                  label: Text(e.value, style: const TextStyle(fontSize: 11)),
                  selected: _packing == e.key,
                  onSelected: (_) => setState(() => _packing = e.key),
                  selectedColor: AppColors.navy.withValues(alpha: 0.15),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Needed so the driver can load it safely.', style: _hintStyle),
          ),
        ],
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('More details (optional): photo, exact size, notes',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            children: [
              _fieldLabel('Cargo photo (for driver verification)'),
              if (_photo != null)
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFF6EE7B7)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(File(_photo!), width: 44, height: 44, fit: BoxFit.cover),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('Photo ready',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.emerald700)),
                    ),
                    IconButton(
        tooltip: 'Delete',
                      onPressed: () => setState(() {
                        _photo = null;
                        _photoData = null;
                      }),
                      icon: const Icon(Icons.delete_outline, color: AppColors.swatchE11D48, size: 20),
                    ),
                  ]),
                )
              else
                InkWell(
                  onTap: _pickPhoto,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border, width: 1.2),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.photo_camera_outlined, size: 18, color: AppColors.emerald600),
                        SizedBox(width: 8),
                        Text('Upload or snap photo of item', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              _fieldLabel('I know the exact size (cm). Leave blank to use the size chosen above'),
              Row(children: [
                Expanded(child: _numField(_l, 'Length')),
                const SizedBox(width: 6),
                Expanded(child: _numField(_w, 'Width')),
                const SizedBox(width: 6),
                Expanded(child: _numField(_h, 'Height')),
              ]),
              const SizedBox(height: 10),
              _fieldLabel('Goods type (optional)'),
              DropdownButtonFormField<String>(
                key: ValueKey(_category),
                initialValue: _category,
                isExpanded: true,
                decoration: _decoration('Other / Not listed'),
                items: [
                  const DropdownMenuItem<String>(value: null, child: Text('Other / Not listed')),
                  for (final n in widget.categoryNames) DropdownMenuItem<String>(value: n, child: Text(n)),
                ],
                onChanged: (v) => setState(() => _category = v),
              ),
              const SizedBox(height: 10),
              _fieldLabel('Special handling (optional)'),
              TextField(
                controller: _handling,
                maxLength: 200,
                decoration: _decoration('e.g. keep upright, glass top').copyWith(counterText: ''),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_err!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.error)),
          ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.emerald600,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: _add,
          child: const Text('Add Unlisted Goods', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}
