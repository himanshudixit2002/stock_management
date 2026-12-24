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
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';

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
      featureName: 'Commission Plans',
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
      title: 'Commission Plans',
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
        buttonText: canManage ? 'Create a plan' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.commissionPlanEditor)
            : null,
      ),
      body: ResponsiveCenter(
        maxWidth: 720,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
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
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, this.onTap});

  final CommissionPlanModel plan;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final percent = plan.defaultPercent;
    final people = plan.userIds.length;
    final rates = plan.categoryRates.length;
    return RecordCard(
      onTap: onTap,
      leading: ToyBlock(
        icon: Icons.percent_rounded,
        color: plan.isActive ? AppTheme.violetColor : AppTheme.iconMuted,
        size: 44,
      ),
      title: plan.name,
      subtitle: [
        plan.appliesToEveryone
            ? 'For everyone'
            : people == 1
            ? 'For 1 person'
            : 'For $people people',
        plan.includeUnpaid ? 'when a bill is made' : 'when a bill is paid',
        if (rates > 0) rates == 1 ? '1 category rate' : '$rates category rates',
      ].join(', '),
      badges: [
        StatusBadge(
          plan.isActive ? 'Active' : 'Off',
          color: plan.isActive
              ? AppTheme.success(context)
              : AppTheme.textMute(context),
        ),
      ],
      amount:
          '${percent == percent.roundToDouble() ? percent.round() : percent}%',
      note: plan.basis == CommissionBasis.margin ? 'of profit' : 'of sales',
    );
  }
}
