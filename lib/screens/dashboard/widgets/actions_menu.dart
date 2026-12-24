import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
      route: AppRoutes.stockIn,
      icon: Icons.add_circle_rounded,
      color: AppTheme.successColor,
      label: 'Stock In',
    ),
    (
      permission: AppPermissions.stockOut,
      route: AppRoutes.stockOut,
      icon: Icons.remove_circle_rounded,
      color: AppTheme.primaryColor,
      label: 'Stock Out',
    ),
    (
      permission: AppPermissions.transfer,
      route: AppRoutes.stockTransfer,
      icon: Icons.swap_horiz_rounded,
      color: AppTheme.indigoColor,
      label: 'Transfer',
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
      label: 'Import from Excel',
    ),
    (
      permission: AppPermissions.exportData,
      route: AppRoutes.excelExport,
      icon: Icons.file_download_rounded,
      color: AppTheme.infoColor,
      label: 'Export to Excel',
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
    if (may.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: 'Quick actions',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (route) => Navigator.pushNamed(context, route),
      itemBuilder: (context) => [
        for (final action in _all)
          if (may.contains(action.permission))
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
