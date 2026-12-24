import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/billing_provider.dart';
import '../../services/aging_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/responsive.dart';
import '../../utils/whatsapp_share_ui.dart';
import 'widgets/report_kit.dart';

/// Who has to pay, whom you have to pay, and how late it is.
///
/// Kept on separate tabs on purpose: money owed to you and money you owe are
/// different things and must never be shown as one net figure.
class AgingScreen extends StatelessWidget {
  const AgingScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const Text('Late payments'),
        actions: const [HideAmountsButton(), SizedBox(width: 4)],
        bottom: const TabBar(
          tabs: [
            Tab(text: 'To collect'),
            Tab(text: 'To pay'),
          ],
        ),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: const TabBarView(
          children: [_Side(sales: true), _Side(sales: false)],
        ),
      ),
    ),
  );
}

class _Side extends StatelessWidget {
  const _Side({required this.sales});

  final bool sales;

  @override
  Widget build(BuildContext context) => ReportScope(builder: _body);

  Widget _body(BuildContext context) {
    const service = AgingService();
    final rows = service.build(
      context.watch<BillingProvider>().invoices,
      sales: sales,
      asOf: DateTime.now(),
    );
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);
    final totals = service.totals(rows);
    final all = totals.values.fold<double>(0, (a, b) => a + b);
    final late = all - (totals[AgingBucket.current] ?? 0);
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 14, side, 40),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: rows.isEmpty
                ? ReportCard(
                    child: NothingHere(
                      icon: Icons.check_circle_outline_rounded,
                      text: sales
                          ? 'Nobody owes you anything.'
                          : 'You have paid every supplier.',
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      ReportCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              sales
                                  ? 'To collect from ${rows.length == 1 ? '1 customer' : '${rows.length} customers'}'
                                  : 'To pay to ${rows.length == 1 ? '1 supplier' : '${rows.length} suppliers'}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                            Text(
                              reportMoney(symbol, all),
                              style: TextStyle(
                                fontFamily: AppTheme.displayFamily,
                                fontSize: 34,
                                height: 1.25,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTheme.tabular,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                            Text(
                              late < 0.5
                                  ? 'None of it is late.'
                                  : '${reportMoney(symbol, late)} of it is late.',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: late < 0.5
                                    ? AppTheme.success(context)
                                    : AppTheme.warning(context),
                              ),
                            ),
                            const SizedBox(height: 14),
                            SplitBar(
                              symbol: symbol,
                              parts: lateParts(context, totals),
                            ),
                          ],
                        ),
                      ),
                      for (final r in rows)
                        _Party(row: r, sales: sales, symbol: symbol),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// How late money is, from green to red.
List<({String name, double value, Color color, IconData icon})> lateParts(
  BuildContext context,
  Map<AgingBucket, double> totals,
) {
  final colors = [
    AppTheme.success(context),
    AppTheme.warning(context).withValues(alpha: 0.6),
    AppTheme.warning(context),
    AppTheme.danger(context).withValues(alpha: 0.7),
    AppTheme.danger(context),
  ];
  return [
    for (final b in AgingBucket.values)
      (
        name: switch (b) {
          AgingBucket.current => 'Not due yet',
          AgingBucket.days90Plus => 'More than 90 days late',
          _ => '${b.label.replaceAll('–', ' to ')} late',
        },
        value: totals[b] ?? 0,
        color: colors[b.index],
        icon: b == AgingBucket.current
            ? Icons.check_circle_rounded
            : Icons.schedule_rounded,
      ),
  ];
}

class _Party extends StatefulWidget {
  const _Party({required this.row, required this.sales, required this.symbol});

  final PartyAging row;
  final bool sales;
  final String symbol;

  @override
  State<_Party> createState() => _PartyState();
}

class _PartyState extends State<_Party> {
  bool _open = false;

  static int _late(DateTime due) => DateTime.now().difference(due).inDays;

  void _remind() {
    final row = widget.row;
    shareCustomerReminderOnWhatsApp(
      context,
      phone: row.invoices
          .map((i) => i.customerPhone.trim())
          .firstWhere((p) => p.isNotEmpty, orElse: () => ''),
      customerName: row.partyName,
      totalDue: row.total,
      overdueCount: row.invoices.where((i) => _late(i.dueDate) > 0).length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final oldest = row.invoices
        .map((i) => _late(i.dueDate))
        .fold(-99999, (a, b) => a > b ? a : b);
    final count = row.invoices.length;
    final color = oldest > 60
        ? AppTheme.danger(context)
        : oldest > 0
        ? AppTheme.warning(context)
        : AppTheme.textSec(context);
    final canOpen = FeatureVisibility.watch(context).allowsId('invoices');
    return ReportCard(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      onTap: () => setState(() => _open = !_open),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.partyName.trim().isEmpty
                            ? 'No name'
                            : row.partyName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        '${count == 1 ? '1 bill' : '$count bills'} · '
                        '${oldest <= 0
                            ? 'not late'
                            : oldest == 1
                            ? '1 day late'
                            : '$oldest days late'}',
                        style: TextStyle(fontSize: 12.5, color: color),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                reportMoney(widget.symbol, row.total),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textPri(context),
                ),
              ),
              if (widget.sales)
                IconButton(
                  tooltip: 'Remind on WhatsApp',
                  icon: Icon(
                    Icons.chat_rounded,
                    size: 21,
                    color: AppTheme.success(context),
                  ),
                  onPressed: _remind,
                ),
              Icon(
                _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: AppTheme.textTer(context),
              ),
              const SizedBox(width: 6),
            ],
          ),
          if (_open)
            for (final i in row.invoices)
              InkWell(
                onTap: canOpen
                    ? () => Navigator.pushNamed(
                        context,
                        AppRoutes.invoiceDetail,
                        arguments: i.id,
                      )
                    : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${i.invoiceNumber} · due '
                          '${AppDates.of('d MMM').format(i.dueDate)}',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                      Text(
                        exactMoney(widget.symbol, i.outstanding),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      if (widget.sales)
                        IconButton(
                          tooltip: 'Remind about this bill',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.chat_outlined, size: 18),
                          onPressed: () =>
                              sharePaymentNudgeOnWhatsApp(context, i),
                        )
                      else
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: AppTheme.textTer(context),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
