import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/shipment_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/shipment_provider.dart';
import '../../services/database_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart' show FigureCell;
import '../orders/widgets/order_kit.dart';
import '../../widgets/show_sheet.dart';
import 'shipment_list_screen.dart' show ShipmentCard;

/// One shipment: pick it, pack it, send it.
class ShipmentDetailScreen extends StatefulWidget {
  const ShipmentDetailScreen({super.key, required this.shipmentId});

  final String shipmentId;

  @override
  State<ShipmentDetailScreen> createState() => _ShipmentDetailScreenState();
}

class _ShipmentDetailScreenState extends State<ShipmentDetailScreen> {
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

  Future<void> _editPick(ShipmentModel shipment) async {
    final picks = await showSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (_) => _PickSheet(lines: shipment.lines),
    );
    if (picks == null || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<ShipmentProvider>();
    final lines = [
      for (var i = 0; i < shipment.lines.length; i++)
        shipment.lines[i].copyWith(
          pickedQuantity: picks[i],
          // Packing a line you have not picked is not a thing, so packed
          // follows picked down but is set deliberately when packing.
          packedQuantity: picks[i] < shipment.lines[i].packedQuantity
              ? picks[i]
              : shipment.lines[i].packedQuantity,
        ),
    ];

    final ok = await provider.updateShipment(
      shipment.copyWith(
        lines: lines,
        status: ShipmentStatus.picking,
        pickedBy: user?.uid ?? shipment.pickedBy,
        pickedByName: user?.name ?? shipment.pickedByName,
        pickedAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Pick recorded.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not save.');
    }
  }

  Future<void> _pack(ShipmentModel shipment) async {
    final provider = context.read<ShipmentProvider>();
    final ok = await provider.updateShipment(
      shipment.copyWith(
        lines: [
          for (final line in shipment.lines)
            line.copyWith(packedQuantity: line.pickedQuantity),
        ],
        status: ShipmentStatus.packed,
        packedAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Packed and ready to go.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not pack.');
    }
  }

  Future<void> _dispatch(ShipmentModel shipment) async {
    final order = context.read<SalesOrderProvider>().getOrderById(
      shipment.salesOrderId,
    );
    if (order == null) {
      showErrorSnackBar(
        context,
        'The customer order behind this shipment no longer exists.',
      );
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: 'Send this parcel?',
      message:
          'Stock for ${piecesSaid(shipment.totalPacked)} goes out from '
          '${shipment.location}, and the customer order changes. You cannot undo '
          'this here.',
      confirmLabel: 'Send',
      icon: Icons.local_shipping_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!confirmed || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    // The stock moves through the sales order — the one path that consumes this
    // order's reserved holds from the locations they were held at. Only once it
    // has actually moved is the shipment stamped: a repeat attempt dispatches
    // nothing, because the order has no remaining units, and simply re-stamps.
    final moved = await context.read<SalesOrderProvider>().dispatchOrderItems(
      order: order,
      dispatchByItemIndex: shipment.dispatchByOrderIndex,
      userId: user.uid,
      userName: user.name,
      location: shipment.location,
      db: DatabaseService()
        ..setCompanyId(context.read<SettingsProvider>().companyId),
    );

    if (!mounted) return;
    if (!moved) {
      showErrorSnackBar(
        context,
        context.read<SalesOrderProvider>().errorMessage ??
            'Could not send it. Try again.',
      );
      return;
    }

    final provider = context.read<ShipmentProvider>();
    final stamped = await provider.markDispatched(
      shipment: shipment,
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;

    context.read<ProductProvider>().invalidateAnalytics();
    context.read<ProductProvider>().refreshProductsByIds(
      shipment.lines.map((l) => l.productId),
    );
    HapticFeedback.mediumImpact();

    if (stamped) {
      showSuccessSnackBar(context, 'Sent.');
    } else {
      showErrorSnackBar(
        context,
        'The stock went out, but the shipment was not marked. Send it '
        'again. Stock will not go out twice.',
      );
    }
  }

  Future<void> _deliver(ShipmentModel shipment) async {
    final provider = context.read<ShipmentProvider>();
    final ok = await provider.updateShipment(
      shipment.copyWith(
        status: ShipmentStatus.delivered,
        deliveredAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Marked delivered.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not update.');
    }
  }

  Future<void> _cancel(ShipmentModel shipment) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel this shipment?',
      message:
          'These pieces go back to the customer order, so another shipment can '
          'take them.',
      confirmLabel: 'Cancel shipment',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<ShipmentProvider>();
    final ok = await provider.updateShipment(
      shipment.copyWith(
        status: ShipmentStatus.cancelled,
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Shipment cancelled.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not cancel.');
    }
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
    final shipment = provider.byId(widget.shipmentId);

    if (shipment == null) {
      return AppScreenScaffold(
        icon: Icons.inventory_rounded,
        title: 'Shipment',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.inventory_rounded,
          title: 'Shipment not found',
          message: 'It may have been deleted since this link was opened.',
        ),
      );
    }

    final user = context.watch<AuthProvider>().currentUser;
    final canManage =
        user?.hasPermission(AppPermissions.manageShipments) ?? false;
    final canDispatch =
        user?.hasPermission(AppPermissions.dispatchShipments) ?? false;
    final busy = provider.isBusy;
    final onBench = shipment.canEdit;
    final canPack = canManage && shipment.canPack;
    // Packing is next once everything is picked. A box that goes out short can
    // still be packed, from the ordinary button.
    final packNext = canPack && shipment.isFullyPicked;
    final day = AppDates.day;

    return OrderPage(
      icon: Icons.inventory_rounded,
      title: 'Shipment',
      number: shipment.shipmentNumber,
      head: OrderHead(
        picture: LetterBlock(ShipmentCard.nameOf(shipment), size: 56),
        title: ShipmentCard.nameOf(shipment),
        line: [
          if (shipment.location.isNotEmpty) 'From ${shipment.location}',
          howMany(shipment.packageCount, 'package'),
        ].join(', '),
        amount: ShipmentCard.countOf(shipment),
        badges: [
          StatusBadge(
            shipment.statusLabel,
            color: ShipmentCard.statusColor(context, shipment.status),
          ),
        ],
        footer: onBench
            ? OrderProgress(
                done: shipment.totalPicked,
                of: shipment.totalOrdered,
              )
            : null,
      ),
      goods: OrderGoods(
        lines: [
          for (final line in shipment.lines)
            OrderLine(
              name: line.productName,
              words: onBench
                  ? 'Ordered ${line.orderedQuantity}, '
                        'picked ${line.pickedQuantity}'
                  : 'Ordered ${line.orderedQuantity}, '
                        'packed ${line.packedQuantity}',
              note:
                  line.shortPicked == 0 ||
                      shipment.status == ShipmentStatus.cancelled
                  ? null
                  : onBench
                  ? '${line.shortPicked} left to pick'
                  : '${line.shortPicked} missing',
              noteColor: AppTheme.warning(context),
            ),
        ],
        columns: [
          const OrderColumn.name(),
          const OrderColumn('Ordered', width: 84),
          const OrderColumn('Picked', width: 84),
          if (!onBench) const OrderColumn('Packed', width: 84),
          if (shipment.status != ShipmentStatus.cancelled)
            OrderColumn(onBench ? 'Left to pick' : 'Missing', width: 92),
        ],
        rows: [
          for (final line in shipment.lines)
            [
              OrderName(line.productName),
              FigureCell('${line.orderedQuantity}'),
              FigureCell(
                '${line.pickedQuantity}',
                color: line.shortPicked == 0 ? AppTheme.success(context) : null,
              ),
              if (!onBench) FigureCell('${line.packedQuantity}'),
              if (shipment.status != ShipmentStatus.cancelled)
                FigureCell(
                  line.shortPicked == 0 ? null : '${line.shortPicked}',
                  color: AppTheme.warning(context),
                ),
            ],
        ],
      ),
      facts: [
        ('Carrier', shipment.carrier),
        ('Tracking number', shipment.trackingReference),
        if (shipment.weightKg > 0)
          ('Weight', '${plainNumber(shipment.weightKg)} kg'),
        ('Picked by', shipment.pickedByName),
        if (shipment.dispatchedAt != null)
          ('Sent on', day.format(shipment.dispatchedAt!)),
        if (shipment.deliveredAt != null)
          ('Delivered on', day.format(shipment.deliveredAt!)),
        ('Made by', shipment.createdByName),
        ('Note', shipment.notes),
      ],
      next: packNext
          ? ShimmerButton(
              icon: Icons.inventory_2_rounded,
              label: 'Mark packed',
              onPressed: busy ? null : () => _pack(shipment),
            )
          : canManage && onBench
          ? ShimmerButton(
              icon: Icons.edit_note_rounded,
              label: 'Record the pick',
              onPressed: busy ? null : () => _editPick(shipment),
            )
          : canDispatch && shipment.canDispatch
          ? ShimmerButton(
              icon: Icons.local_shipping_rounded,
              label: 'Send',
              onPressed: busy ? null : () => _dispatch(shipment),
            )
          : canManage && shipment.canDeliver
          ? ShimmerButton(
              icon: Icons.task_alt_rounded,
              label: 'Mark delivered',
              onPressed: busy ? null : () => _deliver(shipment),
            )
          : null,
      more: [
        if (packNext)
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_note_rounded),
            label: const Text('Record the pick'),
            onPressed: busy ? null : () => _editPick(shipment),
          ),
        if (canPack && !packNext)
          OutlinedButton.icon(
            icon: const Icon(Icons.inventory_2_rounded),
            label: const Text('Mark packed'),
            onPressed: busy ? null : () => _pack(shipment),
          ),
        if (canManage && shipment.canCancel)
          OutlinedButton.icon(
            icon: const Icon(Icons.cancel_rounded),
            label: const Text('Cancel shipment'),
            onPressed: busy ? null : () => _cancel(shipment),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.danger(context),
            ),
          ),
        if (shipment.status == ShipmentStatus.packed && !canDispatch)
          Text(
            'This shipment is packed. '
            '${context.watch<AuthProvider>().askOwner} to send it.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
      ],
    );
  }
}

/// How many of each were picked. Closes with the numbers, line by line.
class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.lines});

  final List<ShipmentLine> lines;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  // The sheet owns its fields: it is still drawn while it slides away.
  late final List<TextEditingController> _fields = [
    for (final line in widget.lines)
      TextEditingController(text: '${line.pickedQuantity}'),
  ];

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SlideUpSheet(
      title: 'What was picked?',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, line) in widget.lines.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: OrderLine(
                  name: line.productName,
                  words: 'Ordered ${line.orderedQuantity}',
                  trailing: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _fields[i],
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textAlign: TextAlign.center,
                        decoration: slimField('Picked'),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            ShimmerButton(
              onPressed: () => Navigator.pop(context, [
                for (final field in _fields) int.tryParse(field.text) ?? 0,
              ]),
              icon: Icons.check_rounded,
              label: 'Save pick',
            ),
          ],
        ),
      ),
    ),
  );
}
