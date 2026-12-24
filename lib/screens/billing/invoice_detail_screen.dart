// ignore_for_file: use_build_context_synchronously
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../models/billing_settings_model.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../services/escpos_receipt_service.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../utils/invoice_print_format.dart';
import '../../widgets/invoice_print_format_sheet.dart';
import '../../services/gst_compliance_service.dart';
import '../../services/integrations_payload_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/upi_payment_helper.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/upi_qr_view.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/animations.dart';
import '../../widgets/sheet_fields.dart';
import '../../widgets/success_overlay.dart';
import 'record_payment_sheet.dart';
import 'widgets/row_amount.dart';
import '../../utils/currency.dart';

class InvoiceDetailScreen extends StatelessWidget {
  final String invoiceId;
  const InvoiceDetailScreen({super.key, required this.invoiceId});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final billing = context.watch<BillingProvider>();
    final invoice = billing.getInvoiceById(invoiceId);
    final bs = context.watch<BillingSettingsProvider>().settings;
    final sym = Money.symbolOrFallback(bs.currencySymbol);

    if (invoice == null) {
      if (billing.isLoading) {
        return Scaffold(
          appBar: AppBar(title: const Text('Invoice')),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              Responsive.horizontalPadding(context),
              12,
              Responsive.horizontalPadding(context),
              24,
            ),
            children: const [ShimmerLoading(layout: ShimmerLayout.detail)],
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Invoice')),
        body: billing.errorMessage != null
            ? EmptyStateWidget(
                icon: Icons.cloud_off_rounded,
                title: 'Could not open this bill',
                subtitle: billing.errorMessage!,
                buttonText: 'Try again',
                onButtonPressed: () {
                  final cid = context.read<ProductProvider>().companyId;
                  if (cid.isNotEmpty) billing.initialize(companyId: cid);
                },
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: NotFoundState(
                    icon: Icons.receipt_long_rounded,
                    title: 'Invoice not found',
                    message:
                        'This invoice is not here. Someone may have deleted it.',
                    onGoBack: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
      );
    }

    final canEdit = user?.hasPermission(AppPermissions.editInvoices) ?? false;
    final canDelete =
        user?.hasPermission(AppPermissions.deleteInvoices) ?? false;
    final canRecordPayments =
        user?.hasPermission(AppPermissions.recordPayments) ?? false;
    final canCreate =
        user?.hasPermission(AppPermissions.createInvoices) ?? false;

    return PermissionGate(
      permission: AppPermissions.viewInvoices,
      featureName: 'Invoice',
      child: Scaffold(
        appBar: AppBar(
          // The whole number, in smaller letters when it is long. It stands
          // nowhere else on the page.
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(invoice.invoiceNumber),
          ),
          actions: [
            if (MediaQuery.sizeOf(context).width >= 380) ...[
              IconButton(
                icon: const Icon(Icons.print_outlined),
                tooltip: 'Print Invoice',
                onPressed: () => _handleAction(context, 'print', invoice, bs),
              ),
              IconButton(
                icon: const Icon(Icons.picture_as_pdf_outlined),
                tooltip: 'Share PDF',
                onPressed: () => _handleAction(context, 'share', invoice, bs),
              ),
            ],
            IconButton(
              icon: const Icon(Icons.chat_rounded),
              tooltip: 'Share on WhatsApp',
              onPressed: () =>
                  shareInvoiceOnWhatsApp(context, invoice, settings: bs),
            ),
            PopupMenuButton<String>(
              tooltip: 'Invoice actions',
              onSelected: (v) => _handleAction(context, v, invoice, bs),
              itemBuilder: (_) => [
                if (invoice.isDraft && canEdit)
                  const PopupMenuItem(
                    value: 'send',
                    child: Text('Mark as Sent'),
                  ),
                // isCreditNote matters here: a credit note is money owed *back*,
                // and its grandTotal is positive, so without this check it looked
                // like an unpaid document and offered to take a payment against
                // it — landing a phantom receipt in the ledger, filed as "paid
                // out" because a credit note is not a sales invoice.
                if (!invoice.isPaid &&
                    !invoice.isDraft &&
                    !invoice.isCancelled &&
                    !invoice.isCreditNote &&
                    !invoice.isDebitNote &&
                    !invoice.isNonTaxDocument &&
                    canRecordPayments)
                  const PopupMenuItem(
                    value: 'payment',
                    child: Text('Record Payment'),
                  ),
                const PopupMenuItem(
                  value: 'print',
                  child: Text('Print Invoice'),
                ),
                const PopupMenuItem(
                  value: 'receipt',
                  child: Text('Print Receipt (80mm)'),
                ),
                const PopupMenuItem(
                  value: 'receipt_58',
                  child: Text('Print Receipt (58mm)'),
                ),
                const PopupMenuItem(
                  value: 'receipt_text_58',
                  child: Text('Share Receipt Text (58mm)'),
                ),
                const PopupMenuItem(
                  value: 'receipt_text_80',
                  child: Text('Share Receipt Text (80mm)'),
                ),
                const PopupMenuItem(
                  value: 'escpos_58',
                  child: Text('Export ESC/POS (58mm)'),
                ),
                const PopupMenuItem(
                  value: 'escpos_80',
                  child: Text('Export ESC/POS (80mm)'),
                ),
                const PopupMenuItem(value: 'share', child: Text('Share PDF')),
                const PopupMenuItem(
                  value: 'whatsapp',
                  child: Text('Share on WhatsApp'),
                ),
                if (invoice.outstanding > 0 &&
                    !invoice.isVendorSide &&
                    !invoice.isCreditNote &&
                    !invoice.isNonTaxDocument)
                  const PopupMenuItem(
                    value: 'whatsapp_remind',
                    child: Text('WhatsApp Reminder'),
                  ),
                if ((invoice.isDeliveryChallan || invoice.isProforma) &&
                    canCreate)
                  const PopupMenuItem(
                    value: 'convert_to_invoice',
                    child: Text('Convert to Tax Invoice'),
                  ),
                if (canEdit && !invoice.isNonTaxDocument)
                  const PopupMenuItem(
                    value: 'gst_compliance',
                    child: Text('E-Invoice / E-Way Bill'),
                  ),
                if (!invoice.isVendorSide && !invoice.isCreditNote) ...[
                  if (invoice.outstanding > 0 && !invoice.isNonTaxDocument)
                    const PopupMenuItem(
                      value: 'export_razorpay',
                      child: Text('Export Razorpay Link JSON'),
                    ),
                  const PopupMenuItem(
                    value: 'export_shiprocket',
                    child: Text('Export Shiprocket Order JSON'),
                  ),
                ],
                if (canCreate)
                  const PopupMenuItem(
                    value: 'duplicate',
                    child: Text('Copy document'),
                  ),
                // Cancelling is blocked once money has been taken (the cash
                // would vanish from reports), so offer the credit note that
                // actually unwinds the balance instead.
                if (!invoice.isCancelled &&
                    !invoice.isCreditNote &&
                    !invoice.isDebitNote &&
                    !invoice.isNonTaxDocument &&
                    invoice.amountPaid > 0.01 &&
                    canEdit)
                  const PopupMenuItem(
                    value: 'creditNote',
                    child: Text('Issue Credit Note'),
                  ),
                if (!invoice.isPaid &&
                    !invoice.isCancelled &&
                    invoice.amountPaid <= 0.01 &&
                    canEdit)
                  const PopupMenuItem(
                    value: 'cancel',
                    child: Text('Cancel Invoice'),
                  ),
                if (invoice.isDraft && canDelete)
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: Responsive.formMaxWidth(context),
              ),
              child: ListView(
                // The payment bar is a bottomNavigationBar, so the body already
                // ends above it; the extra 80 px only left an empty band.
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  12,
                  Responsive.horizontalPadding(context),
                  24,
                ),
                children: [
                  _buildLeadPanel(context, invoice, bs, sym),
                  const SizedBox(height: 12),
                  _buildBillPanel(context, invoice, bs, sym),
                  if (_shouldShowUpiQr(invoice, bs)) ...[
                    const SizedBox(height: 12),
                    _buildUpiPaymentCard(context, invoice, bs, sym),
                  ] else if (_shouldShowPaymentReminder(invoice)) ...[
                    const SizedBox(height: 12),
                    _buildPaymentReminderCard(context, invoice, bs),
                  ],
                  if (invoice.irn.isNotEmpty ||
                      invoice.eWayBillNumber.isNotEmpty ||
                      invoice.vehicleNumber.isNotEmpty ||
                      invoice.transporterName.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildComplianceCard(context, invoice),
                  ],
                  if (invoice.notes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    GlassSectionCard(
                      title: 'Notes',
                      child: Text(
                        invoice.notes,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ],
                  if (invoice.linkedSalesOrderId.isNotEmpty ||
                      invoice.linkedPurchaseOrderId.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildLinkedOrders(context, invoice),
                  ],
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: invoice.id));
                        showInfoSnackBar(context, 'Document ID copied');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy document ID'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar:
            // A draft takes no payment: the button ended in an error.
            (!invoice.isPaid &&
                !invoice.isDraft &&
                !invoice.isCancelled &&
                !invoice.isCreditNote &&
                !invoice.isDebitNote &&
                !invoice.isNonTaxDocument &&
                bs.enablePaymentTracking &&
                canRecordPayments)
            ? SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    Responsive.horizontalPadding(context),
                    8,
                    Responsive.horizontalPadding(context),
                    8,
                  ),
                  // As wide as the invoice above it, not the whole window.
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: Responsive.formMaxWidth(context),
                      ),
                      child: ShimmerButton.child(
                        onPressed: () => _showPaymentSheet(context, invoice),
                        // Drawn smaller before it is cut: the amount is at
                        // the end.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Record payment, '
                            '${Money.withSymbol(sym, invoice.amountDue)} due',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  /// How much, who, and how it stands.
  Widget _buildLeadPanel(
    BuildContext context,
    InvoiceModel invoice,
    BillingSettings bs,
    String sym,
  ) {
    // A credit note is money we owe back. It cannot be paid late to us.
    final daysLate = invoice.isCreditNote ? 0 : invoice.overdueDays;
    final owed =
        bs.enablePaymentTracking &&
        !invoice.isNonTaxDocument &&
        !invoice.isCreditNote &&
        invoice.outstanding > 0;

    final amount = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Money.withSymbol(sym, invoice.grandTotal),
            style: AppTheme.display(34, color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!invoice.isSales)
              StatusBadge(invoice.typeLabel, color: AppTheme.textSec(context)),
            if (!invoice.isOverdue || daysLate == 0)
              StatusBadge(
                invoice.statusLabel,
                color: _statusColor(context, invoice.status),
              ),
            if (daysLate > 0)
              StatusBadge(
                daysLate == 1 ? '1 day late' : '$daysLate days late',
                color: AppTheme.danger(context),
              ),
            if (owed)
              Text(
                invoice.outstanding < invoice.grandTotal
                    ? '${Money.withSymbol(sym, invoice.outstanding)} still to pay'
                    : 'Not paid yet',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.danger(context),
                ),
              ),
          ],
        ),
      ],
    );
    final party = _buildParty(context, invoice);
    final line = Divider(height: 29, color: AppTheme.dividerC(context));

    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (Responsive.isMobile(context)) ...[
            amount,
            line,
            party,
          ] else
            Row(
              children: [
                Expanded(child: amount),
                const SizedBox(width: 24),
                Expanded(child: party),
              ],
            ),
          line,
          Text(
            [
              'Dated ${AppDates.day.format(invoice.invoiceDate)}',
              'due ${AppDates.day.format(invoice.dueDate)}',
              if (invoice.createdByName.isNotEmpty)
                'made by ${invoice.createdByName}',
            ].join(', '),
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParty(BuildContext context, InvoiceModel invoice) {
    final name = invoice.partyName.trim();
    final facts = [
      if (!invoice.isVendorSide && invoice.customerPhone.isNotEmpty)
        invoice.customerPhone,
      if (!invoice.isVendorSide && invoice.customerAddress.isNotEmpty)
        invoice.customerAddress,
      if (invoice.partyGstin.isNotEmpty) 'GSTIN: ${invoice.partyGstin}',
      if (invoice.placeOfSupply.isNotEmpty)
        'Place of supply: ${GstHelpers.stateLabel(invoice.placeOfSupply)}',
    ];
    return Row(
      children: [
        LetterBlock(name),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name.isEmpty ? 'No name' : name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              for (final fact in facts)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    fact,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The bill as it reads on paper: what was sold, what it comes to, what was
  /// paid.
  Widget _buildBillPanel(
    BuildContext context,
    InvoiceModel invoice,
    BillingSettings bs,
    String sym,
  ) {
    final items = invoice.items;
    final heading = Theme.of(context).textTheme.titleLarge;
    final line = Divider(height: 1, color: AppTheme.dividerC(context));
    // On a credit note the money goes the other way. "Due" below it would ask
    // the customer for what we owe them.
    final tracked =
        bs.enablePaymentTracking &&
        !invoice.isNonTaxDocument &&
        !invoice.isCreditNote;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            items.length == 1 ? '1 item' : '${items.length} items',
            style: heading,
          ),
          const SizedBox(height: 4),
          for (final (i, item) in items.indexed) ...[
            if (i > 0)
              Divider(height: 1, indent: 52, color: AppTheme.dividerC(context)),
            _buildItemRow(context, invoice, item, sym),
          ],
          const SizedBox(height: 4),
          line,
          const SizedBox(height: 8),
          // Beside each other, as on a paper bill, also when the page is wide.
          Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._buildSums(context, invoice, sym),
                  const SizedBox(height: 6),
                  line,
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text('Grand Total', style: heading),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            Money.withSymbol(sym, invoice.grandTotal),
                            style: AppTheme.display(
                              22,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (tracked ||
                      (bs.enablePaymentTracking &&
                          invoice.payments.isNotEmpty)) ...[
                    const SizedBox(height: 10),
                    line,
                    const SizedBox(height: 6),
                    for (final payment in invoice.payments)
                      _buildPaymentRow(
                        context,
                        payment,
                        sym,
                        back: invoice.isCreditNote,
                      ),
                  ],
                  if (tracked) ...[
                    // With one payment, its own row says the same.
                    if (invoice.payments.length != 1 ||
                        invoice.payments.single.amount != invoice.amountPaid)
                      _row(
                        context,
                        'Paid',
                        Money.withSymbol(sym, invoice.amountPaid),
                        color: AppTheme.success(context),
                      ),
                    // Without it the total, less what was paid, is not what is
                    // due.
                    if (invoice.creditedAmount > 0)
                      _row(
                        context,
                        'Credited',
                        '- ${Money.withSymbol(sym, invoice.creditedAmount)}',
                      ),
                    // Nothing is due on a draft yet, but a green ₹0 looks as
                    // if it were paid.
                    if (!invoice.isDraft)
                      _row(
                        context,
                        'Due',
                        Money.withSymbol(sym, invoice.outstanding),
                        strong: true,
                        color: invoice.outstanding > 0
                            ? AppTheme.danger(context)
                            : AppTheme.success(context),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 18, not 18.0.
  static String _rate(double rate) =>
      rate == rate.roundToDouble() ? '${rate.round()}' : '$rate';

  Widget _buildItemRow(
    BuildContext context,
    InvoiceModel invoice,
    InvoiceItem item,
    String sym,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      children: [
        ProductAvatar(look: ProductLook.named(item.productName), size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.productName,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  '${item.quantity} ${item.unit} x ${Money.withSymbol(sym, item.unitPrice)}',
                  if (item.discountPercent > 0) '${item.discountLabel} off',
                  if (item.taxRate > 0)
                    '${_rate(item.taxRate)}% tax '
                        '${invoice.taxInclusive ? 'included' : 'added'}',
                ].join(', '),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        RowAmount(
          Money.withSymbol(sym, invoice.amountOf(item)),
          style: AppTheme.display(
            15,
            weight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    ),
  );

  /// From the prices of the goods to the total: discounts, tax, rounding.
  List<Widget> _buildSums(
    BuildContext context,
    InvoiceModel invoice,
    String sym,
  ) => [
    _row(context, 'Subtotal', Money.withSymbol(sym, invoice.subtotal)),
    if (invoice.totalDiscount > 0)
      if (invoice.invoiceDiscount > 0 &&
          invoice.totalDiscount > invoice.invoiceDiscount) ...[
        _row(
          context,
          'Discount on items',
          '- ${Money.withSymbol(sym, invoice.totalDiscount - invoice.invoiceDiscount)}',
        ),
        _row(
          context,
          'Discount on the bill',
          '- ${Money.withSymbol(sym, invoice.invoiceDiscount)}',
        ),
      ] else
        _row(
          context,
          'Discount',
          '- ${Money.withSymbol(sym, invoice.totalDiscount)}',
        ),
    if (invoice.totalTax > 0)
      if (invoice.igstTotal > 0)
        _row(context, 'IGST', Money.withSymbol(sym, invoice.igstTotal))
      else if (invoice.cgstTotal > 0 || invoice.sgstTotal > 0) ...[
        _row(context, 'CGST', Money.withSymbol(sym, invoice.cgstTotal)),
        _row(context, 'SGST', Money.withSymbol(sym, invoice.sgstTotal)),
      ] else
        _row(
          context,
          invoice.taxLabel,
          Money.withSymbol(sym, invoice.totalTax),
        ),
    if (invoice.roundOff.abs() >= 0.005)
      _row(
        context,
        'Round off',
        '${invoice.roundOff > 0 ? '+' : '-'} ${Money.withSymbol(sym, invoice.roundOff.abs())}',
      ),
  ];

  /// Money that came in, or with [back] money that went back to the customer.
  Widget _buildPaymentRow(
    BuildContext context,
    PaymentRecord payment,
    String sym, {
    required bool back,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        ToyBlock(
          icon: switch (payment.method) {
            'upi' => Icons.qr_code_rounded,
            'card' => Icons.credit_card_rounded,
            'bank' => Icons.account_balance_rounded,
            'cheque' => Icons.edit_note_rounded,
            _ => Icons.payments_rounded,
          },
          color: back ? AppTheme.warningColor : AppTheme.successColor,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${back ? 'Given back' : 'Paid'} by ${payment.methodLabel}',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  AppDates.day.format(payment.date),
                  if (payment.referenceNumber.isNotEmpty)
                    'ref ${payment.referenceNumber}',
                ].join(', '),
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        RowAmount(
          Money.withSymbol(sym, payment.amount),
          style: AppTheme.display(
            15,
            weight: FontWeight.w700,
            color: back ? AppTheme.warning(context) : AppTheme.success(context),
          ),
        ),
      ],
    ),
  );

  bool _shouldShowUpiQr(InvoiceModel invoice, BillingSettings bs) =>
      UpiPaymentHelper.payloadForInvoice(
        invoice: invoice,
        settings: bs,
      ).isNotEmpty;

  bool _shouldShowPaymentReminder(InvoiceModel invoice) =>
      invoice.outstanding > 0 &&
      !invoice.isVendorSide &&
      !invoice.isCreditNote &&
      !invoice.isNonTaxDocument;

  Widget _buildPaymentReminderCard(
    BuildContext context,
    InvoiceModel invoice,
    BillingSettings bs,
  ) {
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This bill is not fully paid. Remind the customer in one tap.',
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () =>
                sharePaymentNudgeOnWhatsApp(context, invoice, settings: bs),
            icon: const Icon(Icons.chat_rounded, size: 18),
            label: const Text('WhatsApp Reminder'),
          ),
        ],
      ),
    );
  }

  Widget _buildUpiPaymentCard(
    BuildContext context,
    InvoiceModel invoice,
    BillingSettings bs,
    String sym,
  ) {
    final payload = UpiPaymentHelper.payloadForInvoice(
      invoice: invoice,
      settings: bs,
    );
    final due = invoice.outstanding;
    return GlassPanel(
      key: const Key('upi-payment-qr'),
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        children: [
          Text('Scan to pay', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(
            'Any UPI app can scan this',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 14),
          UpiQrView(data: payload),
          const SizedBox(height: 12),
          Text(
            'Amount due ${Money.withSymbol(sym, due)}',
            textAlign: TextAlign.center,
            style: AppTheme.display(
              18,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            bs.upiId.trim(),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: bs.upiId.trim()));
                  if (context.mounted) {
                    showSuccessSnackBar(context, 'UPI ID copied');
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy UPI ID'),
              ),
              TextButton.icon(
                onPressed: () =>
                    sharePaymentNudgeOnWhatsApp(context, invoice, settings: bs),
                icon: const Icon(Icons.chat_rounded, size: 16),
                label: const Text('WhatsApp Reminder'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool strong = false,
    Color? color,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: strong ? 15 : 14,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
              color: strong
                  ? AppTheme.textPri(context)
                  : AppTheme.textSec(context),
            ),
          ),
        ),
        const SizedBox(width: 12),
        RowAmount(
          value,
          share: .5,
          style: strong
              ? AppTheme.display(16, weight: FontWeight.w700, color: color)
              : TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: color ?? AppTheme.textPri(context),
                  fontFeatures: AppTheme.tabular,
                ),
        ),
      ],
    ),
  );

  Widget _buildComplianceCard(BuildContext context, InvoiceModel invoice) {
    final facts = [
      if (invoice.irn.isNotEmpty) 'IRN: ${invoice.irn}',
      if (invoice.ackNumber.isNotEmpty)
        'Ack: ${invoice.ackNumber}'
            '${invoice.ackDate.isNotEmpty ? ' (${invoice.ackDate})' : ''}',
      if (invoice.eWayBillNumber.isNotEmpty)
        'E-way bill: ${invoice.eWayBillNumber}'
            '${invoice.eWayBillDate.isNotEmpty ? ' (${invoice.eWayBillDate})' : ''}',
      if (invoice.transporterName.isNotEmpty ||
          invoice.vehicleNumber.isNotEmpty)
        [
          if (invoice.transporterName.isNotEmpty) invoice.transporterName,
          if (invoice.vehicleNumber.isNotEmpty)
            'vehicle ${invoice.vehicleNumber}',
          if (invoice.distanceKm > 0) '${invoice.distanceKm} km',
        ].join(', '),
    ];
    return GlassSectionCard(
      title: 'GST and dispatch',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, fact) in facts.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Text(
              fact,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLinkedOrders(BuildContext context, InvoiceModel invoice) =>
      RowPanel(
        children: [
          // A credit note keeps its bill where other bills keep their order.
          if (invoice.isCreditNote && invoice.creditedInvoiceId.isNotEmpty)
            AppListRow(
              icon: Icons.receipt_long_rounded,
              title: 'Bill',
              subtitle: 'Open the bill this credit note is for',
              onTap: () => Navigator.pushNamed(
                context,
                AppRoutes.invoiceDetail,
                arguments: invoice.creditedInvoiceId,
              ),
            )
          else if (invoice.linkedSalesOrderId.isNotEmpty)
            AppListRow(
              icon: Icons.shopping_cart_rounded,
              title: 'Sales order',
              subtitle: 'Open the order for this bill',
              onTap: () => Navigator.pushNamed(
                context,
                AppRoutes.salesOrderDetail,
                arguments: invoice.linkedSalesOrderId,
              ),
            ),
          if (invoice.linkedPurchaseOrderId.isNotEmpty)
            AppListRow(
              icon: Icons.local_shipping_rounded,
              accent: AppTheme.warningColor,
              title: 'Purchase order',
              subtitle: 'Open the order for this bill',
              onTap: () => Navigator.pushNamed(
                context,
                AppRoutes.purchaseOrderDetail,
                arguments: invoice.linkedPurchaseOrderId,
              ),
            ),
        ],
      );

  Color _statusColor(BuildContext context, InvoiceStatus s) {
    final outline = Theme.of(context).colorScheme.outline;
    return switch (s) {
      InvoiceStatus.draft => outline,
      InvoiceStatus.sent => AppTheme.info(context),
      InvoiceStatus.partiallyPaid => AppTheme.warning(context),
      InvoiceStatus.paid => AppTheme.success(context),
      InvoiceStatus.overdue => AppTheme.danger(context),
      InvoiceStatus.cancelled => outline,
      InvoiceStatus.refunded => AppTheme.indigo(context),
    };
  }

  void _handleAction(
    BuildContext context,
    String action,
    InvoiceModel invoice,
    dynamic bs,
  ) async {
    final billing = context.read<BillingProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final pdfService = BillingPdfService();

    /// Says [done], or why it was not. It said "done" in both cases.
    Future<void> tell(bool ok, String done, {bool leave = false}) async {
      if (!context.mounted) return;
      if (ok) {
        await showSuccessOverlay(context, message: done, popAfter: leave);
      } else {
        showErrorSnackBar(
          context,
          billing.errorMessage ?? 'That did not work. Try again.',
        );
      }
    }

    switch (action) {
      case 'send':
        await tell(await billing.markAsSent(invoice.id), 'Marked as sent');
        break;
      case 'payment':
        _showPaymentSheet(context, invoice);
        break;
      case 'print':
        try {
          final remembered = await InvoicePrintPrefs.loadInvoiceFormat();
          if (!context.mounted) return;
          final picked = await showInvoicePrintFormatSheet(
            context,
            selected: remembered,
          );
          if (picked == null) return;
          await InvoicePrintPrefs.saveInvoiceFormat(picked);
          await pdfService.printByFormat(invoice, bs, picked);
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Print failed: $e');
          }
        }
        break;
      case 'receipt':
        try {
          await InvoicePrintPrefs.saveInvoiceFormat(
            InvoicePrintFormat.thermal80,
          );
          await pdfService.printReceipt(invoice, bs, widthMm: 80);
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Print failed: $e');
          }
        }
        break;
      case 'receipt_58':
        try {
          await InvoicePrintPrefs.saveInvoiceFormat(
            InvoicePrintFormat.thermal58,
          );
          await pdfService.printReceipt(invoice, bs, widthMm: 58);
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Print failed: $e');
          }
        }
        break;
      case 'receipt_text_58':
      case 'receipt_text_80':
        try {
          final widthMm = action == 'receipt_text_58' ? 58.0 : 80.0;
          await pdfService.shareReceiptText(invoice, bs, widthMm: widthMm);
          if (context.mounted) {
            showSuccessSnackBar(context, 'Receipt text ready to share');
          }
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Receipt text share failed: $e');
          }
        }
        break;
      case 'escpos_58':
      case 'escpos_80':
        try {
          final width = action == 'escpos_58'
              ? EscPosReceiptService.width58mm
              : EscPosReceiptService.width80mm;
          final bytes = EscPosReceiptService.buildReceipt(
            invoice,
            bs,
            lineWidth: width,
          );
          await file_helper.saveAndShareFile(
            'escpos_${invoice.invoiceNumber}_${width == 32 ? '58mm' : '80mm'}.bin',
            bytes,
          );
          if (context.mounted) {
            showSuccessSnackBar(context, 'ESC/POS receipt exported');
          }
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'ESC/POS export failed: $e');
          }
        }
        break;
      case 'whatsapp':
        await shareInvoiceOnWhatsApp(context, invoice, settings: bs);
        break;
      case 'whatsapp_remind':
        await sharePaymentNudgeOnWhatsApp(context, invoice, settings: bs);
        break;
      case 'convert_to_invoice':
        if (user == null) {
          if (context.mounted) {
            showErrorSnackBar(context, 'You are signed out. Sign in again.');
          }
          return;
        }
        final nextNum = await billing.getNextInvoiceNumber(
          bs.invoicePrefix as String,
          type: InvoiceType.sales,
        );
        if (nextNum == null) {
          await tell(false, '');
          return;
        }
        if (!context.mounted) return;
        final now = DateTime.now();
        final converted = InvoiceModel(
          id: '',
          invoiceType: InvoiceType.sales,
          invoiceNumber: nextNum,
          customerId: invoice.customerId,
          customerName: invoice.customerName,
          customerPhone: invoice.customerPhone,
          customerAddress: invoice.customerAddress,
          customerGstin: invoice.customerGstin,
          placeOfSupply: invoice.placeOfSupply,
          isInterState: invoice.isInterState,
          cgstTotal: invoice.cgstTotal,
          sgstTotal: invoice.sgstTotal,
          igstTotal: invoice.igstTotal,
          reverseCharge: invoice.reverseCharge,
          taxEnabled: invoice.taxEnabled,
          taxInclusive: invoice.taxInclusive,
          currencyCode: invoice.currencyCode,
          exchangeRate: invoice.exchangeRate,
          status: InvoiceStatus.draft,
          items: invoice.items,
          discountPercent: invoice.discountPercent,
          discountAmount: invoice.discountAmount,
          taxLabel: invoice.taxLabel,
          subtotal: invoice.subtotal,
          totalDiscount: invoice.totalDiscount,
          invoiceDiscount: invoice.invoiceDiscount,
          totalTax: invoice.totalTax,
          roundOff: invoice.roundOff,
          grandTotal: invoice.grandTotal,
          amountDue: invoice.grandTotal,
          invoiceDate: now,
          dueDate: now.add(Duration(days: bs.defaultPaymentTermDays as int)),
          notes: invoice.notes,
          termsText: invoice.termsText,
          linkedSalesOrderId: invoice.linkedSalesOrderId,
          createdBy: user.uid,
          createdByName: user.name,
          createdAt: now,
          updatedAt: now,
        );
        final locs = context.read<SettingsProvider>().locations;
        final defLoc = locs.isNotEmpty ? locs.first : 'Main';
        final newId = await billing.addInvoice(
          converted,
          userId: user.uid,
          userName: user.name,
          defaultLocation: defLoc,
          autoCreateStandaloneSalesOrder: false,
          autoCreateStandalonePurchaseOrder: false,
        );
        if (newId == null) {
          await tell(false, '');
        } else if (context.mounted) {
          showSuccessSnackBar(context, 'Converted to Tax Invoice $nextNum');
          Navigator.pushReplacementNamed(
            context,
            AppRoutes.invoiceDetail,
            arguments: newId,
          );
        }
        break;
      case 'gst_compliance':
        await _showComplianceSheet(context, invoice, bs, billing);
        break;
      case 'export_razorpay':
        try {
          final json = IntegrationsPayloadService.toPrettyJson(
            IntegrationsPayloadService.buildRazorpayPaymentLinkPayload(
              invoice,
              bs,
            ),
          );
          await file_helper.saveAndShareFile(
            'razorpay_${invoice.invoiceNumber}.json',
            utf8.encode(json),
          );
          if (context.mounted) {
            showSuccessSnackBar(context, 'Razorpay file exported');
          }
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Export failed: $e');
          }
        }
        break;
      case 'export_shiprocket':
        try {
          final json = IntegrationsPayloadService.toPrettyJson(
            IntegrationsPayloadService.buildShiprocketOrderPayload(invoice),
          );
          await file_helper.saveAndShareFile(
            'shiprocket_${invoice.invoiceNumber}.json',
            utf8.encode(json),
          );
          if (context.mounted) {
            showSuccessSnackBar(context, 'Shiprocket file exported');
          }
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Export failed: $e');
          }
        }
        break;
      case 'share':
        try {
          await pdfService.shareInvoice(invoice, bs);
          if (context.mounted) {
            showSuccessSnackBar(context, 'PDF shared');
          }
        } catch (e) {
          if (context.mounted) {
            showErrorSnackBar(context, 'Share failed: $e');
          }
        }
        break;
      case 'creditNote':
        await Navigator.pushNamed(
          context,
          AppRoutes.creditNote,
          arguments: invoice,
        );
        break;
      case 'duplicate':
        final locations = context.read<SettingsProvider>().locations;
        final prefix = switch (invoice.invoiceType) {
          InvoiceType.purchase => bs.purchasePrefix,
          InvoiceType.deliveryChallan => bs.challanPrefix,
          InvoiceType.proforma => bs.proformaPrefix,
          InvoiceType.debitNote => bs.debitNotePrefix,
          _ => bs.invoicePrefix,
        };
        final num = await billing.getNextInvoiceNumber(
          prefix,
          type: invoice.invoiceType,
        );
        if (num != null) {
          final dup = billing.duplicateInvoice(
            source: invoice,
            invoiceNumber: num,
          );
          final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';
          if (user == null) {
            if (context.mounted) {
              showErrorSnackBar(context, 'You are signed out. Sign in again.');
            }
            return;
          }
          final copy = await billing.addInvoice(
            dup,
            userId: user.uid,
            userName: user.name,
            defaultLocation: defaultLoc,
            autoCreateStandaloneSalesOrder: false,
            autoCreateStandalonePurchaseOrder: false,
          );
          if (copy == null) {
            await tell(false, '');
          } else if (context.mounted) {
            showSuccessSnackBar(context, 'Invoice $num created');
          }
        } else {
          await tell(false, '');
        }
        break;
      case 'cancel':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Cancel Invoice?'),
            content: const Text('You cannot undo this.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Yes, Cancel'),
              ),
            ],
          ),
        );
        if (confirm == true) {
          if (user == null) {
            if (context.mounted) {
              showErrorSnackBar(context, 'You are signed out. Sign in again.');
            }
            return;
          }
          final ok = await billing.markAsCancelled(
            invoice.id,
            userId: user.uid,
            userName: user.name,
          );
          await tell(ok, 'Invoice cancelled');
        }
        break;
      case 'delete':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Delete Invoice?'),
            content: const Text('This draft invoice will be deleted forever.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  'Delete',
                  style: TextStyle(color: AppTheme.danger(context)),
                ),
              ),
            ],
          ),
        );
        if (confirm == true) {
          final ok = await billing.deleteInvoice(invoice.id);
          await tell(ok, 'Invoice deleted', leave: true);
        }
        break;
    }
  }

  Future<void> _showComplianceSheet(
    BuildContext context,
    InvoiceModel invoice,
    dynamic bs,
    BillingProvider billing,
  ) async {
    final irnCtrl = TextEditingController(text: invoice.irn);
    final ackNoCtrl = TextEditingController(text: invoice.ackNumber);
    final ackDateCtrl = TextEditingController(text: invoice.ackDate);
    final qrCtrl = TextEditingController(text: invoice.signedQrCode);
    final ewbNoCtrl = TextEditingController(text: invoice.eWayBillNumber);
    final ewbDateCtrl = TextEditingController(text: invoice.eWayBillDate);
    final vehicleCtrl = TextEditingController(text: invoice.vehicleNumber);
    final transpNameCtrl = TextEditingController(text: invoice.transporterName);
    final transpIdCtrl = TextEditingController(text: invoice.transporterId);
    final distCtrl = TextEditingController(
      text: invoice.distanceKm > 0 ? '${invoice.distanceKm}' : '',
    );

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: Responsive.sheetConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SheetFields(
        controllers: [
          irnCtrl,
          ackNoCtrl,
          ackDateCtrl,
          qrCtrl,
          ewbNoCtrl,
          ewbDateCtrl,
          vehicleCtrl,
          transpNameCtrl,
          transpIdCtrl,
          distCtrl,
        ],
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(sheetCtx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'E-Invoice & E-Way Bill',
                  style: Theme.of(sheetCtx).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Export the file for the e-invoice or e-way bill website. Or write '
                  'the IRN and e-way bill number you got here.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSec(sheetCtx),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: irnCtrl,
                  decoration: const InputDecoration(labelText: 'IRN'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ackNoCtrl,
                        decoration: const InputDecoration(labelText: 'Ack No'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: ackDateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ack Date',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: qrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Signed QR String',
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ewbNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'E-Way Bill No',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: ewbDateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'EWB Date',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: vehicleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Vehicle No',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: distCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Distance (km)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: transpNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Transporter Name',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: transpIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Transporter ID',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(sheetCtx, 'einvoice_json'),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('E-Invoice JSON'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(sheetCtx, 'ewb_json'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 16),
                      label: const Text('E-Way Bill JSON'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ShimmerButton(
                  label: 'Save GST details',
                  onPressed: () => Navigator.pop(sheetCtx, 'save'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final updated = invoice.copyWith(
      irn: irnCtrl.text.trim(),
      ackNumber: ackNoCtrl.text.trim(),
      ackDate: ackDateCtrl.text.trim(),
      signedQrCode: qrCtrl.text.trim(),
      eWayBillNumber: ewbNoCtrl.text.trim(),
      eWayBillDate: ewbDateCtrl.text.trim(),
      vehicleNumber: vehicleCtrl.text.trim().toUpperCase(),
      transporterName: transpNameCtrl.text.trim(),
      transporterId: transpIdCtrl.text.trim(),
      distanceKm: int.tryParse(distCtrl.text.trim()) ?? 0,
      updatedAt: DateTime.now(),
    );

    if (action == null || !context.mounted) return;
    if (action == 'save') {
      final ok = await billing.updateInvoice(updated);
      if (context.mounted) {
        if (ok) {
          showSuccessSnackBar(context, 'GST details saved');
        } else {
          showErrorSnackBar(context, 'Could not save GST details');
        }
      }
      return;
    }
    if (action == 'einvoice_json') {
      final issues = GstComplianceService.validateForEinvoice(updated, bs);
      if (issues.isNotEmpty) {
        showErrorSnackBar(context, issues.first);
        return;
      }
      final json = GstComplianceService.buildEinvoiceJson(updated, bs);
      await file_helper.saveAndShareFile(
        'einvoice_${updated.invoiceNumber}.json',
        utf8.encode(json),
      );
      if (context.mounted) {
        showSuccessSnackBar(context, 'E-Invoice JSON exported');
      }
      return;
    }
    if (action == 'ewb_json') {
      final json = GstComplianceService.buildEWayBillJson(updated, bs);
      await file_helper.saveAndShareFile(
        'ewaybill_${updated.invoiceNumber}.json',
        utf8.encode(json),
      );
      if (context.mounted) {
        showSuccessSnackBar(context, 'E-Way Bill JSON exported');
      }
    }
  }

  void _showPaymentSheet(BuildContext context, InvoiceModel invoice) {
    showModalBottomSheet(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => RecordPaymentSheet(
        invoiceId: invoice.id,
        invoiceNumber: invoice.invoiceNumber,
        amountDue: invoice.amountDue,
        currencySymbol: context
            .read<BillingSettingsProvider>()
            .settings
            .currencySymbol,
      ),
    );
  }
}

/// Resolves [routeArgument] as either a Firestore document id or a display invoice number.
class InvoiceDetailRouteEntry extends StatelessWidget {
  const InvoiceDetailRouteEntry({super.key, required this.routeArgument});

  final String routeArgument;

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final byId = billing.getInvoiceById(routeArgument);
    final resolvedId = byId != null
        ? routeArgument
        : (billing.getInvoiceByInvoiceNumber(routeArgument)?.id ??
              routeArgument);
    return InvoiceDetailScreen(invoiceId: resolvedId);
  }
}
