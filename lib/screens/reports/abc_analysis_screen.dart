import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../pos/widgets/pos_ui.dart';
import 'report_data.dart';
import 'reports_screen.dart' show RankRow;
import 'widgets/older_note.dart';
import 'widgets/report_kit.dart';

/// The items that bring the first 80% of the money, the next 15%, and the rest.
///
/// Shops know this as "a few things sell all day". It used to be called ABC
/// Analysis, with a pie and a column headed "Cum %".
class AbcAnalysisScreen extends StatefulWidget {
  const AbcAnalysisScreen({super.key});

  @override
  State<AbcAnalysisScreen> createState() => _AbcAnalysisScreenState();
}

class _AbcAnalysisScreenState extends State<AbcAnalysisScreen> {
  final Set<int> _all = {};

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: ReportScope(builder: _page),
  );

  /// The best sellers are whatever it takes to reach 80%. The one that crosses
  /// the line belongs to them: with one item at 85% of sales, that is the star.
  static List<List<ReportRow>> split(List<ReportRow> products) {
    final rows = [
      for (final p in products)
        if (p.sold > 0) p,
    ]..sort((a, b) => b.sold.compareTo(a.sold));
    final total = rows.fold(0.0, (a, r) => a + r.sold);
    final out = [<ReportRow>[], <ReportRow>[], <ReportRow>[]];
    var sum = 0.0;
    for (final r in rows) {
      out[sum < total * 0.8
              ? 0
              : sum < total * 0.95
              ? 1
              : 2]
          .add(r);
      sum += r.sold;
    }
    return out;
  }

  Widget _page(BuildContext context) {
    final report = watchReports(context).report;
    final symbol = Money.symbolOf(context);
    final groups = split(report.products);
    final count = groups.fold(0, (a, g) => a + g.length);
    final byId = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    double sum(List<ReportRow> g) => g.fold(0, (a, r) => a + r.sold);
    final stars = groups.first;
    // Those that "To buy" lists, since that is where the button leads.
    final plan = shopPlan(context);
    final short = [
      for (final r in stars)
        if (plan[r.id] case final line? when line.demand.buyNow) line.product,
    ];
    final colors = [
      AppTheme.primary(context),
      AppTheme.primary(context).withValues(alpha: 0.55),
      AppTheme.primary(context).withValues(alpha: 0.25),
    ];
    const names = ['Stars', 'Good helpers', 'The rest'];
    const icons = [
      Icons.star_rounded,
      Icons.star_half_rounded,
      Icons.star_outline_rounded,
    ];
    const hints = [
      'Never let these finish.',
      'Steady. Keep some of each.',
      'Buy less of these, so money is not stuck in them.',
    ];
    final answer = [
      if (count > 0)
        ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                stars.length == 1
                    ? '1 thing brings most of your money'
                    : '${stars.length} of $count things bring most of your '
                          'money',
                style: TextStyle(
                  fontSize: 20,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 14),
              SplitBar(
                symbol: symbol,
                parts: [
                  for (var i = 0; i < 3; i++)
                    (
                      name: '${names[i]} (${groups[i].length})',
                      value: sum(groups[i]),
                      color: colors[i],
                      icon: icons[i],
                    ),
                ],
              ),
            ],
          ),
        ),
      ?olderNote(context, report),
      if (short.isNotEmpty)
        PosNotice(
          short.length == 1
              ? '${short.first.name} is one of your stars, and it is '
                    '${short.first.quantity <= 0 ? 'finished' : 'running low'}.'
              : '${short.length} of your stars are finished or running '
                    'low: ${short.take(3).map((p) => p.name).join(', ')}.',
          tone: PosTone.warning,
          actionLabel: pageIsOpen(context, AppRoutes.reorderSuggestions)
              ? 'To buy'
              : null,
          onAction: () =>
              Navigator.pushNamed(context, AppRoutes.reorderSuggestions),
        ),
    ];
    final desk = ReportPage.onDesk(context) && count > 0;
    return ReportPage(
      title: 'Best sellers',
      maxWidth: ReportPage.onDesk(context) ? ReportPage.widest : 860,
      actions: const [HideAmountsButton()],
      side: answer,
      table: !desk
          ? null
          : (context, foot) => _table(
              context,
              [
                for (final (i, g) in groups.indexed)
                  for (final r in g) (r, '${names[i]}. ${hints[i]}'),
              ],
              byId,
              symbol,
              foot,
            ),
      children: [
        if (count == 0)
          const ReportCard(
            child: NothingHere(
              icon: Icons.star_outline_rounded,
              text: 'Nothing was sold in these days.',
            ),
          )
        else if (!desk) ...[
          ...answer,
          for (var i = 0; i < 3; i++)
            if (groups[i].isNotEmpty)
              _group(
                context,
                i,
                names[i],
                hints[i],
                groups[i],
                byId,
                symbol,
                stars.first.sold,
              ),
        ],
      ],
    );
  }

  /// All of them in columns, the three groups under each other.
  Widget _table(
    BuildContext context,
    List<(ReportRow, String)> rows,
    Map<String, ProductModel> byId,
    String symbol,
    Widget? foot,
  ) {
    final top = rows.first.$1.sold;
    final total = rows.fold(0.0, (a, r) => a + r.$1.sold);
    return Records<(ReportRow, String)>(
      records: rows,
      idOf: (r) => r.$1.id,
      groupOf: (r) => r.$2,
      top: 4,
      foot: foot,
      onOpen: (r) => _open(context, byId[r.$1.id]),
      card: (context, r) => ReportCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: _rank(context, r.$1, byId, symbol, top),
      ),
      columns: [
        RecordColumn(
          'Item',
          flex: 3,
          by: (r) => r.$1.name.toLowerCase(),
          cell: (_, r) => NameCell(
            r.$1.name,
            picture: ProductAvatar(look: _look(r.$1, byId), size: 40),
          ),
        ),
        RecordColumn(
          'Pieces',
          width: 64,
          end: true,
          by: (r) => r.$1.pieces,
          cell: (_, r) => FigureCell(r.$1.amount, strong: false),
        ),
        RecordColumn(
          'Left',
          width: 64,
          end: true,
          by: (r) => byId[r.$1.id]?.quantity,
          cell: (context, r) => switch (byId[r.$1.id]) {
            null => const FigureCell(null),
            final p => FigureCell(
              goodsCount(p.baseUnit, p.quantity),
              strong: p.needsReorder,
              color: p.needsReorder ? p.stockLevel.color(context) : null,
            ),
          },
        ),
        RecordColumn(
          'Sold',
          width: 100,
          end: true,
          by: (r) => r.$1.sold,
          cell: (_, r) => FigureCell(reportMoney(symbol, r.$1.sold)),
        ),
        if (FeatureVisibility.watch(context).has(AppPermissions.viewCosts))
          RecordColumn(
            'Earned',
            width: 100,
            end: true,
            from: 860,
            by: (r) => r.$1.costMissing ? null : r.$1.profit,
            cell: (context, r) => FigureCell(
              r.$1.costMissing ? null : reportMoney(symbol, r.$1.profit),
              strong: false,
              color: r.$1.profit < -0.5 ? AppTheme.danger(context) : null,
            ),
          ),
        RecordColumn(
          'Of all sales',
          width: 140,
          from: 640,
          cell: (_, r) => ShareCell(
            r.$1.sold / top,
            text: r.$1.sold / total < .01
                ? '<1%'
                : '${(r.$1.sold / total * 100).round()}%',
          ),
        ),
      ],
    );
  }

  static ProductLook _look(ReportRow r, Map<String, ProductModel> byId) =>
      byId[r.id] == null
      ? ProductLook.named(r.name)
      : ProductLook.of(byId[r.id]!);

  static void _open(BuildContext context, ProductModel? product) {
    if (product == null) return;
    openRecord(
      context,
      AppRoutes.productDetail,
      arguments: product,
      id: product.id,
    );
  }

  Widget _rank(
    BuildContext context,
    ReportRow r,
    Map<String, ProductModel> byId,
    String symbol,
    double top,
  ) => RankRow(
    look: _look(r, byId),
    name: r.name,
    share: r.sold / top,
    value: reportMoney(symbol, r.sold),
    hint: [
      '${r.amount} sold',
      if (byId[r.id] case final p?)
        p.quantity <= 0
            ? 'finished'
            : '${goodsCount(p.baseUnit, p.quantity)} left',
    ].join(' · '),
    onTap: byId[r.id] == null ? null : () => _open(context, byId[r.id]),
  );

  Widget _group(
    BuildContext context,
    int index,
    String name,
    String hint,
    List<ReportRow> rows,
    Map<String, ProductModel> byId,
    String symbol,
    double top,
  ) {
    final open = _all.contains(index);
    final shown = open ? rows : rows.take(6).toList();
    return ReportCard(
      title: name,
      hint: hint,
      child: Column(
        children: [
          for (final r in shown) _rank(context, r, byId, symbol, top),
          if (rows.length > 6)
            TextButton(
              onPressed: () =>
                  setState(() => open ? _all.remove(index) : _all.add(index)),
              child: Text(open ? 'Show less' : 'Show all ${rows.length}'),
            ),
        ],
      ),
    );
  }
}
