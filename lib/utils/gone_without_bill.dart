import '../models/stock_transaction_model.dart';

/// Why goods leave a shelf by hand, on the page "Goods went out". The first one
/// counts as sold in the reports, the others do not.
const goneReasons = [
  'Sold',
  'Used in the shop',
  'Given free',
  'Back to the supplier',
];

/// Goods that went out without a bill count as sold in the reports, at the price
/// of today: many shops write a sale down there and nowhere else.
///
/// But goods leave a shelf in other ways too. A gift hamper is put together, a
/// repair needs a part, an order is called off and the goods go back to the
/// supplier. Each of these stood in the reports as a sale nobody had made, and
/// the profit was too high by its whole price.
bool mayBeASale(StockTransactionModel row) {
  if (row.type != TransactionType.stockOut || row.isUndo) return false;
  final reason = row.reason.trim();
  if (_notSold.hasMatch(reason)) return false;
  // Goods that go out to a supplier are given back, unless it says otherwise.
  return row.vendorId.isEmpty || _sold.hasMatch(reason);
}

/// The words the app itself writes, and those of [goneReasons]. The server has
/// the same list in rag_backend/facts.py.
final _notSold = RegExp(
  r'^(Cancelled (PO|BILL) #|Supplier Return #|Assembly (build|unbuild)\b|'
  r'Used in job work\b|Service job\b|'
  r'Used in the shop\b|Given free\b|Back to the supplier\b)',
  caseSensitive: false,
);

final _sold = RegExp(r'^(sold|sale|bika|becha)\b', caseSensitive: false);
