import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/dead_stock_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../pos/widgets/pos_ui.dart';
import '../products/widgets/price_sheet.dart';
import 'widgets/report_kit.dart';

/// Goods that sit on the shelf, how much money is stuck in them, and what can
/// be done about each.
class DeadStockScreen extends StatefulWidget {
  const DeadStockScreen({super.key});

  @override
  State<DeadStockScreen> createState() => _DeadStockScreenState();
}

class _DeadStockScreenState extends State<DeadStockScreen> {
  int _days = 60;

  static const _choices = {
    30: '1 month',
    60: '2 months',
    90: '3 months',
    180: '6 months',
  };

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewDeadStock,
    featureName: 'Stock not selling',
    child: ReportScope(builder: _page),
  );

  Widget _page(BuildContext context) {
    final report = DeadStockService.analyse(
      products: context.watch<ProductProvider>().analyticsProducts,
      transactions: context.watch<StockProvider>().allTransactions,
      staleAfterDays: _days,
      deadAfterDays: _days * 2,
    );
    final symbol = Money.symbolOf(context);
    const stuckBands = {
      MovementBand.stale,
      MovementBand.dead,
      MovementBand.neverSold,
    };
    final stuck = [
      for (final e in report.entries)
        if (stuckBands.contains(e.band)) e,
    ];
    final slowing = [
      for (final e in report.entries)
        if (e.band == MovementBand.slowing) e,
    ];
    final money = report.deadValue + report.staleValue;
    final pricesMissing = stuck.where((e) => e.product.costPrice <= 0).length;
    final desk = ReportPage.onDesk(context);
    final asked = Text(
      'Not sold for more than',
      style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
    );
    final choices = [
      for (final e in _choices.entries)
        PosChoice(
          label: e.value,
          selected: _days == e.key,
          onTap: () => setState(() => _days = e.key),
        ),
    ];
    final advice =
        'In ${stuck.length == 1 ? '1 item' : '${stuck.length} items'}'
        '${report.problemShare >= 0.01 ? ', ${(report.problemShare * 100).round()}% of all your stock' : ''}. '
        'Sell them cheaper, put them in front, or give them back.'
        '${pricesMissing > 0 ? ' $pricesMissing of them have no buying price, so the real amount is higher.' : ''}';
    final listed = desk && report.transactionsCovered > 0 && stuck.isNotEmpty;
    return ReportPage(
      title: 'Stock not selling',
      showDays: false,
      onlyLoadedStock: true,
      maxWidth: desk ? ReportPage.widest : 860,
      actions: const [HideAmountsButton()],
      tools: desk
          ? ListTools(
              chips: [
                Center(child: asked),
                ...choices,
              ],
            )
          : null,
      side: [
        AnswerCard(
          label: 'Money stuck on the shelf',
          value: reportMoney(symbol, money),
          words: advice,
        ),
      ],
      table: listed
          ? (context, foot) =>
                _table(context, [...stuck, ...slowing], symbol, foot)
          : null,
      children: [
        if (!desk)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              asked,
              Wrap(spacing: 8, runSpacing: 8, children: choices),
            ],
          ),
        if (report.entries.isEmpty)
          const ReportCard(
            child: NothingHere(
              icon: Icons.inventory_2_rounded,
              text: 'There is no stock in the shop yet.',
            ),
          )
        else if (report.transactionsCovered == 0)
          const ReportCard(
            child: NothingHere(
              icon: Icons.hourglass_empty_rounded,
              text:
                  'Nothing was sold yet, so it is too early to say.\nThis '
                  'fills by itself as you make bills.',
            ),
          )
        else if (stuck.isEmpty)
          ReportCard(
            child: NothingHere(
              icon: Icons.thumb_up_alt_rounded,
              text:
                  'Well done. Everything in the shop was sold in the last '
                  '${_choices[_days]}.',
            ),
          )
        else ...[
          ReportCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Money stuck on the shelf',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSec(context),
                  ),
                ),
                Text(
                  reportMoney(symbol, money),
                  style: TextStyle(
                    fontFamily: AppTheme.displayFamily,
                    fontSize: 34,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  advice,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          ReportCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            child: Column(
              children: [
                for (final (i, e) in stuck.indexed) ...[
                  if (i > 0)
                    Divider(height: 1, color: AppTheme.dividerC(context)),
                  _Item(entry: e, symbol: symbol),
                ],
              ],
            ),
          ),
        ],
        if (slowing.isNotEmpty)
          ReportCard(
            title: 'Getting slow',
            hint: 'Not sold for some weeks. Watch these.',
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            child: Column(
              children: [
                for (final e in slowing.take(12))
                  _Item(entry: e, symbol: symbol),
              ],
            ),
          ),
      ],
    );
  }

  /// What is stuck, and under it what is getting slow.
  Widget _table(
    BuildContext context,
    List<DeadStockEntry> rows,
    String symbol,
    Widget? foot,
  ) {
    final canPrice = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.editProducts);
    final top = rows.fold(0.0, (m, e) => e.valueAtRest > m ? e.valueAtRest : m);
    // With big letters the words of the button would leave no room for the name.
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.2;
    return Records<DeadStockEntry>(
      records: rows,
      idOf: (e) => e.product.id,
      groupOf: (e) => e.band == MovementBand.slowing
          ? 'Getting slow. Not sold for some weeks. Watch these.'
          : 'Stuck. Not sold for more than ${_choices[_days]}',
      top: 4,
      foot: foot,
      onOpen: (e) => _Item.open(context, e.product),
      card: (_, e) => ReportCard(
        padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
        child: _Item(entry: e, symbol: symbol),
      ),
      columns: [
        RecordColumn(
          'Item',
          flex: 3,
          by: (e) => e.product.name.toLowerCase(),
          cell: (_, e) => NameCell(
            e.product.name,
            picture: ProductAvatar(look: ProductLook.of(e.product), size: 36),
            line: e.product.kindLabel,
          ),
        ),
        RecordColumn(
          'Last sold',
          width: 128,
          // Never sold stands for longer than any day.
          by: (e) => -(e.daysSinceLastSale ?? 99999),
          cell: (context, e) => _LastSold(e),
        ),
        RecordColumn(
          'Left',
          width: 74,
          end: true,
          from: 560,
          by: (e) => e.product.quantity,
          cell: (_, e) => FigureCell(
            '${e.product.quantity} ${e.product.baseUnit}',
            strong: false,
          ),
        ),
        RecordColumn(
          'You sell at',
          width: 88,
          end: true,
          from: 900,
          by: (e) => e.product.sellingPrice,
          cell: (_, e) => FigureCell(
            reportPrice(symbol, e.product.sellingPrice),
            strong: false,
          ),
        ),
        RecordColumn(
          'Money stuck',
          width: 100,
          end: true,
          by: (e) => e.valueAtRest,
          cell: (_, e) => FigureCell(reportMoney(symbol, e.valueAtRest)),
        ),
        RecordColumn(
          '',
          width: 90,
          from: 860,
          cell: (_, e) => ShareCell(top <= 0 ? 0 : e.valueAtRest / top),
        ),
        if (canPrice)
          RecordColumn(
            '',
            width: big ? 36 : 112,
            end: true,
            cell: (context, e) => big
                ? IconButton(
                    tooltip: 'Change price',
                    icon: const Icon(Icons.sell_rounded, size: 21),
                    color: AppTheme.primaryText(context),
                    onPressed: () => showPriceSheet(context, e.product),
                  )
                : TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => showPriceSheet(context, e.product),
                    child: const Text('Change price'),
                  ),
          ),
      ],
    );
  }
}

