import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/whatsapp_share.dart';
import 'widgets/price_sheet.dart';
import 'widgets/quick_stock_sheet.dart';

/// Things that can be done to one product, from a row, the table or its page.
enum ProductAction {
  stock,
  price,
  edit,
  copy,
  favourite,
  label,
  share,
  select,
  delete,
}

/// What the signed-in person may do with products.
///
/// Edit, copy and delete are three different rights. The page used to show all
/// three to anybody who had one of them.
class ProductRights {
  const ProductRights({
    required this.add,
    required this.edit,
    required this.delete,
    required this.stock,
    required this.prices,
    required this.costs,
    required this.labels,
    required this.bulk,
  });

  factory ProductRights.watch(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final settings = context.watch<SettingsProvider>();
    bool can(String key) => user?.hasPermission(key) ?? false;
    return ProductRights(
      add: can(AppPermissions.addProducts),
      edit: can(AppPermissions.editProducts),
      delete: can(AppPermissions.deleteProducts),
      stock: QuickStockMode.allowed(context).isNotEmpty,
      prices: settings.pricingEnabled,
      costs: settings.pricingEnabled && (user?.seesCosts ?? false),
      labels: FeatureVisibility.watch(context).allowsId('labelPrint'),
      bulk:
          can(AppPermissions.bulkEdit) &&
          pageIsOpen(context, AppRoutes.bulkEdit),
    );
  }

  final bool add;
  final bool edit;
  final bool delete;
  final bool stock;

  /// The shop keeps prices at all.
  final bool prices;

  /// Sees what was paid and what is earned. Everybody who may look at products
  /// used to, so a helper at the counter knew the margin on every item.
  final bool costs;
  final bool labels;
  final bool bulk;

  bool get canPick => edit || bulk || stock || labels;

  /// The actions for a menu, in order. [picking] offers to start a selection.
  List<ProductAction> menu({bool picking = false}) => [
    if (stock) ProductAction.stock,
    if (edit && prices) ProductAction.price,
    if (edit) ProductAction.edit,
    if (add) ProductAction.copy,
    ProductAction.favourite,
    if (labels) ProductAction.label,
    if (prices) ProductAction.share,
    if (picking && canPick) ProductAction.select,
    if (delete) ProductAction.delete,
  ];
}

(IconData, String) _face(ProductAction action, {required bool favourite}) =>
    switch (action) {
      ProductAction.stock => (Icons.add_box_rounded, 'Change stock'),
      ProductAction.price => (Icons.sell_rounded, 'Change price'),
      ProductAction.edit => (Icons.edit_rounded, 'Edit'),
      ProductAction.copy => (Icons.content_copy_rounded, 'Make a copy'),
      ProductAction.favourite =>
        favourite
            ? (Icons.favorite_rounded, 'Remove from favourites')
            : (Icons.favorite_border_rounded, 'Add to favourites'),
      ProductAction.label => (Icons.local_offer_rounded, 'Print label'),
      ProductAction.share => (Icons.share_rounded, 'Share price'),
      ProductAction.select => (Icons.check_box_rounded, 'Pick many'),
      ProductAction.delete => (Icons.delete_outline_rounded, 'Delete'),
    };

/// Menu lines for [actions], for a [PopupMenuButton] or [showMenu].
List<PopupMenuEntry<ProductAction>> productMenuItems(
  BuildContext context,
  ProductModel product,
  List<ProductAction> actions,
) {
  final favourite = context.read<FavoritesProvider>().isFavorite(product.id);
  return [
    for (final action in actions) ...[
      if (action == ProductAction.delete && actions.length > 1)
        const PopupMenuDivider(),
      PopupMenuItem(
        value: action,
        child: Builder(
          builder: (context) {
            final (icon, label) = _face(action, favourite: favourite);
            final danger = action == ProductAction.delete;
            final color = danger
                ? AppTheme.danger(context)
                : AppTheme.textPri(context);
            return Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: danger ? color : AppTheme.textSec(context),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(label, style: TextStyle(color: color)),
                ),
              ],
            );
          },
        ),
      ),
    ],
  ];
}

