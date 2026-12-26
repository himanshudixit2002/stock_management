import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/commission_plan_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/commission_provider.dart';
import '../../providers/settings_provider.dart';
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

/// The commission schemes a workspace runs.
class CommissionPlanListScreen extends StatefulWidget {
  const CommissionPlanListScreen({super.key});

  @override
  State<CommissionPlanListScreen> createState() =>
      _CommissionPlanListScreenState();
}

class _CommissionPlanListScreenState extends State<CommissionPlanListScreen> {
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
      featureName: 'Commission plans',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<CommissionProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageCommissions) ??
          false,
    );

    return AppScreenScaffold(
      icon: Icons.percent_rounded,
      title: 'Commission plans',
      subtitle: '${provider.activePlans.length} active',
      isLoading: provider.isLoading && provider.plans.isEmpty,
      floatingActionButton: canManage && provider.plans.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.commissionPlanEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New plan'),
            )
          : null,
      isEmpty: provider.plans.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.percent_rounded,
        title: 'No commission plans',
        subtitle:
            'Choose what to count, the rate and who gets it. If you choose '
            'nobody, the plan is for everybody.',
        buttonText: canManage ? 'New commission plan' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.commissionPlanEditor)
            : null,
      ),
      body: Desk.of(context)
          ? _table(provider, canManage)
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  8,
                  Responsive.horizontalPadding(context),
                  96,
                ),
                itemCount: provider.plans.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return provider.errorMessage == null
                        ? const SizedBox.shrink()
                        : ProviderErrorBanner(
                            message: provider.errorMessage!,
                            onDismiss: provider.clearError,
                          );
                  }
                  final plan = provider.plans[index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AnimatedListItem(
                      index: index - 1,
                      child: _PlanCard(
                        plan: plan,
                        onTap: canManage
                            ? () => context.pushAppRoute(
                                AppRoutes.commissionPlanEditor,
                                extra: plan,
                              )
                            : null,
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }

  Widget _table(CommissionProvider provider, bool canManage) {
    void open(CommissionPlanModel plan) => openRecord(
      context,
      AppRoutes.commissionPlanEditor,
      arguments: plan,
      id: plan.id,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        Expanded(
          child: Records<CommissionPlanModel>(
            records: provider.plans,
            idOf: (plan) => plan.id,
            onOpen: canManage ? open : null,
            card: (context, plan) => _PlanCard(
              plan: plan,
              onTap: canManage ? () => open(plan) : null,
            ),
            columns: [
              RecordColumn(
                'Plan',
                flex: 3,
                by: (plan) => plan.name.toLowerCase(),
                cell: (context, plan) => NameCell(
                  plan.name,
                  picture: ToyBlock(
                    icon: Icons.percent_rounded,
                    color: plan.isActive
                        ? AppTheme.violetColor
                        : AppTheme.iconMuted,
                    size: 40,
                  ),
                  line: Records.roomFor(context, 860)
                      ? plan.notes
                      : [
                          _PlanCard.forWhom(plan),
                          if (!Records.roomFor(context, 700))
                            _PlanCard.when(plan),
                        ].join(', '),
                ),
              ),
              RecordColumn(
                'For whom',
                width: 120,
                from: 860,
                by: (plan) => plan.userIds.length,
                cell: (_, plan) =>
                    TextCell(_PlanCard.forWhom(plan, short: true)),
              ),
              RecordColumn(
                'Counted when',
                width: 140,
                from: 700,
                by: (plan) => plan.includeUnpaid ? 0 : 1,
                cell: (_, plan) => TextCell(
                  plan.includeUnpaid ? 'A bill is made' : 'A bill is paid',
                ),
              ),
              RecordColumn(
                'Own category rates',
                flex: 3,
                from: 1040,
                cell: (_, plan) => TextCell(
                  [
                    for (final rate in plan.categoryRates)
                      '${rate.categoryName} ${_PlanCard.rate(rate.percent)}',
                  ].join(', '),
                ),
              ),
              RecordColumn(
                'State',
                width: 80,
                by: (plan) => plan.isActive ? 0 : 1,
                cell: (context, plan) => _PlanCard.state(context, plan),
              ),
              RecordColumn(
                'Rate',
                width: 104,
                end: true,
                by: (plan) => plan.defaultPercent,
                cell: (_, plan) => FigureCell(
                  '${_PlanCard.rate(plan.defaultPercent)} '
                  '${plan.basis == CommissionBasis.margin ? 'of profit' : 'of sales'}',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, this.onTap});

  final CommissionPlanModel plan;
  final VoidCallback? onTap;

  static String forWhom(CommissionPlanModel plan, {bool short = false}) {
    final people = plan.userIds.length;
    final who = plan.appliesToEveryone
        ? 'everyone'
        : people == 1
        ? '1 person'
        : '$people people';
    return short ? '${who[0].toUpperCase()}${who.substring(1)}' : 'For $who';
  }

  static String when(CommissionPlanModel plan) =>
      plan.includeUnpaid ? 'when a bill is made' : 'when a bill is paid';

  /// 18%, not 18.0%.
  static String rate(double percent) =>
      '${percent == percent.roundToDouble() ? percent.round() : percent}%';

  static Widget state(BuildContext context, CommissionPlanModel plan) =>
      StatusBadge(
        plan.isActive ? 'Active' : 'Off',
        color: plan.isActive
            ? AppTheme.success(context)
            : AppTheme.textMute(context),
      );

  @override
  Widget build(BuildContext context) {
    final rates = plan.categoryRates.length;
    return RecordCard(
      onTap: onTap,
      leading: ToyBlock(
        icon: Icons.percent_rounded,
        color: plan.isActive ? AppTheme.violetColor : AppTheme.iconMuted,
        size: 40,
      ),
      title: plan.name,
      subtitle: [
        forWhom(plan),
        when(plan),
        if (rates > 0) rates == 1 ? '1 category rate' : '$rates category rates',
      ].join(', '),
      badges: [state(context, plan)],
      amount: rate(plan.defaultPercent),
      note: plan.basis == CommissionBasis.margin ? 'of profit' : 'of sales',
    );
  }
}
