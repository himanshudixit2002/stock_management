import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../services/khata_service.dart';
import '../services/offline_queue_service.dart';
import '../utils/error_helpers.dart';
import '../utils/khata.dart';
import 'pos_sync_provider.dart';

/// Money that was taken without internet and is still on this device.
class WaitingMoney {
  const WaitingMoney(this.ask, this.error);

  final TakeMoney ask;

  /// Why the last try to send it failed. Empty while it only waits.
  final String error;
}

/// The money of one person as this device knows it, with what still waits to be
/// sent already counted.
class KhataView {
  const KhataView({
    required this.papers,
    required this.khata,
    required this.receipts,
    this.waiting = const {},
  });

  /// Their bills, and the notes for goods that went back.
  final List<InvoiceModel> papers;
  final KhataModel? khata;
  final List<ReceiptModel> receipts;

  /// Ids of slips that are not sent yet.
  final Set<String> waiting;

  List<InvoiceModel> get bills => [
    for (final p in papers)
      if (p.isSales || p.isPurchase) p,
  ];

  List<InvoiceModel> get open => [
    for (final p in papers)
      if (p.outstanding > 0) p,
  ];

  double get owed => owes(bills: bills, khata: khata);

  /// Slips that did nothing but put kept money on bills.
  Iterable<ReceiptModel> get used =>
      receipts.where((r) => r.stands && r.kind == ReceiptKind.used);

  List<KhataLine> get lines =>
      khataLines(papers: papers, receipts: receipts, khata: khata);
}

/// What became of one "Take money".
class TakenMoney {
  const TakenMoney(this.receipt, {this.isWaiting = false});

  final ReceiptModel receipt;

  /// Kept on the device. It is sent when the internet is back.
  final bool isWaiting;
}

/// The khatas and the money slips of the shop.
class KhataProvider extends ChangeNotifier {
  KhataProvider({
    OfflineQueueService? queue,
    KhataService Function(String companyId)? serviceFor,
    this.replyLimit = const Duration(seconds: 12),
  }) : _queue = queue ?? OfflineQueueService(),
       _serviceFor =
           serviceFor ?? ((companyId) => KhataService(companyId: companyId));

  static const operation = 'takeMoney';

  final OfflineQueueService _queue;
  final KhataService Function(String companyId) _serviceFor;

  /// How long somebody waits on a bad line before the money is kept on the device
  /// instead. Safe to cut short: a slip that did arrive is found by its id.
  final Duration replyLimit;

  KhataService? _service;
  String _companyId = '';
  KhataActor _actor = const KhataActor(userId: '', userName: '');
  PosSyncProvider? _sync;
  StreamSubscription<List<KhataModel>>? _khataSub;
  StreamSubscription<List<ReceiptModel>>? _receiptSub;

  Map<String, KhataModel> _khatas = const {};
  List<ReceiptModel> _receipts = const [];
  Map<String, List<ReceiptModel>> _byParty = const {};
  List<WaitingMoney> _waiting = const [];

  bool _khatasCame = false;
  bool _receiptsCame = false;

  /// Whether every khata and every slip has come. Before that, a page shows what
  /// there is, but nobody may say that something is missing.
  bool get hasLoaded => _khatasCame && _receiptsCame;

  /// Whether the khatas have come. For whoever may not see bills they never do.
  bool get knowsKhatas => _khatasCame;

  Iterable<KhataModel> get khatas => _khatas.values;

  /// Every slip, newest first.
  List<ReceiptModel> get receipts => _receipts;
  List<WaitingMoney> get waiting => _waiting;
  KhataActor get actor => _actor;
  bool get isOnline => _sync?.isOnline ?? true;

  KhataModel? khataOf(String partyId) => _khatas[partyId];
  List<ReceiptModel> receiptsOf(String partyId) =>
      _byParty[partyId] ?? const [];
  ReceiptModel? receiptById(String id) {
    for (final r in _receipts) {
      if (r.id == id) return r;
    }
    return null;
  }

  // --- Life -------------------------------------------------------------------

