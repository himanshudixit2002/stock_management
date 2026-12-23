import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import 'dart:typed_data';
import '../../services/billing_pdf_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animations.dart';
import '../../widgets/searchable_picker.dart'
    show showSearchablePicker, PickerItem;
import 'package:printing/printing.dart';
import '../../utils/currency.dart';

class CustomerStatementScreen extends StatefulWidget {
  const CustomerStatementScreen({super.key});

  @override
  State<CustomerStatementScreen> createState() =>
      _CustomerStatementScreenState();
}

class _CustomerStatementScreenState extends State<CustomerStatementScreen> {
  String? _selectedCustomerId;
  String _selectedCustomerName = '';
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _endDate = DateTime.now();
  bool _isGenerating = false;

  static final _numFmt = NumberFormat('#,##0.00');

  List<InvoiceModel> _getFilteredInvoices(BillingProvider billing) {
    if (_selectedCustomerId == null) return [];
    // Credit notes included: a statement is a list of documents, and the
    // customer needs to see the credit that explains their balance. Leaving
    // them out is why this screen told a customer they owed 1,000 on an invoice
    // the workspace had already credited 400 of.
    return billing
        .statementDocumentsForCustomer(_selectedCustomerId!)
        .where(
          (i) =>
              !i.isCancelled &&
              !i.invoiceDate.isBefore(_startDate) &&
              !i.invoiceDate.isAfter(_endDate.add(const Duration(days: 1))),
        )
        .toList()
      ..sort((a, b) => a.invoiceDate.compareTo(b.invoiceDate));
  }

