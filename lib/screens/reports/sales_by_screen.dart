import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../widgets/permission_gate.dart';
import 'report_data.dart';
import 'reports_screen.dart' show RankRow;
import 'widgets/report_kit.dart';
import 'widgets/share_day_sheet.dart';

enum _By {
  products('Item', 'items', Icons.inventory_2_rounded),
  kinds('Category', 'categories', Icons.category_rounded),
  brands('Brand', 'brands', Icons.sell_rounded),
  customers('Customer', 'customers', Icons.people_rounded),
  helpers('Who sold', 'people', Icons.badge_rounded),
  bills('Bill', 'bills', Icons.receipt_long_rounded),
  hours('Hour', '', Icons.access_time_filled_rounded),
  weekdays('Day', '', Icons.calendar_view_week_rounded);

  const _By(this.label, this.many, this.icon);
  final String label;
  final String many;
  final IconData icon;
}

enum _Sort {
  money('Most money'),
  pieces('Most pieces'),
  profit('Most profit'),
  loss('Least profit');

  const _Sort(this.label);
  final String label;
}

/// The same sales, looked at from every side: what, to whom, by whom, when.
class SalesByScreen extends StatefulWidget {
  const SalesByScreen({super.key, this.by = ''});

  /// Which side to start on, by name. `loss` is items, worst first.
  final String by;

  @override
  State<SalesByScreen> createState() => _SalesByScreenState();
}

class _SalesByScreenState extends State<SalesByScreen> {
  late _By _by =
      _By.values.where((b) => b.name == widget.by).firstOrNull ?? _By.products;
  late _Sort _sort = widget.by == 'loss' ? _Sort.loss : _Sort.money;
  final _search = TextEditingController();
  int _shown = 40;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ReportRow> _rows(ShopReport report) {
    final all = switch (_by) {
      _By.products => report.products,
      _By.kinds => report.kinds,
      _By.brands => report.brands,
      _By.customers => report.customers,
      _By.helpers => report.helpers,
      _By.bills => report.byBill,
      _By.hours || _By.weekdays => const <ReportRow>[],
    };
    final q = _search.text.trim().toLowerCase();
    return [
      for (final r in all)
        if (q.isEmpty || r.name.toLowerCase().contains(q)) r,
    ]..sort(
      (a, b) => switch (_sort) {
        _Sort.money => b.sold.compareTo(a.sold),
        _Sort.pieces => b.count.compareTo(a.count),
        _Sort.profit => b.profit.compareTo(a.profit),
        _Sort.loss => a.profit.compareTo(b.profit),
      },
    );
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: ReportScope(builder: _page),
  );

