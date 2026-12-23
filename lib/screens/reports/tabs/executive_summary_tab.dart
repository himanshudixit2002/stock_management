import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../providers/stock_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/responsive.dart';
import '../../../models/stock_transaction_model.dart';
import '../../../models/product_model.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/animations.dart';
import '../../../services/report_analytics_service.dart';
import '../widgets/ai_insights_card.dart';
import '../../../widgets/floating_nav_padding.dart';
import '../../../utils/currency.dart';

/// Everything the summary derives from the providers. Computing it costs a
/// pass over the full transaction window plus anomaly/insight analysis, so it
/// is memoized against the inputs it was built from.
class _SummaryData {
  final List<StockTransactionModel> transactions;
  final List<ProductModel> products;
  final DateTime? filterStart;
  final DateTime? filterEnd;

  final Map<String, ProductModel> pMap;
  final List<String> aiInsights;
  final List<AnomalyAlert> anomalies;
  final int totalIn;
  final int totalOut;
  final int totalDamage;
  final double totalRevenue;
  final double totalAssetValuation;

  const _SummaryData({
    required this.transactions,
    required this.products,
    required this.filterStart,
    required this.filterEnd,
    required this.pMap,
    required this.aiInsights,
    required this.anomalies,
    required this.totalIn,
    required this.totalOut,
    required this.totalDamage,
    required this.totalRevenue,
    required this.totalAssetValuation,
  });

  /// The providers replace these lists wholesale, so identity is a sound (and
  /// cheap) staleness check.
  bool matches(
    List<StockTransactionModel> tx,
    List<ProductModel> ps,
    DateTime? start,
    DateTime? end,
  ) =>
      identical(transactions, tx) &&
      identical(products, ps) &&
      filterStart == start &&
      filterEnd == end;
}

class ExecutiveSummaryTab extends StatefulWidget {
  final Function(int tabIndex)? onNavigateTab;

  const ExecutiveSummaryTab({super.key, this.onNavigateTab});

  @override
  State<ExecutiveSummaryTab> createState() => _ExecutiveSummaryTabState();
}

class _ExecutiveSummaryTabState extends State<ExecutiveSummaryTab> {
  _SummaryData? _cache;

