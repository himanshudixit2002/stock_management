import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/return_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/default_location.dart';
import '../../../utils/dialogs.dart';

/// `2 pcs of Lux Soap waits for Gupta Traders`, and Undo beside it. The page may be
/// closed by then, so [context] is that of what stays, the one of the navigator.
void offerBackOnShelf(
  BuildContext context, {
  required String words,
  required String supplierId,
  required String supplierName,
  required String lineId,
  required int pieces,
  VoidCallback? onBack,
}) {
  final returns = context.read<ReturnProvider>();
  final products = context.read<ProductProvider>();
  final settings = context.read<SettingsProvider>();
  final user = context.read<AuthProvider>().currentUser;
  showUndoSnackBar(context, '$words waits for $supplierName', () async {
    final back = await returns.takeOff(
      supplierId: supplierId,
      supplierName: supplierName,
      lineId: lineId,
      pieces: pieces,
      startPlace: mainStockLocation(settings),
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (back) {
      products.applyStock(returns.stockAfter);
      onBack?.call();
    }
    if (!context.mounted) return;
    back
        ? showInfoSnackBar(context, 'Back on the shelf')
        : showErrorSnackBar(
            context,
            returns.errorMessage ?? 'Could not put it back.',
          );
  });
}