  void initialize({
    required String companyId,
    required String userId,
    required String userName,
  }) {
    _companyId = companyId;
    _actor = KhataActor(userId: userId, userName: userName);
    final service = _service = _serviceFor(companyId);
    _khataSub?.cancel();
    _receiptSub?.cancel();
    // Whoever may not see bills is refused both, and has nothing to show for
    // them. That is no error to tell anybody.
    _khatasCame = _receiptsCame = false;
    _khataSub = service.watchKhatas().listen((all) {
      _khatasCame = true;
      _khatas = {for (final k in all) k.partyId: k};
      _changed();
    }, onError: (_) {});
    _receiptSub = service.watchReceipts().listen((all) {
      _receiptsCame = true;
      _receipts = all;
      final byParty = <String, List<ReceiptModel>>{};
      for (final r in all) {
        (byParty[r.partyId] ??= []).add(r);
      }
      _byParty = byParty;
      _changed();
    }, onError: (_) {});
    unawaited(_refreshWaiting());
  }

  /// Shares the queue of [sync], which knows whether there is a connection.
  void attach(PosSyncProvider sync) {
    if (identical(sync, _sync)) return;
    _sync?.removeListener(_syncMoved);
    _sync = sync
      ..alsoSend(operation, _send)
      ..addListener(_syncMoved);
  }

  void _syncMoved() => unawaited(_refreshWaiting());

  void reset() {
    _khataSub?.cancel();
    _receiptSub?.cancel();
    _khataSub = null;
    _receiptSub = null;
    _service = null;
    _companyId = '';
    _khatasCame = _receiptsCame = false;
    _khatas = const {};
    _receipts = const [];
    _byParty = const {};
    _waiting = const [];
    _changed();
  }

