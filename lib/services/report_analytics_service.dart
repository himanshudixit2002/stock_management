import 'dart:math';
import '../models/stock_transaction_model.dart';
import 'report_period.dart';
import '../models/product_model.dart';

/// Represents a period-over-period comparison result for a specific metric.
class MetricDelta {
  final double current;
  final double previous;
  final double absoluteDelta;
  final double percentChange; // e.g. +14.5 or -5.2
  final bool isPositive;

  const MetricDelta({
    required this.current,
    required this.previous,
    required this.absoluteDelta,
    required this.percentChange,
    required this.isPositive,
  });

  factory MetricDelta.compute(double current, double previous) {
    final diff = current - previous;
    final pct = previous != 0
        ? (diff / previous) * 100
        : (current > 0 ? 100.0 : 0.0);
    return MetricDelta(
      current: current,
      previous: previous,
      absoluteDelta: diff,
      percentChange: pct,
      isPositive: diff >= 0,
    );
  }
}

/// Anomaly alert data model for operational risk flagging.
enum AnomalySeverity { info, warning, danger }

class AnomalyAlert {
  final String id;
  final String title;
  final String description;
  final AnomalySeverity severity;
  final String actionLabel;
  final String? targetId;

  const AnomalyAlert({
    required this.id,
    required this.title,
    required this.description,
    required this.severity,
    required this.actionLabel,
    this.targetId,
  });
}

/// Forecast metrics for product run-rate & inventory health.
enum HealthQuadrant { overstocked, optimal, atRisk, deadStock }

class ProductHealthForecast {
  final ProductModel product;
  final double dailyBurnRate;
  final double daysOfSupply;
  final HealthQuadrant quadrant;
  final int totalOutInPeriod;
  final int totalInInPeriod;

  const ProductHealthForecast({
    required this.product,
    required this.dailyBurnRate,
    required this.daysOfSupply,
    required this.quadrant,
    required this.totalOutInPeriod,
    required this.totalInInPeriod,
  });
}

/// Dynamic Row for the Custom Report Builder.
class CustomReportRow {
  final String groupName;
  final double salesRevenue;
  final double estimatedCost;
  final double profit;
  final double profitMarginPct;
  final int stockInQty;
  final int stockOutQty;
  final int damageQty;
  final double damageValue;

  const CustomReportRow({
    required this.groupName,
    required this.salesRevenue,
    required this.estimatedCost,
    required this.profit,
    required this.profitMarginPct,
    required this.stockInQty,
    required this.stockOutQty,
    required this.damageQty,
    required this.damageValue,
  });
}

/// High-performance analytics service for the Reports module.
class ReportAnalyticsService {
  ReportAnalyticsService._internal();
  static final ReportAnalyticsService _instance =
      ReportAnalyticsService._internal();
  factory ReportAnalyticsService() => _instance;

