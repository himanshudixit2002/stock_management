import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/product_look.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/permission_gate.dart';
import '../pos/widgets/pos_ui.dart';
import 'report_data.dart';
import 'reports_screen.dart' show RankRow;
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
    // Those that "Buy again" lists, since that is where the button leads.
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
    return ReportPage(
      title: 'Best sellers',
      actions: const [HideAmountsButton()],
      children: [
        if (count == 0)
          const ReportCard(
            child: NothingHere(
              icon: Icons.star_outline_rounded,
              text: 'Nothing was sold in these days.',
            ),
          )
        else ...[
          ReportCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  stars.length == 1
                      ? '1 item brings most of your money'
                      : '${stars.length} of $count items bring most of your '
                            'money',
                  style: TextStyle(
                    fontSize: 19,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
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
          if (short.isNotEmpty)
            PosNotice(
              short.length == 1
                  ? '${short.first.name} is one of your stars, and it is '
                        '${short.first.quantity <= 0 ? 'finished' : 'running low'}.'
                  : '${short.length} of your stars are finished or running '
                        'low: ${short.take(3).map((p) => p.name).join(', ')}.',
              tone: PosTone.warning,
              actionLabel: 'Buy again',
              onAction: () =>
                  Navigator.pushNamed(context, AppRoutes.reorderSuggestions),
            ),
          for (var i = 0; i < 3; i++)
            if (groups[i].isNotEmpty)
              _group(
                context,
                i,
                names[i],
                switch (i) {
                  0 => 'Never let these finish.',
                  1 => 'Steady. Keep some of each.',
                  _ => 'Buy less of these, so money is not stuck in them.',
                },
                groups[i],
                byId,
                symbol,
                stars.first.sold,
              ),
        ],
      ],
    );
  }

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
          for (final r in shown)
            RankRow(
              look: byId[r.id] == null
                  ? ProductLook.named(r.name)
                  : ProductLook.of(byId[r.id]!),
              name: r.name,
              share: r.sold / top,
              value: reportMoney(symbol, r.sold),
              hint: [
                '${r.count} sold',
                if (byId[r.id] case final p?)
                  p.quantity <= 0 ? 'finished' : '${p.quantity} left',
              ].join(' · '),
              onTap: byId[r.id] == null
                  ? null
                  : () => Navigator.pushNamed(
                      context,
                      AppRoutes.productDetail,
                      arguments: byId[r.id],
                    ),
            ),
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
