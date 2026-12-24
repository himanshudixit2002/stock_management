import 'dart:async';
import '../models/company_model.dart';
import '../models/company_plan_model.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../config/business_needs.dart';
import '../config/feature_access.dart';
import '../config/constants.dart';
import '../config/home_actions.dart' show HomeActionFeatureGate;
import '../models/product_model.dart';
import '../models/unit_conversion_rule.dart';
import '../services/company_settings_writer.dart';
import '../services/database_service.dart';
import '../services/stats_cache.dart';
import '../utils/error_helpers.dart';
import '../utils/unit_conversion.dart';

/// What setup learned about a business, kept as `settings.setup`.
class WorkspaceSetupRecord {
  const WorkspaceSetupRecord({
    required this.businessType,
    required this.label,
    required this.source,
  });

  /// A `kShopTypePresets` id.
  final String businessType;
  final String label;

  /// How it was worked out: `ai`, `words`, `preset` or `records`.
  final String source;

  Map<String, dynamic> toMap() => {'label': label, 'source': source};
}

class SettingsProvider extends ChangeNotifier {
  /// [firestore] is given in tests, which then save for real into a pretend
  /// database.
  SettingsProvider({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final StatsCache _statsCache = StatsCache();
  String _companyId = '';
  bool _pricingEnabled = true;
  bool _vendorsEnabled = true;
  bool _barcodeEnabled = true;
  Set<String> _hiddenFeatures = const {};
  bool _initialized = false;

  /// The company doc itself, for its plan and lifecycle status. Null until the
  /// first load completes.
  CompanyModel? _company;

  /// The raw `settings` sub-map from the company doc, kept so other providers
  /// can reuse this read instead of fetching `companies/{id}` again. Null until
  /// the doc has been read successfully.
  Map<String, dynamic>? _rawSettings;
  String? _errorMessage;
  String? _warningMessage;
  List<String> _companies = [];
  List<String> _sizes = [];
  List<String> _locations = [];

  /// Unit names offered wherever a unit is picked. [kDefaultUnits] until the
  /// workspace edits its own list.
  List<String> _units = List.of(kDefaultUnits);
  List<UnitConversionRule> _unitConversions = [];

  /// The kind of business, one of `kShopTypePresets`. Empty on workspaces
  /// created before the app asked.
  String _shopType = '';

  /// `settings.setup`: written once the owner has said what the business does.
  Map<String, dynamic>? _setup;

  /// `settings.setupGuide.answered`: the setup questions somebody has answered,
  /// by [ShopOption] id. Kept with the shop, so setup goes on from any phone.
  Set<String> _guideAnswered = const {};

  /// `settings.lowStockDefault`: where a new product's low stock limit starts.
  int _lowStockDefault = kDefaultLowStockThreshold;

  bool get pricingEnabled => _pricingEnabled;
  bool get vendorsEnabled => _vendorsEnabled;
  bool get barcodeEnabled => _barcodeEnabled;

  /// Feature ids an admin switched off for the whole workspace. Stored as
  /// `settings.hiddenFeatures`; see [FeatureMap.switchable].
  Set<String> get hiddenFeatures => _hiddenFeatures;
  bool get isInitialized => _initialized;
  String? get errorMessage => _errorMessage;

  CompanyModel? get company => _company;

  /// The raw `settings` map from the company doc, or null if it has not been
  /// read successfully yet. Callers that get null must fetch it themselves.
  Map<String, dynamic>? get rawSettings => _rawSettings;

  /// The plan this workspace is on. Free until proven otherwise, so the UI
  /// never renders a blank badge while the company doc is still loading.
  CompanyPlan get plan => _company?.plan ?? const CompanyPlan();

  /// False when the workspace has been suspended or deleted by a platform
  /// admin. Writes are already blocked by companyActive() in firestore.rules;
  /// this is what lets the app say so instead of surfacing permission errors.
  bool get isWorkspaceUsable => _company?.isUsable ?? true;

  CompanyStatus get workspaceStatus => _company?.status ?? CompanyStatus.active;

  String get workspaceStatusNote => _company?.statusNote ?? '';
  String? get warningMessage => _warningMessage;
  List<String> get companies => List.unmodifiable(_companies);
  List<String> get sizes => List.unmodifiable(_sizes);
  List<String> get locations => List.unmodifiable(_locations);
  List<String> get units => List.unmodifiable(_units);
  List<UnitConversionRule> get unitConversions =>
      List.unmodifiable(_unitConversions);
  String get shopType => _shopType;

  /// Whether the owner has told the app what this business does. Until then
  /// Home cannot tell what matters here, and offers to be set up.
  bool get isSetUp => _setup != null;

  Set<String> get guideAnswered => _guideAnswered;

  /// Where the low stock limit of a new product starts.
  int get lowStockDefault => _lowStockDefault;

  /// What the owner calls this kind of business, or empty.
  String get businessLabel => _setup?['label']?.toString() ?? '';

  DocumentReference get _companyDoc =>
      _firestore.collection('companies').doc(_companyId);

  /// Writes into the nested `settings` map. See [CompanySettingsWriter] for
  /// why this must never be `set({'settings.x': ...}, merge: true)`.
  CompanySettingsWriter get _settingsWriter =>
      CompanySettingsWriter(_firestore.collection('companies').doc(_companyId));

  Future<void> _writeSetting(String key, Object? value) =>
      _settingsWriter.write(key, value);

  CollectionReference<Map<String, dynamic>> get _products =>
      _companyDoc.collection('products');

  CollectionReference<Map<String, dynamic>> get _transactions =>
      _companyDoc.collection('transactions');

  String get companyId => _companyId;

  void reset() {
    _company = null;
    _rawSettings = null;
    _companyId = '';
    _pricingEnabled = true;
    _vendorsEnabled = true;
    _barcodeEnabled = true;
    _hiddenFeatures = const {};
    _initialized = false;
    _errorMessage = null;
    _warningMessage = null;
    _companies = [];
    _sizes = [];
    _locations = [];
    _units = List.of(kDefaultUnits);
    _unitConversions = [];
    _shopType = '';
    _setup = null;
    _guideAnswered = const {};
    _lowStockDefault = kDefaultLowStockThreshold;
    notifyListeners();
  }

  void setWarning(String message) {
    _warningMessage = message;
    notifyListeners();
  }

  void clearWarning() {
    _warningMessage = null;
    notifyListeners();
  }

  Future<void> initialize(String companyId) async {
    _companyId = companyId;
    _pricingEnabled = true;
    _vendorsEnabled = true;
    _barcodeEnabled = true;
    _hiddenFeatures = const {};
    _companies = [];
    _sizes = [];
    _locations = [];
    _units = List.of(kDefaultUnits);
    _unitConversions = [];
    _shopType = '';
    _setup = null;
    _guideAnswered = const {};
    _lowStockDefault = kDefaultLowStockThreshold;
    _errorMessage = null;
    _rawSettings = null;

    // Seed feature toggles from the last-known cache so the Home grid gates
    // features correctly on first paint (no flash of actions that get hidden
    // once Firestore returns). Reconciled below with authoritative values.
    final cachedToggles = await _statsCache.readSettingsToggles(companyId);
    if (cachedToggles != null) {
      _pricingEnabled = cachedToggles.pricingEnabled;
      _vendorsEnabled = cachedToggles.vendorsEnabled;
      _barcodeEnabled = cachedToggles.barcodeEnabled;
      _hiddenFeatures = cachedToggles.hiddenFeatures;
      notifyListeners();
    }

    try {
      final doc = await _companyDoc.get();
      if (doc.exists) {
        final data = doc.data() as Map<String, dynamic>?;
        // The company doc is already being read here, so pick up its lifecycle
        // status too rather than paying for a second read elsewhere.
        _company = CompanyModel.fromMap(data ?? const {}, doc.id);
        // The write path enforces the plan's caps, and this is the only place
        // the plan is read. Without this hand-off DatabaseService would keep
        // the uncapped default and every limit would be decorative.
        DatabaseService().setPlan(_company!.plan);
        // Recover anything the old broken write path stranded in top-level
        // `settings.*` fields before reading, so a workspace that has been
        // saving into the void gets its real values back on this load rather
        // than falling to defaults again.
        final healed = data == null
            ? null
            : await _settingsWriter.healFlatKeys(data);
        // Hand the raw map to [BillingSettingsProvider] so startup reads
        // `companies/{id}` once instead of twice.
        final settings =
            healed ?? data?['settings'] as Map<String, dynamic>? ?? const {};
        _rawSettings = settings;
        if (settings.isNotEmpty) _take(settings);
      }
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not load settings.');
    }
    _initialized = true;
    notifyListeners();

    // Persist authoritative toggles for the next cold start. Fire-and-forget.
    unawaited(
      _statsCache.saveSettingsToggles(
        companyId,
        pricingEnabled: _pricingEnabled,
        vendorsEnabled: _vendorsEnabled,
        barcodeEnabled: _barcodeEnabled,
        hiddenFeatures: _hiddenFeatures,
      ),
    );
  }

  void _take(Map<String, dynamic> settings) {
    _pricingEnabled = settings['pricingEnabled'] != false;
    _vendorsEnabled = settings['vendorsEnabled'] != false;
    _barcodeEnabled = settings['barcodeEnabled'] != false;
    _hiddenFeatures = _toStringList(settings['hiddenFeatures']).toSet();
    _companies = _toStringList(settings['companies']);
    _sizes = _toStringList(settings['sizes']);
    _locations = _toStringList(settings['locations']);
    _units = _unitsFrom(settings['units']);
    _unitConversions = UnitConversionRule.listFromSettings(
      settings['unitConversions'],
    );
    _shopType = settings['shopType']?.toString().trim() ?? '';
    _setup = settings['setup'] is Map
        ? Map<String, dynamic>.from(settings['setup'] as Map)
        : null;
    final guide = settings['setupGuide'];
    _guideAnswered = guide is Map
        ? _toStringList(guide['answered']).toSet()
        : const {};
    final low = settings['lowStockDefault'];
    _lowStockDefault = low is num && low >= 0
        ? low.toInt()
        : kDefaultLowStockThreshold;
  }

  /// Reads the shop's settings again, and gives them back; null when there was
  /// nothing newer to be had.
  ///
  /// They are read once, when the app opens. Setup can be begun on the computer
  /// in the shop and gone on with on a phone: the one left open since morning
  /// would ask everything again, and its first yes would write its old list of
  /// switches over what the other had chosen.
  Future<Map<String, dynamic>?> refresh() async {
    final companyId = _companyId;
    if (companyId.isEmpty || !_initialized) return null;
    try {
      final doc = await _companyDoc.get().timeout(const Duration(seconds: 6));
      final data = doc.data() as Map<String, dynamic>?;
      final settings = data?['settings'];
      if (companyId != _companyId || settings is! Map) return null;
      final fresh = Map<String, dynamic>.from(settings);
      _rawSettings = fresh;
      _take(fresh);
      notifyListeners();
      return fresh;
    } catch (_) {
      // No internet, or a slow one. The copy from the start will do.
      return null;
    }
  }

  static List<String> _toStringList(dynamic value) {
    if (value is List) return value.map((e) => e.toString()).toList();
    return [];
  }

  static List<String> _unitsFrom(dynamic value) {
    final stored = _toStringList(
      value,
    ).where((u) => u.trim().isNotEmpty).toList();
    return stored.isEmpty ? List.of(kDefaultUnits) : stored;
  }

  // --- Toggle helpers ---

  Future<bool> togglePricing(bool enabled) async {
    if (_companyId.isEmpty) {
      _errorMessage = 'Settings did not load. Please open the app again.';
      notifyListeners();
      return false;
    }
    final previous = _pricingEnabled;
    _pricingEnabled = enabled;
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('pricingEnabled', enabled);
      return true;
    } catch (e) {
      _pricingEnabled = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not update settings.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> toggleVendors(bool enabled) async {
    if (_companyId.isEmpty) {
      _errorMessage = 'Settings did not load. Please open the app again.';
      notifyListeners();
      return false;
    }
    final previous = _vendorsEnabled;
    _vendorsEnabled = enabled;
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('vendorsEnabled', enabled);
      return true;
    } catch (e) {
      _vendorsEnabled = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not update settings.');
      notifyListeners();
      return false;
    }
  }

  /// Switches the module [featureId] on or off for everyone in the workspace.
  Future<bool> setFeatureHidden(String featureId, bool hidden) async {
    if (_companyId.isEmpty) {
      _errorMessage = 'Settings did not load. Please open the app again.';
      notifyListeners();
      return false;
    }
    final previous = _hiddenFeatures;
    final next = {..._hiddenFeatures};
    hidden ? next.add(featureId) : next.remove(featureId);
    _hiddenFeatures = next;
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('hiddenFeatures', next.toList()..sort());
      unawaited(
        _statsCache.saveSettingsToggles(
          _companyId,
          pricingEnabled: _pricingEnabled,
          vendorsEnabled: _vendorsEnabled,
          barcodeEnabled: _barcodeEnabled,
          hiddenFeatures: next,
        ),
      );
      return true;
    } catch (e) {
      _hiddenFeatures = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not update modules.');
      notifyListeners();
      return false;
    }
  }

  /// Shows what a business with [needs] uses and hides the rest, for everyone
  /// in the workspace. See [BusinessNeeds].
  ///
  /// Everything goes in one write, so a dropped connection cannot leave the
  /// workspace half changed. The lists are only ever added to, and nothing
  /// already recorded is touched: hiding a feature keeps its records.
  ///
  /// [setup] marks the workspace as set up. [billingOn] is the billing switch,
  /// which lives with the billing settings; see `WorkspaceNeeds`. With
  /// [fromScratch], for a workspace nobody has used yet, features hidden so
  /// far are not treated as anyone's choice.
  Future<bool> applyNeeds(
    Set<String> needs, {
    required bool billingOn,
    bool fromScratch = false,
    WorkspaceSetupRecord? setup,
    List<String> locations = const [],
    List<String> sizes = const [],
    List<String> brands = const [],
    List<String> units = const [],
  }) async {
    if (_companyId.isEmpty) {
      _errorMessage = 'Settings did not load. Please open the app again.';
      notifyListeners();
      return false;
    }
    final undo = _snapshotForUndo();

    bool gateOn(HomeActionFeatureGate gate) =>
        BusinessNeeds.all.any((n) => n.gate == gate && needs.contains(n.id));

    _hiddenFeatures = BusinessNeeds.hiddenFeaturesFor(
      needs,
      current: fromScratch
          ? null
          : FeatureGateState(
              billing: billingOn,
              barcode: _barcodeEnabled,
              vendors: _vendorsEnabled,
              pricing: _pricingEnabled,
              hiddenFeatures: _hiddenFeatures,
            ),
    );
    _vendorsEnabled = gateOn(HomeActionFeatureGate.vendors);
    _barcodeEnabled = gateOn(HomeActionFeatureGate.barcode);
    _locations = _merged(_locations, locations, sorted: true);
    _sizes = _merged(_sizes, sizes, sorted: true);
    _companies = _merged(_companies, brands, sorted: true);
    // A workspace that never edited its units has the app's general list. A
    // pharmacy wants strips and bottles, not dozens and bundles, so the
    // chosen units replace that list; one edited by hand is only added to.
    final hasOwnUnits = _rawSettings?['units'] is List;
    if (units.isNotEmpty) {
      _units = _merged(hasOwnUnits ? _units : const [], [
        ...units,
        kDefaultUnit,
      ]);
    }
    if (setup != null) {
      _shopType = setup.businessType;
      _setup = setup.toMap();
    }
    _errorMessage = null;
    notifyListeners();

    final hidden = _hiddenFeatures.toList()..sort();
    try {
      await _settingsWriter.writeAll({
        'hiddenFeatures': hidden,
        'vendorsEnabled': _vendorsEnabled,
        'barcodeEnabled': _barcodeEnabled,
        if (locations.isNotEmpty) 'locations': [..._locations],
        if (sizes.isNotEmpty) 'sizes': [..._sizes],
        if (brands.isNotEmpty) 'companies': [..._companies],
        if (units.isNotEmpty) 'units': [..._units],
        if (setup != null) ...{
          'shopType': _shopType,
          'setup': {..._setup!, 'completedAt': FieldValue.serverTimestamp()},
        },
      });
      if (units.isNotEmpty) {
        _rawSettings = {...?_rawSettings, 'units': _units};
      }
      unawaited(
        _statsCache.saveSettingsToggles(
          _companyId,
          pricingEnabled: _pricingEnabled,
          vendorsEnabled: _vendorsEnabled,
          barcodeEnabled: _barcodeEnabled,
          hiddenFeatures: _hiddenFeatures,
        ),
      );
      return true;
    } catch (e) {
      undo();
      _errorMessage = friendlyError(e, fallback: 'Could not save the setup.');
      notifyListeners();
      return false;
    }
  }

  /// Remembers that these setup questions are answered.
  ///
  /// The answers themselves are saved where they belong; this is only what has
  /// been asked. So a failure is not shown to anyone: at worst a question
  /// comes up once more.
  Future<void> markGuideAnswered(Iterable<String> ids) async {
    final fresh = ids.toSet().difference(_guideAnswered);
    if (_companyId.isEmpty || fresh.isEmpty) return;
    _guideAnswered = {..._guideAnswered, ...fresh};
    notifyListeners();
    try {
      await _settingsWriter.writeAll({
        'answered': FieldValue.arrayUnion(fresh.toList()),
        'updatedAt': FieldValue.serverTimestamp(),
      }, prefix: 'setupGuide');
    } catch (e) {
      debugPrint('Setup guide: could not remember $fresh: $e');
    }
  }

  /// Opens these questions again: their answer was undone, or something chosen
  /// since has made it half an answer.
  Future<void> forgetGuideAnswered(Iterable<String> ids) async {
    final gone = ids.toSet().intersection(_guideAnswered);
    if (_companyId.isEmpty || gone.isEmpty) return;
    _guideAnswered = _guideAnswered.difference(gone);
    notifyListeners();
    try {
      await _settingsWriter.writeAll({
        'answered': FieldValue.arrayRemove(gone.toList()),
        'updatedAt': FieldValue.serverTimestamp(),
      }, prefix: 'setupGuide');
    } catch (e) {
      debugPrint('Setup guide: could not forget $gone: $e');
    }
  }

  /// Sets where a new product's low stock limit starts. Products that exist
  /// keep theirs.
  Future<bool> setLowStockDefault(int limit) async {
    if (_companyId.isEmpty || limit < 0) return false;
    final previous = _lowStockDefault;
    _lowStockDefault = limit;
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('lowStockDefault', limit);
      return true;
    } catch (e) {
      _lowStockDefault = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
      notifyListeners();
      return false;
    }
  }

