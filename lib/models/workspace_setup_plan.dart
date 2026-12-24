import '../config/business_needs.dart';
import '../config/shop_type_presets.dart';
import '../utils/gst_helpers.dart';

/// Where a proposed setup came from, so the review can say so honestly.
enum SetupSource {
  /// The assistant read the owner's description.
  ai,

  /// Worked out on the device from the words used, when the assistant could
  /// not be reached.
  words,

  /// The owner picked a business type, or skipped describing it.
  preset,

  /// Worked out from what the workspace already contains.
  records,
}

/// Business details the owner mentioned. Empty means "not said", never "none".
class SetupDetails {
  const SetupDetails({
    this.businessName = '',
    this.ownerName = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.state = '',
    this.gstin = '',
    this.upiId = '',
  });

  final String businessName;
  final String ownerName;
  final String phone;
  final String email;
  final String address;
  final String state;
  final String gstin;
  final String upiId;

  factory SetupDetails.fromJson(Map<String, dynamic> json) {
    final gstin = _text(json['gstin']).toUpperCase();
    final validGstin = gstin.isNotEmpty && GstHelpers.isValidGstin(gstin);
    return SetupDetails(
      businessName: _text(json['business_name']),
      ownerName: _text(json['owner_name']),
      phone: _text(json['phone']),
      email: _text(json['email']),
      address: _text(json['address']),
      state: _text(json['state']),
      gstin: validGstin ? gstin : '',
      upiId: _text(json['upi_id']),
    ).withStateFromGstin();
  }

  /// The state is the first two digits of a GSTIN, so nobody has to type it.
  SetupDetails withStateFromGstin() {
    if (state.isNotEmpty || gstin.isEmpty) return this;
    final name = GstHelpers.stateCodes[GstHelpers.stateCodeOf(gstin)];
    return name == null ? this : copyWith(state: name);
  }

  SetupDetails copyWith({
    String? businessName,
    String? ownerName,
    String? phone,
    String? email,
    String? address,
    String? state,
    String? gstin,
    String? upiId,
  }) => SetupDetails(
    businessName: businessName ?? this.businessName,
    ownerName: ownerName ?? this.ownerName,
    phone: phone ?? this.phone,
    email: email ?? this.email,
    address: address ?? this.address,
    state: state ?? this.state,
    gstin: gstin ?? this.gstin,
    upiId: upiId ?? this.upiId,
  );
}

/// A product the owner named. Price and stock are null unless they said them.
class SetupItem {
  const SetupItem({
    required this.name,
    this.category = '',
    this.unit = '',
    this.price,
    this.cost,
    this.quantity,
  });

  final String name;
  final String category;
  final String unit;
  final double? price;
  final double? cost;
  final int? quantity;

  static SetupItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = _text(json['name']);
    if (name.isEmpty) return null;
    return SetupItem(
      name: name,
      category: _text(json['category']),
      unit: _text(json['unit']),
      price: _positive(json['price']),
      cost: _positive(json['cost']),
      quantity: _positive(json['quantity'])?.toInt(),
    );
  }
}

/// A proposed setup, before anything is saved.
///
/// Immutable: every change the owner makes while reviewing returns a new plan,
/// and [needs] always includes whatever its members rely on.
class WorkspaceSetupPlan {
  const WorkspaceSetupPlan._({
    required this.source,
    required this.preset,
    required this.label,
    required this.summary,
    required this.details,
    required this.taxRate,
    required this.needs,
    required this.ask,
    required this.categories,
    required this.units,
    required this.sizes,
    required this.locations,
    required this.brands,
    required this.items,
    this.settings = const {},
  });

  final SetupSource source;
  final ShopTypePreset preset;

  /// What this business is called: "Medical store".
  final String label;

  /// One sentence about the business, or empty.
  final String summary;
  final SetupDetails details;

  /// Default GST percentage, only when the owner stated one.
  final double? taxRate;

  /// [BusinessNeeds] ids that will be switched on.
  final Set<String> needs;

  /// Needs worth a yes/no question before finishing.
  final List<String> ask;

  final List<String> categories;
  final List<String> units;
  final List<String> sizes;
  final List<String> locations;
  final List<String> brands;
  final List<SetupItem> items;

