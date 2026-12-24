import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/budget_model.dart';
import '../../../models/expense_model.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../expenses/widgets/expense_toy.dart';

/// The picture of one part of a budget: what comes in, what is bought, or a
/// kind of expense as it looks among the expenses.
class BudgetLineToy extends StatelessWidget {
  const BudgetLineToy(this.line, {super.key});

  final BudgetLine line;

  @override
  Widget build(BuildContext context) => switch (line.type) {
    BudgetLineType.revenue => const ToyBlock(
      icon: Icons.point_of_sale_rounded,
      color: AppTheme.leaf,
    ),
    BudgetLineType.purchases => const ToyBlock(
      icon: Icons.inventory_2_rounded,
      color: AppTheme.infoColor,
    ),
    BudgetLineType.expense => ExpenseToy(
      category: line.categoryKey.isEmpty
          ? null
          : ExpenseModel.categoryFromString(line.categoryKey),
      label: line.displayLabel,
      size: 40,
    ),
  };
}
