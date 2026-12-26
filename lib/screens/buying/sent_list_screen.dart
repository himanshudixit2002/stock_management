import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/buying/slip_paper.dart';
import '../../widgets/buying/supplier_slip.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../orders/widgets/order_kit.dart' show orderNumber;
import 'order_words.dart';
import 'slip_screen.dart';
import 'somebody_else.dart';
import 'widgets/answer_line.dart' show eachWords;

/// A list that was sent: what was asked, what came of it, and the next step.
class SentListScreen extends StatelessWidget {
  const SentListScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context) {
    final orders = context.watch<PurchaseOrderProvider>();
    final order = orders.getOrderById(orderId);
    if (order == null) {
      return PageScaffold(
        appBar: AppBar(title: const Text('List')),
        body: NotFoundState(
          icon: Icons.shopping_cart_rounded,
          title: 'This list is not here',
          message: 'Someone may have deleted it.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }
    // Not sent yet: then it is a part of the open list of that supplier.
    if (order.status == POStatus.draft && order.vendorId.isNotEmpty) {
      return SlipScreen(supplierId: order.vendorId);
    }
    return _SentList(order: order);
  }
}

class _SentList extends StatelessWidget {
  const _SentList({required this.order});

  final PurchaseOrderModel order;

  bool get _waiting =>
      order.status == POStatus.sent || order.status == POStatus.partial;
  bool get _someCame => order.items.any((line) => line.receivedQuantity > 0);

  /// It came through "Goods came in", so that is where it goes back as well, with
  /// its prices and its bill.
  bool get _cameWithDelivery => _someCame && order.deliveryId.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final rights = BuyRights.of(context);
    final user = context.watch<AuthProvider>().currentUser;
    final products = context.watch<ProductProvider>();
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);
    final bill = order.invoiceId.isEmpty
        ? null
        : context.watch<BillingProvider>().getInvoiceById(order.invoiceId);
    final mayBill =
        order.invoiceId.isEmpty &&
        order.status != POStatus.cancelled &&
        order.status != POStatus.draft &&
        rights.changeOrders &&
        rights.seesCosts &&
        (user?.hasPermission(AppPermissions.createInvoices) ?? false) &&
        context.watch<BillingSettingsProvider>().billingEnabled &&
        pageIsOpen(context, AppRoutes.createInvoice);
    final takesIn = rights.takeIn && pageIsOpen(context, AppRoutes.goodsIn);
    final late = _waiting && AppDates.isOver(order.expectedDate);
    final twoSides = FormSides.fitsIn(context);
    final next = _waiting && takesIn
        ? ShimmerButton(
            label: _someCame ? 'The rest came' : 'It came',
            icon: Icons.move_to_inbox_rounded,
            onPressed: () => openGoodsOf(context, order),
          )
        : null;

    final rows = <Widget>[
      if (_cameWithDelivery &&
          rights.takeIn &&
          pageIsOpen(context, AppRoutes.goodsCame))
        AppListRow(
          icon: Icons.local_shipping_rounded,
          accent: AppTheme.successColor,
          title: 'What came',
          subtitle: 'Look at it, or take it back',
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.goodsCame,
            arguments: order.deliveryId,
          ),
        ),
      if (_waiting && rights.changeOrders)
        AppListRow(
          icon: Icons.content_paste_rounded,
          title: 'Paste their answer',
          subtitle: order.answeredAt == null
              ? 'What they do not have, and what costs more now'
              : 'They wrote something else',
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.supplierAnswer,
            arguments: order.id,
          ),
        ),
      if (_waiting && rights.send)
        AppListRow(
          icon: Icons.chat_rounded,
          accent: AppTheme.successColor,
          title: 'Send it again',
          subtitle: 'The same list, with the same numbers',
          onTap: () => _sendAgain(context),
        ),
      if (order.status == POStatus.partial && rights.changeOrders)
        AppListRow(
          icon: Icons.done_all_rounded,
          title: 'The rest is not coming',
          subtitle: 'It goes back on your list if you still need it',
          onTap: () => _closeRest(context),
        ),
      if (order.status == POStatus.sent &&
          !_someCame &&
          order.answeredAt == null &&
          rights.write)
        AppListRow(
          icon: Icons.undo_rounded,
          title: 'It was not sent',
          subtitle: 'Back to your list to buy',
          onTap: () => _notSent(context),
        ),
      if (order.invoiceId.isNotEmpty)
        AppListRow(
          icon: Icons.receipt_rounded,
          title: bill == null
              ? 'Their bill'
              : 'Their bill ${bill.supplierBillNumber.isEmpty ? bill.invoiceNumber : bill.supplierBillNumber}',
          subtitle: bill == null || !rights.seesCosts
              ? null
              : bill.outstanding > 0
              ? '${Money.short(symbol, bill.outstanding)} left to pay'
              : bill.isCancelled
              ? 'Cancelled'
              : 'Paid',
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.invoiceDetail,
            arguments: order.invoiceId,
          ),
        ),
      if (mayBill)
        AppListRow(
          icon: Icons.receipt_rounded,
          title: 'Write down their bill',
          subtitle: 'So that you know what you owe them',
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.createInvoice,
            arguments: <String, dynamic>{
              'purchaseOrderId': order.id,
              'type': InvoiceType.purchase,
            },
          ),
        ),
      if (rights.seesCosts)
        AppListRow(
          icon: Icons.picture_as_pdf_rounded,
          title: 'As a PDF',
          subtitle: 'Order ${orderNumber('PO', order.id)}, with prices',
          onTap: () => _pdf(context),
        ),
      if (_waiting && rights.callOff && !_cameWithDelivery)
        AppListRow(
          icon: Icons.close_rounded,
          accent: AppTheme.dangerColor,
          title: 'Call it off',
          subtitle: _someCame
              ? 'What came leaves your stock again'
              : 'They will not bring it',
          onTap: () => _callOff(context),
        ),
    ];

    return AppScreenScaffold(
      icon: Icons.shopping_cart_rounded,
      title: sentenceOf(whenOf(order)),
      maxWidth: twoSides ? FormSides.widest : PageWidths.one,
      body: FormSides(
        padding: EdgeInsets.fromLTRB(side, 10, side, 28),
        main: [
          SlipPaper(
            seed: order.id.hashCode,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SlipHead(
                  name: nameOf(order),
                  stamp: _stamp(),
                  under: [
                    Text(
                      [
                        thingsOf(order.items.length),
                        if (rights.seesCosts && order.totalAmount > 0)
                          'about ${Money.short(symbol, order.totalAmount)}',
                      ].join(', '),
                    ),
                    if (order.answeredAt case final day?)
                      Text('They wrote back ${dayWords(day)}'),
                    if (_waiting)
                      Text(
                        whenItComes(order),
                        style: late
                            ? const TextStyle(
                                color: SlipPaint.crossed,
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                  ],
                ),
                const Divider(height: 1, thickness: 1, color: SlipPaint.rule),
                SlipLines(
                  children: [
                    for (final (number, line) in order.numbered)
                      _SentLine(
                        number: number,
                        order: order,
                        line: line,
                        product: products.productById(line.productId),
                        symbol: rights.seesCosts ? symbol : null,
                      ),
                  ],
                ),
                if (order.notes.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(order.notes.trim(), style: _quiet),
                  ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ],
        side: [
          const SizedBox(height: 16),
          if (twoSides && next != null) ...[next, const SizedBox(height: 16)],
          if (rows.isNotEmpty) RowPanel(children: rows),
          const SizedBox(height: 14),
          Text(
            [
              orderNumber('PO', order.id),
              if (order.createdByName.isNotEmpty) 'by ${order.createdByName}',
              AppDates.day.format(order.askedOn),
            ].join(', '),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
          ),
        ],
      ),
      bottomNavigationBar: twoSides || next == null
          ? null
          : BottomActionBar(child: next),
    );
  }

  static const _quiet = TextStyle(fontSize: 13, color: SlipPaint.quiet);

  Widget? _stamp() {
    String day(DateTime at) => AppDates.of('d MMM').format(at);
    return switch (order.status) {
      POStatus.draft => null,
      POStatus.sent => SlipStamp(word: 'Asked', day: day(order.askedOn)),
      POStatus.partial => SlipStamp(
        word: 'Some came',
        day: day(order.updatedAt),
      ),
      POStatus.received => SlipStamp(
        word: 'Came',
        day: day(order.receivedDate ?? order.updatedAt),
        color: SlipPaint.came,
      ),
      POStatus.cancelled => SlipStamp(
        word: 'Called off',
        day: day(order.updatedAt),
        color: SlipPaint.crossed,
      ),
    };
  }

  // --- What can be done with it --------------------------------------------

  Future<void> _sendAgain(BuildContext context) async {
    final supplier = context.read<VendorProvider>().getVendorById(
      order.vendorId,
    );
    final opened = await openChatWith(
      context,
      phone: supplier?.phone ?? '',
      text: textOfOrder(context, order),
    );
    if (!opened && context.mounted) {
      showErrorSnackBar(context, 'Could not open WhatsApp.');
    }
  }

  Future<void> _notSent(BuildContext context) async {
    final orders = context.read<PurchaseOrderProvider>();
    if (await orders.backToOpen(order)) {
      if (!context.mounted) return;
      showInfoSnackBar(context, 'It is back on your list to buy.');
      return;
    }
    if (context.mounted) _say(context, orders);
  }

  /// What did not come is not waited for any more. What came stays.
  Future<void> _closeRest(BuildContext context) async {
    final orders = context.read<PurchaseOrderProvider>();
    final done = await orders.closeRest(order);
    if (!context.mounted) return;
    if (done) {
      unawaited(HapticFeedback.mediumImpact());
    } else {
      _say(context, orders);
    }
  }

  Future<void> _callOff(BuildContext context) async {
    final yes = await showConfirmDialog(
      context,
      title: 'Call this list off?',
      message: _someCame
          ? 'What came leaves your stock again. You cannot undo this.'
          : 'Nobody waits for it any more. Tell them too.',
      confirmLabel: 'Call it off',
      cancelLabel: 'No',
    );
    if (!yes || !context.mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final orders = context.read<PurchaseOrderProvider>();
    final products = context.read<ProductProvider>();
    final done = await orders.cancelOrder(
      order: order,
      userId: user.uid,
      userName: user.name,
      // Only for an order from before each line kept its place.
      defaultLocation: mainStockLocation(context.read<SettingsProvider>()),
    );
    if (done) {
      unawaited(products.refreshProductsByIds(orders.lastMoved));
      unawaited(HapticFeedback.mediumImpact());
    } else if (context.mounted) {
      _say(context, orders);
    }
  }

  Future<void> _pdf(BuildContext context) async {
    final settings = context.read<BillingSettingsProvider>().settings;
    try {
      final pdf = await BillingPdfService().generatePurchaseOrderPdf(
        order,
        settings,
      );
      await file_helper.saveAndShareFile(pdf.fileName, pdf.bytes);
    } catch (_) {
      if (context.mounted) {
        showErrorSnackBar(context, 'Could not make the PDF.');
      }
    }
  }

  /// Without a reason it was a second tap, while the first is being saved.
  void _say(BuildContext context, PurchaseOrderProvider orders) {
    if (orders.errorMessage case final reason?) {
      showErrorSnackBar(context, reason);
    }
  }
}

class _SentLine extends StatelessWidget {
  const _SentLine({
    required this.number,
    required this.order,
    required this.line,
    required this.product,
    required this.symbol,
  });

  final int? number;
  final PurchaseOrderModel order;
  final POItem line;
  final ProductModel? product;

  /// For the new price. Null for who may not see what goods cost.
  final String? symbol;

  String _many(int quantity) =>
      product?.formatQuantity(quantity) ?? '$quantity';

  @override
  Widget build(BuildContext context) {
    final told = toldOf(order, line, _many);
    final became = line.isNotThere && told != null
        ? null
        : becameOf(order, line);
    final newPrice =
        symbol != null &&
            order.status != POStatus.received &&
            line.priceBefore != null &&
            line.receivedQuantity == 0 &&
            !line.isNotThere
        ? line.unitPrice
        : null;
    final whole =
        line.receivedQuantity >= line.asked && line.brokenQuantity == 0;
    return SlipLine(
      number: number,
      height: 52,
      child: Row(
        crossAxisAlignment: told == null
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: told == null ? 0 : 8),
            child: product == null
                ? const SizedBox(width: 36)
                : ProductAvatar.of(product!, size: 40),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.productName,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.25,
                      fontWeight: FontWeight.w400,
                      color: SlipPaint.ink,
                    ),
                  ),
                  if (told != null)
                    Text(
                      told,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: line.isNotThere
                            ? SlipPaint.crossed
                            : SlipPaint.fewer,
                      ),
                    ),
                  if (newPrice != null)
                    Text(
                      [
                        eachWords(newPrice, product, symbol!),
                        if (line.priceBefore! > 0)
                          'before ${Money.short(symbol!, line.priceBefore!)}',
                      ].join(', '),
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: newPrice > line.priceBefore!
                            ? SlipPaint.fewer
                            : SlipPaint.came,
                      ),
                    ),
                  if (line.isNotThere && told != null && product != null)
                    AskSomebodyElse(
                      product: product!,
                      quantity: line.asked,
                      notFrom: order.vendorId,
                    ),
                  if (became != null)
                    Text(
                      became,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: whole
                            ? SlipPaint.came
                            : line.stillToCome > 0
                            ? SlipPaint.quiet
                            : SlipPaint.crossed,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: EdgeInsets.only(top: told == null ? 0 : 9),
            child: Text(
              _many(line.asked > 0 ? line.asked : line.quantity),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: told == null ? SlipPaint.pen : SlipPaint.quiet,
                decoration: told == null ? null : TextDecoration.lineThrough,
                decorationColor: SlipPaint.crossed,
                decorationThickness: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
