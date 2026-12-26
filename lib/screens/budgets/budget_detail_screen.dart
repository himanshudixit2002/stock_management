import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/budget_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/budget_variance_service.dart';
import '../../utils/currency.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import 'widgets/budget_line_toy.dart';

/// One budget against what actually happened.
class BudgetDetailScreen extends StatefulWidget {
  const BudgetDetailScreen({super.key, required this.budgetId});

  final String budgetId;

  @override
  State<BudgetDetailScreen> createState() => _BudgetDetailScreenState();
}

class _BudgetDetailScreenState extends State<BudgetDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isEmpty) return;
      context.read<BudgetProvider>().initialize(companyId: companyId);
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
    final budget = provider.byId(widget.budgetId);
    final symbol = Money.symbolOf(context);

    if (budget == null) {
      return AppScreenScaffold(
        icon: Icons.donut_small_rounded,
        title: 'Budget',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.donut_small_rounded,
          title: 'Budget not found',
          message: 'Someone may have deleted it.',
        ),
      );
    }

    final report = provider.varianceFor(
      budget: budget,
      invoices: context.watch<BillingProvider>().invoices,
      purchaseOrders: context.watch<PurchaseOrderProvider>().orders,
      expenses: context.watch<ExpenseProvider>().expenses,
    );
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageBudgets) ?? false,
    );

    final parts = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_verdict(report), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          for (final (i, line) in report.lines.indexed) ...[
            if (i > 0) const Divider(height: 1),
            _LineRow(line: line, symbol: symbol, elapsed: report.elapsedShare),
          ],
        ],
      ),
    );
    final hint = Text(
      'The bar shows the money and the thin mark shows today. Spending '
      'past the mark is too fast. Sales before the mark are behind.',
      style: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: AppTheme.textSec(context),
      ),
    );

    return AppScreenScaffold(
      icon: Icons.donut_small_rounded,
      title: budget.name.isEmpty ? budget.periodLabel : budget.name,
      subtitle:
          '${budget.periodLabel}, ${switch (report.elapsedShare) {
            <= 0 => 'not started',
            >= 1 => 'finished',
            final share => '${(share * 100).round()}% of the time is gone',
          }}',
      actions: [
        if (canManage && pageIsOpen(context, AppRoutes.budgetEditor))
          IconButton(
            tooltip: 'Edit',
            onPressed: () =>
                context.pushAppRoute(AppRoutes.budgetEditor, extra: budget),
            icon: const Icon(Icons.edit_rounded),
          ),
      ],
      maxWidth: FormSides.widest,
      body: FormSides.fitsIn(context)
          ? FormSides(
              main: [parts],
              side: [
                _PlanAndReal(report: report, symbol: symbol),
                const SizedBox(height: 12),
                hint,
              ],
            )
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  8,
                  Responsive.horizontalPadding(context),
                  32,
                ),
                children: [
                  // One height for both, also when one amount is so long that it is
                  // drawn smaller.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MetricCard(
                            label: 'Planned result',
                            value: Money.withSymbol(
                              symbol,
                              report.plannedNet,
                              decimals: 0,
                            ),
                            icon: Icons.flag_rounded,
                            caption: 'sales less spending',
                            index: 0,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            label: 'Result so far',
                            value: Money.withSymbol(
                              symbol,
                              report.actualNet,
                              decimals: 0,
                            ),
                            icon: report.netVariance >= 0
                                ? Icons.trending_up_rounded
                                : Icons.trending_down_rounded,
                            color: report.netVariance >= 0
                                ? AppTheme.successColor
                                : AppTheme.dangerColor,
                            caption:
                                '${report.netVariance >= 0 ? 'better' : 'worse'} by '
                                '${Money.withSymbol(symbol, report.netVariance.abs(), decimals: 0)}',
                            index: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  parts,
                  const SizedBox(height: 12),
                  hint,
                ],
              ),
            ),
    );
  }

  static String _verdict(BudgetVarianceReport report) {
    final over = report.overBudget.length;
    final tooFast = report.aheadOfPace.length;
    if (!report.hasProblems) return 'Spending is within the plan';
    return [
      if (over > 0) '$over over the plan',
      if (tooFast > 0) '$tooFast too fast',
    ].join(', ');
  }
}

/// Sales, spending and the result: as planned, and as they are now.
class _PlanAndReal extends StatelessWidget {
  const _PlanAndReal({required this.report, required this.symbol});

  final BudgetVarianceReport report;
  final String symbol;

  String _money(double amount) => Money.withSymbol(symbol, amount, decimals: 0);

  @override
  Widget build(BuildContext context) {
    final better = report.netVariance >= 0;
    final color = better ? AppTheme.success(context) : AppTheme.danger(context);
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Result so far', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _money(report.actualNet),
              style: AppTheme.display(28, color: color),
            ),
          ),
          Text(
            '${better ? 'better' : 'worse'} than the plan by '
            '${_money(report.netVariance.abs())}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          Divider(height: 25, color: AppTheme.dividerC(context)),
          _row(context, '', 'Planned', 'So far', head: true),
          _row(
            context,
            'Sales',
            _money(report.revenueBudget),
            _money(report.revenueActual),
          ),
          _row(
            context,
            'Spending',
            _money(report.spendBudget),
            _money(report.spendActual),
          ),
          _row(
            context,
            'Result',
            _money(report.plannedNet),
            _money(report.actualNet),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String planned,
    String real, {
    bool head = false,
  }) {
    final style = head
        ? TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textTer(context),
          )
        : TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          );
    Widget figure(String text) => Expanded(
      flex: 4,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text(text, style: style),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          ),
          figure(planned),
          const SizedBox(width: 12),
          figure(real),
        ],
      ),
    );
  }
}

/// One planned amount: what it is, how far it has come and what that means.
class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.symbol,
    required this.elapsed,
  });

  final BudgetLineVariance line;
  final String symbol;
  final double elapsed;

  String _money(double value) => Money.short(symbol, value.abs());

  @override
  Widget build(BuildContext context) {
    final usage = line.usage;
    final color = line.isOverBudget
        ? AppTheme.danger(context)
        : (line.isAheadOfPace || line.isBehindTarget
              ? AppTheme.warning(context)
              : AppTheme.success(context));
    // Good is positive in both: money left to spend, or more sold than planned.
    final good = line.variance >= 0;
    final pace = '${(line.paceGap * 100).round()}% of the plan';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BudgetLineToy(line.line),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The amount goes under a name that leaves it no room.
                Wrap(
                  spacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      line.line.displayLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        line.line.isSpend
                            ? '${_money(line.variance)} ${good ? 'left' : 'over'}'
                            : '${_money(line.variance)} ${good ? 'more' : 'to go'}',
                        style: AppTheme.display(15, height: 1.3, color: color),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${_money(line.actual)} of ${_money(line.budget)}'
                  '${usage == null ? '' : ', ${(usage * 100).round()}%'}',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 8),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: usage == null ? 0 : (usage > 1 ? 1 : usage),
                        minHeight: 7,
                        color: color,
                        backgroundColor: AppTheme.well(context),
                      ),
                    ),
                    // The pace marker: where an evenly spread budget would be
                    // today.
                    Positioned.fill(
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: elapsed.clamp(0.0, 1.0),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            width: 2,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!line.isOverBudget &&
                    (line.isAheadOfPace || line.isBehindTarget))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      line.isAheadOfPace
                          ? 'Too fast by $pace'
                          : 'Behind by $pace',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
