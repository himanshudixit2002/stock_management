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
import '../../services/day_book_service.dart';
import '../../services/expense_summary_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../billing/widgets/desk_tools.dart';
import 'widgets/expense_toy.dart';

/// "UPI", as the form calls it. The list had "upi", as it is stored.
String _wayOf(ExpenseModel expense) => DayBookService.accountLabel(
  DayBookService.normalizeAccount(expense.paymentMethod),
);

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
    final desk = Desk.of(context);
    final heads = [
      if (summary.heads.isNotEmpty)
        FilterChip(
          label: const Text('All'),
          selected: _headFilter == null,
          onSelected: (_) => setState(() => _headFilter = null),
        ),
      for (final head in summary.heads)
        FilterChip(
          label: Text('${head.label}  ${Money.short(symbol, head.total)}'),
          selected: _headFilter == head.key,
          onSelected: (_) => setState(
            () => _headFilter = _headFilter == head.key ? null : head.key,
          ),
        ),
    ];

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
        maxWidth: Responsive.contentMaxWidth(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (provider.errorMessage != null)
              ProviderErrorBanner(
                message: provider.errorMessage!,
                onDismiss: provider.clearError,
              ),
            if (desk)
              ListTools(
                searchWidth: 270,
                search: MonthSwitch(
                  month: _month,
                  onChanged: (month) => setState(() => _month = month),
                ),
                chips: heads,
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: MonthSwitch(
                  month: _month,
                  onChanged: (month) => setState(() => _month = month),
                ),
              ),
            if (scoped.isNotEmpty && !desk)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  0,
                  Responsive.horizontalPadding(context),
                  4,
                ),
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
            if (heads.isNotEmpty && !desk)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(
                  horizontal: Responsive.horizontalPadding(context),
                ),
                child: Row(spacing: 8, children: heads),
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
                  : desk
                  ? _table(expenses, summary, symbol, canManage)
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        Responsive.horizontalPadding(context),
                        4,
                        Responsive.horizontalPadding(context),
                        96,
                      ),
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

  Widget _table(
    List<ExpenseModel> expenses,
    ExpenseSummary summary,
    String symbol,
    bool canManage,
  ) {
    void open(ExpenseModel e) =>
        openRecord(context, AppRoutes.expenseEditor, arguments: e, id: e.id);
    return Records<ExpenseModel>(
      records: expenses,
      idOf: (e) => e.id,
      onOpen: canManage ? open : null,
      top: 4,
      // They are for the whole month. Over one kind they would be read as the
      // sums of that kind, which its chip says already.
      head: _headFilter != null
          ? null
          : DeskSums([
              DeskSum('Spent', Money.withSymbol(symbol, summary.total)),
              DeskSum(
                'Paid',
                Money.withSymbol(symbol, summary.paidTotal),
                color: AppTheme.success(context),
              ),
              DeskSum(
                'Not paid',
                Money.withSymbol(symbol, summary.unpaidTotal),
                color: summary.unpaidTotal > 0
                    ? AppTheme.danger(context)
                    : AppTheme.success(context),
              ),
            ]),
      card: (context, e) => _ExpenseCard(
        expense: e,
        symbol: symbol,
        onTap: canManage ? () => open(e) : null,
      ),
      columns: [
        RecordColumn(
          'What for',
          flex: 3,
          by: (e) => e.categoryLabel.toLowerCase(),
          cell: (context, e) => NameCell(
            e.categoryLabel,
            picture: ExpenseToy(
              category: e.category,
              label: e.customCategory,
              size: 36,
            ),
            line: [
              if (!Records.roomFor(context, 760)) e.vendorName,
              if (!Records.roomFor(context, 1100)) e.reference,
              if (Records.roomFor(context, 760)) e.notes,
            ].where((words) => words.trim().isNotEmpty).join(', '),
          ),
        ),
        // Rent and salaries have no supplier. A month of only those needs no
        // column of dashes.
        if (expenses.any((e) => e.vendorName.isNotEmpty))
          RecordColumn(
            'Paid to',
            from: 760,
            by: (e) => e.vendorName.isEmpty ? null : e.vendorName.toLowerCase(),
            cell: (_, e) => TextCell(e.vendorName),
          ),
        RecordColumn(
          'Number',
          width: 130,
          from: 1100,
          by: (e) => e.reference.isEmpty ? null : e.reference,
          cell: (_, e) => TextCell(e.reference),
        ),
        RecordColumn(
          'Day',
          width: 100,
          by: (e) => e.expenseDate,
          cell: (_, e) => TextCell(AppDates.day.format(e.expenseDate)),
        ),
        if (expenses.any((e) => e.paymentMethod.isNotEmpty))
          RecordColumn(
            'How paid',
            width: 120,
            from: 900,
            by: (e) => e.paymentMethod.isEmpty ? null : _wayOf(e),
            cell: (_, e) => TextCell(e.paymentMethod.isEmpty ? '' : _wayOf(e)),
          ),
        RecordColumn(
          'Written by',
          width: 130,
          from: 1400,
          by: (e) => e.createdByName.isEmpty ? null : e.createdByName,
          cell: (_, e) => TextCell(e.createdByName),
        ),
        RecordColumn(
          'State',
          width: 90,
          by: (e) => e.isPaid ? 1 : 0,
          cell: (context, e) => StatusBadge(
            e.isPaid ? 'Paid' : 'Not paid',
            color: e.isPaid
                ? AppTheme.success(context)
                : AppTheme.danger(context),
          ),
        ),
        RecordColumn(
          'Amount',
          width: 116,
          end: true,
          by: (e) => e.total,
          cell: (_, e) => FigureCell(Money.withSymbol(symbol, e.total)),
        ),
      ],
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
