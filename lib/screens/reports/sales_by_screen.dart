import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import 'report_data.dart';
import 'reports_screen.dart' show RankRow, SoldCard;
import 'widgets/older_note.dart';
import 'widgets/report_kit.dart';
import 'widgets/share_day_sheet.dart';

enum _By {
  products('Item', 'items', Icons.inventory_2_rounded),
  kinds('Category', 'categories', Icons.category_rounded),
  brands('Company', 'companies', Icons.sell_rounded),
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
    // A bill is looked for by who bought, too: that is the name in the list.
    final buyers = q.isEmpty || _by != _By.bills
        ? const <String, String>{}
        : {
            for (final i in context.read<BillingProvider>().invoices)
              i.id: i.customerName.toLowerCase(),
          };
    return [
      for (final r in all)
        if (q.isEmpty ||
            r.name.toLowerCase().contains(q) ||
            (buyers[r.id] ?? '').contains(q))
          r,
    ]..sort(
      (a, b) => switch (_sort) {
        _Sort.money => b.sold.compareTo(a.sold),
        _Sort.pieces => b.pieces.compareTo(a.pieces),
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

  bool get _byTime => _by == _By.hours || _by == _By.weekdays;

  /// What was earned says what the goods cost.
  bool get _costs =>
      FeatureVisibility.read(context).has(AppPermissions.viewCosts);

  Widget _page(BuildContext context) {
    final book = watchReports(context);
    final report = book.report;
    final desk = ReportPage.onDesk(context);
    final older = olderNote(context, report);
    if (!_costs && _sort.index >= _Sort.profit.index) _sort = _Sort.money;
    final sides = [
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
    ];
    return ReportPage(
      title:
          'Sales by ${_by == _By.helpers ? 'person' : _by.label.toLowerCase()}',
      maxWidth: desk ? ReportPage.widest : 980,
      actions: [
        const HideAmountsButton(),
        IconButton(
          tooltip: 'Share these numbers',
          icon: const Icon(Icons.ios_share_rounded, size: 21),
          onPressed: () => showShareDay(context),
        ),
      ],
      tools: desk
          ? ListTools(
              chips: sides,
              end: report.isEmpty || _byTime
                  ? null
                  : SizedBox(width: 250, child: _searchBox(report)),
            )
          : null,
      table: !desk || report.isEmpty || _byTime
          ? null
          : (context, foot) => _table(context, report, foot),
      side: [
        SoldCard(book: book),
        ?older,
        _earned(context, report),
      ],
      children: [
        if (!desk)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 8, children: sides),
          ),
        if (!desk || _byTime) ?older,
        if (report.isEmpty)
          const ReportCard(
            child: NothingHere(text: 'Nothing was sold in these days.'),
          )
        else if (_byTime)
          _when(context, report)
        else if (!desk)
          ..._list(context, report),
      ],
    );
  }

  int _many(ShopReport report) => switch (_by) {
    _By.products => report.products.length,
    _By.kinds => report.kinds.length,
    _By.brands => report.brands.length,
    _By.customers => report.customers.length,
    _By.helpers => report.helpers.length,
    _ => report.byBill.length,
  };

  double _total(ShopReport report) =>
      report.sold + (_by == _By.products ? report.withoutBill : 0);