  /// Remembers everything [applyNeeds] changes, and returns how to put it back.
  VoidCallback _snapshotForUndo() {
    final hidden = _hiddenFeatures;
    final (vendors, barcode) = (_vendorsEnabled, _barcodeEnabled);
    final (locations, sizes) = (_locations, _sizes);
    final (companies, units) = (_companies, _units);
    final (shopType, setup) = (_shopType, _setup);
    return () {
      _hiddenFeatures = hidden;
      _vendorsEnabled = vendors;
      _barcodeEnabled = barcode;
      _locations = locations;
      _sizes = sizes;
      _companies = companies;
      _units = units;
      _shopType = shopType;
      _setup = setup;
    };
  }

  /// [current] plus whatever in [added] it does not already have.
  static List<String> _merged(
    List<String> current,
    List<String> added, {
    bool sorted = false,
  }) {
    final result = [...current];
    for (final raw in added) {
      final value = raw.trim();
      if (value.isEmpty || result.any((v) => sameLabel(v, value))) continue;
      result.add(value);
    }
    if (sorted) {
      result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return result;
  }

  Future<bool> toggleBarcode(bool enabled) async {
    if (_companyId.isEmpty) {
      _errorMessage = 'Settings did not load. Please open the app again.';
      notifyListeners();
      return false;
    }
    final previous = _barcodeEnabled;
    _barcodeEnabled = enabled;
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('barcodeEnabled', enabled);
      return true;
    } catch (e) {
      _barcodeEnabled = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not update settings.');
      notifyListeners();
      return false;
    }
  }

