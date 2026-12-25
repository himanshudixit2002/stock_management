import 'dart:async';
import 'package:flutter/material.dart';
import '../models/purchase_order_model.dart';
import '../utils/error_helpers.dart';
import '../utils/supplier_message.dart';
import '../services/buy_list_service.dart';
import '../services/buy_lists.dart';
import '../services/database_service.dart';

/// A list whose chat was opened a moment ago. The app cannot see whether they
/// pressed send there, so it asks once, and shows the slip until it knows.
class AskedNow {
  const AskedNow({
    required this.orderId,
    required this.list,
    required this.before,
    required this.at,
  });

  final String orderId;

  /// The slip as it was sent. The real one is empty by now.
  final BuyList list;

  /// What people had written on it, to have it back when it was not sent.
  final List<POItem> before;
  final DateTime at;
}

class PurchaseOrderProvider extends ChangeNotifier {
  PurchaseOrderProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<PurchaseOrderModel> _orders = [];
  bool _isLoading = false;

  /// In-flight guard for mutations, kept separate from [_isLoading].
  ///
  /// These two used to be the same flag, and the orders snapshot listener sets
  /// [_isLoading] false — so the moment a receipt's own write came back down
  /// the stream, the guard cleared while the call was still awaiting. A second
  /// tap on "Receive" then sailed through and added the stock again, advancing
  /// receivedQuantity twice. SalesOrderProvider already had it right.
  bool _isMutating = false;
  String? _errorMessage;
  StreamSubscription? _ordersSubscription;

  List<PurchaseOrderModel> get orders => _orders;
  bool get isLoading => _isLoading || _isMutating;
  String? get errorMessage => _errorMessage;

  List<PurchaseOrderModel> ordersByStatus(POStatus status) =>
      _orders.where((o) => o.status == status).toList();

