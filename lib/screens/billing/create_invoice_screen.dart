// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../providers/price_list_provider.dart';
import '../../services/credit_control_service.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/linked_order_policy.dart';
import '../../utils/invoice_totals.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart'
    show showSearchablePicker, PickerItem;
import '../../widgets/success_overlay.dart';
import '../../utils/currency.dart';
import '../orders/widgets/order_desk.dart' show OrderFindField;

class _LineItem {
  String? productId;
  String productName = '';
  String hsnCode = '';
  double costPrice = 0;
  String unit = 'box';
  String baseUnit = 'pcs';
  String packUnit = 'box';
  int unitsPerPack = 1;
  final TextEditingController qtyCtrl = TextEditingController(
    text: '1',
  ); // packs
  final TextEditingController pieceCtrl = TextEditingController(text: '0');
  final TextEditingController priceCtrl = TextEditingController();
  final TextEditingController discCtrl = TextEditingController(text: '0');
  final TextEditingController taxCtrl = TextEditingController();

  int get baseQuantity => toBaseQuantity(
    packs: int.tryParse(qtyCtrl.text) ?? 0,
    pieces: int.tryParse(pieceCtrl.text) ?? 0,
    unitsPerPack: unitsPerPack,
  );

  /// Where the cursor goes when the product has been picked.
  final qtyFocus = FocusNode(debugLabel: 'how many');

  void dispose() {
    qtyFocus.dispose();
    qtyCtrl.dispose();
    pieceCtrl.dispose();
    priceCtrl.dispose();
    discCtrl.dispose();
    taxCtrl.dispose();
  }
}

/// A product and how many of it, in base units, to start a bill with.
///
/// Pass a list of these as `items` in the route's arguments and each becomes a
/// line, as if it had been picked by hand.
typedef InvoiceStartItem = ({String productId, String name, int quantity});

class CreateInvoiceScreen extends StatefulWidget {
  final String? salesOrderId;
  final String? purchaseOrderId;
  final InvoiceType initialType;
  final String? preselectedVendorId;
  final String? preselectedVendorName;
  final String? preselectedCustomerId;
  final String? preselectedCustomerName;
  const CreateInvoiceScreen({
    super.key,
    this.salesOrderId,
    this.purchaseOrderId,
    this.initialType = InvoiceType.sales,
    this.preselectedVendorId,
    this.preselectedVendorName,
    this.preselectedCustomerId,
    this.preselectedCustomerName,
  });

  @override
  State<CreateInvoiceScreen> createState() => _CreateInvoiceScreenState();
}

