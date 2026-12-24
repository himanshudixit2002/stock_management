import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/billing_settings_model.dart';
import '../services/company_settings_writer.dart';
import '../utils/error_helpers.dart';

class BillingSettingsProvider extends ChangeNotifier {
  // Resolved on first use rather than at construction: this provider is built
  // during app startup, and on web Firebase is initialized a frame later. Also
  // lets tests construct it without a Firebase app.
  BillingSettingsProvider({FirebaseFirestore? firestore}) : _given = firestore;

  final FirebaseFirestore? _given;
  late final FirebaseFirestore _firestore =
      _given ?? FirebaseFirestore.instance;
  String _companyId = '';
  BillingSettings _settings = const BillingSettings();
  bool _initialized = false;
  String? _errorMessage;

  /// Follows the counters invoices are actually numbered from. They were read
  /// once at sign-in, so after the first invoice of a session the "next
  /// number" on the new-invoice screen and in Settings kept showing the number
  /// just used.
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sequenceSub;

  BillingSettings get settings => _settings;
  bool get isInitialized => _initialized;
  String? get errorMessage => _errorMessage;
  bool get billingEnabled => _settings.billingEnabled;

  DocumentReference get _companyDoc =>
      _firestore.collection('companies').doc(_companyId);

  void reset() {
    _sequenceSub?.cancel();
    _sequenceSub = null;
    _companyId = '';
    _settings = const BillingSettings();
    _isCounting = false;
    _initialized = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// Merges [fields] into the company doc's nested `settings.billing` map.
  ///
  /// These writes used to be `set({'settings.billing': ...}, merge: true)`,
  /// which Firestore takes as a literal top-level field name rather than a
  /// path — so the currency symbol, invoice prefixes, GST numbers and terms all
  /// appeared to save and were gone on the next load. See
  /// [CompanySettingsWriter].
  Future<void> _writeBilling(Map<String, dynamic> fields) =>
      CompanySettingsWriter(
        _firestore.collection('companies').doc(_companyId),
      ).writeAll(fields, prefix: 'billing');

  /// Loads billing settings for [companyId].
  ///
  /// [companySettings] is the `settings` map from `companies/{companyId}` when
  /// the caller has already read that doc — startup does, via
  /// [SettingsProvider] — so passing it avoids a second read of the same
  /// document. Omit it and this fetches the doc itself.
  Future<void> initialize(
    String companyId, {
    Map<String, dynamic>? companySettings,
  }) async {
    _companyId = companyId;
    _settings = const BillingSettings();
    _isCounting = false;
    _errorMessage = null;
    try {
      Map<String, dynamic>? billing;
      if (companySettings != null) {
        billing = companySettings['billing'] as Map<String, dynamic>?;
      } else {
        final doc = await _companyDoc.get();
        if (doc.exists) {
          final data = doc.data() as Map<String, dynamic>?;
          billing = data?['settings']?['billing'] as Map<String, dynamic>?;
        }
      }
      if (billing != null) {
        _settings = BillingSettings.fromMap(billing);
      }
      final seqRef = _companyDoc.collection('billingSequences').doc('default');
      final seqSnap = await seqRef.get();
      _isCounting = seqSnap.exists;
      _applySequences(seqSnap.data() ?? const {});
      _sequenceSub?.cancel();
      _sequenceSub = seqRef.snapshots().listen((snap) {
        final data = snap.data();
        if (data == null || companyId != _companyId) return;
        _isCounting = true;
        if (_applySequences(data)) notifyListeners();
      }, onError: (_) {});
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not load billing settings.',
      );
    }
    _initialized = true;
    notifyListeners();
  }

  /// Takes [billing] as read again with the shop's other settings. The numbers
  /// come from their counters, which are followed all the time.
  void refresh(Map<String, dynamic>? billing) {
    if (_companyId.isEmpty || !_initialized || billing == null) return;
    final now = _settings.toMap();
    _settings = BillingSettings.fromMap({
      ...billing,
      for (final key in _counters)
        if (_isCounting || !_isBill(key)) key: now[key],
    });
    notifyListeners();
  }

  /// The numbers papers are really given, by the name they have in both places.
  /// Delivery slips, bills before the sale and goods sent back were missing
  /// here: a new number for them was saved, shown, and never used.
  static const _counters = {
    'nextInvoiceNumber',
    'nextPurchaseNumber',
    'nextChallanNumber',
    'nextProformaNumber',
    'nextDebitNoteNumber',
  };

  /// These two go on from the settings while there is no document with counters.
  /// Any other counter that is missing begins at 1, whatever the settings say.
  static bool _isBill(String key) =>
      key == 'nextInvoiceNumber' || key == 'nextPurchaseNumber';

  /// Whether the counters have a document yet. It is made with the first bill,
  /// or here.
  bool _isCounting = false;

