import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/feature_visibility.dart';
import '../config/permissions.dart';
import '../providers/connectivity_provider.dart';
import '../providers/product_provider.dart';
import '../screens/products/widgets/add_products_ways.dart';
import 'empty_state_widget.dart';

/// What a page about goods says in a shop that has none.
///
/// "All stocked up!" stood there, and "What you have will last until the supplier
/// can come": praise for an empty shelf.
class NoProductsYet extends StatelessWidget {
  const NoProductsYet({super.key, required this.then});

  /// What stands on this page once there are some.
  final String then;

  /// Whether the shop is known to have no product. A list that did not load, or
  /// not all of it, is no empty shop.
  static bool isSo(BuildContext context) =>
      context.select<ProductProvider, bool>(
        (p) =>
            !p.isLoading &&
            p.totalProducts == 0 &&
            !p.hasMoreProducts &&
            p.errorMessage == null,
      ) &&
      !(Provider.of<ConnectivityProvider?>(context)?.isOffline ?? false);

  @override
  Widget build(BuildContext context) {
    final mayAdd = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.addProducts);
    return EmptyStateWidget(
      icon: Icons.inventory_2_rounded,
      title: 'No products yet',
      subtitle: then,
      buttonText: mayAdd ? 'Add products' : null,
      onButtonPressed: mayAdd ? () => showAddProductsSheet(context) : null,
    );
  }
}
