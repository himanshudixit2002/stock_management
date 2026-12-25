import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../services/aging_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/responsive.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import 'widgets/report_kit.dart';

/// Who has to pay, whom you have to pay, and how late it is.
///
/// Kept on separate tabs on purpose: money owed to you and money you owe are
/// different things and must never be shown as one net figure.
class AgingScreen extends StatelessWidget {
  const AgingScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      ReportPage.onDesk(context) ? const _AgingTable() : _tabs(context);

  Widget _tabs(BuildContext context) => DefaultTabController(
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

/// "To collect from 7 customers".
String _fromWhom(int count, {required bool sales}) => sales
    ? 'To collect from ${count == 1 ? '1 customer' : '$count customers'}'
    : 'To pay to ${count == 1 ? '1 supplier' : '$count suppliers'}';

String _nobody({required bool sales}) =>
    sales ? 'Nobody owes you anything.' : 'You have paid every supplier.';

int _late(DateTime due) => DateTime.now().difference(due).inDays;

extension on PartyAging {
  String get name => partyName.trim().isEmpty ? 'No name' : partyName;

  /// Of the bill that has waited longest. Under nought when none is due yet.
  int get oldest => invoices
      .map((i) => _late(i.dueDate))
      .fold(-99999, (a, b) => a > b ? a : b);

  String get howMany =>
      invoices.length == 1 ? '1 bill' : '${invoices.length} bills';

  String get howLate => oldest <= 0
      ? 'not late'
      : oldest == 1
      ? '1 day late'
      : '$oldest days late';

  Color lateColor(BuildContext context) => oldest > 60
      ? AppTheme.danger(context)
      : oldest > 0
      ? AppTheme.warning(context)
      : AppTheme.textSec(context);

  void remind(BuildContext context) => shareCustomerReminderOnWhatsApp(
    context,
    phone: phone,
    customerName: partyName,
    totalDue: total,
    overdueCount: invoices.where((i) => _late(i.dueDate) > 0).length,
  );

  String get phone => invoices
      .map((i) => i.customerPhone.trim())
      .firstWhere((p) => p.isNotEmpty, orElse: () => '');
}

/// Everybody in columns, and beside them how late the money is in all. A click
/// on a name brings the bills of that one to the side.
class _AgingTable extends StatefulWidget {
  const _AgingTable();

  @override
  State<_AgingTable> createState() => _AgingTableState();
}

class _AgingTableState extends State<_AgingTable> {
  bool _sales = true;
  String? _chosen;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReportScope(builder: _page);

  Widget _page(BuildContext context) {
    const service = AgingService();
    final invoices = context.watch<BillingProvider>().invoices;
    final now = DateTime.now();
    final collect = service.build(invoices, sales: true, asOf: now);
    final pay = service.build(invoices, sales: false, asOf: now);
    final all = _sales ? collect : pay;
    final symbol = Money.symbolOf(context);
    double sum(List<PartyAging> rows) => rows.fold(0, (a, r) => a + r.total);
    final totals = service.totals(all);
    final money = sum(all);
    final late = money - (totals[AgingBucket.current] ?? 0);
    final q = _search.text.trim().toLowerCase();
    final rows = [
      for (final r in all)
        if (r.name.toLowerCase().contains(q) || r.phone.contains(q)) r,
    ];
    final chosen = all.where((r) => r.partyId == _chosen).firstOrNull;
    final bills = chosen == null
        ? null
        : _Bills(
            key: ValueKey(chosen.partyId),
            row: chosen,
            sales: _sales,
            symbol: symbol,
            onClose: () => setState(() => _chosen = null),
          );
    final beside = FormSides.fitsIn(context);
    return ReportPage(
      title: 'Late payments',
      showDays: false,
      maxWidth: ReportPage.widest,
      actions: const [HideAmountsButton()],
      tools: ListTools(
        search: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search a name or a phone',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
        chips: [
          for (final (sales, words, amount) in [
            (true, 'To collect', sum(collect)),
            (false, 'To pay', sum(pay)),
          ])
            ChoiceChip(
              label: Text('$words ${reportMoney(symbol, amount)}'),
              selected: _sales == sales,
              onSelected: (_) => setState(() {
                _sales = sales;
                _chosen = null;
              }),
            ),
        ],
      ),
      side: [
        if (beside) ?bills,
        AnswerCard(
          label: _fromWhom(all.length, sales: _sales),
          value: reportMoney(symbol, money),
          words: late < 0.5
              ? 'None of it is late.'
              : '${reportMoney(symbol, late)} of it is late.',
          wordsColor: late < 0.5
              ? AppTheme.success(context)
              : AppTheme.warning(context),
          child: SplitBar(symbol: symbol, parts: lateParts(context, totals)),
        ),
      ],
      table: rows.isEmpty
          ? null
          : (context, foot) => Records<PartyAging>(
              key: ValueKey(_sales),
              records: rows,
              idOf: (r) => r.partyId,
              onOpen: (r) => setState(
                () => _chosen = _chosen == r.partyId ? null : r.partyId,
              ),
              columns: _columns(symbol),
              card: (_, r) => _Party(row: r, sales: _sales, symbol: symbol),
              // With a bill open there is no room at the side for them.
              head: beside ? null : bills,
              foot: foot,
              top: 4,
            ),
      children: [
        ReportCard(
          child: all.isEmpty
              ? NothingHere(
                  icon: Icons.check_circle_outline_rounded,
                  text: _nobody(sales: _sales),
                )
              : const NothingHere(
                  icon: Icons.search_off_rounded,
                  text: 'Nothing with that name.',
                ),
        ),
      ],
    );
  }

  List<RecordColumn<PartyAging>> _columns(String symbol) => [
    RecordColumn(
      _sales ? 'Customer' : 'Supplier',
      flex: 3,
      by: (r) => r.name.toLowerCase(),
      cell: (context, r) => NameCell(
        r.name,
        // Whose bills stand at the side.
        picture: r.partyId == _chosen
            ? ToyBlock(
                icon: Icons.check_rounded,
                color: AppTheme.primary(context),
                size: 36,
              )
            : LetterBlock(r.name, size: 36),
        line: r.phone,
      ),
    ),
    RecordColumn(
      'Bills',
      width: 48,
      end: true,
      by: (r) => r.invoices.length,
      cell: (_, r) => FigureCell('${r.invoices.length}', strong: false),
    ),
    RecordColumn(
      'Oldest bill',
      width: 116,
      by: (r) => -r.oldest,
      cell: (context, r) => StatusBadge(
        r.oldest <= 0 ? 'Not late' : r.howLate,
        color: r.lateColor(context),
      ),
    ),
    RecordColumn(
      'Not due yet',
      width: 92,
      end: true,
      from: 820,
      by: (r) => r.amountIn(AgingBucket.current),
      cell: (_, r) => FigureCell(
        r.amountIn(AgingBucket.current) < .5
            ? null
            : reportMoney(symbol, r.amountIn(AgingBucket.current)),
        strong: false,
      ),
    ),
    RecordColumn(
      'Late',
      width: 92,
      end: true,
      from: 640,
      by: (r) => r.total - r.amountIn(AgingBucket.current),
      cell: (context, r) {
        final late = r.total - r.amountIn(AgingBucket.current);
        return FigureCell(
          late < .5 ? null : reportMoney(symbol, late),
          color: r.lateColor(context),
        );
      },
    ),
    RecordColumn(
      'In all',
      width: 92,
      end: true,
      by: (r) => r.total,
      cell: (_, r) => FigureCell(reportMoney(symbol, r.total)),
    ),
    if (_sales)
      RecordColumn(
        '',
        width: 40,
        cell: (context, r) => IconButton(
          tooltip: 'Remind on WhatsApp',
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.chat_rounded,
            size: 20,
            color: AppTheme.success(context),
          ),
          onPressed: () => r.remind(context),
        ),
      ),
  ];
}

/// The open bills of one customer or supplier, beside the list.
class _Bills extends StatelessWidget {
  const _Bills({
    super.key,
    required this.row,
    required this.sales,
    required this.symbol,
    required this.onClose,
  });

