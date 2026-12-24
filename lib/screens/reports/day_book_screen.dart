import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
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
import '../../utils/whatsapp_share.dart';
import '../../widgets/permission_gate.dart';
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
    return ReportPage(
      title: 'Day book',
      showDays: false,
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
        TileGrid(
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
        ),
        if (accounts.isNotEmpty)
          ReportCard(
            title: 'By how it was paid',
            child: Column(
              children: [
                for (final a in accounts) _Account(account: a, symbol: symbol),
              ],
            ),
          ),
        if (report.entries.isEmpty)
          ReportCard(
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
          )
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
