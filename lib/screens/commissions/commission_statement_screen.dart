import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/commission_plan_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/commission_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/commission_calculator.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';

/// What each salesperson earned over a period.
class CommissionStatementScreen extends StatefulWidget {
  const CommissionStatementScreen({super.key});

  @override
  State<CommissionStatementScreen> createState() =>
      _CommissionStatementScreenState();
}

class _CommissionStatementScreenState extends State<CommissionStatementScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _expandedUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<CommissionProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewCommissions,
      featureName: 'Commissions',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<CommissionProvider>();
    final invoices = context.watch<BillingProvider>().invoices;
    final products = context.watch<ProductProvider>().analyticsProducts;
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageCommissions) ??
          false,
    );

    final from = _month;
    final to = DateTime(_month.year, _month.month + 1);
    final run = provider.runFor(
      invoices: invoices,
      products: products,
      from: from,
      to: to,
    );

    return AppScreenScaffold(
      icon: Icons.workspace_premium_rounded,
      title: 'Commissions',
      isLoading: provider.isLoading && provider.plans.isEmpty,
      actions: [
        if (canManage)
          IconButton(
            tooltip: 'Commission plans',
            onPressed: () => context.pushAppRoute(AppRoutes.commissionPlans),
            icon: const Icon(Icons.tune_rounded),
          ),
      ],
      body: ResponsiveCenter(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => setState(
                    () => _month = DateTime(_month.year, _month.month - 1),
                  ),
                  icon: const Icon(Icons.chevron_left_rounded),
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
                  tooltip: 'Next month',
                  onPressed: () => setState(
                    () => _month = DateTime(_month.year, _month.month + 1),
                  ),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (run.statements.isNotEmpty)
              // One height for both, also when one amount is so long that it is
              // drawn smaller.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: MetricCard(
                        label: 'Commission',
                        value: Money.short(symbol, run.totalCommission),
                        icon: Icons.workspace_premium_rounded,
                        caption: run.statements.length == 1
                            ? 'for 1 person'
                            : 'for ${run.statements.length} people',
                        index: 0,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MetricCard(
                        label: 'Counted amount',
                        value: Money.short(symbol, run.totalBase),
                        icon: Icons.calculate_rounded,
                        caption: run.invoicesConsidered == 1
                            ? 'on 1 bill'
                            : 'on ${run.invoicesConsidered} bills',
                        index: 1,
                      ),
                    ),
                  ],
                ),
              ),
            if (run.invoicesWithoutPlan > 0) ...[
              const SizedBox(height: 12),
              GlassPanel(
                useContentVariant: true,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const ToyBlock(
                      icon: Icons.person_add_alt_1_rounded,
                      color: AppTheme.warningColor,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        run.invoicesWithoutPlan == 1
                            ? '1 bill was made by somebody who is not in any '
                                  'plan. Did someone new join?'
                            : '${run.invoicesWithoutPlan} bills were made by '
                                  'people who are not in any plan. Did someone '
                                  'new join?',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (provider.plans.isEmpty)
              EmptyStateWidget(
                icon: Icons.workspace_premium_rounded,
                title: 'No commission plans yet',
                subtitle:
                    'Choose what to count (sales or profit), the rate and who gets it. '
                    'The app works out the commission from your invoices.',
                buttonText: canManage ? 'Create a plan' : null,
                onButtonPressed: canManage
                    ? () => context.pushAppRoute(AppRoutes.commissionPlanEditor)
                    : null,
              )
            else if (run.statements.isEmpty)
              const EmptyStateWidget(
                icon: Icons.receipt_long_rounded,
                title: 'No commission in this month',
                subtitle: 'No bill of this month counts for a plan.',
              )
            else
              for (var i = 0; i < run.statements.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AnimatedListItem(
                    index: i,
                    child: _StatementCard(
                      statement: run.statements[i],
                      symbol: symbol,
                      expanded: _expandedUserId == run.statements[i].userId,
                      onToggle: () => setState(() {
                        _expandedUserId =
                            _expandedUserId == run.statements[i].userId
                            ? null
                            : run.statements[i].userId;
                      }),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _StatementCard extends StatelessWidget {
  const _StatementCard({
    required this.statement,
    required this.symbol,
    required this.expanded,
    required this.onToggle,
  });

  final CommissionStatement statement;
  final String symbol;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final bills = statement.invoiceCount;
    return RecordCard(
      onTap: onToggle,
      leading: LetterBlock(statement.userName),
      title: statement.userName,
      subtitle: [
        bills == 1 ? '1 bill' : '$bills bills',
        statement.basis == CommissionBasis.margin ? 'on profit' : 'on sales',
        // Last: somebody made it up, and only the end of a long one is cut off.
        statement.planName,
      ].join(', '),
      amount: Money.withSymbol(symbol, statement.commissionTotal),
      note: '${statement.effectiveRate.toStringAsFixed(1)}% of sales',
      trailing: Padding(
        padding: const EdgeInsets.only(left: 6, right: 6),
        child: Icon(
          expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
          size: 22,
          color: AppTheme.iconMute(context),
        ),
      ),
      footer: !expanded
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                children: [
                  for (final line in statement.lines) ...[
                    const Divider(height: 1),
                    _BillLine(line: line, symbol: symbol),
                  ],
                ],
              ),
            ),
    );
  }
}

/// What one bill brought to somebody.
class _BillLine extends StatelessWidget {
  const _BillLine({required this.line, required this.symbol});

  final CommissionLine line;
  final String symbol;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.customerName.isEmpty
                    ? line.invoiceNumber
                    : line.customerName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (line.invoiceNumber.isNotEmpty) line.invoiceNumber,
                  AppDates.shortDay.format(line.date),
                  'counted ${Money.withSymbol(symbol, line.base)}',
                  if (line.collectedShare < 1)
                    '${(line.collectedShare * 100).round()}% paid',
                ].join(', '),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          Money.withSymbol(symbol, line.commission),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    ),
  );
}
