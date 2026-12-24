import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/price_history_model.dart';
import '../../models/product_model.dart';
import '../../providers/price_history_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/shimmer_loading.dart';
import 'widgets/report_kit.dart';

/// Which prices changed, newest first, for everything or for one item.
///
/// It used to open empty and wait for a product to be chosen, so nobody saw that
/// a supplier had quietly put up a price.
class PriceHistoryScreen extends StatefulWidget {
  const PriceHistoryScreen({super.key});

  @override
  State<PriceHistoryScreen> createState() => _PriceHistoryScreenState();
}

class _PriceHistoryScreenState extends State<PriceHistoryScreen> {
  ProductModel? _product;
  int _shown = 40;

  Future<void> _pick() async {
    final picked = await showProductPicker(
      context: context,
      products: context.read<ProductProvider>().analyticsProducts,
      selectedProductId: _product?.id,
    );
    if (picked != null && mounted) setState(() => _product = picked);
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final provider = context.watch<PriceHistoryProvider>();
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final symbol = Money.symbolOf(context);
    final product = _product;
    final rows = [
      for (final h in provider.history)
        if (product == null || h.productId == product.id) h,
    ];
    final groups = <String, List<PriceHistoryModel>>{};
    for (final h in rows.take(_shown)) {
      (groups[AppDates.of('EEEE, d MMM yyyy').format(h.timestamp)] ??= []).add(
        h,
      );
    }
    return ReportPage(
      title: 'Price changes',
      showDays: false,
      maxWidth: 760,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('price-pick'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  alignment: Alignment.centerLeft,
                ),
                onPressed: _pick,
                icon: const Icon(Icons.search_rounded, size: 20),
                label: Text(
                  product?.name ?? 'All items. Tap to choose one',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (product != null)
              IconButton(
                tooltip: 'Show all items',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() => _product = null),
              ),
          ],
        ),
        if (provider.errorMessage != null)
          ProviderErrorBanner(message: provider.errorMessage!),
        if (provider.isLoading)
          const ShimmerLoading(itemCount: 4)
        else if (rows.isEmpty)
          ReportCard(
            child: NothingHere(
              icon: Icons.sell_rounded,
              text: product == null
                  ? 'No price has changed yet.\nWhen you or a supplier changes '
                        'one, it is kept here.'
                  : 'The price of ${product.name} has not changed.',
            ),
          )
        else ...[
          for (final g in groups.entries)
            ReportCard(
              title: g.key,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Column(
                children: [
                  for (final h in g.value)
                    _Change(
                      change: h,
                      product: products[h.productId],
                      symbol: symbol,
                      onTap: product != null || products[h.productId] == null
                          ? null
                          : () => setState(
                              () => _product = products[h.productId],
                            ),
                    ),
                ],
              ),
            ),
          if (rows.length > _shown)
            TextButton(
              onPressed: () => setState(() => _shown += 60),
              child: Text('Show more (${rows.length - _shown} left)'),
            ),
        ],
      ],
    );
  }
}

class _Change extends StatelessWidget {
  const _Change({
    required this.change,
    required this.product,
    required this.symbol,
    this.onTap,
  });

  final PriceHistoryModel change;
  final ProductModel? product;
  final String symbol;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final h = change;
    final up = h.newValue > h.oldValue;
    final buying = h.field == 'costPrice';
    // Paying more is bad for the shop, earning more is good.
    final good = buying ? !up : up;
    final color = good ? AppTheme.success(context) : AppTheme.warning(context);
    final name = product?.name ?? h.productName;
    final percent = h.oldValue <= 0
        ? null
        : ((h.newValue - h.oldValue) / h.oldValue * 100).abs().round();
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            ProductAvatar(
              look: product == null
                  ? ProductLook.named(name)
                  : ProductLook.of(product!),
              size: 38,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? 'Removed item' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    [
                      buying ? 'You buy at' : 'You sell at',
                      if (h.changedByName.isNotEmpty) 'by ${h.changedByName}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                  most: 0.4,
                  h.oldValue <= 0
                      ? Money.short(symbol, h.newValue)
                      : '${Money.short(symbol, h.oldValue)} → '
                            '${Money.short(symbol, h.newValue)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (percent != null) ...[
                      Icon(
                        up
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        size: 14,
                        color: color,
                      ),
                      Text(
                        '$percent%',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ] else
                      Text(
                        'First price',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
