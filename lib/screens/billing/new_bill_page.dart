import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/name_slip.dart';
import '../../models/product_model.dart';
import '../../models/stock_hold_model.dart' show StockHoldSourceType;
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/pos_sync_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/quotation_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/slip_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/counter_sale_service.dart';
import '../../services/credit_control_service.dart';
import '../../services/customer_sales.dart';
import '../../services/unsent_changes.dart';
import '../../utils/bill_words.dart';
import '../../utils/buyer_habits.dart';
import '../../utils/currency.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/linked_order_policy.dart';
import '../../utils/slip_words.dart' show slipIdIn;
import '../../utils/stock_rights.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/khata/udhaar_sheet.dart';
import '../../widgets/loading_widget.dart';
import '../pos/pos_sounds.dart';
import '../pos/widgets/camera_scan_sheet.dart';
import '../pos/widgets/customer_sheet.dart';
import '../pos/widgets/pos_ui.dart';
import '../stock/widgets/slips_here.dart' show slipFor, slipOfCode, slipsOf;
import '../stock/widgets/slip_rest.dart';
import 'bill_form.dart';
import 'new_bill_desk.dart';
import 'new_bill_phone.dart';
import 'widgets/bill_made_view.dart';

/// What a new bill begins with. All of it can be left out.
class NewBillStart {
  const NewBillStart({
    this.kind = InvoiceType.sales,
    this.customerId = '',
    this.customerName = '',
    this.orderId = '',
    this.quotationId = '',
    this.slipId = '',
    this.paperId = '',
    this.draftId = '',
    this.againId = '',
    this.goods = const [],
  });

  final InvoiceType kind;
  final String customerId;
  final String customerName;
  final String orderId;
  final String quotationId;

  /// The name slip its goods are tied up under.
  final String slipId;

  /// The delivery slip, or the bill before the sale, it is made of.
  final String paperId;

  /// One that was put down unfinished.
  final String draftId;

  /// A bill of which the same is wanted once more.
  final String againId;
  final List<InvoiceStartItem> goods;

  /// Whether it was opened for something, and goes back there afterwards.
  bool get hasPurpose => [
    customerId,
    orderId,
    quotationId,
    slipId,
    paperId,
    draftId,
    againId,
  ].any((id) => id.isNotEmpty);

  /// Goods and prices were settled before. What is left to ask is the money. Of a
  /// name slip often only a part goes, so there the goods come first.
  bool get isAgreed =>
      [orderId, quotationId, paperId].any((id) => id.isNotEmpty);
}

/// "New bill": who buys, what they take, whether it is paid.
class NewBillPage extends StatefulWidget {
  const NewBillPage({super.key, this.start = const NewBillStart()});

  final NewBillStart start;

  @override
  State<NewBillPage> createState() => NewBillPageState();
}

/// What the page can do, for the phone's layout and the computer's.
class NewBillPageState extends State<NewBillPage> {
  late BillForm form;
  final sounds = PosSounds();
  final messages = GlobalKey<ScaffoldMessengerState>();
  bool saving = false;
  bool _leaves = false;

  /// Closes what slid over the bill on a phone, and says whether there was
  /// something. Back means that first.
  bool Function()? closePanel;

  /// Why it was not saved, until something changes.
  String? said;

  /// What can be done about that, next to it.
  (String, VoidCallback)? saidAction;
  PosSaleOutcome? _made;

  /// How long the bill took, for its end.
  Duration? _took;

  /// What stays of the name slip the bill was made of.
  SlipLeft? _left;

  /// The answer to a press is missing. The bill may be saved.
  bool _unsure = false;

  /// Bills are still loading, and what this one begins with is among them.
  bool _waits = false;

  UserModel get user => context.read<AuthProvider>().currentUser!;
  BillingSettings get settings =>
      context.read<BillingSettingsProvider>().settings;
  String get symbol => Money.symbolOrFallback(settings.currencySymbol);
  String money(double value) => Money.short(symbol, value);

