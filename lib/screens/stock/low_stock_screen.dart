import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/desk.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../inventory/stock_forecast_screen.dart' show StockLasts;

class LowStockScreen extends StatelessWidget {
  const LowStockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final analyticsProducts = productProvider.analyticsProducts;
    final lowStock = analyticsProducts.where((p) => p.needsReorder).toList()
      ..sort((a, b) {
        final aRatio = a.lowStockThreshold > 0
            ? a.quantity / a.lowStockThreshold
            : 0.0;
        final bRatio = b.lowStockThreshold > 0
            ? b.quantity / b.lowStockThreshold
            : 0.0;
        return aRatio.compareTo(bRatio);
      });

    final outOfStock = lowStock.where((p) => p.isOutOfStock).length;
    final low = lowStock.length - outOfStock;

    return AppScreenScaffold(
      icon: Icons.warning_amber_rounded,
      iconColor: AppTheme.warning(context),
      title: 'Low Stock',
      isLoading: productProvider.isLoadingAnalytics,
      actions: lowStock.isEmpty
          ? null
          : [
              IconButton(
                icon: const Icon(Icons.chat_rounded),
                tooltip: 'Share on WhatsApp',
                onPressed: () =>
                    shareLowStockNudgeOnWhatsApp(context, products: lowStock),
              ),
            ],
      body: lowStock.isEmpty
          ? const EmptyStateWidget(
              icon: Icons.check_circle_outline_rounded,
              title: 'All Stocked Up!',
              subtitle: 'All products are above their low stock limit.',
            )
          : RefreshIndicator(
              color: AppTheme.primary(context),
              onRefresh: () => productProvider.loadAnalytics(),
              child: Records<ProductModel>(
                records: lowStock,
                idOf: (product) => product.id,
                onOpen: (product) => _open(context, product),
                columns: Desk.of(context)
                    ? _columns(context, lowStock)
                    : const [],
                bottom: 32,
                head: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    [
                      if (outOfStock > 0) '$outOfStock finished',
                      if (low > 0) '$low running low',
                    ].join(', '),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                card: (_, product) => _LowStockCard(product: product),
              ),
            ),
    );
  }
}

void _open(BuildContext context, ProductModel product) => openRecord(
  context,
  AppRoutes.productDetail,
  arguments: product,
  id: product.id,
);

bool _canAdd(BuildContext context) =>
    context.watch<AuthProvider>().currentUser?.hasPermission(
      AppPermissions.stockIn,
    ) ??
    false;

List<RecordColumn<ProductModel>> _columns(
  BuildContext context,
  List<ProductModel> lowStock,
) {
  final canAdd = _canAdd(context);
  // How fast each goes says which of them cannot wait.
  final lasts = {
    for (final one in StockLasts.of(
      lowStock,
      context.watch<StockProvider>().allTransactions,
      now: DateTime.now(),
    ))
      one.product.id: one,
  };
  return [
    RecordColumn(
      'Product',
      flex: 3,
      by: (p) => p.name.toLowerCase(),
      cell: (context, p) => NameCell(
        p.name,
        picture: ProductAvatar.of(p, size: 36),
        line: [
          // Without it a red line that says "48 pcs left" makes no sense.
          if (p.heldQuantity > 0)
            '${p.formatQuantity(p.heldQuantity)} kept aside',
          if (!Records.roomFor(context, 1000)) p.preferredVendorName,
        ].where((w) => w.isNotEmpty).join(', '),
      ),
    ),
    RecordColumn(
      'Supplier',
      from: 1000,
      by: (p) => p.preferredVendorName.isEmpty
          ? null
          : p.preferredVendorName.toLowerCase(),
      cell: (_, p) => TextCell(p.preferredVendorName),
    ),
    RecordColumn(
      'Category',
      from: 1400,
      by: (p) => p.categoryName.isEmpty ? null : p.categoryName.toLowerCase(),
      cell: (_, p) => TextCell(p.categoryName),
    ),
    RecordColumn(
      'How low',
      width: 100,
      from: 700,
      by: (p) =>
          p.lowStockThreshold <= 0 ? 0.0 : p.quantity / p.lowStockThreshold,
      cell: (_, p) => StockMeter.of(p, height: 8),
    ),
    RecordColumn(
      'Sells',
      width: 122,
      from: 800,
      by: (p) => -(lasts[p.id]?.perDay ?? 0),
      cell: (_, p) => TextCell(switch (lasts[p.id]) {
        final one? when one.perDay > 0 => one.speed,
        _ => 'Not selling now',
      }),
    ),
    RecordColumn(
      'Left',
      width: 90,
      end: true,
      by: (p) => p.quantity,
      cell: (context, p) => FigureCell(
        p.formatQuantity(p.quantity),
        color: p.stockLevel.color(context),
      ),
    ),
    RecordColumn(
      'Limit',
      width: 56,
      end: true,
      by: (p) => p.lowStockThreshold,
      cell: (_, p) => FigureCell('${p.lowStockThreshold}', strong: false),
    ),
    RecordColumn(
      'Lasts',
      width: 80,
      end: true,
      from: 900,
      by: (p) => lasts[p.id]?.days,
      cell: (context, p) => FigureCell(switch (lasts[p.id]) {
        final one? when one.days != null => one.lasts,
        _ => null,
      }, color: lasts[p.id]?.color(context)),
    ),
    RecordColumn(
      '',
      width: canAdd ? 166 : 40,
      end: true,
      cell: (context, p) => Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _ShareButton(product: p),
          if (canAdd) ...[const SizedBox(width: 2), _StockInButton(product: p)],
        ],
      ),
    ),
  ];
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Share on WhatsApp',
    icon: const Icon(Icons.chat_rounded, size: 18),
    onPressed: () => shareLowStockNudgeOnWhatsApp(context, products: [product]),
  );
}

class _StockInButton extends StatelessWidget {
  const _StockInButton({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    onPressed: () =>
        Navigator.pushNamed(context, AppRoutes.stockIn, arguments: product),
    icon: const Icon(Icons.add_rounded, size: 18),
    label: const Text('Stock In'),
  );
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    final color = product.stockLevel.color(context);
    final canAdd = _canAdd(context);
    return RecordCard(
      leading: ProductAvatar.of(product),
      title: product.name,
      // Without it a red card that says "48 pcs left" makes no sense.
      subtitle: product.heldQuantity > 0
          ? '${product.formatQuantity(product.heldQuantity)} kept aside'
          : null,
      amount: product.formatQuantity(product.quantity),
      amountColor: color,
      note: 'left, limit ${product.lowStockThreshold}',
      noteColor: color,
      onTap: () => _open(context, product),
      footer: Row(
        children: [
          Expanded(child: StockMeter.of(product, height: 8)),
          const SizedBox(width: 4),
          _ShareButton(product: product),
          if (canAdd) _StockInButton(product: product),
        ],
      ),
    );
  }
}
