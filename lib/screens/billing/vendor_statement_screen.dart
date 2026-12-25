import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:typed_data';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../utils/dialogs.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/searchable_picker.dart'
    show showSearchablePicker, PickerItem;
import 'package:printing/printing.dart';
import '../../utils/currency.dart';
import 'widgets/statement_view.dart';

class VendorStatementScreen extends StatefulWidget {
  const VendorStatementScreen({super.key});

  @override
  State<VendorStatementScreen> createState() => _VendorStatementScreenState();
}

class _VendorStatementScreenState extends State<VendorStatementScreen> {
  String? _selectedVendorId;
  String _selectedVendorName = '';
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _endDate = DateTime.now();
  bool _isGenerating = false;

  List<InvoiceModel> _getFilteredInvoices(BillingProvider billing) {
    if (_selectedVendorId == null) return [];
    return billing
        .invoicesForVendor(_selectedVendorId!)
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
    if (_selectedVendorId == null) return;
    setState(() => _isGenerating = true);
    final billing = context.read<BillingProvider>();
    final bs = context.read<BillingSettingsProvider>().settings;
    final invoices = _getFilteredInvoices(billing);
    final pdfService = BillingPdfService();

    try {
      final result = await pdfService.generateVendorStatement(
        vendorName: _selectedVendorName,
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

  Future<void> _chooseVendor() async {
    final vendors = context.read<VendorProvider>().activeVendors;
    final value = await showSearchablePicker(
      context: context,
      items: vendors
          .map(
            (v) => PickerItem(
              value: v.id,
              label: v.name,
              subtitle: v.phone,
              leading: LetterBlock(v.name, size: 36),
            ),
          )
          .toList(),
      selectedValue: _selectedVendorId,
      title: 'Select Supplier',
    );
    if (value == null || !mounted) return;
    _pick(value);
  }

  void _pick(String id) {
    final v = context.read<VendorProvider>().activeVendors.firstWhere(
      (v) => v.id == id,
    );
    setState(() {
      _selectedVendorId = v.id;
      _selectedVendorName = v.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final bs = context.watch<BillingSettingsProvider>().settings;
    final parties = context.watch<VendorProvider>();
    final nobody = parties.activeVendors.isEmpty && !parties.isLoading;
    final invoices = _getFilteredInvoices(billing);

    double totalBilled = 0, totalPaid = 0;
    for (final inv in invoices) {
      totalBilled += inv.grandTotal;
      totalPaid += inv.amountPaid;
    }
    final outstanding = totalBilled - totalPaid;

    // As [outstanding] is worked out.
    double leftOf(InvoiceModel inv) => inv.grandTotal - inv.amountPaid;
    final owes = <String, double>{};
    for (final inv in billing.invoices) {
      if (!inv.isPurchase || inv.isCancelled) continue;
      owes[inv.vendorId] = (owes[inv.vendorId] ?? 0) + leftOf(inv);
    }

    return StatementView(
      people: [
        for (final v in parties.activeVendors)
          (id: v.id, name: v.name, phone: v.phone, owes: owes[v.id] ?? 0),
      ],
      chosenId: _selectedVendorId,
      onPick: _pick,
      leftOf: leftOf,
      title: 'Supplier Statement',
      partyName: _selectedVendorName,
      icon: Icons.local_shipping_rounded,
      askTitle: nobody ? 'No suppliers yet' : 'For which supplier?',
      askText: nobody
          ? 'Add a supplier first. Then you can make their statement here.'
          : 'You will see all their bills and what is left to pay. '
                'You can also make a PDF of it.',
      askButton: 'Choose supplier',
      onChoose: nobody ? null : _chooseVendor,
      from: _startDate,
      to: _endDate,
      onFrom: (d) => setState(() => _startDate = d),
      onTo: (d) => setState(() => _endDate = d),
      symbol: Money.symbolOrFallback(bs.currencySymbol),
      leftToPay: outstanding,
      sums: [('Billed', totalBilled), ('Paid', totalPaid)],
      invoices: invoices,
      makingPdf: _isGenerating,
      onMakePdf: _generatePdf,
    );
  }
}
