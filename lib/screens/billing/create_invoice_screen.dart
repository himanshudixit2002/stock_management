import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/loading_widget.dart';
import '../../widgets/permission_gate.dart';
import 'bill_form.dart' show InvoiceStartItem;
import 'new_bill_page.dart';
import 'supplier_bill_screen.dart';

export 'bill_form.dart' show InvoiceStartItem;
export 'new_bill_page.dart' show NewBillStart;

/// The address of "New bill". A supplier's paper gets a page of its own: there it
/// is the shop that owes.
class CreateInvoiceScreen extends StatefulWidget {
  const CreateInvoiceScreen({
    super.key,
    this.start = const NewBillStart(),
    this.purchaseOrderId,
    this.vendorId,
    this.vendorName,
  });

  /// As it is opened from another page: the id of an order, or a map that says
  /// what the bill begins with.
  factory CreateInvoiceScreen.from(Object? arguments) {
    if (arguments is NewBillStart) return CreateInvoiceScreen(start: arguments);
    if (arguments is String) {
      return CreateInvoiceScreen(start: NewBillStart(orderId: arguments));
    }
    if (arguments is! Map) return const CreateInvoiceScreen();
    String said(String key) => arguments[key] as String? ?? '';
    return CreateInvoiceScreen(
      start: NewBillStart(
        kind: arguments['type'] as InvoiceType? ?? InvoiceType.sales,
        customerId: said('customerId'),
        customerName: said('customerName'),
        orderId: said('salesOrderId'),
        quotationId: said('quotationId'),
        slipId: said('slipId'),
        paperId: said('paperId'),
        draftId: said('draftId'),
        againId: said('againId'),
        goods: arguments['items'] as List<InvoiceStartItem>? ?? const [],
      ),
      purchaseOrderId: arguments['purchaseOrderId'] as String?,
      vendorId: arguments['vendorId'] as String?,
      vendorName: arguments['vendorName'] as String?,
    );
  }

  final NewBillStart start;
  final String? purchaseOrderId;
  final String? vendorId;
  final String? vendorName;

  @override
  State<CreateInvoiceScreen> createState() => _CreateInvoiceScreenState();
}

class _CreateInvoiceScreenState extends State<CreateInvoiceScreen> {
  NewBillStart get start => widget.start;

  /// The unfinished one as it was when this page opened. When somebody else goes
  /// on with it meanwhile, saving has to find that out.
  InvoiceModel? _draft;

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.createInvoices,
    featureName: 'New bill',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    // Somebody can come here by an old link, also when the shop makes no bills.
    if (!context.watch<BillingSettingsProvider>().billingEnabled) {
      return Scaffold(
        appBar: AppBar(title: const Text('New bill')),
        body: EmptyStateWidget(
          icon: Icons.receipt_long_rounded,
          title: 'Bills are turned off',
          subtitle:
              'The owner can turn them on in Settings, "What the app shows".',
          buttonText: 'Go back',
          onButtonPressed: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    if (start.draftId.isNotEmpty && _draft == null) {
      final bills = context.watch<BillingProvider>();
      _draft = bills.getInvoiceById(start.draftId);
      // Whose paper it is decides which page it gets.
      if (_draft == null && !bills.hasLoaded) {
        return const Scaffold(body: LoadingWidget());
      }
    }
    final kind = widget.purchaseOrderId != null
        ? InvoiceType.purchase
        : _draft?.invoiceType ?? start.kind;
    return kind == InvoiceType.purchase || kind == InvoiceType.debitNote
        ? SupplierBillScreen(
            kind: kind,
            purchaseOrderId: widget.purchaseOrderId,
            vendorId: widget.vendorId,
            vendorName: widget.vendorName,
            draft: _draft,
          )
        : NewBillPage(start: start);
  }
}
