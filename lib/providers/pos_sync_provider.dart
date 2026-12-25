import 'dart:async';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';

import '../models/invoice_model.dart';
import '../services/bill_origin.dart';
import '../services/counter_sale_service.dart';
import '../services/counter_stock_planner.dart';
import '../services/database_service.dart';
import '../services/offline_queue_service.dart';
import '../utils/error_helpers.dart';
import '../utils/json_timestamps.dart';
import '../utils/parse_helpers.dart';

/// A bill made without a connection, waiting on this device.
class WaitingSale {
  const WaitingSale({
    required this.id,
    required this.invoice,
    required this.reference,
    required this.error,
  });

  final String id;

  /// The bill as sold. Its number is the temporary [reference].
  final InvoiceModel invoice;
  final String reference;

  /// Why the last attempt to send it failed. Empty while it only waits.
  final String error;

  bool get needsAttention => error.isNotEmpty;
}

/// What became of a sale at the till.
class PosSaleOutcome {
  const PosSaleOutcome({
    required this.invoice,
    this.isWaiting = false,
    this.alreadySaved = false,
  });

  final InvoiceModel invoice;

  /// Kept on the device; it will be sent when the connection returns.
  final bool isWaiting;
  final bool alreadySaved;
}

/// No answer came, so nobody knows yet if the bill is saved. Pressing again is
/// safe. Until then nothing on the bill may be worked out anew: the money that was
/// given before may be used up by this very bill.
class UnsureSaleException extends CounterSaleException {
  const UnsureSaleException()
    : super(
        'The internet is slow, and it is not sure yet that the bill is saved. '
        'Press again. It is saved only once.',
      );
}

/// Saves counter sales, online or not, and sends the waiting ones.
///
/// Lives above the counter screen so bills keep being sent after the cashier
/// has moved on to another part of the app.
class PosSyncProvider extends ChangeNotifier {
  PosSyncProvider({
    OfflineQueueService? queue,
    CounterSaleService Function(String companyId)? serviceFor,
    this.replyLimit = const Duration(seconds: 12),
  }) : _queue = queue ?? OfflineQueueService(),
       _serviceFor =
           serviceFor ??
           ((companyId) => CounterSaleService(
             companyId: companyId,
             plan: DatabaseService().plan,
           ));

  static const operation = 'counterSale';

  /// How the other kinds of waiting changes are sent, by their operation.
  ///
  /// They wait in the same queue on purpose: money taken without internet for a
  /// bill that was made without internet has to go after that bill.
  final _others = <String, Future<void> Function(QueuedMutation item)>{};

  /// Lets [send] take care of waiting changes of kind [operation]. It throws a
  /// connection error to wait on, or a [UserFacingException] that says what is
  /// wrong.
  void alsoSend(
    String operation,
    Future<void> Function(QueuedMutation item) send,
  ) => _others[operation] = send;

  final OfflineQueueService _queue;
  final CounterSaleService Function(String companyId) _serviceFor;

  /// How long a customer waits on a bad line before the bill is kept on the
  /// device instead. Safe to cut short: if the first attempt does arrive, the
  /// second finds it.
  final Duration replyLimit;

  String _companyId = '';
  String _userId = '';
  String _userName = '';
  bool _mayCreateOrders = false;
  bool _online = true;
  bool _sending = false;
  List<WaitingSale> _waiting = const [];
  Timer? _retry;
  int _attempts = 0;

  List<WaitingSale> get waiting => _waiting;
  bool get isSending => _sending;
  bool get isOnline => _online;
  int get attentionCount => _waiting.where((s) => s.needsAttention).length;

  Future<void> bind({
    required String companyId,
    required String userId,
    required String userName,
    bool mayCreateOrders = false,
  }) async {
    final changed = companyId != _companyId;
    _companyId = companyId;
    _userId = userId;
    _userName = userName;
    _mayCreateOrders = mayCreateOrders;
    if (!changed) return;
    _waiting = const [];
    await _refresh();
    unawaited(sendWaiting());
  }

  void reset() {
    _retry?.cancel();
    _companyId = '';
    _userId = '';
    _userName = '';
    _waiting = const [];
    _attempts = 0;
    notifyListeners();
  }

