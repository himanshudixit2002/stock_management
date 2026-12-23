// ignore_for_file: use_build_context_synchronously
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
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
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/responsive.dart';
import '../../utils/upi_payment_helper.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/upi_qr_view.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/animations.dart';
import '../../widgets/success_overlay.dart';
import 'record_payment_sheet.dart';
import '../../utils/currency.dart';

class InvoiceDetailScreen extends StatelessWidget {
  final String invoiceId;
  const InvoiceDetailScreen({super.key, required this.invoiceId});

  static final _dateFormat = DateFormat('dd MMM yyyy');
  static final _numFormat = NumberFormat('#,##0.00');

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
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: billing.errorMessage != null
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 48,
                          color: AppTheme.textSec(context),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          billing.errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.textPri(context),
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () {
                            final cid = context
                                .read<ProductProvider>()
                                .companyId;
                            if (cid.isNotEmpty) {
                              billing.initialize(companyId: cid);
                            }
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry'),
                        ),
                      ],
                    )
                  : NotFoundState(
                      icon: Icons.receipt_long_rounded,
                      title: 'Invoice not found',
                      message:
                          'This invoice may have been deleted or is no longer '
                          'available.',
                      onGoBack: () => Navigator.of(context).pop(),
                    ),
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
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                invoice.invoiceNumber,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (invoice.partyName.isNotEmpty)
                Text(
                  invoice.partyName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: Theme.of(
                      context,
                    ).appBarTheme.foregroundColor?.withValues(alpha: 0.85),
                  ),
                ),
            ],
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
                    child: Text('Duplicate Document'),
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
                  _buildStatusBanner(context, invoice, sym),
                  const SizedBox(height: 16),
                  invoice.isVendorSide
                      ? _buildVendorCard(context, invoice)
                      : _buildCustomerCard(context, invoice),
                  const SizedBox(height: 12),
                  _buildDatesCard(context, invoice),
                  const SizedBox(height: 12),
                  _buildDocumentIdRow(context, invoice),
                  const SizedBox(height: 12),
                  _buildItemsCard(context, invoice, bs, sym),
                  const SizedBox(height: 12),
                  _buildTotalsCard(context, invoice, bs, sym),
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
                  if (bs.enablePaymentTracking &&
                      invoice.payments.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildPaymentsCard(context, invoice, sym),
                  ],
                  if (invoice.notes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildNotesCard(context, invoice),
                  ],
                  if (invoice.linkedSalesOrderId.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildLinkedSalesOrder(context, invoice),
                  ],
                  if (invoice.linkedPurchaseOrderId.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildLinkedPurchaseOrder(context, invoice),
                  ],
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar:
            (!invoice.isPaid &&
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
                      child: ShimmerButton(
                        label:
                            'Record Payment ($sym${_numFormat.format(invoice.amountDue)} due)',
                        icon: Icons.payment_rounded,
                        onPressed: () => _showPaymentSheet(context, invoice),
                      ),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildStatusBanner(
    BuildContext context,
    InvoiceModel invoice,
    String sym,
  ) {
    final color = _statusColor(context, invoice.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(_statusIcon(invoice.status), color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invoice.statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontSize: 15,
                  ),
                ),
                if (invoice.overdueDays > 0)
                  Text(
                    '${invoice.overdueDays} days overdue',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: color),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // With the currency, and allowed to scale down rather than squeeze
          // the status to nothing at larger text sizes.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '$sym${_numFormat.format(invoice.grandTotal)}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.tint(context, AppTheme.primary(context)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.person_rounded,
              color: AppTheme.primary(context),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invoice.customerName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (invoice.customerPhone.isNotEmpty)
                  Text(
                    invoice.customerPhone,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                if (invoice.customerAddress.isNotEmpty)
                  Text(
                    invoice.customerAddress,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                if (invoice.customerGstin.isNotEmpty)
                  Text(
                    'GSTIN: ${invoice.customerGstin}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                if (invoice.placeOfSupply.isNotEmpty)
                  Text(
                    'Place of Supply: ${GstHelpers.stateLabel(invoice.placeOfSupply)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVendorCard(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.tint(context, AppTheme.warning(context)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.store_rounded,
              color: AppTheme.warning(context),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Flexible: a long vendor name pushed the pill off the card.
                    Flexible(
                      child: Text(
                        invoice.vendorName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.tint(
                          context,
                          AppTheme.warning(context),
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        invoice.typeLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.warning(context),
                        ),
                      ),
                    ),
                  ],
                ),
                if (invoice.vendorGstin.isNotEmpty)
                  Text(
                    'GSTIN: ${invoice.vendorGstin}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                if (invoice.placeOfSupply.isNotEmpty)
                  Text(
                    'Place of Supply: ${GstHelpers.stateLabel(invoice.placeOfSupply)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentIdRow(BuildContext context, InvoiceModel invoice) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Clipboard.setData(ClipboardData(text: invoice.id));
          showInfoSnackBar(context, 'Document ID copied');
        },
        child: GlassPanel(
          borderRadius: 14,
          useContentVariant: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Document ID',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textTer(context),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      invoice.id,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSec(context),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.copy_rounded,
                size: 18,
                color: AppTheme.textTer(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDatesCard(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: _miniInfo(
              'Invoice Date',
              _dateFormat.format(invoice.invoiceDate),
              context,
            ),
          ),
          Expanded(
            child: _miniInfo(
              'Due Date',
              _dateFormat.format(invoice.dueDate),
              context,
            ),
          ),
          Expanded(
            child: _miniInfo('Created By', invoice.createdByName, context),
          ),
        ],
      ),
    );
  }

  Widget _miniInfo(String label, String value, BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.textSec(context),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    );
  }

  Widget _buildItemsCard(
    BuildContext context,
    InvoiceModel invoice,
    dynamic bs,
    String sym,
  ) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Items (${invoice.items.length})',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.textTer(context),
            ),
          ),
          const SizedBox(height: 8),
          ...invoice.items.asMap().entries.map((e) {
            final i = e.key;
            final item = e.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${i + 1}.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.productName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${item.quantity} ${item.unit} x $sym${_numFormat.format(item.unitPrice)}'
                          '${item.discountPercent > 0 ? ' - ${item.discountLabel} disc' : ''}'
                          '${item.taxRate > 0 ? ' ${invoice.taxInclusive ? 'incl.' : '+'} ${item.taxRate}% tax' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '$sym${_numFormat.format(invoice.amountOf(item))}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTotalsCard(
    BuildContext context,
    InvoiceModel invoice,
    dynamic bs,
    String sym,
  ) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          _row(
            'Subtotal',
            '$sym${_numFormat.format(invoice.subtotal)}',
            context,
          ),
          if (invoice.totalDiscount > 0)
            if (invoice.invoiceDiscount > 0 &&
                invoice.totalDiscount > invoice.invoiceDiscount) ...[
              _row(
                'Line Discount',
                '- $sym${_numFormat.format(invoice.totalDiscount - invoice.invoiceDiscount)}',
                context,
                color: AppTheme.danger(context),
              ),
              _row(
                'Invoice Discount',
                '- $sym${_numFormat.format(invoice.invoiceDiscount)}',
                context,
                color: AppTheme.danger(context),
              ),
            ] else ...[
              _row(
                'Total Discount',
                '- $sym${_numFormat.format(invoice.totalDiscount)}',
                context,
                color: AppTheme.danger(context),
              ),
            ],
          if (invoice.totalTax > 0)
            if (invoice.igstTotal > 0)
              _row(
                'IGST',
                '$sym${_numFormat.format(invoice.igstTotal)}',
                context,
              )
            else if (invoice.cgstTotal > 0 || invoice.sgstTotal > 0) ...[
              _row(
                'CGST',
                '$sym${_numFormat.format(invoice.cgstTotal)}',
                context,
              ),
              _row(
                'SGST',
                '$sym${_numFormat.format(invoice.sgstTotal)}',
                context,
              ),
            ] else
              _row(
                invoice.taxLabel,
                '$sym${_numFormat.format(invoice.totalTax)}',
                context,
              ),
          if (invoice.roundOff.abs() >= 0.005)
            _row(
              'Round Off',
              '${invoice.roundOff > 0 ? '+' : '-'} $sym${_numFormat.format(invoice.roundOff.abs())}',
              context,
            ),
          const Divider(height: 16),
          _row(
            'Grand Total',
            '$sym${_numFormat.format(invoice.grandTotal)}',
            context,
            bold: true,
            size: 16,
          ),
          if (bs.enablePaymentTracking && !invoice.isNonTaxDocument) ...[
            const SizedBox(height: 4),
            _row(
              'Paid',
              '$sym${_numFormat.format(invoice.amountPaid)}',
              context,
              color: AppTheme.successColor,
            ),
            _row(
              'Due',
              '$sym${_numFormat.format(invoice.outstanding)}',
              context,
              bold: true,
              color: invoice.outstanding > 0
                  ? AppTheme.dangerColor
                  : AppTheme.successColor,
            ),
          ],
        ],
      ),
    );
  }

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
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Payment still due. Send a WhatsApp reminder in one tap.',
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
          TextButton.icon(
            onPressed: () =>
                sharePaymentNudgeOnWhatsApp(context, invoice, settings: bs),
            icon: const Icon(Icons.chat_rounded, size: 16),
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
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Text(
            'Scan to pay',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Ask the customer to scan with any UPI app',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 12),
          UpiQrView(data: payload),
          const SizedBox(height: 10),
          Text(
            bs.upiId.trim(),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            'Amount due $sym${_numFormat.format(due)}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.danger(context),
            ),
          ),
          const SizedBox(height: 8),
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
    String label,
    String value,
    BuildContext context, {
    bool bold = false,
    double size = 13,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: size,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: bold
                    ? AppTheme.textPri(context)
                    : AppTheme.textSec(context),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: size,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: color ?? AppTheme.textPri(context),
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentsCard(
    BuildContext context,
    InvoiceModel invoice,
    String sym,
  ) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Payment History',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.textTer(context),
            ),
          ),
          const SizedBox(height: 8),
          ...invoice.payments.map(
            (p) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.successColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: AppTheme.successColor,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$sym${_numFormat.format(p.amount)} via ${p.methodLabel}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${_dateFormat.format(p.date)}${p.referenceNumber.isNotEmpty ? ' • Ref: ${p.referenceNumber}' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComplianceCard(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'GST Compliance / Dispatch',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.textTer(context),
            ),
          ),
          const SizedBox(height: 6),
          if (invoice.irn.isNotEmpty)
            Text('IRN: ${invoice.irn}', style: const TextStyle(fontSize: 12)),
          if (invoice.ackNumber.isNotEmpty)
            Text(
              'Ack: ${invoice.ackNumber}'
              '${invoice.ackDate.isNotEmpty ? ' (${invoice.ackDate})' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
          if (invoice.eWayBillNumber.isNotEmpty)
            Text(
              'E-Way Bill: ${invoice.eWayBillNumber}'
              '${invoice.eWayBillDate.isNotEmpty ? ' (${invoice.eWayBillDate})' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
          if (invoice.transporterName.isNotEmpty ||
              invoice.vehicleNumber.isNotEmpty)
            Text(
              [
                if (invoice.transporterName.isNotEmpty) invoice.transporterName,
                if (invoice.vehicleNumber.isNotEmpty)
                  'Vehicle: ${invoice.vehicleNumber}',
                if (invoice.distanceKm > 0) '${invoice.distanceKm} km',
              ].join(' · '),
              style: const TextStyle(fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _buildNotesCard(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Notes',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.textTer(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(invoice.notes, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildLinkedSalesOrder(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          leading: const Icon(Icons.link_rounded, color: AppTheme.infoColor),
          title: const Text(
            'Linked Sales Order',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            invoice.linkedSalesOrderId,
            style: const TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.salesOrderDetail,
            arguments: invoice.linkedSalesOrderId,
          ),
        ),
      ),
    );
  }

  Widget _buildLinkedPurchaseOrder(BuildContext context, InvoiceModel invoice) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          leading: const Icon(Icons.link_rounded, color: AppTheme.warningColor),
          title: const Text(
            'Linked Purchase Order',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            invoice.linkedPurchaseOrderId,
            style: const TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.purchaseOrderDetail,
            arguments: invoice.linkedPurchaseOrderId,
          ),
        ),
      ),
    );
  }

  Color _statusColor(BuildContext context, InvoiceStatus s) {
    final outline = Theme.of(context).colorScheme.outline;
    return switch (s) {
      InvoiceStatus.draft => outline,
      InvoiceStatus.sent => AppTheme.info(context),
      InvoiceStatus.partiallyPaid => AppTheme.warning(context),
      InvoiceStatus.paid => AppTheme.success(context),
      InvoiceStatus.overdue => AppTheme.danger(context),
      InvoiceStatus.cancelled => outline,
      InvoiceStatus.refunded => AppTheme.indigoColor,
    };
  }

  IconData _statusIcon(InvoiceStatus s) => switch (s) {
    InvoiceStatus.draft => Icons.edit_note_rounded,
    InvoiceStatus.sent => Icons.send_rounded,
    InvoiceStatus.partiallyPaid => Icons.hourglass_bottom_rounded,
    InvoiceStatus.paid => Icons.check_circle_rounded,
    InvoiceStatus.overdue => Icons.warning_amber_rounded,
    InvoiceStatus.cancelled => Icons.cancel_rounded,
    InvoiceStatus.refunded => Icons.replay_rounded,
  };

  void _handleAction(
    BuildContext context,
    String action,
    InvoiceModel invoice,
    dynamic bs,
  ) async {
    final billing = context.read<BillingProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final pdfService = BillingPdfService();

    switch (action) {
      case 'send':
        await billing.markAsSent(invoice.id);
        if (context.mounted) {
          await showSuccessOverlay(
            context,
            message: 'Marked as sent',
            popAfter: false,
          );
        }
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
            showErrorSnackBar(context, 'Please sign in again to continue.');
          }
          return;
        }
        final nextNum = await billing.getNextInvoiceNumber(
          bs.invoicePrefix as String,
          type: InvoiceType.sales,
        );
        if (nextNum == null || !context.mounted) return;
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
        if (newId != null && context.mounted) {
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
            showSuccessSnackBar(context, 'Razorpay payload exported');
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
            showSuccessSnackBar(context, 'Shiprocket payload exported');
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
            showSuccessSnackBar(context, 'PDF shared successfully');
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
          final locations = context.read<SettingsProvider>().locations;
          final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';
          if (user == null) {
            if (context.mounted) {
              showErrorSnackBar(context, 'Please sign in again to continue.');
            }
            return;
          }
          await billing.addInvoice(
            dup,
            userId: user.uid,
            userName: user.name,
            defaultLocation: defaultLoc,
            autoCreateStandaloneSalesOrder: false,
            autoCreateStandalonePurchaseOrder: false,
          );
          if (context.mounted) {
            showSuccessSnackBar(context, 'Invoice $num created');
          }
        }
        break;
      case 'cancel':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Cancel Invoice?'),
            content: const Text('This action cannot be undone.'),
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
              showErrorSnackBar(context, 'Please sign in again to continue.');
            }
            return;
          }
          await billing.markAsCancelled(
            invoice.id,
            userId: user.uid,
            userName: user.name,
          );
          if (context.mounted) {
            await showSuccessOverlay(
              context,
              message: 'Invoice cancelled',
              popAfter: false,
            );
          }
        }
        break;
      case 'delete':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Delete Invoice?'),
            content: const Text(
              'This will permanently delete this draft invoice.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: AppTheme.dangerColor),
                ),
              ),
            ],
          ),
        );
        if (confirm == true) {
          await billing.deleteInvoice(invoice.id);
          if (context.mounted) {
            await showSuccessOverlay(context, message: 'Invoice deleted');
          }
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
      builder: (sheetCtx) => Padding(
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
              const Text(
                'E-Invoice & E-Way Bill',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Export portal-ready JSON for IRP / EWB upload, or record the '
                'returned IRN and E-Way Bill details here.',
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
                      decoration: const InputDecoration(labelText: 'Ack Date'),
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
                      decoration: const InputDecoration(labelText: 'EWB Date'),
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
              FilledButton(
                onPressed: () => Navigator.pop(sheetCtx, 'save'),
                child: const Text('Save Compliance Details'),
              ),
            ],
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

    irnCtrl.dispose();
    ackNoCtrl.dispose();
    ackDateCtrl.dispose();
    qrCtrl.dispose();
    ewbNoCtrl.dispose();
    ewbDateCtrl.dispose();
    vehicleCtrl.dispose();
    transpNameCtrl.dispose();
    transpIdCtrl.dispose();
    distCtrl.dispose();

    if (action == null || !context.mounted) return;
    if (action == 'save') {
      final ok = await billing.updateInvoice(updated);
      if (context.mounted) {
        if (ok) {
          showSuccessSnackBar(context, 'Compliance details saved');
        } else {
          showErrorSnackBar(context, 'Could not save compliance details');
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
