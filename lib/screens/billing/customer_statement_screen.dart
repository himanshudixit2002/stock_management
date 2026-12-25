import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import 'dart:typed_data';
import '../../services/billing_pdf_service.dart';
import '../../utils/dialogs.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/searchable_picker.dart'
    show showSearchablePicker, PickerItem;
import 'package:printing/printing.dart';
import '../../utils/currency.dart';
import 'widgets/statement_view.dart';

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
        showErrorSnackBar(context, 'Could not make PDF: $e');
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _chooseCustomer() async {
    final customers = context.read<CustomerProvider>().activeCustomers;
    final value = await showSearchablePicker(
      context: context,
      items: customers
          .map(
            (c) => PickerItem(
              value: c.id,
              label: c.name,
              subtitle: c.phone,
              leading: LetterBlock(c.name, size: 36),
            ),
          )
          .toList(),
      selectedValue: _selectedCustomerId,
      title: 'Select Customer',
    );
    if (value == null || !mounted) return;
    _pick(value);
  }

  void _pick(String id) {
    final c = context.read<CustomerProvider>().activeCustomers.firstWhere(
      (c) => c.id == id,
    );
    setState(() {
      _selectedCustomerId = c.id;
      _selectedCustomerName = c.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final bs = context.watch<BillingSettingsProvider>().settings;
    final parties = context.watch<CustomerProvider>();
    final nobody = parties.activeCustomers.isEmpty && !parties.isLoading;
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

    final owes = <String, double>{};
    for (final inv in billing.invoices) {
      if (!inv.isSales) continue;
      owes[inv.customerId] = (owes[inv.customerId] ?? 0) + inv.outstanding;
    }

    return StatementView(
      people: [
        for (final c in parties.activeCustomers)
          (id: c.id, name: c.name, phone: c.phone, owes: owes[c.id] ?? 0),
      ],
      chosenId: _selectedCustomerId,
      onPick: _pick,
      title: 'Customer Statement',
      partyName: _selectedCustomerName,
      icon: Icons.people_alt_rounded,
      askTitle: nobody ? 'No customers yet' : 'For which customer?',
      askText: nobody
          ? 'Add a customer first. Then you can make their statement here.'
          : 'You will see all their bills and what is left to pay. '
                'You can also make a PDF of it.',
      askButton: 'Choose customer',
      onChoose: nobody ? null : _chooseCustomer,
      from: _startDate,
      to: _endDate,
      onFrom: (d) => setState(() => _startDate = d),
      onTo: (d) => setState(() => _endDate = d),
      symbol: Money.symbolOrFallback(bs.currencySymbol),
      leftToPay: outstanding,
      sums: [
        ('Billed', totalInvoiced),
        ('Paid', totalPaid),
        // Shown whenever there is any, so that billed less paid less credited
        // comes to what is left. Without it a credited balance looked like an
        // arithmetic error.
        if (totalCredited > 0) ('Credited', totalCredited),
      ],
      invoices: invoices,
      makingPdf: _isGenerating,
      onMakePdf: _generatePdf,
    );
  }
}
