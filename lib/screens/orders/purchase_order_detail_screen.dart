import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/purchase_order_model.dart';
import '../../models/user_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../config/routes.dart';
import '../../models/invoice_model.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/whatsapp_share_ui.dart';
import 'purchase_order_list_screen.dart' show PurchaseOrderCard;
import 'widgets/order_kit.dart';

class PurchaseOrderDetailScreen extends StatelessWidget {
  final String orderId;

  const PurchaseOrderDetailScreen({super.key, required this.orderId});

  @override
  Widget build(BuildContext context) {
    final order = context.watch<PurchaseOrderProvider>().getOrderById(orderId);
    final user = context.watch<AuthProvider>().currentUser;
    if (order == null) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Purchase order')),
        body: NotFoundState(
          icon: Icons.shopping_cart_rounded,
          title: 'Order not found',
          message:
              'This purchase order is not here. Someone may have deleted it.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }

    final symbol = Money.symbolOf(context);
    final linkedInvoice = order.invoiceId.isNotEmpty
        ? context.watch<BillingProvider>().getInvoiceById(order.invoiceId)
        : null;
    final canBill =
        order.invoiceId.isEmpty &&
        context.watch<BillingSettingsProvider>().billingEnabled;
    final canCancel =
        (user?.hasPermission(AppPermissions.cancelPurchaseOrders) ?? false) &&
        order.status != POStatus.received &&
        order.status != POStatus.cancelled;
    final total = Money.withSymbol(symbol, order.totalAmount);
    final day = AppDates.day;
    // A draft or a cancelled order has nothing to come.
    final comes =
        PurchaseOrderCard.isAwaited(order) || order.status == POStatus.received;

    return OrderPage(
      icon: Icons.shopping_cart_rounded,
      title: 'Purchase order',
      number: orderNumber('PO', order.id),
      actions: [
        IconButton(
          icon: const Icon(Icons.chat_rounded),
          tooltip: 'Share on WhatsApp',
          onPressed: () => sharePurchaseOrderOnWhatsApp(context, order),
        ),
        if (order.status == POStatus.draft &&
            (user?.hasPermission(AppPermissions.deletePurchaseOrders) ?? false))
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
        picture: LetterBlock(PurchaseOrderCard.nameOf(order), size: 52),
        title: PurchaseOrderCard.nameOf(order),
        line: PurchaseOrderCard.lineOf(order),
        amount: total,
        badges: [
          StatusBadge(
            order.statusLabel,
            color: PurchaseOrderCard.statusColor(context, order.status),
          ),
        ],
      ),
      goods: OrderGoods(
        lines: [
          for (final item in order.items)
            OrderLine(
              name: item.productName,
              words:
                  '${item.quantity} at ${Money.short(symbol, item.unitPrice)}',
              // Said only while some of it is still to come.
              note: order.status == POStatus.partial
                  ? item.receivedQuantity == 0
                        ? 'Not received yet'
                        : '${item.receivedQuantity} of ${item.quantity} received'
                  : null,
              noteColor: item.receivedQuantity >= item.quantity
                  ? AppTheme.success(context)
                  : AppTheme.warning(context),
              amount: Money.withSymbol(symbol, item.quantity * item.unitPrice),
            ),
        ],
        columns: [
          const OrderColumn.name(),
          const OrderColumn('Ordered', width: 76),
          if (comes) const OrderColumn('Came', width: 76),
          const OrderColumn('Cost of 1', width: 100),
          const OrderColumn('Amount', width: 120),
        ],
        rows: [
          for (final item in order.items)
            [
              OrderName(item.productName),
              FigureCell('${item.quantity}'),
              if (comes)
                FigureCell(
                  '${item.receivedQuantity}',
                  color: item.receivedQuantity >= item.quantity
                      ? AppTheme.success(context)
                      : AppTheme.warning(context),
                ),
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
        ('Made on', day.format(order.createdAt)),
        ('Made by', order.createdByName),
        // While it is awaited, the day stands under the name.
        if (order.status == POStatus.received ||
            order.status == POStatus.cancelled)
          ('Was due', day.format(order.expectedDate)),
        ('Note', order.notes),
      ],
      next: _nextStep(context, order, user),
      more: [
        RowPanel(
          children: [
            AppListRow(
              icon: Icons.chat_rounded,
              accent: AppTheme.successColor,
              title: 'Share on WhatsApp',
              onTap: () => sharePurchaseOrderOnWhatsApp(context, order),
            ),
            if (order.invoiceId.isNotEmpty)
              AppListRow(
                icon: Icons.receipt_rounded,
                title: linkedInvoice?.invoiceNumber.isNotEmpty ?? false
                    ? 'Bill ${linkedInvoice!.invoiceNumber}'
                    : 'Its bill',
                subtitle: 'Open the bill of this order',
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.invoiceDetail,
                  arguments: order.invoiceId,
                ),
              ),
            if (canBill)
              AppListRow(
                icon: Icons.receipt_rounded,
                title: 'Create bill',
                subtitle: 'Write down the supplier\'s bill for this order',
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.createInvoice,
                  arguments: <String, dynamic>{
                    'purchaseOrderId': order.id,
                    'type': InvoiceType.purchase,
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
    PurchaseOrderModel order,
    UserModel? user,
  ) {
    switch (order.status) {
      case POStatus.draft:
        if (user?.hasPermission(AppPermissions.approvePurchaseOrders) ??
            false) {
          return ShimmerButton(
            onPressed: () => _sendOrder(context, order),
            icon: Icons.send_rounded,
            label: 'Send to supplier',
          );
        }
      case POStatus.sent:
      case POStatus.partial:
        if (user?.hasPermission(AppPermissions.receivePurchaseOrders) ??
            false) {
          return ShimmerButton(
            onPressed: () => _showReceiveDialog(context, order),
            icon: Icons.move_to_inbox_rounded,
            label: 'Receive items',
          );
        }
      case POStatus.received:
      case POStatus.cancelled:
        break;
    }
    return null;
  }

  Future<void> _sendOrder(
    BuildContext context,
    PurchaseOrderModel order,
  ) async {
    final updated = order.copyWith(
      status: POStatus.sent,
      updatedAt: DateTime.now(),
    );
    final success = await context.read<PurchaseOrderProvider>().updateOrder(
      updated,
    );
    if (context.mounted && success) {
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Purchase order sent');
    } else if (context.mounted) {
      // Without a reason it was a second tap, while the first is being saved.
      final reason = context.read<PurchaseOrderProvider>().errorMessage;
      if (reason != null) showErrorSnackBar(context, reason);
    }
  }

  Future<void> _showReceiveDialog(
    BuildContext context,
    PurchaseOrderModel order,
  ) async {
    final locations = context.read<SettingsProvider>().locations;
    if (locations.isEmpty) {
      showErrorSnackBar(context, 'Add places in Settings first');
      return;
    }

    // For receiving by the box: lines carry pieces, products know the pack.
    final productsById = {
      for (final p in context.read<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    // Only what is still to come. All of it is filled in, so receiving a
    // complete delivery stays one tap, while a short one can be entered line by
    // line.
    final open = <OrderMoveLine>[
      for (final (i, item) in order.items.indexed)
        if (item.quantity > item.receivedQuantity)
          (
            index: i,
            name: item.productName,
            open: item.quantity - item.receivedQuantity,
            product: productsById[item.productId],
          ),
    ];
    if (open.isEmpty) {
      showInfoSnackBar(context, 'Nothing left to receive.');
      return;
    }

    final result = await showDialog<(String, Map<int, int>)>(
      context: context,
      builder: (_) => OrderMoveDialog(
        title: 'Receive items',
        message:
            'Write how many of each item came. The rest stays on the order.',
        openWords: 'left to come',
        fieldLabel: 'Received',
        confirmLabel: 'Receive',
        places: locations,
        lines: open,
      ),
    );
    if (result == null || !context.mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final success = await context.read<PurchaseOrderProvider>().receiveOrder(
      po: order,
      userId: user.uid,
      userName: user.name,
      location: result.$1,
      receivedByItemIndex: result.$2,
    );

    if (!context.mounted) return;
    if (success) {
      context.read<ProductProvider>().invalidateAnalytics();
      HapticFeedback.mediumImpact();
      final receivedAll = result.$2.entries.every((e) {
        final item = order.items[e.key];
        return e.value >= item.quantity - item.receivedQuantity;
      });
      final coveredEveryLine = result.$2.length == open.length;
      showOrderDone(
        context,
        message: receivedAll && coveredEveryLine
            ? 'Order received'
            : 'Items received',
      );
    } else {
      showErrorSnackBar(
        context,
        context.read<PurchaseOrderProvider>().errorMessage ?? 'Receive failed',
      );
    }
  }

  Future<void> _confirmCancel(
    BuildContext context,
    PurchaseOrderModel order,
  ) async {
    final wasReceived =
        order.status == POStatus.received || order.status == POStatus.partial;
    final message = wasReceived
        ? 'This takes out the stock you received and cancels the order. You '
              'cannot undo this.'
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

    final success = await context.read<PurchaseOrderProvider>().cancelOrder(
      order: order,
      userId: user.uid,
      userName: user.name,
      defaultLocation: defaultLoc,
    );

    if (context.mounted && success) {
      context.read<ProductProvider>().invalidateAnalytics();
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Order cancelled');
    } else if (context.mounted) {
      showErrorSnackBar(
        context,
        context.read<PurchaseOrderProvider>().errorMessage ??
            'Cancellation failed',
      );
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    PurchaseOrderModel order,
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
    final success = await context.read<PurchaseOrderProvider>().deleteOrder(
      order.id,
    );
    if (!context.mounted) return;
    // Both outcomes used to be silent — a successful delete just popped, and a
    // failed one did nothing at all, so the row stayed with no explanation.
    if (success) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Purchase order deleted')),
      );
    } else {
      showErrorSnackBar(
        context,
        context.read<PurchaseOrderProvider>().errorMessage ??
            'Could not delete this order.',
      );
    }
  }
}
