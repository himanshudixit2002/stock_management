import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/shipment_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/shipment_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../orders/widgets/order_kit.dart';

/// Everything being picked, packed or shipped.
class ShipmentListScreen extends StatefulWidget {
  const ShipmentListScreen({super.key});

  @override
  State<ShipmentListScreen> createState() => _ShipmentListScreenState();
}

class _ShipmentListScreenState extends State<ShipmentListScreen> {
  ShipmentStatus? _filter;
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
        context.read<ShipmentProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewShipments,
      featureName: 'Shipments',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<ShipmentProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageShipments) ?? false,
    );

    final desk = Desk.of(context);
    // Only a computer has the search, so only there it may leave something out.
    final typed = desk ? _search.text : '';
    final shipments = [
      for (final s in provider.shipments)
        if (_filter == null || s.status == _filter)
          if (orderFound(typed, [
            ShipmentCard.nameOf(s),
            s.shipmentNumber,
            orderNumber('SO', s.salesOrderId),
            s.carrier,
            s.trackingReference,
          ]))
            s,
    ];
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.inventory_rounded,
      title: 'Pack and send',
      subtitle: [
        '${provider.open.length} open',
        if (provider.inTransit.isNotEmpty)
          '${provider.inTransit.length} on the way',
      ].join(', '),
      isLoading: provider.isLoading && provider.shipments.isEmpty,
      floatingActionButton: canManage && provider.shipments.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.createShipment),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New shipment'),
            )
          : null,
      isEmpty: provider.shipments.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.inventory_rounded,
        title: 'Nothing on the packing bench',
        subtitle:
            'A shipment shows what you really picked and packed for an order, '
            'so you catch a mistake before the customer does.',
        buttonText: canManage ? 'Make a shipment' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.createShipment)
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
                      label: 'To pick',
                      value: '${provider.toPick.length}',
                      icon: Icons.playlist_add_check_rounded,
                      color: AppTheme.warningColor,
                      dense: true,
                      index: 0,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricCard(
                      label: 'Ready to go',
                      value: '${provider.readyToDispatch.length}',
                      icon: Icons.local_shipping_rounded,
                      color: AppTheme.successColor,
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
              hint: 'Search name, number or carrier',
              onChanged: (_) => setState(() {}),
            ),
            chips: [
              FilterChip(
                label: const Text('All'),
                selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null),
              ),
              for (final status in ShipmentStatus.values)
                FilterChip(
                  label: Text(ShipmentModel.statusLabelOf(status)),
                  selected: _filter == status,
                  onSelected: (_) => setState(
                    () => _filter = _filter == status ? null : status,
                  ),
                ),
            ],
          ),
          Expanded(
            child: OrderRecords<ShipmentModel>(
              records: shipments,
              columns: _columns,
              idOf: (s) => s.id,
              onOpen: _open,
              card: (_, s) => ShipmentCard(shipment: s, onTap: () => _open(s)),
              figures: OrderFigures([
                (
                  'To pick',
                  '${provider.toPick.length}',
                  provider.toPick.isEmpty ? null : AppTheme.warning(context),
                ),
                (
                  'Ready to go',
                  '${provider.readyToDispatch.length}',
                  provider.readyToDispatch.isEmpty
                      ? null
                      : AppTheme.success(context),
                ),
                ('On the way', '${provider.inTransit.length}', null),
              ]),
              nothing: typed.isEmpty
                  ? const EmptyStateWidget(
                      icon: Icons.inventory_rounded,
                      title: 'Nothing here',
                      subtitle: 'No shipment is in this state now. Tap All.',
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

  void _open(ShipmentModel shipment) => openRecord(
    context,
    AppRoutes.shipmentDetail,
    arguments: shipment.id,
    id: shipment.id,
  );

  static final List<RecordColumn<ShipmentModel>> _columns = [
    RecordColumn(
      'Customer',
      flex: 3,
      by: (s) => ShipmentCard.nameOf(s).toLowerCase(),
      cell: (context, s) => NameCell(
        ShipmentCard.nameOf(s),
        picture: LetterBlock(ShipmentCard.nameOf(s), size: 40),
        line: Records.roomFor(context, 740) ? null : s.shipmentNumber,
      ),
    ),
    RecordColumn(
      'Number',
      width: 104,
      from: 740,
      by: (s) => s.shipmentNumber,
      cell: (_, s) => TextCell(s.shipmentNumber),
    ),
    RecordColumn(
      'Order',
      width: 100,
      from: 1180,
      by: (s) => orderNumber('SO', s.salesOrderId),
      cell: (_, s) => TextCell(
        s.salesOrderId.isEmpty ? '' : orderNumber('SO', s.salesOrderId),
      ),
    ),
    RecordColumn(
      'From',
      width: 116,
      from: 900,
      by: (s) => s.location.toLowerCase(),
      cell: (_, s) => TextCell(s.location),
    ),
    RecordColumn(
      'Picked',
      width: 100,
      from: 600,
      by: (s) => OrderProgressCell.part(
        s.totalPicked,
        s.totalOrdered,
        waiting: s.canEdit,
      ),
      cell: (_, s) => OrderProgressCell(
        done: s.totalPicked,
        of: s.totalOrdered,
        waiting: s.canEdit,
      ),
    ),
    RecordColumn(
      'Sent',
      width: 100,
      from: 860,
      by: (s) => s.dispatchedAt,
      cell: (_, s) => TextCell(
        s.dispatchedAt == null ? '' : AppDates.day.format(s.dispatchedAt!),
      ),
    ),
    // Whom to call when a customer asks where it is.
    RecordColumn(
      'Carrier',
      width: 140,
      from: 1040,
      by: (s) => s.carrier.isEmpty ? null : s.carrier.toLowerCase(),
      cell: (_, s) => TextCell(s.carrier),
    ),
    RecordColumn(
      'Tracking number',
      width: 150,
      from: 1400,
      by: (s) => s.trackingReference.isEmpty ? null : s.trackingReference,
      cell: (_, s) => TextCell(s.trackingReference),
    ),
    RecordColumn(
      'State',
      width: 110,
      by: (s) => s.status.index,
      cell: (context, s) => StatusBadge(
        s.statusLabel,
        color: ShipmentCard.statusColor(context, s.status),
      ),
    ),
  ];
}

/// One shipment, summarised.
class ShipmentCard extends StatelessWidget {
  const ShipmentCard({super.key, required this.shipment, this.onTap});

  final ShipmentModel shipment;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, ShipmentStatus status) =>
      switch (status) {
        ShipmentStatus.draft => AppTheme.textTer(context),
        ShipmentStatus.picking => AppTheme.warning(context),
        ShipmentStatus.packed => AppTheme.info(context),
        ShipmentStatus.dispatched => AppTheme.violet(context),
        ShipmentStatus.delivered => AppTheme.success(context),
        ShipmentStatus.cancelled => AppTheme.danger(context),
      };

  static String nameOf(ShipmentModel shipment) => shipment.customerName.isEmpty
      ? 'Customer without a name'
      : shipment.customerName;

  /// "30 of 48 picked" while it is on the bench, "46 units" once it is closed.
  static String countOf(ShipmentModel shipment) => shipment.canEdit
      ? '${shipment.totalPicked} of ${shipment.totalOrdered} picked'
      : piecesSaid(
          shipment.totalPacked > 0
              ? shipment.totalPacked
              : shipment.totalOrdered,
        );

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: LetterBlock(nameOf(shipment)),
    title: nameOf(shipment),
    subtitle: [
      if (shipment.shipmentNumber.isNotEmpty) shipment.shipmentNumber,
      countOf(shipment),
      if (shipment.dispatchedAt != null)
        'sent ${shortDate(shipment.dispatchedAt!)}'
      else if (shipment.location.isNotEmpty)
        shipment.location,
      // Whom to call when a customer asks where it is.
      if (shipment.carrier.isNotEmpty) shipment.carrier,
    ].join(', '),
    badges: [
      StatusBadge(
        shipment.statusLabel,
        color: statusColor(context, shipment.status),
      ),
    ],
    footer: shipment.canEdit
        ? OrderProgress(done: shipment.totalPicked, of: shipment.totalOrdered)
        : null,
    onTap: onTap,
  );
}
