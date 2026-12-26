import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import 'product_actions.dart';
import 'product_page_view.dart';

/// One product on a page of its own.
class ProductDetailScreen extends StatelessWidget {
  const ProductDetailScreen({super.key, required this.product});

  /// As it was when the page was opened. What is shown follows the live copy.
  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final live = products.productById(product.id);
    // Only when the whole catalogue is here can a product be called missing.
    // Before that it may simply be further down than what has loaded.
    if (live == null &&
        product.id.isNotEmpty &&
        products.isFullCatalogLoaded &&
        !products.isLoading) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Product')),
        body: NotFoundState(
          title: 'Product not found',
          message: 'Someone may have deleted it.',
          icon: Icons.inventory_2_outlined,
          onGoBack: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    final shown = live ?? product;
    final rights = ProductRights.watch(context);
    return PageScaffold(
      maxWidth: PageWidths.form,
      appBar: AppBar(
        // Beside four buttons a small phone had room for "Prod…", and the name of
        // the product stands right below.
        title: Responsive.isMobile(context) ? null : const Text('Product'),
        actions: [
          ...productPageButtons(
            context,
            shown,
            rights,
            onDeleted: () {
              if (context.mounted) Navigator.of(context).maybePop();
            },
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: RefreshIndicator(
          color: AppTheme.primary(context),
          onRefresh: () => context.read<ProductProvider>().refreshProductsByIds(
            [product.id],
          ),
          child: ProductPageView(product: shown),
        ),
      ),
    );
  }
}
