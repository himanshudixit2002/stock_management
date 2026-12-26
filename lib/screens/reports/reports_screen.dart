import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/report_groups.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/product_look.dart';
import '../../utils/report_range.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_worth.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/floating_nav_padding.dart';
import '../../widgets/guide/guide_face.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/shimmer_loading.dart';
import 'report_data.dart';
import 'widgets/gst_question.dart';
import 'widgets/older_note.dart';
import 'widgets/report_kit.dart';
import 'widgets/share_day_sheet.dart';

/// How the shop is doing: the sale first, then what explains it, then every
/// report by name.
///
/// It used to be four tabs that each did their own sums from stock movements,
/// under a list of more reports hidden behind an arrow.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.isTab = true});

  /// False when opened as a page of its own (the /reports route) rather than
  /// as a tab of the home shell, which lends it a Scaffold.
  final bool isTab;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  @override
  void initState() {
    super.initState();
    loadForReports(context);
  }

  @override
  Widget build(BuildContext context) {
    final page = PermissionGate(
      permission: AppPermissions.viewReports,
      child: Column(
        children: [
          SizedBox(height: MediaQuery.paddingOf(context).top),
          if (Desk.of(context))
            _deskHead(context)
          else ...[
            _Header(isTab: widget.isTab),
            const ReportRangeBar(maxWidth: 1180),
            const SizedBox(height: 4),
          ],
          Expanded(child: ReportScope(builder: _body)),
        ],
      ),
    );
    if (widget.isTab) return page;
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: page,
      ),
    );
  }

  /// In line with the cards below, like the head of every other page there.
  Widget _deskHead(BuildContext context) => SizedBox(
    height: PageHead.height + 56,
    child: PageHead(
      maxWidth: Responsive.contentMaxWidth(context),
      bar: AppBar(
        title: const Text('Reports'),
        actions: const [HideAmountsButton(), _ShareButton()],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(56),
          child: Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: ReportRangeBar(inHead: true),
          ),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final vis = FeatureVisibility.watch(context);
    final side = Responsive.horizontalPadding(context);
    final waiting =
        vis.gates.billing && !billing.hasLoaded && billing.errorMessage == null;
    final book = watchReports(context);
    final showMoney = context.select<SettingsProvider, bool>(
      (s) => s.pricingEnabled,
    );

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final desk = ReportPage.onDesk(context);
        // On a big screen every report by name stands beside the numbers. One
        // had to scroll past them all to get to it.
        final three = desk && box.maxWidth >= 1400;
        final hero = SoldCard(book: book, showMoney: showMoney);
        final tiles = _Tiles(book: book);
        final notes = _stack([
          if (showMoney && GstQuestion.isOpen(context, book.report))
            GstQuestion(report: book.report),
          if (showMoney) ?olderNote(context, book.report),
          _Notes(book: book, showMoney: showMoney),
        ]);
        final best = _BestSellers(report: book.report, showMoney: showMoney);
        final paid = _Paid(report: book.report);
        final busy = _BusyHours(report: book.report);
        final reports = _AllReports(
          book: book,
          showMoney: showMoney,
          heading: !three,
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            side,
            4,
            side,
            24 + (widget.isTab ? floatingNavContentInset(context) : 0),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: desk
                    ? Responsive.contentMaxWidth(context) - 2 * side
                    : 1180,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: desk ? 16 : 12,
                children: [
                  if (billing.errorMessage != null)
                    ProviderErrorBanner(message: billing.errorMessage!),
                  if (waiting)
                    const ShimmerLoading(itemCount: 4)
                  else if (three)
                    ReportColumns(
                      shares: const [5, 4, 4],
                      [
                        [hero, if (showMoney) tiles, best],
                        [
                          notes,
                          if (showMoney) ...[paid, busy],
                        ],
                        [reports],
                      ],
                    )
                  else if (desk && wide)
                    ReportColumns(
                      shares: const [6, 5],
                      [
                        [hero, if (showMoney) tiles, best],
                        [
                          notes,
                          if (showMoney) ...[paid, busy],
                        ],
                      ],
                    )
                  else if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: _stack([hero, if (showMoney) tiles, best]),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 5,
                          child: _stack([
                            notes,
                            if (showMoney) ...[paid, busy],
                          ]),
                        ),
                      ],
                    )
                  else
                    _stack([
                      hero,
                      if (showMoney) tiles,
                      notes,
                      best,
                      if (showMoney) ...[paid, busy],
                    ]),
                  if (!three || waiting) reports,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _stack(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: children,
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.isTab});

  final bool isTab;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(isTab ? side : side - 12, 6, 0, 2),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            if (!isTab) ...[const BackButton(), const SizedBox(width: 4)],
            Expanded(
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  'Reports',
                  style: AppTheme.display(20, color: AppTheme.textPri(context)),
                ),
              ),
            ),
            const HideAmountsButton(),
            const _ShareButton(),
            const GuideFace(),
          ],
        ),
      ),
    );
  }
}

