import 'dart:async';
import 'package:flutter/material.dart';
import '../models/return_model.dart';
import '../utils/credit_note_builder.dart';
import '../utils/error_helpers.dart';
import '../utils/order_return_sync.dart';
import '../services/database_service.dart';
import '../services/give_back_service.dart';
import '../services/unit_conversion_service.dart' show UnitConversionException;

class ReturnProvider extends ChangeNotifier {
  ReturnProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<ReturnModel> _returns = [];
  bool _isLoading = false;

  /// In-flight guard for mutations, kept separate from [_isLoading].
  ///
  /// The two were the same flag, and the returns snapshot listener sets
  /// [_isLoading] false — so a mutation's own write coming back down the stream
  /// released the guard while the call was still running.
  bool _isMutating = false;
  String? _errorMessage;
  StreamSubscription? _returnsSubscription;

  List<ReturnModel> get returns => _returns;
  bool get isLoading => _isLoading || _isMutating;
  String? get errorMessage => _errorMessage;

  List<ReturnModel> returnsByType(ReturnType type) =>
      _returns.where((r) => r.type == type).toList();

  List<ReturnModel> returnsByStatus(ReturnStatus status) =>
      _returns.where((r) => r.status == status).toList();

  ReturnModel? getReturnById(String id) {
    for (final r in _returns) {
      if (r.id == id) return r;
    }
    return null;
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _returnsSubscription?.cancel();
    _isLoading = true;
    _returnsSubscription = _databaseService.getReturns().listen(
      (returns) {
        _returns = returns;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load returns.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  void reset() {
    _returnsSubscription?.cancel();
    _returnsSubscription = null;
    _returns = [];
    _isLoading = false;
    _isMutating = false;
    _errorMessage = null;
    notifyListeners();
  }

  Future<String?> addReturn(ReturnModel returnModel) async {
    if (_isMutating) return null;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _refuseIfConvertedSinceOrder(returnModel);
      final id = await _databaseService.addReturn(returnModel);
      _isMutating = false;
      notifyListeners();
      return id;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not create return.');
      _isMutating = false;
      notifyListeners();
      return null;
    }
  }

  /// A return against an order checks its quantities against that order's
  /// lines and refunds by their unit price, both in the units the products had
  /// when it was raised. If a product has been converted since, both would be
  /// read in the wrong unit, so the return has to be handled by hand.
  Future<void> _refuseIfConvertedSinceOrder(ReturnModel returnModel) async {
    if (returnModel.relatedOrderId.isEmpty) return;
    final DateTime? orderDate = returnModel.type == ReturnType.customerReturn
        ? (await _databaseService.getSalesOrderById(
            returnModel.relatedOrderId,
          ))?.createdAt
        : (await _databaseService.getPurchaseOrderById(
            returnModel.relatedOrderId,
          ))?.createdAt;
    if (orderDate == null) return;
    final converted = await _databaseService.productsConvertedSince(
      returnModel.items.map((i) => i.productId),
      orderDate,
    );
    if (converted.isNotEmpty) {
      throw UnitConversionException.convertedSince(converted);
    }
  }

  Future<bool> updateReturn(ReturnModel returnModel) async {
    if (_isMutating) return false;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.updateReturn(returnModel);
      _isMutating = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not update return.');
      _isMutating = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> processReturn({
    required ReturnModel returnModel,
    required String userId,
    required String userName,
    required String location,
    required DatabaseService db,
  }) async {
    if (_isMutating) return false;
    // Taken *before* the first await. It used to be set after the status read
    // below, which left a window where two overlapping calls both saw
    // `approved` and both moved stock.
    _isMutating = true;
    // finally, not a clear at each exit: every early return below would
    // otherwise leave the guard set and lock out all later mutations.
    try {
      return await _processReturnGuarded(
        returnModel: returnModel,
        userId: userId,
        userName: userName,
        location: location,
        db: db,
      );
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  Future<bool> _processReturnGuarded({
    required ReturnModel returnModel,
    required String userId,
    required String userName,
    required String location,
    required DatabaseService db,
  }) async {
    // Guard against double-processing: re-running would add/remove stock a
    // second time and double-count. Only an unprocessed return adjusts stock.
    final latestSnap = await _databaseService.getReturnById(returnModel.id);
    if (latestSnap == null) {
      _errorMessage = 'Return not found.';
      return false;
    }
    if (latestSnap.status == ReturnStatus.processed) {
      _errorMessage = 'This return is already done.';
      return false;
    }
    // Only an approved return may move stock. Previously anything that was not
    // already processed went through — including a *rejected* return, which
    // would happily push refused goods back into sellable stock.
    if (latestSnap.status != ReturnStatus.approved) {
      _errorMessage = latestSnap.status == ReturnStatus.rejected
          ? 'This return was rejected, so you cannot do it.'
          : 'Approve this return first.';
      return false;
    }
    final actualReturn = latestSnap;
    _errorMessage = null;
    notifyListeners();
    try {
      // Each line is recorded on the return as soon as its stock has moved,
      // so a failure part-way leaves the return saying exactly which lines
      // are done, and a retry skips them. The whole loop used to run before
      // anything was saved, so retrying after a failure on line 3 put lines 1
      // and 2 back into stock a second time.
      var working = actualReturn;
      for (var i = 0; i < working.items.length; i++) {
        final item = working.items[i];
        if (item.quantity <= 0 || working.stockAppliedLines.contains(i)) {
          continue;
        }
        if (returnModel.type == ReturnType.customerReturn) {
          final ref = 'Return #${returnModel.id.substring(0, 6)}';
          // Goods always come back onto the books first, so the ledger shows
          // what was physically received...
          await db.addStock(
            productId: item.productId,
            productName: item.productName,
            quantity: item.quantity,
            location: location,
            userId: userId,
            userName: userName,
            reason: ref,
            unitCostAtSale: await _sourceCostForReturn(db, actualReturn, item),
          );
          // ...then unsellable goods are written straight off again, rather
          // than silently rejoining sellable stock. An unset condition keeps
          // the previous behaviour, so existing returns are unaffected.
          if (item.isUnsellable) {
            await db.recordDamage(
              productId: item.productId,
              productName: item.productName,
              quantity: item.quantity,
              location: location,
              userId: userId,
              userName: userName,
              reason: '$ref — returned ${item.condition.trim().toLowerCase()}',
            );
          }
        } else {
          await db.removeStock(
            productId: item.productId,
            productName: item.productName,
            quantity: item.quantity,
            location: location,
            userId: userId,
            userName: userName,
            reason: 'Supplier Return #${returnModel.id.substring(0, 6)}',
          );
        }
        working = working.copyWith(
          stockAppliedLines: [...working.stockAppliedLines, i],
          updatedAt: DateTime.now(),
        );
        await _databaseService.updateReturn(working);
      }

      final now = DateTime.now();
      var refund = 0.0;
      var supplierBill = '';
      if (actualReturn.relatedOrderId.isNotEmpty) {
        if (returnModel.type == ReturnType.customerReturn) {
          final so = await db.getSalesOrderById(actualReturn.relatedOrderId);
          if (so != null) {
            final synced = applyCustomerReturnToSalesOrder(
              so,
              actualReturn.items,
              now,
            );
            await _databaseService.updateSalesOrder(synced);

            // The money leg. Restoring stock without it left the customer
            // owing the full amount for goods they had sent back — and
            // refundAmount, which the detail screen displays, was never
            // assigned anywhere in the app.
            refund = await _issueRefundCreditNote(
              db: db,
              invoiceId: so.invoiceId,
              returnModel: actualReturn,
              userId: userId,
              userName: userName,
              now: now,
            );
          }
        } else {
          final po = await db.getPurchaseOrderById(actualReturn.relatedOrderId);
          if (po != null) {
            final synced = applyVendorReturnToPurchaseOrder(
              po,
              actualReturn.items,
              now,
            );
            await _databaseService.updatePurchaseOrder(synced);
            supplierBill = po.invoiceId;
          }
        }
      }
      // Goods that went back are not to be paid for. A shop seldom knows which
      // order they came with, so the last bill that has them will do.
      if (returnModel.type == ReturnType.vendorReturn) {
        if (supplierBill.isEmpty) {
          final bill = await db.lastBillFrom(actualReturn.vendorId, [
            for (final item in actualReturn.items) item.productId,
          ]);
          supplierBill = bill?.id ?? '';
        }
        refund = await _issueRefundCreditNote(
          db: db,
          invoiceId: supplierBill,
          returnModel: actualReturn,
          userId: userId,
          userName: userName,
          now: now,
        );
      }

      final updated = working.copyWith(
        status: ReturnStatus.processed,
        refundAmount: refund,
        updatedAt: now,
      );
      await _databaseService.updateReturn(updated);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not finish the return.',
      );
      return false;
    }
  }

  /// Credits the source invoice for what came back, returning the amount.
  ///
  /// Prices the returned lines from the invoice itself, so the customer is
  /// credited what they were actually charged — with its tax and its line and
  /// bill discounts — rather than today's list price.
  ///
  /// Deliberately routed through `issueCreditNote`: it validates inside a
  /// transaction that the credit does
  /// not exceed `grandTotal - amountPaid - creditedAmount`, and it updates the
  /// invoice's balance and status. Duplicating that here would have been a
  /// second, unvalidated way to move money.
  ///
  /// Best-effort: the goods are already back on the shelf by this point, so a
  /// billing failure must not roll that back or block the return. It surfaces
  /// as a warning instead, and the credit can be raised by hand.
  Future<double> _issueRefundCreditNote({
    required DatabaseService db,
    required String invoiceId,
    required ReturnModel returnModel,
    required String userId,
    required String userName,
    required DateTime now,
  }) async {
    if (invoiceId.isEmpty) return 0;
    try {
      final invoice = await db.getInvoiceById(invoiceId);
      if (invoice == null || invoice.isCancelled || invoice.isDraft) return 0;

      final quantities = <String, int>{};
      for (final item in returnModel.items) {
        if (item.quantity <= 0) continue;
        quantities[item.productId] =
            (quantities[item.productId] ?? 0) + item.quantity;
      }
      final returned = billedLinesFor(invoice, quantities);
      var amount = billedFor(invoice, returned);
      if (amount <= 0) return 0;

      // Never credit more than is still outstanding on the invoice.
      final creditable =
          invoice.grandTotal - invoice.amountPaid - invoice.creditedAmount;
      if (creditable <= 0.01) {
        if (invoice.isPurchase) {
          _errorMessage =
              'The goods are out of your stock. Their bill is paid already, so '
              'ask for the money or take it off the next bill.';
        }
        return 0;
      }
      if (amount > creditable) {
        amount = (creditable * 100).roundToDouble() / 100;
      }

      await db.issueCreditNote(
        sourceInvoiceId: invoice.id,
        creditNote: buildCreditNote(
          source: invoice,
          amount: amount,
          returned: returned,
          number: '',
          reason: 'Return #${returnModel.id.substring(0, 6)}',
          userId: userId,
          userName: userName,
          now: now,
        ),
      );
      return amount;
    } catch (e) {
      _errorMessage =
          'The stock is right, but the money was not taken off the bill: '
          '${friendlyError(e, fallback: 'something went wrong.')} Do it by hand '
          'on the bill.';
      return 0;
    }
  }

  /// Original sale cost for a returned product, from the linked sales order
  /// or its invoice. Null when the source never recorded cost-at-sale.
  Future<double?> _sourceCostForReturn(
    DatabaseService db,
    ReturnModel returnModel,
    ReturnItem item,
  ) async {
    if (returnModel.relatedOrderId.isEmpty) return null;
    final so = await db.getSalesOrderById(returnModel.relatedOrderId);
    if (so != null) {
      for (final line in so.items) {
        if (line.productId == item.productId) return line.unitCostAtSale;
      }
      if (so.invoiceId.isNotEmpty) {
        final invoice = await db.getInvoiceById(so.invoiceId);
        if (invoice != null) {
          for (final line in invoice.items) {
            if (line.productId == item.productId) return line.unitCostAtSale;
          }
        }
      }
    }
    return null;
  }

  // --- What waits for a supplier's van -------------------------------------

  /// The piles with something on them, the oldest thing first.
  List<ReturnModel> get piles => [
    for (final r in _returns)
      if (r.isPile && r.takenAt == null && r.items.isNotEmpty && _isOpen(r)) r,
  ];

  static bool _isOpen(ReturnModel r) =>
      r.status == ReturnStatus.pending || r.status == ReturnStatus.approved;

  /// What waits for [supplierId]. Empty when there is nothing.
  List<ReturnItem> pileOf(String supplierId) =>
      piles.where((p) => p.vendorId == supplierId).firstOrNull?.items ??
      const [];

  /// Goods that suppliers took and for which nobody has written yet what they
  /// gave, the oldest first.
  List<ReturnModel> notSettled({String supplierId = ''}) => [
    for (final r in _returns)
      if (r.isPile &&
          r.takenAt != null &&
          r.status == ReturnStatus.approved &&
          (supplierId.isEmpty || r.vendorId == supplierId))
        r,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  /// What [supplierId] took before, newest first, and what was given back in the
  /// way of before.
  List<ReturnModel> wentBackTo(String supplierId) => [
    for (final r in _returns)
      if (r.type == ReturnType.vendorReturn &&
          r.vendorId == supplierId &&
          r.status == ReturnStatus.processed &&
          r.items.isNotEmpty)
        r,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  GiveBackService get _giveBacks => _databaseService.giveBacks;

  /// Ids are made before the first press, so that a second one is the same.
  String newVisitId() => _giveBacks.newId();
  String newLineId() => _giveBacks.newLineId();

  /// Stock as it is after the last of these, by product and place, to show it at
  /// once.
  StockNow get stockAfter => _stockAfter;
  StockNow _stockAfter = const {};

  /// Takes [things] off their shelves and lays them on the pile of a supplier.
  Future<bool> layDown({
    required String supplierId,
    required String supplierName,
    required List<ToGiveBack> things,
    required String startPlace,
    required String userId,
    required String userName,
  }) => _move(
    () => _giveBacks.layDown(
      supplierId: supplierId,
      supplierName: supplierName,
      things: things,
      startPlace: startPlace,
      userId: userId,
      userName: userName,
    ),
  );

  /// It does not go back to them after all: on the shelf again, or thrown away.
  Future<bool> takeOff({
    required String supplierId,
    required String supplierName,
    required String lineId,
    required int pieces,
    required String startPlace,
    required String userId,
    required String userName,
    bool throwAway = false,
  }) => _move(
    () => _giveBacks.takeOff(
      supplierId: supplierId,
      supplierName: supplierName,
      lineId: lineId,
      pieces: pieces,
      startPlace: startPlace,
      userId: userId,
      userName: userName,
      throwAway: throwAway,
    ),
  );

  Future<bool> theyTook(
    TheyTook what, {
    required String startPlace,
    required String userId,
    required String userName,
  }) => _move(
    () => _giveBacks.theyTook(
      what,
      startPlace: startPlace,
      userId: userId,
      userName: userName,
    ),
  );

  /// What they gave for goods they had taken before.
  Future<bool> settle(
    String visitId,
    TheyTook what, {
    required String startPlace,
    required String userId,
    required String userName,
  }) => _move(
    () => _giveBacks.settle(
      visitId,
      what,
      startPlace: startPlace,
      userId: userId,
      userName: userName,
    ),
  );

  /// They did not take it: all of a visit lies on the pile again.
  Future<bool> undoVisit(
    String visitId, {
    required String userId,
    required String userName,
  }) =>
      _move(() => _giveBacks.undo(visitId, userId: userId, userName: userName));

  /// One at a time. A second tap while the first is being saved does nothing.
  Future<bool> _move(Future<StockNow> Function() work) async {
    if (_isMutating) return false;
    _isMutating = true;
    _errorMessage = null;
    _stockAfter = const {};
    notifyListeners();
    try {
      _stockAfter = await orSaySlow(work());
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not write this down.');
      return false;
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _returnsSubscription?.cancel();
    super.dispose();
  }
}
