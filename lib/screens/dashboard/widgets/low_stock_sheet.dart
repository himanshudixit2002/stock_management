import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/product_look.dart';
import '../../../utils/responsive.dart';
import '../../../utils/stock_places.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/show_sheet.dart';
import 'dashboard_panel.dart';

/// What is finished and what is running low, over the page one is on.
///
/// Without [onOpen] the products are only read.
void showLowStock(BuildContext context, {ValueChanged<ProductModel>? onOpen}) {
  final goods = [...context.read<ProductProvider>().lowStockProducts]
    ..sort((a, b) => a.availableQuantity.compareTo(b.availableQuantity));
  showSheet<void>(
    context: context,
    constraints: Responsive.sheetConstraints(context),
    isScrollControlled: true,
    backgroundColor: AppTheme.surface(context),
    builder: (sheet) => SheetPages(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scroll) => LowStockList(
        goods: goods,
        scroll: scroll,
        onOpen: onOpen == null
            ? null
            : (product) {
                Navigator.pop(sheet);
                onOpen(product);
              },
      ),
    ),
  );
}

/// The inside of that sheet.
class LowStockList extends StatelessWidget {
  const LowStockList({
    super.key,
    required this.goods,
    this.scroll,
    this.onOpen,
  });

  /// What there is least of comes first.
  final List<ProductModel> goods;
  final ScrollController? scroll;
  final ValueChanged<ProductModel>? onOpen;

  @override
  Widget build(BuildContext context) {
    final finished = goods.where((p) => p.isOutOfStock).length;
    final low = goods.length - finished;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(child: const SheetHandle(width: 40)),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text(
                  'Low stock',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              if (goods.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  [
                    if (finished > 0) '$finished finished',
                    if (low > 0) '$low running low',
                  ].join(', '),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: goods.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'All Stocked Up',
                  subtitle: 'There is enough of everything.',
                )
              : ListView.separated(
                  controller: scroll,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    6,
                    20,
                    24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: goods.length,
                  separatorBuilder: (_, _) => DashboardRow.line,
                  itemBuilder: (context, i) => row(
                    context,
                    goods[i],
                    onTap: onOpen == null ? null : () => onOpen!(goods[i]),
                  ),
                ),
        ),
      ],
    );
  }

  /// One of them, here and in the panel beside the shelves.
  static Widget row(
    BuildContext context,
    ProductModel product, {
    VoidCallback? onTap,
  }) => DashboardRow(
    look: ProductLook.of(product),
    name: product.name,
    facts: [
      product.kindLabel,
      ...product.locations.map(placeWords),
      // Without it a red "48 pcs" makes no sense.
      if (product.heldQuantity > 0)
        '${product.formatQuantity(product.heldQuantity)} kept aside',
    ],
    figure: product.formatQuantity(product.quantity),
    color: product.stockLevel.color(context),
    words: product.isOutOfStock ? 'finished' : 'running low',
    onTap: onTap,
  );
}