  @override
  void initState() {
    super.initState();
    form = _empty();
    _begin();
  }

  @override
  void dispose() {
    form.dispose();
    sounds.dispose();
    super.dispose();
  }

  BillForm _empty({InvoiceType? kind}) {
    final settings = context.read<BillingSettingsProvider>();
    final products = context.read<ProductProvider>();
    final prices = context.read<PriceListProvider>();
    final places = context.read<SettingsProvider>();
    final auth = context.read<AuthProvider>();
    return BillForm(
      id: context.read<BillingProvider>().newBillId(),
      shop: () => settings.settings,
      productById: products.productById,
      priceFor: (product, customerId, pieces) => prices
          .priceFor(
            product: product,
            customerId: customerId,
            quantity: pieces < 1 ? 1 : pieces,
          )
          .unitPrice,
      startPlace: () => defaultStockLocation(places),
      habitsOf: (customerId) =>
          BuyerHabits.of(allBills(context, listen: false), customerId),
      creditFor: _creditFor,
      isAdmin: auth.currentUser?.isAdmin ?? false,
      askOwner: () => auth.askOwner,
      kind: kind ?? widget.start.kind,
    )..addListener(_changed);
  }

  void _changed() {
    if (mounted) {
      setState(() {
        said = null;
        saidAction = null;
      });
    }
  }

  // --- Beginning -------------------------------------------------------------

  void _begin() {
    final start = widget.start;
    final bills = context.read<BillingProvider>();
    final needed = [
      start.draftId,
      start.paperId,
      start.againId,
    ].where((id) => id.isNotEmpty).firstOrNull;
    final bill = needed == null ? null : bills.getInvoiceById(needed);
    if (needed != null && bill == null) {
      // Opened by its address, or put down a moment ago: it is on its way.
      _waits = true;
      bills.addListener(_lookAgain);
      return;
    }
    _fill(bill);
    form.isUntouched();
  }

  void _lookAgain() {
    final bills = context.read<BillingProvider>();
    final start = widget.start;
    final bill = bills.getInvoiceById(
      [start.draftId, start.paperId, start.againId].join(),
    );
    if (bill == null && !bills.hasLoaded) return;
    bills.removeListener(_lookAgain);
    setState(() => _waits = false);
    if (bill == null) {
      said = 'This bill is not here any more. Somebody may have deleted it.';
      return;
    }
    _fill(bill);
    form.isUntouched();
  }

  CustomerModel? _customer(String id) =>
      context.read<CustomerProvider>().getCustomerById(id);

  void _fill(InvoiceModel? bill) {
    final start = widget.start;
    if (start.draftId.isNotEmpty) return _fillDraft(bill!);
    if (start.paperId.isNotEmpty) {
      form
        ..id = _idForPaper(bill!)
        ..fillFromPaper(bill, customer: _customer(bill.customerId));
      return;
    }
    if (start.againId.isNotEmpty) {
      form
        ..setCustomer(_customer(bill!.customerId))
        ..addAllOf(bill);
      return;
    }
    if (start.orderId.isNotEmpty) {
      final order = context.read<SalesOrderProvider>().getOrderById(
        start.orderId,
      );
      if (order == null) return;
      form.keptForIt = _keptForOrder(order.id);
      form.fillOrder(order, customer: _customer(order.customerId));
      return;
    }
    if (start.quotationId.isNotEmpty) {
      final quotation = context.read<QuotationProvider>().byId(
        start.quotationId,
      );
      if (quotation == null) return;
      form.fillQuotation(quotation, customer: _customer(quotation.customerId));
      return;
    }
    if (start.slipId.isNotEmpty) {
      final slip = slipsOf(
        context,
        listen: false,
      ).where((s) => s.id == start.slipId).firstOrNull;
      if (slip == null) return;
      form.fillSlip(slip, customer: _customer(slip.customerId));
      return;
    }
    if (start.customerId.isNotEmpty) {
      final now = DateTime.now();
      form.setCustomer(
        _customer(start.customerId) ??
            // Not loaded yet. The page they came from knew the name.
            CustomerModel(
              id: start.customerId,
              name: start.customerName,
              createdAt: now,
              updatedAt: now,
            ),
      );
    }
    if (start.goods.isNotEmpty) form.fillGoods(start.goods);
  }

