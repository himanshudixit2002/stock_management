// ignore_for_file: use_build_context_synchronously
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/delivery.dart';
import '../../models/goods_in.dart' show GoodsInStart;
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/goods_in_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/linked_order_policy.dart';
import '../../utils/invoice_totals.dart';
import '../../utils/product_look.dart';
import '../../utils/purchase_order_bill_sync.dart' show billBringsGoods;
import '../../utils/responsive.dart';
import '../../utils/stock_rights.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/khata/khata_remind.dart' show KhataNote;
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart'
    show showSearchablePicker, PickerItem;
import '../../widgets/success_overlay.dart';
import '../../utils/currency.dart';
import '../orders/widgets/order_desk.dart' show OrderFindField;
import '../orders/widgets/order_kit.dart' show OrderPlaceField;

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

/// The bill a supplier gave, or the note for goods that go back to them.
///
/// For a paper that is written down later. What comes with a van goes in with
/// "Goods came in", which writes this bill along the way.
class SupplierBillScreen extends StatefulWidget {
  const SupplierBillScreen({
    super.key,
    this.kind = InvoiceType.purchase,
    this.purchaseOrderId,
    this.vendorId,
    this.vendorName,
    this.draft,
  });

  /// [InvoiceType.purchase] or [InvoiceType.debitNote].
  final InvoiceType kind;
  final String? purchaseOrderId;
  final String? vendorId;
  final String? vendorName;

  /// One that was put down unfinished.
  final InvoiceModel? draft;

  @override
  State<SupplierBillScreen> createState() => _SupplierBillScreenState();
}

