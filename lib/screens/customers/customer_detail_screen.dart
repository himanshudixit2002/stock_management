import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/sales_order_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../services/customer_sales.dart';
import '../../services/khata_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/khata/khata_page.dart';
import '../../widgets/khata/khata_remind.dart' show KhataNote;
import '../../widgets/khata/udhaar_sheet.dart';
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
import '../../utils/goods_count.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/khata_words.dart';
import '../../utils/pay_day.dart';
import '../../utils/whatsapp_share.dart';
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
        // The app makes an order for each bill by itself. The bill is on the page
        // already.
        .where((o) => o.customerId == customerId && o.originInvoiceId.isEmpty)
        .toList();
    final mayEdit = user?.hasPermission(AppPermissions.editCustomers) ?? false;
    final menu = <KhataMenuItem>[
      if (mayEdit && pageIsOpen(context, AppRoutes.editCustomer))
        (
          icon: Icons.edit_rounded,
          label: 'Change name or phone',
          onTap: () =>
              context.pushAppRoute(AppRoutes.editCustomer, extra: customer),
          danger: false,
        ),
      if (!customer.isActive && mayEdit)
        (
          icon: Icons.visibility_rounded,
          label: 'Bring them back',
          onTap: () => _bringBack(context, customer),
          danger: false,
        )
      else if (user?.hasPermission(AppPermissions.deleteCustomers) ?? false)
        (
          icon: Icons.delete_rounded,
          label: 'Delete customer',
          onTap: () => _confirmDelete(context, customer),
          danger: true,
        ),
    ];

    final setsUdhaar =
        (user?.hasPermission(AppPermissions.manageCreditLimits) ?? false) &&
        FeatureVisibility.watch(context).allowsId('creditControl');

    // Whoever may see bills sees the khata. For anybody else, and in a shop that
    // makes no bills, there is none.
    if (billingOn && KhataRights.of(context).see) {
      return KhataPageView(
        party: KhataParty.ofCustomer(customer),
        notes: [
          if (!customer.isActive)
            KhataNote(
              icon: Icons.visibility_off_rounded,
              text: '${customer.name} is hidden.',
              actions: [
                if (mayEdit)
                  ('Bring them back', () => _bringBack(context, customer)),
              ],
            ),
        ],
        onNewBill:
            pageIsOpen(context, AppRoutes.createInvoice) &&
                (user?.hasPermission(AppPermissions.createInvoices) ?? false)
            ? () => context.pushAppRoute(
                AppRoutes.createInvoice,
                extra: <String, dynamic>{
                  'type': InvoiceType.sales,
                  'customerId': customer.id,
                  'customerName': customer.name,
                },
              )
            : null,
        menu: [
          if (setsUdhaar)
            (
              icon: Icons.handshake_rounded,
              label: 'Pay day and limit',
              onTap: () => showUdhaarSheet(context, customer),
              danger: false,
            ),
          (
            icon: Icons.description_rounded,
            label: 'Statement on paper',
            onTap: () => context.pushAppRoute(
              AppRoutes.customerStatement,
              extra: customer.id,
            ),
            danger: false,
          ),
          ...menu,
        ],
        about: [
          if (_AboutCard.factsOf(customer).isNotEmpty)
            _AboutCard(customer: customer, withName: false),
          _Buys(customer: customer),
          if (orders.isNotEmpty) _OrdersCard(orders: orders),
        ],
      );
    }

    final side = Responsive.horizontalPadding(context);
    return PageScaffold(
      maxWidth: FormSides.widest,
      appBar: AppBar(
        title: const Text('Customer'),
        actions: [if (menu.isNotEmpty) KhataMenu(items: menu)],
      ),
      body: FormSides(
        padding: EdgeInsets.fromLTRB(side, 8, side, 32),
        main: [_OrdersTable(orders: orders)],
        side: [
          _AboutCard(customer: customer),
          const SizedBox(height: 12),
          _Totals(customer: customer),
        ],
        narrow: [
          _AboutCard(customer: customer),
          const SizedBox(height: 12),
          _Totals(customer: customer),
          if (orders.isNotEmpty) ...[
            const SizedBox(height: 12),
            _OrdersCard(orders: orders),
          ],
        ],
      ),
    );
  }

  Future<void> _bringBack(BuildContext context, CustomerModel customer) async {
    final customers = context.read<CustomerProvider>();
    final ok = await customers.setHidden(customer.id, hidden: false);
    if (!context.mounted) return;
    ok
        ? showSuccessSnackBar(context, '${customer.name} is in the lists again')
        : showErrorSnackBar(
            context,
            customers.errorMessage ?? 'This could not be saved.',
          );
  }

  /// Somebody with bills or a debt is hidden and not deleted: with their record
  /// gone they vanished from every list, and nobody asked them for the money.
  Future<void> _confirmDelete(
    BuildContext context,
    CustomerModel customer,
  ) async {
    final customers = context.read<CustomerProvider>();
    final khata = khataView(context, customer.id, listen: false);
    final owed = khata.owed;
    // Whoever may not see bills cannot know that there are any.
    final hides =
        khata.papers.isNotEmpty ||
        owed.abs() >= 0.005 ||
        !KhataRights.of(context, listen: false).see;
    final symbol = Money.symbolOf(context, listen: false);
    final yes = await showConfirmDialog(
      context,
      title: owed >= 0.005
          ? '${customer.name} still owes ${Money.short(symbol, owed)}'
          : hides
          ? 'Hide ${customer.name}?'
          : 'Delete ${customer.name}?',
      message: hides
          ? 'They leave the lists. Their khata stays. When they come again, '
                'type their name.'
          : 'There is nothing in their khata. You cannot undo this.',
      confirmLabel: hides ? 'Hide' : 'Delete',
      icon: hides ? Icons.visibility_off_rounded : Icons.delete_forever_rounded,
      iconColor: hides ? AppTheme.warningColor : AppTheme.dangerColor,
    );
    if (!yes || !context.mounted) return;
    final ok = hides
        ? await customers.setHidden(customer.id, hidden: true)
        : await customers.deleteCustomer(customer.id);
    if (!context.mounted) return;
    if (ok) {
      final list = Navigator.of(context);
      list.pop();
      if (hides) {
        showUndoSnackBar(
          list.context,
          '${customer.name} is hidden',
          () => unawaited(customers.setHidden(customer.id, hidden: false)),
        );
      } else {
        showSuccessSnackBar(list.context, '${customer.name} is deleted');
      }
    } else {
      showErrorSnackBar(
        context,
        customers.errorMessage ?? 'This could not be saved.',
      );
    }
  }
}

