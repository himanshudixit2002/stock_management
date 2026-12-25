import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// Where cash went that left the drawer without a bill, or `change` that was put
/// in. What the shop spent is an expense and no such note.
enum DrawerMoveKind { home, bank, supplier, change }

/// A note about cash: taken home, brought to the bank, given to a supplier, or
/// change put into the drawer.
///
/// It is kept beside the shifts and not in one of them, because most shops have
/// no shifts, and because a note must be written without internet too.
class DrawerMove {
  const DrawerMove({
    required this.id,
    required this.kind,
    required this.amount,
    required this.at,
    this.note = '',
    this.supplierId = '',
    this.supplierName = '',
    this.by = '',
    this.byName = '',
    this.counter = '',
  });

  /// The id tells such a note from a shift and from the closing of a day, which
  /// are in the same collection. The rules go by it.
  static const String idPrefix = 'cash_';

  /// What somebody at the counter may write without a right to the shifts. The
  /// rules have the same number.
  static const double mostForHelpers = 2000;

  final String id;
  final DrawerMoveKind kind;

  /// Less than 0 went out of the drawer, more came in.
  final double amount;
  final DateTime at;
  final String note;
  final String supplierId;
  final String supplierName;
  final String by;
  final String byName;

  /// The shift that was open at this counter, when there was one.
  final String counter;

  /// Null for what a later version may write and this one cannot read: better a
  /// line less than money in the wrong place.
  static DrawerMove? fromMap(Map<String, dynamic> map, String id) {
    final kind = DrawerMoveKind.values.asNameMap()[safeString(map['kind'])];
    if (kind == null || map['cashAt'] == null) return null;
    return DrawerMove(
      id: id,
      kind: kind,
      amount: safeDouble(map['amount']),
      at: safeTimestamp(map['cashAt']),
      note: safeString(map['note']),
      supplierId: safeString(map['supplierId']),
      supplierName: safeString(map['supplierName']),
      by: safeString(map['by']),
      byName: safeString(map['byName']),
      counter: safeString(map['counter']),
    );
  }

  Map<String, dynamic> toMap() => {
    'docType': 'cash',
    'kind': kind.name,
    'amount': amount,
    'cashAt': Timestamp.fromDate(at),
    if (note.isNotEmpty) 'note': note,
    if (supplierId.isNotEmpty) 'supplierId': supplierId,
    if (supplierName.isNotEmpty) 'supplierName': supplierName,
    'by': by,
    'byName': byName,
    if (counter.isNotEmpty) 'counter': counter,
  };
}
