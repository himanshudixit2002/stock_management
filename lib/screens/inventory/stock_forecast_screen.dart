import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/product_provider.dart';
import '../../services/stock_plan.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animations.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../../widgets/truncated_data_banner.dart';
import '../reports/widgets/report_kit.dart';
import 'widgets/panel_table.dart';

class StockForecastScreen extends StatefulWidget {
  const StockForecastScreen({super.key});

  @override
  State<StockForecastScreen> createState() => _StockForecastScreenState();
}

class _StockForecastScreenState extends State<StockForecastScreen> {
  final _search = TextEditingController();

  /// On a computer: only what finishes this week, for one.
  String? _group;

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

  void _choose(String? group) => setState(() => _group = group);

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
    final summary = gone.length + week.length == 0
        ? 'Nothing will finish this week'
        : gone.isEmpty
        ? '${week.length == 1 ? '1 item' : '${week.length} items'} will finish this week'
        : '${gone.length == 1 ? '1 item that sells is' : '${gone.length} items that sell are'} finished'
              '${week.isEmpty ? '' : ', and ${week.length} will be this week'}';
    final buyAgain = vis.allowsId('reorder') && plan.toBuy.isNotEmpty;
    // Not when it is ordered already, or can still wait.
    final now = week.every((r) => r.demand.buyNow) ? 'Buy these now.' : null;
    if (Desk.of(context) && all.isNotEmpty) {
      return _tablePage(
        context,
        count: all.length,
        summary: summary,
        buyAgain: buyAgain,
        groups: [
          ('Finished', 'People ask for these.', gone),
          ('This week', now, week),
          ('This month', 'Put these on the next order.', month),
          ('More than a month', null, fine),
          ('Not selling now', null, still),
          ('Too early to say', 'A few days of sales will tell.', early),
        ],
      );
    }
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
                        summary,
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
                if (buyAgain)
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
          _Group('This week', now, week),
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

extension on _StockForecastScreenState {
  /// All of it in one table: what finishes first is at the top, and a heading
  /// sorts it by what sells most or whom it comes from.
  Widget _tablePage(
    BuildContext context, {
    required int count,
    required String summary,
    required bool buyAgain,
    required List<(String, String?, List<ProductPlan>)> groups,
  }) {
    final side = Responsive.horizontalPadding(context);
    final shown = {
      for (final (title, hint, rows) in groups)
        for (final row in rows)
          if (_group == null || _group == title)
            row: '$title (${rows.length})${hint == null ? '' : '. $hint'}',
    };
    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(title: const Text('How long stock lasts')),
      floatingActionButton: buyAgain
          ? ShimmerButton(
              label: 'Buy again',
              fullWidth: false,
              height: 42,
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.reorderSuggestions),
            )
          : null,
      body: DeskBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TruncatedDataBanner(padding: EdgeInsets.fromLTRB(side, 0, side, 8)),
            ListTools(
              search: TextField(
                controller: _search,
                onChanged: (_) => _choose(_group),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search $count items',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              chips: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _group == null,
                  onSelected: (_) => _choose(null),
                ),
                for (final (title, _, rows) in groups)
                  if (rows.isNotEmpty || _group == title)
                    ChoiceChip(
                      label: Text(title),
                      selected: _group == title,
                      onSelected: (_) => _choose(title),
                    ),
              ],
            ),
            Expanded(
              child: shown.isEmpty
                  ? EmptyStateWidget(
                      icon: Icons.search_off_rounded,
                      title: 'Nothing found',
                      subtitle: _group == null
                          ? 'Nothing with that name.'
                          : 'Try another word, or choose All.',
                    )
                  : Records<ProductPlan>(
                      top: 4,
                      head: Text.rich(
                        TextSpan(
                          text: summary,
                          style: Theme.of(context).textTheme.titleLarge,
                          children: [
                            TextSpan(
                              text: '.  Going by what you sold lately.',
                              style: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      records: shown.keys.toList(),
                      idOf: (row) => row.product.id,
                      groupOf: (row) => shown[row]!,
                      onOpen: (row) => openRecord(
                        context,
                        AppRoutes.productDetail,
                        arguments: row.product,
                        id: row.product.id,
                      ),
                      columns: _columns,
                      card: (_, row) => _Row(row: row),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static final List<RecordColumn<ProductPlan>> _columns = [
    RecordColumn(
      'Product',
      flex: 3,
      by: (row) => row.product.name.toLowerCase(),
      cell: (context, row) => NameCell(
        row.product.name,
        picture: ProductAvatar.of(row.product, size: 36),
        line: Records.roomFor(context, 1000)
            ? null
            : row.product.preferredVendorName,
      ),
    ),
    RecordColumn(
      'Supplier',
      from: 1000,
      by: (row) => row.product.preferredVendorName.isEmpty
          ? null
          : row.product.preferredVendorName.toLowerCase(),
      cell: (_, row) => TextCell(row.product.preferredVendorName),
    ),
    RecordColumn(
      'Category',
      from: 1360,
      by: (row) => row.product.categoryName.isEmpty
          ? null
          : row.product.categoryName.toLowerCase(),
      cell: (_, row) => TextCell(row.product.categoryName),
    ),
    RecordColumn(
      'Sells',
      width: 126,
      // What sells most first: the first click asks for that.
      by: (row) => -row.perDay,
      cell: (_, row) => TextCell(row.sells ? row.speed : ''),
    ),
    RecordColumn(
      'Left',
      width: 90,
      end: true,
      by: (row) => row.product.availableQuantity,
      cell: (_, row) => FigureCell(
        row.product.availableQuantity <= 0
            ? '0'
            : row.product.formatQuantity(row.product.availableQuantity),
        strong: false,
      ),
    ),
    RecordColumn(
      'Limit',
      width: 60,
      end: true,
      from: 860,
      by: (row) => row.product.lowStockThreshold,
      cell: (_, row) =>
          FigureCell('${row.product.lowStockThreshold}', strong: false),
    ),
    RecordColumn(
      'Lasts',
      width: 96,
      end: true,
      by: (row) => row.daysLeft,
      cell: (context, row) => FigureCell(
        row.daysLeft == null ? null : row.lasts,
        color: row.color(context),
      ),
    ),
    RecordColumn(
      'Until',
      width: 100,
      end: true,
      from: 700,
      by: (row) => row.daysLeft,
      cell: (_, row) => TextCell(switch ((row.daysLeft, row.finishesOn)) {
        (final days?, final day?) when days > 0 && days <= 365 =>
          AppDates.day.format(day),
        _ => '',
      }),
    ),
  ];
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
                    color: days == null
                        ? AppTheme.textTer(context)
                        : row.color(context),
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