class _CreateInvoiceScreenState extends State<CreateInvoiceScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _goodsFocus = FocusNode(debugLabel: 'goods search');
  final _partySectionKey = GlobalKey();
  final _itemsSectionKey = GlobalKey();
  late InvoiceType _invoiceType;
  String? _selectedCustomerId;
  String _selectedCustomerName = '';
  String _selectedCustomerPhone = '';
  String _selectedCustomerAddress = '';
  String _selectedCustomerGstin = '';
  String _selectedCustomerState = '';
  String? _selectedVendorId;
  String _selectedVendorName = '';
  String _selectedVendorGstin = '';
  String _selectedVendorState = '';
  String _placeOfSupply = '';
  bool _reverseCharge = false;
  DateTime _invoiceDate = DateTime.now();
  DateTime _dueDate = DateTime.now();
  final _notesCtrl = TextEditingController();
  final _discountPctCtrl = TextEditingController(text: '0');
  final _discountAmtCtrl = TextEditingController(text: '0');
  final List<_LineItem> _items = [_LineItem()];
  bool _isSaving = false;
  int _paymentTermDays = 0;

  /// True once a save has been attempted, so inline errors only appear after
  /// the user has actually tried to submit.
  bool _submitted = false;

  bool get _isVendorDoc =>
      _invoiceType == InvoiceType.purchase ||
      _invoiceType == InvoiceType.debitNote;

  bool get _isNonTaxDoc =>
      _invoiceType == InvoiceType.deliveryChallan ||
      _invoiceType == InvoiceType.proforma;

  /// Why the party section is invalid, or null.
  String? get _partyError {
    if (!_submitted) return null;
    if (!_isVendorDoc && _selectedCustomerId == null) {
      return 'Choose the customer this document is for';
    }
    if (_isVendorDoc && _selectedVendorId == null) {
      return 'Choose the supplier this document is for';
    }
    return null;
  }

  /// Why the items section is invalid, or null.
  String? get _itemsError {
    if (!_submitted) return null;
    if (_items.every((i) => i.productId == null)) {
      return 'Add at least one item before saving';
    }
    return null;
  }

  /// Whether anything has been entered worth warning about on the way out.
  ///
  /// This screen holds up to 1,410 lines' worth of entry and had no guard at
  /// all — one back gesture discarded the lot silently.
  bool get _isDirty =>
      _selectedCustomerId != null ||
      _selectedVendorId != null ||
      // The usual words were there before anybody typed.
      _notesCtrl.text.trim() !=
          context
              .read<BillingSettingsProvider>()
              .settings
              .defaultNotes
              .trim() ||
      _items.any((i) => i.productId != null);

  InvoiceTotals get _totals {
    final bs = context.read<BillingSettingsProvider>().settings;
    final lines = _items
        .where((item) => item.productId != null)
        .map(
          (item) => InvoiceTotalsLineInput(
            quantity: item.baseQuantity,
            unitPrice: double.tryParse(item.priceCtrl.text) ?? 0,
            lineDiscountPercent: double.tryParse(item.discCtrl.text) ?? 0,
            lineTaxRate: double.tryParse(item.taxCtrl.text) ?? 0,
          ),
        )
        .toList();
    return calculateInvoiceTotals(
      lines: lines,
      invoiceDiscountPercent: double.tryParse(_discountPctCtrl.text) ?? 0,
      invoiceDiscountAmount: double.tryParse(_discountAmtCtrl.text) ?? 0,
      taxEnabled: bs.enableTax,
      discountEnabled: bs.enableDiscounts,
      taxInclusive: bs.taxInclusive,
      enableRoundOff: bs.enableRoundOff,
    );
  }

  @override
  void initState() {
    super.initState();
    _invoiceType = widget.initialType;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final bs = context.read<BillingSettingsProvider>().settings;
      _paymentTermDays = bs.defaultPaymentTermDays;
      _dueDate = _invoiceDate.add(Duration(days: _paymentTermDays));
      for (final item in _items) {
        item.taxCtrl.text = bs.defaultTaxRate.toString();
      }
      if (bs.defaultNotes.isNotEmpty) {
        _notesCtrl.text = bs.defaultNotes;
      }
      if (widget.preselectedCustomerId != null) {
        _selectedCustomerId = widget.preselectedCustomerId;
        _selectedCustomerName = widget.preselectedCustomerName ?? '';
        _fillCustomerDetails();
      }
      if (widget.preselectedVendorId != null) {
        _selectedVendorId = widget.preselectedVendorId;
        _selectedVendorName = widget.preselectedVendorName ?? '';
      }
      if (widget.salesOrderId != null) _prefillFromSalesOrder();
      if (widget.purchaseOrderId != null) _prefillFromPurchaseOrder();
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map && args['items'] is List<InvoiceStartItem>) {
        _prefillItems(args['items'] as List<InvoiceStartItem>);
      }
      setState(() {});
    });
  }

  /// A line for an order's [baseQuantity], set up as if the product had been
  /// picked by hand: its units, and the quantity split into packs and loose
  /// pieces. Prefilled lines used to keep the defaults — one-per-pack, 'pcs' —
  /// so the box was labelled "box" while holding pieces, and the invoice
  /// saved 'pcs' as the unit of a product counted in anything else.
  _LineItem _prefilledLine(
    String productId,
    String productName,
    int baseQuantity,
  ) {
    final li = _LineItem()
      ..productId = productId
      ..productName = productName;
    final product = context
        .read<ProductProvider>()
        .analyticsProducts
        .where((p) => p.id == productId)
        .firstOrNull;
    if (product != null) {
      li
        ..unit = product.hasPackUnit ? product.packUnit : product.baseUnit
        ..packUnit = product.hasPackUnit ? product.packUnit : product.baseUnit
        ..baseUnit = product.baseUnit
        ..unitsPerPack = product.unitsPerPack
        ..hsnCode = product.hsnCode
        ..costPrice = product.costPrice;
    }
    if (li.unitsPerPack > 1) {
      final split = splitBaseQuantity(
        baseQuantity: baseQuantity,
        unitsPerPack: li.unitsPerPack,
      );
      li.qtyCtrl.text = '${split.packs}';
      li.pieceCtrl.text = '${split.pieces}';
    } else {
      li.qtyCtrl.text = '$baseQuantity';
      li.pieceCtrl.text = '0';
    }
    return li;
  }

  /// The state decides whether GST is split, so a customer chosen for this
  /// screen has to bring theirs, just as one picked from the list does.
  void _fillCustomerDetails() {
    final customer = context
        .read<CustomerProvider>()
        .customers
        .where((c) => c.id == _selectedCustomerId)
        .firstOrNull;
    if (customer == null) return;
    _selectedCustomerPhone = customer.phone;
    _selectedCustomerAddress = customer.address;
    _selectedCustomerGstin = customer.gstin;
    _selectedCustomerState = customer.state;
    _placeOfSupply = GstHelpers.stateCodeOf(
      customer.state.isNotEmpty ? customer.state : customer.gstin,
    );
  }

  void _prefillItems(List<InvoiceStartItem> items) {
    final catalog = context.read<ProductProvider>().analyticsProducts;
    final tax = context
        .read<BillingSettingsProvider>()
        .settings
        .defaultTaxRate
        .toString();
    final lines = <_LineItem>[];
    for (final item in items) {
      final product = catalog.where((p) => p.id == item.productId).firstOrNull;
      if (product == null) continue;
      final line = _prefilledLine(item.productId, item.name, item.quantity)
        ..taxCtrl.text = tax;
      _applyProductToLine(line, product);
      lines.add(line);
    }
    if (lines.isEmpty) return;
    for (final old in _items) {
      old.dispose();
    }
    _items
      ..clear()
      ..addAll(lines);
  }

  void _prefillFromSalesOrder() {
    final so = context.read<SalesOrderProvider>().getOrderById(
      widget.salesOrderId!,
    );
    if (so == null) return;
    final customers = context.read<CustomerProvider>().customers;
    final customer = customers.where((c) => c.id == so.customerId).firstOrNull;
    setState(() {
      _selectedCustomerId = so.customerId;
      _selectedCustomerName = so.customerName;
      _selectedCustomerPhone = customer?.phone ?? '';
      _selectedCustomerAddress = customer?.address ?? '';
      _selectedCustomerGstin = customer?.gstin ?? '';
      _selectedCustomerState = customer?.state ?? '';
      _placeOfSupply = GstHelpers.stateCodeOf(
        _selectedCustomerState.isNotEmpty
            ? _selectedCustomerState
            : _selectedCustomerGstin,
      );
      _items.clear();
      final bs = context.read<BillingSettingsProvider>().settings;
      for (final soItem in so.items) {
        final li = _prefilledLine(
          soItem.productId,
          soItem.productName,
          soItem.quantity,
        );
        li.priceCtrl.text = soItem.unitPrice.toString();
        li.taxCtrl.text = bs.defaultTaxRate.toString();
        _items.add(li);
      }
      if (_items.isEmpty) _items.add(_LineItem());
    });
  }

  void _prefillFromPurchaseOrder() {
    final po = context.read<PurchaseOrderProvider>().getOrderById(
      widget.purchaseOrderId!,
    );
    if (po == null) return;
    setState(() {
      _invoiceType = InvoiceType.purchase;
      _selectedVendorId = po.vendorId;
      _selectedVendorName = po.vendorName;
      _items.clear();
      final bs = context.read<BillingSettingsProvider>().settings;
      for (final poItem in po.items) {
        final li = _prefilledLine(
          poItem.productId,
          poItem.productName,
          poItem.quantity,
        );
        li.priceCtrl.text = poItem.unitPrice.toString();
        li.taxCtrl.text = bs.defaultTaxRate.toString();
        _items.add(li);
      }
      if (_items.isEmpty) _items.add(_LineItem());
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _goodsFocus.dispose();
    _notesCtrl.dispose();
    _discountPctCtrl.dispose();
    _discountAmtCtrl.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  void _scrollSectionIntoView(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.12,
        );
      }
    });
  }

  double get _grandTotal => _totals.grandTotal;

  Future<void> _save({required bool asDraft}) async {
    // Errors are shown inline against the section that is wrong as well as
    // scrolled to. A transient snackbar was the only feedback before, so the
    // message was gone by the time the offending section was on screen.
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    if (_partyError != null) {
      _scrollSectionIntoView(_partySectionKey);
      return;
    }
    final validItems = _items.where((i) => i.productId != null).toList();
    if (_itemsError != null) {
      _scrollSectionIntoView(_itemsSectionKey);
      return;
    }
    setState(() => _isSaving = true);

    final billing = context.read<BillingProvider>();
    final bs = context.read<BillingSettingsProvider>().settings;
    final user = context.read<AuthProvider>().currentUser!;
    final now = DateTime.now();

    final prefix = switch (_invoiceType) {
      InvoiceType.purchase => bs.purchasePrefix,
      InvoiceType.deliveryChallan => bs.challanPrefix,
      InvoiceType.proforma => bs.proformaPrefix,
      InvoiceType.debitNote => bs.debitNotePrefix,
      _ => bs.invoicePrefix,
    };
    final invoiceNumber = await billing.getNextInvoiceNumber(
      prefix,
      type: _invoiceType,
    );
    if (invoiceNumber == null) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showErrorSnackBar(context, 'Could not make invoice number');
      return;
    }
    if (!mounted) return;

    final productsById = {
      for (final p in context.read<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final invoiceItems = validItems
        .map(
          (li) => InvoiceItem(
            productId: li.productId!,
            productName: li.productName,
            hsnCode: li.hsnCode,
            quantity: li.baseQuantity,
            unit: li.baseUnit,
            unitPrice: double.tryParse(li.priceCtrl.text) ?? 0,
            costPrice: li.costPrice,
            discountPercent: double.tryParse(li.discCtrl.text) ?? 0,
            taxRate: double.tryParse(li.taxCtrl.text) ?? 0,
            // Leave null when converting from an SO so carrySOCostsOntoInvoice
            // keeps the order's frozen snapshot instead of live costPrice.
            unitCostAtSale:
                _invoiceType == InvoiceType.sales &&
                    (widget.salesOrderId ?? '').isEmpty
                ? productsById[li.productId!]?.costPrice
                : null,
          ),
        )
        .toList();

    final partyGstin = _isVendorDoc
        ? _selectedVendorGstin
        : _selectedCustomerGstin;
    final partyState = _isVendorDoc
        ? _selectedVendorState
        : _selectedCustomerState;
    final resolvedPos = GstHelpers.stateCodeOf(
      _placeOfSupply.isNotEmpty
          ? _placeOfSupply
          : (partyState.isNotEmpty ? partyState : partyGstin),
    );
    final isInterState = GstHelpers.isInterStateSupply(
      sellerGstin: bs.taxId,
      sellerState: bs.businessState,
      partyGstin: partyGstin,
      placeOfSupply: resolvedPos,
    );
    final totals = _totals;
    final gstSplit = GstHelpers.splitTax(
      totals.totalTax,
      isInterState: isInterState,
    );

    final invoice = InvoiceModel(
      id: '',
      invoiceType: _invoiceType,
      invoiceNumber: invoiceNumber,
      customerId: !_isVendorDoc ? (_selectedCustomerId ?? '') : '',
      customerName: !_isVendorDoc ? _selectedCustomerName : '',
      customerPhone: !_isVendorDoc ? _selectedCustomerPhone : '',
      customerAddress: !_isVendorDoc ? _selectedCustomerAddress : '',
      customerGstin: !_isVendorDoc ? _selectedCustomerGstin : '',
      vendorId: _isVendorDoc ? (_selectedVendorId ?? '') : '',
      vendorName: _isVendorDoc ? _selectedVendorName : '',
      vendorGstin: _isVendorDoc ? _selectedVendorGstin : '',
      placeOfSupply: resolvedPos,
      isInterState: isInterState,
      cgstTotal: gstSplit.cgst,
      sgstTotal: gstSplit.sgst,
      igstTotal: gstSplit.igst,
      reverseCharge: _reverseCharge,
      taxEnabled: bs.enableTax,
      taxInclusive: bs.taxInclusive,
      currencyCode: bs.baseCurrencyCode,
      status: asDraft ? InvoiceStatus.draft : InvoiceStatus.sent,
      items: invoiceItems,
      discountPercent: double.tryParse(_discountPctCtrl.text) ?? 0,
      discountAmount: double.tryParse(_discountAmtCtrl.text) ?? 0,
      taxLabel: bs.taxLabel,
      subtotal: totals.subtotal,
      totalDiscount: totals.totalDiscount,
      invoiceDiscount: totals.invoiceDiscount,
      totalTax: totals.totalTax,
      roundOff: totals.roundOff,
      grandTotal: totals.grandTotal,
      amountDue: _isNonTaxDoc ? 0 : totals.grandTotal,
      invoiceDate: _invoiceDate,
      dueDate: _dueDate,
      notes: _notesCtrl.text.trim(),
      termsText: bs.invoiceFooter,
      linkedSalesOrderId: widget.salesOrderId ?? '',
      linkedPurchaseOrderId: widget.purchaseOrderId ?? '',
      createdBy: user.uid,
      createdByName: user.name,
      createdAt: now,
      updatedAt: now,
    );

    // A sales invoice that is not a draft is credit extended to the customer,
    // so their limit is checked before it is written rather than reported
    // afterwards by the credit dashboard. Drafts and purchases are unaffected.
    if (!asDraft &&
        _invoiceType == InvoiceType.sales &&
        (_selectedCustomerId ?? '').isNotEmpty) {
      final customers = context.read<CustomerProvider>().customers;
      final idx = customers.indexWhere((c) => c.id == _selectedCustomerId);
      if (idx != -1) {
        final exposure = CreditControlService.exposureAfterSale(
          customer: customers[idx],
          invoices: billing.invoices,
          symbol: Money.symbolOf(context, listen: false),
          amount: _grandTotal,
        );
        if (exposure.isBlocked) {
          setState(() => _isSaving = false);
          showErrorSnackBar(
            context,
            '${customers[idx].name}: ${exposure.reason} Save it as a draft, or '
            'clear the balance first.',
          );
          return;
        }
        if (exposure.verdict == CreditVerdict.warning &&
            exposure.reason.isNotEmpty) {
          showInfoSnackBar(
            context,
            '${customers[idx].name}: ${exposure.reason}',
          );
        }
      }
    }

    final locations = context.read<SettingsProvider>().locations;
    final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';
    final orders = linkedOrdersFor(user, bs);
    final id = await billing.addInvoice(
      invoice,
      userId: user.uid,
      userName: user.name,
      defaultLocation: defaultLoc,
      autoCreateStandaloneSalesOrder:
          _invoiceType == InvoiceType.sales &&
          (widget.salesOrderId ?? '').isEmpty &&
          orders.sales,
      autoCreateStandalonePurchaseOrder:
          _invoiceType == InvoiceType.purchase &&
          (widget.purchaseOrderId ?? '').isEmpty &&
          orders.purchase,
    );
    final warning = billing.saveWarning;
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (id != null) {
      final label = switch (_invoiceType) {
        InvoiceType.purchase => 'Bill',
        InvoiceType.deliveryChallan => 'Delivery Challan',
        InvoiceType.proforma => 'Proforma Invoice',
        InvoiceType.debitNote => 'Debit Note',
        _ => 'Invoice',
      };
      await showSuccessOverlay(
        context,
        message: '$label $invoiceNumber created',
      );
      // The form closes behind the tick, so this stays up long enough to be
      // read on the screen the person lands on.
      if (warning != null && mounted) {
        showInfoSnackBar(
          context,
          warning,
          duration: const Duration(seconds: 9),
        );
      }
    } else {
      showErrorSnackBar(
        context,
        billing.errorMessage ?? 'Could not create invoice',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createInvoices,
      featureName: 'New Invoice',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    // Block invoice creation when billing is disabled for the company, even if
    // the user still holds the create-invoices permission and reaches this
    // screen via a stale/deep route — entry points are hidden, writes blocked.
    if (!context.watch<BillingSettingsProvider>().billingEnabled) {
      return Scaffold(
        appBar: AppBar(title: const Text('Billing Disabled')),
        body: EmptyStateWidget(
          icon: Icons.receipt_long_rounded,
          title: 'Billing is turned off',
          subtitle: 'An admin can turn it on in Settings → What the app shows.',
          buttonText: 'Go Back',
          onButtonPressed: () => Navigator.of(context).maybePop(),
        ),
      );
    }

    final bs = context.watch<BillingSettingsProvider>().settings;
    final sym = Money.symbolOrFallback(bs.currencySymbol);

    final isSales = !_isVendorDoc;
    final appBarTitle = widget.salesOrderId != null
        ? 'Invoice from order'
        : widget.purchaseOrderId != null
        ? 'Bill from order'
        : switch (_invoiceType) {
            InvoiceType.purchase => 'New Purchase Bill',
            InvoiceType.deliveryChallan => 'New Delivery Challan',
            InvoiceType.proforma => 'New Proforma Invoice',
            InvoiceType.debitNote => 'New Debit Note',
            _ => 'New Invoice',
          };

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !mounted) return;
        // confirmDiscardChanges is already used by seven other forms; this one
        // was the largest and the only unguarded one.
        final discard = await confirmDiscardChanges(
          context,
          hasChanges: _isDirty,
        );
        if (discard && context.mounted) Navigator.pop(context);
      },
      child: PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.receipt_long_rounded,
            color: AppTheme.primary(context),
            title: appBarTitle,
          ),
        ),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Expanded(child: _buildParts(isSales, bs, sym)),
                if (!FormSides.fitsIn(context))
                  Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: Responsive.formMaxWidth(context),
                      ),
                      child: _buildBottomBar(),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildParts(bool isSales, BillingSettings bs, String sym) {
    const gap = SizedBox(height: 14);
    // A purchase bill needs a vendor, so the choice is only offered while
    // vendors are switched on and visible.
    final kinds =
        widget.salesOrderId == null &&
            widget.purchaseOrderId == null &&
            _canBillPurchases(context)
        ? [_buildKindChips(), const SizedBox(height: 8)]
        : const <Widget>[];
    final party = KeyedSubtree(
      key: _partySectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          isSales ? _buildCustomerSection() : _buildVendorSection(),
          _SectionError(message: _partyError),
        ],
      ),
    );
    final goods = [
      KeyedSubtree(key: _itemsSectionKey, child: _buildItemsSection(bs)),
      _SectionError(message: _itemsError),
    ];
    return FormSides(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        12,
        Responsive.horizontalPadding(context),
        24,
      ),
      main: [...kinds, party, gap, ...goods],
      side: [
        _buildTotals(sym, bs),
        gap,
        _mainButton(),
        const SizedBox(height: 10),
        _draftButton(),
        gap,
        _buildDetails(bs),
      ],
      narrow: [
        ...kinds,
        party,
        gap,
        ...goods,
        gap,
        _buildTotals(sym, bs),
        gap,
        _buildDetails(bs),
      ],
    );
  }

  bool _canBillPurchases(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    return context.watch<SettingsProvider>().vendorsEnabled &&
        (user?.hasPermission(AppPermissions.viewVendors) ?? false);
  }

  /// "+ Add new customer" as a real button: it was 12 px text with a tap
  /// target no taller than its line, and showed to people who may not add one.
  Widget _addPartyLink({
    required String label,
    required String permission,
    required VoidCallback onTap,
  }) {
    final user = context.watch<AuthProvider>().currentUser;
    if (!(user?.hasPermission(permission) ?? false)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: TextButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: Text(label),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
      ),
    );
  }

  static const _kinds = [
    ('Sales', InvoiceType.sales),
    ('Purchase', InvoiceType.purchase),
    ('Challan', InvoiceType.deliveryChallan),
    ('Proforma', InvoiceType.proforma),
    ('Debit Note', InvoiceType.debitNote),
  ];

  Widget _buildKindChips() => Wrap(
    spacing: 8,
    children: [
      for (final (label, type) in _kinds)
        ChoiceChip(
          label: Text(label),
          selected: _invoiceType == type,
          onSelected: (_) => setState(() => _invoiceType = type),
        ),
    ],
  );

  /// A white panel with a heading, one for each question of the form.
  Widget _section(String title, List<Widget> children) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );

  /// The field that was just left asks for the cursor once more.
  void _toGoods() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _goodsFocus.requestFocus();
  });

  Widget _buildVendorSection() {
    final vendors = context.watch<VendorProvider>().activeVendors;
    void pick(String id) {
      final v = vendors.firstWhere((v) => v.id == id);
      setState(() {
        _selectedVendorId = v.id;
        _selectedVendorName = v.name;
        _selectedVendorGstin = v.gstin;
        _selectedVendorState = v.state;
        _placeOfSupply = GstHelpers.stateCodeOf(
          v.state.isNotEmpty ? v.state : v.gstin,
        );
      });
    }

    if (FormSides.fitsIn(context)) {
      return _section('Supplier', [
        OrderFindField(
          label: 'Name',
          icon: Icons.storefront_rounded,
          hint: 'Type a name or a phone number',
          autofocus: _selectedVendorId == null,
          selected: _selectedVendorId,
          name: _selectedVendorName,
          items: [
            for (final v in vendors)
              PickerItem(value: v.id, label: v.name, subtitle: v.phone),
          ],
          onPicked: (id) {
            pick(id);
            _toGoods();
          },
        ),
        _addPartyLink(
          label: 'Add new supplier',
          permission: AppPermissions.addVendors,
          onTap: () => Navigator.pushNamed(context, AppRoutes.addVendor),
        ),
      ]);
    }
    return _section('Supplier', [
      _PickField(
        hint: 'Select supplier',
        value: _selectedVendorName,
        leading: LetterBlock(_selectedVendorName, size: 38),
        onTap: () async {
          final value = await showSearchablePicker(
            context: context,
            items: vendors
                .map(
                  (v) =>
                      PickerItem(value: v.id, label: v.name, subtitle: v.phone),
                )
                .toList(),
            selectedValue: _selectedVendorId,
            title: 'Select Supplier',
          );
          if (value != null && mounted) pick(value);
        },
      ),
      _addPartyLink(
        label: 'Add new supplier',
        permission: AppPermissions.addVendors,
        onTap: () => Navigator.pushNamed(context, AppRoutes.addVendor),
      ),
    ]);
  }

  Widget _buildCustomerSection() {
    final customers = context.watch<CustomerProvider>().activeCustomers;
    void pick(String id) {
      final c = customers.firstWhere((c) => c.id == id);
      setState(() {
        _selectedCustomerId = c.id;
        _selectedCustomerName = c.name;
        _selectedCustomerPhone = c.phone;
        _selectedCustomerAddress = c.address;
        _selectedCustomerGstin = c.gstin;
        _selectedCustomerState = c.state;
        _placeOfSupply = GstHelpers.stateCodeOf(
          c.state.isNotEmpty ? c.state : c.gstin,
        );
      });
    }

    if (FormSides.fitsIn(context)) {
      return _section('Customer', [
        OrderFindField(
          label: 'Name',
          icon: Icons.person_rounded,
          hint: 'Type a name or a phone number',
          autofocus: _selectedCustomerId == null,
          selected: _selectedCustomerId,
          name: _selectedCustomerName,
          detail: _selectedCustomerPhone,
          items: [
            for (final c in customers)
              PickerItem(value: c.id, label: c.name, subtitle: c.phone),
          ],
          onPicked: (id) {
            pick(id);
            _toGoods();
          },
        ),
        _addPartyLink(
          label: 'Add new customer',
          permission: AppPermissions.addCustomers,
          onTap: () => Navigator.pushNamed(context, AppRoutes.addCustomer),
        ),
      ]);
    }
    return _section('Customer', [
      _PickField(
        hint: 'Select customer',
        value: _selectedCustomerName,
        detail: _selectedCustomerPhone,
        leading: LetterBlock(_selectedCustomerName, size: 38),
        onTap: () async {
          final value = await showSearchablePicker(
            context: context,
            items: customers
                .map(
                  (c) =>
                      PickerItem(value: c.id, label: c.name, subtitle: c.phone),
                )
                .toList(),
            selectedValue: _selectedCustomerId,
            title: 'Select Customer',
          );
          if (value != null && mounted) pick(value);
        },
      ),
      _addPartyLink(
        label: 'Add new customer',
        permission: AppPermissions.addCustomers,
        onTap: () => Navigator.pushNamed(context, AppRoutes.addCustomer),
      ),
    ]);
  }

  Widget _buildNextNumberLine(BillingSettings bs) {
    final preview = switch (_invoiceType) {
      InvoiceType.purchase => bs.formatPurchaseNumber(bs.nextPurchaseNumber),
      InvoiceType.deliveryChallan => BillingSettings.documentNumber(
        bs.challanPrefix,
        bs.nextChallanNumber,
      ),
      InvoiceType.proforma => BillingSettings.documentNumber(
        bs.proformaPrefix,
        bs.nextProformaNumber,
      ),
      InvoiceType.debitNote => BillingSettings.documentNumber(
        bs.debitNotePrefix,
        bs.nextDebitNoteNumber,
      ),
      _ => bs.formatInvoiceNumber(bs.nextInvoiceNumber),
    };
    return Tooltip(
      message:
          'You get the final number when you save. If someone else saves '
          'first, you get the next number.',
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: preview,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            const TextSpan(text: ', given when you save'),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
      ),
    );
  }

  Widget _buildDetails(BillingSettings bs) {
    final termOptions = [0, 15, 30, 60, 90];
    return _section('Number and dates', [
      _buildNextNumberLine(bs),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _DateField(
              label: 'Invoice Date',
              date: _invoiceDate,
              onPicked: (d) => setState(() {
                _invoiceDate = d;
                _dueDate = d.add(Duration(days: _paymentTermDays));
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _DateField(
              label: 'Due Date',
              date: _dueDate,
              onPicked: (d) => setState(() => _dueDate = d),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      DropdownButtonFormField<int>(
        initialValue: termOptions.contains(_paymentTermDays)
            ? _paymentTermDays
            : null,
        decoration: const InputDecoration(labelText: 'When to pay'),
        items: termOptions
            .map(
              (d) => DropdownMenuItem(
                value: d,
                child: Text(d == 0 ? 'The same day' : 'Within $d days'),
              ),
            )
            .toList(),
        onChanged: (v) {
          if (v == null) return;
          setState(() {
            _paymentTermDays = v;
            _dueDate = _invoiceDate.add(Duration(days: v));
          });
        },
      ),
      const SizedBox(height: 14),
      TextFormField(
        controller: _notesCtrl,
        decoration: const InputDecoration(
          labelText: 'Notes (optional)',
          alignLabelWithHint: true,
        ),
        maxLines: 3,
      ),
    ]);
  }

  void _applyProductToLine(_LineItem item, ProductModel result) {
    item.productId = result.id;
    item.productName = result.name;
    item.hsnCode = result.hsnCode;
    item.costPrice = result.costPrice;
    item.unit = result.unitsPerPack > 1 ? result.packUnit : result.baseUnit;
    item.packUnit = result.unitsPerPack > 1 ? result.packUnit : result.baseUnit;
    item.baseUnit = result.baseUnit;
    item.unitsPerPack = result.unitsPerPack;
    // A single-unit product has no loose-pieces field, so none may linger
    // from the product picked before.
    if (result.unitsPerPack <= 1) item.pieceCtrl.text = '0';
    // Sales lines price through the customer's price list when they are on
    // one, so a wholesale customer is not quoted the retail price and
    // corrected by hand. Purchases are supplier-side and unaffected.
    final price = _isVendorDoc
        ? result.costPrice
        : context
              .read<PriceListProvider>()
              .priceFor(
                product: result,
                customerId: _selectedCustomerId ?? '',
                quantity: item.baseQuantity,
              )
              .unitPrice;
    item.priceCtrl.text = price > 0 ? price.toString() : '';
  }

  Future<List<ProductModel>> _catalogForScan() {
    // Barcode matching must see the whole catalog, not the first page.
    return context.read<ProductProvider>().fullCatalog();
  }

  Future<void> _scanItem(dynamic bs) async {
    final code = await Navigator.pushNamed(
      context,
      AppRoutes.barcodeScanner,
      arguments: const BarcodeScannerArgs(captureOnly: true),
    );
    if (!mounted || code is! String || code.trim().isEmpty) return;

    final catalog = await _catalogForScan();
    if (!mounted) return;
    final matches = productsWithBarcode(catalog, code);
    if (matches.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      showErrorSnackBar(context, 'Item not found');
      return;
    }
    final product = matches.length == 1
        ? matches.single
        : await showProductPicker(
            context: context,
            products: matches,
            title: '${matches.length} products share this code. Which one?',
          );
    if (product == null || !mounted) return;

    final (line, grew) = _addProduct(product, bs);
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showSuccessSnackBar(
      context,
      grew
          ? '${product.name} quantity updated to ${line.qtyCtrl.text}'
          : 'Added ${product.name}',
    );
  }

  /// Puts [product] on the bill, or one more of it when it is there already.
  (_LineItem, bool grew) _addProduct(ProductModel product, dynamic bs) {
    final existingIndex = indexOfInvoiceLineForProduct(
      _items.map((i) => i.productId).toList(),
      product.id,
    );
    if (existingIndex != -1) {
      final item = _items[existingIndex];
      final current = double.tryParse(item.qtyCtrl.text.trim()) ?? 0;
      final next = current + 1;
      setState(
        () => item.qtyCtrl.text = next == next.roundToDouble()
            ? '${next.round()}'
            : '$next',
      );
      return (item, true);
    }
    final emptyIndex = _items.indexWhere((i) => i.productId == null);
    final line = emptyIndex != -1
        ? _items[emptyIndex]
        : (_LineItem()..taxCtrl.text = bs.defaultTaxRate.toString());
    setState(() {
      if (emptyIndex == -1) _items.add(line);
      if (line.taxCtrl.text.isEmpty) {
        line.taxCtrl.text = bs.defaultTaxRate.toString();
      }
      if (line.qtyCtrl.text.trim().isEmpty) line.qtyCtrl.text = '1';
      _applyProductToLine(line, product);
    });
    return (line, false);
  }

  void _removeLine(int index) => setState(() {
    _items[index].dispose();
    _items.removeAt(index);
    // The rest of the form counts on one line being there.
    if (_items.isEmpty) _items.add(_LineItem());
  });

  /// The goods as a table: a product by its name or code, then how many, then
  /// the next one, without leaving the keys.
  Widget _buildGoodsTable(dynamic bs) {
    final lines = [
      for (final (i, item) in _items.indexed)
        if (item.productId != null) (i, item),
    ];
    final packed = lines.any((l) => l.$2.unitsPerPack > 1);
    void changed(String _) => setState(() {});
    void next() => _goodsFocus.requestFocus();
    GoodsField field(
      TextEditingController controller,
      String label, {
      bool decimal = false,
      String? unit,
      FocusNode? focus,
    }) => GoodsField(
      controller: controller,
      label: label,
      decimal: decimal,
      unit: unit,
      focusNode: focus,
      onChanged: changed,
      onDone: next,
    );
    return GoodsTable(
      columns: [
        const GoodsColumn('Product'),
        const GoodsColumn('How many', width: 104, end: true),
        if (packed) const GoodsColumn('Loose', width: 92, end: true),
        const GoodsColumn('Price', width: 96, end: true),
        if (bs.enableDiscounts)
          const GoodsColumn('Disc %', width: 68, end: true),
        if (bs.enableTax) const GoodsColumn('Tax %', width: 68, end: true),
        const GoodsColumn('Amount', width: 104, end: true),
      ],
      count: lines.length,
      keyOf: (i) => ObjectKey(lines[i].$2),
      onRemove: (i) => _removeLine(lines[i].$1),
      cells: (context, i) {
        final item = lines[i].$2;
        final many = item.unitsPerPack > 1;
        return [
          GoodsName(item.productName),
          field(
            item.qtyCtrl,
            'How many',
            unit: many ? item.packUnit : item.baseUnit,
            focus: item.qtyFocus,
          ),
          if (packed)
            many
                ? field(item.pieceCtrl, 'Loose', unit: item.baseUnit)
                : const SizedBox.shrink(),
          field(item.priceCtrl, 'Price', decimal: true),
          if (bs.enableDiscounts) field(item.discCtrl, 'Disc %', decimal: true),
          if (bs.enableTax) field(item.taxCtrl, 'Tax %', decimal: true),
          FigureCell(Money.of(context, _lineAmount(item))),
        ];
      },
      foot: GoodsSearch(
        focusNode: _goodsFocus,
        onScan: () => _scanItem(bs),
        products: context.watch<ProductProvider>().analyticsProducts,
        onPicked: (product) {
          final (line, _) = _addProduct(product, bs);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => line.qtyFocus.requestFocus(),
          );
        },
      ),
    );
  }

  /// What a line comes to before tax, less its own discount.
  static double _lineAmount(_LineItem item) =>
      item.baseQuantity *
      (double.tryParse(item.priceCtrl.text) ?? 0) *
      (1 - (double.tryParse(item.discCtrl.text) ?? 0) / 100);

  Widget _buildItemsSection(dynamic bs) {
    if (FormSides.fitsIn(context)) {
      return _section('Items', [_buildGoodsTable(bs)]);
    }
    final beside = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return _section('Items', [
      ...List.generate(_items.length, (i) => _buildItemRow(i, bs)),
      const SizedBox(height: 14),
      // Thumb-zone actions under the lines they change. Scan sits beside
      // Add item so a counter sale can stay on the barcode gun.
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => setState(
                () => _items.add(
                  _LineItem()..taxCtrl.text = bs.defaultTaxRate.toString(),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add item'),
              style: beside,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _scanItem(bs),
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text('Scan item'),
              style: beside,
            ),
          ),
        ],
      ),
    ]);
  }

  Widget _buildItemRow(int index, dynamic bs) {
    final item = _items[index];
    final products = context.watch<ProductProvider>().analyticsProducts;
    return Column(
      // So that a row keeps its fields, and the cursor in one of them, when the
      // one above is taken away.
      key: ObjectKey(item),
      children: [
        if (index > 0) Divider(height: 29, color: AppTheme.dividerC(context)),
        Row(
          children: [
            Expanded(
              child: _PickField(
                hint: 'Select product',
                value: item.productName,
                leading: ProductAvatar(
                  look: ProductLook.named(item.productName),
                  size: 38,
                ),
                onTap: () async {
                  final result = await showSearch(
                    context: context,
                    delegate: _ProductSearchDelegate(products),
                  );
                  if (result != null && mounted) {
                    setState(
                      () => _applyProductToLine(item, result as ProductModel),
                    );
                  }
                },
              ),
            ),
            if (_items.length > 1)
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Remove line item',
                onPressed: () => setState(() {
                  _items[index].dispose();
                  _items.removeAt(index);
                }),
              ),
          ],
        ),
        if (item.productId != null) ...[
          const SizedBox(height: 10),
          _buildItemFields(item, bs),
        ],
      ],
    );
  }

  /// Quantity, price, discount and tax for one line.
  ///
  /// Five fields used to share one row at every width, about 45 px each on a
  /// phone. Narrow screens now put quantities on one row and money on the
  /// next. A product sold in single units gets one quantity field: it used to
  /// get two, both labelled "pcs".
  Widget _buildItemFields(_LineItem item, dynamic bs) {
    Widget field(
      TextEditingController controller,
      String label, {
      bool decimal = false,
    }) => TextFormField(
      controller: controller,
      decoration: _fieldDeco(label),
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.number,
      inputFormatters: decimal
          ? null
          : [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => setState(() {}),
    );

    final quantities = <Widget>[
      if (item.unitsPerPack > 1) ...[
        field(item.qtyCtrl, 'How many (${item.packUnit})'),
        field(item.pieceCtrl, 'Loose (${item.baseUnit})'),
      ] else
        field(item.qtyCtrl, 'How many (${item.baseUnit})'),
    ];
    final money = <(Widget, int)>[
      (field(item.priceCtrl, 'Price', decimal: true), 2),
      if (bs.enableDiscounts)
        (field(item.discCtrl, 'Disc %', decimal: true), 1),
      if (bs.enableTax) (field(item.taxCtrl, 'Tax %', decimal: true), 1),
    ];

    Widget row(List<(Widget, int)> cells) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(flex: cells[i].$2, child: cells[i].$1),
        ],
      ],
    );

    final qtyCells = [for (final w in quantities) (w, 1)];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 520) return row([...qtyCells, ...money]);
        // On a small phone, or with big letters, a quarter of the line shows
        // "18." of a tax of 18.0. Then the two percents get a line of their own.
        final roomy =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(270);
        return Column(
          spacing: 10,
          children: [
            row(qtyCells),
            if (roomy || money.length < 3)
              row(money)
            else ...[
              row(money.take(1).toList()),
              row(money.skip(1).toList()),
            ],
          ],
        );
      },
    );
  }

  InputDecoration _fieldDeco(String label) => InputDecoration(
    labelText: label,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
  );

  Widget _buildDiscountFields(String sym) => Row(
    children: [
      Expanded(
        child: TextFormField(
          controller: _discountPctCtrl,
          decoration: _fieldDeco('Discount %'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: TextFormField(
          controller: _discountAmtCtrl,
          decoration: _fieldDeco('Discount in $sym'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ),
    ],
  );

  Widget _buildTotals(String sym, dynamic bs) {
    final t = _totals;
    final partyState = _isVendorDoc
        ? (_selectedVendorState.isNotEmpty
              ? _selectedVendorState
              : _selectedVendorGstin)
        : (_selectedCustomerState.isNotEmpty
              ? _selectedCustomerState
              : _selectedCustomerGstin);
    final posCode = GstHelpers.stateCodeOf(
      _placeOfSupply.isNotEmpty ? _placeOfSupply : partyState,
    );
    final isInter = GstHelpers.isInterStateSupply(
      sellerGstin: bs.taxId as String,
      sellerState: bs.businessState as String,
      partyGstin: _isVendorDoc ? _selectedVendorGstin : _selectedCustomerGstin,
      placeOfSupply: posCode,
    );
    final split = GstHelpers.splitTax(t.totalTax, isInterState: isInter);
    return _section('Total', [
      if (bs.enableDiscounts) ...[
        _buildDiscountFields(sym),
        const SizedBox(height: 12),
      ],
      _TotalRow(label: 'Subtotal', value: Money.withSymbol(sym, t.subtotal)),
      if (bs.enableDiscounts && t.totalDiscount > 0)
        _TotalRow(
          label: 'Discount',
          value: '- ${Money.withSymbol(sym, t.totalDiscount)}',
        ),
      if (bs.enableTax && t.totalTax > 0)
        if (isInter)
          _TotalRow(label: 'IGST', value: Money.withSymbol(sym, split.igst))
        else ...[
          _TotalRow(label: 'CGST', value: Money.withSymbol(sym, split.cgst)),
          _TotalRow(label: 'SGST', value: Money.withSymbol(sym, split.sgst)),
        ],
      if (t.roundOff.abs() >= 0.005)
        _TotalRow(
          label: 'Round off',
          value:
              '${t.roundOff > 0 ? '+' : '-'} ${Money.withSymbol(sym, t.roundOff.abs())}',
        ),
      Divider(height: 21, color: AppTheme.dividerC(context)),
      Row(
        children: [
          Text('Grand Total', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(width: 16),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                Money.withSymbol(sym, t.grandTotal),
                style: AppTheme.display(24, color: AppTheme.textPri(context)),
              ),
            ),
          ),
        ],
      ),
      if (bs.enableTax && !_isNonTaxDoc) ...[
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _reverseCharge,
          onChanged: (v) => setState(() => _reverseCharge = v ?? false),
          title: Text(
            'Reverse charge applies',
            style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
          ),
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ],
    ]);
  }

  Widget _buildBottomBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        10,
        Responsive.horizontalPadding(context),
        10,
      ),
      decoration: BoxDecoration(
        // On a wide window the form is a column in the middle, and a coloured
        // bar as wide as that column would float in the page like a box.
        color: Responsive.isMobile(context) ? AppTheme.surface(context) : null,
        border: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(child: _draftButton()),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: _mainButton()),
          ],
        ),
      ),
    );
  }

  Widget _draftButton() => OutlinedButton(
    onPressed: _isSaving ? null : () => _save(asDraft: true),
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Save Draft')),
  );

  Widget _mainButton() => ShimmerButton.child(
    onPressed: _isSaving ? null : () => _save(asDraft: false),
    child: _isSaving
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(switch (_invoiceType) {
              InvoiceType.purchase => 'Create Bill',
              InvoiceType.deliveryChallan => 'Create Challan',
              InvoiceType.proforma => 'Create Proforma',
              InvoiceType.debitNote => 'Create Debit Note',
              _ => 'Create Invoice',
            }),
          ),
  );
}