  _SummaryData _dataFor(
    StockProvider stockProvider,
    ProductProvider productProvider,
  ) {
    final transactions = stockProvider.recentTransactions;
    final products = productProvider.analyticsProducts;
    final filterStart = stockProvider.filterStartDate;
    final filterEnd = stockProvider.filterEndDate;

    final cached = _cache;
    if (cached != null &&
        cached.matches(transactions, products, filterStart, filterEnd)) {
      return cached;
    }

    final pMap = {for (final p in products) p.id: p};

    final now = DateTime.now();
    final currentEnd = stockProvider.filterEndDate ?? now;
    final currentStart =
        stockProvider.filterStartDate ??
        currentEnd.subtract(const Duration(days: 30));
    final duration = currentEnd.difference(currentStart);
    final periodDays = duration.inDays.abs();
    final prevEnd = currentStart.subtract(const Duration(days: 1));
    final prevStart = prevEnd.subtract(duration);
    final prevStartDay = DateTime(
      prevStart.year,
      prevStart.month,
      prevStart.day,
    );
    final prevEndExcl = DateTime(prevEnd.year, prevEnd.month, prevEnd.day + 1);

    final previousTx = stockProvider.allTransactions.where((t) {
      return !t.date.isBefore(prevStartDay) && t.date.isBefore(prevEndExcl);
    }).toList();

    final analytics = ReportAnalyticsService();
    final deltas = analytics.computePeriodOverPeriodDeltas(
      currentTx: transactions,
      previousTx: previousTx,
      productMap: pMap,
    );

    final aiInsights = analytics.generateAiExecutiveInsights(
      currentTx: transactions,
      products: products,
      deltas: deltas,
    );

    final anomalies = analytics.detectAnomalies(
      transactions: transactions,
      products: products,
      periodDays: periodDays > 0 ? periodDays : 30,
    );

    int totalIn = 0;
    int totalOut = 0;
    int totalDamage = 0;
    double totalRevenue = 0.0;
    double totalAssetValuation = 0.0;

    for (final p in products) {
      totalAssetValuation += (p.quantity * p.costPrice);
    }

    for (final tx in transactions) {
      final p = pMap[tx.productId];
      final price = p?.sellingPrice ?? 0.0;
      final cost = p?.costPrice ?? 0.0;

      if (tx.type == TransactionType.stockIn) {
        totalIn += tx.quantity;
      } else if (tx.type == TransactionType.stockOut) {
        totalOut += tx.quantity;
        totalRevenue += (tx.quantity * (price > 0 ? price : cost));
      } else if (tx.type == TransactionType.damage) {
        totalDamage += tx.quantity;
      }
    }

    return _cache = _SummaryData(
      transactions: transactions,
      products: products,
      filterStart: filterStart,
      filterEnd: filterEnd,
      pMap: pMap,
      aiInsights: aiInsights,
      anomalies: anomalies,
      totalIn: totalIn,
      totalOut: totalOut,
      totalDamage: totalDamage,
      totalRevenue: totalRevenue,
      totalAssetValuation: totalAssetValuation,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _dataFor(
      context.watch<StockProvider>(),
      context.watch<ProductProvider>(),
    );
    final currency = NumberFormat.currency(
      symbol: Money.symbolOf(context),
      decimalDigits: 0,
      locale: 'en_IN',
    );
    final transactions = data.transactions;
    final pMap = data.pMap;
    final aiInsights = data.aiInsights;
    final anomalies = data.anomalies;
    final totalIn = data.totalIn;
    final totalOut = data.totalOut;
    final totalDamage = data.totalDamage;
    final totalRevenue = data.totalRevenue;
    final totalAssetValuation = data.totalAssetValuation;

    // The Pricing switch hides cost and selling prices across the app; these
    // two cards and the sales values below are exactly that.
    final showMoney = context.select<SettingsProvider, bool>(
      (s) => s.pricingEnabled,
    );
    final hPad = Responsive.horizontalPadding(context);

    return FadeSlideIn(
      child: SingleChildScrollView(
        // The page's own side padding, as the header and tabs above use; a
        // fixed 16 left the cards out of line with them on wider screens.
        padding: EdgeInsets.fromLTRB(
          hPad,
          16,
          hPad,
          16 + floatingNavContentInset(context),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.contentMaxWidth(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AiInsightsCard(
                  insights: aiInsights,
                  anomalies: anomalies,
                  onAnomalyAction: (anomalyId) {
                    if (anomalyId == 'critical_stockout' ||
                        anomalyId == 'dead_stock_accumulation') {
                      widget.onNavigateTab?.call(3);
                    } else if (anomalyId == 'high_damage_rate') {
                      Navigator.pushNamed(context, AppRoutes.damageHistory);
                    }
                  },
                ),

                Text(
                  'Executive Metrics & Valuation',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 12),

                if (showMoney) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          context,
                          title: 'Total Asset Valuation',
                          value: currency.format(totalAssetValuation),
                          icon: Icons.account_balance_wallet_rounded,
                          gradientColors: const [
                            Color(0xFF0F172A),
                            Color(0xFF1E3A5F),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          context,
                          title: 'Est. Outbound Sales',
                          value: currency.format(totalRevenue),
                          icon: Icons.trending_up_rounded,
                          gradientColors: AppTheme.primaryGrad(context).colors,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],

                Row(
                  children: [
                    Expanded(
                      child: _buildSubStatCard(
                        context,
                        title: 'Stock In Units',
                        value: '$totalIn',
                        icon: Icons.download_rounded,
                        color: AppTheme.success(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildSubStatCard(
                        context,
                        title: 'Stock Out Units',
                        value: '$totalOut',
                        icon: Icons.upload_rounded,
                        color: AppTheme.warning(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildSubStatCard(
                        context,
                        title: 'Damaged Units',
                        value: '$totalDamage',
                        icon: Icons.warning_rounded,
                        color: AppTheme.danger(context),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                GlassPanel(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Expanded: with the button beside it, the title ran
                          // 24 px past a 360 px screen.
                          Expanded(
                            child: Text(
                              'Top Moving Products',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => widget.onNavigateTab?.call(1),
                            icon: const Icon(
                              Icons.table_chart_outlined,
                              size: 16,
                            ),
                            label: const Text('Custom Builder'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (transactions.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text(
                              'No transaction data in this period',
                              style: TextStyle(
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ),
                        )
                      else
                        ..._buildTopProductsList(
                          context,
                          transactions,
                          pMap,
                          showMoney: showMoney,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required List<Color> gradientColors,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.isDark(context)
              ? const Color(0xFF22D3EE).withValues(alpha: 0.22)
              : Colors.transparent,
        ),
        boxShadow: [
          BoxShadow(
            color: gradientColors.first.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  // Two lines: on a phone one cut both titles to "TOTAL
                  // ASSET V…" and "EST. OUTBOUND…".
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white70,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, color: Colors.white, size: 18),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubStatCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return GlassPanel(
      padding: const EdgeInsets.all(12),
      borderRadius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPri(context),
            ),
          ),
          Text(
            title,
            style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildTopProductsList(
    BuildContext context,
    List<StockTransactionModel> txs,
    Map<String, ProductModel> pMap, {
    required bool showMoney,
  }) {
    final Map<String, int> qtyMap = {};
    for (final tx in txs) {
      if (tx.type == TransactionType.stockOut) {
        qtyMap[tx.productId] = (qtyMap[tx.productId] ?? 0) + tx.quantity;
      }
    }

    final sortedEntries = qtyMap.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final topEntries = sortedEntries.take(5).toList();

    if (topEntries.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'No outbound sales recorded',
            style: TextStyle(color: AppTheme.textSec(context)),
          ),
        ),
      ];
    }

    return topEntries.map((e) {
      final product = pMap[e.key];
      final name = product?.name ?? e.key;
      final category = product?.categoryName ?? 'General';
      final price = product?.sellingPrice ?? 0.0;
      final totalPrice = price * e.value;

      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: AppTheme.primaryTint(context),
          child: Text(
            name.isNotEmpty ? name[0].toUpperCase() : 'P',
            style: TextStyle(
              color: AppTheme.primaryText(context),
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
        ),
        subtitle: Text(
          category,
          style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${e.value} sold',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryText(context),
              ),
            ),
            // The workspace's currency, not a hard-coded rupee sign.
            if (showMoney && price > 0)
              Text(
                Money.of(context, totalPrice, decimals: 0),
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSec(context),
                ),
              ),
          ],
        ),
      );
    }).toList();
  }
}
