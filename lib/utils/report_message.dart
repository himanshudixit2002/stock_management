import '../services/shop_report.dart';
import 'currency.dart';
import 'report_range.dart';

/// The chosen days in a few lines, for WhatsApp. Stars make it bold there.
///
/// The profit is left out unless asked for: the message is often sent to a
/// partner or a helper's group.
String reportMessage(
  ShopReport report, {
  required String shop,
  required String symbol,
  required List<MapEntry<String, double>> received,
  bool withProfit = false,
}) {
  String money(num v) => Money.short(symbol, v.round());
  final range = report.range;
  final day = range.preset == ReportPreset.custom || range.from == null
      ? range.dates
      : '${range.label}, ${range.dates}';
  final best = [
    for (final p in report.products)
      if (p.pieces > 0) p,
  ]..sort((a, b) => b.pieces.compareTo(a.pieces));
  return [
    if (shop.trim().isNotEmpty) '*${shop.trim()}*',
    day,
    '',
    '*Sold: ${money(report.total)}*'
        '${report.bills > 0 ? ' (${report.bills == 1 ? '1 bill' : '${report.bills} bills'})' : ''}',
    if (received.isNotEmpty)
      'Received: ${received.map((e) => '${e.key} ${money(e.value)}').join(', ')}',
    if (report.onCredit > 0.5) 'On credit: ${money(report.onCredit)}',
    if (report.returned > 0.5) 'Returned: ${money(report.returned)}',
    if (withProfit)
      '${report.profitIsRough ? 'Earned, at most' : 'Earned'}: '
          '${money(report.grossProfit)}',
    if (best.isNotEmpty) ...[
      '',
      'Sold the most:',
      for (final (i, p) in best.take(3).indexed)
        '${i + 1}. ${p.name} (${p.amount})',
    ],
  ].join('\n');
}