/// Looks like the text fields around it, and opens a list to choose from.
class _PickField extends StatelessWidget {
  const _PickField({
    required this.hint,
    required this.value,
    required this.leading,
    required this.onTap,
    this.detail = '',
  });

  final String hint;
  final String value;
  final String detail;

  /// Shown with a [value]. A name nobody chose has no picture yet.
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _FieldBox(
    onTap: onTap,
    children: [
      if (value.isNotEmpty) ...[leading, const SizedBox(width: 12)],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value.isEmpty ? hint : value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: value.isEmpty
                  ? TextStyle(fontSize: 14.5, color: AppTheme.textTer(context))
                  : TextStyle(
                      fontSize: 15,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
            ),
            if (value.isNotEmpty && detail.isNotEmpty)
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSec(context),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Icon(
        Icons.expand_more_rounded,
        size: 22,
        color: AppTheme.iconMute(context),
      ),
    ],
  );
}

class _DateField extends StatelessWidget {
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onPicked;
  const _DateField({
    required this.label,
    required this.date,
    required this.onPicked,
  });

  @override
  Widget build(BuildContext context) {
    return _FieldBox(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
        );
        if (picked != null && context.mounted) onPicked(picked);
      },
      children: [
        // Expanded so the label and date shorten rather than overflow on
        // a narrow phone or at larger text sizes.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 1),
              // Smaller on a narrow phone. "24 De…" is no date.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  AppDates.day.format(date),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Icon(
          Icons.calendar_today_rounded,
          size: 16,
          color: AppTheme.iconMute(context),
        ),
      ],
    );
  }
}

