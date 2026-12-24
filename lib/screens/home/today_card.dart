import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/day_sales.dart';
import '../../utils/currency.dart';
import '../../widgets/glass_panel.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/report_range.dart';
import '../reports/widgets/report_kit.dart' show HideAmountsButton, reportMoney;
import '../reports/widgets/share_day_sheet.dart';

/// Today's sale, on top of Home.
///
/// Home used to count products and alerts and never said how the day was going:
/// after a sale it looked exactly as before.
class TodayCard extends StatelessWidget {
  const TodayCard({super.key});

  /// Whether this person may see what was sold at all.
  static bool shownTo(FeatureVisibility vis) => vis.allowsId('invoices');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: HiddenAmounts.instance,
    builder: (context, _, _) => _card(context),
  );

  Widget _card(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final billing = context.watch<BillingProvider>();
    if (!billing.hasLoaded) return const _Loading();
    final seesProfit = vis.has(AppPermissions.viewReports);
    final day = DaySales.of(
      billing.invoices,
      now: DateTime.now(),
      products: seesProfit
          ? {
              for (final p
                  in context.watch<ProductProvider>().analyticsProducts)
                p.id: p,
            }
          : const {},
    );
    // Nothing to sell yet: the first steps above already say what comes first.
    final hasProducts = context.select<ProductProvider, bool>(
      (p) => p.totalProducts > 0,
    );
    final symbol = Money.symbolOf(context);
    final sell = vis.allowsId('fastPos')
        ? AppRoutes.fastPos
        : vis.has(AppPermissions.createInvoices)
        ? AppRoutes.createInvoice
        : null;
    return GlassPanel(
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        onTap: () {
          HapticFeedback.selectionClick();
          Navigator.pushNamed(
            context,
            seesProfit ? AppRoutes.reports : AppRoutes.invoices,
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: _words(context, day, symbol, seesProfit)),
                  const SizedBox(width: 8),
                  _Week(week: day.week, symbol: symbol),
                ],
              ),
              if (day.bills == 0 && sell != null && hasProducts) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('today-sell'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: () => Navigator.pushNamed(context, sell),
                  icon: const Icon(Icons.point_of_sale_rounded, size: 20),
                  label: Text(
                    day.everSold ? 'Make a bill' : 'Make your first bill',
                  ),
                ),
              ],
              // At closing time, the message many owners write by hand.
              if (seesProfit && day.bills > 0 && DateTime.now().hour >= 18) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('today-share'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: () => showShareDay(
                    context,
                    range: ReportRange.of(
                      ReportPreset.today,
                      now: DateTime.now(),
                    ),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('Send today\'s total'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _words(
    BuildContext context,
    DaySales day,
    String symbol,
    bool seesProfit,
  ) {
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    final facts = [
      if (day.bills > 0) day.bills == 1 ? '1 bill' : '${day.bills} bills',
      if (day.onCredit > 0.5) '${reportMoney(symbol, day.onCredit)} on credit',
      if (day.bills == 0 && day.yesterday > 0)
        'Yesterday ${reportMoney(symbol, day.yesterday)}',
      if (day.bills == 0 && day.yesterday <= 0) 'No sale yet today',
    ];
    final earned = seesProfit && day.bills > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                'Sold today',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            const SizedBox(width: 2),
            const SizedBox(height: 28, child: HideAmountsButton(size: 17)),
          ],
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: day.sold),
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              reportMoney(symbol, value),
              style: TextStyle(
                fontSize: 32,
                height: 1.15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                fontFeatures: AppTheme.tabular,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(facts.join(' · '), style: quiet),
        if (earned)
          Text(
            // Too good to be true while buying prices are missing.
            '${day.salesWithoutCost > 0.5 ? 'You earned up to' : 'You earned'} '
            '${reportMoney(symbol, day.profit)}',
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              color: day.profit < 0
                  ? AppTheme.danger(context)
                  : AppTheme.success(context),
            ),
          ),
        if (day.isBestOfWeek)
          Text(
            'Best day of the week so far',
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              color: AppTheme.warning(context),
            ),
          ),
      ],
    );
  }
}

/// Seven small bars, today in full colour.
class _Week extends StatelessWidget {
  const _Week({required this.week, required this.symbol});

  final List<double> week;
  final String symbol;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final top = week.fold(0.0, math.max);
    final today = DateTime.now();
    return Semantics(
      label:
          'Last seven days. Yesterday ${Money.short(symbol, week[5])}, '
          'today ${Money.short(symbol, week[6])}',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 5,
        children: [
          for (final (i, value) in week.indexed)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  width: 13,
                  height: top <= 0 || value <= 0 ? 4 : 4 + 52 * value / top,
                  decoration: BoxDecoration(
                    color: i == 6
                        ? AppTheme.primary(context)
                        : AppTheme.primary(context).withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _letters[(today.weekday - 1 - (6 - i) + 7) % 7],
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: i == 6 ? FontWeight.w700 : FontWeight.w500,
                    color: i == 6
                        ? AppTheme.textPri(context)
                        : AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sold today',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: 120,
          height: 26,
          decoration: BoxDecoration(
            color: AppTheme.well(context),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        const SizedBox(height: 26),
      ],
    ),
  );
}
