import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../services/gst_export_service.dart';
import '../../services/tally_export_service.dart';
import '../../services/tax_summary_service.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart';
import 'widgets/report_kit.dart';

String _bills(int count) => count == 1 ? '1 bill' : '$count bills';

String _debitNotes(int count) =>
    count == 1 ? '1 debit note' : '$count debit notes';

/// Period tax position, built from the invoices already on file.
class TaxSummaryScreen extends StatefulWidget {
  const TaxSummaryScreen({super.key});

  @override
  State<TaxSummaryScreen> createState() => _TaxSummaryScreenState();
}

class _TaxSummaryScreenState extends State<TaxSummaryScreen> {
  late TaxPeriod _period = TaxPeriod.month(DateTime.now());

  void _setKind(TaxPeriodKind kind) {
    final anchor = _period.start;
    setState(() {
      _period = switch (kind) {
        TaxPeriodKind.month => TaxPeriod.month(anchor),
        TaxPeriodKind.quarter => TaxPeriod.quarter(anchor),
        TaxPeriodKind.financialYear => TaxPeriod.financialYear(anchor),
        TaxPeriodKind.custom => _period,
      };
    });
  }

  void _shift(int steps) => setState(() => _period = _period.shift(steps));

  Future<void> _export(String kind) async {
    final invoices = context.read<BillingProvider>().invoices;
    final bs = context.read<BillingSettingsProvider>().settings;
    try {
      final result = switch (kind) {
        'gstr1' => GstExportService.buildGstr1Excel(invoices, _period, bs),
        'gstr3b' => GstExportService.buildGstr3bExcel(invoices, _period, bs),
        'tally' => TallyExportService.exportVouchers(
          invoices.where((i) => _period.contains(i.invoiceDate)).toList(),
          bs,
        ),
        _ => null,
      };
      if (result == null) return;
      await file_helper.saveAndShareFile(result.fileName, result.bytes);
      if (mounted) {
        showSuccessSnackBar(context, 'Exported ${result.fileName}');
      }
    } catch (e) {
      if (mounted) showErrorSnackBar(context, 'Export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewTaxReports,
      featureName: 'Tax summary',
      child: ReportScope(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final summary = TaxSummaryService.build(billing.invoices, _period);
    final symbol = Money.symbolOf(context);
    final desk = ReportPage.onDesk(context);
    final empty = EmptyStateWidget(
      icon: Icons.receipt_long_rounded,
      title: 'Nothing to report for ${_period.label}',
      subtitle:
          'Only finished invoices count for tax. Drafts and cancelled ones '
          'are left out.',
    );

    return AppScreenScaffold(
      icon: Icons.receipt_long_rounded,
      title: 'Tax summary',
      iconColor: AppTheme.infoColor,
      maxWidth: desk
          ? ReportPage.widest + 2 * Responsive.horizontalPadding(context)
          : null,
      isLoading: billing.isLoading && billing.invoices.isEmpty,
      actions: [
        const HideAmountsButton(),
        PopupMenuButton<String>(
          tooltip: 'Export tax reports',
          icon: desk ? null : const Icon(Icons.download_rounded),
          onSelected: _export,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'gstr1', child: Text('Export GSTR-1 (Excel)')),
            PopupMenuItem(
              value: 'gstr3b',
              child: Text('Export GSTR-3B (Excel)'),
            ),
            PopupMenuItem(value: 'tally', child: Text('Export Tally XML')),
          ],
          child: desk
              ? const MenuChoice(
                  'Files for your accountant',
                  icon: Icons.download_rounded,
                )
              : null,
        ),
      ],
      header: desk
          ? null
          : _PeriodBar(
              period: _period,
              onKindChanged: _setKind,
              onShift: _shift,
            ),
      // The line with the months stays, or there would be no way to another one.
      isEmpty: summary.isEmpty && !desk,
      emptyState: empty,
      body: desk
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PeriodLine(
                  period: _period,
                  onKindChanged: _setKind,
                  onShift: _shift,
                ),
                Expanded(
                  child: summary.isEmpty
                      ? empty
                      : _Sides(summary: summary, symbol: symbol),
                ),
              ],
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                Responsive.horizontalPadding(context),
                8,
                Responsive.horizontalPadding(context),
                32,
              ),
              children: [
                _Totals(summary: summary, symbol: symbol),
                const SizedBox(height: 16),
                _SlabTable(
                  title: 'On what you sold',
                  subtitle: 'Tax you took from customers',
                  side: summary.output,
                  accent: AppTheme.success(context),
                  symbol: symbol,
                  index: 0,
                ),
                if (summary.credits.documentCount > 0) ...[
                  const SizedBox(height: 12),
                  _SlabTable(
                    title: 'Credit notes',
                    subtitle: 'Taken off, because goods came back',
                    side: summary.credits,
                    accent: AppTheme.warning(context),
                    symbol: symbol,
                    index: 1,
                  ),
                ],
                const SizedBox(height: 12),
                _SlabTable(
                  title: 'On what you bought',
                  subtitle:
                      'Tax you paid to suppliers. It comes off what you owe',
                  side: summary.input,
                  accent: AppTheme.indigo(context),
                  symbol: symbol,
                  index: 2,
                ),
                if (summary.debits.documentCount > 0) ...[
                  const SizedBox(height: 12),
                  _SlabTable(
                    title: 'Debit notes',
                    subtitle: 'Taken off, because goods went back',
                    side: summary.debits,
                    accent: AppTheme.warning(context),
                    symbol: symbol,
                    index: 3,
                  ),
                ],
                if (summary.excludedCount > 0) ...[
                  const SizedBox(height: 12),
                  _ExcludedNote(count: summary.excludedCount),
                ],
                const SizedBox(height: 12),
                const _Disclaimer(),
              ],
            ),
    );
  }
}

