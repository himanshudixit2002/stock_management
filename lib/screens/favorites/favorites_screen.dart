import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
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
    final side = Responsive.horizontalPadding(context);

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
        child: Desk.of(context)
            ? _table(favorites)
            : ListView.builder(
                padding: EdgeInsets.fromLTRB(side, 12, side, 24),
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

extension on _FavoritesScreenState {
  Widget _table(List<ProductModel> favorites) {
    final prices = context.watch<SettingsProvider>().pricingEnabled;
    final symbol = Money.symbolOf(context);
    void open(ProductModel p) =>
        openRecord(context, AppRoutes.productDetail, arguments: p, id: p.id);
    void take(ProductModel p) => context.read<FavoritesProvider>().toggle(p.id);
    return Records<ProductModel>(
      top: 4,
      records: favorites,
      idOf: (p) => p.id,
      opensFirst: true,
      onOpen: open,
      columns: [
        RecordColumn(
          'Product',
          flex: 3,
          by: (p) => p.name.toLowerCase(),
          cell: (context, p) => NameCell(
            p.name,
            picture: ProductAvatar.of(p, size: 40),
            line: Records.roomFor(context, 760) ? null : p.categoryName,
          ),
        ),
        RecordColumn(
          'Category',
          from: 760,
          by: (p) => p.categoryName.isEmpty ? null : p.categoryName,
          cell: (_, p) => TextCell(p.categoryName),
        ),
        RecordColumn(
          'State',
          width: 104,
          by: (p) => p.stockLevel.index,
          cell: (context, p) => StatusBadge(
            p.stockLevel.label,
            color: p.stockLevel.color(context),
          ),
        ),
        RecordColumn(
          'Left',
          width: 110,
          end: true,
          by: (p) => p.availableQuantity,
          cell: (_, p) => FigureCell(
            p.availableQuantity <= 0
                ? '0'
                : p.formatQuantity(p.availableQuantity),
          ),
        ),
        if (prices)
          RecordColumn(
            'You sell at',
            width: 104,
            end: true,
            from: 640,
            by: (p) => p.sellingPrice,
            cell: (_, p) => FigureCell(
              p.hasPrice ? Money.short(symbol, p.sellingPrice) : null,
              strong: false,
            ),
          ),
        RecordColumn(
          '',
          width: 40,
          cell: (context, p) => IconButton(
            icon: Icon(
              Icons.favorite_rounded,
              size: 20,
              color: AppTheme.danger(context),
            ),
            onPressed: () => take(p),
            tooltip: 'Remove from favorites',
          ),
        ),
      ],
      card: (_, p) => _FavoriteProductCard(
        product: p,
        onUnfavorite: () => take(p),
        onTap: () => open(p),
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
        leading: ProductAvatar.of(product, size: 56),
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