  /// Calculates Period-Over-Period deltas between [currentTx] and [previousTx].
  Map<String, MetricDelta> computePeriodOverPeriodDeltas({
    required List<StockTransactionModel> currentTx,
    required List<StockTransactionModel> previousTx,
    required Map<String, ProductModel> productMap,
  }) {
    double currentOutVal = 0, currentDmgVal = 0;
    int currentInQty = 0, currentOutQty = 0, currentDmgQty = 0;

    for (final tx in currentTx) {
      final price = productMap[tx.productId]?.sellingPrice ?? 0.0;
      final cost = productMap[tx.productId]?.costPrice ?? 0.0;
      final val = tx.quantity * (price > 0 ? price : cost);
      // Damage is valued at cost, not at what it might have sold for: the loss
      // is what was paid. This used to use the same selling-price figure as
      // revenue, while generateCustomReport below used cost — so the Executive
      // Summary and the Custom Report printed different damage values for the
      // same date range.
      final dmgVal = tx.quantity * cost;

      switch (tx.type) {
        case TransactionType.stockIn:
          currentInQty += tx.quantity;
          break;
        case TransactionType.stockOut:
          currentOutQty += tx.quantity;
          currentOutVal += val;
          break;
        case TransactionType.damage:
          currentDmgQty += tx.quantity;
          currentDmgVal += dmgVal;
          break;
        default:
          break;
      }
    }

    double prevOutVal = 0, prevDmgVal = 0;
    int prevInQty = 0, prevOutQty = 0, prevDmgQty = 0;

    for (final tx in previousTx) {
      final price = productMap[tx.productId]?.sellingPrice ?? 0.0;
      final cost = productMap[tx.productId]?.costPrice ?? 0.0;
      final val = tx.quantity * (price > 0 ? price : cost);
      // Damage is valued at cost, not at what it might have sold for: the loss
      // is what was paid. This used to use the same selling-price figure as
      // revenue, while generateCustomReport below used cost — so the Executive
      // Summary and the Custom Report printed different damage values for the
      // same date range.
      final dmgVal = tx.quantity * cost;

      switch (tx.type) {
        case TransactionType.stockIn:
          prevInQty += tx.quantity;
          break;
        case TransactionType.stockOut:
          prevOutQty += tx.quantity;
          prevOutVal += val;
          break;
        case TransactionType.damage:
          prevDmgQty += tx.quantity;
          prevDmgVal += dmgVal;
          break;
        default:
          break;
      }
    }

    final netCurrentQty = currentInQty - currentOutQty - currentDmgQty;
    final netPrevQty = prevInQty - prevOutQty - prevDmgQty;

    return {
      'stockOutValue': MetricDelta.compute(currentOutVal, prevOutVal),
      'stockOutQty': MetricDelta.compute(
        currentOutQty.toDouble(),
        prevOutQty.toDouble(),
      ),
      'stockInQty': MetricDelta.compute(
        currentInQty.toDouble(),
        prevInQty.toDouble(),
      ),
      'damageQty': MetricDelta.compute(
        currentDmgQty.toDouble(),
        prevDmgQty.toDouble(),
      ),
      'damageValue': MetricDelta.compute(currentDmgVal, prevDmgVal),
      'netMovement': MetricDelta.compute(
        netCurrentQty.toDouble(),
        netPrevQty.toDouble(),
      ),
    };
  }

  /// Generates AI Natural Language Insights from transaction trends.
  List<String> generateAiExecutiveInsights({
    required ReportPeriod period,
    required List<ProductModel> products,
    required Map<String, ProductModel> productMap,
  }) {
    final insights = <String>[];
    final before = period.before;
    final deltas = computePeriodOverPeriodDeltas(
      currentTx: period.current,
      previousTx: before ?? const [],
      productMap: productMap,
    );

    final outValDelta = deltas['stockOutValue'];
    if (before != null && outValDelta != null) {
      if (outValDelta.previous <= 0) {
        // Any sale at all is "100% more" than none.
        insights.add(
          outValDelta.current > 0
              ? 'You have started selling. Growth shows here once there are '
                    'older days to compare with.'
              : 'No sales in these days yet.',
        );
      } else if (outValDelta.percentChange > 10) {
        insights.add(
          'Sales went up by ${outValDelta.percentChange.toStringAsFixed(1)}% compared to before.',
        );
      } else if (outValDelta.percentChange < -10) {
        insights.add(
          'Sales went down by ${outValDelta.percentChange.abs().toStringAsFixed(1)}% compared to before.',
        );
      } else {
        insights.add('Sales are almost the same as before.');
      }
    } else if (period.isAllTime) {
      insights.add(
        'Choose "Last 7 Days" at the top to see if sales went up or down.',
      );
    }

    final lowStockCount = products
        .where((p) => p.needsReorder && p.quantity > 0)
        .length;
    final outCount = products.where((p) => p.quantity <= 0).length;

    if (outCount > 0 || lowStockCount > 0) {
      insights.add(
        '$outCount ${outCount == 1 ? 'product is' : 'products are'} finished, '
        'and $lowStockCount ${lowStockCount == 1 ? 'is' : 'are'} low.',
      );
    } else {
      insights.add('All your products have enough stock.');
    }

    final dmgDelta = deltas['damageQty'];
    if (dmgDelta != null && dmgDelta.current > 0) {
      if (dmgDelta.previous > 0 && dmgDelta.percentChange > 20) {
        insights.add(
          'Damaged stock went up by ${dmgDelta.percentChange.toStringAsFixed(1)}%. Check how items are handled.',
        );
      } else {
        insights.add(
          '${dmgDelta.current.toInt()} units were damaged in these days.',
        );
      }
    }

    return insights;
  }