  /// Anything else they said that is a setting, by `ShopOption` id: "they get
  /// 15 days to pay" is `sell.creditDays: 15`. Checked before it is shown.
  final Map<String, Object> settings;

  static final ShopTypePreset _fallback = shopTypePresetById('other')!;

  /// The starting point for a kind of business, with nothing said about it.
  factory WorkspaceSetupPlan.fromPreset(
    ShopTypePreset preset, {
    SetupSource source = SetupSource.preset,
    SetupDetails details = const SetupDetails(),
    Set<String>? needs,
    List<String>? ask,
    List<String> locations = const [],
  }) {
    final on = BusinessNeeds.withRequirements(needs ?? preset.needs);
    return WorkspaceSetupPlan._(
      source: source,
      preset: preset,
      label: preset.label,
      summary: '',
      details: details,
      taxRate: null,
      needs: on,
      ask: _askable(ask ?? preset.ask, on),
      categories: preset.categories,
      units: preset.units,
      sizes: preset.sizes,
      locations: locations.isEmpty ? [preset.defaultLocation] : locations,
      brands: const [],
      items: const [],
    );
  }

  /// Reads the assistant's reply. Anything it left out is filled from the
  /// business type, so a short answer still gives a complete setup.
  factory WorkspaceSetupPlan.fromAi(Map<String, dynamic> json) {
    final preset =
        shopTypePresetById(json['business_type']?.toString()) ?? _fallback;
    final said = _strings(json['needs']);
    final on = BusinessNeeds.withRequirements(
      said.isEmpty ? preset.needs : said,
    );
    List<String> list(String key, List<String> otherwise) {
      final values = _strings(json[key]);
      return values.isEmpty ? otherwise : values;
    }

    final label = _text(json['business_label']);
    final details = json['details'];
    final items = json['items'];
    return WorkspaceSetupPlan._(
      source: SetupSource.ai,
      preset: preset,
      label: label.isEmpty ? preset.label : label,
      summary: _text(json['summary']),
      details: details is Map
          ? SetupDetails.fromJson(Map<String, dynamic>.from(details))
          : const SetupDetails(),
      taxRate: _positive(json['tax_rate']),
      needs: on,
      ask: _askable(_strings(json['unsure']), on),
      categories: list('categories', preset.categories),
      units: list('units', preset.units),
      sizes: _strings(json['sizes']),
      locations: list('locations', [preset.defaultLocation]),
      brands: _strings(json['brands']),
      items: [
        if (items is List)
          for (final item in items) ?SetupItem.fromJson(item),
      ],
      settings: {
        if (json['settings'] case final List settings)
          for (final entry in settings)
            if (entry is Map && entry['value'] is Object)
              '${entry['id']}': entry['value'] as Object,
      },
    );
  }

  WorkspaceSetupPlan copyWith({
    SetupSource? source,
    String? label,
    SetupDetails? details,
    Set<String>? needs,
    List<String>? ask,
    List<String>? categories,
    List<String>? units,
    List<String>? sizes,
    List<String>? locations,
    List<String>? brands,
    List<SetupItem>? items,
    Map<String, Object>? settings,
  }) => WorkspaceSetupPlan._(
    source: source ?? this.source,
    preset: preset,
    label: label ?? this.label,
    summary: summary,
    details: details ?? this.details,
    taxRate: taxRate,
    needs: needs ?? this.needs,
    ask: ask ?? this.ask,
    categories: categories ?? this.categories,
    units: units ?? this.units,
    sizes: sizes ?? this.sizes,
    locations: locations ?? this.locations,
    brands: brands ?? this.brands,
    items: items ?? this.items,
    settings: settings ?? this.settings,
  );

  /// Not part of [copyWith], where null would mean "leave it" and an owner
  /// who emptied the field could never clear it.
  WorkspaceSetupPlan withTaxRate(double? rate) => WorkspaceSetupPlan._(
    source: source,
    preset: preset,
    label: label,
    summary: summary,
    details: details,
    taxRate: rate,
    needs: needs,
    ask: ask,
    categories: categories,
    units: units,
    sizes: sizes,
    locations: locations,
    brands: brands,
    items: items,
    settings: settings,
  );

