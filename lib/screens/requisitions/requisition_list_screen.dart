import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/requisition_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/requisition_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/product_look.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';
import '../orders/widgets/order_kit.dart';

/// Requests to buy, and the approval queue over them.
class RequisitionListScreen extends StatefulWidget {
  const RequisitionListScreen({super.key});

  @override
  State<RequisitionListScreen> createState() => _RequisitionListScreenState();
}

class _RequisitionListScreenState extends State<RequisitionListScreen> {
  /// True while the approval queue is showing rather than the whole list. The
  /// queue is the default view for anyone who can approve, because that is the
  /// job this screen exists to unblock.
  bool _queueOnly = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<RequisitionProvider>().initialize(companyId: companyId);
      }
      final canApprove =
          context.read<AuthProvider>().currentUser?.hasPermission(
            AppPermissions.approveRequisitions,
          ) ??
          false;
      if (canApprove) setState(() => _queueOnly = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewRequisitions,
      featureName: 'Stock requests',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RequisitionProvider>();
    final canCreate = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.createRequisitions) ??
          false,
    );
    final pending = provider.pendingApproval;
    final rows = _queueOnly ? pending : provider.requisitions;
    final symbol = Money.symbolOf(context);

    return AppScreenScaffold(
      icon: Icons.assignment_rounded,
      title: 'Stock requests',
      subtitle: pending.isEmpty
          ? 'Nothing to approve'
          : '${pending.length} to approve${provider.staleCount > 0 ? ', ${provider.staleCount} late' : ''}',
      isLoading: provider.isLoading && provider.requisitions.isEmpty,
      floatingActionButton: canCreate && provider.requisitions.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.createRequisition),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New request'),
            )
          : null,
      isEmpty: provider.requisitions.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.assignment_rounded,
        title: 'No stock requests yet',
        subtitle:
            'Ask for stock here. When someone approves it, it becomes a '
            'purchase order.',
        buttonText: canCreate ? 'Make a request' : null,
        onButtonPressed: canCreate
            ? () => context.pushAppRoute(AppRoutes.createRequisition)
            : null,
      ),
      body: Column(
        children: [
          if (provider.errorMessage != null)
            ProviderErrorBanner(
              message: provider.errorMessage!,
              onDismiss: provider.clearError,
            ),
          OrderChips(
            children: [
              ChoiceChip(
                label: Text('To approve (${pending.length})'),
                selected: _queueOnly,
                onSelected: (_) => setState(() => _queueOnly = true),
              ),
              ChoiceChip(
                label: Text('All (${provider.requisitions.length})'),
                selected: !_queueOnly,
                onSelected: (_) => setState(() => _queueOnly = false),
              ),
            ],
          ),
          Expanded(
            child: rows.isEmpty
                ? const EmptyStateWidget(
                    icon: Icons.assignment_turned_in_rounded,
                    title: 'Nothing to approve',
                    subtitle: 'No request is waiting for an answer.',
                  )
                : RecordList(
                    count: rows.length,
                    top: 4,
                    card: (_, i) => RequisitionCard(
                      requisition: rows[i],
                      symbol: symbol,
                      onTap: () => context.pushAppRoute(
                        AppRoutes.requisitionDetail,
                        extra: rows[i],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One requisition, summarised.
class RequisitionCard extends StatelessWidget {
  const RequisitionCard({
    super.key,
    required this.requisition,
    required this.symbol,
    this.onTap,
  });

  final RequisitionModel requisition;
  final String symbol;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, RequisitionStatus status) =>
      switch (status) {
        RequisitionStatus.draft => AppTheme.textTer(context),
        RequisitionStatus.submitted => AppTheme.warning(context),
        RequisitionStatus.approved => AppTheme.success(context),
        RequisitionStatus.rejected => AppTheme.danger(context),
        RequisitionStatus.converted => AppTheme.indigo(context),
        RequisitionStatus.cancelled => AppTheme.textTer(context),
      };

  static Color _urgencyColor(
    BuildContext context,
    RequisitionUrgency urgency,
  ) => switch (urgency) {
    RequisitionUrgency.low => AppTheme.textTer(context),
    RequisitionUrgency.normal => AppTheme.info(context),
    RequisitionUrgency.high => AppTheme.warning(context),
    RequisitionUrgency.critical => AppTheme.danger(context),
  };

  static String titleOf(RequisitionModel requisition) =>
      requisition.title.isEmpty ? 'Untitled request' : requisition.title;

  /// The first thing asked for.
  static Widget pictureOf(RequisitionModel requisition, {double size = 44}) =>
      requisition.lines.isEmpty
      ? ToyBlock(
          icon: Icons.assignment_rounded,
          color: AppTheme.indigoColor,
          size: size,
        )
      : ProductAvatar(
          look: ProductLook.named(requisition.lines.first.productName),
          size: size,
        );

  static List<Widget> badgesOf(
    BuildContext context,
    RequisitionModel requisition,
  ) => [
    StatusBadge(
      requisition.statusLabel,
      color: statusColor(context, requisition.status),
    ),
    if (requisition.urgency != RequisitionUrgency.normal)
      StatusBadge(
        requisition.urgencyLabel,
        color: _urgencyColor(context, requisition.urgency),
      ),
    if (requisition.isStale())
      StatusBadge('Late', color: AppTheme.danger(context)),
  ];

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: pictureOf(requisition),
    title: titleOf(requisition),
    subtitle: [
      if (requisition.referenceNumber.isNotEmpty) requisition.referenceNumber,
      howMany(requisition.lines.length, 'item'),
      if (requisition.requestedByName.isNotEmpty)
        'asked by ${requisition.requestedByName}',
    ].join(', '),
    badges: badgesOf(context, requisition),
    amount: requisition.estimatedTotal > 0
        ? Money.short(symbol, requisition.estimatedTotal)
        : howMany(requisition.totalQuantity, 'unit'),
    note: requisition.neededBy == null
        ? null
        : 'needed ${shortDate(requisition.neededBy!)}',
    onTap: onTap,
  );
}
