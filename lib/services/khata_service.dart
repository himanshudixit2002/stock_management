import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../utils/error_helpers.dart';
import '../utils/khata.dart';
import '../utils/parse_helpers.dart';

/// Why nothing was written. The message can be shown as it is.
class KhataException implements UserFacingException {
  const KhataException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Somebody else wrote in this khata since the sheet was opened. Nothing was
/// saved; the sheet shows how it stands now and asks once more.
class KhataChangedException extends KhataException {
  const KhataChangedException()
    : super('This khata has just changed. Look once more, then press again.');
}

/// Whose money it is.
class KhataParty {
  const KhataParty({
    required this.id,
    required this.name,
    this.phone = '',
    this.side = KhataSide.customer,
  });

  KhataParty.ofCustomer(CustomerModel customer)
    : this(id: customer.id, name: customer.name.trim(), phone: customer.phone);

  /// Whoever [bill] is for, or from.
  KhataParty.ofBill(InvoiceModel bill)
    : this(
        id: bill.partyId,
        name: bill.partyName.trim(),
        phone: bill.customerPhone,
        side: bill.isPurchase ? KhataSide.supplier : KhataSide.customer,
      );

  KhataParty.ofSlip(ReceiptModel slip)
    : this(
        id: slip.partyId,
        name: slip.partyName,
        phone: slip.partyPhone,
        side: slip.side,
      );

  /// Empty for a name on a bill that has no record of its own.
  final String id;
  final String name;
  final String phone;
  final KhataSide side;
}

/// Who does it: whoever is signed in. Money taken without internet can be sent by
/// somebody else later.
class KhataActor {
  const KhataActor({required this.userId, required this.userName});

  final String userId;
  final String userName;
}

/// One press on "Take money", as it is asked for. It can wait on the device.
class TakeMoney {
  const TakeMoney({
    required this.receiptId,
    required this.party,
    required this.ways,
    required this.openBillIds,
    required this.takenBy,
    required this.at,
    this.letGo = 0,
    this.first = '',
    this.keepFor = '',
    this.owedOnScreen,
    this.registerSessionId = '',
    this.note = '',
  });

  /// Made on the device before the first press. The same id writes once, however
  /// often it is sent.
  final String receiptId;
  final KhataParty party;
  final List<MoneyWay> ways;

  /// The bills this device knows to be open. Each is read again.
  final List<String> openBillIds;
  final double letGo;

  /// What they said the money is for: a bill's id, or [Debt.oldBalance].
  final String first;

  /// The name slip it is a deposit for. Then all of it is kept.
  final String keepFor;

  /// What the sheet said they owe. When that is no longer so nothing is written.
  /// Null when nobody is looking any more.
  final double? owedOnScreen;
  final KhataActor takenBy;
  final DateTime at;
  final String registerSessionId;
  final String note;

  /// The slip before it is worked out.
  ReceiptModel draft({String sentBy = ''}) => ReceiptModel(
    id: receiptId,
    partyId: party.id,
    side: party.side,
    partyName: party.name,
    partyPhone: party.phone,
    date: at,
    ways: ways,
    keepFor: keepFor,
    takenBy: takenBy.userId,
    takenByName: takenBy.userName,
    sentBy: sentBy,
    registerSessionId: registerSessionId,
    note: note,
    createdAt: at,
  );

  Map<String, dynamic> toMap() => {
    'receiptId': receiptId,
    'partyId': party.id,
    'partyName': party.name,
    'partyPhone': party.phone,
    'side': party.side.name,
    'ways': [for (final way in ways) way.toMap()],
    'openBillIds': openBillIds,
    'letGo': letGo,
    'first': first,
    'keepFor': keepFor,
    'takenBy': takenBy.userId,
    'takenByName': takenBy.userName,
    'at': at.microsecondsSinceEpoch,
    'registerSessionId': registerSessionId,
    'note': note,
  };

