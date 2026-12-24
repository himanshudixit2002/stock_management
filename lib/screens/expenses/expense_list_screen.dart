import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/expense_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/expense_summary_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import 'widgets/expense_toy.dart';

/// Operating spend, month by month.
class ExpenseListScreen extends StatefulWidget {
  const ExpenseListScreen({super.key});

  @override
  State<ExpenseListScreen> createState() => _ExpenseListScreenState();
}

class _ExpenseListScreenState extends State<ExpenseListScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _headFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<ExpenseProvider>().initialize(companyId: companyId);
      }
    });
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewExpenses,
      featureName: 'Expenses',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<ExpenseProvider>();
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageExpenses) ?? false,
    );

    final from = _month;
    final to = DateTime(_month.year, _month.month + 1);
    final summary = provider.summaryFor(from: from, to: to);
    final scoped = ExpenseSummaryService.inPeriod(
      provider.expenses,
      from: from,
      to: to,
    );
    final expenses = _headFilter == null
        ? scoped
        : scoped.where((e) => e.categoryKey == _headFilter).toList();

    return AppScreenScaffold(
      icon: Icons.account_balance_wallet_rounded,
      title: 'Expenses',
      isLoading: provider.isLoading && provider.expenses.isEmpty,
      floatingActionButton: canManage && scoped.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.expenseEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add expense'),
            )
          : null,
      body: ResponsiveCenter(
        maxWidth: 720,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (provider.errorMessage != null)
              ProviderErrorBanner(
                message: provider.errorMessage!,
                onDismiss: provider.clearError,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                    tooltip: 'Previous month',
                  ),
                  Flexible(
                    child: ConstrainedBox(
                      // So that the arrows stay under the thumb from month to
                      // month, whether its name is long or short.
                      constraints: const BoxConstraints(minWidth: 176),
                      child: Text(
                        AppDates.of('MMMM yyyy').format(_month),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                    tooltip: 'Next month',
                  ),
                ],
              ),
            ),
            if (scoped.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                // One height for both, also when one amount is so long that it
                // is drawn smaller.
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: MetricCard(
                          label: 'Spent',
                          value: Money.short(symbol, summary.total),
                          icon: Icons.payments_rounded,
                          dense: true,
                          index: 0,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: MetricCard(
                          label: 'Not paid',
                          value: Money.short(symbol, summary.unpaidTotal),
                          icon: Icons.schedule_rounded,
                          color: summary.unpaidTotal > 0
                              ? AppTheme.dangerColor
                              : AppTheme.successColor,
                          dense: true,
                          index: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (summary.heads.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('All'),
                      selected: _headFilter == null,
                      onSelected: (_) => setState(() => _headFilter = null),
                    ),
                    for (final head in summary.heads)
                      FilterChip(
                        label: Text(
                          '${head.label}  ${Money.short(symbol, head.total)}',
                        ),
                        selected: _headFilter == head.key,
                        onSelected: (_) => setState(
                          () => _headFilter = _headFilter == head.key
                              ? null
                              : head.key,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: scoped.isEmpty
                  ? EmptyStateWidget(
                      icon: Icons.account_balance_wallet_rounded,
                      title:
                          'No expenses in ${AppDates.of('MMMM').format(_month)}',
                      subtitle:
                          'Rent, salary, transport and other costs. Add them to '
                          'see your real profit.',
                      buttonText: canManage ? 'Add expense' : null,
                      onButtonPressed: canManage
                          ? () => context.pushAppRoute(AppRoutes.expenseEditor)
                          : null,
                    )
                  : expenses.isEmpty
                  ? const EmptyStateWidget(
                      icon: Icons.account_balance_wallet_rounded,
                      title: 'Nothing for this',
                      subtitle: 'Choose All to see what else you spent.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: expenses.length,
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AnimatedListItem(
                          index: i,
                          child: _ExpenseCard(
                            expense: expenses[i],
                            symbol: symbol,
                            onTap: canManage
                                ? () => context.pushAppRoute(
                                    AppRoutes.expenseEditor,
                                    extra: expenses[i],
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({required this.expense, required this.symbol, this.onTap});

  final ExpenseModel expense;
  final String symbol;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return RecordCard(
      onTap: onTap,
      leading: ExpenseToy(
        category: expense.category,
        label: expense.customCategory,
      ),
      title: expense.categoryLabel,
      subtitle: [
        AppDates.shortDay.format(expense.expenseDate),
        if (expense.vendorName.isNotEmpty) expense.vendorName,
        if (expense.reference.isNotEmpty) expense.reference,
      ].join(', '),
      amount: Money.withSymbol(symbol, expense.total),
      note: expense.isPaid ? 'Paid' : 'Not paid',
      noteColor: expense.isPaid
          ? AppTheme.success(context)
          : AppTheme.danger(context),
    );
  }
}
