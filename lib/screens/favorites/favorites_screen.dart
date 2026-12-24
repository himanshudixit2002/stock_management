import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../config/app_navigation.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final favoriteIds = context.watch<FavoritesProvider>().ids;
    final favorites = products.allProducts
        .where((p) => favoriteIds.contains(p.id))
        .toList();
    final side = Responsive.sideInPage(context, 860);

    return AppScreenScaffold(
      icon: Icons.favorite_rounded,
      title: 'Favorites',
      iconColor: AppTheme.dangerColor,
      // There are hearts, only the products are not here yet: "No favorites
      // yet" flashed up on every pull, and when the page was the first one.
      isLoading:
          favorites.isEmpty &&
          favoriteIds.isNotEmpty &&
          (products.isLoading || products.isLoadingAnalytics),
      isEmpty: favorites.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.favorite_rounded,
        title: 'No favorites yet',
        subtitle: 'Tap the heart on a product, and you find it here.',
        // An empty state with no way forward is a dead end; browsing products
        // is the only thing that can populate this list.
        buttonText: 'See products',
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
          padding: EdgeInsets.fromLTRB(side, 12, side, 24),
          itemCount: favorites.length,
          itemBuilder: (context, index) {
            final product = favorites[index];
            final card = _FavoriteProductCard(
              product: product,
              onUnfavorite: () {
                context.read<FavoritesProvider>().toggle(product.id);
              },
              onTap: () =>
                  context.pushAppRoute(AppRoutes.productDetail, extra: product),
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
    final level = product.stockLevel;
    final left = product.availableQuantity;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RecordCard(
        leading: ProductAvatar.of(product, size: 50),
        title: product.name,
        subtitle: product.categoryName,
        badges: [
          StatusBadge(
            left <= 0
                ? level.label
                : '${level.label}, ${product.formatQuantity(left)}',
            color: level.color(context),
          ),
        ],
        trailing: IconButton(
          // The same heart as on the page of the product.
          icon: Icon(Icons.favorite_rounded, color: AppTheme.danger(context)),
          onPressed: onUnfavorite,
          tooltip: 'Remove from favorites',
        ),
        onTap: onTap,
      ),
    );
  }
}