/// To the paisa with both places, as on a form, or dots while amounts are hidden.
String _money(String symbol, double value) => HiddenAmounts.instance.value
    ? '$symbol ${HiddenAmounts.dots}'
    : Money.withSymbol(symbol, value);

/// Sold and bought beside each other, for they are read against each other, and
/// what comes of it at the side.
class _Sides extends StatelessWidget {
  const _Sides({required this.summary, required this.symbol});

  final TaxSummary summary;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final room = Responsive.horizontalPadding(context);
    final payable = summary.netPayable;
    final back = payable < 0;
    String money(double v) => _money(symbol, v);
    Widget rates(String title, String hint, TaxSide side) => ReportCard(
      title: title,
      hint: hint,
      child: side.slabs.isEmpty
          ? Text(
              'No documents in this period.',
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            )
          : FigureTable(
              heads: const ['Rate', 'Bills', 'Value', 'Tax'],
              rows: [
                for (final slab in side.slabs)
                  [
                    '${_SlabTable._trim(slab.rate)}%',
                    '${slab.documentCount}',
                    money(slab.taxableValue),
                    money(slab.taxAmount),
                  ],
              ],
              total: [
                'In all',
                '',
                money(side.taxableValue),
                money(side.taxAmount),
              ],
            ),
    );
    // What was taken off stands under what it is taken off from.
    final sold = [
      rates('On what you sold', 'Tax you took from customers', summary.output),
      if (summary.credits.documentCount > 0)
        rates(
          'Credit notes',
          'Taken off, because goods came back',
          summary.credits,
        ),
    ];
    final bought = [
      rates(
        'On what you bought',
        'Tax you paid to suppliers. It comes off what you owe',
        summary.input,
      ),
      if (summary.debits.documentCount > 0)
        rates(
          'Debit notes',
          'Taken off, because goods went back',
          summary.debits,
        ),
    ];
    final answer = [
      AnswerCard(
        label: back ? 'Comes back to you' : 'To pay the government',
        value: money(payable.abs()),
        color: back ? AppTheme.info(context) : AppTheme.warning(context),
        words: 'Collected, less returns and less what you paid',
        lines: [
          AnswerLine(
            'Collected, on ${_bills(summary.output.documentCount)}',
            money(summary.netOutputTax),
            color: AppTheme.success(context),
          ),
          AnswerLine(
            'Paid to suppliers, on ${_bills(summary.input.documentCount)}'
            '${summary.debits.documentCount > 0 ? ' and ${_debitNotes(summary.debits.documentCount)}' : ''}',
            money(summary.netInputTax),
            color: AppTheme.indigo(context),
          ),
        ],
      ),
      ReportCard(
        title: 'What you collected',
        child: Column(
          children: [
            AnswerLine(
              'CGST collected',
              money(summary.output.cgst - summary.credits.cgst),
            ),
            AnswerLine(
              'SGST collected',
              money(summary.output.sgst - summary.credits.sgst),
            ),
            AnswerLine(
              'IGST collected',
              money(summary.output.igst - summary.credits.igst),
            ),
          ],
        ),
      ),
      if (summary.excludedCount > 0)
        _ExcludedNote(count: summary.excludedCount),
      const _Disclaimer(),
    ];
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(room, 4, room, 32),
        child: box.maxWidth >= 1040
            ? ReportColumns([sold, bought, answer], shares: const [6, 6, 5])
            : box.maxWidth >= 760
            ? ReportColumns(
                [
                  [...sold, ...bought],
                  answer,
                ],
                shares: const [6, 5],
              )
            : ReportColumns([
                [...answer, ...sold, ...bought],
              ]),
      ),
    );
  }
}

