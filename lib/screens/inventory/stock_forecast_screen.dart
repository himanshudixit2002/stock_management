import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/product_provider.dart';
import '../../services/stock_plan.dart';
import '../../utils/date_formats.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animations.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../reports/widgets/report_kit.dart';

class StockForecastScreen extends StatefulWidget {
  const StockForecastScreen({super.key});

  @override
  State<StockForecastScreen> createState() => _StockForecastScreenState();
}

class _StockForecastScreenState extends State<StockForecastScreen> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ProductProvider>().loadAnalytics();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewStockForecast,
    featureName: 'How long stock lasts',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final plan = shopPlan(context);
    final all = plan.lines;
    final q = _search.text.trim().toLowerCase();
    final rows = [
      for (final r in all)
        if (q.isEmpty || r.product.name.toLowerCase().contains(q)) r,
    ];
    // Finished and never sold is not a loss to anybody.
    final gone = [
      for (final r in rows)
        if (r.sells && r.product.availableQuantity <= 0) r,
    ];
    List<ProductPlan> between(int from, int to) => [
      for (final r in rows)
        if (r.sells && r.product.availableQuantity > 0)
          if (r.daysLeft case final d? when d >= from && d <= to) r,
    ];
    final week = between(0, 7);
    final month = between(8, 30);
    final fine = between(31, 1 << 30);
    final still = [
      for (final r in rows)
        if (!r.sells && !r.tooEarly) r,
    ];
    final early = [
      for (final r in rows)
        if (r.tooEarly) r,
    ];
    final vis = FeatureVisibility.watch(context);
    return ReportPage(
      title: 'How long stock lasts',
      showDays: false,
      onlyLoadedStock: true,
      children: [
        if (all.isEmpty)
          const ReportCard(
            child: NothingHere(
              icon: Icons.inventory_2_rounded,
              text: 'Add your products first.',
            ),
          )
        else ...[
          ReportCard(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        gone.length + week.length == 0
                            ? 'Nothing will finish this week'
                            : gone.isEmpty
                            ? '${week.length == 1 ? '1 item' : '${week.length} items'} will finish this week'
                            : '${gone.length == 1 ? '1 item that sells is' : '${gone.length} items that sell are'} finished'
                                  '${week.isEmpty ? '' : ', and ${week.length} will be this week'}',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Going by what you sold lately.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (vis.allowsId('reorder') && plan.toBuy.isNotEmpty)
                  ShimmerButton(
                    label: 'Buy again',
                    fullWidth: false,
                    height: 50,
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppRoutes.reorderSuggestions,
                    ),
                  ),
              ],
            ),
          ),
          if (all.length > 10)
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search ${all.length} items',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
              ),
            ),
          if (rows.isEmpty)
            const ReportCard(
              child: NothingHere(
                icon: Icons.search_off_rounded,
                text: 'Nothing with that name.',
              ),
            ),
          _Group('Finished', 'People ask for these.', gone),
          _Group(
            'This week',
            // Not when it is ordered already, or can still wait.
            week.every((r) => r.demand.buyNow) ? 'Buy these now.' : null,
            week,
          ),
          _Group('This month', 'Put these on the next order.', month),
          _Group('More than a month', null, fine, start: 6),
          _Group('Not selling now', null, still, start: 4),
          _Group(
            'Too early to say',
            'A few days of sales will tell.',
            early,
            start: 4,
          ),
        ],
      ],
    );
  }
}

class _Group extends StatefulWidget {
  const _Group(this.title, this.hint, this.rows, {this.start = 12});

  final String title;
  final String? hint;
  final List<ProductPlan> rows;
  final int start;

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    if (rows.isEmpty) return const SizedBox.shrink();
    return ReportCard(
      title: '${widget.title} (${rows.length})',
      hint: widget.hint,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        children: [
          for (final r in _all ? rows : rows.take(widget.start)) _Row(row: r),
          if (rows.length > widget.start)
            TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Show less' : 'Show all ${rows.length}'),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.row});

  final ProductPlan row;

  @override
  Widget build(BuildContext context) {
    final p = row.product;
    final days = row.daysLeft;
    final left = p.availableQuantity;
    final color = days == null || days > 30
        ? AppTheme.success(context)
        : days <= 7
        ? AppTheme.danger(context)
        : AppTheme.warning(context);
    final until = days == null || days == 0 || days > 60
        ? null
        : row.finishesOn;
    final how = [
      // One that came this week is not "not selling".
      if (!row.tooEarly) row.speed,
      left > 0
          ? '$left left'
          : row.tooEarly
          ? 'None left'
          : 'none left',
      if (row.sells && row.demand.buyNow)
        'buy ${row.demand.quantity}'
      else if (row.onTheWay > 0)
        '${row.onTheWay} on the way',
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: () =>
          Navigator.pushNamed(context, AppRoutes.productDetail, arguments: p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ProductAvatar.of(p, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    how,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AmountText(
                  most: 0.3,
                  row.lasts,
                  style: AppTheme.display(
                    15,
                    weight: FontWeight.w700,
                    height: 1.3,
                    color: days == null ? AppTheme.textTer(context) : color,
                  ),
                ),
                if (until != null)
                  AmountText(
                    most: 0.3,
                    'until ${AppDates.of('d MMM').format(until)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
