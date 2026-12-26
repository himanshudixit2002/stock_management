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
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../billing/widgets/desk_tools.dart';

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
    // Draws the page again when that changes, for [_saysCounted].
    context.select<AuthProvider, bool>(
      (a) => a.currentUser?.seesCosts ?? false,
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
          if (Desk.of(context))
            OutlinedButton.icon(
              onPressed: () => context.pushAppRoute(AppRoutes.commissionPlans),
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text('Commission plans'),
              // The buttons of the app are as wide as their page.
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
            )
          else
            IconButton(
              tooltip: 'Commission plans',
              onPressed: () => context.pushAppRoute(AppRoutes.commissionPlans),
              icon: const Icon(Icons.tune_rounded),
            ),
      ],
      body: Desk.of(context)
          ? _desk(provider, run, symbol, canManage)
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  4,
                  Responsive.horizontalPadding(context),
                  32,
                ),
                children: [
                  _monthSwitch(),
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
                          if (run.statements.every(
                            (s) => _saysCounted(context, s),
                          )) ...[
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
                        ],
                      ),
                    ),
                  if (run.invoicesWithoutPlan > 0) ...[
                    const SizedBox(height: 12),
                    _withoutPlan(run),
                  ],
                  const SizedBox(height: 12),
                  if (run.statements.isEmpty)
                    _nothing(provider, canManage)
                  else
                    for (var i = 0; i < run.statements.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AnimatedListItem(
                          index: i,
                          child: _StatementCard(
                            statement: run.statements[i],
                            symbol: symbol,
                            expanded:
                                _expandedUserId == run.statements[i].userId,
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

  Widget _monthSwitch() => MonthSwitch(
    month: _month,
    onChanged: (month) => setState(() => _month = month),
  );

  Widget _nothing(CommissionProvider provider, bool canManage) =>
      provider.plans.isEmpty
      ? EmptyStateWidget(
          icon: Icons.workspace_premium_rounded,
          title: 'No commission plans yet',
          subtitle:
              'Choose what to count (sales or profit), the rate and who gets it. '
              'The app works out the commission from your invoices.',
          buttonText: canManage ? 'New commission plan' : null,
          onButtonPressed: canManage
              ? () => context.pushAppRoute(AppRoutes.commissionPlanEditor)
              : null,
        )
      : const EmptyStateWidget(
          icon: Icons.receipt_long_rounded,
          title: 'No commission in this month',
          subtitle: 'No bill of this month counts for a plan.',
        );

  Widget _withoutPlan(CommissionRun run) => GlassPanel(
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
              fontSize: 14,
              height: 1.4,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
      ],
    ),
  );

  /// On a computer the people stand in a table, and the bills of one of them
  /// beside it. The best earner is chosen when the page opens.
  Widget _desk(
    CommissionProvider provider,
    CommissionRun run,
    String symbol,
    bool canManage,
  ) {
    final people = run.statements;
    final chosen =
        people.where((s) => s.userId == _expandedUserId).firstOrNull ??
        people.firstOrNull;
    final side = Responsive.horizontalPadding(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTools(searchWidth: 270, search: _monthSwitch()),
        if (chosen == null) ...[
          if (run.invoicesWithoutPlan > 0)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side, vertical: 4),
              child: _withoutPlan(run),
            ),
          Expanded(child: _nothing(provider, canManage)),
        ] else
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _people(run, chosen, symbol)),
                  SizedBox(
                    width: (box.maxWidth * .36).clamp(360, 560),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(0, 4, side, 24),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: _BillsOf(statement: chosen, symbol: symbol),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _people(
    CommissionRun run,
    CommissionStatement chosen,
    String symbol,
  ) => Records<CommissionStatement>(
    records: run.statements,
    idOf: (s) => s.userId,
    onOpen: (s) => setState(() => _expandedUserId = s.userId),
    top: 4,
    head: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskSums([
          DeskSum('Commission', Money.withSymbol(symbol, run.totalCommission)),
          if (run.statements.every((s) => _saysCounted(context, s)))
            DeskSum('Counted amount', Money.withSymbol(symbol, run.totalBase)),
          DeskSum('Bills', '${run.invoicesConsidered}'),
        ]),
        if (run.invoicesWithoutPlan > 0) ...[
          const SizedBox(height: 12),
          _withoutPlan(run),
        ],
      ],
    ),
    card: (context, s) => _StatementCard(
      statement: s,
      symbol: symbol,
      expanded: false,
      onToggle: () => setState(() => _expandedUserId = s.userId),
    ),
    columns: [
      RecordColumn(
        'Who',
        flex: 3,
        by: (s) => s.userName.toLowerCase(),
        cell: (context, s) => NameCell(
          s.userName,
          picture: LetterBlock(s.userName, size: 40),
          line: Records.roomFor(context, 960) ? null : s.planName,
        ),
      ),
      RecordColumn(
        'Plan',
        flex: 2,
        from: 960,
        by: (s) => s.planName.toLowerCase(),
        cell: (_, s) => TextCell(s.planName),
      ),
      RecordColumn(
        'Bills',
        width: 48,
        end: true,
        by: (s) => s.invoiceCount,
        cell: (_, s) => FigureCell('${s.invoiceCount}', strong: false),
      ),
      RecordColumn(
        'Counted',
        width: 116,
        end: true,
        from: 640,
        by: (s) => s.baseTotal,
        cell: (context, s) => FigureCell(
          _saysCounted(context, s)
              ? Money.withSymbol(symbol, s.baseTotal)
              : null,
          strong: false,
        ),
      ),
      RecordColumn(
        'Of sales',
        width: 64,
        end: true,
        from: 760,
        by: (s) => s.effectiveRate,
        cell: (_, s) =>
            FigureCell('${s.effectiveRate.toStringAsFixed(1)}%', strong: false),
      ),
      RecordColumn(
        'Commission',
        width: 108,
        end: true,
        by: (s) => s.commissionTotal,
        cell: (_, s) => FigureCell(Money.withSymbol(symbol, s.commissionTotal)),
      ),
      RecordColumn(
        '',
        width: 22,
        cell: (context, s) => Icon(
          Icons.chevron_right_rounded,
          size: 24,
          color: s.userId == chosen.userId
              ? AppTheme.primary(context)
              : Colors.transparent,
        ),
      ),
    ],
  );
}