/// The month, and whether it is a month, in one line on a computer.
class _PeriodLine extends StatelessWidget {
  const _PeriodLine({
    required this.period,
    required this.onKindChanged,
    required this.onShift,
  });

  final TaxPeriod period;
  final ValueChanged<TaxPeriodKind> onKindChanged;
  final ValueChanged<int> onShift;

  @override
  Widget build(BuildContext context) => ListTools(
    chips: [
      IconButton(
        onPressed: () => onShift(-1),
        icon: const Icon(Icons.chevron_left_rounded),
        tooltip: 'Previous period',
      ),
      ConstrainedBox(
        // The arrow after it stays under the mouse from month to month.
        constraints: const BoxConstraints(minWidth: 150),
        child: Center(
          child: Text(
            period.label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
      ),
      IconButton(
        onPressed: () => onShift(1),
        icon: const Icon(Icons.chevron_right_rounded),
        tooltip: 'Next period',
      ),
      const SizedBox(width: 8),
      ..._kindChips(period, onKindChanged),
    ],
  );
}

const _kinds = [
  TaxPeriodKind.month,
  TaxPeriodKind.quarter,
  TaxPeriodKind.financialYear,
];

String _nameOf(TaxPeriodKind kind) => switch (kind) {
  TaxPeriodKind.month => 'Month',
  TaxPeriodKind.quarter => 'Quarter',
  TaxPeriodKind.financialYear => 'Year (April to March)',
  TaxPeriodKind.custom => 'Custom',
};

List<Widget> _kindChips(
  TaxPeriod period,
  ValueChanged<TaxPeriodKind> onChanged,
) => [
  for (final kind in _kinds)
    ChoiceChip(
      label: Text(_nameOf(kind)),
      selected: period.kind == kind,
      onSelected: (_) => onChanged(kind),
    ),
];

/// One line that stays on top on a phone. With the kinds as chips below it, it took
/// almost a third of the page.
class _PeriodBar extends StatelessWidget {
  const _PeriodBar({
    required this.period,
    required this.onKindChanged,
    required this.onShift,
  });

  final TaxPeriod period;
  final ValueChanged<TaxPeriodKind> onKindChanged;
  final ValueChanged<int> onShift;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        onPressed: () => onShift(-1),
        icon: const Icon(Icons.chevron_left_rounded),
        tooltip: 'Previous period',
      ),
      Expanded(
        child: PopupMenuButton<TaxPeriodKind>(
          tooltip: 'Month, quarter or year',
          initialValue: period.kind,
          onSelected: onKindChanged,
          itemBuilder: (_) => [
            for (final kind in _kinds)
              PopupMenuItem(value: kind, child: Text(_nameOf(kind))),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Flexible(
                  child: Text(
                    period.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ),
          ),
        ),
      ),
      IconButton(
        onPressed: () => onShift(1),
        icon: const Icon(Icons.chevron_right_rounded),
        tooltip: 'Next period',
      ),
    ],
  );
}

class _Totals extends StatelessWidget {
  const _Totals({required this.summary, required this.symbol});

