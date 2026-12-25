import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/parse_helpers.dart';

/// The rows of numbers of a shop: bills, supplier bills, notes and slips.
///
/// A number is taken inside the transaction that writes its paper, after
/// everything that can say no. It used to be taken first, in a step of its own:
/// each try that was refused left a hole, and a row with holes has to be explained
/// at a GST check.
class BillNumbers {
  BillNumbers._(this._ref, this._stored, this._older);

  final DocumentReference<Map<String, dynamic>> _ref;

  /// The counters as they are, or null in a shop that has none yet.
  final Map<String, dynamic>? _stored;

  /// Two of them go on from the settings in a shop from before the counters had
  /// a document of their own.
  final Map<String, dynamic> _older;

  /// Reads the counters again. Call it with the other reads. [company] is the
  /// shop's own record, for whoever has read it already.
  static Future<BillNumbers> read(
    Transaction txn,
    DocumentReference<Map<String, dynamic>> shop, {
    Map<String, dynamic>? company,
  }) async {
    final ref = shop.collection('billingSequences').doc('default');
    final stored = (await txn.get(ref)).data();
    final settings = stored != null
        ? null
        : (company ?? (await txn.get(shop)).data())?['settings'];
    return BillNumbers._(ref, stored, safeMap(safeMap(settings)['billing']));
  }

  static String _counterOf(InvoiceType kind) => switch (kind) {
    InvoiceType.sales => 'nextInvoiceNumber',
    InvoiceType.purchase => 'nextPurchaseNumber',
    InvoiceType.creditNote => 'nextCreditNoteNumber',
    InvoiceType.deliveryChallan => 'nextChallanNumber',
    InvoiceType.proforma => 'nextProformaNumber',
    InvoiceType.debitNote => 'nextDebitNoteNumber',
  };

  /// What stands before the number of a note. The same notes were numbered INV-CN
  /// on one page and CN on two others, out of one row, so both had holes.
  static const String creditNotePrefix = 'CN';
  static const String debitNotePrefix = 'DN';

  /// The next number of [kind], and moves its counter on. Once in a transaction.
  String take(Transaction txn, InvoiceType kind, {required String prefix}) {
    final counter = _counterOf(kind);
    final source = _stored ?? _older;
    // A new document without these two would begin them at 1 again.
    final bills = {
      for (final key in const ['nextInvoiceNumber', 'nextPurchaseNumber'])
        key: safeInt(source[key], 1),
    };
    final next = bills[counter] ?? safeInt(_stored?[counter], 1);
    final data = {
      ...bills,
      counter: next + 1,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (_stored == null) {
      txn.set(_ref, data);
    } else {
      txn.update(_ref, data);
    }
    return BillingSettings.documentNumber(prefix, next);
  }
}