/// How long ago, and the day it was.
class _LastSold extends StatelessWidget {
  const _LastSold(this.entry);

  final DeadStockEntry entry;

  @override
  Widget build(BuildContext context) {
    final days = entry.daysSinceLastSale;
    final last = entry.lastSaleDate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextCell(
          days == null ? 'Never' : '${_Item.span(days)} ago',
          strong: true,
          color: entry.band == MovementBand.slowing
              ? null
              : AppTheme.warning(context),
        ),
        Text(
          days == null || last == null
              ? 'Here for ${_Item.span(DateTime.now().difference(entry.product.createdAt).inDays)}'
              : AppDates.day.format(last),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textTer(context)),
        ),
      ],
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.entry, required this.symbol});

  final DeadStockEntry entry;
  final String symbol;

  static String span(int days) => days >= 60
      ? '${(days / 30).round()} months'
      : days == 1
      ? '1 day'
      : '$days days';

  static void open(BuildContext context, ProductModel product) => openRecord(
    context,
    AppRoutes.productDetail,
    arguments: product,
    id: product.id,
  );

  @override
  Widget build(BuildContext context) {
    final p = entry.product;
    final canPrice = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.editProducts);
    final days = entry.daysSinceLastSale;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: () => open(context, p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ProductAvatar(look: ProductLook.of(p), size: 40),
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
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    days == null
                        ? 'Never sold, here for '
                              '${span(DateTime.now().difference(p.createdAt).inDays)}'
                        : 'Not sold for ${span(days)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: entry.band == MovementBand.slowing
                          ? AppTheme.textSec(context)
                          : AppTheme.warning(context),
                    ),
                  ),
                  Text(
                    '${p.quantity} ${p.baseUnit}, '
                    '${reportMoney(symbol, entry.valueAtRest)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            if (canPrice)
              MediaQuery.sizeOf(context).width < 380 ||
                      MediaQuery.textScalerOf(context).scale(1) > 1.2
                  ? IconButton(
                      tooltip: 'Change price',
                      icon: const Icon(Icons.sell_rounded, size: 21),
                      color: AppTheme.primaryText(context),
                      onPressed: () => showPriceSheet(context, p),
                    )
                  : TextButton(
                      onPressed: () => showPriceSheet(context, p),
                      child: const Text('Change price'),
                    ),
          ],
        ),
      ),
    );
  }
}
