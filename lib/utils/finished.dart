import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import 'date_formats.dart';

/// Whether [product] is still finished, as somebody in the shop said.
///
/// Goods that came in since then end it, and so does a count that found some.
/// The stock history knows both, whoever wrote it and with which version of the
/// app, so nothing that brings goods has to remember to clear the mark.
///
/// [history] newest first, as the provider has it.
bool isSaidFinished(
  ProductModel product,
  Iterable<StockTransactionModel> history,
) {
  final said = product.finishedAt;
  if (said == null) return false;
  for (final row in history) {
    if (!row.date.isAfter(said)) break;
    if (row.productId != product.id) continue;
    if (row.type == TransactionType.stockIn) return false;
    if (row.type == TransactionType.adjustment &&
        product.availableQuantity > 0) {
      return false;
    }
  }
  return true;
}

/// Who said it, when, and what the app counts: `Raju said at 4:10 PM that it is
/// finished, but the app counts 8.`
///
/// Whoever buys has to know both. An hour ago the shelf was looked at, last week
/// somebody may have found another box since. [userId] is who reads it.
String saidFinishedWords(
  ProductModel product, {
  String userId = '',
  DateTime? now,
}) {
  final name = product.finishedByName.trim();
  final who = userId.isNotEmpty && product.finishedBy == userId
      ? 'You'
      : name.isEmpty
      ? 'Somebody'
      : name;
  final at = product.finishedAt;
  final when = at == null
      ? ''
      : switch (AppDates.daysUntil(at, now: now)) {
          0 => ' at ${AppDates.time.format(at)}',
          -1 => ' yesterday',
          _ => ' on ${AppDates.of('d MMM').format(at)}',
        };
  final left = product.availableQuantity;
  return '$who said$when that it is finished'
      '${left > 0 ? ', but the app counts $left' : ''}.';
}