  PurchaseOrderModel? getOrderById(String id) {
    for (final o in _orders) {
      if (o.id == id) return o;
    }
    return null;
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _ordersSubscription?.cancel();
    _isLoading = true;
    _ordersSubscription = _databaseService.getPurchaseOrders().listen(
      (orders) {
        _orders = orders;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load your lists to buy.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  void reset() {
    _ordersSubscription?.cancel();
    _ordersSubscription = null;
    _orders = [];
    _askedNow = const {};
    _isLoading = false;
    _isMutating = false;
    _errorMessage = null;
    notifyListeners();
  }

  Future<String?> addOrder(PurchaseOrderModel order) async {
    if (_isMutating) return null;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final id = await _databaseService.addPurchaseOrder(order);
      _isMutating = false;
      notifyListeners();
      return id;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not save the list.');
      _isMutating = false;
      notifyListeners();
      return null;
    }
  }

  Future<bool> updateOrder(PurchaseOrderModel order) async {
    if (_isMutating) return false;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.updatePurchaseOrder(order);
      _isMutating = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not save the list.');
      _isMutating = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteOrder(String id) async {
    if (_isMutating) return false;
    final order = getOrderById(id);
    if (order != null && order.invoiceId.isNotEmpty) {
      _errorMessage =
          'This list has a bill, so you cannot delete it. Call it off '
          'instead.';
      notifyListeners();
      return false;
    }
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.deletePurchaseOrder(id);
      _isMutating = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not delete the list.');
      _isMutating = false;
      notifyListeners();
      return false;
    }
  }

  /// Receives a purchase order. [receivedByItemIndex] carries the per-line
  /// quantities accepted (index into `po.items`); omit it to receive
  /// everything still outstanding.
  Future<bool> receiveOrder({
    required PurchaseOrderModel po,
    required String userId,
    required String userName,
    required String location,
    Map<int, int>? receivedByItemIndex,
  }) async {
    if (_isMutating) return false;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.receivePurchaseOrder(
        po: po,
        userId: userId,
        userName: userName,
        location: location,
        receivedByItemIndex: receivedByItemIndex,
      );
      _isMutating = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not put the goods in.');
      _isMutating = false;
      notifyListeners();
      return false;
    }
  }

  /// Products that the last [cancelOrder] took out of the stock.
  Set<String> get lastMoved => _lastMoved;
  Set<String> _lastMoved = const {};

  /// Calls an order off. What had come of it leaves the stock again.
  Future<bool> cancelOrder({
    required PurchaseOrderModel order,
    required String userId,
    required String userName,
    String defaultLocation = '',
  }) => _change('Could not call off the order.', () async {
    _lastMoved = await _databaseService.supplierOrders.callOff(
      order.id,
      userId: userId,
      userName: userName,
      startPlace: defaultLocation,
    );
  });

  /// What did not come of [order] is not coming any more.
  Future<bool> closeRest(PurchaseOrderModel order) => _change(
    'Could not save this.',
    () => _databaseService.supplierOrders.closeRest(order.id),
  );

  // --- The lists for suppliers ---------------------------------------------

  /// Lists that were sent a moment ago, by supplier, until somebody says so.
  Map<String, AskedNow> get askedNow => _askedNow;
  Map<String, AskedNow> _askedNow = const {};

  /// The last note that is being written. Each waits for the one before, so
  /// that the last number typed is the one that stays.
  Future<void> _lastNote = Future.value();

  /// Writes [notes] on the open list of a supplier.
  Future<bool> writeOnList({
    required String supplierId,
    required String supplierName,
    required List<BuyNote> notes,
    required List<PurchaseOrderModel> papers,
    required DateTime expected,
    required String userId,
    required String userName,
  }) {
    final written = _lastNote.then((_) async {
      try {
        await _databaseService.buyLists.write(
          supplierId: supplierId,
          supplierName: supplierName,
          notes: notes,
          papers: [for (final paper in papers) paper.id],
          expected: expected,
          userId: userId,
          userName: userName,
        );
        return true;
      } catch (e) {
        _errorMessage = friendlyError(
          e,
          fallback: 'Could not write this down.',
        );
        notifyListeners();
        return false;
      }
    });
    _lastNote = written;
    return written;
  }

  /// Writes down that a supplier was asked for everything on [list]. It shows as
  /// asked at once, and as open again when it could not be saved.
  Future<bool> sendList(
    BuyList list, {
    required List<PurchaseOrderModel> papers,
    required ListLanguage? language,
    required DateTime expected,
    required String userId,
    required String userName,
    String note = '',
  }) async {
    final supplier = list.supplierId;
    if (_askedNow.containsKey(supplier) || list.lines.isEmpty) return false;
    final own = papers.where((p) => p.vendorId == supplier).firstOrNull;
    final asked = AskedNow(
      orderId: own?.id ?? _databaseService.buyLists.newId(),
      list: list,
      before: own?.items ?? const [],
      at: DateTime.now(),
    );
    _errorMessage = null;
    _askedNow = {..._askedNow, supplier: asked};
    notifyListeners();
    await _lastNote;
    try {
      await _databaseService.buyLists.send(
        orderId: asked.orderId,
        supplierId: supplier,
        supplierName: list.supplierName,
        lines: [
          for (final line in list.lines)
            POItem(
              productId: line.product.id,
              productName: line.product.name,
              quantity: line.quantity,
              unitPrice: line.priceFrom(supplier),
            ),
        ],
        papers: [for (final paper in papers) paper.id],
        at: asked.at,
        expected: expected,
        language: language,
        note: note,
        userId: userId,
        userName: userName,
      );
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not write this down.');
      reallySent(supplier);
      return false;
    }
  }

  /// [order] was not sent after all: everything on it goes back on the open list.
  Future<bool> backToOpen(PurchaseOrderModel order) => _change(
    'Could not take this back.',
    () => _databaseService.buyLists.notSent(order.id, lines: order.items),
  );

  /// Writes down what a supplier wrote back. The order as it was before comes
  /// back, for [takeAnswerBack], or null with [errorMessage].
  Future<PurchaseOrderModel?> writeAnswer(
    PurchaseOrderModel order,
    List<ToldLine> lines, {
    DateTime? expected,
  }) async {
    PurchaseOrderModel? before;
    await _change('Could not write this down.', () async {
      before = await orSaySlow(
        _databaseService.buyLists.answer(
          order.id,
          lines: lines,
          expected: expected,
        ),
      );
    });
    return before;
  }

  Future<bool> takeAnswerBack(PurchaseOrderModel before) => _change(
    'Could not take this back.',
    () => _databaseService.buyLists.takeAnswerBack(before),
  );

  /// "Yes, I sent it." The slip can go.
  void reallySent(String supplierId) {
    _askedNow = {..._askedNow}..remove(supplierId);
    notifyListeners();
  }

  /// "No, not yet." The list is open again, as it was.
  Future<bool> notSent(String supplierId) async {
    final asked = _askedNow[supplierId];
    if (asked == null) return false;
    try {
      await _databaseService.buyLists.notSent(
        asked.orderId,
        lines: asked.before,
      );
      reallySent(supplierId);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not take this back.');
      notifyListeners();
      return false;
    }
  }

  /// One change at a time. A second tap while the first is being saved does
  /// nothing.
  Future<bool> _change(String fallback, Future<void> Function() work) async {
    if (_isMutating) return false;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await work();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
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
    _ordersSubscription?.cancel();
    super.dispose();
  }
}
