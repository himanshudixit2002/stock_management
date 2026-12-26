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
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';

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
            'the bills, lists to suppliers and expenses you already have.',
        buttonText: canManage ? 'Set a budget' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.budgetEditor)
            : null,
      ),
      body: Desk.of(context)
          ? _table(provider, symbol, {
              for (final budget in provider.budgets)
                budget.id: provider.varianceFor(
                  budget: budget,
                  invoices: invoices,
                  purchaseOrders: orders,
                  expenses: expenses,
                ),
            })
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  8,
                  Responsive.horizontalPadding(context),
                  96,
                ),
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

  Widget _table(
    BudgetProvider provider,
    String symbol,
    Map<String, BudgetVarianceReport> reports,
  ) {
    BudgetVarianceReport of(BudgetModel budget) => reports[budget.id]!;
    String money(double amount) =>
        Money.withSymbol(symbol, amount, decimals: 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        Expanded(
          child: Records<BudgetModel>(
            records: provider.budgets,
            idOf: (budget) => budget.id,
            opensFirst: true,
            onOpen: (budget) => _BudgetCard.open(context, budget),
            card: (context, budget) =>
                _BudgetCard(budget: budget, report: of(budget), symbol: symbol),
            columns: [
              RecordColumn(
                'Budget',
                flex: 3,
                by: (b) =>
                    (b.name.isEmpty ? b.periodLabel : b.name).toLowerCase(),
                cell: (context, b) => NameCell(
                  b.name.isEmpty ? b.periodLabel : b.name,
                  picture: ToyBlock(
                    icon: Icons.savings_rounded,
                    color: _BudgetCard.colorOf(context, of(b)),
                    size: 40,
                  ),
                  line: [
                    if (!Records.roomFor(context, 780) && b.name.isNotEmpty)
                      b.periodLabel,
                    b.lines.length == 1 ? '1 part' : '${b.lines.length} parts',
                  ].join(', '),
                ),
              ),
              RecordColumn(
                'For',
                width: 140,
                from: 780,
                by: (b) => b.periodStart,
                cell: (_, b) => TextCell(b.periodLabel),
              ),
              RecordColumn(
                'Sales so far',
                width: 104,
                end: true,
                from: 1240,
                by: (b) => of(b).revenueActual,
                cell: (_, b) =>
                    FigureCell(money(of(b).revenueActual), strong: false),
              ),
              RecordColumn(
                'Plan to spend',
                width: 104,
                end: true,
                from: 880,
                by: (b) => of(b).spendBudget,
                cell: (_, b) =>
                    FigureCell(money(of(b).spendBudget), strong: false),
              ),
              RecordColumn(
                'Spent',
                width: 104,
                end: true,
                by: (b) => of(b).spendActual,
                cell: (_, b) => FigureCell(money(of(b).spendActual)),
              ),
              RecordColumn(
                'Used',
                width: 170,
                from: 1000,
                by: (b) => of(b).spendUsage,
                cell: (context, b) => _bar(context, of(b)),
              ),
              RecordColumn(
                'Result so far',
                width: 112,
                end: true,
                from: 1240,
                by: (b) => of(b).actualNet,
                cell: (context, b) => FigureCell(
                  money(of(b).actualNet),
                  color: of(b).netVariance >= 0
                      ? AppTheme.success(context)
                      : AppTheme.danger(context),
                ),
              ),
              RecordColumn(
                'State',
                width: 220,
                by: (b) => of(b).overBudget.length,
                cell: (context, b) {
                  final badges = _BudgetCard.badges(context, b, of(b));
                  return badges.isEmpty
                      ? const TextCell('')
                      : Row(
                          spacing: 6,
                          children: [
                            for (final badge in badges) Flexible(child: badge),
                          ],
                        );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// How much of the planned spending is gone, and the part of a hundred.
  Widget _bar(BuildContext context, BudgetVarianceReport report) {
    final usage = report.spendUsage;
    if (usage == null) return const TextCell('');
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: usage > 1 ? 1 : usage,
              minHeight: 7,
              color: _BudgetCard.colorOf(context, report),
              backgroundColor: AppTheme.well(context),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(width: 44, child: TextCell('${(usage * 100).round()}%')),
      ],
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

  static void open(BuildContext context, BudgetModel budget) => openRecord(
    context,
    AppRoutes.budgetDetail,
    arguments: budget.id,
    id: budget.id,
  );

  static Color colorOf(BuildContext context, BudgetVarianceReport report) {
    final usage = report.spendUsage;
    return usage == null || usage <= report.elapsedShare
        ? AppTheme.success(context)
        : usage > 1
        ? AppTheme.danger(context)
        : AppTheme.warning(context);
  }

  static List<Widget> badges(
    BuildContext context,
    BudgetModel budget,
    BudgetVarianceReport report,
  ) {
    final over = report.overBudget.length;
    final tooFast = report.aheadOfPace.length;
    return [
      if (budget.isCurrent)
        StatusBadge('Running now', color: AppTheme.success(context)),
      if (over > 0)
        StatusBadge('$over over the plan', color: AppTheme.danger(context))
      else if (tooFast > 0)
        StatusBadge('$tooFast too fast', color: AppTheme.warning(context)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final usage = report.spendUsage;
    final color = colorOf(context, report);

    return RecordCard(
      onTap: () => open(context, budget),
      leading: ToyBlock(icon: Icons.savings_rounded, color: color, size: 40),
      title: budget.name.isEmpty ? budget.periodLabel : budget.name,
      subtitle: [
        if (budget.name.isNotEmpty) budget.periodLabel,
        BudgetModel.periodLabelOf(budget.period).toLowerCase(),
        budget.lines.length == 1 ? '1 part' : '${budget.lines.length} parts',
      ].join(', '),
      badges: badges(context, budget, report),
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
