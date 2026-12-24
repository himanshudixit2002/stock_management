import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/budget_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/budget_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/budget_variance_service.dart';
import '../../utils/currency.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';

/// Period budgets, and how each is tracking.
class BudgetListScreen extends StatefulWidget {
  const BudgetListScreen({super.key});

  @override
  State<BudgetListScreen> createState() => _BudgetListScreenState();
}

class _BudgetListScreenState extends State<BudgetListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isEmpty) return;
      context.read<BudgetProvider>().initialize(companyId: companyId);
      // Actuals come from expenses as well as invoices and orders, and the
      // expense stream is not started anywhere else on this route.
      context.read<ExpenseProvider>().initialize(companyId: companyId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewBudgets,
      featureName: 'Budgets',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<BudgetProvider>();
    final invoices = context.watch<BillingProvider>().invoices;
    final orders = context.watch<PurchaseOrderProvider>().orders;
    final expenses = context.watch<ExpenseProvider>().expenses;
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageBudgets) ?? false,
    );

    return AppScreenScaffold(
      icon: Icons.donut_small_rounded,
      title: 'Budgets',
      subtitle: '${provider.current.length} running now',
      isLoading: provider.isLoading && provider.budgets.isEmpty,
      floatingActionButton: canManage && provider.budgets.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.budgetEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New budget'),
            )
          : null,
      isEmpty: provider.budgets.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.donut_small_rounded,
        title: 'No budgets set',
        subtitle:
            'A budget compares your plan with what really happened. It uses '
            'the invoices, purchase orders and expenses you already have.',
        buttonText: canManage ? 'Set a budget' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.budgetEditor)
            : null,
      ),
      body: ResponsiveCenter(
        maxWidth: 720,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          itemCount: provider.budgets.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return provider.errorMessage == null
                  ? const SizedBox.shrink()
                  : ProviderErrorBanner(
                      message: provider.errorMessage!,
                      onDismiss: provider.clearError,
                    );
            }
            final budget = provider.budgets[index - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnimatedListItem(
                index: index - 1,
                child: _BudgetCard(
                  budget: budget,
                  report: provider.varianceFor(
                    budget: budget,
                    invoices: invoices,
                    purchaseOrders: orders,
                    expenses: expenses,
                  ),
                  symbol: symbol,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    required this.budget,
    required this.report,
    required this.symbol,
  });

  final BudgetModel budget;
  final BudgetVarianceReport report;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final usage = report.spendUsage;
    final over = report.overBudget.length;
    final tooFast = report.aheadOfPace.length;
    final color = usage == null || usage <= report.elapsedShare
        ? AppTheme.success(context)
        : usage > 1
        ? AppTheme.danger(context)
        : AppTheme.warning(context);

    return RecordCard(
      onTap: () =>
          context.pushAppRoute(AppRoutes.budgetDetail, extra: budget.id),
      leading: ToyBlock(icon: Icons.savings_rounded, color: color, size: 44),
      title: budget.name.isEmpty ? budget.periodLabel : budget.name,
      subtitle: [
        if (budget.name.isNotEmpty) budget.periodLabel,
        BudgetModel.periodLabelOf(budget.period).toLowerCase(),
        budget.lines.length == 1 ? '1 part' : '${budget.lines.length} parts',
      ].join(', '),
      badges: [
        if (budget.isCurrent)
          StatusBadge('Running now', color: AppTheme.success(context)),
        if (over > 0)
          StatusBadge('$over over the plan', color: AppTheme.danger(context))
        else if (tooFast > 0)
          StatusBadge('$tooFast too fast', color: AppTheme.warning(context)),
      ],
      amount: Money.withSymbol(symbol, report.spendActual, decimals: 0),
      note:
          'spent of '
          '${Money.withSymbol(symbol, report.spendBudget, decimals: 0)}',
      footer: usage == null
          ? null
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: usage > 1 ? 1 : usage,
                minHeight: 7,
                color: color,
                backgroundColor: AppTheme.well(context),
              ),
            ),
    );
  }
}