  void _fillDraft(InvoiceModel draft) {
    final slip = draft.nameSlipId.isEmpty
        ? null
        : slipsOf(
            context,
            listen: false,
          ).where((s) => s.id == draft.nameSlipId).firstOrNull;
    form
      ..keptForIt = _keptForOrder(draft.linkedSalesOrderId)
      ..fillDraft(
        draft,
        customer: _customer(draft.customerId),
        order: draft.linkedSalesOrderId.isEmpty
            ? null
            : context.read<SalesOrderProvider>().getOrderById(
                draft.linkedSalesOrderId,
              ),
        quotation: draft.quotationId.isEmpty
            ? null
            : context.read<QuotationProvider>().byId(draft.quotationId),
        slip: slip,
      );
  }

  /// What is kept aside for an order, for whoever may see that.
  Map<String, Map<String, int>> _keptForOrder(String orderId) => orderId.isEmpty
      ? const {}
      : BillForm.keptOn(
          context.read<StockProvider>().activeHolds.where(
            (hold) =>
                hold.sourceType == StockHoldSourceType.salesOrder &&
                hold.sourceId == orderId,
          ),
        );

  /// The same id on every phone, so that two people who make the bill of one
  /// delivery slip make one bill. A cancelled one leaves room for the next.
  String _idForPaper(InvoiceModel paper) {
    final before = context
        .read<BillingProvider>()
        .invoices
        .where((bill) => bill.fromPaperId == paper.id && bill.isCancelled)
        .length;
    return before == 0 ? '${paper.id}-bill' : '${paper.id}-bill-${before + 1}';
  }

  // --- What the page shows ---------------------------------------------------

  /// Goods that leave have to be written in the stock history, and not everybody
  /// may.
  bool get mayMoveGoods => !form.movesGoods || mayMoveStock(user);

  /// The places of the shop, when there is more than one to choose from.
  List<String> get places {
    final all = context.read<SettingsProvider>().locations;
    return all.length > 1 ? all : const [];
  }

  bool get seesBills => user.hasPermission(AppPermissions.viewInvoices);

  /// Who comes most often, for the first question, and with [all] everybody else
  /// after them.
  List<CustomerModel> buyers(BuildContext context, {bool all = false}) {
    final byId = {
      for (final c in context.watch<CustomerProvider>().activeCustomers)
        c.id: c,
    };
    final often = [
      for (final id in buyersOf(allBills(context))) ?byId.remove(id),
    ];
    return buyersNow = [...often, ...(all ? byId.values : byId.values.take(6))];
  }

  /// As they were shown last.
  List<CustomerModel> buyersNow = const [];

  /// "owes ₹1,411", or their phone number.
  String lineOf(CustomerModel customer) {
    if (seesBills) {
      final owed = oweBook(context, listen: false).of(customer.id);
      if (owed >= .005) return 'owes ${money(owed)}';
      if (owed <= -.005) return 'you hold ${money(-owed)}';
    }
    return customer.phone;
  }

  /// What to offer for one tap: what this customer mostly takes, or what the shop
  /// sells most.
  List<ProductModel> offers({int most = 30}) => [
    for (final id in form.habits.often) ?form.productById(id),
  ].take(most).toList();

  List<String> get sentBefore => form.customer == null
      ? const []
      : CustomerSales.sentBefore(
          allBills(context, listen: false),
          form.customer!.id,
        );

