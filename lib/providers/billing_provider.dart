import 'dart:async';
import 'package:flutter/material.dart';
import '../models/invoice_model.dart';
import '../models/purchase_order_model.dart';
import '../models/return_model.dart';
import '../utils/error_helpers.dart';
import '../utils/invoice_search.dart';
import '../utils/purchase_order_bill_sync.dart';
import '../utils/sale_refund.dart' show RefundQuote;
import '../utils/stock_places.dart';
import '../services/bill_goods_service.dart' show GoodsGoneException;
import '../services/bill_origin.dart';
import '../services/database_service.dart';

class BillingProvider extends ChangeNotifier {
  BillingProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<InvoiceModel> _invoices = [];
  bool _isLoading = false;
  bool _hasLoaded = false;
  String? _errorMessage;
  String? _saveWarning;
  GoodsGoneException? _goodsGone;
  StreamSubscription? _invoicesSubscription;
  bool _checkingOverdue = false;

  List<InvoiceModel> get invoices => _invoices;
  bool get isLoading => _isLoading;

  /// The bills have arrived at least once, so none really means none.
  bool get hasLoaded => _hasLoaded || _invoices.isNotEmpty;
  String? get errorMessage => _errorMessage;

  /// Something the last [addInvoice] could not do although it did save, or
  /// null. Kept apart from [errorMessage], which the invoice list, the ledger
  /// and the reports show as a failure until something clears it.
  String? get saveWarning => _saveWarning;

  /// Why the last [markAsCancelled] could not take a supplier's goods out.
  GoodsGoneException? get goodsGone => _goodsGone;

  List<InvoiceModel> get salesInvoices =>
      _invoices.where((i) => i.invoiceType == InvoiceType.sales).toList();

  /// The supplier's bill for goods that came before it, or null.
  InvoiceModel? billOfDelivery(String deliveryId) => deliveryId.isEmpty
      ? null
      : _invoices
            .where(
              (i) => i.deliveryId == deliveryId && !i.isCancelled && !i.isDraft,
            )
            .firstOrNull;

  /// Credit notes raised against sales invoices. Excluded from receivables:
  /// a credit reduces the balance of the invoice it references rather than
  /// standing as its own claim.
  List<InvoiceModel> get creditNotes =>
      _invoices.where((i) => i.isCreditNote).toList();

