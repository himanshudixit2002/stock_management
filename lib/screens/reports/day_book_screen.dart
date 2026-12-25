import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/day_book_service.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart';
import 'report_data.dart';
import 'widgets/report_kit.dart';

/// Every rupee in and out on one day, and what is left of it.
class DayBookScreen extends StatefulWidget {
  const DayBookScreen({super.key});

  @override
  State<DayBookScreen> createState() => _DayBookScreenState();
}

class _DayBookScreenState extends State<DayBookScreen> {
  DateTime _date = _dayOf(DateTime.now());

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    // Opened straight from the menu, nothing else had loaded these two, and the
    // day's rent was simply not in the book.
    loadExpenses(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty &&
          FeatureVisibility.read(
            context,
          ).has(AppPermissions.viewRegisterSessions)) {
        context.read<RegisterSessionProvider>().initialize(
          companyId: companyId,
        );
      }
    });
  }

  bool get _isToday => _date == _dayOf(DateTime.now());

  void _shift(int days) {
    HapticFeedback.selectionClick();
    // By the calendar: adding 24 hours can land on the same day twice when the
    // clocks change.
    setState(() => _date = DateTime(_date.year, _date.month, _date.day + days));
  }

  Future<void> _pick() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _date = _dayOf(picked));
  }

  Future<void> _file(DayBookReport report) async {
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final text = StringBuffer()
      ..writeln('Time,What,Who,How,Money in,Money out');
    for (final e in report.entries) {
      text.writeln(
        [
          esc(AppDates.time.format(e.timestamp)),
          esc(e.title),
          esc(e.subtitle),
          esc(DayBookService.accountLabel(e.account)),
          e.inflow.toStringAsFixed(2),
          e.outflow.toStringAsFixed(2),
        ].join(','),
      );
    }
    try {
      await file_helper.saveAndShareFile(
        'day_book_${AppDates.isoDay.format(report.date)}.csv',
        // The mark makes Excel read the names as they were written.
        [0xEF, 0xBB, 0xBF, ...utf8.encode(text.toString())],
      );
    } catch (_) {
      if (mounted) {
        showErrorSnackBar(context, 'Could not make the file. Try again.');
      }
    }
  }

  Future<void> _send(DayBookReport report, String symbol) async {
    final bills = context.read<BillingSettingsProvider>().settings.businessName;
    final shop = bills.trim().isNotEmpty
        ? bills.trim()
        : context.read<AuthProvider>().currentUser?.companyName ?? '';
    String money(double v) => Money.short(symbol, v);
    final message = [
      if (shop.isNotEmpty) '*$shop*',
      'Day book, ${AppDates.of('EEE, d MMM yyyy').format(report.date)}',
      '',
      'Money in: ${money(report.totalInflow)}',
      for (final a in report.accounts)
        if (a.inflow > 0)
          '  ${DayBookService.accountLabel(a.account)} ${money(a.inflow)}',
      'Money out: ${money(report.totalOutflow)}',
      for (final e in report.entries.where((e) => e.outflow > 0).take(8))
        '  ${e.title} ${money(e.outflow)}',
      '*Left of the day: ${money(report.netFlow)}*',
    ].join('\n');
    final ok = await WhatsAppShare.shareText(phone: '', message: message);
    if (!ok && mounted) showErrorSnackBar(context, 'Could not open WhatsApp.');
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    featureName: 'Day book',
    child: ReportScope(builder: _page),
  );

  Widget _page(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final report = DayBookService.build(
      date: _date,
      invoices: context.watch<BillingProvider>().invoices,
      expenses: context.watch<ExpenseProvider>().expenses,
      sessions: context.watch<RegisterSessionProvider>().sessions,
    );
    final left = report.netFlow;
    final accounts = [
      for (final a in report.accounts)
        if (a.inflow > 0 || a.outflow > 0) a,
    ];
    final desk = ReportPage.onDesk(context);
    final sums = TileGrid(
      minWidth: 104,
      tiles: [
        FigureTile(
          icon: Icons.south_west_rounded,
          label: 'In',
          value: reportMoney(symbol, report.totalInflow),
          color: AppTheme.success(context),
        ),
        FigureTile(
          icon: Icons.north_east_rounded,
          label: 'Out',
          value: reportMoney(symbol, report.totalOutflow),
          color: report.totalOutflow > 0 ? AppTheme.danger(context) : null,
        ),
        FigureTile(
          icon: Icons.account_balance_wallet_rounded,
          label: 'Left',
          value: reportMoney(symbol, left),
        ),
      ],
    );
    final paid = [
      if (accounts.isNotEmpty)
        ReportCard(
          title: 'By how it was paid',
          child: Column(
            children: [
              for (final a in accounts) _Account(account: a, symbol: symbol),
            ],
          ),
        ),
    ];
    final empty = ReportCard(
      child: NothingHere(
        icon: Icons.menu_book_rounded,
        text: _isToday
            ? 'No money in or out yet today.\nPayments and expenses show '
                  'here by themselves.'
            : 'No money in or out on this day.',
        actionLabel: _isToday ? 'See yesterday' : 'Back to today',
        onAction: _isToday
            ? () => _shift(-1)
            : () => setState(() => _date = _dayOf(DateTime.now())),
      ),
    );
    return ReportPage(
      title: 'Day book',
      showDays: false,
      maxWidth: desk ? ReportPage.widest : 860,
      side: [...paid, _calendar(context)],
      table: desk
          ? (context, foot) =>
                _table(context, report, symbol, sums, empty, foot)
          : null,
      actions: [
        const HideAmountsButton(),
        if (report.entries.isNotEmpty) ...[
          IconButton(
            tooltip: 'Save as a file',
            icon: const Icon(Icons.download_rounded),
            onPressed: () => _file(report),
          ),
          IconButton(
            tooltip: 'Send on WhatsApp',
            icon: const Icon(Icons.ios_share_rounded, size: 21),
            onPressed: () => _send(report, symbol),
          ),
        ],
      ],
      children: [
        _day(context),
        sums,
        ...paid,
        if (report.entries.isEmpty)
          empty
        else
          ReportCard(
            title: report.entries.length == 1
                ? '1 entry'
                : '${report.entries.length} entries',
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Column(
              children: [
                for (final (i, e) in report.entries.indexed) ...[
                  if (i > 0)
                    Divider(height: 1, color: AppTheme.dividerC(context)),
                  _Entry(entry: e, symbol: symbol),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// The entries in columns, under what came in, went out and is left.
  Widget _table(
    BuildContext context,
    DayBookReport report,
    String symbol,
    Widget sums,
    Widget empty,
    Widget? foot,
  ) {
    final bills = !FeatureVisibility.watch(context).allowsId('invoices')
        ? const <int, InvoiceModel>{}
        : _bills(report, context.watch<BillingProvider>().invoices);
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [_day(context), sums],
    );
    if (report.entries.isEmpty) {
      final room = Responsive.horizontalPadding(context);
      return ListView(
        padding: EdgeInsets.fromLTRB(room, 4, room, 24),
        children: [head, const SizedBox(height: 12), empty, ?foot],
      );
    }
    void open(int i) {
      if (bills[i] case final bill?) {
        openRecord(
          context,
          AppRoutes.invoiceDetail,
          arguments: bill.id,
          id: '$i',
        );
      }
    }

    return Records<(int, DayBookEntry)>(
      records: [...report.entries.indexed],
      idOf: (r) => '${r.$1}',
      onOpen: bills.isEmpty ? null : (r) => open(r.$1),
      head: head,
      foot: foot,
      top: 4,
      card: (_, r) => ReportCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _Entry(entry: r.$2, symbol: symbol),
      ),
      columns: [
        RecordColumn(
          'What',
          flex: 3,
          by: (r) => r.$2.title.toLowerCase(),
          cell: (context, r) => NameCell(
            r.$2.title,
            line: [
              if (!Records.roomFor(context, 640))
                DayBookService.accountLabel(r.$2.account),
              r.$2.subtitle.trim(),
            ].where((w) => w.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'Time',
          width: 72,
          by: (r) => r.$2.timestamp,
          cell: (_, r) => TextCell(AppDates.time.format(r.$2.timestamp)),
        ),
        RecordColumn(
          'How',
          width: 92,
          from: 640,
          by: (r) => DayBookService.accountLabel(r.$2.account),
          cell: (context, r) {
            final name = paymentName(r.$2.account);
            return Row(
              spacing: 8,
              children: [
                Icon(
                  paymentIcon(name),
                  size: 18,
                  color: paymentColor(context, name),
                ),
                Expanded(
                  child: TextCell(DayBookService.accountLabel(r.$2.account)),
                ),
              ],
            );
          },
        ),
        RecordColumn(
          'In',
          width: 96,
          end: true,
          by: (r) => r.$2.inflow > 0 ? r.$2.inflow : null,
          cell: (context, r) => FigureCell(
            r.$2.inflow > 0 ? exactMoney(symbol, r.$2.inflow) : null,
            color: AppTheme.success(context),
          ),
        ),
        RecordColumn(
          'Out',
          width: 96,
          end: true,
          by: (r) => r.$2.inflow > 0 ? null : r.$2.outflow,
          cell: (context, r) => FigureCell(
            r.$2.inflow > 0 ? null : exactMoney(symbol, r.$2.outflow),
            color: AppTheme.danger(context),
          ),
        ),
        if (bills.isNotEmpty)
          RecordColumn(
            '',
            width: 20,
            cell: (context, r) => bills[r.$1] == null
                ? const SizedBox.shrink()
                : Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppTheme.textTer(context),
                  ),
          ),
      ],
    );
  }

  /// The bill behind each entry that is a payment of one.
  static Map<int, InvoiceModel> _bills(
    DayBookReport report,
    List<InvoiceModel> invoices,
  ) {
    final paid = <DateTime, List<InvoiceModel>>{};
    for (final i in invoices) {
      for (final p in i.payments) {
        if (_dayOf(p.date) == _dayOf(report.date)) (paid[p.date] ??= []).add(i);
      }
    }
    return {
      for (final (at, e) in report.entries.indexed)
        if (e.kind == DayBookEntryKind.saleReceipt ||
            e.kind == DayBookEntryKind.purchasePayment)
          at: ?paid[e.timestamp]
              ?.where((i) => e.title.endsWith(' ${i.invoiceNumber}'))
              .firstOrNull,
    };
  }

  /// Any day with one click. On a phone it opens over the page.
  Widget _calendar(BuildContext context) => ReportCard(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Theme(
      data: Theme.of(context).copyWith(
        datePickerTheme: DatePickerTheme.of(context).copyWith(
          // The app's colour for today is the one of the chosen day's ground, so
          // today could not be read while it was chosen.
          todayForegroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Theme.of(context).colorScheme.onPrimary
                : AppTheme.primary(context),
          ),
        ),
      ),
      child: CalendarDatePicker(
        // It only looks at the day it is given once.
        key: ValueKey(_date),
        initialDate: _date,
        firstDate: DateTime(2020),
        lastDate: DateTime.now(),
        onDateChanged: (day) => setState(() => _date = _dayOf(day)),
      ),
    ),
  );

  Widget _day(BuildContext context) => ReportCard(
    padding: const EdgeInsets.all(4),
    child: Row(
      children: [
        IconButton(
          tooltip: 'The day before',
          icon: const Icon(Icons.chevron_left_rounded, size: 28),
          onPressed: () => _shift(-1),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            onTap: _pick,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '${_isToday ? 'Today, ' : ''}'
                '${AppDates.of('EEE, d MMM yyyy').format(_date)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'The next day',
          icon: const Icon(Icons.chevron_right_rounded, size: 28),
          onPressed: _isToday ? null : () => _shift(1),
        ),
      ],
    ),
  );
}

class _Account extends StatelessWidget {
  const _Account({required this.account, required this.symbol});

  final AccountBalance account;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final name = DayBookService.accountLabel(account.account);
    Widget amount(String sign, double v, Color color) => Padding(
      padding: const EdgeInsets.only(left: 14),
      child: Text(
        '$sign ${exactMoney(symbol, v)}',
        textAlign: TextAlign.right,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          fontFeatures: AppTheme.tabular,
          color: color,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            paymentIcon(paymentName(account.account)),
            size: 18,
            color: paymentColor(context, paymentName(account.account)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
            ),
          ),
          if (account.inflow > 0)
            amount('+', account.inflow, AppTheme.success(context)),
          if (account.outflow > 0)
            amount('−', account.outflow, AppTheme.danger(context)),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.symbol});

  final DayBookEntry entry;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final isIn = entry.inflow > 0;
    final color = isIn ? AppTheme.success(context) : AppTheme.danger(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(
            isIn ? Icons.south_west_rounded : Icons.north_east_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  [
                    AppDates.time.format(entry.timestamp),
                    DayBookService.accountLabel(entry.account),
                    if (entry.subtitle.trim().isNotEmpty) entry.subtitle.trim(),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${isIn ? '+' : '−'} '
            '${exactMoney(symbol, isIn ? entry.inflow : entry.outflow)}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTheme.tabular,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