  CreditExposure? _creditFor(CustomerModel customer, double more) {
    if (!KhataRights.of(context, listen: false).see) {
      return CreditControlService.unknown(customer);
    }
    final khata = khataView(context, customer.id, listen: false);
    return CreditControlService.exposureAfterSale(
      customer: customer,
      invoices: khata.bills,
      khata: khata.khata,
      symbol: symbol,
      amount: more,
    );
  }

  /// The money of this customer that lies here: the deposit of the name slip, or
  /// what is free.
  void _lookAtHeld(BuildContext context) {
    if (saving || _unsure) return;
    final customer = form.customer;
    if (customer == null || !KhataRights.of(context).see) {
      form.held = 0;
      return;
    }
    final khata = khataView(context, customer.id).khata;
    form.held = form.slipId.isEmpty
        ? khata?.freeKept ?? 0
        : khata?.keptFor[form.slipId] ?? 0;
  }

  // --- Choosing --------------------------------------------------------------

  Future<void> chooseCustomer() async {
    final customers = context.read<CustomerProvider>();
    final book = seesBills ? oweBook(context, listen: false) : null;
    final picked = await showPosPanel<Object>(
      context,
      builder: (_) => PosCustomerSheet(
        customers: customers,
        symbol: symbol,
        duesOf: (id) => book?.of(id) ?? 0,
        canAdd: user.hasPermission(AppPermissions.addCustomers),
        canEdit: user.hasPermission(AppPermissions.editCustomers),
        createdBy: user.uid,
        createdByName: user.name,
        selectedId: form.customer?.id ?? '',
      ),
    );
    if (!mounted || picked == null) return;
    final slip = form.slipId;
    form.setCustomer(picked is CustomerModel ? picked : null);
    if (slip.isNotEmpty && form.slipId.isEmpty) {
      say('The goods with the other name on them stay tied up.');
    }
  }

  /// A bundle that lies here for the customer, and is not on the bill.
  NameSlip? theirSlip(BuildContext context) =>
      !form.isSale || form.slipId.isNotEmpty || widget.start.orderId.isNotEmpty
      ? null
      : slipFor(context, form.customer?.id ?? '');

  /// What was kept aside before there were slips becomes one first.
  Future<void> takeSlip(NameSlip slip) async {
    if (slip.isSlip) return form.joinSlip(slip);
    final slips = context.read<SlipProvider>();
    final id = await slips.asSlip(
      slip,
      isOnline: context.read<PosSyncProvider>().isOnline,
    );
    if (!mounted) return;
    if (id == null) return say(slips.errorMessage ?? 'It did not work.');
    form.joinSlip(slip.named(id));
  }

  /// Another limit, or another day to pay, for whoever may agree on it.
  VoidCallback? get changeLimit {
    final customer = form.customer;
    if (customer == null ||
        !user.hasAnyPermission(const [
          AppPermissions.manageCreditLimits,
          AppPermissions.editCustomers,
        ])) {
      return null;
    }
    return () async {
      await showUdhaarSheet(context, customer);
      if (!mounted) return;
      final now = _customer(customer.id);
      if (now != null) form.refreshCustomer(now);
      form.changed();
    };
  }

  // --- Goods -----------------------------------------------------------------

  List<ProductModel> withCode(String code) => productsWithBarcode(
    context.read<ProductProvider>().analyticsProducts,
    code,
  );

  /// Goes on with the camera until it is closed. Every code is one piece more.
  Future<void> scan() => showPosPanel<void>(
    context,
    builder: (_) => PosCameraScan(
      onCode: (code) async => scanned(code),
      summary: () {
        final things = form.lines.length;
        return '${things == 1 ? '1 thing' : '$things things'}, '
            '${money(form.total)}';
      },
    ),
  );

  PosScanReply scanned(String code) {
    if (slipIdIn(code) != null) return _scannedSlip(code);
    final found = withCode(code);
    if (found.length != 1) {
      sounds.rejected();
      return PosScanReply(
        found.isEmpty
            ? 'Not in your list: $code'
            : '${found.length} things have this code. Type the name.',
        added: false,
      );
    }
    final (line, _) = form.add(found.single, scanned: true);
    sounds.scanned();
    return PosScanReply(
      '${line.name}, ${line.wordsOf(line.pieces)}',
      added: true,
    );
  }