  /// What came back of a bill, or of a supplier's bill went back to them, the newest
  /// first.
  List<InvoiceModel> creditNotesForInvoice(String invoiceId) =>
      _invoices
          .where(
            (i) =>
                (i.isCreditNote || i.isDebitNote) &&
                i.creditedInvoiceId == invoiceId,
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<InvoiceModel> get purchaseInvoices =>
      _invoices.where((i) => i.invoiceType == InvoiceType.purchase).toList();

  List<InvoiceModel> invoicesByStatus(InvoiceStatus status) =>
      _invoices.where((i) => i.status == status).toList();

  List<InvoiceModel> invoicesForCustomer(String customerId) =>
      _invoices.where((i) => i.customerId == customerId && i.isSales).toList();

  List<InvoiceModel> invoicesForVendor(String vendorId) =>
      _invoices.where((i) => i.vendorId == vendorId && i.isPurchase).toList();

  InvoiceModel? getInvoiceById(String id) {
    for (final inv in _invoices) {
      if (inv.id == id) return inv;
    }
    return null;
  }

  /// Resolves a human-readable invoice/bill number (or compact variant) to a
  /// loaded invoice. Returns null if ambiguous (e.g. duplicate trailing seq).
  InvoiceModel? getInvoiceByInvoiceNumber(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    InvoiceModel? exactCi;
    for (final inv in _invoices) {
      if (inv.invoiceNumber.toLowerCase() == trimmed.toLowerCase()) {
        exactCi = inv;
        break;
      }
    }
    if (exactCi != null) return exactCi;

    final qNorm = normalizeInvoiceSearchQuery(trimmed);
    final qCompact = compactInvoiceKey(qNorm);
    if (qCompact.isNotEmpty) {
      for (final inv in _invoices) {
        final invCompact = compactInvoiceKey(
          normalizeInvoiceSearchQuery(inv.invoiceNumber),
        );
        if (invCompact == qCompact) return inv;
      }
    }

    if (RegExp(r'^\d+$').hasMatch(qNorm)) {
      final qVal = int.tryParse(qNorm);
      if (qVal == null) return null;
      InvoiceModel? match;
      for (final inv in _invoices) {
        final m = RegExp(r'(\d+)\s*$').firstMatch(inv.invoiceNumber.trim());
        if (m == null) continue;
        final suffix = int.tryParse(m.group(1)!);
        if (suffix == qVal) {
          if (match != null) return null;
          match = inv;
        }
      }
      return match;
    }

    return null;
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _invoicesSubscription?.cancel();
    _isLoading = true;
    _invoicesSubscription = _databaseService.getInvoices().listen(
      (invoices) {
        _invoices = invoices;
        _errorMessage = null;
        _checkOverdue();
        _isLoading = false;
        _hasLoaded = true;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load your bills.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  Future<void> _checkOverdue() async {
    if (_checkingOverdue) return;
    _checkingOverdue = true;
    try {
      final overdue = _invoices
          .where(
            (inv) =>
                (inv.status == InvoiceStatus.sent ||
                    inv.status == InvoiceStatus.partiallyPaid) &&
                inv.isOverdue,
          )
          .toList();

      for (final inv in overdue) {
        // Field-scoped, not updateInvoice(). That writes the whole document
        // from this provider's stream snapshot, and this runs on *every*
        // snapshot — so a payment transaction committing in between was undone
        // by the overdue write putting the pre-payment `payments` array and
        // `amountPaid` back.
        await _databaseService.markInvoiceOverdue(inv.id);
      }
    } finally {
      _checkingOverdue = false;
    }
  }

  void reset() {
    _invoicesSubscription?.cancel();
    _invoicesSubscription = null;
    _invoices = [];
    _isLoading = false;
    _hasLoaded = false;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  /// Saves [incoming] and gives its id, or null with [errorMessage] saying why
  /// nothing was saved.
  ///
  /// Everything is written in one step: the number with [prefix], the bill, its
  /// goods, and the order it is made from. It used to be put down as a draft
  /// first, and when some of the goods were missing the draft stayed, with a
  /// number used up, and nobody could open it again.
  ///
  /// A bill that has an id keeps it. Whoever tries again with the same id after
  /// the answer was lost gets the bill that was saved.
  Future<String?> addInvoice(
    InvoiceModel incoming, {
    String userId = '',
    String userName = '',
    String defaultLocation = 'Main',
    bool autoCreateStandaloneSalesOrder = false,
    bool autoCreateStandalonePurchaseOrder = false,
    bool costsHaveGst = false,
    bool mayMoveStock = true,
    String prefix = '',
    bool isNew = true,
  }) async {
    _errorMessage = null;
    _saveWarning = null;
    final place = defaultLocation.trim().isEmpty
        ? 'Main'
        : defaultLocation.trim();
    final db = _databaseService;
    try {
      final id = incoming.id.isNotEmpty ? incoming.id : db.bills.newId();
      final bill = (await _withPlaces(incoming, place)).copyWith(id: id);
      if (bill.isDraft) {
        if (isNew) await db.enforceBillLimit();
        await db.bills.putDown(bill, isNew: isNew);
        return id;
      }
      if (bill.isPurchase) {
        if (isNew) await db.enforceBillLimit();
        return await _addSupplierBill(
          bill,
          userId: userId,
          userName: userName,
          place: place,
          costsHaveGst: costsHaveGst,
          mayMoveStock: mayMoveStock,
          prefix: prefix,
          orderAlong: autoCreateStandalonePurchaseOrder,
        );
      }
      final order = bill.isSales ? bill.linkedSalesOrderId : '';
      final made = await db.bills.post(
        invoice: bill,
        saleId: id,
        invoicePrefix: prefix,
        defaultLocation: place,
        actingUserId: userId,
        actingUserName: userName,
        createSalesOrder: autoCreateStandaloneSalesOrder && order.isEmpty,
        origin: order.isEmpty ? null : db.salesOrderOrigin(order, billId: id),
        fromDraft: !isNew,
        action: 'bill_made',
      );
      return made.invoice.id;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not make the bill.');
      notifyListeners();
      return null;
    }
  }

  /// What a customer's [bill] is made from, to be written in the same step: an
  /// order, a quotation or a name slip. Null for one that is only a bill.
  BillOrigin? originOf(InvoiceModel bill) => switch (bill) {
    InvoiceModel(isSales: false) => null,
    InvoiceModel(linkedSalesOrderId: final id) when id.isNotEmpty =>
      _databaseService.salesOrderOrigin(id, billId: bill.id),
    InvoiceModel(quotationId: final id) when id.isNotEmpty =>
      _databaseService.quotationOrigin(id),
    InvoiceModel(nameSlipId: final id) when id.isNotEmpty =>
      _databaseService.slipOrigin(id),
    _ => null,
  };

  /// Goods of the bill [source] come back, or money for a price that was wrong: see
  /// [CounterSaleService.refund]. Throws why it was not possible.
  Future<InvoiceModel> takeBack({
    required InvoiceModel source,
    required RefundQuote quote,
    required String id,
    required String method,
    required bool keep,
    required Map<int, int> broken,
    required String place,
    required String mainPlace,
    required String reason,
    required String userId,
    required String userName,
    String registerSessionId = '',
    bool updateOrder = false,
    ReturnModel? asked,
    Map<String, ({String id, String name})> goesBack = const {},
  }) => _databaseService.bills.refund(
    source: source,
    quote: quote,
    refundId: id,
    method: method,
    keep: keep,
    broken: broken,
    place: place,
    defaultLocation: mainPlace,
    reason: reason,
    userId: userId,
    userName: userName,
    registerSessionId: registerSessionId,
    updateOrder: updateOrder,
    asked: asked,
    goesBack: goesBack,
  );

  /// What a bill of the counter takes that is kept aside: the goods of [slipId],
  /// and pieces of others, by the line of their slip. Null when it is nothing.
  BillOrigin? counterOrigin({
    String slipId = '',
    Map<String, int> sold = const {},
  }) => slipId.isEmpty && sold.isEmpty
      ? null
      : _databaseService.counterOrigin(slipId: slipId, sold: sold);

  /// An id for a bill that is begun, without a round trip.
  String newBillId() => _databaseService.newId();

  /// Puts [draft] down unfinished. False with [errorMessage] when it could not be:
  /// the bill was made of it on another phone, or somebody went on with it since
  /// it was [seen] here.
  Future<bool> putDown(
    InvoiceModel draft, {
    required bool isNew,
    DateTime? seen,
  }) async {
    _errorMessage = null;
    try {
      if (isNew) await _databaseService.enforceBillLimit();
      await _databaseService.bills.putDown(draft, isNew: isNew, seen: seen);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'This bill could not be put down. Try again.',
      );
      notifyListeners();
      return false;
    }
  }

  Future<String?> _addSupplierBill(
    InvoiceModel bill, {
    required String userId,
    required String userName,
    required String place,
    required bool costsHaveGst,
    required bool mayMoveStock,
    required String prefix,
    required bool orderAlong,
  }) async {
    final id = bill.id;
    try {
      final came = await _databaseService.billGoods.takeIn(
        id,
        paper: bill,
        prefix: prefix,
        status: bill.status,
        userId: userId,
        userName: userName,
        startPlace: place,
        costsHaveGst: costsHaveGst,
        mayMoveStock: mayMoveStock,
      );
      if (came.movedGoods && orderAlong && bill.linkedPurchaseOrderId.isEmpty) {
        final saved = await _databaseService.getInvoiceById(id) ?? bill;
        await _addLinkedOrder(
          'list',
          () => _databaseService.createPurchaseOrderLinkedToInvoice(
            invoiceId: id,
            orderWithoutDocId: _buildAutoPurchaseOrderFromInvoice(
              saved,
              invoiceId: id,
              userId: userId,
              userName: userName,
            ),
          ),
        );
      }
      return id;
    } catch (e) {
      if (e is UserFacingException) rethrow;
      // The answer can get lost after everything was written. Saying "not saved"
      // then makes a second bill, and the goods come in twice.
      final counts = await _databaseService.billGoods.counts(id);
      if (counts ?? false) return id;
      if (counts != null) rethrow;
      _errorMessage =
          'The internet went away while saving. Press again when it is back: it '
          'is saved only once.';
      notifyListeners();
      return null;
    }
  }

  /// Writes the companion order kept for traceability, without letting it undo
  /// the document it accompanies.
  ///
  /// It ran inside the stock step, so a refused or capped order was treated as
  /// failed stock: everything already sold was put back, the invoice was left
  /// as a draft and its number was used up. The money and the goods are what
  /// matter; a missing order is worth a warning.
  Future<void> _addLinkedOrder(
    String kind,
    Future<void> Function() create,
  ) async {
    try {
      await create();
    } catch (error) {
      _saveWarning =
          'The bill is saved, but its $kind was not made. '
          '${friendlyError(error, fallback: 'Write it by hand if you need it.')}';
    }
  }

  /// Every line that moves goods says from where, or to where: when the bill is
  /// cancelled they go back there. Another place may be the first in the list
  /// by then. Goods that came with their order before the bill are where they
  /// were put.
  Future<InvoiceModel> _withPlaces(InvoiceModel bill, String place) async {
    if (!bill.isSales && !bill.isPurchase) return bill;
    final order = bill.isPurchase && bill.linkedPurchaseOrderId.isNotEmpty
        ? await _databaseService.getPurchaseOrderById(
            bill.linkedPurchaseOrderId,
          )
        : null;
    final putAt = {
      if (order != null && !billBringsGoods(order))
        for (final line in order.items)
          if (line.receivedLocation.isNotEmpty)
            line.productId: line.receivedLocation,
    };
    return bill.copyWith(
      items: [
        for (final line in bill.items)
          line.productId.isEmpty
              ? line
              : line.copyWith(
                  location:
                      putAt[line.productId] ?? shelfOr(line.location, place),
                ),
      ],
    );
  }

  Future<bool> updateInvoice(InvoiceModel invoice) async {
    _errorMessage = null;
    try {
      await _databaseService.updateInvoice(invoice);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not save the bill.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteInvoice(String id) async {
    _errorMessage = null;
    try {
      await _databaseService.deleteInvoice(id);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not delete the bill.');
      notifyListeners();
      return false;
    }
  }

  /// Saves the numbers of the GST portal on a bill, and touches nothing else.
  Future<bool> saveGstDetails(InvoiceModel invoice) async {
    _errorMessage = null;
    try {
      await _databaseService.updateInvoiceCompliance(invoice);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not save the bill.');
      notifyListeners();
      return false;
    }
  }

  /// Takes a bill back, with the goods it moved. See [BillGoodsService.cancel].
  ///
  /// False with [goodsGone] set: a supplier's bill whose goods are sold already.
  /// It can still be cancelled with [leaveGoods].
  Future<bool> markAsCancelled(
    String id, {
    String userId = '',
    String userName = '',
    String defaultLocation = '',
    bool leaveGoods = false,
    bool mayMoveStock = true,
    bool mayKeepAside = false,
  }) async {
    _errorMessage = null;
    _saveWarning = null;
    _goodsGone = null;
    try {
      final done = await _databaseService.billGoods.cancel(
        id,
        userId: userId,
        userName: userName,
        startPlace: defaultLocation,
        leaveGoods: leaveGoods,
        mayMoveStock: mayMoveStock,
        mayKeepAside: mayKeepAside,
      );
      if (done.missing.isNotEmpty) {
        _saveWarning =
            '${done.missing.join(', ')} is not in your products any more, so '
            'its stock did not change.';
      }
      return true;
    } catch (e) {
      if (e is GoodsGoneException) _goodsGone = e;
      _errorMessage = friendlyError(e, fallback: 'Could not cancel the bill.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> recordPayment(String invoiceId, PaymentRecord payment) async {
    _errorMessage = null;
    try {
      await _databaseService.recordPaymentOnInvoice(invoiceId, payment);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not save the payment.');
      notifyListeners();
      return false;
    }
  }

  PurchaseOrderModel _buildAutoPurchaseOrderFromInvoice(
    InvoiceModel invoice, {
    required String invoiceId,
    required String userId,
    required String userName,
  }) {
    final now = DateTime.now();
    final items = invoice.items
        .map(
          (i) => POItem(
            productId: i.productId,
            productName: i.productName,
            quantity: i.quantity,
            receivedQuantity: i.quantity,
            unitPrice: i.unitPrice,
          ),
        )
        .toList();
    return PurchaseOrderModel(
      id: '',
      vendorId: invoice.vendorId,
      vendorName: invoice.vendorName,
      status: POStatus.received,
      items: items,
      totalAmount: invoice.grandTotal,
      expectedDate: invoice.invoiceDate,
      receivedDate: now,
      notes: 'Made from bill ${invoice.invoiceNumber}',
      invoiceId: '',
      originInvoiceId: invoiceId,
      createdBy: userId,
      createdByName: userName,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  void dispose() {
    _invoicesSubscription?.cancel();
    super.dispose();
  }
}