  Future<void> _generatePdf() async {
    if (_selectedCustomerId == null) return;
    setState(() => _isGenerating = true);
    final billing = context.read<BillingProvider>();
    final bs = context.read<BillingSettingsProvider>().settings;
    final invoices = _getFilteredInvoices(billing);
    final pdfService = BillingPdfService();

    try {
      final result = await pdfService.generateCustomerStatement(
        customerName: _selectedCustomerName,
        invoices: invoices,
        startDate: _startDate,
        endDate: _endDate,
        bs: bs,
      );
      if (mounted) {
        await Printing.layoutPdf(
          onLayout: (_) async => Uint8List.fromList(result.bytes),
        );
      }
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(context, 'Failed to generate PDF: $e');
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final bs = context.watch<BillingSettingsProvider>().settings;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final customers = context.watch<CustomerProvider>().activeCustomers;
    final invoices = _getFilteredInvoices(billing);

    double totalInvoiced = 0, totalPaid = 0, totalCredited = 0;
    for (final inv in invoices) {
      if (inv.isCreditNote) {
        // A credit note is money going the other way. Adding its grandTotal to
        // "invoiced" would inflate both sides of the statement.
        totalCredited += inv.grandTotal;
        continue;
      }
      totalInvoiced += inv.grandTotal;
      totalPaid += inv.amountPaid;
    }
    // Derived from the same getter the invoice screen uses, so the statement
    // and the invoice cannot disagree about one customer's balance.
    final outstanding = invoices.fold<double>(0, (s, i) => s + i.outstanding);

    return Scaffold(
      appBar: AppBar(title: const Text('Customer Statement')),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.formMaxWidth(context),
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                Responsive.horizontalPadding(context),
                12,
                Responsive.horizontalPadding(context),
                80,
              ),
              children: [
                GlassPanel(
                  borderRadius: 14,
                  useContentVariant: true,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select Customer',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textTer(context),
                        ),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () async {
                          final value = await showSearchablePicker(
                            context: context,
                            items: customers
                                .map(
                                  (c) => PickerItem(
                                    value: c.id,
                                    label: c.name,
                                    subtitle: c.phone,
                                  ),
                                )
                                .toList(),
                            selectedValue: _selectedCustomerId,
                            title: 'Select Customer',
                          );
                          if (value != null) {
                            final c = customers.firstWhere(
                              (c) => c.id == value,
                            );
                            setState(() {
                              _selectedCustomerId = c.id;
                              _selectedCustomerName = c.name;
                            });
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: AppTheme.dividerC(context),
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _selectedCustomerName.isEmpty
                                      ? 'Choose customer'
                                      : _selectedCustomerName,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: _selectedCustomerName.isEmpty
                                        ? AppTheme.textMuted
                                        : AppTheme.textPri(context),
                                  ),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassPanel(
                  borderRadius: 14,
                  useContentVariant: true,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: _DateTile(
                          label: 'From',
                          date: _startDate,
                          onPicked: (d) => setState(() => _startDate = d),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _DateTile(
                          label: 'To',
                          date: _endDate,
                          onPicked: (d) => setState(() => _endDate = d),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_selectedCustomerId != null) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _MiniStat(
                        label: 'Invoiced',
                        value: '$sym${_numFmt.format(totalInvoiced)}',
                        color: AppTheme.primaryColor,
                      ),
                      const SizedBox(width: 8),
                      _MiniStat(
                        label: 'Paid',
                        value: '$sym${_numFmt.format(totalPaid)}',
                        color: AppTheme.successColor,
                      ),
                      // Shown whenever there is any, so Invoiced − Paid −
                      // Credited visibly reconciles to Outstanding. Without it a
                      // credited balance looked like an arithmetic error.
                      if (totalCredited > 0) ...[
                        const SizedBox(width: 8),
                        _MiniStat(
                          label: 'Credited',
                          value: '$sym${_numFmt.format(totalCredited)}',
                          color: AppTheme.warningColor,
                        ),
                      ],
                      const SizedBox(width: 8),
                      _MiniStat(
                        label: 'Outstanding',
                        value: '$sym${_numFmt.format(outstanding)}',
                        color: AppTheme.dangerColor,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (invoices.isEmpty)
                    const EmptyStateWidget(
                      icon: Icons.receipt_long_rounded,
                      title: 'No invoices in this period',
                      subtitle: 'Try widening the date range above',
                    )
                  else
                    ...invoices.asMap().entries.map(
                      (e) => FadeSlideIn(
                        index: e.key,
                        child: _InvoiceRow(invoice: e.value, sym: sym),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: _selectedCustomerId != null && invoices.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: _isGenerating ? null : _generatePdf,
              icon: _isGenerating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded),
              label: const Text('Generate PDF'),
            )
          : null,
    );
  }
}

class _DateTile extends StatelessWidget {
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onPicked;
  const _DateTile({
    required this.label,
    required this.date,
    required this.onPicked,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2020),
          lastDate: DateTime.now(),
        );
        if (picked != null) onPicked(picked);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.dividerC(context)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_today,
              size: 16,
              color: AppTheme.textTer(context),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textTer(context),
                  ),
                ),
                Text(
                  DateFormat('dd MMM yyyy').format(date),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GlassPanel(
        borderRadius: 10,
        useContentVariant: true,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Column(
          children: [
            // Scaled down rather than wrapped: "Outstanding" broke across two
            // lines in a quarter of a phone's width.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  final InvoiceModel invoice;
  final String sym;
  const _InvoiceRow({required this.invoice, required this.sym});

  static final _dateFmt = DateFormat('dd MMM yyyy');
  static final _numFmt = NumberFormat('#,##0.00');

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassPanel(
        borderRadius: 12,
        useContentVariant: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.pushNamed(
              context,
              AppRoutes.invoiceDetail,
              arguments: invoice.id,
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          invoice.invoiceNumber,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${_dateFmt.format(invoice.invoiceDate)} · ${invoice.statusLabel}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$sym${_numFmt.format(invoice.grandTotal)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        invoice.amountDue > 0
                            ? 'Due: $sym${_numFmt.format(invoice.amountDue)}'
                            : 'Paid',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: invoice.amountDue > 0
                              ? AppTheme.dangerColor
                              : AppTheme.successColor,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: AppTheme.textTer(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
