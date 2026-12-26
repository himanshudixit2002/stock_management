import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../config/permissions.dart';
import '../config/theme.dart';
import '../models/product_model.dart';
import '../providers/auth_provider.dart';
import '../providers/product_provider.dart';
import '../providers/stock_provider.dart';
import '../screens/products/widgets/quick_stock_sheet.dart';
import '../utils/dialogs.dart';
import '../utils/finished.dart';
import '../utils/shop_plan.dart';
import '../utils/stock_rights.dart';

/// "Mark as finished": one tap for whoever stands before the empty shelf. No form,
/// nothing to approve, no prices. The owner finds it on the list to buy, with who
/// said it.
///
/// If the app still counts some, one of the two is wrong, and whoever may correct
/// the stock is asked to count.
class FinishedButton extends StatelessWidget {
  const FinishedButton({super.key, required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    // The database lets the same people write to a product.
    if (user == null || !mayMoveStock(user)) return const SizedBox.shrink();
    final products = context.watch<ProductProvider>();
    final now = products.productById(product.id) ?? product;
    final said = isSaidFinished(
      now,
      context.watch<StockProvider>().allTransactions,
    );
    final left = now.availableQuantity;
    final color = AppTheme.textSec(context);

    Future<void> say(bool finished) async {
      unawaited(HapticFeedback.mediumImpact());
      final done = await products.sayFinished(now, by: finished ? user : null);
      if (done || !context.mounted) return;
      showErrorSnackBar(
        context,
        products.errorMessage ?? 'Could not write this down.',
      );
    }

    if (!said) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: _small,
          onPressed: () => say(true),
          icon: const Icon(Icons.remove_shopping_cart_rounded, size: 18),
          label: const Text('Mark as finished'),
        ),
      );
    }
    // Asked for already, it is not on the list a second time.
    final onTheWay = productPlan(context, now).onTheWay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Text(
          '${saidFinishedWords(now, userId: user.uid)} '
          '${onTheWay > 0 ? '$onTheWay on the way.' : 'It is on the list to buy.'}',
          style: TextStyle(fontSize: 14, height: 1.4, color: color),
        ),
        Wrap(
          spacing: 8,
          children: [
            if (left > 0 && user.hasPermission(AppPermissions.adjustStock))
              TextButton.icon(
                style: _small,
                onPressed: () =>
                    showQuickStock(context, now, mode: QuickStockMode.counted),
                icon: const Icon(Icons.fact_check_rounded, size: 18),
                label: const Text('Count it'),
              ),
            TextButton(
              style: _small,
              onPressed: () => say(false),
              child: const Text('It is not finished'),
            ),
          ],
        ),
      ],
    );
  }

  static final _small = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(vertical: 10),
    minimumSize: const Size(0, 44),
  );
}