  Widget _page(BuildContext context) {
    final report = watchReports(context).report;
    return ReportPage(
      title:
          'Sales by ${_by == _By.helpers ? 'person' : _by.label.toLowerCase()}',
      maxWidth: 980,
      actions: [
        const HideAmountsButton(),
        IconButton(
          tooltip: 'Share these numbers',
          icon: const Icon(Icons.ios_share_rounded, size: 21),
          onPressed: () => showShareDay(context),
        ),
      ],
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final b in _By.values)
                _SideChip(
                  by: b,
                  selected: b == _by,
                  onTap: () => setState(() {
                    _by = b;
                    _shown = 40;
                    _search.clear();
                  }),
                ),
            ],
          ),
        ),
        if (report.isEmpty)
          const ReportCard(
            child: NothingHere(text: 'Nothing was sold in these days.'),
          )
        else if (_by == _By.hours || _by == _By.weekdays)
          _when(context, report)
        else
          ..._list(context, report),
      ],
    );
  }

  List<Widget> _list(BuildContext context, ShopReport report) {
    final rows = _rows(report);
    final symbol = Money.symbolOf(context);
    final total = report.sold + (_by == _By.products ? report.withoutBill : 0);
    final many = switch (_by) {
      _By.products => report.products.length,
      _By.kinds => report.kinds.length,
      _By.brands => report.brands.length,
      _By.customers => report.customers.length,
      _By.helpers => report.helpers.length,
      _ => report.byBill.length,
    };
    final top = rows.fold(
      0.0,
      (m, r) => math.max(m, switch (_sort) {
        _Sort.pieces => r.count.toDouble(),
        _Sort.money => r.sold,
        _ => r.profit.abs(),
      }),
    );
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    return [
      Row(
        children: [
          if (many > 8)
            Expanded(
              child: TextField(
                key: const Key('sales-search'),
                controller: _search,
                onChanged: (_) => setState(() => _shown = 40),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search $many ${_by.many}',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            )
          else
            Expanded(
              child: Text(
                '$many ${_by.many}',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
          const SizedBox(width: 8),
          PopupMenuButton<_Sort>(
            tooltip: 'Change the order',
            initialValue: _sort,
            onSelected: (s) => setState(() => _sort = s),
            itemBuilder: (_) => [
              for (final s in _Sort.values)
                PopupMenuItem(value: s, child: Text(s.label)),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Icon(
                    Icons.swap_vert_rounded,
                    size: 18,
                    color: AppTheme.primaryText(context),
                  ),
                  Text(
                    _sort.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ReportCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: rows.isEmpty
            ? const NothingHere(
                icon: Icons.search_off_rounded,
                text: 'Nothing with that name.',
              )
            : Column(
                children: [
                  for (final (i, r) in rows.take(_shown).indexed) ...[
                    if (i > 0)
                      Divider(height: 1, color: AppTheme.dividerC(context)),
                    RankRow(
                      look: _lookOf(r, products[r.id]),
                      name: _nameOf(r),
                      share: top <= 0
                          ? 0
                          : switch (_sort) {
                                  _Sort.pieces => r.count,
                                  _Sort.money => r.sold,
                                  _ => r.profit.abs(),
                                } /
                                top,
                      value: _sort == _Sort.pieces
                          ? '${r.count}'
                          : reportMoney(
                              symbol,
                              _sort == _Sort.money ? r.sold : r.profit,
                            ),
                      hint: _hint(r, symbol, total),
                      onTap: _open(context, r, products[r.id]),
                    ),
                  ],
                  if (rows.length > _shown)
                    TextButton(
                      onPressed: () => setState(() => _shown += 60),
                      child: Text('Show more (${rows.length - _shown} left)'),
                    ),
                ],
              ),
      ),
    ];
  }

  ProductLook _lookOf(ReportRow r, ProductModel? product) => switch (_by) {
    _By.products when product != null => ProductLook.of(product),
    _By.products => ProductLook.named(r.name),
    _By.kinds => ProductLook.named(r.name, category: r.name),
    _ => ProductLook.letterOf(r.name),
  };

  String _nameOf(ReportRow r) {
    if (_by != _By.bills) return r.name;
    final bill = context
        .read<BillingProvider>()
        .invoices
        .where((i) => i.id == r.id)
        .firstOrNull;
    if (bill == null) return r.name;
    final who = bill.customerName.trim();
    return who.isEmpty || bill.customerId.isEmpty ? r.name : '${r.name}, $who';
  }

  String _hint(ReportRow r, String symbol, double total) {
    final share = total <= 0 ? 0 : (r.sold / total * 100);
    final bill = _by != _By.bills
        ? null
        : context
              .read<BillingProvider>()
              .invoices
              .where((i) => i.id == r.id)
              .firstOrNull;
    final earned = r.costMissing
        ? 'buying price missing'
        : r.profit < -0.5
        ? 'lost ${reportMoney(symbol, -r.profit)}'
        : 'earned ${reportMoney(symbol, r.profit)}';
    return [
      if (bill != null)
        AppDates.of('d MMM, h:mm a').format(bill.invoiceDate)
      else if (_by == _By.customers || _by == _By.helpers)
        r.bills == 1 ? '1 bill' : '${r.bills} bills'
      else if (_sort != _Sort.pieces)
        r.count == 1 ? '1 piece' : '${r.count} pieces',
      if (_sort == _Sort.pieces || _sort.index >= _Sort.profit.index)
        'sold ${reportMoney(symbol, r.sold)}',
      if (_sort.index < _Sort.profit.index || r.costMissing) earned,
      if (bill == null && share >= 1) '${share.round()}% of sales',
    ].join(' · ');
  }

  VoidCallback? _open(BuildContext context, ReportRow r, ProductModel? p) {
    final vis = FeatureVisibility.read(context);
    return switch (_by) {
      _By.products when p != null => () => Navigator.pushNamed(
        context,
        AppRoutes.productDetail,
        arguments: p,
      ),
      _By.customers when r.id.isNotEmpty && vis.allowsId('customers') =>
        () => Navigator.pushNamed(
          context,
          AppRoutes.customerDetail,
          arguments: r.id,
        ),
      _By.bills when vis.allowsId('invoices') => () => Navigator.pushNamed(
        context,
        AppRoutes.invoiceDetail,
        arguments: r.id,
      ),
      _ => null,
    };
  }

  Widget _when(BuildContext context, ShopReport report) {
    final symbol = Money.symbolOf(context);
    final byHour = _by == _By.hours;
    if (byHour) {
      var first = 23, last = 0;
      for (final (h, v) in report.hours.indexed) {
        if (v <= 0) continue;
        first = math.min(first, h);
        last = math.max(last, h);
      }
      if (last < first) {
        return const ReportCard(
          child: NothingHere(text: 'These bills do not say what time it was.'),
        );
      }
      return _bars(
        context,
        title: 'Sales by hour',
        hint: report.busiestFrom == null
            ? null
            : 'Busiest from ${ShopReport.hourName(report.busiestFrom!)} to '
                  '${ShopReport.hourName(report.busiestFrom! + 3)}. A good time '
                  'to have someone help.',
        symbol: symbol,
        bars: [
          for (var h = first; h <= last; h++)
            BarDatum(
              label: ShopReport.hourName(
                h,
              ).replaceFirst(' noon', '').replaceFirst(' at night', ''),
              name:
                  '${ShopReport.hourName(h)} to ${ShopReport.hourName(h + 1)}',
              value: report.hours[h],
            ),
        ],
      );
    }
    // How much a usual Monday brings, not all Mondays together: a stretch of
    // days can hold five of one and four of another.
    final range = report.range;
    final start = range.from ?? report.points.first.start;
    final counts = List<int>.filled(7, 0);
    final today = DateTime.now();
    for (
      var d = start;
      d.isBefore(range.to) && !d.isAfter(today);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      counts[d.weekday - 1]++;
    }
    const names = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final each = [
      for (var i = 0; i < 7; i++)
        counts[i] == 0 ? 0.0 : report.weekdays[i] / counts[i],
    ];
    final best = each.indexOf(each.reduce(math.max));
    return _bars(
      context,
      title: 'A usual day of the week',
      hint: (range.days ?? 99) < 14
          ? 'Choose 30 days or more to see which day is really the best.'
          : '${names[best]} is your best day, and '
                '${names[each.indexOf(each.reduce(math.min))]} the quietest.',
      symbol: symbol,
      bars: [
        for (var i = 0; i < 7; i++)
          BarDatum(
            label: names[i].substring(0, 3),
            name: 'A usual ${names[i]}',
            value: each[i],
          ),
      ],
    );
  }

  Widget _bars(
    BuildContext context, {
    required String title,
    required String symbol,
    required List<BarDatum> bars,
    String? hint,
  }) {
    final values = [for (final b in bars) b.value];
    final top = values.reduce(math.max);
    return ReportCard(
      title: title,
      hint: hint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BarStrip(
            symbol: symbol,
            bars: bars,
            height: 150,
            strong: values.indexOf(top),
            resting: 'Touch a bar to see it',
          ),
          const SizedBox(height: 12),
          for (final b in bars)
            if (b.value > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        b.name,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    Text(
                      reportMoney(symbol, b.value),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTheme.tabular,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _SideChip extends StatelessWidget {
  const _SideChip({
    required this.by,
    required this.selected,
    required this.onTap,
  });

  final _By by;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? AppTheme.primaryText(context)
        : AppTheme.textSec(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? AppTheme.primaryTint(context)
            : AppTheme.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          side: BorderSide(
            color: selected
                ? AppTheme.primary(context)
                : AppTheme.dividerC(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(by.icon, size: 18, color: ink),
                  Text(
                    by.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