  /// The counters to write for [changed]. A document that is only now made gets
  /// the two bill numbers as well: a bill starts at 1 when it finds one without
  /// them.
  Map<String, Object?> _countersFor(
    Map<String, Object?> changed,
    BillingSettings next,
  ) {
    if (!changed.keys.any(_counters.contains)) return const {};
    final now = next.toMap();
    return {
      for (final key in _counters)
        if (changed.containsKey(key) || (!_isCounting && _isBill(key)))
          key: now[key],
    };
  }

  /// Takes the counters from the sequences document; true if any moved.
  bool _applySequences(Map<String, dynamic> data) {
    int read(String key, int otherwise) =>
        (data[key] as num?)?.toInt() ?? otherwise;
    final was = _settings;
    _settings = was.copyWith(
      nextInvoiceNumber: read(
        'nextInvoiceNumber',
        _isCounting ? 1 : was.nextInvoiceNumber,
      ),
      nextPurchaseNumber: read(
        'nextPurchaseNumber',
        _isCounting ? 1 : was.nextPurchaseNumber,
      ),
      nextChallanNumber: read('nextChallanNumber', 1),
      nextProformaNumber: read('nextProformaNumber', 1),
      nextDebitNoteNumber: read('nextDebitNoteNumber', 1),
    );
    final (before, after) = (was.toMap(), _settings.toMap());
    return _counters.any((key) => before[key] != after[key]);
  }

  @override
  void dispose() {
    _sequenceSub?.cancel();
    super.dispose();
  }

  Future<bool> toggleBilling(bool enabled) async {
    if (_companyId.isEmpty) return false;
    final previous = _settings;
    _settings = _settings.copyWith(billingEnabled: enabled);
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeBilling({'billingEnabled': enabled});
      return true;
    } catch (e) {
      _settings = previous;
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not update billing settings.',
      );
      notifyListeners();
      return false;
    }
  }

  /// Whether bills are made here, and whether they carry tax.
  Future<bool> updateSwitches({
    required bool billingEnabled,
    required bool enableTax,
  }) async {
    if (_companyId.isEmpty) return false;
    final previous = _settings;
    if (previous.billingEnabled == billingEnabled &&
        previous.enableTax == enableTax) {
      return true;
    }
    _settings = _settings.copyWith(
      billingEnabled: billingEnabled,
      enableTax: enableTax,
    );
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeBilling({
        'billingEnabled': billingEnabled,
        'enableTax': enableTax,
      });
      return true;
    } catch (e) {
      _settings = previous;
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not update billing settings.',
      );
      notifyListeners();
      return false;
    }
  }

  /// Changes the settings as they are now, and writes only what [edit] changed.
  ///
  /// Saving used to write back everything the page had read when it was opened,
  /// the next bill number with it. A helper who made five bills in the meantime
  /// had their numbers given out a second time.
  Future<bool> change(
    BillingSettings Function(BillingSettings now) edit,
  ) async {
    if (_companyId.isEmpty) return false;
    final previous = _settings;
    final next = edit(previous);
    final was = previous.toMap();
    final changed = {
      for (final e in next.toMap().entries)
        if (!_same(e.value, was[e.key])) e.key: e.value,
    };
    if (changed.isEmpty) return true;
    _settings = next;
    _errorMessage = null;
    notifyListeners();
    try {
      final numbers = _countersFor(changed, next);
      await Future.wait([
        _writeBilling(changed),
        // Bills are numbered from a document of its own. Both are sent at once:
        // with no internet the first would wait, and somebody who closed the
        // app in the meantime would find the old number back.
        if (numbers.isNotEmpty)
          _companyDoc.collection('billingSequences').doc('default').set({
            ...numbers,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true)),
      ]);
      return true;
    } catch (e) {
      // Put back only this change: a bill number may have moved on since.
      _settings = BillingSettings.fromMap({
        ..._settings.toMap(),
        for (final key in changed.keys) key: was[key],
      });
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
      notifyListeners();
      return false;
    }
  }

  /// Nobody has said whether GST is in the buying prices, once more.
  Future<bool> forgetCostChoice() async {
    if (_companyId.isEmpty) return false;
    final previous = _settings;
    if (previous.costIncludesTax == null) return true;
    _settings = BillingSettings.fromMap(
      {...previous.toMap()}..remove('costIncludesTax'),
    );
    _errorMessage = null;
    notifyListeners();
    try {
      await _writeBilling({'costIncludesTax': FieldValue.delete()});
      return true;
    } catch (e) {
      _settings = _settings.copyWith(costIncludesTax: previous.costIncludesTax);
      _errorMessage = friendlyError(e, fallback: 'Could not save. Try again.');
      notifyListeners();
      return false;
    }
  }

  static bool _same(Object? a, Object? b) =>
      a is Map && b is Map ? mapEquals(a, b) : a == b;

  /// Saves [updated], which was made from the settings as they are now.
  Future<bool> updateSettings(BillingSettings updated) =>
      change((_) => updated);
}