/// Who it is and how to reach them.
class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.customer, this.withName = true});

  final CustomerModel customer;

  /// Not where the name stands over the page already.
  final bool withName;

  static List<(String, String)> factsOf(CustomerModel c) => [
    for (final fact in [
      ('Phone', c.phone),
      ('Shop', _companyOf(c)),
      ('Email', c.email),
      ('Address', c.address),
      ('GST number', c.gstin),
      ('State', GstHelpers.stateLabel(c.state)),
      ('They pay', payRuleWords(payDay: c.payDay, termDays: c.paymentTermDays)),
      ('Notes', c.notes),
    ])
      if (fact.$2.trim().isNotEmpty) fact,
  ];

  /// Often the shop's name was typed in both boxes.
  static String _companyOf(CustomerModel c) =>
      c.company.trim().toLowerCase() == c.name.trim().toLowerCase()
      ? ''
      : c.company.trim();

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final facts = factsOf(c);
    return GlassSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (withName)
            Padding(
              padding: EdgeInsets.only(bottom: facts.isEmpty ? 0 : 12),
              child: Row(
                children: [
                  LetterBlock(c.name, size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        c.name,
                        style: TextStyle(
                          fontSize: 20,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (!c.isActive)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: StatusBadge('Hidden', color: AppTheme.textMute(context)),
              ),
            ),
          for (final (label, value) in facts) _Fact(label, value),
          if (c.phone.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => WhatsAppShare.shareText(
                phone: c.phone,
                message: 'Namaste ${c.name.trim()}',
              ),
              icon: const Icon(Icons.chat_rounded, size: 18),
              label: const Text('Write on WhatsApp'),
            ),
          ],
        ],
      ),
    );
  }
}

/// How often they came and what they bought, in a shop that makes no bills.
class _Totals extends StatelessWidget {
  const _Totals({required this.customer});

  final CustomerModel customer;

  @override
  Widget build(BuildContext context) {
    final sales =
        CustomerSales.fromOrders(
          context.watch<SalesOrderProvider>().orders,
        )[customer.id] ??
        CustomerSales.none;
    final tiles = [
      MetricCard(
        label: 'Orders',
        value: '${sales.times}',
        icon: Icons.receipt_long_rounded,
        color: AppTheme.indigoColor,
      ),
      MetricCard(
        label: 'Bought so far',
        value: Money.short(Money.symbolOf(context), sales.bought),
        icon: Icons.shopping_bag_rounded,
        index: 1,
      ),
    ];
    // Beside each other. With big letters on a small phone half a card has no
    // room for the words, and then one stands under the other.
    return MediaQuery.textScalerOf(context).scale(270) >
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
}

/// What this customer comes for. Whoever stands at the counter knows it of ten
/// people, not of two hundred.
class _Buys extends StatelessWidget {
  const _Buys({required this.customer});

  final CustomerModel customer;

  @override
  Widget build(BuildContext context) {
    final bills = allBills(context);
    final sales = CustomerSales.fromBills(bills)[customer.id];
    if (sales == null || sales.times == 0) return const SizedBox.shrink();
    final usual = CustomerSales.usualGoods(bills, customer.id);
    final last = CustomerSales.lastDay(bills, customer.id);
    return GlassSectionCard(
      title: 'What they buy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (usual.isNotEmpty) _Fact('Mostly', usual.join(', ')),
          if (last != null) _Fact('Last here', _upper(dayWord(last))),
          _Fact(
            'So far',
            '${Money.short(Money.symbolOf(context), sales.bought)} on '
                '${sales.times == 1 ? '1 bill' : '${sales.times} bills'}',
          ),
        ],
      ),
    );
  }

  static String _upper(String s) => s[0].toUpperCase() + s.substring(1);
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
  if (names.isEmpty) return thingsOf(count);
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
                    picture: ProductAvatar(look: _lookOf(context, o), size: 32),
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
  });

  final Widget? leading;
  final String title;
  final String subtitle;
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
                      fontSize: 15,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSec(context),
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
