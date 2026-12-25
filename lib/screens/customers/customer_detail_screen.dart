import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/sales_order_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../services/customer_sales.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../config/routes.dart';
import '../../config/app_navigation.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../inventory/widgets/panel_table.dart';

class CustomerDetailScreen extends StatelessWidget {
  final String customerId;

  const CustomerDetailScreen({super.key, required this.customerId});

  @override
  Widget build(BuildContext context) {
    final customer = context.watch<CustomerProvider>().getCustomerById(
      customerId,
    );
    if (customer == null) {
      return PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(title: const Text('Customer')),
        body: NotFoundState(
          icon: Icons.person_off_rounded,
          title: 'Customer not found',
          message: 'This customer is not here. Someone may have deleted them.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }

    final user = context.watch<AuthProvider>().currentUser;
    final billingOn = context.watch<BillingSettingsProvider>().billingEnabled;
    final orders = context
        .watch<SalesOrderProvider>()
        .orders
        .where((o) => o.customerId == customerId)
        .toList();
    final side = Responsive.horizontalPadding(context);

    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        ScaleFadeIn(child: _AboutCard(customer: customer)),
        _Totals(customer: customer, billingOn: billingOn),
        if (billingOn) _BillsCard(customer: customer),
      ],
    );

    return PageScaffold(
      maxWidth: FormSides.widest,
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const Text('Customer'),
        actions: [
          if (user?.hasPermission(AppPermissions.editCustomers) ?? false)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.editCustomer, extra: customer),
            ),
          if (user?.hasPermission(AppPermissions.deleteCustomers) ?? false)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => _confirmDelete(context, customer),
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_rounded,
                        size: 20,
                        color: AppTheme.danger(context),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Delete customer',
                        style: TextStyle(color: AppTheme.danger(context)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: FormSides(
        padding: EdgeInsets.fromLTRB(side, 8, side, 32),
        main: [
          if (billingOn) _BillsTable(customer: customer),
          if (billingOn && orders.isNotEmpty) const SizedBox(height: 12),
          if (!billingOn || orders.isNotEmpty) _OrdersTable(orders: orders),
        ],
        side: [
          _AboutCard(customer: customer),
          const SizedBox(height: 12),
          _Totals(customer: customer, billingOn: billingOn),
          if (billingOn) ...[
            const SizedBox(height: 14),
            _NewBillButton(customer: customer),
          ],
        ],
        narrow: [
          if (orders.isEmpty)
            about
          else if (Responsive.isDesktop(context))
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Expanded(child: about),
                Expanded(child: _OrdersCard(orders: orders)),
              ],
            )
          else ...[
            about,
            const SizedBox(height: 12),
            _OrdersCard(orders: orders),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    CustomerModel customer,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete Customer',
      message: 'Delete "${customer.name}"? You cannot undo this.',
      confirmLabel: 'Delete',
      icon: Icons.delete_forever_rounded,
    );
    if (!confirmed || !context.mounted) return;
    final ok = await context.read<CustomerProvider>().deleteCustomer(
      customer.id,
    );
    if (!context.mounted) return;
    if (ok) {
      Navigator.pop(context);
      showSuccessSnackBar(context, 'Customer deleted');
    } else {
      showErrorSnackBar(
        context,
        context.read<CustomerProvider>().errorMessage ?? 'Could not delete',
      );
    }
  }
}

/// Who it is and how to reach them.
class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.customer});

  final CustomerModel customer;

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final company = c.company.trim();
    final facts = [
      ('Phone', c.phone),
      ('Email', c.email),
      ('Address', c.address),
      ('GST number', c.gstin),
      ('State', GstHelpers.stateLabel(c.state)),
      ('Notes', c.notes),
    ].where((fact) => fact.$2.trim().isNotEmpty).toList();
    return GlassSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LetterBlock(c.name, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        c.name,
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    // Often the shop's name was typed in both boxes.
                    if (company.isNotEmpty &&
                        company.toLowerCase() != c.name.trim().toLowerCase())
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          company,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                    if (!c.isActive)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: StatusBadge(
                          'Not active',
                          color: AppTheme.textMute(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) const SizedBox(height: 12),
          for (final (label, value) in facts) _Fact(label, value),
          if (c.phone.isNotEmpty) ...[
            const SizedBox(height: 12),
            _WhatsAppButton(customer: c),
          ],
        ],
      ),
    );
  }
}