  var _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _sync?.removeListener(_syncMoved);
    _khataSub?.cancel();
    _receiptSub?.cancel();
    super.dispose();
  }

  var _version = 0;
  void _changed() {
    if (_disposed) return;
    _version++;
    notifyListeners();
  }

  // --- Looking -----------------------------------------------------------------

  /// The khata of one person. [invoices] are all bills of the shop, with those
  /// that wait on this device.
  KhataView viewOf(
    String partyId, {
    required Iterable<InvoiceModel> invoices,
    KhataSide side = KhataSide.customer,
  }) {
    final customer = side == KhataSide.customer;
    var papers = [
      for (final i in invoices)
        if ((customer ? i.isSales || i.isCreditNote : i.isVendorSide) &&
            OweBook.keyOf(i) == partyId)
          i,
    ];
    var khata = _khatas[partyId];
    final receipts = [...receiptsOf(partyId)];
    final waits = <String>{};
    for (final w in _waiting) {
      final ask = w.ask;
      if (_keyOf(ask.party) != partyId || ask.party.side != side) continue;
      // It arrived a moment ago, and the queue has not been read again yet.
      if (receipts.any((r) => r.id == ask.receiptId)) continue;
      final plan = _planOf(ask, papers, khata);
      final after = {for (final (bill, _) in plan.bills) bill.id: bill};
      papers = [for (final p in papers) after[p.id] ?? p];
      if (khata != null || plan.kept > 0) {
        khata =
            (khata ??
                    KhataModel(
                      partyId: partyId,
                      side: side,
                      partyName: ask.party.name,
                    ))
                .withMoney(
                  oldLeft: fromPaise(plan.oldLeft),
                  kept: fromPaise(plan.kept),
                  keptFor: plan.keptFor,
                );
      }
      receipts.add(plan.receipt);
      waits.add(ask.receiptId);
    }
    return KhataView(
      papers: papers,
      khata: khata,
      receipts: receipts,
      waiting: waits,
    );
  }

  /// What their bills are found by: a name typed on a bill has no record.
  static String _keyOf(KhataParty party) =>
      party.id.isEmpty ? party.name.trim() : party.id;

  static TakePlan _planOf(
    TakeMoney ask,
    Iterable<InvoiceModel> papers,
    KhataModel? khata,
  ) => planTake(
    draft: ask.draft(),
    bills: [
      for (final p in papers)
        // Many people are called "Walk-in". Without a record of their own the
        // money is for the bills they named.
        if (p.outstanding > 0 &&
            (ask.party.id.isNotEmpty || ask.openBillIds.contains(p.id)))
          p,
    ],
    khata: khata,
    letGo: ask.letGo,
    first: ask.first,
  );

  (List<InvoiceModel>, int, int)? _bookOf;
  final _books = <KhataSide, OweBook>{};

  /// How everybody stands. Worked out once for the same bills, however many pages
  /// ask.
  OweBook book(
    List<InvoiceModel> invoices, {
    KhataSide side = KhataSide.customer,
  }) {
    final today = DateTime.now().day;
    final known = _bookOf;
    if (known == null ||
        !identical(known.$1, invoices) ||
        known.$2 != _version ||
        known.$3 != today) {
      _bookOf = (invoices, _version, today);
      _books.clear();
    }
    return _books[side] ??= _makeBook(invoices, side);
  }

  OweBook _makeBook(List<InvoiceModel> invoices, KhataSide side) {
    final waits = {
      for (final w in _waiting)
        if (w.ask.party.side == side) _keyOf(w.ask.party),
    };
    if (waits.isEmpty) {
      return OweBook.of(bills: invoices, khatas: khatas, side: side);
    }
    final views = [
      for (final id in waits) viewOf(id, invoices: invoices, side: side),
    ];
    return OweBook.of(
      bills: [
        for (final i in invoices)
          if (!waits.contains(OweBook.keyOf(i))) i,
        for (final view in views) ...view.bills,
      ],
      khatas: [
        for (final k in khatas)
          if (!waits.contains(k.partyId)) k,
        for (final view in views) ?view.khata,
      ],
      side: side,
    );
  }

  /// The money that lies here for name slip [slipId]. While the khatas have not
  /// come the shop itself is asked: goods went back on the shelf, and nobody was
  /// asked about the money.
  Future<double> depositFor(String partyId, String slipId) async {
    if (partyId.isEmpty) return 0;
    var khata = _khatas[partyId];
    if (!_khatasCame) {
      try {
        khata = await _need()
            .khataOf(partyId)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // They may not see it, or there is no line. Kept aside asks later what
        // becomes of money whose goods are gone.
      }
    }
    return khata?.keptFor[slipId] ?? 0;
  }

  // --- Doing ---------------------------------------------------------------------

  /// An id for the next slip. Made when a sheet opens, so that a second press is
  /// the same slip.
  String newId() => _service?.newId() ?? _serviceFor(_companyId).newId();

  /// Takes money, or keeps it on this device when the shop cannot be reached.
  /// Throws a [KhataException] when it did not happen at all.
  ///
  /// [invoices] are all bills of the shop: without internet the slip is worked out
  /// from them.
  Future<TakenMoney> take(
    TakeMoney ask, {
    required Iterable<InvoiceModel> invoices,
  }) async {
    if (isOnline) {
      try {
        final receipt = await _need()
            .takeMoney(ask, actor: _actor)
            .timeout(replyLimit);
        return TakenMoney(receipt);
      } catch (error) {
        if (!PosSyncProvider.isConnectionError(error)) {
          throw _said(error, 'The money could not be saved.');
        }
      }
    }
    final view = viewOf(
      _keyOf(ask.party),
      invoices: invoices,
      side: ask.party.side,
    );
    final receipt = _planOf(ask, view.papers, view.khata).receipt;
    await _queue.enqueue(
      QueuedMutation(
        id: ask.receiptId,
        companyId: _companyId,
        operation: operation,
        payload: ask.toMap(),
        createdAt: ask.at,
      ),
    );
    await _refreshWaiting();
    if (isOnline) _sync?.tryAgainSoon();
    return TakenMoney(receipt, isWaiting: true);
  }

  Future<void> _send(QueuedMutation item) async {
    try {
      await _serviceFor(item.companyId)
          .takeMoney(TakeMoney.fromMap(item.payload), actor: _actor)
          .timeout(replyLimit * 2);
    } catch (error) {
      if (PosSyncProvider.isConnectionError(error)) rethrow;
      throw _said(error, 'This money could not be sent.');
    }
  }

  Future<void> _refreshWaiting() async {
    final companyId = _companyId;
    if (companyId.isEmpty) return;
    final items = await _queue.loadForCompany(companyId);
    if (companyId != _companyId) return;
    final waiting = [
      for (final item in items)
        if (item.operation == operation)
          WaitingMoney(TakeMoney.fromMap(item.payload), item.lastError),
    ];
    if (waiting.isEmpty && _waiting.isEmpty) return;
    _waiting = waiting;
    _changed();
  }

  /// Throws away money that waits and cannot be sent. Whoever does this has read
  /// why.
  Future<void> forget(String receiptId) async {
    await _queue.remove(receiptId);
    await _refreshWaiting();
  }

  /// The rest needs the internet, and says so. Each returns what went wrong, or
  /// null when it is done.
  ///
  /// [view] is the khata it stands in: what was kept of it may have paid later
  /// bills, and those open again too.
  Future<String?> takeBack(
    ReceiptModel receipt, {
    required KhataView view,
    bool bounced = false,
    String why = '',
  }) => _online(
    (service) => service.takeBack(
      receiptId: receipt.id,
      bounced: bounced,
      why: why,
      laterBillIds: [
        for (final bill in view.bills.reversed)
          if (bill.payments.any((p) => p.method == MoneyWay.advance)) bill.id,
      ],
      usedIds: [for (final slip in view.used) slip.id],
      actor: _actor,
    ),
    fallback: 'This could not be taken back.',
  );

  Future<String?> setOldBalance(
    KhataParty party,
    double amount, {
    DateTime? day,
    String note = '',
  }) => _online(
    (service) => service.setOldBalance(
      party: party,
      amount: amount,
      day: day,
      note: note,
      actor: _actor,
    ),
    fallback: 'The old balance could not be saved.',
  );

  Future<String?> giveBackKept(
    KhataParty party, {
    required String receiptId,
    required double amount,
    required String method,
    String keepFor = '',
    String registerSessionId = '',
  }) => _online(
    (service) => service.giveBackKept(
      receiptId: receiptId,
      party: party,
      amount: amount,
      method: method,
      keepFor: keepFor,
      registerSessionId: registerSessionId,
      actor: _actor,
    ),
    fallback: 'The money could not be written down as given back.',
  );

  /// They did not take the goods of slip [keepFor], and leave the money here.
  Future<String?> keepForNextBill(
    KhataParty party, {
    required String keepFor,
  }) => _online(
    (service) =>
        service.keepForNextBill(party: party, keepFor: keepFor, actor: _actor),
    fallback: 'This could not be saved.',
  );

  Future<String?> useKept(TakeMoney ask) => _online(
    (service) => service.useKept(ask, actor: _actor),
    fallback: 'The kept money could not be used.',
  );

  /// Notes that somebody was asked, or what they promised. Works without internet.
  void remember(
    KhataParty party, {
    DateTime? askedAt,
    bool forgetAsked = false,
    DateTime? promisedOn,
    bool forgetPromise = false,
    String? language,
  }) {
    if (party.id.isEmpty) return;
    unawaited(
      _need()
          .remember(
            party: party,
            actor: _actor,
            askedAt: askedAt,
            forgetAsked: forgetAsked,
            promisedOn: promisedOn,
            forgetPromise: forgetPromise,
            language: language,
          )
          .catchError((Object _) {}),
    );
  }

  Future<String?> match(KhataParty party, double amount) => _online(
    (service) => service.match(party: party, amount: amount, actor: _actor),
    fallback: 'This could not be saved.',
  );

  /// Takes a match back. [before] is the khata as it was before it.
  Future<String?> unmatch(KhataParty party, KhataModel? before) => _online(
    (service) => service.unmatch(party: party, before: before, actor: _actor),
    fallback: 'This could not be saved.',
  );

  Future<String?> _online(
    Future<Object?> Function(KhataService service) act, {
    required String fallback,
  }) async {
    const offline = 'This needs the internet. Try again when it is back.';
    if (!isOnline) return offline;
    try {
      await act(_need()).timeout(replyLimit);
      return null;
    } catch (error) {
      if (PosSyncProvider.isConnectionError(error)) return offline;
      return friendlyError(error, fallback: fallback);
    }
  }

  KhataService _need() => _service ??= _serviceFor(_companyId);

  static KhataException _said(Object error, String fallback) =>
      error is KhataException
      ? error
      : KhataException(friendlyError(error, fallback: fallback));
}