  final PartyAging row;
  final bool sales;
  final String symbol;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final customer = row.invoices.first.partyId;
    final opens =
        sales &&
        customer.isNotEmpty &&
        FeatureVisibility.watch(context).allowsId('customers');
    return ReportCard(
      title: row.name,
      hint: '${row.howMany}, ${row.howLate}',
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      trailing: IconButton(
        tooltip: 'Close',
        icon: const Icon(Icons.close_rounded, size: 20),
        onPressed: onClose,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, bill) in row.invoices.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppTheme.dividerC(context)),
            _BillLine(bill: bill, sales: sales, symbol: symbol),
          ],
          if (opens)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => openRecord(
                  context,
                  AppRoutes.customerDetail,
                  arguments: customer,
                  id: customer,
                ),
                child: const Text('Open this customer'),
              ),
            ),
        ],
      ),
    );
  }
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
                      text: _nobody(sales: sales),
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
                              _fromWhom(rows.length, sales: sales),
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

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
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
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        '${row.howMany} · ${row.howLate}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: row.lateColor(context),
                        ),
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
                  onPressed: () => row.remind(context),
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
              _BillLine(bill: i, sales: widget.sales, symbol: widget.symbol),
        ],
      ),
    );
  }
}

class _BillLine extends StatelessWidget {
  const _BillLine({
    required this.bill,
    required this.sales,
    required this.symbol,
  });

  final InvoiceModel bill;
  final bool sales;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final canOpen = FeatureVisibility.watch(context).allowsId('invoices');
    return InkWell(
      onTap: canOpen
          ? () => openRecord(
              context,
              AppRoutes.invoiceDetail,
              arguments: bill.id,
              id: bill.id,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${bill.invoiceNumber} · due '
                '${AppDates.of('d MMM').format(bill.dueDate)}',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            Text(
              exactMoney(symbol, bill.outstanding),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabular,
                color: AppTheme.textPri(context),
              ),
            ),
            if (sales)
              IconButton(
                tooltip: 'Remind about this bill',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chat_outlined, size: 18),
                onPressed: () => sharePaymentNudgeOnWhatsApp(context, bill),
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
    );
  }
}