class _ShareButton extends StatelessWidget {
  const _ShareButton();

  @override
  Widget build(BuildContext context) => IconButton(
    key: const Key('share-report'),
    tooltip: 'Share these numbers',
    icon: Icon(
      Icons.ios_share_rounded,
      size: 20,
      color: AppTheme.textSec(context),
    ),
    onPressed: () => showShareDay(context),
  );
}

/// The sale, whether it went up, and every day of it.
class SoldCard extends StatelessWidget {
  const SoldCard({super.key, required this.book, this.showMoney = true});

  final ReportBook book;
  final bool showMoney;

  @override
  Widget build(BuildContext context) {
    final report = book.report;
    final range = report.range;
    final symbol = Money.symbolOf(context);
    final pieces = report.products.fold(0.0, (a, p) => a + p.pieces);
    final change = report.changeFrom(book.before);
    final label = !showMoney
        ? 'Pieces sold'
        : report.countsStock
        ? 'Went out of the shop'
        : 'Sold';

    if (report.isEmpty) return _none(context);

    // Hours nobody could have sold in would only squeeze the rest.
    final points = range.isOneDay ? _openHours(report) : report.points;
    final values = [for (final p in points) report.totalOf(p)];
    final top = values.isEmpty ? 0.0 : values.reduce(math.max);
    final best = top <= 0 ? null : values.indexOf(top);

    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$label, ${range.preset == ReportPreset.custom ? range.dates : '${range.label.toLowerCase()} (${range.dates})'}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 2),
          TweenAnimationBuilder<double>(
            tween: Tween(end: showMoney ? report.total : pieces),
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                showMoney ? reportMoney(symbol, value) : '${value.round()}',
                key: const Key('report-total'),
                style: AppTheme.display(
                  44,
                  color: AppTheme.textPri(context),
                  height: 1.2,
                ),
              ),
            ),
          ),
          if (showMoney && change != null)
            ChangeLine(percent: change, than: range.beforeLabel)
          else if (report.countsStock && showMoney)
            Text(
              'From stock taken out, at the selling price. Make bills to see '
              'more here.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          if (showMoney) ...[
            const SizedBox(height: 14),
            BarStrip(
              symbol: symbol,
              resting: 'Touch a bar to see it',
              strong: best,
              bars: [
                for (final p in points)
                  BarDatum(
                    label: p.label,
                    name: p.name,
                    value: report.totalOf(p),
                    hint: p.bills == 0
                        ? ''
                        : p.bills == 1
                        ? '1 bill'
                        : '${p.bills} bills',
                  ),
              ],
              onOpen: range.isOneDay || (range.days ?? 99) > 31
                  ? null
                  : (i) => ReportDays.instance.choose(
                      DateTimeRange(
                        start: points[i].start,
                        end: points[i].start,
                      ),
                    ),
            ),
          ],
          if (!report.countsStock && report.withoutBill > 0.5 && showMoney)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Not in this: ${reportMoney(symbol, report.withoutBill)} of '
                'stock went out without a bill.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// From an hour before the first sale to an hour after the last, and never
  /// less than a usual shop day.
  static List<ReportPoint> _openHours(ShopReport report) {
    var first = 8, last = 20;
    for (final (h, p) in report.points.indexed) {
      if (report.totalOf(p) == 0) continue;
      first = math.min(first, h);
      last = math.max(last, h);
    }
    return report.points.sublist(first, math.min(24, last + 1));
  }

  Widget _none(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final ever = context.select<BillingProvider, bool>(
      (b) => b.invoices.any((i) => i.isSales && !i.isDraft),
    );
    final range = book.report.range;
    final sell = vis.allowsId('fastPos')
        ? AppRoutes.fastPos
        : vis.has(AppPermissions.createInvoices) &&
              vis.gates.billing &&
              vis.isOpen('invoices')
        ? AppRoutes.createInvoice
        : null;
    return ReportCard(
      child: NothingHere(
        icon: Icons.bar_chart_rounded,
        text: !ever
            ? 'Your reports start with your first bill.\nThe sale, the profit '
                  'and what sells best will show here.'
            : range.preset == ReportPreset.today
            ? 'No sale yet today.'
            : 'Nothing was sold in these days.',
        actionLabel: sell != null && (!ever || range.contains(DateTime.now()))
            ? 'Make a bill'
            : ever
            ? 'See all time'
            : null,
        onAction: sell != null && (!ever || range.contains(DateTime.now()))
            ? () => Navigator.pushNamed(context, sell)
            : () => ReportDays.instance.select(ReportPreset.all),
      ),
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles({required this.book});

  final ReportBook book;

  @override
  Widget build(BuildContext context) {
    final report = book.report;
    final vis = FeatureVisibility.watch(context);
    final symbol = Money.symbolOf(context);
    // As on "Who owes": with the old balance, and less what they gave before.
    final dues = oweBook(context);
    final owing = dues.people.where((p) => p.owesUs).length;
    void open(String route) => Navigator.pushNamed(context, route);
    final back = report.givenBackTotal;
    return TileGrid(
      tiles: [
        if (vis.has(AppPermissions.viewCosts))
          FigureTile(
            icon: Icons.savings_rounded,
            label: 'You earned',
            value: reportMoney(symbol, report.grossProfit),
            color: report.grossProfit < 0
                ? AppTheme.danger(context)
                : AppTheme.success(context),
            hint: report.isEmpty
                ? null
                : report.profitIsRough
                ? 'At most. Some buying prices are missing'
                : '${report.margin.toStringAsFixed(1)}% of sales',
            onTap: vis.allowsId('profitLoss')
                ? () => open(AppRoutes.profitLoss)
                : null,
          ),
        FigureTile(
          icon: Icons.receipt_long_rounded,
          label: 'Bills',
          value: '${report.bills}',
          hint: report.bills == 0
              ? null
              : 'About ${reportMoney(symbol, report.averageBill)} each',
          onTap: vis.isOpen('salesBy')
              ? () => Navigator.pushNamed(
                  context,
                  AppRoutes.salesBy,
                  arguments: 'bills',
                )
              : null,
        ),
        FigureTile(
          icon: Icons.payments_rounded,
          label: 'Money received',
          value: reportMoney(symbol, report.receivedTotal - back),
          hint: back > 0.5
              ? '${reportMoney(symbol, back)} was given back'
              : 'Old credit paid now counts too',
          onTap: vis.allowsId('billingReports')
              ? () => open(AppRoutes.billingReports)
              : null,
        ),
        FigureTile(
          icon: Icons.schedule_rounded,
          label: 'To collect',
          value: reportMoney(symbol, dues.total),
          color: dues.total > 0.5 ? AppTheme.warning(context) : null,
          hint: owing == 0
              ? 'Nobody owes you'
              : owing == 1
              ? 'From 1 customer'
              : 'From $owing customers',
          onTap: vis.allowsId('aging') ? () => open(AppRoutes.aging) : null,
        ),
      ],
    );
  }
}

/// A few sentences, each leading to what can be done about it.
class _Notes extends StatelessWidget {
  const _Notes({required this.book, required this.showMoney});

  final ReportBook book;
  final bool showMoney;

  @override
  Widget build(BuildContext context) {
    final report = book.report;
    final vis = FeatureVisibility.watch(context);
    final symbol = Money.symbolOf(context);
    final products = context.watch<ProductProvider>().analyticsProducts;
    final byId = {for (final p in products) p.id: p};
    final notes = showMoney
        ? report.notes(
            before: book.before,
            money: (v) => reportMoney(symbol, v),
          )
        : const <ReportNote>[];
    final out = products.where((p) => p.quantity <= 0).length;
    final low = products.where((p) => p.quantity > 0 && p.needsReorder).length;

    void open(String route, [Object? arguments]) =>
        Navigator.pushNamed(context, route, arguments: arguments);
    VoidCallback? actionFor(ReportNote note) => switch (note.kind) {
      ReportNoteKind.loss =>
        vis.isOpen('salesBy') ? () => open(AppRoutes.salesBy, 'loss') : null,
      ReportNoteKind.credit =>
        vis.allowsId('aging') ? () => open(AppRoutes.aging) : null,
      ReportNoteKind.damage =>
        vis.allowsId('damageHistory')
            ? () => open(AppRoutes.damageHistory)
            : null,
      ReportNoteKind.clock =>
        vis.isOpen('salesBy') ? () => open(AppRoutes.salesBy, 'hours') : null,
      ReportNoteKind.up || ReportNoteKind.down =>
        byId[note.productId] == null
            ? null
            : () => openRecord(
                context,
                AppRoutes.productDetail,
                arguments: byId[note.productId],
                id: note.productId,
              ),
      _ => null,
    };
    final costs = vis.has(AppPermissions.viewCosts);
    final rows = [
      // Up or down in all is said right under the sale already.
      for (final note
          in notes
              .where(
                (n) =>
                    n.productId.isNotEmpty ||
                    (n.kind != ReportNoteKind.up &&
                        n.kind != ReportNoteKind.down),
              )
              // What was lost on an item says what it cost.
              .where(
                (n) =>
                    costs ||
                    (n.kind != ReportNoteKind.loss &&
                        n.kind != ReportNoteKind.damage),
              )
              .take(5))
        _NoteRow(
          icon: switch (note.kind) {
            ReportNoteKind.up => Icons.trending_up_rounded,
            ReportNoteKind.down => Icons.trending_down_rounded,
            ReportNoteKind.best => Icons.emoji_events_rounded,
            ReportNoteKind.clock => Icons.access_time_filled_rounded,
            ReportNoteKind.loss => Icons.warning_amber_rounded,
            ReportNoteKind.credit => Icons.schedule_rounded,
            ReportNoteKind.damage => Icons.delete_outline_rounded,
            ReportNoteKind.missing => Icons.help_outline_rounded,
          },
          color: switch (note.kind) {
            ReportNoteKind.up ||
            ReportNoteKind.best => AppTheme.success(context),
            ReportNoteKind.loss => AppTheme.danger(context),
            ReportNoteKind.down ||
            ReportNoteKind.credit ||
            ReportNoteKind.damage => AppTheme.warning(context),
            _ => AppTheme.primary(context),
          },
          text: note.text,
          onTap: actionFor(note),
        ),
      if (out + low > 0)
        _NoteRow(
          icon: Icons.inventory_2_rounded,
          color: AppTheme.warning(context),
          text: [
            if (out > 0) out == 1 ? '1 item is finished' : '$out are finished',
            if (low > 0) low == 1 ? '1 is running low' : '$low are running low',
          ].join(' and ').replaceFirst('are finished', 'items are finished'),
          onTap: vis.allowsId('reorder')
              ? () => open(AppRoutes.reorderSuggestions)
              : vis.isOpen('lowStock')
              ? () => open(AppRoutes.lowStock)
              : null,
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return ReportCard(
      title: 'Good to know',
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(children: rows),
    );
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.icon,
    required this.color,
    required this.text,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
              SizedBox(
                width: 28,
                child: onTap == null
                    ? null
                    : Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: AppTheme.textTer(context),
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

enum _Rank { pieces, money, profit }

class _BestSellers extends StatefulWidget {
  const _BestSellers({required this.report, required this.showMoney});

  final ShopReport report;
  final bool showMoney;

  @override
  State<_BestSellers> createState() => _BestSellersState();
}

class _BestSellersState extends State<_BestSellers> {
  _Rank _rank = _Rank.money;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final costs = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.viewCosts);
    final rank = widget.showMoney ? _rank : _Rank.pieces;
    num of(ReportRow r) => switch (rank) {
      _Rank.pieces => r.pieces,
      _Rank.money => r.sold,
      _Rank.profit => r.profit,
    };
    final rows = [
      for (final r in widget.report.products)
        if (of(r) > 0) r,
    ]..sort((a, b) => of(b).compareTo(of(a)));
    if (rows.isEmpty) return const SizedBox.shrink();
    final top = of(rows.first).toDouble();
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    return ReportCard(
      title: 'What sells the most',
      trailing: !pageIsOpen(context, AppRoutes.salesBy)
          ? null
          : TextButton(
              onPressed: () => Navigator.pushNamed(
                context,
                AppRoutes.salesBy,
                arguments: 'products',
              ),
              child: const Text('See all'),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showMoney) ...[
            _Segments(
              labels: ['Pieces', 'Money', if (costs) 'Profit'],
              selected: rank.index,
              onSelect: (i) => setState(() => _rank = _Rank.values[i]),
            ),
            const SizedBox(height: 8),
          ],
          for (final r in rows.take(5))
            RankRow(
              look: products[r.id] == null
                  ? ProductLook.named(r.name)
                  : ProductLook.of(products[r.id]!),
              name: r.name,
              share: top <= 0 ? 0 : of(r) / top,
              value: switch (rank) {
                _Rank.pieces => '${r.amount} sold',
                _Rank.money => reportMoney(symbol, r.sold),
                _Rank.profit => reportMoney(symbol, r.profit),
              },
              onTap: products[r.id] == null
                  ? null
                  : () => openRecord(
                      context,
                      AppRoutes.productDetail,
                      arguments: products[r.id],
                      id: r.id,
                    ),
            ),
        ],
      ),
    );
  }
}

/// A picture, a name, a bar as long as its share, and the amount.
class RankRow extends StatelessWidget {
  const RankRow({
    super.key,
    required this.look,
    required this.name,
    required this.share,
    required this.value,
    this.hint,
    this.onTap,
  });

  final ProductLook look;
  final String name;
  final double share;
  final String value;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            ProductAvatar(look: look, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AmountText(
                        value,
                        most: 0.4,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ],
                  ),
                  if (hint != null)
                    Text(
                      hint!,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 5,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(color: AppTheme.well(context)),
                          ),
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: share.clamp(0.01, 1),
                              child: ColoredBox(
                                color: AppTheme.primary(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Segments extends StatelessWidget {
  const _Segments({
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: AppTheme.well(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              child: Material(
                color: i == selected
                    ? AppTheme.card(context)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppTheme.radiusSM - 3),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelect(i);
                  },
                  child: SizedBox(
                    height: 42,
                    child: Center(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: i == selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: i == selected
                              ? AppTheme.textPri(context)
                              : AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Paid extends StatelessWidget {
  const _Paid({required this.report});

  final ShopReport report;

  @override
  Widget build(BuildContext context) {
    final parts = paymentsByName(report.received);
    if (parts.isEmpty) return const SizedBox.shrink();
    return ReportCard(
      title: 'How people paid',
      child: SplitBar(
        symbol: Money.symbolOf(context),
        parts: [
          for (final p in parts)
            (
              name: p.key,
              value: p.value,
              color: paymentColor(context, p.key),
              icon: paymentIcon(p.key),
            ),
        ],
      ),
    );
  }
}

class _BusyHours extends StatelessWidget {
  const _BusyHours({required this.report});

  final ShopReport report;

  @override
  Widget build(BuildContext context) {
    // For one day the bars on top are the hours already.
    if (report.range.isOneDay || report.busiestFrom == null) {
      return const SizedBox.shrink();
    }
    var first = 23, last = 0;
    for (final (h, v) in report.hours.indexed) {
      if (v <= 0) continue;
      first = math.min(first, h);
      last = math.max(last, h);
    }
    final hours = report.hours.sublist(first, last + 1);
    final from = report.busiestFrom!;
    return ReportCard(
      title: 'Busy hours',
      child: BarStrip(
        height: 64,
        symbol: Money.symbolOf(context),
        strong: hours.indexOf(hours.reduce(math.max)),
        resting:
            'Busiest from ${ShopReport.hourName(from)} to '
            '${ShopReport.hourName(from + 3)}',
        bars: [
          for (final (i, v) in hours.indexed)
            BarDatum(
              label: ShopReport.hourName(
                first + i,
              ).replaceFirst(' noon', '').replaceFirst(' at night', ''),
              name:
                  '${ShopReport.hourName(first + i)} to '
                  '${ShopReport.hourName(first + i + 1)}',
              value: v,
            ),
        ],
      ),
    );
  }
}

/// Every report by name, with its number where it has one.
class _AllReports extends StatelessWidget {
  const _AllReports({
    required this.book,
    required this.showMoney,
    this.heading = true,
  });

  final ReportBook book;
  final bool showMoney;
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final costs = vis.has(AppPermissions.viewCosts);
    final symbol = Money.symbolOf(context);
    final worth = StockWorth.of(
      context.watch<ProductProvider>().analyticsProducts,
    );
    final report = book.report;
    String? live(String id) => !showMoney
        ? null
        : switch (id) {
            'profitLoss'
                when costs && book.expensesCounted && !report.isEmpty =>
              '${report.netProfit < 0 ? 'Short by' : 'Kept'} '
                  '${reportMoney(symbol, report.netProfit.abs())}',
            'damageHistory' when costs && report.damageLoss > 0.5 =>
              reportMoney(symbol, report.damageLoss),
            'valuationTrends' when costs && worth.amount > 0 => reportMoney(
              symbol,
              worth.amount,
            ),
            'taxSummary' when report.tax > 0.5 => reportMoney(
              symbol,
              report.tax,
            ),
            _ => null,
          };
    final cards = [
      for (final (title, ids) in kReportGroups)
        if ([
              for (final id in ids)
                if (FeatureMap.getById(id) case final e? when vis.lists(e)) e,
            ]
            case final entries when entries.isNotEmpty)
          ReportCard(
            title: title,
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            child: Column(
              children: [
                for (final e in entries)
                  _ReportRowLink(
                    entry: e,
                    live: live(e.id),
                    // Its page begins with what was paid. This is not that.
                    words: e.id == 'valuationTrends' && worth.atSellingPrice
                        ? 'What it will sell for. Some buying prices are '
                              'missing'
                        : null,
                  ),
              ],
            ),
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
            child: Semantics(
              container: true,
              header: true,
              child: Text(
                'All reports',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final across = box.maxWidth >= 1000
                ? 3
                : box.maxWidth >= 640
                ? 2
                : 1;
            // Each next card goes under the shortest column.
            final columns = List.generate(across, (_) => <Widget>[]);
            final heights = List<int>.filled(across, 0);
            for (final card in cards) {
              final at = heights.indexOf(heights.reduce(math.min));
              columns[at].add(card);
              heights[at] += 2 + ((card.child as Column).children.length);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                for (final column in columns)
                  Expanded(child: Column(spacing: 12, children: column)),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ReportRowLink extends StatelessWidget {
  const _ReportRowLink({required this.entry, this.live, this.words});

  final FeatureEntry entry;
  final String? live;

  /// In place of what it is about, when [live] needs a word.
  final String? words;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: () => Navigator.pushNamed(context, entry.route),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(entry.icon, size: 24, color: AppTheme.primary(context)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    Text(
                      live == null ? entry.subtitle : words ?? entry.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (live != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: AmountText(
                    live!,
                    most: 0.26,
                    cap: 120,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppTheme.textTer(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The product a report row is about, if it is still in the list.
ProductModel? productOf(BuildContext context, ReportRow row) => context
    .read<ProductProvider>()
    .analyticsProducts
    .where((p) => p.id == row.id)
    .firstOrNull;