class _WhatsAppButton extends StatelessWidget {
  const _WhatsAppButton({required this.customer});

  final CustomerModel customer;

  @override
  Widget build(BuildContext context) {
    final owes =
        context.watch<BillingProvider>().customerOutstanding(customer.id) > 0;
    return OutlinedButton.icon(
      onPressed: () {
        final invoices = context
            .read<BillingProvider>()
            .invoices
            .where(
              (i) =>
                  i.customerId == customer.id &&
                  !i.isVendorSide &&
                  !i.isCreditNote &&
                  !i.isNonTaxDocument &&
                  i.outstanding > 0,
            )
            .toList();
        final due = invoices.fold(0.0, (s, i) => s + i.outstanding);
        final overdue = invoices.where((i) => i.overdueDays > 0).length;
        shareCustomerReminderOnWhatsApp(
          context,
          phone: customer.phone,
          customerName: customer.name,
          totalDue: due,
          overdueCount: overdue,
        );
      },
      icon: const Icon(Icons.chat_rounded, size: 18),
      label: Text(owes ? 'Ask for payment on WhatsApp' : 'Write on WhatsApp'),
    );
  }
}

/// What is left to pay, and what they bought so far.
class _Totals extends StatelessWidget {
  const _Totals({required this.customer, required this.billingOn});

  final CustomerModel customer;
  final bool billingOn;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final sales =
        (billingOn
            ? CustomerSales.fromBills(context.watch<BillingProvider>().invoices)
            : CustomerSales.fromOrders(
                context.watch<SalesOrderProvider>().orders,
              ))[customer.id] ??
        CustomerSales.none;
    // To the paisa, as on the bills below.
    final spent = Money.short(symbol, sales.bought);
    if (!billingOn) {
      return _tiles(context, [
        MetricCard(
          label: 'Orders',
          value: '${sales.times}',
          icon: Icons.receipt_long_rounded,
          color: AppTheme.indigoColor,
        ),
        MetricCard(
          label: 'Bought so far',
          value: spent,
          icon: Icons.shopping_bag_rounded,
          index: 1,
        ),
      ]);
    }
    final billing = context.watch<BillingProvider>();
    final due = billing.customerOutstanding(customer.id);
    final bills = billing.invoicesForCustomer(customer.id);
    final unpaid = bills.where((i) => i.outstanding > 0).length;
    return _tiles(context, [
      MetricCard(
        label: 'Left to pay',
        value: Money.short(symbol, due),
        icon: Icons.account_balance_wallet_rounded,
        color: due > 0 ? AppTheme.dangerColor : AppTheme.successColor,
        caption: switch (unpaid) {
          0 => bills.isEmpty ? 'No bills yet' : 'All paid',
          1 => '1 bill not paid',
          _ => '$unpaid bills not paid',
        },
      ),
      MetricCard(
        label: 'Bought so far',
        value: spent,
        icon: Icons.shopping_bag_rounded,
        caption: switch (sales.times) {
          0 => 'Nothing yet',
          1 => 'On 1 bill',
          final n => 'On $n bills',
        },
        index: 1,
      ),
    ]);
  }

  /// Beside each other. With big letters on a small phone half a card has no
  /// room for the words, and then one stands under the other.
  Widget _tiles(BuildContext context, List<Widget> tiles) =>
      MediaQuery.textScalerOf(context).scale(270) >
          MediaQuery.sizeOf(context).width
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: tiles,
        )
      : Row(
          spacing: 12,
          children: [for (final tile in tiles) Expanded(child: tile)],
        );
}

Color _billColor(BuildContext context, InvoiceStatus status) =>
    switch (status) {
      InvoiceStatus.sent => AppTheme.info(context),
      InvoiceStatus.partiallyPaid => AppTheme.warning(context),
      InvoiceStatus.paid => AppTheme.success(context),
      InvoiceStatus.overdue => AppTheme.danger(context),
      InvoiceStatus.refunded => AppTheme.indigo(context),
      InvoiceStatus.draft ||
      InvoiceStatus.cancelled => Theme.of(context).colorScheme.outline,
    };

class _NewBillButton extends StatelessWidget {
  const _NewBillButton({required this.customer});

  final CustomerModel customer;

