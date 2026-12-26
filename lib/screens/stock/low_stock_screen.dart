import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/desk.dart';
import '../../utils/shop_plan.dart';
import '../../utils/stock_rights.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/head_actions.dart';
import '../../widgets/no_products_yet.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../buying/put_on_list.dart';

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
      title: 'Low stock',
      isLoading: productProvider.isLoadingAnalytics,
      actions:
          lowStock.isEmpty || !pageIsOpen(context, AppRoutes.purchaseOrders)
          ? null
          : [
              HeadActions([
                HeadAction(
                  icon: Icons.shopping_cart_rounded,
                  word: 'To buy',
                  onTap: () =>
                      Navigator.pushNamed(context, AppRoutes.purchaseOrders),
                ),
              ]),
            ],
      body: NoProductsYet.isSo(context)
          ? const NoProductsYet(then: 'What runs low will stand here.')
          : lowStock.isEmpty
          ? const EmptyStateWidget(
              icon: Icons.check_circle_outline_rounded,
              title: 'There is enough of everything',
              subtitle: 'No product is below its low stock limit.',
            )
          : RefreshIndicator(
              color: AppTheme.primary(context),
              onRefresh: () => productProvider.loadAnalytics(),
              child: Records<ProductModel>(
                records: lowStock,
                idOf: (product) => product.id,
                opensFirst: true,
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
    mayTakeGoodsIn(context.watch<AuthProvider>().currentUser) &&
    pageIsOpen(context, AppRoutes.stockIn);

bool _canList(BuildContext context) =>
    BuyRights.of(context).write &&
    pageIsOpen(context, AppRoutes.purchaseOrders);

List<RecordColumn<ProductModel>> _columns(
  BuildContext context,
  List<ProductModel> lowStock,
) {
  final canAdd = _canAdd(context);
  final canList = _canList(context);
  // How fast each goes says which of them cannot wait.
  final plan = shopPlan(context);
  return [
    RecordColumn(
      'Product',
      flex: 3,
      by: (p) => p.name.toLowerCase(),
      cell: (context, p) => NameCell(
        p.name,
        picture: ProductAvatar.of(p, size: 40),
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
      by: (p) => -(plan[p.id]?.perDay ?? 0),
      cell: (_, p) => TextCell(switch (plan[p.id]) {
        final one? when one.sells => one.speed,
        final one? when one.tooEarly => 'Too early to say',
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
      by: (p) => plan[p.id]?.daysLeft,
      cell: (context, p) => FigureCell(switch (plan[p.id]) {
        final one? when one.daysLeft != null => one.lasts,
        _ => null,
      }, color: plan[p.id]?.color(context)),
    ),
    RecordColumn(
      '',
      width: canList
          ? 206
          : canAdd
          ? 162
          : 40,
      end: true,
      cell: (context, p) => Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (canList) _ToBuyButton(product: p),
          if (canAdd) _StockInButton(product: p, words: !canList),
        ],
      ),
    ),
  ];
}

const _small = TextStyle(
  fontFamily: AppTheme.fontFamily,
  fontSize: 14,
  fontWeight: FontWeight.w600,
);

/// Puts it on the list for whoever sells it. That is the next step for what runs
/// low, so it has the stronger button and the words.
class _ToBuyButton extends StatelessWidget {
  const _ToBuyButton({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      backgroundColor: AppTheme.primaryTint(context),
      foregroundColor: AppTheme.primaryText(context),
      textStyle: _small,
    ),
    icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
    label: const Text('Put on the list'),
    onPressed: () => putOnList(context, [product]),
  );
}

class _StockInButton extends StatelessWidget {
  const _StockInButton({required this.product, this.words = true});

  final ProductModel product;

  /// Without them in a table, where the other button has the room.
  final bool words;

  @override
  Widget build(BuildContext context) {
    void open() =>
        Navigator.pushNamed(context, AppRoutes.stockIn, arguments: product);
    if (!words) {
      return IconButton(
        tooltip: 'Goods came in',
        icon: const Icon(Icons.move_to_inbox_rounded, size: 20),
        onPressed: open,
      );
    }
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: _small,
      ),
      onPressed: open,
      icon: const Icon(Icons.add_rounded, size: 18),
      label: const Text('Goods came in'),
    );
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    final color = product.stockLevel.color(context);
    final canAdd = _canAdd(context);
    final canList = _canList(context);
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
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          StockMeter.of(product, height: 8),
          if (canList || canAdd)
            Wrap(
              spacing: 8,
              children: [
                if (canList) _ToBuyButton(product: product),
                if (canAdd) _StockInButton(product: product),
              ],
            ),
        ],
      ),
    );
  }
}
