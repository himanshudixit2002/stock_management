import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/dead_stock_service.dart';
import '../../utils/currency.dart';
import '../../utils/product_look.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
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
    return ReportPage(
      title: 'Stock not selling',
      showDays: false,
      onlyLoadedStock: true,
      actions: const [HideAmountsButton()],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              'Not sold for more than',
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textSec(context),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in _choices.entries)
                  PosChoice(
                    label: e.value,
                    selected: _days == e.key,
                    onTap: () => setState(() => _days = e.key),
                  ),
              ],
            ),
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
                  'In ${stuck.length == 1 ? '1 item' : '${stuck.length} items'}'
                  '${report.problemShare >= 0.01 ? ', ${(report.problemShare * 100).round()}% of all your stock' : ''}. '
                  'Sell them cheaper, put them in front, or give them back.'
                  '${pricesMissing > 0 ? ' $pricesMissing of them have no buying price, so the real amount is higher.' : ''}',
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
}

class _Item extends StatelessWidget {
  const _Item({required this.entry, required this.symbol});

  final DeadStockEntry entry;
  final String symbol;

  static String _long(int days) => days >= 60
      ? 'for ${(days / 30).round()} months'
      : days == 1
      ? 'for 1 day'
      : 'for $days days';

  @override
  Widget build(BuildContext context) {
    final p = entry.product;
    final canPrice = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.editProducts);
    final days = entry.daysSinceLastSale;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: () =>
          Navigator.pushNamed(context, AppRoutes.productDetail, arguments: p),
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
                        ? 'Never sold, here '
                              '${_long(DateTime.now().difference(p.createdAt).inDays)}'
                        : 'Not sold ${_long(days)}',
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