  // --- Company list CRUD ---

  Future<bool> addCompany(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        _companies.any((c) => c.toLowerCase() == trimmed.toLowerCase())) {
      return false;
    }
    _companies.add(trimmed);
    _companies.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
    try {
      await _writeSetting('companies', FieldValue.arrayUnion([trimmed]));
      return true;
    } catch (e) {
      _companies.remove(trimmed);
      _errorMessage = friendlyError(e, fallback: 'Could not add company.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> removeCompany(String name) async {
    final idx = _companies.indexWhere(
      (c) => c.toLowerCase() == name.toLowerCase(),
    );
    if (idx == -1) return false;
    final actual = _companies[idx];
    _companies.removeAt(idx);
    notifyListeners();
    try {
      await _writeSetting('companies', FieldValue.arrayRemove([actual]));
      return true;
    } catch (e) {
      _companies.add(actual);
      _companies.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not remove company.');
      notifyListeners();
      return false;
    }
  }

  /// Rename a company everywhere: settings, and all products using it.
  Future<bool> renameCompany(String oldName, String newName) async {
    if (_companyId.isEmpty) return false;
    final newTrimmed = newName.trim();
    if (newTrimmed.isEmpty) return false;
    final idx = _companies.indexWhere(
      (c) => c.toLowerCase() == oldName.trim().toLowerCase(),
    );
    if (idx == -1) return false;
    if (_companies.any((c) => c.toLowerCase() == newTrimmed.toLowerCase())) {
      _errorMessage = 'A company with that name already exists.';
      notifyListeners();
      return false;
    }
    final actual = _companies[idx];
    _companies[idx] = newTrimmed;
    _companies.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    _errorMessage = null;
    notifyListeners();
    try {
      // One write: arrayRemove then arrayUnion were two round-trips, and a
      // failure between them dropped the company from settings entirely. The
      // unit conversions naming it ride along, or they would stop matching.
      final rules = renameBrandInRules(_unitConversions, actual, newTrimmed);
      await _settingsWriter.writeAll({
        'companies': List<String>.from(_companies),
        if (rules != null)
          'unitConversions': [for (final r in rules) r.toMap()],
      });
      if (rules != null) _unitConversions = rules;
      var page = await _products
          .where('company', isEqualTo: actual)
          .limit(kFirestoreBatchLimit)
          .get();
      while (page.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in page.docs) {
          batch.update(doc.reference, {'company': newTrimmed});
        }
        await batch.commit();
        if (page.docs.length < kFirestoreBatchLimit) break;
        // No cursor: the documents just written no longer match the filter, so
        // re-running the query returns the remainder. Positioning
        // startAfterDocument on a document that has left the result set is
        // undefined, and it could skip products past the first page.
        page = await _products
            .where('company', isEqualTo: actual)
            .limit(kFirestoreBatchLimit)
            .get();
      }
      return true;
    } catch (e) {
      _companies[idx] = actual;
      _companies.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not rename company.');
      notifyListeners();
      return false;
    }
  }

