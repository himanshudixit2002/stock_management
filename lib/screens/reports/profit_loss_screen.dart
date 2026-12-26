import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/expense_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../utils/tax_name.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../pos/widgets/pos_ui.dart';
import 'report_data.dart';
import 'reports_screen.dart' show RankRow;
import 'widgets/gst_question.dart';
import 'widgets/older_note.dart';
import 'widgets/report_kit.dart';
import 'widgets/share_day_sheet.dart';

/// From what customers paid down to what the shop kept, one step at a time.
///
/// It used to be six cards of totals. Nobody could see from them why a good
/// month of sales ended in so little.
class ProfitLossScreen extends StatefulWidget {
  const ProfitLossScreen({super.key});

  @override
  State<ProfitLossScreen> createState() => _ProfitLossScreenState();
}

class _ProfitLossScreenState extends State<ProfitLossScreen> {
  @override
  void initState() {
    super.initState();
    loadForReports(context);
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: PermissionGate(
      permission: AppPermissions.viewCosts,
      featureName: 'Profit and loss',
      child: ReportScope(builder: _page),
    ),
  );

  Widget _page(BuildContext context) {
    final book = watchReports(context);
    final report = book.report;
    final symbol = Money.symbolOf(context);
    final question = [
      if (GstQuestion.isOpen(context, report)) GstQuestion(report: report),
    ];
    final notices = [
      ?olderNote(context, report),
      if (report.salesWithoutCost > 0.5)
        PosNotice(
          '${reportMoney(symbol, report.salesWithoutCost)} of these sales '
          'has no buying price saved, so your real profit is lower than '
          'this.',
          tone: PosTone.warning,
          actionLabel: pageIsOpen(context, AppRoutes.productTidy)
              ? 'Add buying prices'
              : null,
          onAction: () => Navigator.pushNamed(context, AppRoutes.productTidy),
        ),
      if (report.oldLines > 0)
        PosNotice(
          report.oldLines == 1
              ? '1 old sale did not save what the goods cost, so it is not '
                    'in this profit.'
              : '${report.oldLines} old sales did not save what the goods '
                    'cost, so they are not in this profit.',
        ),
      if (!book.expensesCounted)
        const PosNotice(
          'Shop expenses are not in this. Ask the owner if you need to '
          'see them.',
        ),
    ];
    final nothing = report.isEmpty && report.expenses.count == 0;
    // Three beside each other on a big screen, two on a laptop.
    final page = MediaQuery.sizeOf(context).width;
    final across = !ReportPage.onDesk(context) || page < 860
        ? 1
        : page < 1400
        ? 2
        : 3;
    final sum = [_kept(context, book, symbol), _steps(context, book, symbol)];
    final chart = [if (!report.isEmpty) _days(context, report, symbol)];
    final from = [if (!report.isEmpty) _from(context, report, symbol)];
    final expenses = [
      if (book.expensesCounted) _expenses(context, report, symbol),
    ];
    return ReportPage(
      title: 'Profit and loss',
      maxWidth: across == 1 ? 860 : ReportPage.widest,
      actions: [
        const HideAmountsButton(),
        IconButton(
          tooltip: 'Share these numbers',
          icon: const Icon(Icons.ios_share_rounded, size: 20),
          onPressed: () => showShareDay(context),
        ),
      ],
      children: [
        if (nothing)
          const ReportCard(
            child: NothingHere(
              text: 'Nothing was sold in these days.\nChoose other days above.',
            ),
          )
        else if (across == 1) ...[
          ...question,
          ...sum,
          ...notices,
          ...chart,
          ...from,
          ...expenses,
        ] else
          // The sum on the left, and beside it when and with what it was earned.
          ReportColumns([
            [...sum, ...notices],
            if (across == 2)
              [...question, ...chart, ...from, ...expenses]
            else ...[
              [...question, ...chart, ...expenses],
              from,
            ],
          ]),
      ],
    );
  }

