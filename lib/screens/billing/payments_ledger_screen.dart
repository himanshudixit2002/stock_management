import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import 'widgets/desk_tools.dart';
import 'widgets/row_amount.dart';

/// One payment, lifted out of the invoice it is embedded in.
class _LedgerEntry {
  final PaymentRecord payment;
  final InvoiceModel invoice;

  const _LedgerEntry({required this.payment, required this.invoice});

  bool get inbound => invoice.isSales;

  /// A bill can be paid in parts, and an old payment may have no id.
  String get id =>
      '${invoice.id} ${payment.id} ${payment.date.millisecondsSinceEpoch}';
}

/// Every payment across every invoice, in one place.
///
/// Payments are stored as an array on each invoice, so before this there was
/// no way to see what came in during a period, or to find a mistyped one
/// without opening invoices individually.
class PaymentsLedgerScreen extends StatefulWidget {
  const PaymentsLedgerScreen({super.key});

  @override
  State<PaymentsLedgerScreen> createState() => _PaymentsLedgerScreenState();
}

class _PaymentsLedgerScreenState extends State<PaymentsLedgerScreen> {
  /// null = both; true = received (sales); false = paid out (purchases).
  bool? _salesOnly;
  String _method = '';
  DateTimeRange? _range;

  /// Only a computer has a box to type it in.
  String _search = '';