  /// Without [owedOnScreen]: by the time it is sent nobody looks at that number.
  factory TakeMoney.fromMap(Map<String, dynamic> map) => TakeMoney(
    receiptId: safeString(map['receiptId']),
    party: KhataParty(
      id: safeString(map['partyId']),
      name: safeString(map['partyName']),
      phone: safeString(map['partyPhone']),
      side: KhataSide.of(map['side']),
    ),
    ways: MoneyWay.listFrom(map['ways']),
    openBillIds: [
      if (map['openBillIds'] is List)
        for (final id in map['openBillIds'] as List) safeString(id),
    ],
    letGo: safeDouble(map['letGo']),
    first: safeString(map['first']),
    keepFor: safeString(map['keepFor']),
    takenBy: KhataActor(
      userId: safeString(map['takenBy']),
      userName: safeString(map['takenByName']),
    ),
    at: DateTime.fromMicrosecondsSinceEpoch(safeInt(map['at'])),
    registerSessionId: safeString(map['registerSessionId']),
    note: safeString(map['note']),
  );
}

/// Writes in the khata: money taken, taken back, kept, given back, and the balance
/// of the old book.
///
/// Every one is a single transaction that reads what it changes again, and every
/// slip carries an id made on the device. So two phones at once, a second press or
/// an answer that got lost never count money twice.
///
/// With a supplier the same calls mean the other way round: [takeMoney] is money
/// we give them, [giveBackKept] is money they hand back.
class KhataService {
  KhataService({required this.companyId, FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _firestore;

  /// More open bills than this are paid with two slips. A transaction can hold
  /// some five hundred writes, and nobody goes through so many by eye.
  static const int mostBills = 150;

  DocumentReference<Map<String, dynamic>> get _company =>
      _firestore.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> get _receipts =>
      _company.collection('receipts');
  CollectionReference<Map<String, dynamic>> get _khatas =>
      _company.collection('khata');
  CollectionReference<Map<String, dynamic>> get _bills =>
      _company.collection('invoices');

  /// A fresh id for a slip, without a round trip.
  String newId() => _receipts.doc().id;

  Stream<List<KhataModel>> watchKhatas() => _khatas.snapshots().map(
    (s) => [for (final d in s.docs) KhataModel.fromMap(d.data(), d.id)],
  );

  /// One khata as the shop has it now.
  Future<KhataModel?> khataOf(String partyId) async {
    final data = (await _khatas.doc(partyId).get()).data();
    return data == null ? null : KhataModel.fromMap(data, partyId);
  }

  Stream<List<ReceiptModel>> watchReceipts() => _receipts
      .orderBy('date', descending: true)
      .snapshots()
      .map(
        (s) => [for (final d in s.docs) ReceiptModel.fromMap(d.data(), d.id)],
      );

  // --- Taking money ----------------------------------------------------------

  /// Takes money and spreads it: over the balance of the old book and the bills,
  /// oldest first, and what is more is kept for the next bill.
  Future<ReceiptModel> takeMoney(
    TakeMoney ask, {
    required KhataActor actor,
  }) async {
    final given = ask.ways.fold(0, (all, w) => all + toPaise(w.amount));
    if (ask.ways.any((w) => w.amount < 0) || (given == 0 && ask.letGo <= 0)) {
      throw const KhataException('Write an amount above 0.');
    }
    return _take(ask, actor: actor);
  }

  /// Uses the money that is kept for them on what is open. No money moves, but it
  /// can be taken back like a slip.
  Future<ReceiptModel> useKept(TakeMoney ask, {required KhataActor actor}) =>
      _take(ask, actor: actor);

  Future<ReceiptModel> _take(TakeMoney ask, {required KhataActor actor}) async {
    _ready();
    final outcome = await _firestore.runTransaction<_Outcome>((txn) async {
      final receiptRef = _receipts.doc(ask.receiptId);
      final earlier = (await txn.get(receiptRef)).data();
      if (earlier != null) {
        return _Outcome(ReceiptModel.fromMap(earlier, ask.receiptId));
      }
      final khata = await _read(txn, ask.party.id);
      final stored = await _readBills(txn, ask.openBillIds.take(mostBills));
      final bills = [
        for (final MapEntry(key: id, value: data) in stored.entries)
          if (InvoiceModel.fromMap(data, id) case final bill
              when bill.outstanding > 0 && _isTheirs(bill, ask.party))
            bill,
      ];
      final plan = planTake(
        draft: ask.draft(sentBy: actor.userId),
        bills: bills,
        khata: khata,
        letGo: ask.letGo,
        first: ask.first,
      );
      final seen = ask.owedOnScreen;
      if (seen != null && toPaise(seen) != plan.spread.before) {
        return const _Outcome.failed(KhataChangedException());
      }
      if (plan.spread.keptNow > 0 && ask.party.id.isEmpty) {
        return const _Outcome.failed(
          KhataException(
            'This is more than what is left to pay. Save this person as a '
            'customer first, then the shop can keep the rest for them.',
          ),
        );
      }
      if (plan.receipt.spread.isEmpty && plan.receipt.keptWays.isEmpty) {
        return const _Outcome.failed(
          KhataException('There is nothing left to pay.'),
        );
      }

      for (final (bill, added) in plan.bills) {
        _writeBill(txn, stored[bill.id]!, bill, add: added);
      }
      if (khata != null || plan.kept > 0) {
        _writeKhata(txn, ask.party, khata, {
          'oldLeft': fromPaise(plan.oldLeft),
          'kept': fromPaise(plan.kept),
          'keptFor': plan.keptFor,
          'lastReceipt': ask.receiptId,
        }, actor: actor);
      }
      txn.set(receiptRef, plan.receipt.toMap());
      _log(txn, actor, 'money_taken', plan.receipt, {
        'amount': plan.receipt.amount,
        if (plan.receipt.letGo > 0) 'letGo': plan.receipt.letGo,
        'left': plan.receipt.owedAfter,
      });
      return _Outcome(plan.receipt);
    });
    return outcome.result;
  }

  // --- Taking it back ----------------------------------------------------------

  /// Strikes [receiptId] through: a mistake, or with [bounced] a cheque that came
  /// back. The bills it paid open again.
  ///
  /// When a part of it was kept, the bills that were paid with kept money are asked
  /// for as well, in [laterBillIds], and in [usedIds] the slips that put kept money
  /// on bills.
  Future<void> takeBack({
    required String receiptId,
    required KhataActor actor,
    bool bounced = false,
    String why = '',
    Iterable<String> laterBillIds = const [],
    Iterable<String> usedIds = const [],
  }) async {
    _ready();
    final failure = await _firestore.runTransaction<KhataException?>((
      txn,
    ) async {
      final ref = _receipts.doc(receiptId);
      final data = (await txn.get(ref)).data();
      if (data == null) {
        return const KhataException('This slip is not there any more.');
      }
      final receipt = ReceiptModel.fromMap(data, receiptId);
      if (!receipt.stands) return null;
      final khata = await _read(txn, receipt.partyId);
      final used = [
        if (receipt.kept > 0)
          for (final slip in await Future.wait([
            for (final id in usedIds) txn.get(_receipts.doc(id)),
          ]))
            if (slip.data() case final data?)
              ReceiptModel.fromMap(data, slip.id),
      ];
      final stored = await _readBills(txn, [
        for (final slip in [receipt, ...used])
          for (final part in slip.spread)
            if (!part.isOld) part.billId,
        if (receipt.kept > 0) ...laterBillIds.take(mostBills),
      ]);
      final plan = planUndo(
        receipt: receipt,
        bills: [
          for (final MapEntry(key: id, value: bill) in stored.entries)
            InvoiceModel.fromMap(bill, id),
        ],
        used: used,
        khata: khata,
      );
      final problem = plan.problem;
      if (problem != null) return KhataException(problem);

      for (final (:bill, :remove, :add) in plan.bills) {
        _writeBill(txn, stored[bill.id]!, bill, remove: remove, add: add);
      }
      for (final slip in plan.slips) {
        txn.update(_receipts.doc(slip.id), {
          'state': ReceiptState.takenBack.name,
          'stateAt': Timestamp.now(),
          'stateBy': actor.userId,
          'stateByName': actor.userName,
          'why': 'The money for it was taken back',
        });
      }
      if (khata != null || plan.kept > 0 || plan.oldLeft > 0) {
        _writeKhata(txn, KhataParty.ofSlip(receipt), khata, {
          'oldLeft': fromPaise(plan.oldLeft),
          'kept': fromPaise(plan.kept),
          'keptFor': plan.keptFor,
        }, actor: actor);
      }
      txn.update(ref, {
        'state': (bounced ? ReceiptState.bounced : ReceiptState.takenBack).name,
        'stateAt': Timestamp.now(),
        'stateBy': actor.userId,
        'stateByName': actor.userName,
        'why': why,
      });
      _log(
        txn,
        actor,
        bounced ? 'cheque_bounced' : 'money_taken_back',
        receipt,
        {'amount': receipt.amount, if (why.isNotEmpty) 'why': why},
      );
      return null;
    });
    if (failure != null) throw failure;
  }

  // --- Money that is kept -------------------------------------------------------

  /// Hands back money that was kept for them: from what is free, or from the
  /// deposit of name slip [keepFor].
  Future<ReceiptModel> giveBackKept({
    required String receiptId,
    required KhataParty party,
    required double amount,
    required String method,
    required KhataActor actor,
    String keepFor = '',
    String registerSessionId = '',
  }) async {
    _ready();
    if (toPaise(amount) <= 0) {
      throw const KhataException('Write an amount above 0.');
    }
    final outcome = await _firestore.runTransaction<_Outcome>((txn) async {
      final ref = _receipts.doc(receiptId);
      final earlier = (await txn.get(ref)).data();
      if (earlier != null) {
        return _Outcome(ReceiptModel.fromMap(earlier, receiptId));
      }
      final khata = await _read(txn, party.id);
      final has = keepFor.isEmpty
          ? khata?.freeKept ?? 0
          : khata?.keptFor[keepFor] ?? 0;
      if (khata == null || toPaise(amount) > toPaise(has)) {
        return _Outcome.failed(
          KhataException(
            has <= 0
                ? 'No money is kept for ${party.name}.'
                : 'Only ${_plain(has)} is kept for ${party.name}.',
          ),
        );
      }
      final now = DateTime.now();
      final receipt = ReceiptModel(
        id: receiptId,
        partyId: party.id,
        side: party.side,
        kind: ReceiptKind.givenBack,
        partyName: party.name,
        partyPhone: party.phone,
        date: now,
        amount: amount,
        ways: [MoneyWay(method, amount)],
        keepFor: keepFor,
        takenBy: actor.userId,
        takenByName: actor.userName,
        sentBy: actor.userId,
        registerSessionId: registerSessionId,
        createdAt: now,
      );
      txn.set(ref, receipt.toMap());
      _writeKhata(txn, party, khata, {
        'kept': fromPaise(toPaise(khata.kept) - toPaise(amount)),
        'keptFor': _less(khata.keptFor, keepFor, toPaise(amount)),
        'lastReceipt': receiptId,
      }, actor: actor);
      _log(txn, actor, 'money_given_back', receipt, {'amount': amount});
      return _Outcome(receipt);
    });
    return outcome.result;
  }

  /// A deposit is no longer meant for name slip [keepFor]. The money stays with
  /// the shop, for their next bill.
  Future<void> keepForNextBill({
    required KhataParty party,
    required String keepFor,
    required KhataActor actor,
  }) => _firestore.runTransaction((txn) async {
    final khata = await _read(txn, party.id);
    if (khata == null || !khata.keptFor.containsKey(keepFor)) return;
    _writeKhata(txn, party, khata, {
      'keptFor': {...khata.keptFor}..remove(keepFor),
    }, actor: actor);
  });

  // --- The old book --------------------------------------------------------------

  /// Writes down what stood in the paper book: [amount] they owe, below nought
  /// what the shop held for them. Set, never added to, so that doing it twice is
  /// the same as doing it once.
  Future<void> setOldBalance({
    required KhataParty party,
    required double amount,
    required KhataActor actor,
    DateTime? day,
    String note = '',
  }) async {
    _ready();
    if (party.id.isEmpty) {
      throw const KhataException('Save this person first.');
    }
    final wrote = await _firestore.runTransaction<bool>(
      (txn) async => writeOldBalance(
        txn,
        party: party,
        khata: await _read(txn, party.id),
        amount: amount,
        actor: actor,
        day: day,
        note: note,
      ),
    );
    if (!wrote) {
      throw const KhataException(
        'Money of the old balance was used for a bill already. Take that slip '
        'back first.',
      );
    }
  }

  /// The same as a part of [txn], for a list with hundreds of people. [khata] is
  /// what was read of them in it. False when it cannot be: money of the balance
  /// before was used for a bill already.
  bool writeOldBalance(
    Transaction txn, {
    required KhataParty party,
    required KhataModel? khata,
    required double amount,
    required KhataActor actor,
    DateTime? day,
    String note = '',
  }) {
    final next = planOldBalance(khata, amount);
    if (next == null) return false;
    _writeKhata(
      txn,
      party,
      khata,
      {
        'old': fromPaise(toPaise(amount)),
        'oldLeft': fromPaise(next.oldLeft),
        'kept': fromPaise(next.kept),
        // Without a day it is older than anything in here, and paid first.
        if (day != null) 'oldDate': Timestamp.fromDate(day),
        if (note.isNotEmpty || khata == null) 'oldNote': note,
      },
      actor: actor,
      keepAsking: true,
    );
    txn.set(
      _company.collection('auditLogs').doc(),
      AuditLogModel(
        id: '',
        action: 'old_balance_set',
        entityType: party.side == KhataSide.customer ? 'Customer' : 'Vendor',
        entityId: party.id,
        entityName: party.name,
        userId: actor.userId,
        userName: actor.userName,
        changes: {'from': khata?.old ?? 0, 'to': amount},
        timestamp: DateTime.now(),
      ).toMap(),
    );
    return true;
  }

  // --- What is remembered about asking --------------------------------------------

  /// Small things next to the money: when they were asked, what they promised, in
  /// which language to write. An ordinary change, so it works without internet.
  Future<void> remember({
    required KhataParty party,
    required KhataActor actor,
    DateTime? askedAt,
    bool forgetAsked = false,
    DateTime? promisedOn,
    bool forgetPromise = false,
    String? language,
  }) => _khatas.doc(party.id).set({
    'partyId': party.id,
    'side': party.side.name,
    'partyName': party.name,
    if (askedAt != null) ...{
      'askedAt': Timestamp.fromDate(askedAt),
      'askedBy': actor.userId,
      'askedByName': actor.userName,
    },
    if (forgetAsked) 'askedAt': FieldValue.delete(),
    if (promisedOn != null) 'promisedOn': Timestamp.fromDate(promisedOn),
    if (forgetPromise) 'promisedOn': FieldValue.delete(),
    'language': ?language,
    'updatedAt': Timestamp.now(),
    'updatedBy': actor.userId,
  }, SetOptions(merge: true));

  /// Both went through the khata and agreed that [amount] is left.
  Future<void> match({
    required KhataParty party,
    required double amount,
    required KhataActor actor,
    DateTime? at,
  }) => _khatas.doc(party.id).set({
    'partyId': party.id,
    'side': party.side.name,
    'partyName': party.name,
    'matchedOn': Timestamp.fromDate(at ?? DateTime.now()),
    'matchedAmount': fromPaise(toPaise(amount)),
    'updatedAt': Timestamp.now(),
    'updatedBy': actor.userId,
  }, SetOptions(merge: true));

  /// It was pressed by mistake: what they agreed on last is what [before] says, or
  /// nothing at all.
  Future<void> unmatch({
    required KhataParty party,
    required KhataActor actor,
    KhataModel? before,
  }) => _khatas.doc(party.id).update({
    'matchedOn': switch (before?.matchedOn) {
      final on? => Timestamp.fromDate(on),
      null => FieldValue.delete(),
    },
    'matchedAmount': before?.matchedOn == null
        ? FieldValue.delete()
        : before!.matchedAmount,
    'updatedAt': Timestamp.now(),
    'updatedBy': actor.userId,
  });

  // --- Reading and writing one paper ------------------------------------------------

  void _ready() {
    if (companyId.isEmpty) {
      throw const KhataException(
        'Your business is still loading. Try again in a moment.',
      );
    }
  }

  Future<KhataModel?> _read(Transaction txn, String partyId) async {
    if (partyId.isEmpty) return null;
    final data = (await txn.get(_khatas.doc(partyId))).data();
    return data == null ? null : KhataModel.fromMap(data, partyId);
  }

  /// Side by side, twenty at a time: one by one, forty bills were forty round
  /// trips.
  Future<Map<String, Map<String, dynamic>>> _readBills(
    Transaction txn,
    Iterable<String> ids,
  ) async {
    final found = <String, Map<String, dynamic>>{};
    final wanted = ids.toSet().toList();
    const together = 20;
    for (var i = 0; i < wanted.length; i += together) {
      final snapshots = await Future.wait([
        for (final id in wanted.skip(i).take(together)) txn.get(_bills.doc(id)),
      ]);
      for (final snapshot in snapshots) {
        final data = snapshot.data();
        if (data != null) found[snapshot.id] = data;
      }
    }
    return found;
  }

  static bool _isTheirs(InvoiceModel bill, KhataParty party) {
    final right = party.side == KhataSide.customer
        ? bill.isSales
        : bill.isPurchase;
    if (!right) return false;
    return party.id.isEmpty
        ? bill.partyId.isEmpty && bill.partyName.trim() == party.name.trim()
        : bill.partyId == party.id;
  }

  /// Writes the money of [bill] and leaves the rest of it alone. The list of
  /// payments is changed as it is stored, so what a newer app wrote into one stays.
  void _writeBill(
    Transaction txn,
    Map<String, dynamic> stored,
    InvoiceModel bill, {
    List<PaymentRecord> add = const [],
    Set<String> remove = const {},
  }) {
    final letGo = toPaise(safeDouble(stored['letGoAmount']));
    txn.update(_bills.doc(bill.id), {
      'payments': [
        if (stored['payments'] is List)
          for (final p in stored['payments'] as List)
            if (p is! Map || !remove.contains(p['id'])) p,
        for (final p in add) p.toMap(),
      ],
      'amountPaid': bill.amountPaid,
      'amountDue': bill.amountDue,
      'status': bill.status.name,
      if (toPaise(bill.letGoAmount) != letGo) ...{
        'letGoAmount': bill.letGoAmount,
        'creditedAmount': bill.creditedAmount,
      },
      'updatedAt': Timestamp.now(),
    });
  }

  /// Money that was taken or taken back ends a promise and what was asked: the
  /// next reminder begins afresh.
  void _writeKhata(
    Transaction txn,
    KhataParty party,
    KhataModel? khata,
    Map<String, dynamic> change, {
    required KhataActor actor,
    bool keepAsking = false,
  }) {
    final ref = _khatas.doc(party.id);
    final data = {
      'partyId': party.id,
      'side': party.side.name,
      'partyName': party.name,
      ...change,
      'updatedAt': Timestamp.now(),
      'updatedBy': actor.userId,
    };
    if (khata == null) {
      txn.set(ref, data);
      return;
    }
    txn.update(ref, {
      ...data,
      if (!keepAsking && khata.promisedOn != null)
        'promisedOn': FieldValue.delete(),
      if (!keepAsking && khata.askedAt != null) 'askedAt': FieldValue.delete(),
    });
  }

  void _log(
    Transaction txn,
    KhataActor actor,
    String action,
    ReceiptModel receipt,
    Map<String, dynamic> changes,
  ) => txn.set(
    _company.collection('auditLogs').doc(),
    AuditLogModel(
      id: '',
      action: action,
      entityType: receipt.side == KhataSide.customer ? 'Customer' : 'Vendor',
      entityId: receipt.partyId,
      entityName: receipt.partyName,
      userId: actor.userId,
      userName: actor.userName,
      changes: {'receiptId': receipt.id, ...changes},
      timestamp: DateTime.now(),
    ).toMap(),
  );
}

String _plain(double amount) =>
    amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2);

Map<String, double> _less(Map<String, double> keptFor, String slip, int paise) {
  if (slip.isEmpty) return keptFor;
  final left = toPaise(keptFor[slip] ?? 0) - paise;
  final next = {...keptFor}..remove(slip);
  if (left > 0) next[slip] = fromPaise(left);
  return next;
}

/// The kept money of one person inside a transaction of somebody else: a sale that
/// uses it writes the bill and this together, or neither.
///
/// Read it with the other reads, before the first write:
/// ```dart
/// final theirs = await KeptMoney.read(txn, company, customerId);
/// ...
/// final before = theirs.use(txn, amount: 250, paymentId: 'pay-$saleId-kept',
///     userId: userId);
/// ```
class KeptMoney {
  KeptMoney._(this._ref, this._khata);

