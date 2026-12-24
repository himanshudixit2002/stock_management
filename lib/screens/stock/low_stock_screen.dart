import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';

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
              child: RecordList(
                count: lowStock.length,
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
                card: (_, i) => _LowStockCard(product: lowStock[i]),
              ),
            ),
    );
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    final color = product.stockLevel.color(context);
    final canAdd =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.stockIn,
        ) ??
        false;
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
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.productDetail,
        arguments: product,
      ),
      footer: Row(
        children: [
          Expanded(child: StockMeter.of(product, height: 8)),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Share on WhatsApp',
            icon: const Icon(Icons.chat_rounded, size: 18),
            onPressed: () =>
                shareLowStockNudgeOnWhatsApp(context, products: [product]),
          ),
          if (canAdd)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: () => Navigator.pushNamed(
                context,
                AppRoutes.stockIn,
                arguments: product,
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Stock In'),
            ),
        ],
      ),
    );
  }
}