  void setOnline(bool value) {
    if (value == _online) return;
    _online = value;
    if (value) {
      _attempts = 0;
      unawaited(sendWaiting());
    }
    // Called while the widget tree is being built.
    scheduleMicrotask(_notify);
  }

  bool _disposed = false;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }

  // --- Selling -------------------------------------------------------------

  /// Saves [invoice], or keeps it on this device when the workspace cannot be
  /// reached. Throws only when the sale did not happen at all.
  ///
  /// [stockNow] is the counter's own view of the products on the bill. It is
  /// used to work out what is left after a sale made offline.
  ///
  /// A bill that is made from something, that pays with kept money, or that lies
  /// there unfinished cannot wait on this device: somebody else may do the same
  /// thing meanwhile, and there would be two. It says so, and can be tried again.
  Future<PosSaleOutcome> sell({
    required InvoiceModel invoice,
    required String invoicePrefix,
    required String defaultLocation,
    bool createSalesOrder = false,
    bool allowShortStock = false,
    void Function(Map<String, Map<String, int>> stock)? onStock,
    Map<String, Map<String, dynamic>> stockNow = const {},
    BillOrigin? origin,
    double useKept = 0,
    String keptSlipId = '',
    bool fromDraft = false,
    DateTime? draftSeen,
    String action = 'counter_sale',
  }) async {
    final canWait = origin == null && useKept <= 0 && !fromDraft;
    if (!_online && !canWait) {
      throw const CounterSaleException(
        'This bill needs the internet. It stays here as it is. Press again when '
        'the internet is back.',
      );
    }
    if (_online) {
      try {
        final result = await _serviceFor(_companyId)
            .post(
              invoice: invoice,
              saleId: invoice.id,
              invoicePrefix: invoicePrefix,
              defaultLocation: defaultLocation,
              actingUserId: _userId,
              actingUserName: _userName,
              createSalesOrder: createSalesOrder,
              allowShortStock: allowShortStock,
              origin: origin,
              useKept: useKept,
              keptSlipId: keptSlipId,
              fromDraft: fromDraft,
              draftSeen: draftSeen,
              action: action,
            )
            .timeout(replyLimit);
        onStock?.call(result.stock);
        return PosSaleOutcome(
          invoice: result.invoice,
          alreadySaved: result.alreadySaved,
        );
      } catch (error) {
        if (!isConnectionError(error)) rethrow;
        if (!canWait) {
          throw const UnsureSaleException();
        }
      }
    }

    final reference = temporaryNumber(invoice.id);
    final kept = invoice.copyWith(invoiceNumber: reference);
    await _queue.enqueue(
      QueuedMutation(
        id: invoice.id,
        companyId: _companyId,
        operation: operation,
        payload: {
          'invoice': documentToJson(kept.toMap()),
          'reference': reference,
          'prefix': invoicePrefix,
          'defaultLocation': defaultLocation,
          'createSalesOrder': createSalesOrder,
          'action': action,
        },
        createdAt: invoice.createdAt,
      ),
    );
    await _refresh();
    _scheduleRetry();
    onStock?.call(_stockAfter(invoice, stockNow, defaultLocation));
    return PosSaleOutcome(invoice: kept, isWaiting: true);
  }

  /// Short, and traceable to the bill once it has its real number.
  static String temporaryNumber(String saleId) {
    final plain = saleId.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
    return 'OFF-${plain.length > 6 ? plain.substring(0, 6) : plain}';
  }

  static Map<String, Map<String, int>> _stockAfter(
    InvoiceModel invoice,
    Map<String, Map<String, dynamic>> stockNow,
    String defaultLocation,
  ) => {
    for (final MapEntry(key: id, value: data) in stockNow.entries)
      id: planCounterStock(
        productId: id,
        productName: '',
        productData: data,
        demands: [
          for (final item in invoice.items)
            if (item.productId == id)
              StockDemand(location: item.location, quantity: item.quantity),
        ],
        defaultLocation: defaultLocation,
        allowShort: true,
      ).locationQuantities,
  };

  // --- Sending what waited -------------------------------------------------

  /// Sends every waiting bill, once each. Returns how many went.
  Future<int> sendWaiting() async {
    if (_sending || !_online || _companyId.isEmpty) return 0;
    final companyId = _companyId;
    if ((await _queue.loadForCompany(companyId)).isEmpty) return 0;
    if (_sending) return 0;
    _sending = true;
    _notify();
    var dropped = false;
    try {
      return await _queue.flush(
        (item) async {
          final other = _others[item.operation];
          if (other != null) return other(item);
          if (item.operation != operation) {
            throw StateError('Unknown change: ${item.operation}');
          }
          await _send(item, companyId);
        },
        companyId: companyId,
        stopOn: (error) => dropped = isConnectionError(error),
      );
    } finally {
      _sending = false;
      if (companyId == _companyId) {
        await _refresh();
        if (dropped) {
          _scheduleRetry();
        } else {
          _attempts = 0;
        }
      }
    }
  }

  Future<void> _send(QueuedMutation item, String companyId) async {
    final payload = item.payload;
    final reference = safeString(payload['reference']);
    final sold = _invoiceOf(item);
    final remark = 'Sold offline as $reference.';
    try {
      await _serviceFor(companyId)
          .post(
            invoice: sold.copyWith(
              notes: sold.notes.isEmpty ? remark : '${sold.notes}\n$remark',
            ),
            saleId: item.id,
            invoicePrefix: safeString(payload['prefix']),
            defaultLocation: safeString(payload['defaultLocation'], 'Main'),
            actingUserId: _userId,
            actingUserName: _userName,
            createSalesOrder:
                safeBool(payload['createSalesOrder']) && _mayCreateOrders,
            goodsAlreadyGone: true,
            action: safeString(payload['action'], 'counter_sale'),
          )
          .timeout(replyLimit * 2);
    } catch (error) {
      if (isConnectionError(error)) rethrow;
      throw CounterSaleException(
        friendlyError(error, fallback: 'This bill could not be sent.'),
      );
    }
  }

  static InvoiceModel _invoiceOf(QueuedMutation item) => InvoiceModel.fromMap(
    safeMap(documentFromJson(item.payload['invoice'])),
    item.id,
  );

  Future<void> _refresh() async {
    final companyId = _companyId;
    if (companyId.isEmpty) return;
    final items = await _queue.loadForCompany(companyId);
    if (companyId != _companyId) return;
    _waiting = [
      for (final item in items)
        if (item.operation == operation)
          WaitingSale(
            id: item.id,
            invoice: _invoiceOf(item),
            reference: safeString(item.payload['reference']),
            error: item.lastError,
          ),
    ];
    _notify();
  }

  /// For what was just put in the queue although the device says it is online.
  void tryAgainSoon() => _scheduleRetry();

  /// The device can report a connection that leads nowhere, so a bill that
  /// waited while "online" is tried again without being asked, less and less
  /// often.
  void _scheduleRetry() {
    if (!_online || _disposed) return;
    _retry?.cancel();
    final seconds = (20 * (1 << _attempts.clamp(0, 4))).clamp(20, 300);
    _attempts++;
    _retry = Timer(Duration(seconds: seconds), () => sendWaiting());
  }

  /// Whether [error] means "could not reach the server", as opposed to the
  /// server saying no.
  static bool isConnectionError(Object error) {
    if (error is TimeoutException) return true;
    if (error is UserFacingException) return false;
    if (error is FirebaseException && _notReached.contains(error.code)) {
      return true;
    }
    final text = error.toString().toLowerCase();
    return text.contains('client is offline') ||
        text.contains('failed to fetch') ||
        text.contains('network') ||
        _notReached.contains(_codeIn.firstMatch(text)?[1]);
  }

  static const _notReached = {
    'unavailable',
    'deadline-exceeded',
    'aborted',
    'cancelled',
    'network-request-failed',
  };

  /// In a browser an error from inside a transaction comes back without its type:
  /// "Error: Dart exception: [cloud_firestore/unavailable] Connection failed." Taken
  /// for a refusal, the bill or the goods were kept nowhere.
  static final _codeIn = RegExp(r'\[cloud_firestore/([a-z-]+)\]');
}
