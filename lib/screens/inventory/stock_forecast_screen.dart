import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/stock_calculations.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../reports/widgets/report_kit.dart';

/// How long one item lasts at the speed it is going.
class StockLasts {
  const StockLasts(this.product, this.perDay, this.days);

  final ProductModel product;
  final double perDay;

  /// Null when it does not sell, so it cannot run out.
  final int? days;

  /// Finished first, then what will finish next. What does not sell comes last.
  ///
  /// A product is judged from the day it came into the shop: ten sold in its
  /// first two days is five a day, not ten in a month.
  static List<StockLasts> of(
    List<ProductModel> products,
    List<StockTransactionModel> transactions, {
    required DateTime now,
  }) {
    DateTime? first;
    for (final t in transactions) {
      if (first == null || t.date.isBefore(first)) first = t.date;
    }
    final byProduct = <String, List<StockTransactionModel>>{};
    for (final t in transactions) {
      (byProduct[t.productId] ??= []).add(t);
    }
    final out = [
      for (final p in products)
        if (StockCalculations.dailyBurnRate(
              byProduct[p.id] ?? const [],
              p.id,
              now: now,
              firstTransactionAt: first == null || p.createdAt.isAfter(first)
                  ? p.createdAt
                  : first,
            )
            case final perDay)
          StockLasts(
            p,
            perDay,
            p.availableQuantity <= 0
                ? 0
                : perDay <= 0
                ? null
                : StockCalculations.daysOfSupply(p, perDay).floor(),
          ),
    ];
    return out..sort((a, b) {
      final by = (a.days ?? 1 << 30).compareTo(b.days ?? 1 << 30);
      return by != 0 ? by : b.perDay.compareTo(a.perDay);
    });
  }

  /// `about 2 a day`, `about 3 a week`: never a tenth of a biscuit.
  String get speed {
    if (perDay <= 0) return 'Not selling';
    if (perDay >= 1) return 'About ${perDay.round()} a day';
    final week = perDay * 7;
    if (week >= 1) return 'About ${week.round()} a week';
    return 'About ${math.max(1, (perDay * 30).round())} a month';
  }
}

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
    featureName: 'How long stock will last',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final all = StockLasts.of(
      context.watch<ProductProvider>().analyticsProducts,
      context.watch<StockProvider>().allTransactions,
      now: DateTime.now(),
    );
    final q = _search.text.trim().toLowerCase();
    final rows = [
      for (final r in all)
        if (q.isEmpty || r.product.name.toLowerCase().contains(q)) r,
    ];
    // Finished and never sold is not a loss to anybody.
    final gone = [
      for (final r in rows)
        if (r.days == 0 && r.perDay > 0) r,
    ];
    List<StockLasts> between(int from, int to) => [
      for (final r in rows)
        if (r.days case final d? when d >= from && d <= to && r.perDay > 0)
          if (r.product.availableQuantity > 0) r,
    ];
    final week = between(0, 7);
    final month = between(8, 30);
    final fine = between(31, 1 << 30);
    final still = [
      for (final r in rows)
        if (r.perDay <= 0) r,
    ];
    final vis = FeatureVisibility.watch(context);
    return ReportPage(
      title: 'How long stock will last',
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
                        style: TextStyle(
                          fontSize: 18,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Going by what was sold in the last 30 days.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (vis.allowsId('reorder') && gone.length + week.length > 0)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppRoutes.reorderSuggestions,
                    ),
                    child: const Text('Buy again'),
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
          _Group('This week', 'Buy these now.', week),
          _Group('This month', 'Put these on the next order.', month),
          _Group('More than a month', null, fine, start: 6),
          _Group('Not selling now', null, still, start: 4),
        ],
      ],
    );
  }
}

class _Group extends StatefulWidget {
  const _Group(this.title, this.hint, this.rows, {this.start = 12});

  final String title;
  final String? hint;
  final List<StockLasts> rows;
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

  final StockLasts row;

  @override
  Widget build(BuildContext context) {
    final p = row.product;
    final days = row.days;
    final color = days == null || days > 30
        ? AppTheme.success(context)
        : days <= 7
        ? AppTheme.danger(context)
        : AppTheme.warning(context);
    final until = days == null || days == 0 || days > 60
        ? null
        : AppDates.of('d MMM').format(DateTime.now().add(Duration(days: days)));
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: () =>
          Navigator.pushNamed(context, AppRoutes.productDetail, arguments: p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ProductAvatar(look: ProductLook.of(p), size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    '${row.speed} · ${p.availableQuantity <= 0 ? 'none' : p.availableQuantity} left',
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
                  days == null
                      ? '-'
                      : days == 0 && p.availableQuantity <= 0
                      ? 'Finished'
                      : days == 0
                      ? 'Today'
                      : days == 1
                      ? '1 day'
                      : days > 365
                      ? 'Over a year'
                      : '$days days',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: days == null ? AppTheme.textTer(context) : color,
                  ),
                ),
                if (until != null)
                  AmountText(
                    most: 0.3,
                    'until $until',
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
