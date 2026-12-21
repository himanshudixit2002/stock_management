import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../../config/theme.dart';
import '../../../providers/stock_provider.dart';
import '../../../models/stock_transaction_model.dart';
import '../../../models/product_model.dart';
import '../../../providers/product_provider.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/animations.dart';
import '../../../services/report_analytics_service.dart';
import '../../../widgets/floating_nav_padding.dart';
import '../../../utils/responsive.dart';
import '../../../utils/currency.dart';

class CustomReportBuilderTab extends StatefulWidget {
  const CustomReportBuilderTab({super.key});

  @override
  State<CustomReportBuilderTab> createState() => _CustomReportBuilderTabState();
}

class _CustomReportBuilderTabState extends State<CustomReportBuilderTab> {
  String _groupBy = 'category';
  bool _enablePoPComparison = true;
  String _searchQuery = '';
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (_searchFocusNode.hasFocus) {
      Future.delayed(const Duration(milliseconds: 200), () {
        if (mounted && _scrollController.hasClients) {
          _scrollController.animateTo(
            0.0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onFocusChange);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // Building the report groups every transaction — twice when the
  // period-over-period comparison is on. Memoized against the inputs it was
  // built from; the provider lists are replaced wholesale, so identity is a
  // sound staleness check. The search box below still filters per build, which
  // is a cheap pass over the finished rows.
  List<StockTransactionModel>? _memoTx;
  List<ProductModel>? _memoProducts;
  String? _memoGroupBy;
  bool? _memoPoP;
  DateTime? _memoStart;
  DateTime? _memoEnd;
  List<CustomReportRow>? _memoRows;
  Map<String, CustomReportRow>? _memoPrevRowMap;

  void _ensureReport(
    StockProvider stockProvider,
    ProductProvider productProvider,
  ) {
    final currentTx = stockProvider.recentTransactions;
    final products = productProvider.analyticsProducts;
    final start = stockProvider.filterStartDate;
    final end = stockProvider.filterEndDate;

    if (_memoRows != null &&
        identical(_memoTx, currentTx) &&
        identical(_memoProducts, products) &&
        _memoGroupBy == _groupBy &&
        _memoPoP == _enablePoPComparison &&
        _memoStart == start &&
        _memoEnd == end) {
      return;
    }

    final pMap = {for (final p in products) p.id: p};
    final analytics = ReportAnalyticsService();
    final rows = analytics.generateCustomReport(
      transactions: currentTx,
      productMap: pMap,
      groupBy: _groupBy,
    );

    Map<String, CustomReportRow>? prevRowMap;
    if (_enablePoPComparison) {
      final now = DateTime.now();
      final currentEnd = end ?? now;
      final currentStart =
          start ?? currentEnd.subtract(const Duration(days: 30));
      final duration = currentEnd.difference(currentStart);
      final prevEnd = currentStart.subtract(const Duration(days: 1));
      final prevStart = prevEnd.subtract(duration);
      final prevStartDay = DateTime(
        prevStart.year,
        prevStart.month,
        prevStart.day,
      );
      final prevEndExcl = DateTime(
        prevEnd.year,
        prevEnd.month,
        prevEnd.day + 1,
      );

      final previousTx = stockProvider.allTransactions.where((t) {
        return !t.date.isBefore(prevStartDay) && t.date.isBefore(prevEndExcl);
      }).toList();

      final prevRows = analytics.generateCustomReport(
        transactions: previousTx,
        productMap: pMap,
        groupBy: _groupBy,
      );
      prevRowMap = {for (final r in prevRows) r.groupName: r};
    }

    _memoTx = currentTx;
    _memoProducts = products;
    _memoGroupBy = _groupBy;
    _memoPoP = _enablePoPComparison;
    _memoStart = start;
    _memoEnd = end;
    _memoRows = rows;
    _memoPrevRowMap = prevRowMap;
  }

  @override
  Widget build(BuildContext context) {
    final stockProvider = context.watch<StockProvider>();
    final productProvider = context.watch<ProductProvider>();
    final currency = NumberFormat.currency(
      symbol: Money.symbolOf(context),
      decimalDigits: 0,
      locale: 'en_IN',
    );

    _ensureReport(stockProvider, productProvider);
    final rows = _memoRows!;
    final prevRowMap = _memoPrevRowMap;

    final filteredRows = rows.where((r) {
      if (_searchQuery.isEmpty) return true;
      return r.groupName.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    double totalRevenue = 0;
    double totalProfit = 0;

    for (final r in filteredRows) {
      totalRevenue += r.salesRevenue;
      totalProfit += r.profit;
    }

    final avgMargin = totalRevenue > 0
        ? (totalProfit / totalRevenue) * 100
        : 0.0;
    final legacyExcluded = (_memoTx ?? const <StockTransactionModel>[]).where((
      t,
    ) {
      if (t.type != TransactionType.stockOut) return false;
      return t.unitCostAtSale == null;
    }).length;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.opaque,
      child: FadeSlideIn(
        child: SingleChildScrollView(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            16,
            Responsive.horizontalPadding(context),
            16 + floatingNavContentInset(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassPanel(
                padding: const EdgeInsets.all(14),
                borderRadius: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              color: AppTheme.primaryColor,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            // Flexible, so at larger text it wraps inside the
                            // card instead of running off it.
                            Flexible(
                              child: Text(
                                'Group and compare',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.textPri(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                        FilterChip(
                          selected: _enablePoPComparison,
                          label: const Text('Compare PoP'),
                          avatar: Icon(
                            _enablePoPComparison
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            size: 16,
                            color: _enablePoPComparison
                                ? Colors.white
                                : AppTheme.textSec(context),
                          ),
                          onSelected: (val) {
                            setState(() => _enablePoPComparison = val);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search groups...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 16),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: Colors.grey.withValues(alpha: 0.3),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildChip('Category', 'category'),
                        _buildChip('User / Cashier', 'user'),
                        _buildChip('Vendor', 'vendor'),
                        _buildChip('Transaction Type', 'type'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              Row(
                children: [
                  Expanded(
                    child: _statBox(
                      'Est. Revenue',
                      currency.format(totalRevenue),
                      AppTheme.primaryColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statBox(
                      'Est. Profit',
                      currency.format(totalProfit),
                      Colors.teal,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statBox(
                      'Avg Margin',
                      '${avgMargin.toStringAsFixed(1)}%',
                      Colors.purpleAccent,
                    ),
                  ),
                ],
              ),
              if (legacyExcluded > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '$legacyExcluded older stock-out${legacyExcluded == 1 ? '' : 's'} '
                  'had no cost recorded at sale, so ${legacyExcluded == 1 ? 'it is' : 'they are'} '
                  'left out of revenue and margin.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
              const SizedBox(height: 14),

              filteredRows.isEmpty
                  ? Container(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      alignment: Alignment.center,
                      child: Text(
                        'No matching records found for this dimension',
                        style: TextStyle(color: AppTheme.textSec(context)),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filteredRows.length,
                      itemBuilder: (context, index) {
                        final row = filteredRows[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: GlassPanel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            borderRadius: 12,
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(top: 8),
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryColor.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  _groupBy == 'category'
                                      ? Icons.category_rounded
                                      : (_groupBy == 'user'
                                            ? Icons.person_rounded
                                            : (_groupBy == 'vendor'
                                                  ? Icons.store_rounded
                                                  : Icons.swap_horiz_rounded)),
                                  color: AppTheme.primaryColor,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                row.groupName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Rev: ${currency.format(row.salesRevenue)} • Profit: ${currency.format(row.profit)} (${row.profitMarginPct.toStringAsFixed(1)}%)',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSec(context),
                                      ),
                                    ),
                                    if (_enablePoPComparison &&
                                        prevRowMap != null) ...[
                                      const SizedBox(height: 2),
                                      Builder(
                                        builder: (context) {
                                          final prevRow =
                                              prevRowMap[row.groupName];
                                          final prevRevenue =
                                              prevRow?.salesRevenue ?? 0.0;
                                          final revChangePct = prevRevenue > 0
                                              ? ((row.salesRevenue -
                                                            prevRevenue) /
                                                        prevRevenue) *
                                                    100
                                              : (row.salesRevenue > 0
                                                    ? 100.0
                                                    : 0.0);
                                          final isPositive = revChangePct >= 0;
                                          final trend = isPositive
                                              ? AppTheme.success(context)
                                              : AppTheme.danger(context);
                                          return Row(
                                            children: [
                                              Icon(
                                                isPositive
                                                    ? Icons.arrow_upward_rounded
                                                    : Icons
                                                          .arrow_downward_rounded,
                                                size: 11,
                                                color: trend,
                                              ),
                                              const SizedBox(width: 2),
                                              // Shrinks instead of running past
                                              // the tile's trailing badge.
                                              Expanded(
                                                child: Text(
                                                  '${isPositive ? "+" : ""}${revChangePct.toStringAsFixed(1)}% revenue vs previous period',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: trend,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: row.profit >= 0
                                      ? Colors.green.withValues(alpha: 0.15)
                                      : Colors.red.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${row.stockOutQty} Out',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: row.profit >= 0
                                        ? Colors.green
                                        : Colors.red,
                                  ),
                                ),
                              ),
                              children: [
                                const Divider(),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    _detailItem(
                                      'Stock In',
                                      '${row.stockInQty} pcs',
                                    ),
                                    _detailItem(
                                      'Stock Out',
                                      '${row.stockOutQty} pcs',
                                    ),
                                    _detailItem(
                                      'Damaged',
                                      '${row.damageQty} pcs (${currency.format(row.damageValue)})',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChip(String label, String value) {
    final selected = _groupBy == value;
    return ChoiceChip(
      selected: selected,
      label: Text(label),
      onSelected: (sel) {
        if (sel) setState(() => _groupBy = value);
      },
    );
  }

  Widget _statBox(String title, String val, Color col) {
    return GlassPanel(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      borderRadius: 10,
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: col,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailItem(String label, String val) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 2),
        Text(
          val,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
