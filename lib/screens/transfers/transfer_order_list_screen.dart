import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';
import '../orders/widgets/order_kit.dart';

/// Transfers between locations, including what is currently on the road.
class TransferOrderListScreen extends StatefulWidget {
  const TransferOrderListScreen({super.key});

  @override
  State<TransferOrderListScreen> createState() =>
      _TransferOrderListScreenState();
}

class _TransferOrderListScreenState extends State<TransferOrderListScreen> {
  TransferOrderStatus? _filter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<TransferOrderProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewTransferOrders,
      featureName: 'Transfer Orders',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<TransferOrderProvider>();
    final canCreate = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.createTransferOrders) ??
          false,
    );

    final orders = _filter == null
        ? provider.orders
        : provider.orders.where((o) => o.status == _filter).toList();
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      title: 'Transfer Orders',
      subtitle: '${provider.inTransit.length} on the way',
      isLoading: provider.isLoading && provider.orders.isEmpty,
      floatingActionButton: canCreate && provider.orders.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.createTransferOrder),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New transfer'),
            )
          : null,
      isEmpty: provider.orders.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.local_shipping_rounded,
        title: 'No transfer orders yet',
        subtitle:
            'A transfer order shows stock while it is on the way from one '
            'place to another.',
        buttonText: canCreate ? 'Make a transfer' : null,
        onButtonPressed: canCreate
            ? () => context.pushAppRoute(AppRoutes.createTransferOrder)
            : null,
      ),
      body: Column(
        children: [
          if (provider.errorMessage != null)
            ProviderErrorBanner(
              message: provider.errorMessage!,
              onDismiss: provider.clearError,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 4),
            child: Row(
              children: [
                Expanded(
                  child: MetricCard(
                    label: 'Units on the way',
                    value: '${provider.unitsInTransit}',
                    icon: Icons.local_shipping_rounded,
                    color: AppTheme.infoColor,
                    dense: true,
                    index: 0,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    label: 'Late',
                    value: '${provider.overdue.length}',
                    icon: Icons.schedule_rounded,
                    color: provider.overdue.isEmpty
                        ? AppTheme.successColor
                        : AppTheme.dangerColor,
                    dense: true,
                    index: 1,
                  ),
                ),
              ],
            ),
          ),
          OrderChips(
            children: [
              FilterChip(
                label: const Text('All'),
                selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null),
              ),
              for (final status in TransferOrderStatus.values)
                FilterChip(
                  label: Text(TransferOrderModel.statusLabelOf(status)),
                  selected: _filter == status,
                  onSelected: (_) => setState(
                    () => _filter = _filter == status ? null : status,
                  ),
                ),
            ],
          ),
          Expanded(
            child: orders.isEmpty
                ? const EmptyStateWidget(
                    icon: Icons.local_shipping_rounded,
                    title: 'Nothing here',
                    subtitle: 'No transfer is in this state now. Tap All.',
                  )
                : RecordList(
                    count: orders.length,
                    top: 4,
                    card: (_, i) => TransferOrderCard(
                      order: orders[i],
                      onTap: () => context.pushAppRoute(
                        AppRoutes.transferOrderDetail,
                        extra: orders[i],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One transfer order, summarised.
class TransferOrderCard extends StatelessWidget {
  const TransferOrderCard({super.key, required this.order, this.onTap});

  final TransferOrderModel order;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, TransferOrderStatus status) =>
      switch (status) {
        TransferOrderStatus.draft => AppTheme.textTer(context),
        TransferOrderStatus.dispatched => AppTheme.info(context),
        TransferOrderStatus.received => AppTheme.success(context),
        TransferOrderStatus.cancelled => AppTheme.danger(context),
      };

  static String routeOf(TransferOrderModel order) =>
      '${order.fromLocation} → ${order.toLocation}';

  /// The first thing that moves. The route is the same on most cards, the goods
  /// are not.
  static Widget pictureOf(TransferOrderModel order, {double size = 44}) =>
      order.lines.isEmpty
      ? ToyBlock(
          icon: Icons.local_shipping_rounded,
          color: AppTheme.infoColor,
          size: size,
        )
      : ProductAvatar(
          look: ProductLook.named(order.lines.first.productName),
          size: size,
        );

  static List<Widget> badgesOf(BuildContext context, TransferOrderModel order) {
    final missing = order.totalDispatched - order.totalReceived;
    return [
      StatusBadge(order.statusLabel, color: statusColor(context, order.status)),
      if (order.isOverdue) StatusBadge('Late', color: AppTheme.danger(context)),
      if (order.hasShortage)
        StatusBadge('$missing missing', color: AppTheme.warning(context)),
    ];
  }

  /// How much is there already, once a first part of it came.
  static Widget? progressOf(TransferOrderModel order) =>
      order.status == TransferOrderStatus.dispatched && order.totalReceived > 0
      ? OrderProgress(
          done: order.totalReceived,
          of: order.totalDispatched,
          words: '${order.totalReceived} of ${order.totalDispatched} received',
        )
      : null;

  /// When it should be there; for what is on the way without a day, how long it
  /// has been gone.
  static String? whenOf(TransferOrderModel order) {
    if (order.status != TransferOrderStatus.dispatched) return null;
    if (order.expectedAt != null) return 'due ${shortDate(order.expectedAt!)}';
    final days = order.daysInTransit;
    return days == null || days == 0 ? null : 'gone ${howMany(days, 'day')}';
  }

  @override
  Widget build(BuildContext context) {
    final others = order.lines.length - 1;
    return RecordCard(
      leading: pictureOf(order),
      title: routeOf(order),
      subtitle: [
        if (order.referenceNumber.isNotEmpty) order.referenceNumber,
        if (order.carrier.isNotEmpty) order.carrier,
        if (order.lines.isNotEmpty)
          '${order.lines.first.productName}'
              '${others > 0 ? ' and $others more' : ''}',
      ].join(', '),
      badges: badgesOf(context, order),
      amount: howMany(order.totalQuantity, 'unit'),
      note: whenOf(order),
      noteColor: order.isOverdue ? AppTheme.danger(context) : null,
      footer: progressOf(order),
      onTap: onTap,
    );
  }
}
