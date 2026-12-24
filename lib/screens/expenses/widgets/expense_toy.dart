import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/expense_model.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/product_visuals.dart';

/// The picture of a kind of expense, the same among the expenses and in a
/// budget. One that the shop named itself gets a toy by its name: "Tea and
/// water".
class ExpenseToy extends StatelessWidget {
  const ExpenseToy({
    super.key,
    required this.category,
    this.label = '',
    this.size = 44,
  });

  /// Null for all expenses together.
  final ExpenseCategory? category;

  /// The shop's own name, for [ExpenseCategory.other].
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (category == ExpenseCategory.other && label.trim().isNotEmpty) {
      return ProductAvatar(look: ProductLook.named(label), size: size);
    }
    final (icon, color) = switch (category) {
      null => (Icons.account_balance_wallet_rounded, AppTheme.marigoldDeep),
      ExpenseCategory.rent => (Icons.storefront_rounded, AppTheme.peacock),
      ExpenseCategory.salaries => (Icons.groups_rounded, AppTheme.leaf),
      ExpenseCategory.utilities => (Icons.bolt_rounded, AppTheme.marigoldDeep),
      ExpenseCategory.freightOut => (
        Icons.local_shipping_rounded,
        AppTheme.infoColor,
      ),
      ExpenseCategory.marketing => (Icons.campaign_rounded, AppTheme.rani),
      ExpenseCategory.repairs => (Icons.handyman_rounded, AppTheme.accentColor),
      ExpenseCategory.professionalFees => (
        Icons.work_rounded,
        AppTheme.violetColor,
      ),
      ExpenseCategory.travel => (
        Icons.directions_car_rounded,
        AppTheme.cyanColor,
      ),
      ExpenseCategory.insurance => (
        Icons.umbrella_rounded,
        AppTheme.indigoColor,
      ),
      ExpenseCategory.bankCharges => (
        Icons.account_balance_rounded,
        AppTheme.infoColor,
      ),
      ExpenseCategory.taxes => (Icons.percent_rounded, AppTheme.rani),
      ExpenseCategory.other => (Icons.more_horiz_rounded, AppTheme.iconMuted),
    };
    return ToyBlock(icon: icon, color: color, size: size);
  }
}