  /// This plan with one need switched on or off, along with whatever depends
  /// on it, and no longer asked about.
  WorkspaceSetupPlan withNeed(String id, bool on) {
    final next = on
        ? BusinessNeeds.withRequirements({...needs, id})
        : BusinessNeeds.without(needs, id);
    return copyWith(
      needs: next,
      ask: [
        for (final asked in ask)
          if (asked != id && !next.contains(asked)) asked,
      ],
    );
  }

  /// This plan for a workspace that already has its own lists.
  ///
  /// Suggested categories and units are for an empty app. Added to one in use
  /// they would only be clutter among the names its staff already know.
  WorkspaceSetupPlan withoutStarterLists() => copyWith(
    categories: const [],
    units: const [],
    sizes: const [],
    locations: const [],
  );

  /// This fresh answer with the owner's own changes carried over.
  ///
  /// [proposed] is the answer they were reviewing and [edited] what they had
  /// made of it. What they removed stays removed and what they added stays,
  /// but anything this answer newly learned wins: they have just said it.
  WorkspaceSetupPlan carryingEdits({
    required WorkspaceSetupPlan proposed,
    required WorkspaceSetupPlan edited,
  }) {
    List<T> carry<T>(
      List<T> Function(WorkspaceSetupPlan p) of,
      Object Function(T) key,
    ) {
      final before = {for (final v in of(proposed)) key(v)};
      final after = {for (final v in of(edited)) key(v)};
      final removed = before.difference(after);
      final fresh = [
        for (final v in of(this))
          if (!removed.contains(key(v))) v,
      ];
      final have = {for (final v in fresh) key(v)};
      return [
        ...fresh,
        for (final v in of(edited))
          if (!before.contains(key(v)) && have.add(key(v))) v,
      ];
    }

    List<String> labels(List<String> Function(WorkspaceSetupPlan p) of) =>
        carry(of, (v) => v.toLowerCase());
    String detail(String Function(SetupDetails d) of) {
      final fresh = of(details);
      return fresh.isNotEmpty && fresh != of(proposed.details)
          ? fresh
          : of(edited.details);
    }

    var needs = BusinessNeeds.withRequirements(
      carry((p) => p.needs.toList(), (v) => v),
    );
    // A need switched off takes whatever relies on it along.
    for (final id in proposed.needs.difference(edited.needs)) {
      needs = BusinessNeeds.without(needs, id);
    }
    final answered = proposed.ask.toSet().difference(edited.ask.toSet());
    return copyWith(
      details: SetupDetails(
        businessName: detail((d) => d.businessName),
        ownerName: detail((d) => d.ownerName),
        phone: detail((d) => d.phone),
        email: detail((d) => d.email),
        address: detail((d) => d.address),
        state: detail((d) => d.state),
        gstin: detail((d) => d.gstin),
        upiId: detail((d) => d.upiId),
      ),
      needs: needs,
      ask: [
        for (final id in ask)
          if (!answered.contains(id) && !needs.contains(id)) id,
      ],
      categories: labels((p) => p.categories),
      units: labels((p) => p.units),
      sizes: labels((p) => p.sizes),
      locations: labels((p) => p.locations),
      brands: labels((p) => p.brands),
      items: carry((p) => p.items, (item) => item.name.toLowerCase()),
      settings: {
        ...edited.settings,
        for (final MapEntry(:key, :value) in settings.entries)
          // Taken out by hand, and not said again in another way.
          if (edited.settings.containsKey(key) ||
              proposed.settings[key] != value)
            key: value,
      },
    ).withTaxRate(taxRate == proposed.taxRate ? edited.taxRate : taxRate);
  }

  static List<String> _askable(Iterable<String> ids, Set<String> on) => [
    for (final id in ids)
      if (BusinessNeeds.byId(id) != null && !on.contains(id)) id,
  ];
}

String _text(Object? value) =>
    value is String || value is num ? value.toString().trim() : '';

double? _positive(Object? value) =>
    value is num && value >= 0 ? value.toDouble() : null;

List<String> _strings(Object? value) {
  if (value is! List) return const [];
  final seen = <String>{};
  return [
    for (final entry in value)
      if (_text(entry) case final text
          when text.isNotEmpty && seen.add(text.toLowerCase()))
        text,
  ];
}