  Future<void> _chooseDates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: _range,
    );
    if (picked != null && mounted) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final invoices = billing.invoices;
    final hPad = Responsive.horizontalPadding(context);

    final entries = <_LedgerEntry>[];
    for (final inv in invoices) {
      if (inv.isCancelled) continue;
      for (final p in inv.payments) {
        entries.add(_LedgerEntry(payment: p, invoice: inv));
      }
    }
    entries.sort((a, b) => b.payment.date.compareTo(a.payment.date));

    final methods = <String, String>{
      for (final e in entries) e.payment.method: e.payment.methodLabel,
    }..remove('');

    final filtered = entries.where((e) {
      if (_salesOnly != null && e.invoice.isSales != _salesOnly) return false;
      if (_method.isNotEmpty && e.payment.method != _method) return false;
      if (_range != null) {
        final d = e.payment.date;
        if (d.isBefore(_range!.start)) return false;
        // End of the selected end-day, not its midnight.
        if (!d.isBefore(_range!.end.add(const Duration(days: 1)))) return false;
      }
      if (_search.isNotEmpty &&
          !deskFinds(_search, [
            e.invoice.partyName,
            e.invoice.invoiceNumber,
            e.payment.referenceNumber,
            e.payment.amount.toStringAsFixed(2),
          ])) {
        return false;
      }
      return true;
    }).toList();

    final received = filtered
        .where((e) => e.invoice.isSales)
        .fold<double>(0, (s, e) => s + e.payment.amount);
    final paidOut = filtered
        .where((e) => !e.invoice.isSales)
        .fold<double>(0, (s, e) => s + e.payment.amount);
    final range = _range;
    final symbol = Money.symbolOf(context);
    // Until the bills have come, none does not mean that there are none.
    final waiting =
        invoices.isEmpty &&
        (billing.isLoading ||
            (!billing.hasLoaded && billing.errorMessage == null));
    final desk = Desk.of(context);

    return PageScaffold(
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.payments_rounded,
          color: AppTheme.successColor,
          title: 'Payments',
          // On a computer the choice of days says it.
          subtitle: range == null || desk
              ? null
              : '${AppDates.day.format(range.start)} to '
                    '${AppDates.day.format(range.end)}',
        ),
        actions: [
          if (!desk) ...[
            IconButton(
              tooltip: 'Date range',
              icon: const Icon(Icons.date_range_rounded),
              onPressed: _chooseDates,
            ),
            if (_range != null)
              IconButton(
                tooltip: 'Clear range',
                icon: const Icon(Icons.clear_rounded),
                onPressed: () => setState(() => _range = null),
              ),
          ],
        ],
      ),
      // Capped and padded like the other billing screens: it ran edge to edge
      // at a fixed 16 px on every width.
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: desk
                  ? Responsive.contentMaxWidth(context)
                  : Responsive.formMaxWidth(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (billing.errorMessage != null)
                  ProviderErrorBanner(message: billing.errorMessage!),
                if (desk && entries.isNotEmpty) _tools(methods),
                if (!desk && entries.isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                    // One height for both, also when one amount is so long that
                    // it is drawn smaller.
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: MetricCard(
                              label: 'Received',
                              value: Money.short(symbol, received),
                              icon: Icons.south_west_rounded,
                              color: AppTheme.successColor,
                              dense: true,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: MetricCard(
                              label: 'Paid out',
                              value: Money.short(symbol, paidOut),
                              icon: Icons.north_east_rounded,
                              color: AppTheme.warningColor,
                              dense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: hPad,
                      vertical: 6,
                    ),
                    child: Row(spacing: 8, children: _chips(methods)),
                  ),
                ],
                Expanded(
                  child: waiting
                      ? const ShimmerLoading(itemCount: 6)
                      : filtered.isEmpty
                      ? EmptyStateWidget(
                          icon: Icons.payments_rounded,
                          title: entries.isEmpty
                              ? 'No payments yet'
                              : 'No payments found',
                          subtitle: entries.isEmpty
                              ? 'When a bill is paid, the payment shows here.'
                              : 'Try All, or choose other dates.',
                        )
                      : desk
                      ? _table(filtered, symbol, received, paidOut)
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 32),
                          itemCount: filtered.length,
                          itemBuilder: (context, i) => _PaymentRow(
                            entry: filtered[i],
                            symbol: symbol,
                            firstOfDay:
                                i == 0 ||
                                !DateUtils.isSameDay(
                                  filtered[i - 1].payment.date,
                                  filtered[i].payment.date,
                                ),
                            lastOfDay:
                                i == filtered.length - 1 ||
                                !DateUtils.isSameDay(
                                  filtered[i].payment.date,
                                  filtered[i + 1].payment.date,
                                ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _chips(Map<String, String> methods) => [
    for (final (label, salesOnly) in const [
      ('All', null),
      ('Received', true),
      ('Paid out', false),
    ])
      ChoiceChip(
        label: Text(label),
        selected: _salesOnly == salesOnly,
        onSelected: (_) => setState(() => _salesOnly = salesOnly),
      ),
    if (methods.isNotEmpty)
      Container(width: 1, height: 22, color: AppTheme.dividerStrongC(context)),
    for (final MapEntry(key: method, value: label) in methods.entries)
      FilterChip(
        label: Text(label),
        selected: _method == method,
        onSelected: (_) =>
            setState(() => _method = _method == method ? '' : method),
      ),
  ];

  /// One line on a computer: a name or a reference to look for, which payments,
  /// and which days.
  Widget _tools(Map<String, String> methods) => ListTools(
    search: DeskSearch(
      hint: 'Search name, bill, reference or amount',
      onChanged: (words) => setState(() => _search = words),
    ),
    chips: _chips(methods),
    end: _dayChoice(),
  );

  Widget _dayChoice() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTimeRange days(DateTime from, DateTime to) =>
        DateTimeRange(start: from, end: to);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final choices = <(String, DateTimeRange?)>[
      ('All days', null),
      ('Today', days(today, today)),
      ('Yesterday', days(yesterday, yesterday)),
      ('This month', days(DateTime(now.year, now.month), today)),
      (
        'Last month',
        days(
          DateTime(now.year, now.month - 1),
          DateTime(now.year, now.month, 0),
        ),
      ),
    ];
    final range = _range;
    final chosen = choices.where((c) => c.$2 == range).firstOrNull;
    return PopupMenuButton<(String, DateTimeRange?)>(
      tooltip: 'Which days',
      // Null for the last one, which asks for the days.
      onSelected: (choice) => choice.$1.isEmpty
          ? _chooseDates()
          : setState(() => _range = choice.$2),
      itemBuilder: (_) => [
        for (final choice in choices)
          CheckedPopupMenuItem(
            value: choice,
            checked: choice == chosen,
            child: Text(choice.$1),
          ),
        CheckedPopupMenuItem(
          value: const ('', null),
          checked: chosen == null,
          child: const Text('Choose the days'),
        ),
      ],
      child: MenuChoice(
        chosen?.$1 ??
            '${AppDates.shortDay.format(range!.start)} to '
                '${AppDates.day.format(range.end)}',
        icon: Icons.date_range_rounded,
      ),
    );
  }

  Widget _table(
    List<_LedgerEntry> entries,
    String symbol,
    double received,
    double paidOut,
  ) {
    // What came in and went out on each day stands over its payments: that is
    // what one compares with the drawer and the bank.
    final byDay = <DateTime, (double, double)>{};
    for (final e in entries) {
      final (came, went) =
          byDay[DateUtils.dateOnly(e.payment.date)] ?? (0.0, 0.0);
      byDay[DateUtils.dateOnly(e.payment.date)] = e.inbound
          ? (came + e.payment.amount, went)
          : (came, went + e.payment.amount);
    }
    final dayNames = {
      for (final MapEntry(key: day, value: (came, went)) in byDay.entries)
        day: [
          _PaymentRow._dayName(day),
          if (came > 0) '${Money.withSymbol(symbol, came)} in',
          if (went > 0) '${Money.withSymbol(symbol, went)} out',
        ].join(', '),
    };
    void open(_LedgerEntry e) => openRecord(
      context,
      AppRoutes.invoiceDetail,
      arguments: e.invoice.id,
      id: e.id,
    );
    Widget figure(
      BuildContext context,
      _LedgerEntry e,
      bool inbound,
    ) => FigureCell(
      e.inbound == inbound ? Money.withSymbol(symbol, e.payment.amount) : null,
      color: inbound ? AppTheme.success(context) : AppTheme.warning(context),
    );
    return Records<_LedgerEntry>(
      records: entries,
      idOf: (e) => e.id,
      onOpen: open,
      top: 4,
      groupOf: (e) => dayNames[DateUtils.dateOnly(e.payment.date)]!,
      head: DeskSums([
        DeskSum(
          'Received',
          Money.withSymbol(symbol, received),
          color: AppTheme.success(context),
        ),
        DeskSum(
          'Paid out',
          Money.withSymbol(symbol, paidOut),
          color: AppTheme.warning(context),
        ),
        DeskSum('Payments', '${entries.length}'),
      ]),
      card: (context, e) => _PaymentRow(
        entry: e,
        symbol: symbol,
        firstOfDay: true,
        lastOfDay: true,
        named: false,
        onOpen: () => open(e),
      ),
      columns: [
        RecordColumn(
          'Who',
          flex: 3,
          by: (e) => e.invoice.partyName.trim().toLowerCase(),
          cell: (context, e) {
            final name = e.invoice.partyName.trim();
            return NameCell(
              name.isEmpty ? 'No name' : name,
              picture: LetterBlock(
                name.isEmpty ? e.invoice.invoiceNumber : name,
                size: 36,
              ),
              line: [
                if (!Records.roomFor(context, 700)) e.invoice.invoiceNumber,
                if (!Records.roomFor(context, 860)) e.payment.methodLabel,
                if (!Records.roomFor(context, 1000) &&
                    e.payment.referenceNumber.isNotEmpty)
                  'ref ${e.payment.referenceNumber}',
              ].join(', '),
            );
          },
        ),
        RecordColumn(
          'Day',
          width: 100,
          from: 1240,
          by: (e) => e.payment.date,
          cell: (_, e) => TextCell(AppDates.day.format(e.payment.date)),
        ),
        RecordColumn(
          'Bill',
          width: 112,
          from: 700,
          by: (e) => e.invoice.invoiceNumber,
          cell: (_, e) => TextCell(e.invoice.invoiceNumber),
        ),
        RecordColumn(
          'Paid by',
          width: 116,
          from: 860,
          by: (e) => e.payment.methodLabel,
          cell: (_, e) => TextCell(e.payment.methodLabel),
        ),
        if (entries.any((e) => e.payment.referenceNumber.isNotEmpty))
          RecordColumn(
            'Reference',
            width: 140,
            from: 1000,
            by: (e) => e.payment.referenceNumber.isEmpty
                ? null
                : e.payment.referenceNumber,
            cell: (_, e) => TextCell(e.payment.referenceNumber),
          ),
        RecordColumn(
          'In',
          width: 116,
          end: true,
          by: (e) => e.inbound ? e.payment.amount : null,
          cell: (context, e) => figure(context, e, true),
        ),
        RecordColumn(
          'Out',
          width: 116,
          end: true,
          by: (e) => e.inbound ? null : e.payment.amount,
          cell: (context, e) => figure(context, e, false),
        ),
      ],
    );
  }
}

/// One payment. The payments of a day stand together as one panel under the
/// name of the day; each draws its own part of it, so a busy day is still built
/// row by row while it is scrolled.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.entry,
    required this.symbol,
    required this.firstOfDay,
    required this.lastOfDay,
    this.named = true,
    this.onOpen,
  });

  /// False where the name of the day stands over it already.
  final bool named;
  final VoidCallback? onOpen;
  final _LedgerEntry entry;
  final String symbol;
  final bool firstOfDay;
  final bool lastOfDay;

  static String _dayName(DateTime date) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(date, now)) return 'Today';
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (DateUtils.isSameDay(date, yesterday)) return 'Yesterday';
    return AppDates.day.format(date);
  }

  @override
  Widget build(BuildContext context) {
    final invoice = entry.invoice;
    final payment = entry.payment;
    final inbound = invoice.isSales;
    final name = invoice.partyName.trim();
    const corner = Radius.circular(AppTheme.radiusLG);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (firstOfDay && named)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
            child: Text(
              _dayName(payment.date),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        Material(
          color: AppTheme.glassContent(context),
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.vertical(
            top: firstOfDay ? corner : Radius.zero,
            bottom: lastOfDay ? corner : Radius.zero,
          ),
          child: InkWell(
            // The route takes the invoice id. Passing the model made the route
            // builder's `as String?` cast throw, so tapping a payment failed.
            onTap:
                onOpen ??
                () => Navigator.pushNamed(
                  context,
                  AppRoutes.invoiceDetail,
                  arguments: invoice.id,
                ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  LetterBlock(
                    name.isEmpty ? invoice.invoiceNumber : name,
                    size: 40,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? invoice.invoiceNumber : name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            payment.methodLabel,
                            if (name.isNotEmpty) invoice.invoiceNumber,
                            if (payment.referenceNumber.isNotEmpty)
                              'ref ${payment.referenceNumber}',
                          ].join(', '),
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  RowAmount(
                    '${inbound ? '+' : '-'} ${Money.withSymbol(symbol, payment.amount)}',
                    style: AppTheme.display(
                      15,
                      weight: FontWeight.w700,
                      color: inbound
                          ? AppTheme.success(context)
                          : AppTheme.warning(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (lastOfDay)
          const SizedBox(height: 8)
        else
          ColoredBox(
            color: AppTheme.glassContent(context),
            child: Divider(
              height: 1,
              indent: 66,
              color: AppTheme.dividerC(context),
            ),
          ),
      ],
    );
  }
}