  /// Scans for operational anomalies & safety hazards.
  List<AnomalyAlert> detectAnomalies({
    required List<StockTransactionModel> transactions,
    required List<ProductModel> products,
    required int periodDays,
    DateTime? now,
  }) {
    final alerts = <AnomalyAlert>[];

    final outMap = <String, int>{};
    for (final tx in transactions) {
      if (tx.type == TransactionType.stockOut) {
        outMap[tx.productId] = (outMap[tx.productId] ?? 0) + tx.quantity;
      }
    }

    int criticalSupplyCount = 0;
    for (final product in products) {
      final movedOut = outMap[product.id] ?? 0;
      final dailyBurn = movedOut / max(periodDays, 1);
      if (dailyBurn > 0) {
        // Available, not on-hand — same reason as computeInventoryHealthForecasts.
        final daysOfSupply = product.availableQuantity / dailyBurn;
        if (daysOfSupply < 5 && product.availableQuantity > 0) {
          criticalSupplyCount++;
        }
      }
    }

    if (criticalSupplyCount > 0) {
      alerts.add(
        AnomalyAlert(
          id: 'critical_stockout',
          title: 'About to finish',
          description:
              '$criticalSupplyCount fast-selling ${criticalSupplyCount == 1 ? 'item' : 'items'} will finish in less than 5 days.',
          severity: AnomalySeverity.danger,
          actionLabel: 'See future sales',
        ),
      );
    }

    int totalDamage = 0;
    int totalOut = 0;
    for (final tx in transactions) {
      if (tx.type == TransactionType.damage) totalDamage += tx.quantity;
      if (tx.type == TransactionType.stockOut) totalOut += tx.quantity;
    }

    if (totalOut > 0 && (totalDamage / totalOut) > 0.08) {
      final pct = ((totalDamage / totalOut) * 100).toStringAsFixed(1);
      alerts.add(
        AnomalyAlert(
          id: 'high_damage_rate',
          title: 'Too much damage',
          description:
              'In the last $periodDays days, $pct% of the stock that went out was damaged.',
          severity: AnomalySeverity.warning,
          actionLabel: 'See damage',
        ),
      );
    }

    // Something put on the shelf this morning has not failed to sell yet.
    final since = (now ?? DateTime.now()).subtract(Duration(days: periodDays));
    final longEnough = periodDays >= ReportPeriod.shortestPace;
    int deadStockCount = 0;
    for (final p in products) {
      final moved = outMap[p.id] ?? 0;
      if (longEnough &&
          moved == 0 &&
          p.quantity > 20 &&
          p.createdAt.isBefore(since)) {
        deadStockCount++;
      }
    }

    if (deadStockCount > 0) {
      alerts.add(
        AnomalyAlert(
          id: 'dead_stock_accumulation',
          title: 'Stock that is not selling',
          description:
              '$deadStockCount ${deadStockCount == 1 ? 'product has' : 'products have'} more than 20 units and no sales in $periodDays days.',
          severity: AnomalySeverity.info,
          actionLabel: 'See them',
        ),
      );
    }

    return alerts;
  }

  /// Calculates predictive stock-out run-rate forecasts for products.
  List<ProductHealthForecast> computeInventoryHealthForecasts({
    required List<StockTransactionModel> transactions,
    required List<ProductModel> products,
    required int periodDays,
    DateTime? now,
  }) {
    final since = (now ?? DateTime.now()).subtract(Duration(days: periodDays));
    final outMap = <String, int>{};
    final inMap = <String, int>{};

    for (final tx in transactions) {
      if (tx.type == TransactionType.stockOut) {
        outMap[tx.productId] = (outMap[tx.productId] ?? 0) + tx.quantity;
      } else if (tx.type == TransactionType.stockIn) {
        inMap[tx.productId] = (inMap[tx.productId] ?? 0) + tx.quantity;
      }
    }

    final forecasts = <ProductHealthForecast>[];

    for (final product in products) {
      final movedOut = outMap[product.id] ?? 0;
      final movedIn = inMap[product.id] ?? 0;

      final dailyBurn = movedOut / max(periodDays, 1);
      // Against available stock, not on-hand: units already reserved for an
      // order cannot be sold again, and measuring the runway against them
      // overstated it exactly where it mattered. Matches
      // StockCalculations.daysOfSupply and ProductModel.needsReorder, which is
      // what decides whether a product appears in the reorder list at all.
      final daysOfSupply = dailyBurn > 0
          ? (product.availableQuantity / dailyBurn)
          : (product.availableQuantity > 0 ? 999.0 : 0.0);

      HealthQuadrant quadrant;
      if (product.quantity <= 0 || daysOfSupply < 14) {
        quadrant = HealthQuadrant.atRisk;
      } else if (movedOut == 0 && product.createdAt.isBefore(since)) {
        quadrant = HealthQuadrant.deadStock;
      } else if (movedOut == 0) {
        quadrant = HealthQuadrant.optimal; // too new to say
      } else if (daysOfSupply > 90 && product.quantity > 15) {
        quadrant = HealthQuadrant.overstocked;
      } else {
        quadrant = HealthQuadrant.optimal;
      }

      forecasts.add(
        ProductHealthForecast(
          product: product,
          dailyBurnRate: dailyBurn,
          daysOfSupply: daysOfSupply,
          quadrant: quadrant,
          totalOutInPeriod: movedOut,
          totalInInPeriod: movedIn,
        ),
      );
    }

    forecasts.sort((a, b) => a.daysOfSupply.compareTo(b.daysOfSupply));
    return forecasts;
  }

