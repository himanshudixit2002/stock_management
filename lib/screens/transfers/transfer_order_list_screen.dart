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
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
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
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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

    final desk = Desk.of(context);
    // Only a computer has the search, so only there it may leave something out.
    final typed = desk ? _search.text : '';
    final orders = [
      for (final o in provider.orders)
        if (_filter == null || o.status == _filter)
          if (orderFound(typed, [
            TransferOrderCard.routeOf(o),
            o.referenceNumber,
            o.carrier,
            o.trackingReference,
            for (final line in o.lines) line.productName,
          ]))
            o,
    ];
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
          if (!desk)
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
          OrderListTools(
            search: OrderSearch(
              controller: _search,
              hint: 'Search product, place or number',
              onChanged: (_) => setState(() {}),
            ),
            chips: [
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
            child: OrderRecords<TransferOrderModel>(
              records: orders,
              columns: _columns,
              idOf: (o) => o.id,
              onOpen: _open,
              card: (_, o) =>
                  TransferOrderCard(order: o, onTap: () => _open(o)),
              figures: OrderFigures([
                ('Units on the way', '${provider.unitsInTransit}', null),
                (
                  'Late',
                  '${provider.overdue.length}',
                  provider.overdue.isEmpty ? null : AppTheme.danger(context),
                ),
              ]),
              nothing: typed.isEmpty
                  ? const EmptyStateWidget(
                      icon: Icons.local_shipping_rounded,
                      title: 'Nothing here',
                      subtitle: 'No transfer is in this state now. Tap All.',
                    )
                  : const EmptyStateWidget(
                      icon: Icons.search_off_rounded,
                      title: 'Nothing found',
                      subtitle: 'Try other words, or tap All.',
                    ),
            ),
          ),
        ],
      ),
    );
  }

  void _open(TransferOrderModel order) => openRecord(
    context,
    AppRoutes.transferOrderDetail,
    arguments: order,
    id: order.id,
  );

  // The goods come first: the way is the same on most of them.
  static final List<RecordColumn<TransferOrderModel>> _columns = [
    RecordColumn(
      'Items',
      flex: 3,
      by: (o) => TransferOrderCard.goodsOf(o).toLowerCase(),
      cell: (context, o) => NameCell(
        o.lines.isEmpty ? 'No items' : TransferOrderCard.goodsOf(o),
        picture: TransferOrderCard.pictureOf(o, size: 36),
        line: Records.roomFor(context, 900)
            ? null
            : TransferOrderCard.routeOf(o),
      ),
    ),
    RecordColumn(
      'From',
      width: 124,
      from: 900,
      by: (o) => o.fromLocation.toLowerCase(),
      cell: (_, o) => TextCell(o.fromLocation),
    ),
    RecordColumn(
      'To',
      width: 124,
      from: 900,
      by: (o) => o.toLocation.toLowerCase(),
      cell: (_, o) => TextCell(o.toLocation),
    ),
    RecordColumn(
      'Number',
      width: 96,
      from: 1100,
      by: (o) => o.referenceNumber.isEmpty ? null : o.referenceNumber,
      cell: (_, o) => TextCell(o.referenceNumber),
    ),
    RecordColumn(
      'Came',
      width: 100,
      from: 1000,
      by: (o) => OrderProgressCell.part(
        o.totalReceived,
        o.totalDispatched,
        waiting: o.status == TransferOrderStatus.dispatched,
      ),
      cell: (_, o) => OrderProgressCell(
        done: o.totalReceived,
        of: o.totalDispatched,
        waiting: o.status == TransferOrderStatus.dispatched,
      ),
    ),
    RecordColumn(
      'Expected',
      width: 100,
      from: 600,
      by: (o) => o.expectedAt,
      cell: (context, o) => TextCell(
        o.expectedAt == null
            ? TransferOrderCard.whenOf(o) ?? ''
            : AppDates.day.format(o.expectedAt!),
        color: o.isOverdue ? AppTheme.danger(context) : null,
      ),
    ),
    RecordColumn(
      'Carrier',
      width: 140,
      from: 1250,
      by: (o) => o.carrier.isEmpty ? null : o.carrier.toLowerCase(),
      cell: (_, o) => TextCell(o.carrier),
    ),
    RecordColumn(
      'Made by',
      width: 130,
      from: 1400,
      by: (o) => o.createdByName.toLowerCase(),
      cell: (_, o) => TextCell(o.createdByName),
    ),
    RecordColumn(
      'State',
      width: 106,
      by: (o) => o.status.index,
      // The one that says most: late, or something missing.
      cell: (context, o) => TransferOrderCard.badgesOf(context, o).last,
    ),
    RecordColumn(
      'Units',
      width: 64,
      end: true,
      by: (o) => o.totalQuantity,
      cell: (_, o) => FigureCell('${o.totalQuantity}'),
    ),
  ];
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

  /// "Masala Chai 250g and 2 more".
  static String goodsOf(TransferOrderModel order) {
    if (order.lines.isEmpty) return '';
    final others = order.lines.length - 1;
    return '${order.lines.first.productName}'
        '${others > 0 ? ' and $others more' : ''}';
  }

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
    return RecordCard(
      leading: pictureOf(order),
      title: routeOf(order),
      subtitle: [
        if (order.referenceNumber.isNotEmpty) order.referenceNumber,
        if (order.carrier.isNotEmpty) order.carrier,
        if (order.lines.isNotEmpty) goodsOf(order),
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