  @override
  Widget build(BuildContext context) => ShimmerButton(
    label: 'New invoice',
    icon: Icons.add_rounded,
    onPressed: () => context.pushAppRoute(
      AppRoutes.createInvoice,
      extra: <String, dynamic>{
        'type': InvoiceType.sales,
        'customerId': customer.id,
        'customerName': customer.name,
      },
    ),
  );
}

/// All their bills, on a computer: what each came to and what is still open
/// stand under each other.
class _BillsTable extends StatelessWidget {
  const _BillsTable({required this.customer});

  final CustomerModel customer;

  static double _due(InvoiceModel bill) =>
      bill.isPaid || bill.isCancelled || bill.amountDue <= 0
      ? 0
      : bill.amountDue;

  @override
  Widget build(BuildContext context) {
    final bills = context.watch<BillingProvider>().invoicesForCustomer(
      customer.id,
    );
    final symbol = Money.symbolOf(context);
    return GlassSectionCard(
      title: bills.isEmpty ? 'Bills' : 'Bills (${bills.length})',
      trailing: TextButton(
        onPressed: () => context.pushAppRoute(AppRoutes.customerStatement),
        child: const Text('Statement'),
      ),
      child: bills.isEmpty
          ? const _Quiet('No bills yet.')
          : PanelTable<InvoiceModel>(
              records: bills,
              idOf: (bill) => bill.id,
              onOpen: (bill) => openFromPage(
                context,
                AppRoutes.invoiceDetail,
                arguments: bill.id,
                id: bill.id,
              ),
              columns: [
                RecordColumn(
                  'Number',
                  by: (b) => b.invoiceNumber,
                  cell: (context, b) => TextCell(
                    b.invoiceNumber,
                    strong: true,
                    color: AppTheme.textPri(context),
                  ),
                ),
                RecordColumn(
                  'Date',
                  width: 96,
                  by: (b) => b.invoiceDate,
                  cell: (_, b) => TextCell(AppDates.day.format(b.invoiceDate)),
                ),
                RecordColumn(
                  'Pay by',
                  width: 96,
                  from: 600,
                  by: (b) => b.dueDate,
                  cell: (_, b) => TextCell(
                    b.isPaid || b.isCancelled
                        ? ''
                        : AppDates.day.format(b.dueDate),
                  ),
                ),
                RecordColumn(
                  'State',
                  width: 104,
                  by: (b) => b.statusLabel,
                  cell: (context, b) => StatusBadge(
                    b.statusLabel,
                    color: _billColor(context, b.status),
                  ),
                ),
                RecordColumn(
                  'Left to pay',
                  width: 100,
                  end: true,
                  by: _due,
                  cell: (context, b) => FigureCell(
                    _due(b) > 0 ? Money.short(symbol, _due(b)) : null,
                    color: AppTheme.danger(context),
                  ),
                ),
                RecordColumn(
                  'Total',
                  width: 104,
                  end: true,
                  by: (b) => b.grandTotal,
                  cell: (_, b) => FigureCell(Money.short(symbol, b.grandTotal)),
                ),
              ],
            ),
    );
  }
}

class _BillsCard extends StatelessWidget {
  const _BillsCard({required this.customer});

  final CustomerModel customer;