  /// Aggregates transactions into custom report rows based on selected grouping dimension.
  List<CustomReportRow> generateCustomReport({
    required List<StockTransactionModel> transactions,
    required Map<String, ProductModel> productMap,
    required String groupBy,
  }) {
    final Map<String, Map<String, double>> groupData = {};

    for (final tx in transactions) {
      String key = 'Nobody';
      if (groupBy == 'category') {
        final p = productMap[tx.productId];
        key = (p != null && p.categoryName.isNotEmpty)
            ? p.categoryName
            : 'No category';
      } else if (groupBy == 'user') {
        key = tx.userName.isNotEmpty
            ? tx.userName
            : (tx.userId.isNotEmpty ? tx.userId : 'System');
      } else if (groupBy == 'vendor') {
        key = tx.vendorName.isNotEmpty ? tx.vendorName : 'No Supplier';
      } else if (groupBy == 'type') {
        key = tx.typeLabel;
      }

      groupData.putIfAbsent(
        key,
        () => {
          'salesRevenue': 0.0,
          'cost': 0.0,
          'stockInQty': 0.0,
          'stockOutQty': 0.0,
          'damageQty': 0.0,
          'damageVal': 0.0,
          'legacyExcluded': 0.0,
        },
      );

      final row = groupData[key]!;
      final p = productMap[tx.productId];
      final price = p?.sellingPrice ?? 0.0;
      final cost = p?.costPrice ?? 0.0;

      if (tx.type == TransactionType.stockOut) {
        row['stockOutQty'] = row['stockOutQty']! + tx.quantity;
        // Margin uses the cost frozen on the ledger row. Legacy rows with no
        // snapshot are counted as units out but left out of revenue/cost so a
        // missing cost is not treated as ₹0.
        if (tx.unitCostAtSale != null) {
          final frozen = tx.unitCostAtSale!;
          row['salesRevenue'] =
              row['salesRevenue']! +
              (tx.quantity * (price > 0 ? price : frozen));
          row['cost'] = row['cost']! + (tx.quantity * frozen);
        } else {
          row['legacyExcluded'] = (row['legacyExcluded'] ?? 0) + 1;
        }
      } else if (tx.type == TransactionType.stockIn) {
        row['stockInQty'] = row['stockInQty']! + tx.quantity;
      } else if (tx.type == TransactionType.damage) {
        row['damageQty'] = row['damageQty']! + tx.quantity;
        row['damageVal'] = row['damageVal']! + (tx.quantity * cost);
      }
    }

    final rows = <CustomReportRow>[];
    groupData.forEach((groupName, map) {
      final revenue = map['salesRevenue']!;
      final cost = map['cost']!;
      final profit = revenue - cost;
      final marginPct = revenue > 0 ? (profit / revenue) * 100 : 0.0;

      rows.add(
        CustomReportRow(
          groupName: groupName,
          salesRevenue: revenue,
          estimatedCost: cost,
          profit: profit,
          profitMarginPct: marginPct,
          stockInQty: map['stockInQty']!.toInt(),
          stockOutQty: map['stockOutQty']!.toInt(),
          damageQty: map['damageQty']!.toInt(),
          damageValue: map['damageVal']!,
        ),
      );
    });

    rows.sort((a, b) => b.salesRevenue.compareTo(a.salesRevenue));
    return rows;
  }
}
