import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/routes.dart';
import '../config/feature_visibility.dart';
import '../models/product_model.dart';
import '../providers/product_provider.dart';
import '../services/database_service.dart';
import '../widgets/desk/desk_nav.dart';

/// Where a notification goes when it is tapped.
///
/// Alerts carry `entityType` plus an optional `entityId`; this turns that pair
/// into a route. Summary alerts ("9 products are running low") carry only a
/// list entityType, which is why an empty id is a normal case rather than an
/// error.
class NotificationRouting {
  const NotificationRouting._();

  /// Encodes the pair the way tray payloads carry it.
  static String encodePayload(String entityType, String entityId) =>
      '$entityType|$entityId';

  /// Splits a tray payload back into its pair. Anything malformed decodes to
  /// the notification list, which is always a safe place to land.
  static (String entityType, String entityId) decodePayload(String payload) {
    final i = payload.indexOf('|');
    if (i < 0) return (payload, '');
    return (payload.substring(0, i), payload.substring(i + 1));
  }

  /// True when tapping this alert leads somewhere. Used to decide whether the
  /// row should look tappable at all.
  static bool isActionable(String entityType) =>
      _listRoute(entityType) != null ||
      _idRoute(entityType) != null ||
      entityType == 'product';

  /// Detail routes that take a bare entity id as their argument.
  static String? _idRoute(String entityType) => switch (entityType) {
    'invoice' => AppRoutes.invoiceDetail,
    'purchase_order' => AppRoutes.purchaseOrderDetail,
    'sales_order' => AppRoutes.salesOrderDetail,
    'person' => AppRoutes.staffPermissions,
    _ => null,
  };

  /// Routes that need no argument, keyed by entityType.
  static String? _listRoute(String entityType) => switch (entityType) {
    'low_stock_list' => AppRoutes.lowStock,
    'expiry_list' => AppRoutes.expiryAlerts,
    // "7 bills are late" opened all bills of the shop.
    'invoice_list' => AppRoutes.aging,
    'purchase_order_list' => AppRoutes.purchaseOrders,
    'batch' => AppRoutes.expiryAlerts,
    'notification_list' => AppRoutes.notifications,
    'close_day' => AppRoutes.closeDay,
    _ => null,
  };

  /// Navigates to whatever [entityType]/[entityId] points at.
  ///
  /// Product alerts need the full [ProductModel] because the detail route takes
  /// an object, not an id. It is looked up in the already-loaded catalog first
  /// and fetched only if that misses; if it has since been deleted, the low
  /// stock list is a more useful landing place than an error.
  static Future<void> open(
    BuildContext context, {
    required String entityType,
    required String entityId,
  }) async {
    // The button of the widget: to the counter, where the shop has one.
    if (entityType == 'new_bill') {
      return _go(
        context,
        FeatureVisibility.read(context).allowsId('fastPos')
            ? AppRoutes.fastPos
            : AppRoutes.createInvoice,
      );
    }
    if (entityType == 'close_day') return _go(context, AppRoutes.closeDay);

    final idRoute = _idRoute(entityType);
    if (idRoute != null && entityId.isNotEmpty) {
      Navigator.pushNamed(context, idRoute, arguments: entityId);
      return;
    }

    if (entityType == 'product' && entityId.isNotEmpty) {
      final product = await _resolveProduct(context, entityId);
      if (!context.mounted) return;
      if (product == null) {
        Navigator.pushNamed(context, AppRoutes.lowStock);
        return;
      }
      Navigator.pushNamed(context, AppRoutes.productDetail, arguments: product);
      return;
    }

    final listRoute = _listRoute(entityType);
    if (listRoute != null) {
      Navigator.pushNamed(context, listRoute);
    }
  }

  /// Goes to a page somebody works on, the way the menu does: not a second time when
  /// it is open already, and what is half typed on another page is asked about first.
  ///
  /// A second counter over the first had a list of its own of the bills that were put
  /// aside, and the lower one wrote the old list over it.
  static Future<void> _go(BuildContext context, String route) async {
    final nav = DeskNav.instance;
    if (nav.observer.navigator == null) {
      await Navigator.pushNamed(context, route);
      return;
    }
    // The first one only closes a question or a list that lies over the page.
    if (nav.cover != null) await nav.go(route: route);
    await nav.go(route: route);
  }

  static Future<ProductModel?> _resolveProduct(
    BuildContext context,
    String id,
  ) async {
    final loaded = context.read<ProductProvider>().allProducts;
    for (final p in loaded) {
      if (p.id == id) return p;
    }
    try {
      return await DatabaseService().getProduct(id);
    } catch (_) {
      return null;
    }
  }
}
