import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/vendor_scorecard_service.dart';
import '../../utils/currency.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import 'reports_screen.dart' show RankRow;
import 'widgets/report_kit.dart';

/// Which suppliers deliver on time, in full, at the price they quoted.
class VendorScorecardScreen extends StatefulWidget {
  const VendorScorecardScreen({super.key});

  @override
  State<VendorScorecardScreen> createState() => _VendorScorecardScreenState();
}

class _VendorScorecardScreenState extends State<VendorScorecardScreen> {
  int _windowDays = VendorScorecardService.defaultWindowDays;

  static const Map<int, String> _windows = {
    90: '90 days',
    180: '6 months',
    365: '1 year',
    730: '2 years',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isEmpty) return;
      context.read<VendorProvider>().initialize(companyId: companyId);
      context.read<PurchaseOrderProvider>().initialize(companyId: companyId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewVendorScorecard,
      featureName: 'Supplier report',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final vendors = context.watch<VendorProvider>().vendors;
    final orders = context.watch<PurchaseOrderProvider>().orders;
    final symbol = Money.symbolOf(context);

    final card = VendorScorecardService.analyse(
      vendors: vendors,
      orders: orders,
      windowDays: _windowDays,
    );
    final best = card.best;
    final bought = _bought(context.watch<BillingProvider>().invoices);
    // As wide as the other reports. Across a whole laptop the name and its
    // figure stand too far apart to be read together.
    final side = Responsive.sideInPage(context, 860);

    return AppScreenScaffold(
      icon: Icons.grading_rounded,
      title: 'Supplier report',
      subtitle: 'Who you buy from, and how they do',
      iconColor: AppTheme.warningColor,
      isEmpty: card.scores.isEmpty && bought.isEmpty,
      emptyState: const EmptyStateWidget(
        icon: Icons.grading_rounded,
        title: 'No purchase history yet',
        subtitle: 'When you write down what you buy, your suppliers show here.',
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(side, 8, side, 32),
        children: [
          if (bought.isNotEmpty) _boughtCard(context, bought, symbol),
          if (card.scores.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    label: 'Spend',
                    value: Money.compactWithSymbol(symbol, card.totalSpend),
                    icon: Icons.payments_rounded,
                    color: AppTheme.warningColor,
                    caption: card.scores.length == 1
                        ? '1 supplier'
                        : '${card.scores.length} suppliers',
                    dense: true,
                    index: 0,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    label: 'Best rated',
                    value: best == null ? '—' : best.grade,
                    icon: Icons.emoji_events_rounded,
                    color: AppTheme.successColor,
                    caption: best?.vendorName,
                    dense: true,
                    index: 1,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final entry in _windows.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.value),
                      selected: _windowDays == entry.key,
                      onSelected: (_) =>
                          setState(() => _windowDays = entry.key),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'A supplier gets a grade after ${VendorScorecardService.minimumOrdersToRate} orders are received. Coming on '
            'time counts most, then full quantity, then steady price.',
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < card.scores.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnimatedListItem(
                index: i,
                child: _ScoreCard(score: card.scores[i], symbol: symbol),
              ),
            ),
        ],
      ),
    );
  }

  /// From the supplier bills. Most shops write those and never make an order,
  /// and for them this page stayed empty.
  List<_Bought> _bought(List<InvoiceModel> invoices) {
    final since = DateTime.now().subtract(Duration(days: _windowDays));
    final by = <String, _Bought>{};
    for (final i in invoices) {
      if (i.invoiceType != InvoiceType.purchase) continue;
      if (i.isDraft || i.isCancelled || i.invoiceDate.isBefore(since)) continue;
      final name = i.vendorName.trim().isEmpty ? 'No supplier' : i.vendorName;
      final b = by.putIfAbsent(
        i.vendorId.isEmpty ? name : i.vendorId,
        () => _Bought(name),
      );
      b.total += i.grandTotal;
      b.open += i.outstanding;
      b.bills++;
      if (b.last == null || i.invoiceDate.isAfter(b.last!)) {
        b.last = i.invoiceDate;
      }
    }
    return by.values.toList()..sort((a, b) => b.total.compareTo(a.total));
  }

  Widget _boughtCard(BuildContext context, List<_Bought> rows, String symbol) =>
      ReportCard(
        title: 'What you bought',
        hint: 'In the last ${_windows[_windowDays]}',
        child: Column(
          children: [
            for (final b in rows)
              RankRow(
                look: ProductLook.letterOf(b.name),
                name: b.name,
                share: rows.first.total <= 0 ? 0 : b.total / rows.first.total,
                value: reportMoney(symbol, b.total),
                hint: [
                  b.bills == 1 ? '1 bill' : '${b.bills} bills',
                  if (b.last != null)
                    'last ${AppDates.of('d MMM').format(b.last!)}',
                  if (b.open > 0.5) '${reportMoney(symbol, b.open)} to pay',
                ].join(' · '),
              ),
          ],
        ),
      );
}

class _Bought {
  _Bought(this.name);
  final String name;
  double total = 0;
  double open = 0;
  int bills = 0;
  DateTime? last;
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.score, required this.symbol});

  final VendorScore score;
  final String symbol;

  Color get _color {
    final value = score.score;
    if (value == null) return AppTheme.textMuted;
    if (value >= 85) return AppTheme.successColor;
    if (value >= 70) return AppTheme.infoColor;
    if (value >= 55) return AppTheme.warningColor;
    return AppTheme.dangerColor;
  }

  @override
  Widget build(BuildContext context) {
    final variance = score.leadTimeVariance;

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Semantics(
                  label: 'Grade ${score.grade}',
                  child: LetterBlock(
                    score.grade,
                    size: 40,
                    paint: ToyBlock.paintFor(_color),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        score.vendorName.isEmpty
                            ? 'Unnamed supplier'
                            : score.vendorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        score.isRated
                            ? '${score.score!.round()} / 100 · '
                                  '${score.completedCount} received'
                            : 'Not enough received orders to grade',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  Money.compactWithSymbol(symbol, score.totalSpend),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Metric(
                    label: 'On time',
                    value: score.onTimeCount + score.lateCount == 0
                        ? '—'
                        : '${(score.onTimeRate * 100).round()}%',
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'In full',
                    value: score.orderedUnits == 0
                        ? '—'
                        : '${(score.fillRate * 100).round()}%',
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'Days to come',
                    value: score.averageLeadTimeDays == null
                        ? '—'
                        : '${score.averageLeadTimeDays!.round()}',
                    caption: switch (variance?.round()) {
                      null => null,
                      0 => 'as promised',
                      final days when days > 0 => '$days more than promised',
                      final days => '${-days} fewer than promised',
                    },
                    warn: variance != null && variance > 1,
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'Prices',
                    value: score.priceTrendPercent == 0
                        ? 'Same'
                        : '${score.priceTrendPercent > 0 ? '+' : ''}'
                              '${score.priceTrendPercent.toStringAsFixed(1)}%',
                    warn: score.priceTrendPercent > 5,
                  ),
                ),
              ],
            ),
            if (score.openCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  score.openCount == 1
                      ? '1 order has not come yet'
                      : '${score.openCount} orders have not come yet',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.caption,
    this.warn = false,
  });

  final String label;
  final String value;
  final String? caption;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: warn ? AppTheme.warning(context) : null,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: AppTheme.textSec(context)),
        ),
        if (caption != null)
          Text(
            caption!,
            style: TextStyle(
              fontSize: 11,
              color: warn
                  ? AppTheme.warning(context)
                  : AppTheme.textSec(context),
            ),
          ),
      ],
    );
  }
}