/// Opens the menu at [position] on the screen and does what was picked.
Future<void> showProductMenu(
  BuildContext context,
  ProductModel product,
  Offset position,
  List<ProductAction> actions, {
  VoidCallback? onSelect,
}) async {
  final overlay =
      Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  if (overlay == null || actions.isEmpty) return;
  final chosen = await showMenu<ProductAction>(
    context: context,
    position: RelativeRect.fromRect(
      overlay.globalToLocal(position) & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: productMenuItems(context, product, actions),
  );
  if (chosen == null || !context.mounted) return;
  await doProductAction(context, product, chosen, onSelect: onSelect);
}

Future<void> doProductAction(
  BuildContext context,
  ProductModel product,
  ProductAction action, {
  VoidCallback? onSelect,
  VoidCallback? onDeleted,
}) async {
  switch (action) {
    case ProductAction.stock:
      await showQuickStock(context, product);
    case ProductAction.price:
      await showPriceSheet(context, product);
    case ProductAction.edit:
      await context.pushAppRoute(AppRoutes.editProduct, extra: product);
    case ProductAction.copy:
      await context.pushAppRoute(
        AppRoutes.addProduct,
        extra: copyOfProduct(product),
      );
    case ProductAction.favourite:
      context.read<FavoritesProvider>().toggle(product.id);
    case ProductAction.label:
      await context.pushAppRoute(AppRoutes.labelPrint, extra: product);
    case ProductAction.share:
      await sharePrices(context, [product]);
    case ProductAction.select:
      onSelect?.call();
    case ProductAction.delete:
      final deleted = await confirmDeleteProduct(context, product);
      if (deleted) onDeleted?.call();
  }
}

/// A new product like [product]: same kind of thing, none in stock yet, and no
/// barcode, because two products must not share one.
ProductModel copyOfProduct(ProductModel product) => product.copyWith(
  id: '',
  name: '${product.name} (copy)',
  quantity: 0,
  heldQuantity: 0,
  locationQuantities: {},
  heldLocationQuantities: {},
  barcode: '',
);

/// Deletes, with a way back. Asks first only when there is something in the shop
/// still. True when the product is gone.
Future<bool> confirmDeleteProduct(
  BuildContext context,
  ProductModel product,
) async {
  if (product.quantity > 0) {
    final kept = product.heldQuantity > 0
        ? ' ${product.formatQuantity(product.heldQuantity)} of it is kept aside.'
        : '';
    final yes = await showConfirmDialog(
      context,
      title: 'Delete ${product.name}?',
      message:
          'You still have ${product.formatQuantity(product.quantity)}.$kept '
          'Old bills and stock history stay.',
    );
    if (!yes || !context.mounted) return false;
  }
  final products = context.read<ProductProvider>();
  final user = context.read<AuthProvider>().currentUser;
  final uid = user?.uid ?? '';
  final name = user?.name ?? '';
  final deleted = await products.deleteProduct(
    product.id,
    userId: uid,
    userName: name,
  );
  if (!context.mounted) return deleted;
  if (deleted) {
    // The page of the product closes, and its context with it.
    final list = Navigator.of(context).context;
    showUndoSnackBar(context, '${product.name} deleted', () async {
      final back = await products.undoDelete(userId: uid, userName: name);
      if (!list.mounted) return;
      back
          ? showSuccessSnackBar(list, '${product.name} is back')
          : showErrorSnackBar(
              list,
              products.errorMessage ?? 'Could not bring it back.',
            );
    });
  } else {
    // This used to close without a word, as if it had worked.
    showErrorSnackBar(
      context,
      products.errorMessage ?? 'Could not delete. Try again.',
    );
  }
  return deleted;
}

/// Names and prices as a message, for WhatsApp or anything else.
String priceListText(
  List<ProductModel> products, {
  required String shop,
  required String symbol,
}) {
  final lines = [
    for (final p in products)
      p.hasPrice
          ? '• ${p.name} - ${Money.short(symbol, p.sellingPrice)}'
                '${p.mrp > p.sellingPrice ? ' (MRP ${Money.short(symbol, p.mrp)})' : ''}'
          : '• ${p.name}',
  ];
  return [
    if (shop.isNotEmpty) '*$shop*',
    if (products.length > 1) 'Price list',
    '',
    ...lines,
  ].join('\n').trim();
}

Future<void> sharePrices(
  BuildContext context,
  List<ProductModel> products,
) async {
  final settings = context.read<SettingsProvider>();
  final text = priceListText(
    products,
    shop: settings.company?.displayName ?? '',
    symbol: Money.symbolOf(context, listen: false),
  );
  final shared = await WhatsAppShare.shareText(phone: '', message: text);
  if (!shared && context.mounted) {
    showErrorSnackBar(context, 'Could not open sharing');
  }
}