  @override
  Widget build(BuildContext context) {
    final all = context.watch<BillingProvider>().invoicesForCustomer(
      customer.id,
    );
    final symbol = Money.symbolOf(context);
    return GlassSectionCard(
      title: all.length > 5 ? 'Latest bills' : 'Bills',
      trailing: TextButton(
        onPressed: () => context.pushAppRoute(AppRoutes.customerStatement),
        child: const Text('Statement'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (all.isEmpty) const _Quiet('No bills yet.'),
          for (final (i, bill) in all.take(5).indexed) ...[
            if (i > 0) const Divider(height: 1),
            _Line(
              title: bill.invoiceNumber,
              subtitle: AppDates.day.format(bill.invoiceDate),
              warning: bill.amountDue > 0 && !bill.isPaid && !bill.isCancelled
                  ? '${Money.short(symbol, bill.amountDue)} left to pay'
                  : null,
              amount: Money.short(symbol, bill.grandTotal),
              badge: StatusBadge(
                bill.statusLabel,
                color: _billColor(context, bill.status),
              ),
              onTap: () =>
                  context.pushAppRoute(AppRoutes.invoiceDetail, extra: bill.id),
            ),
          ],
          const SizedBox(height: 14),
          _NewBillButton(customer: customer),
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
  );
}

Color _orderColor(BuildContext context, SOStatus status) => switch (status) {
  SOStatus.draft => Theme.of(context).colorScheme.outline,
  SOStatus.confirmed => AppTheme.primary(context),
  SOStatus.dispatched => AppTheme.indigo(context),
  SOStatus.delivered => AppTheme.success(context),
  SOStatus.cancelled => AppTheme.danger(context),
};

/// "Toor Dal 1kg and 2 more". What was in it says more than a number that
/// nobody gave it.
String _whatIn(SalesOrderModel order) {
  final names = [
    for (final item in order.items)
      if (item.productName.trim().isNotEmpty) item.productName.trim(),
  ];
  final count = order.items.length;
  if (names.isEmpty) return count == 1 ? '1 item' : '$count items';
  return count == 1 ? names.first : '${names.first} and ${count - 1} more';
}

/// With the product at hand its category helps to find the toy.
ProductLook _lookOf(BuildContext context, SalesOrderModel order) {
  if (order.items.isEmpty) return ProductLook.named('');
  final SOItem(:productId, :productName) = order.items.first;
  final product = context.read<ProductProvider>().productById(productId);
  return product == null
      ? ProductLook.named(productName)
      : ProductLook.of(product);
}

class _OrdersTable extends StatelessWidget {
  const _OrdersTable({required this.orders});

  final List<SalesOrderModel> orders;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    return GlassSectionCard(
      title: orders.isEmpty ? 'Orders' : 'Orders (${orders.length})',
      child: orders.isEmpty
          ? const _Quiet('No orders yet.')
          : PanelTable<SalesOrderModel>(
              records: orders,
              idOf: (order) => order.id,
              onOpen: (order) => openFromPage(
                context,
                AppRoutes.salesOrderDetail,
                arguments: order.id,
                id: order.id,
              ),
              columns: [
                RecordColumn(
                  'What',
                  by: (o) => _whatIn(o).toLowerCase(),
                  cell: (context, o) => NameCell(
                    _whatIn(o),
                    picture: ProductAvatar(look: _lookOf(context, o), size: 34),
                  ),
                ),
                RecordColumn(
                  'Date',
                  width: 96,
                  by: (o) => o.createdAt,
                  cell: (_, o) => TextCell(AppDates.day.format(o.createdAt)),
                ),
                RecordColumn(
                  'State',
                  width: 104,
                  by: (o) => o.statusLabel,
                  cell: (context, o) => StatusBadge(
                    o.statusLabel,
                    color: _orderColor(context, o.status),
                  ),
                ),
                RecordColumn(
                  'Total',
                  width: 104,
                  end: true,
                  by: (o) => o.totalAmount,
                  cell: (_, o) =>
                      FigureCell(Money.short(symbol, o.totalAmount)),
                ),
              ],
            ),
    );
  }
}

class _OrdersCard extends StatelessWidget {
  const _OrdersCard({required this.orders});

  final List<SalesOrderModel> orders;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    return GlassSectionCard(
      title: orders.length > 10 ? 'Latest orders' : 'Orders (${orders.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, order) in orders.take(10).indexed) ...[
            if (i > 0) const Divider(height: 1),
            _Line(
              leading: ProductAvatar(look: _lookOf(context, order), size: 40),
              title: _whatIn(order),
              subtitle: AppDates.day.format(order.createdAt),
              amount: Money.short(symbol, order.totalAmount),
              badge: StatusBadge(
                order.statusLabel,
                color: _orderColor(context, order.status),
              ),
              onTap: () => context.pushAppRoute(
                AppRoutes.salesOrderDetail,
                extra: order.id,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A bill or an order, one line of the panel it is in.
class _Line extends StatelessWidget {
  const _Line({
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.badge,
    required this.onTap,
    this.leading,
    this.warning,
  });

  final Widget? leading;
  final String title;
  final String subtitle;
  final String? warning;
  final String amount;
  final Widget badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    // The ripple is drawn on it. Without one it is hidden behind the panel.
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            if (leading case final leading?) ...[
              leading,
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  if (warning case final warning?)
                    Text(
                      warning,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.danger(context),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      amount,
                      style: AppTheme.display(
                        15,
                        weight: FontWeight.w700,
                        height: 1.3,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  badge,
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(94),
          child: Text(
            label,
            style: TextStyle(fontSize: 14, color: AppTheme.textTer(context)),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
      ],
    ),
  );
}