  final TaxSummary summary;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final payable = summary.netPayable;
    final isRefund = payable < 0;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'Collected',
                value: _money(symbol, summary.netOutputTax),
                icon: Icons.trending_up_rounded,
                color: AppTheme.success(context),
                caption: 'On ${_bills(summary.output.documentCount)}',
                index: 0,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                label: 'Paid to suppliers',
                value: _money(symbol, summary.netInputTax),
                icon: Icons.trending_down_rounded,
                color: AppTheme.indigo(context),
                caption:
                    'On ${_bills(summary.input.documentCount)}'
                    '${summary.debits.documentCount > 0 ? ' · ${_debitNotes(summary.debits.documentCount)}' : ''}',
                index: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        MetricCard(
          label: isRefund ? 'Comes back to you' : 'To pay the government',
          value: _money(symbol, payable.abs()),
          icon: isRefund
              ? Icons.account_balance_wallet_rounded
              : Icons.account_balance_rounded,
          color: isRefund ? AppTheme.info(context) : AppTheme.warning(context),
          caption: 'Collected, less returns and less what you paid',
          index: 2,
        ),
        const SizedBox(height: 10),
        GlassPanel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: _SplitMini(
                  label: 'CGST collected',
                  value: _money(
                    symbol,
                    summary.output.cgst - summary.credits.cgst,
                  ),
                ),
              ),
              Expanded(
                child: _SplitMini(
                  label: 'SGST collected',
                  value: _money(
                    symbol,
                    summary.output.sgst - summary.credits.sgst,
                  ),
                ),
              ),
              Expanded(
                child: _SplitMini(
                  label: 'IGST collected',
                  value: _money(
                    symbol,
                    summary.output.igst - summary.credits.igst,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SlabTable extends StatelessWidget {
  const _SlabTable({
    required this.title,
    required this.subtitle,
    required this.side,
    required this.accent,
    required this.symbol,
    required this.index,
  });

  final String title;
  final String subtitle;
  final TaxSide side;
  final Color accent;
  final String symbol;
  final int index;

  @override
  Widget build(BuildContext context) {
    return AnimatedListItem(
      index: index,
      child: GlassPanel(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.percent_rounded, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (side.slabs.isEmpty)
              Text(
                'No documents in this period.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              )
            else ...[
              // Horizontally scrollable so three money columns stay readable on
              // a phone instead of wrapping into an unreadable stack.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: MediaQuery.sizeOf(context).width - 96,
                  ),
                  child: DataTable(
                    columnSpacing: 24,
                    headingRowHeight: 36,
                    dataRowMinHeight: 40,
                    dataRowMaxHeight: 48,
                    columns: const [
                      DataColumn(label: Text('Rate')),
                      DataColumn(label: Text('Value'), numeric: true),
                      DataColumn(label: Text('Tax'), numeric: true),
                      DataColumn(label: Text('Bills'), numeric: true),
                    ],
                    rows: [
                      for (final slab in side.slabs)
                        DataRow(
                          cells: [
                            DataCell(
                              Text(
                                '${_trim(slab.rate)}%',
                                style: const TextStyle(
                                  fontFeatures: AppTheme.tabular,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                _money(symbol, slab.taxableValue),
                                style: const TextStyle(
                                  fontFeatures: AppTheme.tabular,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                _money(symbol, slab.taxAmount),
                                style: const TextStyle(
                                  fontFeatures: AppTheme.tabular,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${slab.documentCount}',
                                style: const TextStyle(
                                  fontFeatures: AppTheme.tabular,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Total taxable ${_money(symbol, side.taxableValue)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _money(symbol, side.taxAmount),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "18" rather than "18.0", but "2.5" kept intact.
  static String _trim(double rate) {
    if (rate == rate.roundToDouble()) return rate.toStringAsFixed(0);
    return rate.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }
}

class _ExcludedNote extends StatelessWidget {
  const _ExcludedNote({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(
            Icons.filter_alt_off_rounded,
            size: 18,
            color: AppTheme.warning(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$count document${count == 1 ? '' : 's'} in these days ${count == 1 ? 'was' : 'were'} left out. Drafts and cancelled '
              'invoices have no tax.',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ),
        ],
      ),
    );
  }
}

class _SplitMini extends StatelessWidget {
  const _SplitMini({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) {
    return Text(
      'These numbers come from your invoices. This is not a filed '
      'return. Check with your accountant before you file.',
      style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
    );
  }
}