/// The amount a commission is counted on. When that is the profit, it is for
/// whoever may see what goods cost.
bool _saysCounted(BuildContext context, CommissionStatement statement) =>
    statement.basis != CommissionBasis.margin ||
    (context.read<AuthProvider>().currentUser?.seesCosts ?? false);

/// The bills behind the commission of one person, beside the table of everybody.
class _BillsOf extends StatelessWidget {
  const _BillsOf({required this.statement, required this.symbol});

  final CommissionStatement statement;
  final String symbol;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 0, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Bills of ${statement.userName}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 2),
        Text(
          [
            statement.basis == CommissionBasis.margin
                ? 'Counted on profit'
                : 'Counted on sales',
            statement.planName,
          ].join(', '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 10),
        const Divider(height: 1),
        Flexible(
          child: ListView.separated(
            // Another person starts at the top again.
            key: ValueKey(statement.userId),
            primary: false,
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(0, 0, 16, 8),
            itemCount: statement.lines.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => _BillLine(
              line: statement.lines[i],
              symbol: symbol,
              counted: _saysCounted(context, statement),
            ),
          ),
        ),
      ],
    ),
  );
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
          size: 24,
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
                    _BillLine(
                      line: line,
                      symbol: symbol,
                      counted: _saysCounted(context, statement),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// What one bill brought to somebody.
class _BillLine extends StatelessWidget {
  const _BillLine({
    required this.line,
    required this.symbol,
    required this.counted,
  });

  final CommissionLine line;
  final String symbol;

  /// Whether to say of how much it is a part.
  final bool counted;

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
                  if (counted) 'counted ${Money.withSymbol(symbol, line.base)}',
                  if (line.collectedShare < 1)
                    '${(line.collectedShare * 100).round()}% paid',
                ].join(', '),
                style: TextStyle(
                  fontSize: 13,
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
