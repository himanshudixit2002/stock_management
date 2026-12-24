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
      if (seqSnap.exists && seqSnap.data() != null) {
        _applySequences(seqSnap.data()!);
      }
      _sequenceSub?.cancel();
      _sequenceSub = seqRef.snapshots().listen((snap) {
        final data = snap.data();
        if (data == null || companyId != _companyId) return;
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

  /// Takes the counters from the sequences document; true if either moved.
  bool _applySequences(Map<String, dynamic> data) {
    final inv =
        (data['nextInvoiceNumber'] as num?)?.toInt() ??
        _settings.nextInvoiceNumber;
    final pur =
        (data['nextPurchaseNumber'] as num?)?.toInt() ??
        _settings.nextPurchaseNumber;
    if (inv == _settings.nextInvoiceNumber &&
        pur == _settings.nextPurchaseNumber) {
      return false;
    }
    _settings = _settings.copyWith(
      nextInvoiceNumber: inv,
      nextPurchaseNumber: pur,
    );
    return true;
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
      await _writeBilling(changed);
      final numbers = {
        for (final key in const ['nextInvoiceNumber', 'nextPurchaseNumber'])
          if (changed.containsKey(key)) key: changed[key],
      };
      if (numbers.isNotEmpty) {
        await _companyDoc.collection('billingSequences').doc('default').set({
          ...numbers,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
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

  static bool _same(Object? a, Object? b) =>
      a is Map && b is Map ? mapEquals(a, b) : a == b;

  /// Saves [updated], which was made from the settings as they are now.
  Future<bool> updateSettings(BillingSettings updated) =>
      change((_) => updated);
}
