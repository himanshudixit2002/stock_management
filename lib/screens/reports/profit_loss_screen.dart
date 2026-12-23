import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../providers/billing_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/cost_at_sale.dart';
import '../../services/expense_summary_service.dart';
import '../../models/invoice_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../models/product_model.dart';
import '../../utils/invoice_search.dart';
import '../../utils/invoice_tax_split.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animations.dart';
import '../../config/motion.dart';
import '../../utils/responsive.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';

class ProfitLossScreen extends StatefulWidget {
  const ProfitLossScreen({super.key});

  @override
  State<ProfitLossScreen> createState() => _ProfitLossScreenState();
}

class _ProfitLossScreenState extends State<ProfitLossScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _rangeDays = 30;
  DateTimeRange? _customRange;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    // Operating expenses are what turns a gross margin into a profit, and
    // nothing else on this route starts their stream.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<ExpenseProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  DateTimeRange get _effectiveRange {
    if (_customRange != null) return _customRange!;
    final now = DateTime.now();
    return DateTimeRange(
      start: DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: _rangeDays)),
      end: DateTime(now.year, now.month, now.day, 23, 59, 59),
    );
  }

  List<StockTransactionModel> _stockOutInRange(StockProvider stockProv) {
    final range = _effectiveRange;
    return stockProv.allTransactions.where((t) {
      if (t.type != TransactionType.stockOut) return false;
      return !t.date.isBefore(range.start) && !t.date.isAfter(range.end);
    }).toList();
  }

  Map<String, ProductModel> _productMap(ProductProvider productProv) {
    final map = <String, ProductModel>{};
    for (final p in productProv.analyticsProducts) {
      map[p.id] = p;
    }
    return map;
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange:
          _customRange ??
          DateTimeRange(
            start: now.subtract(Duration(days: _rangeDays)),
            end: now,
          ),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(
            context,
          ).colorScheme.copyWith(primary: AppTheme.primaryColor),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _rangeDays = -1;
      });
    }
  }

  String _fmtCurrency(BuildContext context, double v) => Money.of(context, v);

  @override
  Widget build(BuildContext context) {
    final stockProv = context.watch<StockProvider>();
    final productProv = context.watch<ProductProvider>();
    final billing = context.watch<BillingProvider>();

    final stockOuts = _stockOutInRange(stockProv);
    final pMap = _productMap(productProv);
    final range = _effectiveRange;
    final invoicesInRange = billing.salesInvoices.where((inv) {
      if (inv.isDraft || inv.isCancelled) return false;
      return !inv.invoiceDate.isBefore(range.start) &&
          !inv.invoiceDate.isAfter(range.end);
    }).toList();
    final creditNotesInRange = billing.creditNotes.where((cn) {
      if (cn.isDraft || cn.isCancelled) return false;
      return !cn.invoiceDate.isBefore(range.start) &&
          !cn.invoiceDate.isAfter(range.end);
    }).toList();
    final allSalesInvoiceNumbers = <String>{
      for (final inv in billing.salesInvoices)
        if (inv.invoiceNumber.trim().isNotEmpty)
          inv.invoiceNumber.trim().toLowerCase(),
    };
    final summary = computeProfitLossSummary(
      invoicesInRange: invoicesInRange,
      creditNotesInRange: creditNotesInRange,
      stockOutsInRange: stockOuts,
      knownSalesInvoiceNumbers: allSalesInvoiceNumbers,
      productsById: pMap,
      salesInvoicesById: {for (final inv in billing.salesInvoices) inv.id: inv},
    );
    final totalRevenue = summary.revenue;
    final totalCost = summary.cost;
    final excludedLegacy = summary.excludedLegacyLines;
    final byCategory = summary.byCategory;
    final byProduct = summary.byProduct;
    final byDay = summary.byDay;
    final hasAnyData = summary.hasActivity;

    final grossProfit = totalRevenue - totalCost;
    final margin = totalRevenue > 0 ? (grossProfit / totalRevenue) * 100 : 0.0;

    // Operating spend over the same window. Until this existed the screen was
    // a gross margin wearing the word "profit": it saw what stock cost and what
    // it sold for, and nothing about rent, wages or freight out.
    final expenses = ExpenseSummaryService.summarise(
      context.watch<ExpenseProvider>().expenses,
      from: range.start,
      to: range.end.add(const Duration(seconds: 1)),
    );
    final netProfit = grossProfit - expenses.netCost;

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.account_balance_rounded,
          color: AppTheme.primaryColor,
          title: 'Profit & Loss',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            tooltip: !hasAnyData ? 'No data to export' : 'Export',
            onPressed: !hasAnyData
                ? null
                : () {
                    showInfoSnackBar(context, 'Export coming soon');
                  },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: _buildDateRangeBar(),
        ),
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.contentMaxWidth(context),
            ),
            child: !hasAnyData
                ? const EmptyStateWidget(
                    icon: Icons.receipt_long_rounded,
                    title: 'No Sales Data',
                    subtitle:
                        'No invoices or stock-out transactions found in this period.',
                  )
                : SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: Responsive.horizontalPadding(context),
                      vertical: 16,
                    ),
                    child: Column(
                      children: [
                        FadeSlideIn(
                          child: _buildSummaryCards(
                            totalRevenue,
                            totalCost,
                            grossProfit,
                            margin,
                          ),
                        ),
                        if (excludedLegacy > 0) ...[
                          const SizedBox(height: 12),
                          FadeSlideIn(
                            child: Text(
                              '$excludedLegacy older sale line${excludedLegacy == 1 ? '' : 's'} '
                              'had no cost recorded at the time of sale, so '
                              '${excludedLegacy == 1 ? 'it is' : 'they are'} left out of this margin.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FadeSlideIn(
                          index: 1,
                          child: _buildOperatingExpenses(
                            grossProfit,
                            expenses,
                            netProfit,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FadeSlideIn(index: 2, child: _buildTrendChart(byDay)),
                        const SizedBox(height: 20),
                        FadeSlideIn(
                          index: 3,
                          child: _buildBreakdownTabs(
                            byCategory,
                            byProduct,
                            byDay,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildDateRangeBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // In line with the page body, which uses the responsive padding.
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
        vertical: 8,
      ),
      child: Row(
        children: [
          _RangeChip(
            label: '7 Days',
            selected: _rangeDays == 7 && _customRange == null,
            onTap: () => setState(() {
              _rangeDays = 7;
              _customRange = null;
            }),
          ),
          const SizedBox(width: 8),
          _RangeChip(
            label: '30 Days',
            selected: _rangeDays == 30 && _customRange == null,
            onTap: () => setState(() {
              _rangeDays = 30;
              _customRange = null;
            }),
          ),
          const SizedBox(width: 8),
          _RangeChip(
            label: '90 Days',
            selected: _rangeDays == 90 && _customRange == null,
            onTap: () => setState(() {
              _rangeDays = 90;
              _customRange = null;
            }),
          ),
          const SizedBox(width: 8),
          _RangeChip(
            label: _customRange != null
                ? '${DateFormat('dd MMM').format(_customRange!.start)} – ${DateFormat('dd MMM').format(_customRange!.end)}'
                : 'Custom',
            selected: _customRange != null,
            onTap: _pickCustomRange,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCards(
    double revenue,
    double cost,
    double profit,
    double margin,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: cardWidth,
              child: _SummaryCard(
                label: 'Total Revenue',
                value: revenue,
                formatter: (v) => _fmtCurrency(context, v.toDouble()),
                icon: Icons.trending_up_rounded,
                color: AppTheme.successColor,
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _SummaryCard(
                label: 'Total Cost',
                value: cost,
                formatter: (v) => _fmtCurrency(context, v.toDouble()),
                icon: Icons.trending_down_rounded,
                color: AppTheme.dangerColor,
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _SummaryCard(
                label: 'Gross Profit',
                value: profit,
                formatter: (v) => _fmtCurrency(context, v.toDouble()),
                icon: Icons.account_balance_wallet_rounded,
                color: profit >= 0
                    ? AppTheme.primaryColor
                    : AppTheme.dangerColor,
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _SummaryCard(
                label: 'Margin %',
                value: margin,
                formatter: (v) => '${v.toStringAsFixed(1)}%',
                icon: Icons.percent_rounded,
                color: margin >= 20
                    ? AppTheme.successColor
                    : margin >= 0
                    ? AppTheme.warningColor
                    : AppTheme.dangerColor,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Gross margin, less what it costs to keep the doors open.
  ///
  /// Tax on an expense is excluded from the cost — it is reclaimed, not spent —
  /// which is why this reads [ExpenseSummary.netCost] rather than its total.
  Widget _buildOperatingExpenses(
    double grossProfit,
    ExpenseSummary expenses,
    double netProfit,
  ) {
    final heads = expenses.heads.take(5).toList();
    final otherTotal = expenses.heads
        .skip(5)
        .fold(0.0, (acc, h) => acc + h.total);

    return GlassSectionCard(
      title: 'Operating expenses',
      icon: Icons.account_balance_wallet_rounded,
      iconColor: AppTheme.warningColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PnLLine(
            label: 'Gross profit',
            value: _fmtCurrency(context, grossProfit),
          ),
          if (expenses.count == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Nothing recorded in this period. Rent, wages and freight out '
                'belong here — without them the profit above is a gross margin, '
                'not a net one.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSec(context),
                ),
              ),
            )
          else ...[
            for (final head in heads)
              _PnLLine(
                label: head.label,
                value: '-${_fmtCurrency(context, head.total)}',
                muted: true,
              ),
            if (otherTotal > 0)
              _PnLLine(
                label: 'Other heads',
                value: '-${_fmtCurrency(context, otherTotal)}',
                muted: true,
              ),
            if (expenses.taxTotal > 0)
              _PnLLine(
                label: 'Recoverable tax (excluded)',
                value: _fmtCurrency(context, expenses.taxTotal),
                muted: true,
              ),
            _PnLLine(
              label: 'Total operating cost',
              value: '-${_fmtCurrency(context, expenses.netCost)}',
            ),
          ],
          const Divider(height: 20),
          _PnLLine(
            label: 'Net profit',
            value: _fmtCurrency(context, netProfit),
            emphasise: true,
            color: netProfit >= 0
                ? AppTheme.successColor
                : AppTheme.dangerColor,
          ),
          if (expenses.unpaidTotal > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${_fmtCurrency(context, expenses.unpaidTotal)} of this is '
                'recorded but not yet paid.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTrendChart(Map<String, PnLEntry> byDay) {
    final sortedKeys = byDay.keys.toList()..sort();
    if (sortedKeys.isEmpty) return const SizedBox.shrink();

    // Resolved here (during build) rather than inside the chart callbacks
    // below: those run on touch/layout, outside any build of this widget,
    // where a listening provider read is illegal.
    final currencySymbol = Money.symbolOf(context);

    final revSpots = <FlSpot>[];
    final costSpots = <FlSpot>[];
    double minY = 0;
    double maxY = 0;

    for (int i = 0; i < sortedKeys.length; i++) {
      final e = byDay[sortedKeys[i]]!;
      revSpots.add(FlSpot(i.toDouble(), e.revenue));
      costSpots.add(FlSpot(i.toDouble(), e.cost));
      if (e.revenue > maxY) maxY = e.revenue;
      if (e.cost > maxY) maxY = e.cost;
      if (e.revenue < minY) minY = e.revenue;
      if (e.cost < minY) minY = e.cost;
    }
    if (maxY == 0 && minY == 0) maxY = 100;

    return GlassSectionCard(
      title: 'Revenue vs Cost Trend',
      icon: Icons.show_chart_rounded,
      iconColor: AppTheme.primaryColor,
      child: Column(
        children: [
          SizedBox(
            height: 220,
            child: LineChart(
              duration: reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: ((maxY - minY) / 4).ceilToDouble().clamp(
                    1,
                    99999,
                  ),
                  getDrawingHorizontalLine: (v) =>
                      FlLine(color: AppTheme.dividerC(context), strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 50,
                      getTitlesWidget: (v, _) => Text(
                        _compactNumber(v),
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: 1,
                      getTitlesWidget: (v, _) {
                        final idx = v.toInt();
                        if (idx < 0 || idx >= sortedKeys.length) {
                          return const SizedBox.shrink();
                        }
                        if (sortedKeys.length > 10 && idx % 3 != 0) {
                          return const SizedBox.shrink();
                        }
                        final d = DateTime.tryParse(sortedKeys[idx]);
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            d != null ? DateFormat('dd/MM').format(d) : '',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                ),
                borderData: FlBorderData(show: false),
                minX: 0,
                maxX: (sortedKeys.length - 1).toDouble().clamp(0, 99999),
                minY: minY < 0 ? minY * 1.15 : 0,
                maxY: maxY > 0 ? maxY * 1.15 : 0,
                lineBarsData: [
                  _line(revSpots, AppTheme.successColor),
                  _line(costSpots, AppTheme.dangerColor),
                ],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (spots) => spots.map((s) {
                      final labels = ['Revenue', 'Cost'];
                      final colors = [
                        AppTheme.successColor,
                        AppTheme.dangerColor,
                      ];
                      return LineTooltipItem(
                        '${labels[s.barIndex]}: ${Money.withSymbol(currencySymbol, s.y)}',
                        TextStyle(
                          color: colors[s.barIndex],
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _legend(AppTheme.successColor, 'Revenue'),
              const SizedBox(width: 20),
              _legend(AppTheme.dangerColor, 'Cost'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownTabs(
    Map<String, PnLEntry> byCategory,
    Map<String, PnLEntry> byProduct,
    Map<String, PnLEntry> byDay,
  ) {
    return GlassSectionCard(
      title: 'Breakdown',
      child: Column(
        children: [
          TabBar(
            controller: _tabController,
            labelColor: AppTheme.primaryColor,
            unselectedLabelColor: AppTheme.textSec(context),
            indicatorSize: TabBarIndicatorSize.label,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
            tabs: const [
              Tab(text: 'By Category'),
              Tab(text: 'By Product'),
              Tab(text: 'By Period'),
            ],
          ),
          SizedBox(
            height: 300,
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildBreakdownList(byCategory),
                _buildBreakdownList(byProduct),
                _buildPeriodList(byDay),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownList(Map<String, PnLEntry> data) {
    final sorted = data.values.toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));
    if (sorted.isEmpty) {
      return Center(
        child: Text(
          'No data',
          style: TextStyle(color: AppTheme.textSec(context)),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(top: 12),
      itemCount: sorted.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final e = sorted[i];
        final profit = e.revenue - e.cost;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  e.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  _fmtCurrency(context, e.revenue),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.successColor,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Text(
                  _fmtCurrency(context, profit),
                  style: TextStyle(
                    fontSize: 12,
                    color: profit >= 0
                        ? AppTheme.primaryColor
                        : AppTheme.dangerColor,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPeriodList(Map<String, PnLEntry> byDay) {
    final sortedKeys = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    if (sortedKeys.isEmpty) {
      return Center(
        child: Text(
          'No data',
          style: TextStyle(color: AppTheme.textSec(context)),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(top: 12),
      itemCount: sortedKeys.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final e = byDay[sortedKeys[i]]!;
        final d = DateTime.tryParse(e.name);
        final label = d != null ? DateFormat('dd MMM yyyy').format(d) : e.name;
        final profit = e.revenue - e.cost;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  _fmtCurrency(context, e.revenue),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.successColor,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Text(
                  _fmtCurrency(context, profit),
                  style: TextStyle(
                    fontSize: 12,
                    color: profit >= 0
                        ? AppTheme.primaryColor
                        : AppTheme.dangerColor,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  LineChartBarData _line(List<FlSpot> spots, Color color) {
    return LineChartBarData(
      spots: spots,
      isCurved: true,
      preventCurveOverShooting: true,
      color: color,
      barWidth: 2.5,
      dotData: FlDotData(
        show: spots.length <= 15,
        getDotPainter: (_, _, _, _) => FlDotCirclePainter(
          radius: 3,
          color: color,
          strokeWidth: 1.5,
          strokeColor: Colors.white,
        ),
      ),
      belowBarData: BarAreaData(
        show: true,
        color: color.withValues(alpha: 0.08),
      ),
    );
  }

  Widget _legend(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
        ),
      ],
    );
  }

  String _compactNumber(double v) => Money.compactNumber(v);
}

/// One line of the operating-expense block.
class _PnLLine extends StatelessWidget {
  const _PnLLine({
    required this.label,
    required this.value,
    this.muted = false,
    this.emphasise = false,
    this.color,
  });

  final String label;
  final String value;
  final bool muted;
  final bool emphasise;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: emphasise ? 14 : 12.5,
                fontWeight: emphasise ? FontWeight.w700 : FontWeight.w500,
                color: muted ? AppTheme.textSec(context) : null,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: emphasise ? 17 : 13,
              fontWeight: emphasise ? FontWeight.w800 : FontWeight.w600,
              color: color ?? (muted ? AppTheme.textSec(context) : null),
            ),
          ),
        ],
      ),
    );
  }
}

class PnLEntry {
  final String name;
  double revenue = 0;
  double cost = 0;
  PnLEntry(this.name);
}

class ProfitLossSummary {
  const ProfitLossSummary({
    required this.revenue,
    required this.cost,
    required this.excludedLegacyLines,
    required this.byCategory,
    required this.byProduct,
    required this.byDay,
    required this.hasActivity,
  });

  final double revenue;
  final double cost;
  final int excludedLegacyLines;
  final Map<String, PnLEntry> byCategory;
  final Map<String, PnLEntry> byProduct;
  final Map<String, PnLEntry> byDay;
  final bool hasActivity;

  double get grossProfit => revenue - cost;
}

/// Computes P&L from sales invoices, unlinked outbound stock rows, and refund
/// credit notes in range. Pro-rates `invoiceDiscount` across each invoice's
/// lines so gross revenue and margin match what was actually billed.
///
/// Revenue never includes tax. [salesInvoicesById] lets a credit note that
/// does not record its own tax take that from the bill it credits.
ProfitLossSummary computeProfitLossSummary({
  required Iterable<InvoiceModel> invoicesInRange,
  required Iterable<InvoiceModel> creditNotesInRange,
  required Iterable<StockTransactionModel> stockOutsInRange,
  required Set<String> knownSalesInvoiceNumbers,
  required Map<String, ProductModel> productsById,
  Map<String, InvoiceModel> salesInvoicesById = const {},
}) {
  double totalRevenue = 0;
  double totalCost = 0;
  var excludedLegacy = 0;
  var hasActivity = false;
  final byCategory = <String, PnLEntry>{};
  final byProduct = <String, PnLEntry>{};
  final byDay = <String, PnLEntry>{};
  final dayFmt = AppDates.isoDay;

  void addSale({
    required String productId,
    required String productName,
    required DateTime date,
    required double revenue,
    required double cost,
  }) {
    totalRevenue += revenue;
    totalCost += cost;
    final product = productsById[productId];
    final cat = product?.categoryName ?? 'Uncategorized';
    byCategory.putIfAbsent(cat, () => PnLEntry(cat));
    byCategory[cat]!.revenue += revenue;
    byCategory[cat]!.cost += cost;

    final pName = productName.isNotEmpty
        ? productName
        : (productId.isNotEmpty ? productId : 'Credit Note');
    byProduct.putIfAbsent(pName, () => PnLEntry(pName));
    byProduct[pName]!.revenue += revenue;
    byProduct[pName]!.cost += cost;

    final dayKey = dayFmt.format(date);
    byDay.putIfAbsent(dayKey, () => PnLEntry(dayKey));
    byDay[dayKey]!.revenue += revenue;
    byDay[dayKey]!.cost += cost;
  }

  double discountFactorFor(InvoiceModel doc) {
    if (doc.invoiceDiscount <= 0) return 1.0;
    final taxableTotal = doc.items
        .where((i) => i.quantity > 0)
        .fold<double>(0.0, (s, i) => s + i.lineTaxable);
    if (taxableTotal <= 0) return 1.0;
    return ((taxableTotal - doc.invoiceDiscount) / taxableTotal).clamp(
      0.0,
      1.0,
    );
  }

  // How much of a credit note's price was value rather than tax. Notes raised
  // from a return, or by hand for an amount, copy the bill's price but not that
  // tax is inside it, and would take back more than the bill brought in.
  double valueShareOf(InvoiceModel note, {String? productId}) {
    final bill = salesInvoicesById[note.creditedInvoiceId];
    final recordsTax =
        note.taxInclusive ||
        note.totalTax > 0 ||
        note.items.any((i) => i.taxRate > 0);
    if (recordsTax || bill == null || !bill.taxInclusive) return 1;
    var price = 0.0;
    var value = 0.0;
    for (final line in bill.items) {
      if (line.quantity <= 0) continue;
      if (productId != null && line.productId != productId) continue;
      price += line.lineTaxable;
      value += bill.beforeTax(line, line.lineTaxable);
    }
    return price > 0 ? value / price : 1;
  }

  for (final invoice in invoicesInRange) {
    hasActivity = true;
    final factor = discountFactorFor(invoice);
    for (final item in invoice.items) {
      if (item.quantity <= 0) continue;
      final marginLine = CostAtSale.lineMargin(
        unitPrice: invoice.beforeTax(item, item.unitPrice),
        unitCostAtSale: item.unitCostAtSale,
        quantity: item.quantity,
        discountPercent: item.discountPercent,
      );
      if (marginLine == null) {
        excludedLegacy++;
        continue;
      }
      addSale(
        productId: item.productId,
        productName: item.productName,
        date: invoice.invoiceDate,
        revenue: invoice.beforeTax(item, item.lineTaxable) * factor,
        cost: item.unitCostAtSale! * item.quantity,
      );
    }
  }

  for (final t in stockOutsInRange) {
    final linkedInvoiceNo = invoiceNumberFromStockReason(t.reason);
    if (linkedInvoiceNo != null &&
        knownSalesInvoiceNumbers.contains(
          linkedInvoiceNo.trim().toLowerCase(),
        )) {
      continue;
    }
    hasActivity = true;
    if (t.unitCostAtSale == null) {
      excludedLegacy++;
      continue;
    }
    final product = productsById[t.productId];
    final sp = product?.sellingPrice ?? 0;
    addSale(
      productId: t.productId,
      productName: t.productName,
      date: t.date,
      revenue: sp * t.quantity,
      cost: t.unitCostAtSale! * t.quantity,
    );
  }

  for (final cn in creditNotesInRange) {
    hasActivity = true;
    if (cn.items.isEmpty) {
      final credited = cn.subtotal > 0 ? cn.subtotal : cn.grandTotal;
      final refund = cn.taxInclusive
          ? credited - cn.totalTax
          : credited * valueShareOf(cn);
      if (refund > 0) {
        addSale(
          productId: '',
          productName: 'Credit Notes',
          date: cn.invoiceDate,
          revenue: -refund,
          cost: 0,
        );
      }
      continue;
    }
    final factor = discountFactorFor(cn);
    for (final item in cn.items) {
      if (item.quantity <= 0) continue;
      if (item.unitCostAtSale == null) {
        excludedLegacy++;
        continue;
      }
      addSale(
        productId: item.productId,
        productName: item.productName,
        date: cn.invoiceDate,
        revenue:
            -(cn.beforeTax(item, item.lineTaxable) *
                valueShareOf(cn, productId: item.productId) *
                factor),
        cost: -(item.unitCostAtSale! * item.quantity),
      );
    }
  }

  return ProfitLossSummary(
    revenue: totalRevenue,
    cost: totalCost,
    excludedLegacyLines: excludedLegacy,
    byCategory: byCategory,
    byProduct: byProduct,
    byDay: byDay,
    hasActivity: hasActivity,
  );
}

class _RangeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _RangeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? AppTheme.primaryColor
                : AppTheme.primaryColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppTheme.primaryColor,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final num value;
  final String Function(num) formatter;
  final IconData icon;
  final Color color;

  const _SummaryCard({
    required this.label,
    required this.value,
    required this.formatter,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSec(context),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          CountUpText(
            value,
            formatter: formatter,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
