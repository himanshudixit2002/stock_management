import 'dart:async';
import '../models/company_model.dart';
import '../models/company_plan_model.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../config/business_needs.dart';
import '../config/feature_access.dart';
import '../config/constants.dart';
import '../config/feature_map.dart';
import '../config/home_actions.dart' show HomeActionFeatureGate;
import '../models/platform_config_model.dart';
import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/unit_conversion_rule.dart';
import '../services/company_settings_writer.dart';
import '../services/database_service.dart';
import '../services/place_service.dart';
import '../services/pos_draft_store.dart';
import '../services/stats_cache.dart';
import '../services/unsent_changes.dart';
import '../utils/error_helpers.dart';
import '../utils/main_place.dart';
import '../utils/name_order.dart';
import '../utils/place_names.dart';
import '../utils/same_name.dart';
import '../utils/stock_places.dart';
import '../utils/unit_conversion.dart';
import '../utils/validators.dart';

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
  static const _phoneStore = PosDraftStore();
  String _companyId = '';
  bool _pricingEnabled = true;
  bool _vendorsEnabled = true;
  bool _barcodeEnabled = true;
  Set<String> _hiddenFeatures = const {};
  bool _initialized = false;

  /// The company doc itself, for its plan and lifecycle status. Null until the
  /// first load completes.
  CompanyModel? _company;

  /// Hears when the platform changes something about this company. See
  /// [_watchCompany].
  StreamSubscription<DocumentSnapshot<Object?>>? _companySub;
  DateTime? _changedByPlatformAt;

  /// Hears the shop's settings after the platform changed one. The billing
  /// settings are kept by a provider of their own.
  void Function(Map<String, dynamic> settings)? onChangedByPlatform;

  /// The raw `settings` sub-map from the company doc, kept so other providers
  /// can reuse this read instead of fetching `companies/{id}` again. Null until
  /// the doc has been read successfully.
  Map<String, dynamic>? _rawSettings;
  String? _errorMessage;
  String? _warningMessage;
  List<String> _companies = [];
  List<String> _sizes = [];
  List<String> _locations = [];

  /// `settings.mainPlace`. Empty until somebody said it.
  String _mainPlace = '';
  Set<String> _shelfAnswers = {};
  bool _goodsToWrite = false;
  ({String place, String id, String from})? _comesBack;

  /// Kept on this phone, not with the shop.
  String _phonePlace = '';

  /// When the shop's settings were last read.
  DateTime? _readAt;
  List<StockTransactionModel> Function()? _history;
  Map<String, int> Function()? _goodsByPlace;
  VoidCallback? _onNames;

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

  /// Off as well while "Suppliers" is switched off in super admin. Whatever the shop
  /// itself has chosen is kept, and holds again afterwards.
  bool get vendorsEnabled => _vendorsEnabled && plan.allowsFeature('suppliers');

  /// What the shop itself has chosen.
  bool get vendorsChosen => _vendorsEnabled;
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

  /// What the platform said last about what shops can use.
  Object? _canUse;

  /// [plan] and [vendorsEnabled] go by what is switched off in super admin. Whoever reads
  /// them here has to look again when that changes.
  void platformSaid(PlatformConfig says) {
    final now = (says.freeForAll, says.aiOn, says.offFeatures.join(' '));
    if (now == _canUse) return;
    _canUse = now;
    notifyListeners();
  }

  /// False when the workspace has been suspended or deleted by a platform
  /// admin. Writes are already blocked by companyActive() in firestore.rules;
  /// this is what lets the app say so instead of surfacing permission errors.
  bool get isWorkspaceUsable => _company?.isUsable ?? true;

  CompanyStatus get workspaceStatus => _company?.status ?? CompanyStatus.active;

  String get workspaceStatusNote => _company?.statusNote ?? '';
  String? get warningMessage => _warningMessage;
  List<String> get companies => List.unmodifiable(_companies);
  List<String> get sizes => List.unmodifiable(_sizes);

  /// The shop's places, the main one first and the others by name.
  List<String> get locations => List.unmodifiable(_locations);

  /// Where bills take goods from, and where goods that come in go to, unless
  /// somebody says another place. Empty when the shop has several and nobody
  /// has said which.
  String get mainPlace {
    final places = locations;
    if (places.contains(_mainPlace)) return _mainPlace;
    return places.length == 1 ? places.first : '';
  }

  /// [mainPlace], or the likeliest one. Empty only in a shop that has named no
  /// place and has no goods.
  String get likelyMainPlace {
    final said = mainPlace;
    if (said.isNotEmpty) return said;
    final places = locations;
    if (places.isNotEmpty) {
      return guessMainPlace(places, _history?.call() ?? const []).place;
    }
    var most = '';
    final goods = _goodsByPlace?.call() ?? const <String, int>{};
    for (final MapEntry(key: place, value: pieces) in goods.entries) {
      if (!isShelf(place)) continue;
      if (most.isEmpty || pieces > goods[most]!) most = place;
    }
    return most;
  }

  /// Where this phone stands, when that is not the main place: the helper in the
  /// godown takes stock in there all day.
  String get phonePlace {
    final phone = PlaceNames.now.of(_phonePlace);
    return phone != mainPlace && locations.contains(phone) ? phone : '';
  }

  /// The place every page starts with. Read it through `defaultStockLocation`,
  /// which also knows what to do in a shop without any place.
  String get startPlace => phonePlace.isNotEmpty ? phonePlace : likelyMainPlace;

  /// What a shop that never named its main place goes by: its stock [history],
  /// and in one without any place on its list, how much [goods] lie where.
  /// [onNames] is told when a place got another name.
  void learnPlacesFrom({
    required List<StockTransactionModel> Function() history,
    required Map<String, int> Function() goods,
    VoidCallback? onNames,
  }) {
    _history = history;
    _goodsByPlace = goods;
    _onNames = onNames;
    DatabaseService().mainPlace = () => likelyMainPlace;
  }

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

  String get companyId => _companyId;

  void reset() {
    _stopWatchingCompany();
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
    _mainPlace = '';
    _shelfAnswers = {};
    _goodsToWrite = false;
    _comesBack = null;
    PlaceNames.now = PlaceNames(const {}, const []);
    _phonePlace = '';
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

  /// Listens to the company's own document, for what the people who run the
  /// platform change there: its state, its plan, a setting.
  ///
  /// It was read once, when the app opened. A shop that was stopped at noon went
  /// on typing until the evening, and got an error at every save.
  void _watchCompany() {
    _stopWatchingCompany();
    final companyId = _companyId;
    if (companyId.isEmpty) return;
    _companySub = _companyDoc.snapshots().listen(
      (snap) {
        if (companyId != _companyId || !_initialized) return;
        // What this device knows already, or has only just written itself.
        if (snap.metadata.isFromCache || snap.metadata.hasPendingWrites) return;
        final data = snap.data() as Map<String, dynamic>?;
        if (data != null) _hearFromPlatform(data);
      },
      // Out of the shop, most likely. The session finds that out by itself.
      onError: (Object _) => _stopWatchingCompany(),
    );
  }

  void _stopWatchingCompany() {
    _companySub?.cancel();
    _companySub = null;
  }

  void _hearFromPlatform(Map<String, dynamic> data) {
    final before = _company;
    final after = CompanyModel.fromMap(data, _companyId);
    // Every bill moves a counter on this document. Only what is meant for the
    // whole app is news.
    final isNews =
        before == null ||
        before.status != after.status ||
        before.statusNote != after.statusNote ||
        !_samePlan(before.plan, after.plan);
    _company = after;
    if (isNews) {
      DatabaseService().setPlan(after.plan);
      notifyListeners();
    }
    final changed = data['settingsChangedAt'];
    final at = changed is Timestamp ? changed.toDate() : null;
    if (at != null && at != _changedByPlatformAt) {
      _changedByPlatformAt = at;
      unawaited(
        refresh().then((fresh) {
          if (fresh != null) onChangedByPlatform?.call(fresh);
        }),
      );
    }
  }

  static bool _samePlan(CompanyPlan a, CompanyPlan b) =>
      '${a.toMap()}' == '${b.toMap()}';

  @override
  void dispose() {
    _stopWatchingCompany();
    super.dispose();
  }

  Future<void> initialize(String companyId) async {
    _stopWatchingCompany();
    _companyId = companyId;
    _askedFor.clear();
    PlaceNames.onLearned = _learned;
    _pricingEnabled = true;
    _vendorsEnabled = true;
    _barcodeEnabled = true;
    _hiddenFeatures = const {};
    _companies = [];
    _sizes = [];
    _locations = [];
    _mainPlace = '';
    _shelfAnswers = {};
    _goodsToWrite = false;
    _comesBack = null;
    PlaceNames.now = PlaceNames(const {}, const []);
    _phonePlace = '';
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

    _phonePlace = await _phoneStore.loadLocation(companyId);
    _readAt = DateTime.now();

    try {
      final doc = await _companyDoc.get();
      if (doc.exists) {
        final data = doc.data() as Map<String, dynamic>?;
        // The company doc is already being read here, so pick up its lifecycle
        // status too rather than paying for a second read elsewhere.
        _company = CompanyModel.fromMap(data ?? const {}, doc.id);
        _changedByPlatformAt = switch (data?['settingsChangedAt']) {
          final Timestamp at => at.toDate(),
          _ => null,
        };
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
    _watchCompany();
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
    _setNames(_companiesKey, _toStringList(settings[_companiesKey]));
    _setNames(_sizesKey, _toStringList(settings[_sizesKey]));
    final renamed = !PlaceNames.from(settings).isLike(PlaceNames.now);
    _readPlaces(settings);
    _shelfAnswers = {
      if (settings['shelfAnswers'] case final List<dynamic> said)
        for (final answer in said) '$answer',
    };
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
    if (renamed) _onNames?.call();
  }

  void _readPlaces(Map<String, dynamic> settings) {
    _mainPlace = settings['mainPlace']?.toString().trim() ?? '';
    PlaceNames.now = PlaceNames.from(settings);
    _goodsToWrite = settings['goodsToWrite'] == true;
    _comesBack = switch (settings['placeComesBack']) {
      {
        'place': final String place,
        'id': final String id,
        'from': final String from,
      } =>
        (place: place, id: id, from: from),
      _ => null,
    };
    // Excel used to add the road and the worker here, and then new bills took
    // their goods from there.
    _locations = _placesInOrder(
      _toStringList(settings['locations']).where(isShelf),
    );
  }

  /// A bill or a parcel read on its way that the places are called something else
  /// by now, or that one was closed. Reading the settings once more for that gave
  /// back this phone's own old copy when the internet had just come back, and
  /// the counter went on selling from a closed shop.
  void _learned(String companyId, Map<String, dynamic> settings) {
    if (companyId != _companyId || !_initialized) return;
    _readPlaces(settings);
    _onNames?.call();
    notifyListeners();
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
    _readAt = DateTime.now();
    try {
      final doc = await _companyDoc.get().timeout(const Duration(seconds: 6));
      // What this phone kept is not newer than what it shows.
      if (doc.metadata.isFromCache) return null;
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

  /// The main place first, the others in the order they came. Not by name: with
  /// a new name a house would jump to another spot of the street. Saved in this
  /// order too: an app from before `mainPlace` takes the first one.
  List<String> _placesInOrder(Iterable<String> places, {String? main}) {
    final first = main ?? _mainPlace;
    return [
      if (places.contains(first)) first,
      ...places.where((p) => p != first).toSet(),
    ];
  }

  /// [refresh], when the last time is a while ago. For the app coming back to
  /// the front, and for a page that shows the lists: a place or a company that
  /// was added on another phone was not there until the app was opened anew.
  Future<void> refreshIfOld({
    Duration after = const Duration(minutes: 5),
  }) async {
    // What was changed here and is still on its way is the newer one.
    if (UnsentChanges.instance.value > 0) return;
    final read = _readAt;
    if (read == null || DateTime.now().difference(read) < after) return;
    await refresh();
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
    final parts = FeatureMap.partsOf(featureId);
    hidden ? next.addAll(parts) : next.removeAll(parts);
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
    if (locations.isNotEmpty) {
      _takePlaces(
        _merged(_locations, [
          for (final place in locations)
            if (!isNameOfAway(place)) place,
        ]),
      );
    }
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
        if (locations.isNotEmpty) ...{
          'locations': [..._locations],
          if (_mainPlace.isNotEmpty) 'mainPlace': _mainPlace,
        },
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
    final (locations, mainPlace) = (_locations, _mainPlace);
    final sizes = _sizes;
    final (companies, units) = (_companies, _units);
    final (shopType, setup) = (_shopType, _setup);
    return () {
      _hiddenFeatures = hidden;
      _vendorsEnabled = vendors;
      _barcodeEnabled = barcode;
      _locations = locations;
      _mainPlace = mainPlace;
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

  // --- Makers and sizes: two lists of names ---

  Future<bool> addCompany(String name) => _addName(_companiesKey, name);
  Future<bool> addSize(String name) => _addName(_sizesKey, name);

  Future<bool> removeCompany(String name) => _removeName(_companiesKey, name);
  Future<bool> removeSize(String name) => _removeName(_sizesKey, name);

  /// Renames a maker everywhere: in the list, on the products, in the unit
  /// conversions that name it.
  Future<bool> renameCompany(String oldName, String newName) =>
      _renameName(_companiesKey, oldName, newName);
  Future<bool> renameSize(String oldName, String newName) =>
      _renameName(_sizesKey, oldName, newName);

  /// Puts the names of a file or a video on the list, those that are new.
  Future<bool> addCompaniesFromImport(List<String> names) =>
      _addNames(_companiesKey, names);
  Future<bool> addSizesFromImport(List<String> names) =>
      _addNames(_sizesKey, names);

  static const _companiesKey = 'companies';
  static const _sizesKey = 'sizes';

  List<String> _names(String key) => key == _companiesKey ? _companies : _sizes;

  void _setNames(String key, Iterable<String> names) {
    final sorted = names.toSet().toList()..sort(compareNames);
    key == _companiesKey ? _companies = sorted : _sizes = sorted;
  }

  /// Says that [there] is on a list already, and gives back false.
  bool _isThere(String there) {
    _errorMessage = 'You have "$there" already.';
    notifyListeners();
    return false;
  }

  Future<bool> _addName(String key, String name) async {
    final added = name.trim();
    if (_companyId.isEmpty || added.isEmpty) return false;
    final there = _names(key).where((n) => sameLetters(n, added)).firstOrNull;
    if (there != null) return _isThere(there);
    return _addNames(key, [added]);
  }

  Future<bool> _addNames(String key, List<String> names) async {
    if (_companyId.isEmpty) return false;
    final added = <String>[];
    for (final raw in names) {
      final name = raw.trim();
      if (name.isEmpty) continue;
      if (![..._names(key), ...added].any((n) => sameLetters(n, name))) {
        added.add(name);
      }
    }
    if (added.isEmpty) return true;
    _setNames(key, [..._names(key), ...added]);
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting(key, FieldValue.arrayUnion(added));
      return true;
    } catch (e) {
      _setNames(key, _names(key).where((n) => !added.contains(n)));
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> _removeName(String key, String name) async {
    final actual = _names(key).where((n) => sameLetters(n, name)).firstOrNull;
    if (actual == null) return false;
    _setNames(key, _names(key).where((n) => n != actual));
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting(key, FieldValue.arrayRemove([actual]));
      return true;
    } catch (e) {
      _setNames(key, [..._names(key), actual]);
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> _renameName(String key, String oldName, String newName) async {
    final name = newName.trim();
    if (_companyId.isEmpty || name.isEmpty) return false;
    final before = _names(key);
    final actual = before.where((n) => sameLetters(n, oldName)).firstOrNull;
    if (actual == null) return false;
    if (actual == name) return true;
    // "tata" may become "Tata": only another one is in the way.
    final other = before
        .where((n) => n != actual && sameLetters(n, name))
        .firstOrNull;
    if (other != null) return _isThere(other);
    final isMaker = key == _companiesKey;
    Iterable<String> renamed(Iterable<String> names) =>
        names.map((n) => n == actual ? name : n);
    _setNames(key, renamed(before));
    _errorMessage = null;
    notifyListeners();
    try {
      // One write: arrayRemove then arrayUnion were two round-trips, and a
      // failure between them dropped the name from settings entirely. The unit
      // conversions naming it ride along, or they would stop matching.
      final rules = isMaker
          ? renameBrandInRules(_unitConversions, actual, name)
          : renameSizeInRules(_unitConversions, actual, name);
      final stored = await _changeList(
        key,
        (stored) => renamed(stored).toSet().toList()..sort(compareNames),
        also: {
          if (rules != null)
            'unitConversions': [for (final r in rules) r.toMap()],
        },
      );
      _setNames(key, stored);
      if (rules != null) _unitConversions = rules;
      final field = isMaker ? 'company' : 'size';
      while (true) {
        // No cursor: the documents just written no longer match the filter, so
        // asking again gives the rest. A cursor on a document that has left the
        // result could skip products past the first page.
        final page = await _products
            .where(field, isEqualTo: actual)
            .limit(kFirestoreBatchLimit)
            .get();
        if (page.docs.isEmpty) break;
        final batch = _firestore.batch();
        for (final doc in page.docs) {
          batch.update(doc.reference, {field: name});
        }
        await batch.commit();
        if (page.docs.length < kFirestoreBatchLimit) break;
      }
      return true;
    } catch (e) {
      // The whole list as it was. By its old number, which was another name's
      // after sorting, the next rename lost that one for the whole shop.
      _setNames(key, before);
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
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

  /// Takes [places] as the shop's list. Where nobody has said which one bills
  /// take goods from, that is settled here, while the list is being written: by
  /// what the shop has sold from, else by what the names say.
  ///
  /// A shop that has several and was never asked stays open: a third place says
  /// nothing about it.
  void _takePlaces(List<String> places) {
    if (!asksForMainPlace &&
        places.length > 1 &&
        !places.contains(_mainPlace)) {
      _mainPlace = guessMainPlace(places, _history?.call() ?? const []).place;
    }
    _locations = _placesInOrder(places);
  }

  /// Puts everything about the places back as it was before a save that failed.
  VoidCallback _placesForUndo() {
    final (places, main, phone) = (_locations, _mainPlace, _phonePlace);
    return () {
      _locations = places;
      _mainPlace = main;
      _phonePlace = phone;
    };
  }

  static const _parcels = 'transferOrders';

  Future<bool> addLocation(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final there = _locations.where((p) => sameLetters(p, trimmed)).firstOrNull;
    if (there != null) return _isThere(there);
    if (validateLocationName(trimmed) ?? _isStillWritten(trimmed)
        case final why?) {
      return _refuse(why);
    }
    final undo = _placesForUndo();
    final main = _mainPlace;
    final wasOld = PlaceNames.now.of(trimmed) != trimmed;
    _takePlaces([..._locations, trimmed]);
    notifyListeners();
    try {
      await _settingsWriter.writeAll({
        'locations': FieldValue.arrayUnion([trimmed]),
        if (_mainPlace != main) 'mainPlace': _mainPlace,
      });
      if (wasOld) {
        await PlaceService(
          companyId: _companyId,
          firestore: _firestore,
        ).forgetName(trimmed);
        await refresh();
      }
      if (_mainPlace != main) unawaited(_saveMainPlaceFirst());
      // With a second place there can be parcels between the two.
      if (_locations.length == 2 && _hiddenFeatures.contains(_parcels)) {
        unawaited(setFeatureHidden(_parcels, false));
      }
      return true;
    } catch (e) {
      undo();
      _errorMessage = friendlyError(e, fallback: 'Could not add the place.');
      notifyListeners();
      return false;
    }
  }

  /// Takes a place off the list in which nothing lies. One with goods is closed,
  /// see [closePlace]: off the list alone, they could not be found any more.
  Future<bool> removeLocation(String name) async {
    final actual = _locations
        .where((l) => l.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (actual == null) return false;
    if (((_goodsByPlace?.call() ?? const {})[actual] ?? 0) > 0) {
      return _refuse(
        'Products lie in $actual. Close it in "Your shelves", then they move '
        'to another place.',
      );
    }
    final undo = _placesForUndo();
    final main = _mainPlace;
    _takePlaces([
      for (final place in _locations)
        if (place != actual) place,
    ]);
    notifyListeners();
    try {
      await _settingsWriter.writeAll({
        'locations': FieldValue.arrayRemove([actual]),
        if (_mainPlace != main) 'mainPlace': _mainPlace,
      });
      return true;
    } catch (e) {
      undo();
      _errorMessage = friendlyError(e, fallback: 'Could not remove the place.');
      notifyListeners();
      return false;
    }
  }

  /// Makes [place] the one bills take goods from.
  Future<bool> setMainPlace(String place) async {
    if (_companyId.isEmpty || !_locations.contains(place)) return false;
    final undo = _placesForUndo();
    _mainPlace = place;
    _locations = _placesInOrder(_locations);
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeSetting('mainPlace', place);
      unawaited(_saveMainPlaceFirst());
      return true;
    } catch (e) {
      undo();
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
      notifyListeners();
      return false;
    }
  }

  /// What the shop answered about its shelves, so that nobody is asked again:
  /// `sizes` when its sizes are sizes, and two names that are two things.
  Set<String> get shelfAnswers => _shelfAnswers;

  static String apart(String a, String b) =>
      'apart:${([a.toLowerCase(), b.toLowerCase()]..sort()).join('|')}';

  /// Keeps [answer] for the whole shop. Somebody who may not change its settings
  /// has it for as long as the app is open.
  Future<void> answerShelves(String answer) async {
    if (!_shelfAnswers.contains(answer)) {
      _shelfAnswers = {..._shelfAnswers, answer};
      notifyListeners();
    }
    if (_companyId.isEmpty) return;
    try {
      await _writeSetting('shelfAnswers', FieldValue.arrayUnion([answer]));
    } catch (_) {}
  }

  /// Whether the owner has to be asked where bills take goods from.
  bool get asksForMainPlace => mainPlace.isEmpty && locations.length > 1;

  /// For a shop with several places that was never asked: keeps what its sales
  /// say, when they say it clearly. Left open, one week of big orders from the
  /// godown would turn it round without a word.
  Future<void> settleMainPlace() async {
    if (_companyId.isEmpty || !asksForMainPlace) return;
    final guess = guessMainPlace(_locations, _history?.call() ?? const []);
    if (guess.sure) await setMainPlace(guess.place);
  }

  /// Says where this phone stands. The main place, or none, lets it go with the
  /// shop again.
  Future<void> setPhonePlace(String place) async {
    _phonePlace = place == mainPlace ? '' : place;
    notifyListeners();
    await _phoneStore.saveLocation(_companyId, _phonePlace);
  }

  /// An app from before `mainPlace` takes the first name of the list. Only for
  /// those, so it may fail in silence, and it waits for no answer.
  Future<void> _saveMainPlaceFirst() async {
    try {
      await _changeList('locations', _placesInOrder);
    } catch (_) {}
  }

  /// Changes one of the lists of names from what the shop has now. This phone
  /// read it when the app opened; written back whole, names added on another
  /// phone since then were gone.
  ///
  /// [also] is written with it, or not at all.
  Future<List<String>> _changeList(
    String key,
    List<String> Function(List<String> stored) change, {
    Map<String, Object?> also = const {},
  }) => _firestore.runTransaction((txn) async {
    final doc = await txn.get(_companyDoc);
    final data = doc.data() as Map<String, dynamic>?;
    final settings = data?['settings'];
    final list = change(_toStringList(settings is Map ? settings[key] : null));
    txn.update(_companyDoc, {
      'settings.$key': list,
      for (final MapEntry(:key, :value) in also.entries) 'settings.$key': value,
    });
    return list;
  });

  /// Gives a place another name. It holds everywhere from this moment, see
  /// [PlaceNames]; the goods are written anew by `PlaceWork`.
  Future<bool> renameLocation(
    String oldName,
    String newName, {
    String userId = '',
    String userName = '',
  }) async {
    final said = newName.trim();
    final from = _locations
        .where((place) => sameLetters(place, oldName))
        .firstOrNull;
    if (from == null || said.isEmpty || said == from) return false;
    if (validateLocationName(said) case final why?) return _refuse(why);
    final there = _locations.where((p) => sameLetters(p, said)).firstOrNull;
    if (there != null && there != from) return _isThere(there);
    if (_isStillWritten(said, of: from) case final why?) return _refuse(why);
    return _changePlace(
      (places) => places.rename(from, said, userId: userId, userName: userName),
    );
  }

  /// Closes [place]. All that lies there is in [to] from this moment, piece by
  /// piece, and what still names [place] finds it there.
  Future<bool> closePlace(
    String place,
    String to, {
    int pieces = 0,
    required String userId,
    required String userName,
  }) async {
    if (place == to ||
        !_locations.contains(place) ||
        !_locations.contains(to)) {
      return false;
    }
    return _changePlace(
      (places) => places.close(
        place,
        to,
        pieces: pieces,
        userId: userId,
        userName: userName,
      ),
    );
  }

  /// Opens a closed place again. `PlaceWork` brings its [goods] back.
  Future<bool> openPlaceAgain(
    String place, {
    bool goods = true,
    required String userId,
    required String userName,
  }) => _changePlace(
    (places) => places.openAgain(
      place,
      goods: goods,
      userId: userId,
      userName: userName,
    ),
  );

  /// Places that were closed, the last one first.
  List<ClosedPlace> get closedPlaces =>
      PlaceNames.now.closed.values.toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  /// Whether goods may still have to be written anew under the names of today.
  bool get goodsToWrite => _goodsToWrite;

  /// A place that is open again, and whose goods are not all back yet.
  ({String place, String id, String from})? get placeComesBack => _comesBack;

  /// Why nothing can be called [name] yet: there are goods that still say it, and
  /// mean another place than [of].
  String? _isStillWritten(String name, {String? of}) {
    final now = PlaceNames.now.of(name);
    return now == name || now == of || !_goodsToWrite
        ? null
        : 'Some products still say $name and mean $now. Try again in a minute.';
  }

  Future<bool> _changePlace(
    Future<void> Function(PlaceService places) change,
  ) async {
    if (_companyId.isEmpty) return false;
    _errorMessage = null;
    try {
      await change(PlaceService(companyId: _companyId, firestore: _firestore));
    } catch (e) {
      return _refuse(
        friendlyError(e, fallback: 'Could not change the place. Try again.'),
      );
    }
    final main = _mainPlace;
    await refresh();
    if (_mainPlace != main) unawaited(_saveMainPlaceFirst());
    return true;
  }

  /// Reads the settings anew when goods lie in a place this phone has never heard
  /// of: somebody has given one another name on another phone. Once for each name.
  void lookForNewPlaces() {
    if (!_initialized || _locations.isEmpty) return;
    final strange = [
      for (final place in (_goodsByPlace?.call() ?? const {}).keys)
        if (isShelf(place) && !_locations.contains(place))
          if (_askedFor.add(place)) place,
    ];
    if (strange.isNotEmpty) unawaited(refresh());
  }

  final _askedFor = <String>{};

  bool _refuse(String why) {
    _errorMessage = why;
    notifyListeners();
    return false;
  }

  /// Batch add locations from import. Only adds values not already in Settings.
  Future<bool> addLocationsFromImport(List<String> names) async {
    if (_companyId.isEmpty) return false;
    final existing = _locations.map((l) => l.toLowerCase()).toSet();
    final toAdd = [
      for (final raw in names)
        if (raw.trim() case final name
            when name.isNotEmpty &&
                !isNameOfAway(name) &&
                PlaceNames.now.meant(name) == null &&
                existing.add(name.toLowerCase()))
          name,
    ];
    if (toAdd.isEmpty) return true;
    final undo = _placesForUndo();
    final main = _mainPlace;
    _takePlaces([..._locations, ...toAdd]);
    notifyListeners();
    try {
      await _settingsWriter.writeAll({
        'locations': FieldValue.arrayUnion(toAdd),
        if (_mainPlace != main) 'mainPlace': _mainPlace,
      });
      if (_mainPlace != main) unawaited(_saveMainPlaceFirst());
      return true;
    } catch (e) {
      undo();
      _errorMessage = friendlyError(e, fallback: 'Could not add the places.');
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
        // The app itself used to put goods there, in shops with no such place.
        .where((l) => l != 'Main' || _locations.isEmpty)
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
