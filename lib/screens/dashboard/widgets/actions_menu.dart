import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/brand/toy_block.dart';

/// What one can do about the stock, from the page that shows it. Each is there
/// for whoever may open its page.
class StockActionsMenu extends StatelessWidget {
  const StockActionsMenu({super.key});

  static const _all = [
    (
      permission: AppPermissions.stockIn,
      route: AppRoutes.goodsIn,
      icon: Icons.local_shipping_rounded,
      color: AppTheme.successColor,
      label: 'Goods came in',
    ),
    (
      permission: AppPermissions.stockOut,
      route: AppRoutes.stockOut,
      icon: Icons.remove_circle_rounded,
      color: AppTheme.primaryColor,
      label: 'Goods went out',
    ),
    (
      permission: AppPermissions.transfer,
      route: AppRoutes.stockTransfer,
      icon: Icons.outbox_rounded,
      color: AppTheme.indigoColor,
      label: 'Send to another place',
    ),
    (
      permission: AppPermissions.damage,
      route: AppRoutes.damageReport,
      icon: Icons.broken_image_rounded,
      color: AppTheme.dangerColor,
      label: 'Damage',
    ),
    (
      permission: AppPermissions.addProducts,
      route: AppRoutes.addProduct,
      icon: Icons.inventory_2_rounded,
      color: AppTheme.accentColor,
      label: 'Add a product',
    ),
    (
      permission: AppPermissions.importData,
      route: AppRoutes.excelImport,
      icon: Icons.file_upload_rounded,
      color: AppTheme.infoColor,
      label: 'Bring your list',
    ),
    (
      permission: AppPermissions.exportData,
      route: AppRoutes.excelExport,
      icon: Icons.file_download_rounded,
      color: AppTheme.infoColor,
      label: 'Take your list out',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final may = context.select<AuthProvider, Set<String>>(
      (auth) => {
        for (final action in _all)
          if (auth.currentUser?.hasPermission(action.permission) ?? false)
            action.permission,
      },
    );
    final shown = [
      for (final action in _all)
        if (may.contains(action.permission) &&
            pageIsOpen(context, action.route))
          action,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: 'Quick actions',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (route) => Navigator.pushNamed(context, route),
      itemBuilder: (context) => [
        for (final action in shown)
          PopupMenuItem(
            value: action.route,
            child: Row(
              children: [
                ToyBlock(icon: action.icon, color: action.color, size: 32),
                const SizedBox(width: 12),
                Flexible(child: Text(action.label)),
              ],
            ),
          ),
      ],
    );
  }
}