  static Future<KeptMoney> read(
    Transaction txn,
    DocumentReference<Map<String, dynamic>> company,
    String partyId,
  ) async {
    if (partyId.isEmpty) return KeptMoney._(null, null);
    final ref = company.collection('khata').doc(partyId);
    final data = (await txn.get(ref)).data();
    return KeptMoney._(
      ref,
      data == null ? null : KhataModel.fromMap(data, partyId),
    );
  }

  final DocumentReference<Map<String, dynamic>>? _ref;
  final KhataModel? _khata;

  /// Whether it is the khata of somebody the shop knows.
  bool get isKnown => _ref != null;

  /// Puts [amount] in: goods of a paid bill came back, and they leave the money
  /// here for their next one. Credit note [noteId] says so; firestore.rules lets
  /// nobody keep more than stands on it. With a supplier it is money of ours that
  /// stays with them. Call it once in a transaction.
  void put(
    Transaction txn, {
    required double amount,
    required String noteId,
    required String partyName,
    required String userId,
    KhataSide side = KhataSide.customer,
  }) {
    final ref = _ref;
    if (ref == null || toPaise(amount) <= 0) return;
    txn.set(ref, {
      'partyId': ref.id,
      'side': side.name,
      'partyName': partyName,
      'kept': fromPaise(toPaise(_khata?.kept ?? 0) + toPaise(amount)),
      'lastNote': noteId,
      'updatedAt': Timestamp.now(),
      'updatedBy': userId,
    }, SetOptions(merge: true));
  }

