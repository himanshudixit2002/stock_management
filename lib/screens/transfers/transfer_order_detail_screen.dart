import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../services/database_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart' show FigureCell;
import '../orders/widgets/order_kit.dart';
import 'transfer_order_list_screen.dart' show TransferOrderCard;

/// One transfer: dispatch it, receive it, or cancel it.
class TransferOrderDetailScreen extends StatelessWidget {
  const TransferOrderDetailScreen({super.key, required this.orderId});

  final String orderId;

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
    // Read from the live list rather than holding the model passed in: after a
    // dispatch or receipt the stream has newer line quantities, and rendering
    // the stale copy would show an order that could be received twice.
    final order = provider.byId(orderId);
    if (order == null) {
      return AppScreenScaffold(
        icon: Icons.local_shipping_rounded,
        title: 'Stock transfer',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          title: 'Transfer not found',
          message:
              'Someone may have deleted it, or it is from another business.',
        ),
      );
    }

    final user = context.read<AuthProvider>().currentUser;
    final canDispatch =
        user?.hasPermission(AppPermissions.dispatchTransferOrders) ?? false;
    final canReceive =
        user?.hasPermission(AppPermissions.receiveTransferOrders) ?? false;
    final canEdit =
        user?.hasPermission(AppPermissions.createTransferOrders) ?? false;
    final busy = provider.isBusy;
    final onTheWay = order.status == TransferOrderStatus.dispatched;
    final sent = order.lines.any((l) => l.dispatchedQuantity > 0);
    final time = AppDates.dayTime;

    return OrderPage(
      icon: Icons.local_shipping_rounded,
      title: 'Stock transfer',
      number: order.referenceNumber,
      actions: [
        if (canEdit && order.canEdit)
          IconButton(
            onPressed: () => context.pushAppRoute(
              AppRoutes.createTransferOrder,
              extra: order,
            ),
            icon: const Icon(Icons.edit_rounded),
            tooltip: 'Edit',
          ),
      ],
      head: OrderHead(
        picture: TransferOrderCard.pictureOf(order, size: 52),
        // In words: the letters of a heading have no arrow, and a phone without
        // internet cannot fetch one.
        title: '${order.fromLocation} to ${order.toLocation}',
        line: [
          howMany(order.lines.length, 'item'),
          ?TransferOrderCard.whenOf(order),
        ].join(', '),
        amount: howMany(order.totalQuantity, 'unit'),
        badges: TransferOrderCard.badgesOf(context, order),
        footer: TransferOrderCard.progressOf(order),
      ),
      goods: OrderGoods(
        lines: [
          for (final line in order.lines)
            OrderLine(
              name: line.productName,
              words: line.dispatchedQuantity == 0
                  ? ''
                  : 'Sent ${line.dispatchedQuantity}, '
                        'received ${line.receivedQuantity}',
              note: line.inTransitQuantity == 0
                  ? null
                  : onTheWay
                  ? '${line.inTransitQuantity} on the way'
                  : order.hasShortage
                  ? '${line.inTransitQuantity} missing'
                  : null,
              noteColor: onTheWay
                  ? AppTheme.info(context)
                  : AppTheme.warning(context),
              amount: amountOf(line.quantity, line.unit),
            ),
        ],
        columns: [
          const OrderColumn.name(),
          const OrderColumn('How many', width: 96),
          if (sent) ...[
            const OrderColumn('Sent', width: 72),
            const OrderColumn('Received', width: 80),
            if (onTheWay || order.hasShortage)
              OrderColumn(onTheWay ? 'On the way' : 'Missing', width: 88),
          ],
        ],
        rows: [
          for (final line in order.lines)
            [
              OrderName(line.productName),
              FigureCell(amountOf(line.quantity, line.unit)),
              if (sent) ...[
                FigureCell('${line.dispatchedQuantity}', strong: false),
                FigureCell('${line.receivedQuantity}', strong: false),
                if (onTheWay || order.hasShortage)
                  FigureCell(
                    line.inTransitQuantity == 0
                        ? null
                        : '${line.inTransitQuantity}',
                    color: onTheWay
                        ? AppTheme.info(context)
                        : AppTheme.warning(context),
                  ),
              ],
            ],
        ],
        note: onTheWay
            ? 'Until it is received, this stock is under '
                  '"${DatabaseService.inTransitLocation}".'
            : null,
      ),
      facts: [
        if (order.expectedAt != null)
          ('Expected on', AppDates.day.format(order.expectedAt!)),
        ('Carrier', order.carrier),
        ('Tracking number', order.trackingReference),
        if (order.dispatchedAt != null) ...[
          ('Sent', time.format(order.dispatchedAt!)),
          ('Sent by', order.dispatchedByName),
        ],
        if (order.receivedAt != null) ...[
          ('Received', time.format(order.receivedAt!)),
          ('Received by', order.receivedByName),
        ],
        ('Made by', order.createdByName),
        ('Note', order.notes),
      ],
      next: canDispatch && order.canDispatch
          ? ShimmerButton(
              onPressed: busy ? null : () => _dispatch(context, order),
              icon: Icons.local_shipping_rounded,
              label: 'Dispatch',
            )
          : canReceive && order.canReceive
          ? ShimmerButton(
              onPressed: busy ? null : () => _receive(context, order),
              icon: Icons.move_to_inbox_rounded,
              label: 'Receive',
            )
          : null,
      more: [
        if (order.canCancel)
          OutlinedButton.icon(
            onPressed: busy ? null : () => _cancel(context, order),
            icon: const Icon(Icons.cancel_rounded),
            label: const Text('Cancel transfer'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.danger(context),
            ),
          ),
      ],
    );
  }

  Future<void> _dispatch(BuildContext context, TransferOrderModel order) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Dispatch ${howMany(order.totalQuantity, 'unit')}?',
      message:
          'Stock leaves ${order.fromLocation} now and sits in '
          '"${DatabaseService.inTransitLocation}" until it is received.',
      confirmLabel: 'Dispatch',
      icon: Icons.local_shipping_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!confirmed || !context.mounted) return;
    final provider = context.read<TransferOrderProvider>();
    final ok = await provider.dispatch(
      order: order,
      userId: user.uid,
      userName: user.name,
    );
    if (!context.mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Dispatched.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Dispatch failed.');
    }
  }

  Future<void> _receive(BuildContext context, TransferOrderModel order) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    await showResponsiveBottomSheet<void>(
      context: context,
      maxHeightFactor: 0.9,
      builder: (_) =>
          _ReceiveSheet(order: order, userId: user.uid, userName: user.name),
    );
  }

  Future<void> _cancel(BuildContext context, TransferOrderModel order) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel this transfer?',
      message: order.totalInTransit > 0
          ? 'What is on the way (${howMany(order.totalInTransit, 'unit')}) goes '
                'back to ${order.fromLocation}.'
          : 'The draft is marked cancelled. No stock moves.',
      confirmLabel: 'Cancel transfer',
    );
    if (!confirmed || !context.mounted) return;
    final provider = context.read<TransferOrderProvider>();
    final ok = await provider.cancel(
      order: order,
      userId: user.uid,
      userName: user.name,
    );
    if (!context.mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Transfer cancelled.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Cancel failed.');
    }
  }
}