  Widget _kept(BuildContext context, ReportBook book, String symbol) {
    final report = book.report;
    final all = book.expensesCounted;
    final amount = all ? report.netProfit : report.grossProfit;
    final before = book.before;
    final was = before == null || before.isEmpty
        ? null
        : all
        ? before.netProfit
        : before.grossProfit;
    final better = was == null ? 0.0 : amount - was;
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${report.range.dates}: ${amount < 0
                ? 'you are short by'
                : all
                ? 'you kept'
                : 'you earned on goods'}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSec(context),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              reportMoney(symbol, amount.abs()),
              key: const Key('kept'),
              style: AppTheme.display(
                44,
                color: amount < 0
                    ? AppTheme.danger(context)
                    : AppTheme.success(context),
                height: 1.25,
              ),
            ),
          ),
          Text(
            [
              if (all)
                amount < 0
                    ? 'The goods earned ${reportMoney(symbol, report.grossProfit)}. '
                          'Damage and shop expenses took more than that.'
                    : 'After goods, damage and shop expenses.',
              if (was != null && better.abs() >= 1)
                '${reportMoney(symbol, better.abs())} '
                    '${better > 0 ? 'better' : 'less'} '
                    '${report.range.beforeLabel}.',
            ].join(' '),
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: AppTheme.textSec(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _steps(BuildContext context, ReportBook book, String symbol) {
    final r = book.report;
    final tax = taxNameOf(context);
    final taxInside = r.sold + r.withoutBill - r.revenue;
    final rows = <Widget>[
      _Step(
        name: r.returned > 0.005
            ? 'You sold, less ${exactMoney(symbol, r.returned)} returned'
            : 'You sold',
        // Goods given on credit are sold too.
        hint: r.onCredit > 0.5
            ? '${exactMoney(symbol, r.onCredit)} of it is still to be paid'
            : null,
        amount: r.sold,
        symbol: symbol,
      ),
      if (r.withoutBill > 0.005)
        _Step(
          name: 'Went out without a bill',
          hint: 'At the selling price',
          amount: r.withoutBill,
          symbol: symbol,
        ),
      if (taxInside.abs() > 0.005)
        _Step(
          name: '$tax inside, for the government',
          amount: -taxInside,
          symbol: symbol,
        ),
      _Step(name: 'What the goods cost you', amount: -r.cost, symbol: symbol),
      _Step(
        name: 'Earned on goods',
        hint: '${r.margin.toStringAsFixed(1)}% of sales',
        amount: r.grossProfit,
        symbol: symbol,
        result: true,
      ),
      if (r.damageLoss > 0.005)
        _Step(
          name: 'Damaged or spoiled',
          hint: r.damagePieces == 1 ? '1 piece' : '${r.damagePieces} pieces',
          amount: -r.damageLoss,
          symbol: symbol,
        ),
      if (r.letGo.abs() > 0.005)
        _Step(
          name: r.letGo > 0 ? 'Let go' : 'Let go by suppliers',
          hint: r.letGo > 0 ? 'Customers need not pay it any more' : null,
          amount: -r.letGo,
          symbol: symbol,
        ),
      if (book.expensesCounted) ...[
        _Step(
          name: 'Shop expenses',
          hint: r.expenses.count == 0
              ? 'None written down'
              : r.expenses.heads.take(3).map((h) => h.label).join(', '),
          amount: -r.expenses.netCost,
          symbol: symbol,
        ),
        _Step(
          name: r.netProfit < 0 ? 'Short by' : 'What you kept',
          amount: r.netProfit,
          symbol: symbol,
          result: true,
        ),
      ],
    ];
    return ReportCard(
      title: 'How it adds up',
      child: Column(children: rows),
    );
  }

  Widget _days(BuildContext context, ShopReport report, String symbol) {
    if (report.range.isOneDay) return const SizedBox.shrink();
    final values = [for (final p in report.points) p.profit];
    var best = 0;
    for (final (i, v) in values.indexed) {
      if (v > values[best]) best = i;
    }
    return ReportCard(
      title: 'Earned on goods, over time',
      child: BarStrip(
        symbol: symbol,
        height: ReportPage.onDesk(context) ? 140 : 84,
        strong: best,
        resting: '${report.points[best].name} was the best',
        bars: [
          for (final p in report.points)
            BarDatum(
              label: p.label,
              name: p.name,
              value: p.profit,
              hint: p.sold > 0 ? 'sold ${reportMoney(symbol, p.sold)}' : '',
            ),
        ],
      ),
    );
  }

  Widget _from(BuildContext context, ShopReport report, String symbol) {
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final known = [
      for (final p in report.products)
        if (!p.costMissing) p,
    ]..sort((a, b) => b.profit.compareTo(a.profit));
    final good = [
      for (final p in known)
        if (p.profit > 0.5) p,
    ];
    final bad = [
      for (final p in known.reversed)
        if (p.profit < -0.5) p,
    ];
    if (good.isEmpty && bad.isEmpty) return const SizedBox.shrink();
    final top = good.isEmpty ? 1.0 : good.first.profit;
    Widget row(ReportRow p, {required bool loss}) => RankRow(
      look: products[p.id] == null
          ? ProductLook.named(p.name)
          : ProductLook.of(products[p.id]!),
      name: p.name,
      share: loss ? 0.01 : p.profit / top,
      value: loss
          ? 'Lost ${reportMoney(symbol, -p.profit)}'
          : reportMoney(symbol, p.profit),
      hint:
          '${goodsCount(p.unit, p.count, pieces: true)}, '
          'sold ${reportMoney(symbol, p.sold)}',
      onTap: products[p.id] == null
          ? null
          : () => openRecord(
              context,
              AppRoutes.productDetail,
              arguments: products[p.id],
              id: p.id,
            ),
    );
    return ReportCard(
      title: 'What earns the most',
      trailing: !pageIsOpen(context, AppRoutes.salesBy)
          ? null
          : TextButton(
              onPressed: () => Navigator.pushNamed(
                context,
                AppRoutes.salesBy,
                arguments: 'loss',
              ),
              child: const Text('See all'),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final p in good.take(5)) row(p, loss: false),
          if (bad.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Text(
                'Sold for less than it cost',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.danger(context),
                ),
              ),
            ),
            for (final p in bad.take(3)) row(p, loss: true),
          ],
        ],
      ),
    );
  }

  Widget _expenses(BuildContext context, ShopReport report, String symbol) {
    final expenses = report.expenses;
    final vis = FeatureVisibility.watch(context);
    final error = context.watch<ExpenseProvider>().errorMessage;
    if (!vis.allowsId('expenses') && expenses.count == 0) {
      return const SizedBox.shrink();
    }
    final parts = expenses.heads;
    return ReportCard(
      title: 'Shop expenses',
      trailing: vis.allowsId('expenses')
          ? TextButton(
              onPressed: () => Navigator.pushNamed(context, AppRoutes.expenses),
              child: Text(expenses.count == 0 ? 'Add one' : 'Open'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null) PosNotice(error, tone: PosTone.warning),
          if (parts.isEmpty)
            Text(
              'None written down for these days. Rent, wages and the light '
              'bill make this profit true.',
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          for (final h in parts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      h.label,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  AmountText(
                    exactMoney(symbol, h.total),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ],
              ),
            ),
          if (expenses.unpaidTotal > 0.005)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${exactMoney(symbol, expenses.unpaidTotal)} of this is not '
                'paid yet.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One line of the sum: plus, minus or equals.
class _Step extends StatelessWidget {
  const _Step({
    required this.name,
    required this.amount,
    required this.symbol,
    this.hint,
    this.result = false,
  });

  final String name;
  final double amount;
  final String symbol;
  final String? hint;
  final bool result;

  @override
  Widget build(BuildContext context) {
    final color = !result
        ? AppTheme.textPri(context)
        : amount < 0
        ? AppTheme.danger(context)
        : AppTheme.success(context);
    return Semantics(
      container: true,
      child: Container(
        margin: result ? const EdgeInsets.only(top: 4, bottom: 6) : null,
        padding: EdgeInsets.symmetric(
          vertical: result ? 10 : 8,
          horizontal: result ? 12 : 0,
        ),
        decoration: result
            ? BoxDecoration(
                color: AppTheme.tint(context, color),
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              )
            : null,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: result ? 15 : 14,
                      height: 1.35,
                      fontWeight: result ? FontWeight.w600 : FontWeight.w400,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (hint != null)
                    Text(
                      hint!,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AmountText(
              result
                  ? exactMoney(symbol, amount.abs())
                  : amount < 0
                  ? '−${exactMoney(symbol, amount.abs())}'
                  : exactMoney(symbol, amount),
              style: TextStyle(
                fontSize: result ? 17 : 15,
                fontWeight: result ? FontWeight.w600 : FontWeight.w400,
                fontFeatures: AppTheme.tabular,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