  /// The tag of a bundle was scanned.
  PosScanReply _scannedSlip(String code) {
    final slip = slipOfCode(context, code);
    final other = form.slipId.isNotEmpty && form.slipId != slip?.id;
    if (slip == null || other) {
      sounds.rejected();
      return PosScanReply(
        slip == null
            ? 'Nothing is tied up on this slip any more.'
            : 'One bill takes one slip. Finish this one first.',
        added: false,
      );
    }
    if (form.customer?.id != slip.customerId) {
      form.setCustomer(_customer(slip.customerId));
      if (form.customer == null && slip.hasName) {
        form.buyerName.text = slip.name;
      }
    }
    form.joinSlip(slip);
    sounds.scanned();
    return PosScanReply('Tied up for ${slip.name}', added: true);
  }

  /// Everything of the last time once more, beside what is on it already.
  void sameAgain() {
    final last = form.habits.last;
    if (last == null || form.hasAllOf(last)) return;
    HapticFeedback.selectionClick();
    form.addAllOf(last);
  }

  // --- Other papers ----------------------------------------------------------

  /// The other papers one can write, for whoever needs them. A shopkeeper who
  /// makes a bill is not asked.
  Future<void> chooseKind() async {
    final picked = await showPosPanel<InvoiceType>(
      context,
      builder: (sheet) => PosPanel(
        title: 'What do you want to write?',
        child: Column(
          children: [
            for (final kind in [
              InvoiceType.sales,
              InvoiceType.deliveryChallan,
              InvoiceType.proforma,
              if (user.seesCosts) InvoiceType.purchase,
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(paperNameOf(kind)),
                subtitle: Text(_whatFor(kind)),
                trailing: kind == form.kind
                    ? Icon(Icons.check_rounded, color: AppTheme.primary(sheet))
                    : null,
                onTap: () => Navigator.pop(sheet, kind),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == InvoiceType.purchase) {
      unawaited(
        Navigator.pushNamed(
          context,
          AppRoutes.createInvoice,
          arguments: <String, dynamic>{'type': picked},
        ),
      );
      return;
    }
    form.kind = picked;
  }

  static String _whatFor(InvoiceType kind) => switch (kind) {
    InvoiceType.sales => 'Goods are sold',
    InvoiceType.deliveryChallan =>
      'Goods go along with it, the bill comes later',
    InvoiceType.proforma => 'What it will cost, before they buy',
    InvoiceType.purchase => 'Goods you bought. Best with "Goods came in"',
    // Goods that come back or go back start on the bill they were on.
    InvoiceType.debitNote || InvoiceType.creditNote => '',
  };

  // --- Saving ----------------------------------------------------------------

  void say(String words, {(String, VoidCallback)? action}) {
    unawaited(HapticFeedback.heavyImpact());
    setState(() {
      said = words;
      saidAction = action;
    });
  }

  /// Which line has too few, in a shop that does not sell what is not there.
  String? get tooFew {
    if (settings.allowSaleBeyondStock) return null;
    final line = form.shorts.keys.firstOrNull;
    return line == null
        ? null
        : 'There is not enough of ${line.name}. Look at its line.';
  }

  /// Why it cannot be saved now, or null.
  String? get whyNot => form.goodsProblem ?? tooFew ?? form.problem(money);

  String get _prefix => switch (form.kind) {
    InvoiceType.deliveryChallan => settings.challanPrefix,
    InvoiceType.proforma => settings.proformaPrefix,
    _ => settings.invoicePrefix,
  };

  Future<void> save() async {
    if (saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (whyNot case final no?) return say(no);
    final billing = context.read<BillingProvider>();
    final products = context.read<ProductProvider>();
    final me = user;
    final bill = form.finished(
      userId: form.draft?.createdBy ?? me.uid,
      userName: form.draft?.createdByName ?? me.name,
      registerSessionId: openShiftOf(context),
    );
    final origin = billing.originOf(bill);
    final left = form.slipLeftBy(bill);
    setState(() {
      saving = true;
      said = null;
      saidAction = null;
    });
    try {
      final made = await context.read<PosSyncProvider>().sell(
        invoice: bill,
        invoicePrefix: _prefix,
        defaultLocation: defaultStockLocation(context.read<SettingsProvider>()),
        createSalesOrder:
            form.isSale &&
            origin == null &&
            linkedOrdersFor(me, settings).sales,
        allowShortStock: settings.allowSaleBeyondStock,
        onStock: products.applyStock,
        stockNow: {
          for (final line in form.lines)
            if (form.productById(line.productId) case final product?)
              product.id: {
                'quantity': product.quantity,
                'locationQuantities': product.locationQuantities,
                'heldLocationQuantities': product.heldLocationQuantities,
              },
        },
        origin: origin,
        useKept: form.usedHeld,
        keptSlipId: form.slipId,
        fromDraft: form.draft != null,
        draftSeen: form.draft?.updatedAt,
        action: 'bill_made',
      );
      if (!mounted) return;
      if (made.alreadySaved &&
          (made.invoice.grandTotal - bill.grandTotal).abs() > 0.01) {
        // The answer to the first press was lost, and the bill was changed since.
        form.id = billing.newBillId();
        form.draft = null;
        setState(() => saving = false);
        say(
          'This bill was saved already as ${made.invoice.invoiceNumber}, for '
          '${money(made.invoice.grandTotal)}. What you see now is another one. '
          'Save it only if you want both.',
        );
        return;
      }
      sounds.scanned();
      _keepAddress(bill);
      // What is still kept of them is known only when they are read again.
      if (origin != null) {
        unawaited(
          products.refreshProductsByIds([
            for (final line in form.lines)
              if (line.productId.isNotEmpty) line.productId,
          ]),
        );
      }
      setState(() {
        saving = false;
        _unsure = false;
        _took = form.timeSoFar;
        _made = made;
        _left = left;
      });
    } on DraftChangedException catch (e) {
      _failed(e.message, action: ('Show me', _reloadDraft));
    } catch (e) {
      if (e is StockShortException) {
        // Somebody else sold some. The lines turn red as soon as they are here.
        unawaited(
          products.refreshProductsByIds([
            for (final line in form.lines)
              if (line.productId.isNotEmpty) line.productId,
          ]),
        );
      }
      if (e is UnsureSaleException) {
        _unsure = true;
        _left = left;
      }
      _failed(
        friendlyError(
          e,
          fallback:
              'The bill was not saved, and your stock did not change. Try '
              'again.',
        ),
      );
    }
  }

  /// It was saved after all: here it is, among the bills of the shop.
  void _lookIfItIsThere(BuildContext context) {
    if (!_unsure || saving) return;
    final there = context.watch<BillingProvider>().getInvoiceById(form.id);
    if (there == null || there.isDraft) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_unsure || saving) return;
      setState(() {
        _unsure = false;
        _made = PosSaleOutcome(invoice: there);
      });
    });
  }

  void _failed(String words, {(String, VoidCallback)? action}) {
    if (!mounted) return;
    sounds.rejected();
    setState(() => saving = false);
    say(words, action: action);
  }

  void _reloadDraft() {
    final now = context.read<BillingProvider>().getInvoiceById(form.id);
    if (now == null || !now.isDraft) {
      say('This bill is made already. Look in Billing.');
      return;
    }
    _fillDraft(now);
    form.changed();
  }

  /// What was asked for because the bill is big is kept with the customer, so it
  /// is asked once.
  void _keepAddress(InvoiceModel bill) {
    final customer = form.customer;
    if (customer == null ||
        !form.asksBuyer ||
        !user.hasPermission(AppPermissions.editCustomers)) {
      return;
    }
    final next = customer.copyWith(
      address: customer.address.trim().isEmpty ? bill.customerAddress : null,
      state: customer.state.trim().isEmpty ? bill.placeOfSupply : null,
    );
    if (next.address == customer.address && next.state == customer.state) {
      return;
    }
    unawaited(context.read<CustomerProvider>().updateCustomer(next));
  }

  // --- Leaving ---------------------------------------------------------------

  /// Puts the bill down as it is. It waits in Billing under "Not finished".
  Future<void> finishLater() async {
    if (saving) return;
    final billing = context.read<BillingProvider>();
    final app = Navigator.of(context).context;
    setState(() => saving = true);
    final ok = await UnsentChanges.instance.keep(
      billing.putDown(
        form.unfinished(userId: user.uid, userName: user.name),
        isNew: form.draft == null,
        seen: form.draft?.updatedAt,
      ),
    );
    if (!mounted) return;
    setState(() => saving = false);
    if (!ok) {
      say(
        billing.errorMessage ?? 'This bill could not be put down. Try again.',
        action: form.draft == null ? null : ('Show me', _reloadDraft),
      );
      return;
    }
    showSuccessSnackBar(app, 'Put down. It waits in Billing: "Not finished".');
    leave();
  }

  /// Leaves without another question.
  void leave() {
    setState(() => _leaves = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.maybePop(context);
    });
  }

  Future<void> askLeave() async {
    final again = form.draft != null;
    final picked = await showPosPanel<String>(
      context,
      maxWidth: 420,
      builder: (sheet) => PosPanel(
        title: 'This bill is not finished',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            FilledButton(
              key: const Key('bill-leave-later'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
              onPressed: () => Navigator.pop(sheet, 'later'),
              child: const Text('Finish it later'),
            ),
            OutlinedButton(
              key: const Key('bill-leave-away'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 50),
                foregroundColor: AppTheme.danger(sheet),
              ),
              onPressed: () => Navigator.pop(sheet, 'away'),
              child: Text(again ? 'Leave it as it was' : 'Throw it away'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheet),
              child: const Text('Go on writing'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (picked == 'later') await finishLater();
    if (picked == 'away') leave();
  }

  /// An empty leaf for the next customer.
  void next() => setState(() {
    final before = form;
    form = _empty(kind: before.kind);
    _made = null;
    _took = null;
    _left = null;
    _unsure = false;
    // Its fields may still be on the screen in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
  });

  @override
  Widget build(BuildContext context) {
    // The goods are shown with the stock and the prices of this moment.
    context.watch<ProductProvider>();
    context.watch<BillingSettingsProvider>();
    context.watch<PriceListProvider>();
    context.watch<SettingsProvider>();
    if (_waits) return const Scaffold(body: LoadingWidget());
    if (_made case final made?) {
      return BillMadeView(
        bill: made.invoice,
        settings: settings,
        took: _took,
        isWaiting: made.isWaiting,
        wasThere: made.alreadySaved,
        rest: switch (_left) {
          null => null,
          final left => SlipRest(left),
        },
        onNext: next,
        onDone: widget.start.hasPurpose
            ? () => Navigator.pop(context, made.invoice.id)
            : null,
        onOpen: seesBills
            ? () => Navigator.pushNamed(
                context,
                AppRoutes.invoiceDetail,
                arguments: made.invoice.id,
              )
            : null,
      );
    }
    _lookAtHeld(context);
    _lookIfItIsThere(context);
    return PopScope(
      canPop: _leaves || !form.isBegun,
      onPopInvokedWithResult: (popped, _) {
        if (popped || saving || (closePanel?.call() ?? false)) return;
        unawaited(askLeave());
      },
      child: FormSides.fitsIn(context)
          ? NewBillDesk(page: this)
          : NewBillPhone(page: this),
    );
  }
}
