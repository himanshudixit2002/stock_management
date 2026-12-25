import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../services/aging_service.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/tax_name.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../reports/aging_screen.dart' show lateParts;
import '../reports/report_data.dart';
import '../reports/widgets/report_kit.dart';
import '../reports/widgets/share_day_sheet.dart';

/// What was billed, what came in, and what is still to come.
///
/// Sales and purchases are never one figure here. They were: a page headed
/// "Sales summary" added up both, and named suppliers as the best customers.
class BillingReportsScreen extends StatelessWidget {
  const BillingReportsScreen({super.key});

  @override
  Widget build(BuildContext context) => ReportScope(builder: _page);

  Widget _page(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final report = watchReports(context).report;
    final symbol = Money.symbolOf(context);
    final page = MediaQuery.sizeOf(context).width;
    final desk = ReportPage.onDesk(context) && page >= 860;
    return ReportPage(
      title: 'Bills and payments',
      maxWidth: desk ? ReportPage.widest : 980,
      actions: [
        const HideAmountsButton(),
        IconButton(
          tooltip: 'Share these numbers',
          icon: const Icon(Icons.ios_share_rounded, size: 21),
          onPressed: () => showShareDay(context),
        ),
      ],
      children: [
        if (billing.errorMessage != null)
          ProviderErrorBanner(message: billing.errorMessage!),
        if (billing.isLoading && billing.invoices.isEmpty)
          const ShimmerLoading(itemCount: 4)
        else if (desk) ...[
          _sales(context, report, symbol),
          if (page >= 1400)
            // What is open, by whom, and what came in with its tax.
            ReportColumns(
              shares: const [5, 5, 4],
              [
                [_owed(context, billing.invoices, symbol)],
                [..._who(context, billing.invoices, symbol)],
                [
                  _received(context, report, symbol),
                  _tax(context, report, symbol),
                  _bought(context, billing.invoices, report, symbol),
                ],
              ],
            )
          else
            ReportColumns(
              shares: const [5, 4],
              [
                [
                  _owed(context, billing.invoices, symbol),
                  ..._who(context, billing.invoices, symbol),
                ],
                [
                  _received(context, report, symbol),
                  _tax(context, report, symbol),
                  _bought(context, billing.invoices, report, symbol),
                ],
              ],
            ),
        ] else ...[
          _sales(context, report, symbol),
          _owed(context, billing.invoices, symbol),
          LayoutBuilder(
            builder: (context, box) {
              final cards = [
                _received(context, report, symbol),
                _tax(context, report, symbol),
              ];
              return box.maxWidth < 700
                  ? Column(spacing: 12, children: cards)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [for (final c in cards) Expanded(child: c)],
                    );
            },
          ),
          _bought(context, billing.invoices, report, symbol),
        ],
      ],
    );
  }

  Widget _sales(BuildContext context, ShopReport report, String symbol) {
    void by(String side) =>
        Navigator.pushNamed(context, AppRoutes.salesBy, arguments: side);
    return TileGrid(
      minWidth: 150,
      tiles: [
        FigureTile(
          icon: Icons.receipt_long_rounded,
          label: 'Billed',
          value: reportMoney(symbol, report.sold),
          hint: report.bills == 1
              ? '1 bill'
              : '${report.bills} bills, about '
                    '${reportMoney(symbol, report.averageBill)} each',
          onTap: () => by('bills'),
        ),
        FigureTile(
          icon: Icons.payments_rounded,
          label: 'Money received',
          value: reportMoney(
            symbol,
            report.receivedTotal - report.givenBackTotal,
          ),
          color: AppTheme.success(context),
          hint: report.givenBackTotal > 0.5
              ? 'After giving ${reportMoney(symbol, report.givenBackTotal)} back'
              : 'Old credit paid now counts too',
        ),
        FigureTile(
          icon: Icons.schedule_rounded,
          label: 'Given on credit',
          value: reportMoney(symbol, report.onCredit),
          color: report.onCredit > 0.5 ? AppTheme.warning(context) : null,
          hint: 'Of these bills, still to come',
          onTap: () => by('customers'),
        ),
        FigureTile(
          icon: Icons.undo_rounded,
          label: 'Returned',
          value: reportMoney(symbol, report.returned),
          hint: report.discount > 0.5
              ? 'And ${reportMoney(symbol, report.discount)} of discounts'
              : 'For goods returned',
        ),
      ],
    );
  }

  /// In all, not only of these days: a debt does not go away by choosing other
  /// dates.
  Widget _owed(
    BuildContext context,
    List<InvoiceModel> invoices,
    String symbol,
  ) {
    const service = AgingService();
    final now = DateTime.now();
    final collect = service.build(invoices, sales: true, asOf: now);
    final pay = service.build(invoices, sales: false, asOf: now);
    double sum(List<PartyAging> rows) => rows.fold(0, (a, r) => a + r.total);
    final toCollect = sum(collect);
    final toPay = sum(pay);
    final late = service.totals(collect);
    final opens = FeatureVisibility.watch(context).allowsId('aging')
        ? () => Navigator.pushNamed(context, AppRoutes.aging)
        : null;
    return ReportCard(
      title: 'Still open, in all',
      trailing: opens == null
          ? null
          : TextButton(onPressed: opens, child: const Text('See who')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _Side(
                  label: 'To collect',
                  value: reportMoney(symbol, toCollect),
                  hint: collect.isEmpty
                      ? 'Nobody owes you'
                      : collect.length == 1
                      ? '1 customer'
                      : '${collect.length} customers',
                ),
              ),
              Expanded(
                child: _Side(
                  label: 'To pay',
                  value: reportMoney(symbol, toPay),
                  hint: pay.isEmpty
                      ? 'You owe nobody'
                      : pay.length == 1
                      ? '1 supplier'
                      : '${pay.length} suppliers',
                ),
              ),
            ],
          ),
          if (toCollect > 0.5) ...[
            const SizedBox(height: 14),
            Text(
              'How late your customers are',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 8),
            SplitBar(symbol: symbol, parts: lateParts(context, late)),
          ],
        ],
      ),
    );
  }

  /// The biggest names behind those two sums. On a phone they are one page
  /// further, under "See who".
  List<Widget> _who(
    BuildContext context,
    List<InvoiceModel> invoices,
    String symbol,
  ) {
    const service = AgingService();
    final now = DateTime.now();
    final vis = FeatureVisibility.watch(context);
    if (!vis.allowsId('aging')) return const [];
    Widget card(String title, List<PartyAging> rows, {required bool sales}) {
      final late = {
        for (final r in rows)
          r.partyId: r.invoices
              .map((i) => now.difference(i.dueDate).inDays)
              .fold(0, math.max),
      };
      return ReportCard(
        title: title,
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          children: [
            for (final r in rows.take(6))
              _Who(
                name: r.partyName,
                amount: reportMoney(symbol, r.total),
                late: late[r.partyId]!,
                onTap:
                    sales &&
                        vis.allowsId('customers') &&
                        r.invoices.first.partyId.isNotEmpty
                    ? () => openRecord(
                        context,
                        AppRoutes.customerDetail,
                        arguments: r.partyId,
                        id: r.partyId,
                      )
                    : null,
              ),
            if (rows.length > 6)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
                child: AnswerLine(
                  'And ${rows.length - 6} more',
                  reportMoney(
                    symbol,
                    rows.skip(6).fold(0.0, (a, r) => a + r.total),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final collect = service.build(invoices, sales: true, asOf: now);
    final pay = service.build(invoices, sales: false, asOf: now);
    return [
      if (collect.isNotEmpty) card('Who owes you', collect, sales: true),
      if (pay.isNotEmpty) card('Whom you owe', pay, sales: false),
    ];
  }

  Widget _received(BuildContext context, ShopReport report, String symbol) {
    final parts = paymentsByName(report.received);
    return ReportCard(
      title: 'How people paid',
      child: parts.isEmpty
          ? const NothingHere(
              icon: Icons.payments_rounded,
              text: 'No payment came in on these days.',
            )
          : SplitBar(
              symbol: symbol,
              parts: [
                for (final p in parts)
                  (
                    name: p.key,
                    value: p.value,
                    color: paymentColor(context, p.key),
                    icon: paymentIcon(p.key),
                  ),
              ],
            ),
    );
  }

  Widget _tax(BuildContext context, ShopReport report, String symbol) {
    final name = taxNameOf(context);
    final rates = report.taxByRate.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final opens = FeatureVisibility.watch(context).allowsId('taxSummary');
    return ReportCard(
      title: '$name on your sales',
      trailing: opens
          ? TextButton(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.taxSummary),
              child: const Text('Open'),
            )
          : null,
      child: rates.isEmpty
          ? NothingHere(
              icon: Icons.percent_rounded,
              text: 'No $name on the bills of these days.',
            )
          : Column(
              children: [
                for (final e in rates)
                  _Line(
                    name: '$name at ${plainPercent(e.key)}',
                    value: exactMoney(symbol, e.value),
                  ),
                Divider(height: 14, color: AppTheme.dividerC(context)),
                _Line(
                  name: 'In all',
                  value: exactMoney(symbol, report.tax),
                  strong: true,
                ),
              ],
            ),
    );
  }

  Widget _bought(
    BuildContext context,
    List<InvoiceModel> invoices,
    ShopReport report,
    String symbol,
  ) {
    var total = 0.0;
    var count = 0;
    final by = <String, double>{};
    for (final i in invoices) {
      if (i.invoiceType != InvoiceType.purchase) continue;
      if (i.isDraft || i.isCancelled) continue;
      if (!report.range.contains(i.invoiceDate)) continue;
      total += i.grandTotal;
      count++;
      final name = i.vendorName.trim().isEmpty ? 'No supplier' : i.vendorName;
      by[name] = (by[name] ?? 0) + i.grandTotal;
    }
    if (count == 0) return const SizedBox.shrink();
    final rows = by.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ReportCard(
      title: 'What you bought',
      hint: count == 1 ? '1 supplier bill' : '$count supplier bills',
      child: Column(
        children: [
          for (final e in rows.take(6))
            _Line(name: e.key, value: exactMoney(symbol, e.value)),
          Divider(height: 14, color: AppTheme.dividerC(context)),
          _Line(name: 'In all', value: exactMoney(symbol, total), strong: true),
        ],
      ),
    );
  }
}

/// Somebody with open bills, how late, and how much.
class _Who extends StatelessWidget {
  const _Who({
    required this.name,
    required this.amount,
    required this.late,
    this.onTap,
  });

  final String name;
  final String amount;
  final int late;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(0, 7, 8, 7),
      child: Row(
        children: [
          Expanded(
            child: NameCell(
              name.trim().isEmpty ? 'No name' : name,
              picture: LetterBlock(name, size: 36),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AmountText(
                amount,
                cap: 150,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textPri(context),
                ),
              ),
              Text(
                late <= 0
                    ? 'not late'
                    : late == 1
                    ? '1 day late'
                    : '$late days late',
                style: TextStyle(
                  fontSize: 12.5,
                  color: late > 60
                      ? AppTheme.danger(context)
                      : late > 0
                      ? AppTheme.warning(context)
                      : AppTheme.textTer(context),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// `18%`, not `18.0%`.
String plainPercent(double rate) =>
    '${rate == rate.roundToDouble() ? rate.toInt() : rate}%';

class _Side extends StatelessWidget {
  const _Side({required this.label, required this.value, required this.hint});

  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: TextStyle(
            fontFamily: AppTheme.displayFamily,
            fontSize: 21,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          ),
        ),
      ),
      Text(
        hint,
        style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
      ),
    ],
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.name, required this.value, this.strong = false});

  final String name;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(width: 10),
        AmountText(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    ),
  );
}