  /// What may be used for any bill.
  double get free => _khata?.freeKept ?? 0;

  /// The deposit of a name slip.
  double depositOf(String slipId) => _khata?.keptFor[slipId] ?? 0;

  /// Takes [amount] out and returns the payment to put on bill [billId]: from the
  /// deposit of [slipId], or from what is free. Never more than there is, and null
  /// when there is nothing. Call it once in a transaction.
  ///
  /// With [slipIsDone] nothing is tied up on the slip any more. What is left of its
  /// deposit is theirs for any bill then. Meant for a slip that is not there, it
  /// could never be used again.
  PaymentRecord? use(
    Transaction txn, {
    required double amount,
    required String paymentId,
    required String userId,
    String slipId = '',
    bool slipIsDone = false,
    String billId = '',
    DateTime? at,
  }) {
    final khata = _khata;
    final ref = _ref;
    if (khata == null || ref == null) return null;
    final has = slipId.isEmpty ? khata.freeKept : depositOf(slipId);
    final wanted = amount <= 0 ? 0 : toPaise(amount);
    final paise = wanted > toPaise(has) ? toPaise(has) : wanted;
    final frees = slipIsDone && slipId.isNotEmpty && toPaise(has) > paise;
    if (paise <= 0 && !frees) return null;
    txn.update(ref, {
      'kept': fromPaise(toPaise(khata.kept) - paise),
      'keptFor': frees
          ? ({...khata.keptFor}..remove(slipId))
          : _less(khata.keptFor, slipId, paise),
      if (billId.isNotEmpty) 'lastBill': billId,
      'updatedAt': at == null ? Timestamp.now() : Timestamp.fromDate(at),
      'updatedBy': userId,
    });
    if (paise <= 0) return null;
    return PaymentRecord(
      id: paymentId,
      amount: fromPaise(paise),
      date: at ?? DateTime.now(),
      method: MoneyWay.advance,
    );
  }
}

/// What a transaction came to. Problems come back as values and are thrown
/// outside: an exception thrown inside loses its type and its words on the web.
class _Outcome {
  const _Outcome(ReceiptModel this.receipt) : failure = null;
  const _Outcome.failed(KhataException this.failure) : receipt = null;

  final ReceiptModel? receipt;
  final KhataException? failure;

  ReceiptModel get result {
    final failure = this.failure;
    if (failure != null) throw failure;
    return receipt!;
  }
}
