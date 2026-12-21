import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../services/day_book_service.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';

/// Daily cash, bank, UPI, card and cheque ledger combining invoice payments,
/// expenses, and till cash movements.
class DayBookScreen extends StatefulWidget {
  const DayBookScreen({super.key});

  @override
  State<DayBookScreen> createState() => _DayBookScreenState();
}

class _DayBookScreenState extends State<DayBookScreen> {
  DateTime _date = DateTime.now();
  static final _dateFmt = DateFormat('dd MMM yyyy');
  static final _timeFmt = DateFormat('HH:mm');
  static final _fileDateFmt = DateFormat('yyyy-MM-dd');

  void _shiftDay(int delta) {
    setState(() => _date = _date.add(Duration(days: delta)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _exportCsv(DayBookReport report) async {
    final buf = StringBuffer()
      ..writeln('Time,Kind,Title,Details,Account,Inflow,Outflow');
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    for (final e in report.entries) {
      buf.writeln(
        [
          esc(_timeFmt.format(e.timestamp)),
          esc(e.kind.name),
          esc(e.title),
          esc(e.subtitle),
          esc(DayBookService.accountLabel(e.account)),
          e.inflow.toStringAsFixed(2),
          e.outflow.toStringAsFixed(2),
        ].join(','),
      );
    }
    final name = 'day_book_${_fileDateFmt.format(report.date)}.csv';
    try {
      await file_helper.saveAndShareFile(name, utf8.encode(buf.toString()));
      if (mounted) showSuccessSnackBar(context, 'Exported $name');
    } catch (e) {
      if (mounted) showErrorSnackBar(context, 'Export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewReports,
      featureName: 'Day Book & Cash',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final invoices = context.watch<BillingProvider>().invoices;
    final expenses = context.watch<ExpenseProvider>().expenses;
    final sessions = context.watch<RegisterSessionProvider>().sessions;
    final bs = context.watch<BillingSettingsProvider>().settings;
    final symbol = Money.symbolOrFallback(bs.currencySymbol);

    final report = DayBookService.build(
      date: _date,
      invoices: invoices,
      expenses: expenses,
      sessions: sessions,
      openingBalances: bs.accountOpeningBalances,
    );

    return AppScreenScaffold(
      icon: Icons.menu_book_rounded,
      title: 'Day Book & Cash',
      subtitle: _dateFmt.format(_date),
      iconColor: AppTheme.primaryColor,
      actions: [
        if (report.entries.isNotEmpty)
          IconButton(
            tooltip: 'Export CSV',
            icon: const Icon(Icons.download_rounded),
            onPressed: () => _exportCsv(report),
          ),
      ],
      header: Row(
        children: [
          IconButton(
            onPressed: () => _shiftDay(-1),
            icon: const Icon(Icons.chevron_left_rounded),
            tooltip: 'Previous day',
          ),
          Expanded(
            child: InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _dateFmt.format(_date),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: () => _shiftDay(1),
            icon: const Icon(Icons.chevron_right_rounded),
            tooltip: 'Next day',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: MetricCard(
                  label: 'Inflow',
                  value: Money.withSymbol(symbol, report.totalInflow),
                  icon: Icons.south_west_rounded,
                  color: AppTheme.successColor,
                  dense: true,
                  index: 0,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricCard(
                  label: 'Outflow',
                  value: Money.withSymbol(symbol, report.totalOutflow),
                  icon: Icons.north_east_rounded,
                  color: AppTheme.dangerColor,
                  dense: true,
                  index: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GlassPanel(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Account Balances',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textTer(context),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final acct in report.accounts)
                      SizedBox(
                        width: 132,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DayBookService.accountLabel(acct.account),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                            Text(
                              Money.withSymbol(symbol, acct.closing),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTheme.tabular,
                                color: acct.closing < 0
                                    ? AppTheme.danger(context)
                                    : AppTheme.textPri(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (report.entries.isEmpty)
            const EmptyStateWidget(
              icon: Icons.menu_book_rounded,
              title: 'No entries on this day',
              subtitle:
                  'Payments received, bills paid, expenses and till cash '
                  'movements appear here automatically.',
            )
          else
            for (var i = 0; i < report.entries.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AnimatedListItem(
                  index: i,
                  child: _EntryTile(
                    entry: report.entries[i],
                    symbol: symbol,
                    timeText: _timeFmt.format(report.entries[i].timestamp),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.symbol,
    required this.timeText,
  });

  final DayBookEntry entry;
  final String symbol;
  final String timeText;

  @override
  Widget build(BuildContext context) {
    final isIn = entry.inflow > 0;
    final amount = isIn ? entry.inflow : entry.outflow;
    final color = isIn
        ? AppTheme.success(context)
        : AppTheme.danger(context);

    return GlassPanel(
      borderRadius: 12,
      useContentVariant: true,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(
            isIn ? Icons.south_west_rounded : Icons.north_east_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  [
                    timeText,
                    DayBookService.accountLabel(entry.account),
                    if (entry.subtitle.isNotEmpty) entry.subtitle,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${isIn ? '+' : '-'}${Money.withSymbol(symbol, amount)}',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