  Widget _searchBox(ShopReport report) => TextField(
    key: const Key('sales-search'),
    controller: _search,
    onChanged: (_) => setState(() => _shown = 40),
    decoration: InputDecoration(
      isDense: true,
      hintText: 'Search ${_many(report)} ${_by.many}',
      prefixIcon: const Icon(Icons.search_rounded, size: 20),
      suffixIcon: _search.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () => setState(_search.clear),
            ),
    ),
  );

  /// What the shop earned with these sales, beside the list on a computer.
  Widget _earned(BuildContext context, ShopReport report) {
    final symbol = Money.symbolOf(context);
    final vis = FeatureVisibility.watch(context);
    return TileGrid(
      minWidth: 150,
      tiles: [
        if (_costs)
          FigureTile(
            icon: Icons.savings_rounded,
            label: 'You earned',
            value: reportMoney(symbol, report.grossProfit),
            color: report.grossProfit < 0
                ? AppTheme.danger(context)
                : AppTheme.success(context),
            hint: report.profitIsRough
                ? 'At most. Some buying prices are missing'
                : '${report.margin.toStringAsFixed(1)}% of sales',
            onTap: vis.allowsId('profitLoss')
                ? () => Navigator.pushNamed(context, AppRoutes.profitLoss)
                : null,
          ),
        FigureTile(
          icon: Icons.receipt_long_rounded,
          label: 'Bills',
          value: '${report.bills}',
          hint: report.bills == 0
              ? null
              : 'About ${reportMoney(symbol, report.averageBill)} each',
          onTap: _by == _By.bills
              ? null
              : () => setState(() {
                  _by = _By.bills;
                  _search.clear();
                }),
        ),
      ],
    );
  }

  Widget _table(BuildContext context, ShopReport report, Widget? foot) {
    final rows = _rows(report);
    final symbol = Money.symbolOf(context);
    final total = _total(report);
    final top = rows.fold(0.0, (m, r) => math.max(m, r.sold));
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final bills = _by != _By.bills
        ? const <String, InvoiceModel>{}
        : {for (final i in context.watch<BillingProvider>().invoices) i.id: i};
    if (rows.isEmpty) {
      return ListView(
        padding: EdgeInsets.fromLTRB(
          Responsive.horizontalPadding(context),
          4,
          Responsive.horizontalPadding(context),
          24,
        ),
        children: const [
          ReportCard(
            child: NothingHere(
              icon: Icons.search_off_rounded,
              text: 'Nothing with that name.',
            ),
          ),
        ],
      );
    }
    final opens = switch (_by) {
      _By.products || _By.customers || _By.bills => true,
      _ => false,
    };
    final byPeople = _by == _By.customers || _by == _By.helpers;
    return Records<ReportRow>(
      // Another side has other columns: its own order, and its own top.
      key: ValueKey(_by),
      records: rows,
      idOf: (r) => r.id.isEmpty ? r.name : r.id,
      top: 4,
      foot: foot,
      onOpen: opens ? (r) => _open(context, r, products[r.id])?.call() : null,
      card: (context, r) => ReportCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: RankRow(
          look: _lookOf(r, products[r.id]),
          name: _nameOf(r),
          share: top <= 0 ? 0 : r.sold / top,
          value: reportMoney(symbol, r.sold),
          hint: _hint(r, symbol, total),
          onTap: _open(context, r, products[r.id]),
        ),
      ),
      columns: [
        RecordColumn(
          _by == _By.bills ? 'Customer' : _by.label,
          flex: 3,
          by: (r) => _firstName(r, bills[r.id]).toLowerCase(),
          cell: (context, r) => NameCell(
            _firstName(r, bills[r.id]),
            picture: ProductAvatar(
              look: _by == _By.bills
                  ? ProductLook.letterOf(_firstName(r, bills[r.id]))
                  : _lookOf(r, products[r.id]),
              size: 36,
            ),
            line: _by == _By.bills
                ? [
                    r.name,
                    if (bills[r.id] case final bill?
                        when !Records.roomFor(context, 620))
                      AppDates.of('d MMM').format(bill.invoiceDate),
                  ].join(', ')
                : r.costMissing && _costs
                ? 'Buying price missing'
                : null,
          ),
        ),
        if (_by == _By.bills) ...[
          RecordColumn(
            'Date',
            width: 116,
            from: 620,
            by: (r) => bills[r.id]?.invoiceDate,
            cell: (_, r) => TextCell(
              bills[r.id] == null
                  ? ''
                  : AppDates.of(
                      'd MMM, h:mm a',
                    ).format(bills[r.id]!.invoiceDate),
            ),
          ),
          RecordColumn(
            'Who sold',
            width: 120,
            from: 860,
            by: (r) => bills[r.id]?.createdByName.toLowerCase(),
            cell: (_, r) => TextCell(bills[r.id]?.createdByName ?? ''),
          ),
        ] else if (byPeople)
          RecordColumn(
            'Bills',
            width: 56,
            end: true,
            by: (r) => r.bills,
            cell: (_, r) => FigureCell('${r.bills}', strong: false),
          ),
        RecordColumn(
          'Pieces',
          width: 64,
          end: true,
          from: byPeople || _by == _By.bills ? 760 : 0,
          by: (r) => r.pieces,
          cell: (_, r) => FigureCell(r.amount, strong: false),
        ),
        if (_by == _By.products)
          RecordColumn(
            'Left',
            width: 64,
            end: true,
            from: 860,
            by: (r) => products[r.id]?.quantity,
            cell: (context, r) => switch (products[r.id]) {
              null => const FigureCell(null),
              final p => FigureCell(
                goodsCount(p.baseUnit, p.quantity),
                strong: false,
                color: p.needsReorder ? p.stockLevel.color(context) : null,
              ),
            },
          ),
        RecordColumn(
          'Sold',
          width: 100,
          end: true,
          by: (r) => r.sold,
          cell: (_, r) => FigureCell(reportMoney(symbol, r.sold)),
        ),
        if (_costs)
          RecordColumn(
            'Earned',
            width: 100,
            end: true,
            by: (r) => r.costMissing ? null : r.profit,
            cell: (context, r) => FigureCell(
              r.costMissing ? null : reportMoney(symbol, r.profit),
              color: r.profit < -0.5
                  ? AppTheme.danger(context)
                  : AppTheme.success(context),
            ),
          ),
        if (_by != _By.bills)
          RecordColumn(
            'Of all sales',
            width: 150,
            from: 700,
            cell: (_, r) => ShareCell(
              top <= 0 ? 0 : r.sold / top,
              text: total <= 0
                  ? ''
                  : r.sold / total < .01
                  ? '<1%'
                  : '${(r.sold / total * 100).round()}%',
            ),
          ),
      ],
    );
  }

  /// The name a person knows. A bill has only its number, which stands under
  /// the customer.
  String _firstName(ReportRow r, InvoiceModel? bill) {
    if (_by != _By.bills) return r.name;
    final who = bill?.customerName.trim() ?? '';
    return who.isEmpty ? 'Walk-in customer' : who;
  }

  List<Widget> _list(BuildContext context, ShopReport report) {
    final rows = _rows(report);
    final symbol = Money.symbolOf(context);
    final total = _total(report);
    final many = _many(report);
    final top = rows.fold(
      0.0,
      (m, r) => math.max(m, switch (_sort) {
        _Sort.pieces => r.pieces,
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
            Expanded(child: _searchBox(report))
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
                if (_costs || s.index < _Sort.profit.index)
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
                                  _Sort.pieces => r.pieces,
                                  _Sort.money => r.sold,
                                  _ => r.profit.abs(),
                                } /
                                top,
                      value: _sort == _Sort.pieces
                          ? r.amount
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
        r.unit.isEmpty
            ? piecesText(r.pieces)
            : goodsCount(r.unit, r.count, pieces: true),
      if (_sort == _Sort.pieces || _sort.index >= _Sort.profit.index)
        'sold ${reportMoney(symbol, r.sold)}',
      if (_costs && (_sort.index < _Sort.profit.index || r.costMissing)) earned,
      if (bill == null && share >= 1) '${share.round()}% of sales',
    ].join(' · ');
  }

  VoidCallback? _open(BuildContext context, ReportRow r, ProductModel? p) {
    final vis = FeatureVisibility.read(context);
    return switch (_by) {
      _By.products when p != null => () => openRecord(
        context,
        AppRoutes.productDetail,
        arguments: p,
        id: r.id,
      ),
      _By.customers when r.id.isNotEmpty && vis.allowsId('customers') =>
        () => openRecord(
          context,
          AppRoutes.customerDetail,
          arguments: r.id,
          id: r.id,
        ),
      _By.bills when vis.allowsId('invoices') => () => openRecord(
        context,
        AppRoutes.invoiceDetail,
        arguments: r.id,
        id: r.id,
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
    Widget strip(double height) => BarStrip(
      symbol: symbol,
      bars: bars,
      height: height,
      strong: values.indexOf(top),
      resting: 'Touch a bar to see it',
    );
    if (ReportPage.onDesk(context) && FormSides.fitsIn(context)) {
      // The bars, and beside them the same in figures.
      return ReportColumns(
        shares: const [5, 3],
        [
          [ReportCard(title: title, hint: hint, child: strip(300))],
          [
            ReportCard(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                children: [
                  for (final b in bars)
                    if (b.value > 0)
                      AnswerLine(
                        b.name,
                        reportMoney(symbol, b.value),
                        strong: b.value == top,
                      ),
                ],
              ),
            ),
          ],
        ],
      );
    }
    return ReportCard(
      title: title,
      hint: hint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          strip(150),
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