  /// Batch add companies from import. Only adds values not already in Settings.
  Future<bool> addCompaniesFromImport(List<String> names) async {
    if (_companyId.isEmpty) return false;
    final existing = _companies.map((c) => c.toLowerCase()).toSet();
    final toAdd = names
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty && !existing.contains(n.toLowerCase()))
        .toSet()
        .toList();
    if (toAdd.isEmpty) return true;
    for (final n in toAdd) {
      _companies.add(n);
      existing.add(n.toLowerCase());
    }
    _companies.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
    try {
      await _writeSetting('companies', FieldValue.arrayUnion(toAdd));
      return true;
    } catch (e) {
      for (final n in toAdd) {
        _companies.remove(n);
      }
      _companies.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not add companies.');
      notifyListeners();
      return false;
    }
  }

  // --- Size list CRUD ---

  Future<bool> addSize(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        _sizes.any((s) => s.toLowerCase() == trimmed.toLowerCase())) {
      return false;
    }
    _sizes.add(trimmed);
    _sizes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
    try {
      await _writeSetting('sizes', FieldValue.arrayUnion([trimmed]));
      return true;
    } catch (e) {
      _sizes.remove(trimmed);
      _errorMessage = friendlyError(e, fallback: 'Could not add size.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> removeSize(String name) async {
    final idx = _sizes.indexWhere((s) => s.toLowerCase() == name.toLowerCase());
    if (idx == -1) return false;
    final actual = _sizes[idx];
    _sizes.removeAt(idx);
    notifyListeners();
    try {
      await _writeSetting('sizes', FieldValue.arrayRemove([actual]));
      return true;
    } catch (e) {
      _sizes.add(actual);
      _sizes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not remove size.');
      notifyListeners();
      return false;
    }
  }

  /// Rename a size everywhere: settings, and all products using it.
  Future<bool> renameSize(String oldName, String newName) async {
    if (_companyId.isEmpty) return false;
    final newTrimmed = newName.trim();
    if (newTrimmed.isEmpty) return false;
    final idx = _sizes.indexWhere(
      (s) => s.toLowerCase() == oldName.trim().toLowerCase(),
    );
    if (idx == -1) return false;
    if (_sizes.any((s) => s.toLowerCase() == newTrimmed.toLowerCase())) {
      _errorMessage = 'A size with that name already exists.';
      notifyListeners();
      return false;
    }
    final actual = _sizes[idx];
    _sizes[idx] = newTrimmed;
    _sizes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    _errorMessage = null;
    notifyListeners();
    try {
      // One write, conversions included — see renameCompany.
      final rules = renameSizeInRules(_unitConversions, actual, newTrimmed);
      await _settingsWriter.writeAll({
        'sizes': List<String>.from(_sizes),
        if (rules != null)
          'unitConversions': [for (final r in rules) r.toMap()],
      });
      if (rules != null) _unitConversions = rules;
      var page = await _products
          .where('size', isEqualTo: actual)
          .limit(kFirestoreBatchLimit)
          .get();
      while (page.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in page.docs) {
          batch.update(doc.reference, {'size': newTrimmed});
        }
        await batch.commit();
        if (page.docs.length < kFirestoreBatchLimit) break;
        // No cursor — the updated documents leave the filter, so re-running
        // returns the remainder. See renameCompany.
        page = await _products
            .where('size', isEqualTo: actual)
            .limit(kFirestoreBatchLimit)
            .get();
      }
      return true;
    } catch (e) {
      _sizes[idx] = actual;
      _sizes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not rename size.');
      notifyListeners();
      return false;
    }
  }

  /// Batch add sizes from import. Only adds values not already in Settings.
  Future<bool> addSizesFromImport(List<String> names) async {
    if (_companyId.isEmpty) return false;
    final existing = _sizes.map((s) => s.toLowerCase()).toSet();
    final toAdd = names
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty && !existing.contains(n.toLowerCase()))
        .toSet()
        .toList();
    if (toAdd.isEmpty) return true;
    for (final n in toAdd) {
      _sizes.add(n);
      existing.add(n.toLowerCase());
    }
    _sizes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
    try {
      await _writeSetting('sizes', FieldValue.arrayUnion(toAdd));
      return true;
    } catch (e) {
      for (final n in toAdd) {
        _sizes.remove(n);
      }
      _sizes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not add sizes.');
      notifyListeners();
      return false;
    }
  }

  // --- Unit list CRUD ---

  /// Writes the whole list rather than arrayUnion/arrayRemove: a workspace
  /// that never edited its units has no stored list, and a union with nothing
  /// would store the new unit alone and lose every default.
  Future<bool> _writeUnits(List<String> previous, String fallback) async {
    try {
      await _writeSetting('units', List<String>.from(_units));
      return true;
    } catch (e) {
      _units = previous;
      _errorMessage = friendlyError(e, fallback: fallback);
      notifyListeners();
      return false;
    }
  }

  Future<bool> addUnit(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || _units.any((u) => sameLabel(u, trimmed))) {
      return false;
    }
    final previous = List<String>.from(_units);
    _units = [..._units, trimmed];
    notifyListeners();
    return _writeUnits(previous, 'Could not add unit.');
  }

  /// Takes a unit off the list offered in pickers. Products and conversions
  /// already using it keep it: removing a name from a list relabels nothing.
  Future<bool> removeUnit(String name) async {
    final idx = _units.indexWhere((u) => sameLabel(u, name));
    if (idx == -1) return false;
    final previous = List<String>.from(_units);
    _units = [..._units]..removeAt(idx);
    notifyListeners();
    return _writeUnits(previous, 'Could not remove unit.');
  }

  /// Rename a unit everywhere: the list, the conversions and every product
  /// counted or packed in it.
  ///
  /// A rename says the same thing has a new name ("pcs" → "nos"), so no
  /// quantity moves. Changing what stock is counted in is a conversion, in
  /// Settings › Unit conversions.
  Future<bool> renameUnit(String oldName, String newName) async {
    if (_companyId.isEmpty) return false;
    final newTrimmed = newName.trim();
    if (newTrimmed.isEmpty) return false;
    final idx = _units.indexWhere((u) => sameLabel(u, oldName));
    if (idx == -1) return false;
    if (_units.any((u) => sameLabel(u, newTrimmed))) {
      _errorMessage = 'A unit with that name already exists.';
      notifyListeners();
      return false;
    }
    final actual = _units[idx];
    final previous = List<String>.from(_units);
    _units = [..._units]..[idx] = newTrimmed;
    _errorMessage = null;
    notifyListeners();
    try {
      final rules = renameUnitInRules(_unitConversions, actual, newTrimmed);
      await _settingsWriter.writeAll({
        'units': List<String>.from(_units),
        if (rules != null)
          'unitConversions': [for (final r in rules) r.toMap()],
      });
      if (rules != null) {
        _unitConversions = rules;
        notifyListeners();
      }
      await _renameProductField(
        'baseUnit',
        actual,
        (_) => {'baseUnit': newTrimmed, 'unit': newTrimmed},
      );
      // Older products carry only the legacy `unit`, which baseUnit falls
      // back to when it is missing.
      await _renameProductField(
        'unit',
        actual,
        (data) => {
          'unit': newTrimmed,
          if (data['baseUnit'] == null) 'baseUnit': newTrimmed,
        },
      );
      await _renameProductField(
        'packUnit',
        actual,
        (_) => {'packUnit': newTrimmed},
      );
      return true;
    } catch (e) {
      _units = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not rename unit.');
      notifyListeners();
      return false;
    }
  }

  /// Rewrites every product whose [field] is exactly [from], a page at a time.
  ///
  /// No cursor, for the reason given in [renameCompany]: each update moves the
  /// document out of the filter, so re-running the query returns the rest.
  Future<void> _renameProductField(
    String field,
    String from,
    Map<String, Object?> Function(Map<String, dynamic> data) update,
  ) async {
    Future<QuerySnapshot<Map<String, dynamic>>> nextPage() => _products
        .where(field, isEqualTo: from)
        .limit(kFirestoreBatchLimit)
        .get();

    var page = await nextPage();
    while (page.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in page.docs) {
        batch.update(doc.reference, update(doc.data()));
      }
      await batch.commit();
      if (page.docs.length < kFirestoreBatchLimit) break;
      page = await nextPage();
    }
  }

  // --- Unit conversion rules ---

  /// Re-reads units and conversions from the company document.
  ///
  /// Settings are read once at startup, so another admin's edit since then is
  /// invisible here. Planning product changes against that stale copy would
  /// apply a conversion that no longer exists, so the conversions page calls
  /// this before it plans anything.
  Future<void> reloadUnitSettings() async {
    if (_companyId.isEmpty) return;
    try {
      final doc = await _companyDoc.get();
      final data = doc.data() as Map<String, dynamic>?;
      final settings = data?['settings'] as Map<String, dynamic>? ?? const {};
      _units = _unitsFrom(settings['units']);
      _unitConversions = UnitConversionRule.listFromSettings(
        settings['unitConversions'],
      );
      notifyListeners();
    } catch (_) {
      // Offline or unreadable: keep the copy from startup rather than blank
      // the page.
    }
  }

  /// Adds [rule], or replaces the rule with its id.
  ///
  /// Refuses a rule covering exactly the products another one covers: a
  /// product would then have two answers, and which one won would depend on
  /// list order.
  Future<bool> saveUnitConversion(
    UnitConversionRule rule, {
    required String userId,
    required String userName,
  }) async {
    final duplicate = _unitConversions.any(
      (r) => r.id != rule.id && r.sameScopeAs(rule),
    );
    final problem =
        rule.validationError ??
        (duplicate
            ? 'You already have this conversion for the same products. Change that one.'
            : null);
    if (problem != null) {
      _errorMessage = problem;
      notifyListeners();
      return false;
    }
    final stamped = rule.copyWith(
      updatedAt: DateTime.now(),
      updatedBy: userId,
      updatedByName: userName,
    );
    final previous = _unitConversions;
    final idx = previous.indexWhere((r) => r.id == rule.id);
    final next = List<UnitConversionRule>.from(previous);
    if (idx == -1) {
      next.add(stamped);
    } else {
      next[idx] = stamped;
    }
    return _writeUnitConversions(
      next,
      previous,
      'Could not save the conversion.',
    );
  }

  Future<bool> deleteUnitConversion(String id) async {
    final previous = _unitConversions;
    final next = previous.where((r) => r.id != id).toList();
    if (next.length == previous.length) return false;
    return _writeUnitConversions(
      next,
      previous,
      'Could not delete the conversion.',
    );
  }

  Future<bool> _writeUnitConversions(
    List<UnitConversionRule> next,
    List<UnitConversionRule> previous,
    String fallback,
  ) async {
    _unitConversions = next;
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('unitConversions', [for (final r in next) r.toMap()]);
      return true;
    } catch (e) {
      _unitConversions = previous;
      _errorMessage = friendlyError(e, fallback: fallback);
      notifyListeners();
      return false;
    }
  }

  /// Records the kind of business on `settings.shopType`.
  ///
  /// Optional and merge-written so older company docs without the field keep
  /// loading. Unknown ids are stored as typed so a future preset can land
  /// without a client migration.
  Future<bool> setShopType(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return false;
    final previous = _shopType;
    _shopType = trimmed;
    notifyListeners();
    try {
      await _writeSetting('shopType', trimmed);
      return true;
    } catch (e) {
      _shopType = previous;
      _errorMessage = friendlyError(e, fallback: 'Could not save shop type.');
      notifyListeners();
      return false;
    }
  }

  // --- Location list CRUD ---

  Future<bool> addLocation(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        _locations.any((l) => l.toLowerCase() == trimmed.toLowerCase())) {
      return false;
    }
    _locations.add(trimmed);
    _locations.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
    try {
      await _writeSetting('locations', FieldValue.arrayUnion([trimmed]));
      return true;
    } catch (e) {
      _locations.remove(trimmed);
      _errorMessage = friendlyError(e, fallback: 'Could not add location.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> removeLocation(String name) async {
    final idx = _locations.indexWhere(
      (l) => l.toLowerCase() == name.toLowerCase(),
    );
    if (idx == -1) return false;
    final actual = _locations[idx];
    _locations.removeAt(idx);
    notifyListeners();
    try {
      await _writeSetting('locations', FieldValue.arrayRemove([actual]));
      return true;
    } catch (e) {
      _locations.add(actual);
      _locations.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not remove location.');
      notifyListeners();
      return false;
    }
  }

  /// Rename a location everywhere: settings, all products' locationQuantities, and all transactions.
  Future<bool> renameLocation(String oldName, String newName) async {
    if (_companyId.isEmpty) return false;
    final newTrimmed = newName.trim();
    if (newTrimmed.isEmpty) return false;
    final idx = _locations.indexWhere(
      (l) => l.toLowerCase() == oldName.trim().toLowerCase(),
    );
    if (idx == -1) return false;
    if (_locations.any((l) => l.toLowerCase() == newTrimmed.toLowerCase())) {
      _errorMessage = 'A location with that name already exists.';
      notifyListeners();
      return false;
    }
    final actual = _locations[idx];
    _locations[idx] = newTrimmed;
    _locations.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    _errorMessage = null;
    notifyListeners();
    try {
      // One write, not arrayRemove followed by arrayUnion. Those were two
      // separate round-trips, and a failure between them dropped the location
      // from settings altogether.
      await _writeSetting('locations', List<String>.from(_locations));

      // Products: move both the stock and the reservations at this location.
      //
      // No startAfterDocument cursor here. An updated document no longer
      // carries the old key, so it drops straight out of the filter and the
      // next unpaged query naturally returns the remainder. Paging with a
      // cursor positioned on a document that has left the result set is
      // undefined, and it silently skipped products past the first page.
      await _renameProductLocationKey('locationQuantities', actual, newTrimmed);
      // heldLocationQuantities was never migrated, so every reservation was
      // left pointing at a name that no longer held any stock — which the app's
      // own Data Health scan then reported as critical, and which stopped
      // despatch resolving its holds.
      await _renameProductLocationKey(
        'heldLocationQuantities',
        actual,
        newTrimmed,
      );

      // Stock holds carry their own location field.
      await _renameHoldLocations(actual, newTrimmed);

      // Transactions: exact match only.
      //
      // This used to select on `loc.contains(actual)` and rewrite with
      // `replaceAll`, so renaming "A" to "Zone-1" turned "Warehouse A" into
      // "Warehouse Zone-1" and "AISLE-3" into "Zone-1ISLE-3" — corrupting the
      // history of locations the user never touched. renameCompany had always
      // done this correctly with an equality filter.
      var txnPage = await _transactions
          .where('location', isEqualTo: actual)
          .limit(kFirestoreBatchLimit)
          .get();
      while (txnPage.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in txnPage.docs) {
          batch.update(doc.reference, {'location': newTrimmed});
        }
        await batch.commit();
        if (txnPage.docs.length < kFirestoreBatchLimit) break;
        txnPage = await _transactions
            .where('location', isEqualTo: actual)
            .limit(kFirestoreBatchLimit)
            .get();
      }
      return true;
    } catch (e) {
      _locations[idx] = actual;
      _locations.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not rename location.');
      notifyListeners();
      return false;
    }
  }

  /// Moves a key inside one of the products' location maps.
  ///
  /// [path] addresses the specific key (`locationQuantities.<old>` or
  /// `heldLocationQuantities.<old>`) so only products that actually use it are
  /// read. The whole map is rewritten rather than using a dotted shorthand,
  /// because a location name containing a dot would otherwise be taken as a
  /// field path and write a nested map that reads back as zero.
  Future<void> _renameProductLocationKey(
    String field,
    String from,
    String to,
  ) async {
    final path = FieldPath([field, from]);
    var page = await _products
        .where(path, isNotEqualTo: null)
        .limit(kFirestoreBatchLimit)
        .get();
    while (page.docs.isNotEmpty) {
      final batch = _firestore.batch();
      var writes = 0;
      for (final doc in page.docs) {
        final raw = doc.data()[field];
        final map = Map<String, dynamic>.from(raw is Map ? raw : {});
        final qty = map.remove(from);
        if (qty == null) continue;
        final qtyInt = qty is int ? qty : (qty as num).toInt();
        final existing = map[to];
        final existingInt = existing == null
            ? 0
            : (existing is int ? existing : (existing as num).toInt());
        map[to] = existingInt + qtyInt;
        batch.update(doc.reference, {field: map});
        writes++;
      }
      if (writes > 0) await batch.commit();
      if (page.docs.length < kFirestoreBatchLimit) break;
      // Re-query without a cursor: the documents just written no longer match
      // the filter, so the next page is the remainder.
      page = await _products
          .where(path, isNotEqualTo: null)
          .limit(kFirestoreBatchLimit)
          .get();
    }
  }

  /// Repoints stock holds recorded against [from].
  ///
  /// Holds keep their own `location`, and it was never migrated — so after a
  /// rename every reservation referred to a place that no longer had any stock.
  Future<void> _renameHoldLocations(String from, String to) async {
    final holds = _companyDoc.collection('stockHolds');
    var page = await holds
        .where('location', isEqualTo: from)
        .limit(kFirestoreBatchLimit)
        .get();
    while (page.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in page.docs) {
        batch.update(doc.reference, {'location': to});
      }
      await batch.commit();
      if (page.docs.length < kFirestoreBatchLimit) break;
      page = await holds
          .where('location', isEqualTo: from)
          .limit(kFirestoreBatchLimit)
          .get();
    }
  }

  /// Batch add locations from import. Only adds values not already in Settings.
  Future<bool> addLocationsFromImport(List<String> names) async {
    if (_companyId.isEmpty) return false;
    final existing = _locations.map((l) => l.toLowerCase()).toSet();
    final toAdd = names
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty && !existing.contains(n.toLowerCase()))
        .toSet()
        .toList();
    if (toAdd.isEmpty) return true;
    for (final n in toAdd) {
      _locations.add(n);
      existing.add(n.toLowerCase());
    }
    _locations.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
    try {
      await _writeSetting('locations', FieldValue.arrayUnion(toAdd));
      return true;
    } catch (e) {
      for (final n in toAdd) {
        _locations.remove(n);
      }
      _locations.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _errorMessage = friendlyError(e, fallback: 'Could not add locations.');
      notifyListeners();
      return false;
    }
  }

  /// Sync companies, locations, sizes from an existing product list into Settings.
  /// Use for backfilling after imports done before sync was implemented.
  Future<bool> syncFromProductList(List<ProductModel> products) async {
    final companies = products
        .map((p) => p.company)
        .where((c) => c.trim().isNotEmpty)
        .toSet()
        .toList();
    final locations = products
        .expand((p) => p.locationQuantities.keys)
        .where((l) => l.trim().isNotEmpty)
        .toSet()
        .toList();
    final sizes = products
        .map((p) => p.size)
        .where((s) => s.trim().isNotEmpty)
        .toSet()
        .toList();
    if (companies.isNotEmpty) await addCompaniesFromImport(companies);
    if (locations.isNotEmpty) await addLocationsFromImport(locations);
    if (sizes.isNotEmpty) await addSizesFromImport(sizes);
    return true;
  }
}