/// The box of a text field, for something that is chosen and not typed.
class _FieldBox extends StatelessWidget {
  const _FieldBox({required this.children, required this.onTap});

  final List<Widget> children;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.inputFill(context),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.dividerC(context)),
    ),
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: children),
        ),
      ),
    ),
  );
}

class _TotalRow extends StatelessWidget {
  final String label;
  final String value;
  const _TotalRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductSearchDelegate extends SearchDelegate {
  final List<ProductModel> products;
  _ProductSearchDelegate(this.products)
    : super(searchFieldLabel: 'Search products');

  @override
  List<Widget>? buildActions(BuildContext context) => [
    IconButton(
      tooltip: 'Clear search',
      icon: const Icon(Icons.clear),
      onPressed: () => query = '',
    ),
  ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
    tooltip: 'Back',
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => _buildList();

  @override
  Widget buildSuggestions(BuildContext context) => _buildList();

  Widget _buildList() {
    final q = query.toLowerCase();
    final filtered = products
        .where((p) => p.name.toLowerCase().contains(q))
        .toList();
    return ListView.builder(
      itemCount: filtered.length,
      itemBuilder: (context, i) {
        final p = filtered[i];
        return ListTile(
          leading: ProductAvatar.of(p),
          title: Text(p.name),
          subtitle: Text('${p.formatQuantity(p.quantity)} in stock'),
          trailing: Text(
            Money.of(context, p.sellingPrice),
            style: AppTheme.display(
              15,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          onTap: () => close(context, p),
        );
      },
    );
  }
}

/// An inline validation message for a whole section.
///
/// The invoice form validated imperatively at submit time and reported problems
/// through a transient snackbar, which had usually disappeared by the time the
/// offending section was scrolled into view.
class _SectionError extends StatelessWidget {
  const _SectionError({required this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: AppTheme.danger(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.danger(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
