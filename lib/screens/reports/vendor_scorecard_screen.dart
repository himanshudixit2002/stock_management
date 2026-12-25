import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/vendor_scorecard_service.dart';
import '../../utils/currency.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart';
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
      child: ReportScope(builder: _buildContent),
    );
  }

  /// Whether what was paid for goods may be named. Who comes on time and in full
  /// is for everybody who may open the page.
  bool get _costs =>
      FeatureVisibility.read(context).has(AppPermissions.viewCosts);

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
    final desk = ReportPage.onDesk(context);

    return AppScreenScaffold(
      maxWidth: desk
          ? ReportPage.widest + 2 * Responsive.horizontalPadding(context)
          : null,
      icon: Icons.grading_rounded,
      title: 'Supplier report',
      subtitle: desk ? null : 'Who you buy from, and how they do',
      iconColor: AppTheme.warningColor,
      actions: [if (_costs) const HideAmountsButton()],
      isEmpty: card.scores.isEmpty && bought.isEmpty,
      emptyState: const EmptyStateWidget(
        icon: Icons.grading_rounded,
        title: 'No purchase history yet',
        subtitle: 'When you write down what you buy, your suppliers show here.',
      ),
      body: desk
          ? _table(context, _Supplier.join(bought, card.scores), card, symbol)
          : ListView(
              padding: EdgeInsets.fromLTRB(side, 8, side, 32),
              children: [
                if (bought.isNotEmpty) _boughtCard(context, bought, symbol),
                if (card.scores.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (_costs) ...[
                        Expanded(
                          child: MetricCard(
                            label: 'Spend',
                            value: compactReportMoney(symbol, card.totalSpend),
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
                      ],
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
                      for (final choice in _choices)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: choice,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _howGraded,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < card.scores.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AnimatedListItem(
                      index: i,
                      child: _ScoreCard(
                        score: card.scores[i],
                        symbol: symbol,
                        costs: _costs,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  static const _howGraded =
      'A supplier gets a grade after '
      '${VendorScorecardService.minimumOrdersToRate} orders are received. '
      'Coming on time counts most, then full quantity, then steady price.';

  List<Widget> get _choices => [
    for (final entry in _windows.entries)
      ChoiceChip(
        label: Text(entry.value),
        selected: _windowDays == entry.key,
        onSelected: (_) => setState(() => _windowDays = entry.key),
      ),
  ];

  /// What was bought from a supplier and how it came, in one line. On a phone
  /// the same supplier is in two lists.
  Widget _table(
    BuildContext context,
    List<_Supplier> rows,
    VendorScorecard card,
    String symbol,
  ) {
    final best = card.best;
    final may = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.viewVendors);
    final vendors = context.watch<VendorProvider>();
    return Column(
      children: [
        ListTools(chips: _choices),
        Expanded(
          child: Records<_Supplier>(
            records: rows,
            idOf: (s) => s.id,
            top: 4,
            onOpen: !may
                ? null
                : (s) {
                    if (vendors.getVendorById(s.id) case final vendor?) {
                      openRecord(
                        context,
                        AppRoutes.vendorDetail,
                        arguments: vendor,
                        id: s.id,
                      );
                    }
                  },
            head: Row(
              spacing: 28,
              children: [
                if (card.scores.isNotEmpty && _costs)
                  _Fact(
                    'Spend, on orders',
                    compactReportMoney(symbol, card.totalSpend),
                  ),
                if (best != null)
                  _Fact('Best rated', '${best.grade}, ${best.vendorName}'),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Text(
                        _howGraded,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            card: (_, s) => ReportCard(
              child: NameCell(
                s.name,
                picture: LetterBlock(s.name, size: 36),
                line: [
                  if (s.score case final score?) 'Grade ${score.grade}',
                  if (s.bought case final b? when _costs)
                    reportMoney(symbol, b.total),
                ].join(', '),
              ),
            ),
            columns: _columns(symbol),
          ),
        ),
      ],
    );
  }

  List<RecordColumn<_Supplier>> _columns(String symbol) => [
    RecordColumn(
      'Supplier',
      flex: 3,
      by: (s) => s.name.toLowerCase(),
      cell: (context, s) => NameCell(
        s.name,
        picture: LetterBlock(s.name, size: 36),
        line: switch (s.score?.openCount ?? 0) {
          0 => null,
          1 => '1 order has not come yet',
          final open => '$open orders have not come yet',
        },
      ),
    ),
    RecordColumn(
      'Grade',
      width: 108,
      by: (s) => s.score?.score == null ? null : -s.score!.score!,
      cell: (context, s) => s.score?.score == null
          ? const Tooltip(
              message: 'Not enough received orders to grade',
              child: TextCell(''),
            )
          : Row(
              spacing: 8,
              children: [
                LetterBlock(
                  s.score!.grade,
                  size: 30,
                  paint: ToyBlock.paintFor(s.score!.color),
                ),
                Expanded(child: TextCell('${s.score!.score!.round()} / 100')),
              ],
            ),
    ),
    RecordColumn(
      'On time',
      width: 64,
      end: true,
      by: (s) => s.score?.onTime,
      cell: (_, s) => FigureCell(_percent(s.score?.onTime), strong: false),
    ),
    RecordColumn(
      'In full',
      width: 60,
      end: true,
      from: 700,
      by: (s) => s.score?.inFull,
      cell: (_, s) => FigureCell(_percent(s.score?.inFull), strong: false),
    ),
    RecordColumn(
      'Days to come',
      width: 124,
      end: true,
      from: 940,
      by: (s) => s.score?.averageLeadTimeDays,
      cell: (context, s) {
        final days = s.score?.averageLeadTimeDays;
        if (days == null) return const FigureCell(null);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            FigureCell('${days.round()}', strong: false),
            if (s.score!.asPromised case final words?)
              Text(
                words,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: s.score!.leadTimeVariance! > 1
                      ? AppTheme.warning(context)
                      : AppTheme.textTer(context),
                ),
              ),
          ],
        );
      },
    ),
    RecordColumn(
      'Prices',
      width: 64,
      end: true,
      from: 860,
      by: (s) => s.score?.priceTrendPercent,
      cell: (context, s) => FigureCell(
        s.score?.prices,
        strong: false,
        color: (s.score?.priceTrendPercent ?? 0) > 5
            ? AppTheme.warning(context)
            : null,
      ),
    ),
    if (_costs)
      RecordColumn(
        'Ordered',
        width: 92,
        end: true,
        from: 1200,
        by: (s) => s.score?.totalSpend,
        cell: (_, s) => FigureCell(
          s.score == null
              ? null
              : compactReportMoney(symbol, s.score!.totalSpend),
          strong: false,
        ),
      ),
    RecordColumn(
      'Last bill',
      width: 72,
      from: 1060,
      by: (s) => s.bought?.last,
      cell: (_, s) => TextCell(
        s.bought?.last == null
            ? ''
            : AppDates.of('d MMM').format(s.bought!.last!),
      ),
    ),
    RecordColumn(
      'Bills',
      width: 44,
      end: true,
      from: 1000,
      by: (s) => s.bought?.bills,
      cell: (_, s) => FigureCell(
        s.bought == null ? null : '${s.bought!.bills}',
        strong: false,
      ),
    ),
    if (_costs)
      RecordColumn(
        'Left to pay',
        width: 92,
        end: true,
        by: (s) => s.bought?.open,
        cell: (context, s) => FigureCell(
          (s.bought?.open ?? 0) > 0.5
              ? reportMoney(symbol, s.bought!.open)
              : null,
          color: AppTheme.danger(context),
        ),
      ),
    if (_costs)
      RecordColumn(
        'You bought',
        width: 96,
        end: true,
        by: (s) => s.bought?.total,
        cell: (_, s) => FigureCell(
          s.bought == null ? null : reportMoney(symbol, s.bought!.total),
        ),
      ),
  ];

  static String? _percent(double? rate) =>
      rate == null ? null : '${(rate * 100).round()}%';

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
        () => _Bought(name, id: i.vendorId),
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
                value: _costs
                    ? reportMoney(symbol, b.total)
                    : b.bills == 1
                    ? '1 bill'
                    : '${b.bills} bills',
                hint: [
                  if (_costs) b.bills == 1 ? '1 bill' : '${b.bills} bills',
                  if (b.last != null)
                    'last ${AppDates.of('d MMM').format(b.last!)}',
                  if (b.open > 0.5 && _costs)
                    '${reportMoney(symbol, b.open)} to pay',
                ].join(' · '),
              ),
          ],
        ),
      );
}

/// A supplier with the bills and the orders there are of them.
class _Supplier {
  const _Supplier(this.id, this.name, {this.bought, this.score});

  final String id;
  final String name;
  final _Bought? bought;
  final VendorScore? score;

  /// Those with bills first, the most bought on top, then the rest as graded.
  static List<_Supplier> join(List<_Bought> bought, List<VendorScore> scores) {
    final left = [...scores];
    VendorScore? take(_Bought b) {
      final at = left.indexWhere(
        (s) => b.id.isEmpty ? s.vendorName == b.name : s.vendorId == b.id,
      );
      return at < 0 ? null : left.removeAt(at);
    }

    return [
      for (final b in bought)
        if (take(b) case final score)
          _Supplier(
            b.id.isNotEmpty ? b.id : score?.vendorId ?? b.name,
            b.name,
            bought: b,
            score: score,
          ),
      for (final s in left)
        _Supplier(
          s.vendorId,
          s.vendorName.isEmpty ? 'Unnamed supplier' : s.vendorName,
          score: s,
        ),
    ];
  }
}

extension on VendorScore {
  Color get color => switch (score) {
    null => AppTheme.textMuted,
    >= 85 => AppTheme.successColor,
    >= 70 => AppTheme.infoColor,
    >= 55 => AppTheme.warningColor,
    _ => AppTheme.dangerColor,
  };

  /// Null while nothing has come that could be judged.
  double? get onTime => onTimeCount + lateCount == 0 ? null : onTimeRate;
  double? get inFull => orderedUnits == 0 ? null : fillRate;

  String get prices => priceTrendPercent == 0
      ? 'Same'
      : '${priceTrendPercent > 0 ? '+' : ''}'
            '${priceTrendPercent.toStringAsFixed(1)}%';

  /// "2 more than promised".
  String? get asPromised => switch (leadTimeVariance?.round()) {
    null => null,
    0 => 'as promised',
    final days when days > 0 => '$days more than promised',
    final days => '${-days} fewer than promised',
  };
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 260),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.display(
            19,
            weight: FontWeight.w700,
            height: 1.35,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    ),
  );
}

class _Bought {
  _Bought(this.name, {this.id = ''});
  final String name;
  final String id;
  double total = 0;
  double open = 0;
  int bills = 0;
  DateTime? last;
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({
    required this.score,
    required this.symbol,
    required this.costs,
  });

  final VendorScore score;
  final String symbol;

  /// Whether what was spent is shown.
  final bool costs;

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
                    paint: ToyBlock.paintFor(score.color),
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
                if (costs)
                  Text(
                    compactReportMoney(symbol, score.totalSpend),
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
                    value: score.onTime == null
                        ? '—'
                        : '${(score.onTime! * 100).round()}%',
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'In full',
                    value: score.inFull == null
                        ? '—'
                        : '${(score.inFull! * 100).round()}%',
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'Days to come',
                    value: score.averageLeadTimeDays == null
                        ? '—'
                        : '${score.averageLeadTimeDays!.round()}',
                    caption: score.asPromised,
                    warn: variance != null && variance > 1,
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'Prices',
                    value: score.prices,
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
