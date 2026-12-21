import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animated_list_item.dart';
import '../../config/app_navigation.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  @override
  Widget build(BuildContext context) {
    final allProducts = context.watch<ProductProvider>().allProducts;
    final favoriteIds = context.watch<FavoritesProvider>().ids;
    final favorites = allProducts
        .where((p) => favoriteIds.contains(p.id))
        .toList();

    return AppScreenScaffold(
      icon: Icons.star_rounded,
      title: 'Favorites',
      iconColor: AppTheme.warningColor,
      isEmpty: favorites.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.star_outline_rounded,
        title: 'No Favorites Yet',
        subtitle: 'Star products for quick access. They will appear here.',
        // An empty state with no way forward is a dead end; browsing products
        // is the only thing that can populate this list.
        buttonText: 'Browse products',
        onButtonPressed: () =>
            Navigator.pushNamed(context, AppRoutes.productList),
      ),
      body: RefreshIndicator(
        color: AppTheme.primary(context),
        onRefresh: () async {
          final companyId = context.read<ProductProvider>().companyId;
          context.read<ProductProvider>().initialize(companyId: companyId);
        },
        child: ListView.builder(
          padding: EdgeInsets.all(Responsive.horizontalPadding(context)),
          itemCount: favorites.length,
          itemBuilder: (context, index) {
            final product = favorites[index];
            final card = _FavoriteProductCard(
              product: product,
              onUnfavorite: () {
                context.read<FavoritesProvider>().toggle(product.id);
              },
              onTap: () => context.pushAppRoute(
                AppRoutes.productDetail,
                extra: product,
              ),
            );
            // Cap entrance animations to the first items for long lists.
            return index < 15
                ? AnimatedListItem(index: index, child: card)
                : card;
          },
        ),
      ),
    );
  }
}

class _FavoriteProductCard extends StatelessWidget {
  final ProductModel product;
  final VoidCallback onUnfavorite;
  final VoidCallback onTap;

  const _FavoriteProductCard({
    required this.product,
    required this.onUnfavorite,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final stockColor = AppTheme.stockColorFor(
      context,
      product.quantity,
      threshold: product.lowStockThreshold,
    );
    final stockLabel = AppTheme.getStockLabel(
      product.quantity,
      threshold: product.lowStockThreshold,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassPanel(
        useContentVariant: true,
        borderRadius: 16,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          onTap: onTap,
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: stockColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.inventory_2_rounded, color: stockColor, size: 22),
          ),
          title: Text(
            product.name,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          subtitle: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: stockColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$stockLabel • ${product.formatQuantity(product.quantity)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: stockColor,
                  ),
                ),
              ),
            ],
          ),
          trailing: IconButton(
            icon: Icon(Icons.star_rounded, color: AppTheme.warning(context)),
            onPressed: onUnfavorite,
            tooltip: 'Remove from favorites',
          ),
        ),
      ),
    );
  }
}
