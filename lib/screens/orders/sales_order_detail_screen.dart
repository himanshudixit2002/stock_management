import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/sales_order_model.dart';
import '../../models/stock_hold_model.dart';
import '../../models/user_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/database_service.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import 'sales_order_list_screen.dart' show SalesOrderCard;
import 'widgets/order_kit.dart';

class SalesOrderDetailScreen extends StatelessWidget {
  final String orderId;

  const SalesOrderDetailScreen({super.key, required this.orderId});

  @override
  Widget build(BuildContext context) {
    final order = context.watch<SalesOrderProvider>().getOrderById(orderId);
    final user = context.watch<AuthProvider>().currentUser;
    if (order == null) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Sales order')),
        body: NotFoundState(
          icon: Icons.receipt_long_rounded,
          title: 'Order not found',
          message: 'This sales order is not here. Someone may have deleted it.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }

    final symbol = Money.symbolOf(context);
    final linkedInvoice = order.invoiceId.isNotEmpty
        ? context.watch<BillingProvider>().getInvoiceById(order.invoiceId)
        : null;
    final orderHolds = context
        .watch<StockProvider>()
        .activeHolds
        .where(
          (hold) =>
              hold.sourceType == StockHoldSourceType.salesOrder &&
              hold.sourceId == order.id,
        )
        .toList();
    final heldQty = orderHolds.fold<int>(
      0,
      (sum, hold) => sum + hold.remainingQuantity,
    );

    final canCancel =
        (user?.hasPermission(AppPermissions.cancelSalesOrders) ?? false) &&
        order.status != SOStatus.delivered &&
        order.status != SOStatus.cancelled;

    // Picking and packing is a separate document from dispatching, and this is
    // where somebody stands when they decide to raise one. The shipment does
    // not move stock itself — dispatching it calls the same path the Dispatch
    // button does.
    final canShip =
        (user?.hasPermission(AppPermissions.manageShipments) ?? false) &&
        (order.status == SOStatus.confirmed ||
            order.status == SOStatus.dispatched) &&
        order.remainingUnits > 0;
    final total = Money.withSymbol(symbol, order.totalAmount);

    // For the table of a computer. Whether it can be sent is asked before it is.
    final open =
        order.status == SOStatus.draft || order.status == SOStatus.confirmed;
    final stock = {
      if (open)
        for (final p in context.watch<ProductProvider>().analyticsProducts)
          p.id: p.quantity,
    };
    final sent =
        order.dispatchedUnits > 0 || order.status == SOStatus.confirmed;
    final cameBack = order.items.any((i) => i.returnedQuantity > 0);

    return OrderPage(
      icon: Icons.receipt_long_rounded,
      title: 'Sales order',
      number: orderNumber('SO', order.id),
      actions: [
        if (order.status == SOStatus.draft &&
            (user?.hasPermission(AppPermissions.deleteSalesOrders) ?? false))
          IconButton(
            icon: Icon(
              Icons.delete_outline_rounded,
              color: AppTheme.danger(context),
            ),
            tooltip: 'Delete order',
            onPressed: () => _confirmDelete(context, order),
          ),
      ],
      head: OrderHead(
        picture: LetterBlock(SalesOrderCard.nameOf(order), size: 52),
        title: SalesOrderCard.nameOf(order),
        line: SalesOrderCard.lineOf(order),
        amount: total,
        badges: SalesOrderCard.badgesOf(context, order, heldQty),
        footer: order.isPartiallyDispatched
            ? OrderProgress(
                done: order.dispatchedUnits,
                of: order.totalUnits,
                words: '${order.dispatchedUnits} of ${order.totalUnits} sent',
              )
            : null,
      ),
      goods: OrderGoods(
        lines: [
          for (final item in order.items)
            OrderLine(
              name: item.productName,
              words: [
                '${item.quantity} at ${Money.short(symbol, item.unitPrice)}',
                if (item.returnedQuantity > 0)
                  '${item.returnedQuantity} came back',
              ].join(', '),
              // Said only while some of it is sent and some is not. On a
              // cancelled order nothing is left to send.
              note: !order.isPartiallyDispatched
                  ? null
                  : item.remainingToDispatch == 0
                  ? 'All sent'
                  : order.status == SOStatus.cancelled
                  ? '${item.dispatchedQuantity} sent'
                  : '${item.remainingToDispatch} left to send',
              noteColor: item.remainingToDispatch == 0
                  ? AppTheme.success(context)
                  : AppTheme.warning(context),
              amount: Money.withSymbol(symbol, item.quantity * item.unitPrice),
            ),
        ],
        columns: [
          const OrderColumn.name(),
          const OrderColumn('Ordered', width: 76),
          if (open) const OrderColumn('In stock', width: 76, from: 600),
          if (sent) const OrderColumn('Sent', width: 76),
          if (cameBack) const OrderColumn('Came back', width: 80, from: 660),
          const OrderColumn('Price of 1', width: 100),
          const OrderColumn('Amount', width: 120),
        ],
        rows: [
          for (final item in order.items)
            [
              OrderName(item.productName),
              FigureCell('${item.quantity}'),
              if (open)
                FigureCell(
                  stock[item.productId]?.toString(),
                  strong: false,
                  color: (stock[item.productId] ?? 0) < item.remainingToDispatch
                      ? AppTheme.danger(context)
                      : null,
                ),
              if (sent)
                FigureCell(
                  '${item.dispatchedQuantity}',
                  color: item.remainingToDispatch == 0
                      ? AppTheme.success(context)
                      : AppTheme.warning(context),
                ),
              if (cameBack)
                FigureCell('${item.returnedQuantity}', strong: false),
              FigureCell(
                Money.withSymbol(symbol, item.unitPrice),
                strong: false,
              ),
              FigureCell(
                Money.withSymbol(symbol, item.quantity * item.unitPrice),
              ),
            ],
        ],
        sums: [OrderSum('Total', total, strong: true)],
      ),
      facts: [
        ('Made on', AppDates.day.format(order.createdAt)),
        ('Made by', order.createdByName),
        ('Note', order.notes),
      ],
      next: _nextStep(context, order, user),
      more: [
        RowPanel(
          children: [
            if (canShip)
              AppListRow(
                icon: Icons.inventory_rounded,
                accent: AppTheme.violetColor,
                title: 'Pick and pack',
                subtitle:
                    '${howMany(order.remainingUnits, 'unit')} left to send',
                onTap: () => context.pushAppRoute(
                  AppRoutes.createShipment,
                  extra: order.id,
                ),
              ),
            if (order.invoiceId.isNotEmpty)
              AppListRow(
                icon: Icons.receipt_rounded,
                title: linkedInvoice?.invoiceNumber.isNotEmpty ?? false
                    ? 'Invoice ${linkedInvoice!.invoiceNumber}'
                    : 'Its invoice',
                subtitle: 'Open the invoice of this order',
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.invoiceDetail,
                  arguments: order.invoiceId,
                ),
              )
            else
              AppListRow(
                icon: Icons.receipt_rounded,
                title: 'Create invoice',
                subtitle: 'Make the bill for this order',
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.createInvoice,
                  arguments: <String, dynamic>{
                    'salesOrderId': order.id,
                    'type': InvoiceType.sales,
                  },
                ),
              ),
          ],
        ),
        if (canCancel)
          OutlinedButton.icon(
            onPressed: () => _confirmCancel(context, order),
            icon: const Icon(Icons.cancel_rounded),
            label: const Text('Cancel order'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.danger(context),
            ),
          ),
      ],
    );
  }

  Widget? _nextStep(
    BuildContext context,
    SalesOrderModel order,
    UserModel? user,
  ) {
    switch (order.status) {
      case SOStatus.draft:
        if (user?.hasPermission(AppPermissions.confirmSalesOrders) ?? false) {
          return ShimmerButton(
            onPressed: () => _confirmOrder(context, order),
            icon: Icons.check_rounded,
            label: 'Confirm order',
          );
        }
      case SOStatus.confirmed:
        if (user?.hasPermission(AppPermissions.dispatchSalesOrders) ?? false) {
          return ShimmerButton(
            onPressed: () => _showDispatchDialog(context, order),
            icon: Icons.local_shipping_rounded,
            label: 'Dispatch',
          );
        }
      case SOStatus.dispatched:
        if (user?.hasPermission(AppPermissions.deliverSalesOrders) ?? false) {
          return ShimmerButton(
            onPressed: () => _deliverOrder(context, order),
            icon: Icons.check_circle_rounded,
            label: 'Mark delivered',
          );
        }
      case SOStatus.delivered:
      case SOStatus.cancelled:
        break;
    }
    return null;
  }

  /// Why a step did not work: mostly there is not enough stock to keep aside.
  /// Without a reason it was only a second tap, while the first is being saved.
  static void _sayWhy(BuildContext context) {
    final reason = context.read<SalesOrderProvider>().errorMessage;
    if (reason != null) showErrorSnackBar(context, reason);
  }

  Future<void> _confirmOrder(
    BuildContext context,
    SalesOrderModel order,
  ) async {
    final updated = order.copyWith(
      status: SOStatus.confirmed,
      updatedAt: DateTime.now(),
    );
    final locations = context.read<SettingsProvider>().locations;
    final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';
    final success = await context.read<SalesOrderProvider>().updateOrder(
      updated,
      defaultLocation: defaultLoc,
    );
    if (context.mounted && success) {
      context.read<ProductProvider>().refreshProductsByIds(
        order.items.map((e) => e.productId),
      );
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Order confirmed');
    } else if (context.mounted) {
      _sayWhy(context);
    }
  }

  Future<void> _showDispatchDialog(
    BuildContext context,
    SalesOrderModel order,
  ) async {
    final locations = context.read<SettingsProvider>().locations;
    if (locations.isEmpty) {
      showErrorSnackBar(context, 'Add places in Settings first');
      return;
    }

    // For dispatching by the box: lines carry pieces, products know the pack.
    final productsById = {
      for (final p in context.read<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    // Only what is still to be sent. All of it is filled in, and each line can
    // be made less for a partial dispatch.
    final open = <OrderMoveLine>[
      for (final (i, item) in order.items.indexed)
        if (item.remainingToDispatch > 0)
          (
            index: i,
            name: item.productName,
            open: item.remainingToDispatch,
            product: productsById[item.productId],
          ),
    ];
    if (open.isEmpty) {
      showInfoSnackBar(context, 'Nothing is left to send.');
      return;
    }

    final result = await showDialog<(String, Map<int, int>)>(
      context: context,
      builder: (_) => OrderMoveDialog(
        title: 'Dispatch items',
        message:
            'Choose the place, then how many of each item to send now. The '
            'rest stays kept aside.',
        openWords: 'left to send',
        fieldLabel: 'Send now',
        confirmLabel: 'Dispatch',
        places: locations,
        lines: open,
      ),
    );

    if (result == null || !context.mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final success = await context.read<SalesOrderProvider>().dispatchOrderItems(
      order: order,
      dispatchByItemIndex: result.$2,
      userId: user.uid,
      userName: user.name,
      location: result.$1,
      db: DatabaseService()
        ..setCompanyId(context.read<SettingsProvider>().companyId),
    );

    if (context.mounted && success) {
      context.read<ProductProvider>().invalidateAnalytics();
      context.read<ProductProvider>().refreshProductsByIds(
        order.items.map((e) => e.productId),
      );
      HapticFeedback.mediumImpact();
      final updated = context.read<SalesOrderProvider>().getOrderById(order.id);
      showOrderDone(
        context,
        message: (updated?.isFullyDispatched ?? true)
            ? 'Order dispatched'
            : 'Items dispatched',
      );
    } else if (context.mounted) {
      showErrorSnackBar(
        context,
        context.read<SalesOrderProvider>().errorMessage ?? 'Dispatch failed',
      );
    }
  }

  Future<void> _deliverOrder(
    BuildContext context,
    SalesOrderModel order,
  ) async {
    final updated = order.copyWith(
      status: SOStatus.delivered,
      updatedAt: DateTime.now(),
    );
    final locations = context.read<SettingsProvider>().locations;
    final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';
    final success = await context.read<SalesOrderProvider>().updateOrder(
      updated,
      defaultLocation: defaultLoc,
    );
    if (context.mounted && success) {
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Order delivered');
    } else if (context.mounted) {
      _sayWhy(context);
    }
  }

  Future<void> _confirmCancel(
    BuildContext context,
    SalesOrderModel order,
  ) async {
    final wasDispatched = order.status == SOStatus.dispatched;
    final message = wasDispatched
        ? 'This puts back the stock you sent and cancels the order. You '
              'cannot undo this.'
        : order.dispatchedUnits > 0
        ? 'This will cancel the order. The '
              '${howMany(order.dispatchedUnits, 'unit')} you already sent '
              '${order.dispatchedUnits == 1 ? 'does' : 'do'} not come back '
              'into stock. You cannot undo this.'
        : 'This will cancel the order. You cannot undo this.';

    final confirm = await showConfirmDialog(
      context,
      title: 'Cancel this order?',
      message: message,
      confirmLabel: 'Yes, cancel it',
    );
    if (!confirm || !context.mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final locations = context.read<SettingsProvider>().locations;
    final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';

    final success = await context.read<SalesOrderProvider>().cancelOrder(
      order: order,
      userId: user.uid,
      userName: user.name,
      defaultLocation: defaultLoc,
    );

    if (context.mounted && success) {
      context.read<ProductProvider>().invalidateAnalytics();
      context.read<ProductProvider>().refreshProductsByIds(
        order.items.map((e) => e.productId),
      );
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Order cancelled');
    } else if (context.mounted) {
      showErrorSnackBar(
        context,
        context.read<SalesOrderProvider>().errorMessage ??
            'Cancellation failed',
      );
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    SalesOrderModel order,
  ) async {
    final confirm = await showConfirmDialog(
      context,
      title: 'Delete this order?',
      message: 'You cannot undo this.',
    );
    if (!confirm || !context.mounted) return;
    // Captured before the await: the messenger has to outlive this route,
    // because a successful delete pops it.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final success = await context.read<SalesOrderProvider>().deleteOrder(
      order.id,
    );
    if (!context.mounted) return;
    // Both outcomes used to be silent — a successful delete just popped, and a
    // failed one did nothing at all, so the row stayed with no explanation.
    if (success) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Sales order deleted')),
      );
    } else {
      showErrorSnackBar(
        context,
        context.read<SalesOrderProvider>().errorMessage ??
            'Could not delete this order.',
      );
    }
  }
}