/// Books in-transit units into the destination, line by line.
class _ReceiveSheet extends StatefulWidget {
  const _ReceiveSheet({
    required this.order,
    required this.userId,
    required this.userName,
  });

  final TransferOrderModel order;
  final String userId;
  final String userName;

  @override
  State<_ReceiveSheet> createState() => _ReceiveSheetState();
}

class _ReceiveSheetState extends State<_ReceiveSheet> {
  late final Map<String, TextEditingController> _controllers = {
    for (final line in widget.order.lines)
      if (line.inTransitQuantity > 0)
        line.productId: TextEditingController(
          text: '${line.inTransitQuantity}',
        ),
  };
  bool _closeShort = false;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, int> get _quantities => {
    for (final entry in _controllers.entries)
      entry.key: int.tryParse(entry.value.text.trim()) ?? 0,
  };

  Future<void> _submit() async {
    final provider = context.read<TransferOrderProvider>();
    final ok = await provider.receive(
      order: widget.order,
      quantities: _quantities,
      userId: widget.userId,
      userName: widget.userName,
      closeShort: _closeShort,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Received into ${widget.order.toLocation}.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Receipt failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<TransferOrderProvider>().isBusy;
    final total = _quantities.values.fold(0, (acc, v) => acc + v);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: 'Receive into ${widget.order.toLocation}',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in widget.order.lines)
                if (line.inTransitQuantity > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: OrderLine(
                      name: line.productName,
                      words:
                          '${amountOf(line.inTransitQuantity, line.unit)} on '
                          'the way',
                      trailing: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: SizedBox(
                          width: 100,
                          child: TextField(
                            controller: _controllers[line.productId],
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign: TextAlign.center,
                            decoration: slimField('Received'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ),
                    ),
                  ),
              // The tap shows on the nearest Material, which is behind the
              // colour of the sheet.
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _closeShort,
                  onChanged: (value) =>
                      setState(() => _closeShort = value ?? false),
                  title: const Text('No more will come'),
                  subtitle: const Text(
                    'Anything that did not come is shown as missing.',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ShimmerButton(
                onPressed: busy || (total == 0 && !_closeShort)
                    ? null
                    : _submit,
                icon: Icons.check_rounded,
                label: busy ? 'Saving…' : 'Receive ${howMany(total, 'unit')}',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