class _SupplierBillScreenState extends State<SupplierBillScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _goodsFocus = FocusNode(debugLabel: 'goods search');
  final _partySectionKey = GlobalKey();
  final _itemsSectionKey = GlobalKey();
  InvoiceType get _invoiceType => widget.draft?.invoiceType ?? widget.kind;
  String? _selectedVendorId;
  String _selectedVendorName = '';
  String _selectedVendorGstin = '';
  String _selectedVendorState = '';
  String _placeOfSupply = '';
  bool _reverseCharge = false;

  /// Where the goods of this bill leave from, or a supplier's goods go. Null
  /// until somebody chose, then it is the first place of the shop.
  String? _place;

  /// Whether the prices on a supplier's paper have GST in them. Null until
  /// somebody said so here, then it is what Settings say of buying prices.
  bool? _paperHasGst;

  /// The number on the supplier's own paper.
  final _theirNumberCtrl = TextEditingController();
  DateTime _invoiceDate = DateTime.now();
  DateTime _dueDate = DateTime.now();
  final _notesCtrl = TextEditingController();
  final _discountPctCtrl = TextEditingController(text: '0');
  final _discountAmtCtrl = TextEditingController(text: '0');
  final List<_LineItem> _items = [_LineItem()];
  bool _isSaving = false;
  bool _saved = false;

  /// Goods of this supplier that came with no bill written for them, the newest
  /// first. This one may be it, and then they must not come in a second time.
  List<Delivery> _cameBefore = const [];

  /// Said: this bill is for the goods of that delivery.
  Delivery? _came;

  /// Said: it is for other goods.
  bool _isForOthers = false;
  bool get _mustSay => _cameBefore.isNotEmpty && _came == null && !_isForOthers;

  /// Pressed twice, or tried again after a lost answer, it is the same bill.
  late final _id = context.read<BillingProvider>().newBillId();
  int _paymentTermDays = 0;

  /// True once a save has been attempted, so inline errors only appear after
  /// the user has actually tried to submit.
  bool _submitted = false;

  /// Why the party section is invalid, or null.
  String? get _partyError {
    return _submitted && _selectedVendorId == null
        ? 'Which supplier is it from?'
        : null;
  }

  /// Why the items section is invalid, or null.
  String? get _itemsError {
    if (!_submitted) return null;
    if (_items.every((i) => i.productId == null)) {
      return 'Put something on it first.';
    }
    return null;
  }

  /// Whether anything has been entered worth warning about on the way out.
  ///
  bool get _isDirty =>
      _selectedVendorId != null ||
      _notesCtrl.text.trim() != (widget.draft?.notes.trim() ?? '') ||
      _items.any((i) => i.productId != null);

  /// The order this bill was started from.
  PurchaseOrderModel? get _order => _orderId.isEmpty
      ? null
      : context.read<PurchaseOrderProvider>().getOrderById(_orderId);
  String get _orderId =>
      widget.purchaseOrderId ?? widget.draft?.linkedPurchaseOrderId ?? '';

  /// Whether goods move when this bill is saved. Those of an order that came
  /// before their bill are in the shop already.
  bool get _movesGoods => switch (_invoiceType) {
    InvoiceType.purchase when _came == null => switch (_order) {
      final order? => billBringsGoods(order),
      null => true,
    },
    _ => false,
  };

  /// Whether the prices typed here have GST in them. The setting for selling
  /// prices says nothing about what a supplier writes.
  bool _gstInside(BillingSettings bs) =>
      _paperHasGst ?? bs.costIncludesTax ?? false;

  /// The day this paper of the supplier was written down before, or null.
  DateTime? get _writtenBefore {
    final number = _theirNumberCtrl.text.trim().toLowerCase();
    if (_invoiceType != InvoiceType.purchase || number.isEmpty) return null;
    // By then it is this one.
    if (_isSaving || _saved) return null;
    return context
        .read<BillingProvider>()
        .invoices
        .where(
          (bill) =>
              bill.isPurchase &&
              !bill.isCancelled &&
              bill.id != widget.draft?.id &&
              bill.vendorId == _selectedVendorId &&
              bill.supplierBillNumber.trim().toLowerCase() == number,
        )
        .firstOrNull
        ?.createdAt;
  }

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
      taxInclusive: _gstInside(bs),
      enableRoundOff: bs.enableRoundOff,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final bs = context.read<BillingSettingsProvider>().settings;
      _paymentTermDays = bs.defaultPaymentTermDays;
      _dueDate = _invoiceDate.add(Duration(days: _paymentTermDays));
      for (final item in _items) {
        item.taxCtrl.text = bs.defaultTaxRate.toString();
      }
      if (widget.vendorId != null) {
        _selectedVendorId = widget.vendorId;
        _selectedVendorName = widget.vendorName ?? '';
        _fillVendorDetails();
      }
      if (widget.draft case final draft?) {
        _prefillFromDraft(draft);
      } else if (widget.purchaseOrderId != null) {
        _prefillFromPurchaseOrder();
      }
      setState(() {});
      unawaited(_lookForGoods());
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
    li.taxCtrl.text = _rateOf(product);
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

  /// The GST rate of [product], or the usual one when it has none of its own.
  String _rateOf(ProductModel? product) =>
      (product?.taxRate ??
              context.read<BillingSettingsProvider>().settings.defaultTaxRate)
          .toString();

  /// Without the state of the supplier a bill from another one was split into CGST
  /// and SGST.
  void _fillVendorDetails() {
    final vendor = context.read<VendorProvider>().getVendorById(
      _selectedVendorId ?? '',
    );
    if (vendor == null) return;
    _selectedVendorGstin = vendor.gstin;
    _selectedVendorState = vendor.state;
    _placeOfSupply = GstHelpers.stateCodeOf(
      vendor.state.isNotEmpty ? vendor.state : vendor.gstin,
    );
  }

  /// Looks for goods of this supplier that came without a bill. Their bill often
  /// comes a day later, or at the end of the month.
  Future<void> _lookForGoods() async {
    final vendor = _selectedVendorId ?? '';
    setState(() {
      _cameBefore = const [];
      _came = null;
      _isForOthers = false;
    });
    final goods = context.read<GoodsInProvider?>();
    if (_invoiceType != InvoiceType.purchase ||
        _orderId.isNotEmpty ||
        vendor.isEmpty ||
        goods == null) {
      return;
    }
    final List<Delivery> all;
    try {
      all = await goods.service.book.latest(vendorId: vendor, limit: 12);
    } catch (_) {
      // Without internet nobody can tell. The bill is not saved then either.
      return;
    }
    if (!mounted || vendor != _selectedVendorId) return;
    final billing = context.read<BillingProvider>();
    final orders = context.read<PurchaseOrderProvider>();
    setState(() {
      _cameBefore = [
        for (final delivery in all)
          if (delivery.hasNoBill &&
              AppDates.daysUntil(delivery.at) >= -45 &&
              billing.billOfDelivery(delivery.id) == null &&
              (orders.getOrderById(delivery.orderId)?.invoiceId ?? '').isEmpty)
            delivery,
      ].take(3).toList();
    });
  }

  /// This bill is for the goods of [delivery]. They stand there with their
  /// counts, and only the prices are missing. Who has typed the goods here
  /// already, or finds the prices written there, stays: then this bill is only
  /// for the money.
  void _isFor(Delivery delivery) {
    final typed =
        widget.draft != null || _items.any((i) => i.productId != null);
    if (!typed &&
        (delivery.waitsForBill || delivery.isOpen) &&
        pageIsOpen(context, AppRoutes.goodsIn, listen: false)) {
      Navigator.pushReplacementNamed(
        context,
        AppRoutes.goodsIn,
        arguments: GoodsInStart(deliveryId: delivery.id),
      );
      return;
    }
    setState(() => _came = delivery);
  }

  /// Everything that stood on it when it was put down.
  void _prefillFromDraft(InvoiceModel draft) {
    _selectedVendorId = draft.vendorId.isEmpty ? null : draft.vendorId;
    _selectedVendorName = draft.vendorName;
    _selectedVendorGstin = draft.vendorGstin;
    _fillVendorDetails();
    _placeOfSupply = draft.placeOfSupply;
    _reverseCharge = draft.reverseCharge;
    _paperHasGst = draft.taxInclusive;
    _theirNumberCtrl.text = draft.supplierBillNumber;
    _notesCtrl.text = draft.notes;
    _discountPctCtrl.text = '${draft.discountPercent}';
    _discountAmtCtrl.text = '${draft.discountAmount}';
    _invoiceDate = draft.invoiceDate;
    _dueDate = draft.dueDate;
    for (final old in _items) {
      old.dispose();
    }
    _items.clear();
    for (final item in draft.items) {
      _items.add(
        _prefilledLine(item.productId, item.productName, item.quantity)
          ..priceCtrl.text = '${item.unitPrice}'
          ..discCtrl.text = '${item.discountPercent}'
          ..taxCtrl.text = '${item.taxRate}',
      );
      if (item.location.isNotEmpty) _place = item.location;
    }
    if (_items.isEmpty) _items.add(_LineItem());
  }

  void _prefillFromPurchaseOrder() {
    final po = context.read<PurchaseOrderProvider>().getOrderById(
      widget.purchaseOrderId!,
    );
    if (po == null) return;
    setState(() {
      _selectedVendorId = po.vendorId;
      _selectedVendorName = po.vendorName;
      _fillVendorDetails();
      _items.clear();
      // The supplier writes what came, and not what was asked for. Free pieces
      // are not on the paper, or stand there for nothing.
      final came = !billBringsGoods(po);
      for (final poItem in po.items) {
        final many = came
            ? poItem.receivedQuantity - poItem.freeQuantity
            : poItem.quantity;
        if (many <= 0) continue;
        final li = _prefilledLine(poItem.productId, poItem.productName, many);
        li.priceCtrl.text = poItem.unitPrice.toString();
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
    _theirNumberCtrl.dispose();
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

  Future<void> _save({required bool asDraft}) async {
    // Errors are shown inline against the section that is wrong as well as
    // scrolled to. A transient snackbar was the only feedback before, so the
    // message was gone by the time the offending section was on screen.
    setState(() => _submitted = true);
    if (!checkForm(_formKey)) return;
    if (_partyError != null || (_mustSay && !asDraft)) {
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
    final draft = widget.draft;

    final prefix = _invoiceType == InvoiceType.debitNote
        ? bs.debitNotePrefix
        : bs.purchasePrefix;
    final place =
        _place ?? defaultStockLocation(context.read<SettingsProvider>());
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
            location: _movesGoods ? place : '',
          ),
        )
        .toList();

    final partyGstin = _selectedVendorGstin;
    final partyState = _selectedVendorState;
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
      id: draft?.id ?? _id,
      invoiceType: _invoiceType,
      invoiceNumber: draft?.invoiceNumber ?? '',
      customerId: '',
      vendorId: _selectedVendorId ?? '',
      vendorName: _selectedVendorName,
      vendorGstin: _selectedVendorGstin,
      placeOfSupply: resolvedPos,
      isInterState: isInterState,
      cgstTotal: gstSplit.cgst,
      sgstTotal: gstSplit.sgst,
      igstTotal: gstSplit.igst,
      reverseCharge: _reverseCharge,
      taxEnabled: bs.enableTax,
      taxInclusive: _gstInside(bs),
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
      amountDue: totals.grandTotal,
      invoiceDate: _invoiceDate,
      dueDate: _dueDate,
      notes: _notesCtrl.text.trim(),
      termsText: bs.invoiceFooter,
      linkedPurchaseOrderId: _orderId.isEmpty ? _came?.orderId ?? '' : _orderId,
      deliveryId: _came?.id ?? '',
      supplierBillNumber: _theirNumberCtrl.text.trim(),
      supplierBillDate: _invoiceDate,
      createdBy: draft?.createdBy ?? user.uid,
      createdByName: draft?.createdByName ?? user.name,
      createdAt: draft?.createdAt ?? now,
      updatedAt: now,
    );

    final products = context.read<ProductProvider>();
    final orders = linkedOrdersFor(user, bs);
    if (asDraft) {
      final put = await billing.putDown(
        invoice,
        isNew: draft == null,
        seen: draft?.updatedAt,
      );
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _saved = put;
      });
      if (!put) {
        showErrorSnackBar(
          context,
          billing.errorMessage ?? 'This bill could not be put down. Try again.',
        );
        return;
      }
      await showSuccessOverlay(context, message: 'Put down');
      return;
    }
    final id = await billing.addInvoice(
      invoice,
      userId: user.uid,
      userName: user.name,
      defaultLocation: place,
      // Nobody said how the shop writes its buying prices: as on this paper.
      costsHaveGst: bs.costIncludesTax ?? _gstInside(bs),
      mayMoveStock: mayMoveStock(user),
      prefix: prefix,
      isNew: draft == null,
      autoCreateStandalonePurchaseOrder:
          _invoiceType == InvoiceType.purchase &&
          _orderId.isEmpty &&
          orders.purchase,
    );
    final warning = billing.saveWarning;
    if (id != null) {
      // Stock and buying prices are others now, on every page that shows them.
      unawaited(
        products.refreshProductsByIds([
          for (final item in invoiceItems) item.productId,
        ]),
      );
    }
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _saved = id != null;
    });

    if (id != null) {
      await showSuccessOverlay(context, message: 'The bill is saved');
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
        billing.errorMessage ?? 'The bill was not saved. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    // It is made of buying prices.
    permission: AppPermissions.viewCosts,
    featureName: "a supplier's bill",
    child: Builder(builder: _buildContent),
  );

  Widget _buildContent(BuildContext context) {
    final bs = context.watch<BillingSettingsProvider>().settings;
    final sym = Money.symbolOrFallback(bs.currencySymbol);

    final title = _invoiceType == InvoiceType.debitNote
        ? 'Goods go back to a supplier'
        : "A supplier's bill";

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
            title: title,
          ),
        ),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Expanded(child: _buildParts(bs, sym)),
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

  Widget _buildParts(BillingSettings bs, String sym) {
    const gap = SizedBox(height: 14);
    final party = KeyedSubtree(
      key: _partySectionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildVendorSection(),
          _SectionError(message: _partyError),
          if (_cameBefore.isNotEmpty && !_isForOthers) ...[
            const SizedBox(height: 10),
            _buildCameBefore(),
          ],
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
      main: [party, gap, ...goods],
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

  /// "+ Add new supplier" as a real button: it was 12 px text with a tap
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
        _fillVendorDetails();
      });
      unawaited(_lookForGoods());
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
        if (pageIsOpen(context, AppRoutes.addVendor))
          _addPartyLink(
            label: 'Add a supplier',
            permission: AppPermissions.addVendors,
            onTap: () => Navigator.pushNamed(context, AppRoutes.addVendor),
          ),
        ..._theirPaper(),
      ]);
    }
    return _section('Supplier', [
      _PickField(
        hint: 'Choose a supplier',
        value: _selectedVendorName,
        leading: LetterBlock(_selectedVendorName, size: 40),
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
            title: 'Choose a supplier',
          );
          if (value != null && mounted) pick(value);
        },
      ),
      if (pageIsOpen(context, AppRoutes.addVendor))
        _addPartyLink(
          label: 'Add a supplier',
          permission: AppPermissions.addVendors,
          onTap: () => Navigator.pushNamed(context, AppRoutes.addVendor),
        ),
      ..._theirPaper(),
    ]);
  }

  /// Asks whether the bill is for goods that are in the shop already.
  Widget _buildCameBefore() {
    String day(Delivery d) => AppDates.shortDay.format(d.at);
    if (_came case final came?) {
      return KhataNote(
        icon: Icons.inventory_2_rounded,
        text:
            'The goods of ${day(came)} are in your stock already. This bill is '
            'only for the money and the prices.',
        actions: [('It is for other goods', _forOthers)],
      );
    }
    final one = _cameBefore.length == 1 ? _cameBefore.single : null;
    final lost = _submitted ? 'Say this first, or they count twice. ' : '';
    return KhataNote(
      icon: Icons.local_shipping_rounded,
      danger: _submitted,
      text: one != null
          ? '${lost}Their goods came on ${day(one)}, ${_things(one)}. Is this '
                'the bill for them?'
          : '${lost}Their goods came without a bill. Is this the bill for one of '
                'these days?',
      actions: [
        for (final delivery in _cameBefore)
          (
            one != null
                ? 'Yes, for these goods'
                : '${day(delivery)}, ${_things(delivery)}',
            () => _isFor(delivery),
          ),
        ('No, other goods', _forOthers),
      ],
    );
  }

  void _forOthers() => setState(() {
    _came = null;
    _isForOthers = true;
  });

  static String _things(Delivery delivery) =>
      delivery.things == 1 ? '1 thing' : '${delivery.things} things';

  /// The number on the supplier's own paper. It says when the same paper was
  /// written down before.
  List<Widget> _theirPaper() {
    if (_invoiceType != InvoiceType.purchase) return const [];
    final before = _writtenBefore;
    return [
      const SizedBox(height: 10),
      TextFormField(
        controller: _theirNumberCtrl,
        decoration: InputDecoration(
          labelText: 'Number on their bill (optional)',
          errorText: before == null
              ? null
              : 'You wrote this bill down on ${AppDates.day.format(before)}.',
          errorMaxLines: 2,
        ),
        textCapitalization: TextCapitalization.characters,
        onChanged: (_) => setState(() {}),
      ),
    ];
  }

  /// Where the goods of this bill go, or leave from. Nobody is asked in a shop
  /// with one place.
  List<Widget> _placeField() {
    final settings = context.watch<SettingsProvider>();
    final places = settings.locations;
    if (!_movesGoods) {
      return [
        if (_order != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'The goods of this order are in your stock already. This bill is '
              'only for the money.',
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          ),
      ];
    }
    if (places.length < 2) return const [];
    return [
      OrderPlaceField(
        label: 'Goods go to',
        places: places,
        place: _place ?? defaultStockLocation(settings),
        onPicked: (place) => setState(() => _place = place),
      ),
      const SizedBox(height: 14),
    ];
  }

  Widget _buildNextNumberLine(BillingSettings bs) {
    final preview = switch (_invoiceType) {
      InvoiceType.purchase => bs.formatPurchaseNumber(bs.nextPurchaseNumber),
      _ => BillingSettings.documentNumber(
        bs.debitNotePrefix,
        bs.nextDebitNoteNumber,
      ),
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
                fontWeight: FontWeight.w600,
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
              label: 'Day on the bill',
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
              label: 'To pay by',
              date: _dueDate,
              onPicked: (d) => setState(() => _dueDate = d),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      DropdownButtonFormField<int>(
        icon: const Icon(Icons.expand_more_rounded),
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
    item.taxCtrl.text = _rateOf(result);
    // A single-unit product has no loose-pieces field, so none may linger
    // from the product picked before.
    if (result.unitsPerPack <= 1) item.pieceCtrl.text = '0';
    final price = result.costPrice;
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
      return _section('Items', [..._placeField(), _buildGoodsTable(bs)]);
    }
    final beside = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(50),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return _section('Items', [
      ..._placeField(),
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
                hint: 'Choose a product',
                value: item.productName,
                leading: ProductAvatar(
                  look: ProductLook.named(item.productName),
                  size: 40,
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

  InputDecoration _fieldDeco(String label) =>
      InputDecoration(labelText: label, isDense: true);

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
    final partyState = _selectedVendorState.isNotEmpty
        ? _selectedVendorState
        : _selectedVendorGstin;
    final posCode = GstHelpers.stateCodeOf(
      _placeOfSupply.isNotEmpty ? _placeOfSupply : partyState,
    );
    final isInter = GstHelpers.isInterStateSupply(
      sellerGstin: bs.taxId as String,
      sellerState: bs.businessState as String,
      partyGstin: _selectedVendorGstin,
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
          value: '−${Money.withSymbol(sym, t.totalDiscount)}',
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
              '${t.roundOff > 0 ? '+' : '−'}${Money.withSymbol(sym, t.roundOff.abs())}',
        ),
      Divider(height: 21, color: AppTheme.dividerC(context)),
      Row(
        children: [
          Text('Grand total', style: Theme.of(context).textTheme.titleLarge),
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
      if (bs.enableTax) ...[
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _gstInside(bs),
          onChanged: (v) => setState(() => _paperHasGst = v ?? false),
          title: Text(
            'The prices on their bill have GST in them',
            style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
          ),
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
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
    child: const FittedBox(
      fit: BoxFit.scaleDown,
      child: Text('Finish it later'),
    ),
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
            child: Text(
              _invoiceType == InvoiceType.debitNote
                  ? 'Save the note'
                  : 'Save the bill',
            ),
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
  });

  final String hint;
  final String value;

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
                  ? TextStyle(fontSize: 15, color: AppTheme.textTer(context))
                  : TextStyle(
                      fontSize: 15,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Icon(
        Icons.expand_more_rounded,
        size: 24,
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
                    fontSize: 15,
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
          size: 18,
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
            style: AppTheme.display(15, color: AppTheme.textPri(context)),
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
            size: 18,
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
