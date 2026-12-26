import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/routes.dart';
import '../models/product_model.dart';
import '../models/vendor_model.dart';

/// A product, a customer, a supplier or a bill, by its id.
enum OpenedKind { product, customer, supplier, bill }

typedef OpenedRecord = ({OpenedKind kind, String id});

/// Remembers the last records that were opened on this device, for the search page:
/// most of the time somebody wants back to what they just had.
///
/// Only ids are kept, for each workspace by itself. Whoever looks at the list sees
/// what they may see, with the names and numbers of now.
class LastOpened {
  LastOpened._();
  static final LastOpened instance = LastOpened._();

  static const int _most = 12;

  String _companyId = '';
  List<OpenedRecord> _records = const [];

  /// The newest first.
  List<OpenedRecord> get records => _records;

  static String _key(String companyId) => 'lastOpened_v1_$companyId';

  Future<void> load(String companyId) async {
    _companyId = companyId;
    _records = const [];
    if (companyId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (companyId != _companyId) return;
    final stored = [
      for (final line in prefs.getStringList(_key(companyId)) ?? const [])
        ?_read(line),
    ];
    // What was opened while this was read stays in front.
    _records = _joined(_records, stored);
  }

  static OpenedRecord? _read(String line) {
    final at = line.indexOf(' ');
    if (at < 0) return null;
    final kind = OpenedKind.values.asNameMap()[line.substring(0, at)];
    final id = line.substring(at + 1);
    return kind == null || id.isEmpty ? null : (kind: kind, id: id);
  }

  static List<OpenedRecord> _joined(
    Iterable<OpenedRecord> first,
    Iterable<OpenedRecord> then,
  ) => {...first, ...then}.take(_most).toList();

  /// While [open] opens a page that nobody asked for, it is not remembered.
  T unasked<T>(T Function() open) {
    _isQuiet = true;
    try {
      return open();
    } finally {
      _isQuiet = false;
    }
  }

  bool _isQuiet = false;

  /// Told of every page that opens, alone or beside its list.
  void opened(String? route, Object? arguments) {
    if (_companyId.isEmpty || _isQuiet) return;
    final record = switch ((route, arguments)) {
      (AppRoutes.productDetail, final ProductModel product) => (
        kind: OpenedKind.product,
        id: product.id,
      ),
      (AppRoutes.customerDetail, final String id) => (
        kind: OpenedKind.customer,
        id: id,
      ),
      (AppRoutes.vendorDetail, final VendorModel vendor) => (
        kind: OpenedKind.supplier,
        id: vendor.id,
      ),
      (AppRoutes.invoiceDetail, final String id) => (
        kind: OpenedKind.bill,
        id: id,
      ),
      _ => null,
    };
    if (record == null || record.id.isEmpty) return;
    if (_records.firstOrNull == record) return;
    _records = _joined([record], _records);
    unawaited(
      _save(_companyId, [for (final r in _records) '${r.kind.name} ${r.id}']),
    );
  }

  static Future<void> _save(String companyId, List<String> lines) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(companyId), lines);
  }
}
