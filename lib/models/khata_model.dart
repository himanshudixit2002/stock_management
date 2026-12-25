import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// Whose khata it is. With a customer they owe us and we get money; with a
/// supplier we owe them and we give it. The sums are the same either way.
enum KhataSide {
  customer,
  supplier;

  static KhataSide of(Object? stored) =>
      stored == 'supplier' ? KhataSide.supplier : KhataSide.customer;
}

/// What the shop knows about the money of one person beyond their bills:
/// `companies/{id}/khata/{customer or supplier id}`. Most people have none, and
/// no record means zeros.
///
/// Not on the customer, because every member of a shop may read customers, also
/// those who may not see bills.
class KhataModel {
  const KhataModel({
    required this.partyId,
    this.side = KhataSide.customer,
    this.partyName = '',
    this.old = 0,
    this.oldLeft = 0,
    this.oldDate,
    this.oldNote = '',
    this.kept = 0,
    this.keptFor = const {},
    this.promisedOn,
    this.askedAt,
    this.askedByName = '',
    this.language = '',
    this.matchedOn,
    this.matchedAmount = 0,
    this.changedAt,
  });

  final String partyId;
  final KhataSide side;
  final String partyName;

  /// What stood in the paper book when the khata moved in here. Below zero when
  /// it was the other way round: the shop held money of theirs.
  final double old;

  /// How much of [old] is still open.
  final double oldLeft;
  final DateTime? oldDate;

  /// Where it comes from: "red book, page 14".
  final String oldNote;

  /// Money given before, that belongs to no bill yet.
  final double kept;

  /// The part of [kept] that is meant for something: name slip id to amount. A
  /// deposit for a sari must not pay for last month's rice.
  final Map<String, double> keptFor;

  /// The day they said they would pay.
  final DateTime? promisedOn;
  final DateTime? askedAt;
  final String askedByName;

  /// `english` or `hinglish`: what this person is written to in.
  final String language;

  /// The day both went through the khata and agreed on [matchedAmount].
  final DateTime? matchedOn;
  final double matchedAmount;

  /// When anything in it changed last.
  final DateTime? changedAt;

  double get keptForSlips => keptFor.values.fold(0, (a, b) => a + b);

  /// What may be used for any bill.
  double get freeKept {
    final free = kept - keptForSlips;
    return free < 0.005 ? 0 : free;
  }

  bool get hasOld => old.abs() >= 0.005;

  /// The same khata with other money in it.
  KhataModel withMoney({
    double? oldLeft,
    double? kept,
    Map<String, double>? keptFor,
  }) => KhataModel(
    partyId: partyId,
    side: side,
    partyName: partyName,
    old: old,
    oldLeft: oldLeft ?? this.oldLeft,
    oldDate: oldDate,
    oldNote: oldNote,
    kept: kept ?? this.kept,
    keptFor: keptFor ?? this.keptFor,
    promisedOn: promisedOn,
    askedAt: askedAt,
    askedByName: askedByName,
    language: language,
    matchedOn: matchedOn,
    matchedAmount: matchedAmount,
    changedAt: changedAt,
  );

  factory KhataModel.fromMap(Map<String, dynamic> map, String id) => KhataModel(
    partyId: id,
    side: KhataSide.of(map['side']),
    partyName: safeString(map['partyName']),
    old: safeDouble(map['old']),
    oldLeft: safeDouble(map['oldLeft']),
    oldDate: _day(map['oldDate']),
    oldNote: safeString(map['oldNote']),
    kept: safeDouble(map['kept']),
    keptFor: {
      for (final MapEntry(:key, :value) in safeMap(map['keptFor']).entries)
        if (safeDouble(value) > 0) key: safeDouble(value),
    },
    promisedOn: _day(map['promisedOn']),
    askedAt: _day(map['askedAt']),
    askedByName: safeString(map['askedByName']),
    language: safeString(map['language']),
    matchedOn: _day(map['matchedOn']),
    matchedAmount: safeDouble(map['matchedAmount']),
    changedAt: _day(map['updatedAt']),
  );
}

DateTime? _day(Object? stored) => stored == null ? null : safeTimestamp(stored);

/// Money in one way: 1,000 in cash. One "Take money" can have two of them.
class MoneyWay {
  const MoneyWay(this.method, this.amount, {this.reference = ''});

  /// `cash`, `upi`, `card`, `bank`, `cheque`, or [advance].
  final String method;
  final double amount;

  /// A cheque's number, a UPI reference.
  final String reference;

  /// Money that was kept before and is used now. It pays a bill like any other,
  /// but it came in on an earlier day: whoever adds up money must skip it.
  static const advance = 'advance';

  bool get isAdvance => method == advance;

  factory MoneyWay.fromMap(Map<String, dynamic> map) => MoneyWay(
    safeString(map['method'], 'cash'),
    safeDouble(map['amount']),
    reference: safeString(map['reference']),
  );

  Map<String, dynamic> toMap() => {
    'method': method,
    'amount': amount,
    if (reference.isNotEmpty) 'reference': reference,
  };

  static List<MoneyWay> listFrom(Object? stored) => [
    if (stored is List)
      for (final way in stored)
        if (way is Map) MoneyWay.fromMap(Map<String, dynamic>.from(way)),
  ];
}

/// What part of the money went where.
class ReceiptPart {
  const ReceiptPart({
    this.billId = '',
    this.number = '',
    this.ways = const [],
    this.letGo = 0,
    this.paymentIds = const [],
  });

  /// Empty for the old balance from the paper book.
  final String billId;
  final String number;
  final List<MoneyWay> ways;

  /// Let go on top of what was paid.
  final double letGo;

  /// The payments it became in the bill's own list.
  final List<String> paymentIds;

  bool get isOld => billId.isEmpty;
  double get paid => ways.fold(0, (all, way) => all + way.amount);

  factory ReceiptPart.fromMap(Map<String, dynamic> map) => ReceiptPart(
    billId: safeString(map['billId']),
    number: safeString(map['number']),
    ways: MoneyWay.listFrom(map['ways']),
    letGo: safeDouble(map['letGo']),
    paymentIds: [
      if (map['paymentIds'] is List)
        for (final id in map['paymentIds'] as List) safeString(id),
    ],
  );

  Map<String, dynamic> toMap() => {
    'to': isOld ? 'old' : 'bill',
    if (!isOld) 'billId': billId,
    if (!isOld) 'number': number,
    'amount': paid,
    'ways': [for (final way in ways) way.toMap()],
    if (letGo > 0) 'letGo': letGo,
    if (paymentIds.isNotEmpty) 'paymentIds': paymentIds,
  };
}

enum ReceiptState {
  /// It stands.
  ok,

  /// It was a mistake.
  takenBack,

  /// The cheque came back from the bank.
  bounced;

  static ReceiptState of(Object? stored) =>
      values.where((s) => s.name == stored).firstOrNull ?? ok;
}

enum ReceiptKind {
  /// Money changed hands, for debts or to be kept.
  taken,

  /// Kept money was given back.
  givenBack,

  /// Kept money was used for debts. No money moved that day.
  used;

  static ReceiptKind of(Object? stored) =>
      values.where((k) => k.name == stored).firstOrNull ?? taken;
}

/// One "Take money": `companies/{id}/receipts/{id}`. Never deleted, and never
/// changed but for [state]: a wrong one is struck through, as on paper.
class ReceiptModel {
  const ReceiptModel({
    required this.id,
    required this.partyId,
    this.side = KhataSide.customer,
    this.kind = ReceiptKind.taken,
    this.partyName = '',
    this.partyPhone = '',
    required this.date,
    this.amount = 0,
    this.ways = const [],
    this.spread = const [],
    this.keptWays = const [],
    this.keepFor = '',
    this.rounding = 0,
    this.owedBefore = 0,
    this.owedAfter = 0,
    this.state = ReceiptState.ok,
    this.stateAt,
    this.stateByName = '',
    this.why = '',
    this.takenBy = '',
    this.takenByName = '',
    this.sentBy = '',
    this.registerSessionId = '',
    this.note = '',
    required this.createdAt,
  });

  final String id;
  final String partyId;
  final KhataSide side;
  final ReceiptKind kind;
  final String partyName;
  final String partyPhone;
  final DateTime date;

  /// Money that changed hands. Without kept money that was used on the way.
  final double amount;
  final List<MoneyWay> ways;
  final List<ReceiptPart> spread;

  /// What was more than the debts, and stays with us for later.
  final List<MoneyWay> keptWays;

  /// The name slip the kept part is meant for, or empty.
  final String keepFor;

  /// Paise given beyond the last rupee: 117 for 116.82.
  final double rounding;

  /// What the slip said: "It was 3,650, now 1,650 is left."
  final double owedBefore;
  final double owedAfter;

  final ReceiptState state;
  final DateTime? stateAt;
  final String stateByName;
  final String why;

  final String takenBy;
  final String takenByName;

  /// Who was signed in when it was written. Not always who took the money: one
  /// taken without internet is sent later.
  final String sentBy;
  final String registerSessionId;
  final String note;
  final DateTime createdAt;

  bool get stands => state == ReceiptState.ok;
  double get kept => keptWays.fold(0, (all, way) => all + way.amount);
  double get letGo => spread.fold(0, (all, part) => all + part.letGo);

  /// Kept money that was used up by this one.
  double get usedKept {
    var used = 0.0;
    for (final part in spread) {
      for (final way in part.ways) {
        if (way.isAdvance) used += way.amount;
      }
    }
    return used;
  }

  /// Payment [n] of receipt [receiptId], in a bill's list of payments. The id
  /// says where it came from, so no new field is needed, and an app from before
  /// the khata that writes the list again cannot lose it.
  static String paymentId(String receiptId, int n) => '$_mark$receiptId.$n';

  /// The receipt a payment on a bill belongs to, or null.
  static String? receiptOf(String paymentId) {
    if (!paymentId.startsWith(_mark)) return null;
    final end = paymentId.lastIndexOf('.');
    return end <= _mark.length ? null : paymentId.substring(_mark.length, end);
  }

  static const _mark = 'kh.';

  factory ReceiptModel.fromMap(Map<String, dynamic> map, String id) {
    final date = safeTimestamp(map['date']);
    return ReceiptModel(
      id: id,
      partyId: safeString(map['partyId']),
      side: KhataSide.of(map['side']),
      kind: ReceiptKind.of(map['kind']),
      partyName: safeString(map['partyName']),
      partyPhone: safeString(map['partyPhone']),
      date: date,
      amount: safeDouble(map['amount']),
      ways: MoneyWay.listFrom(map['ways']),
      spread: [
        if (map['spread'] is List)
          for (final part in map['spread'] as List)
            if (part is Map)
              ReceiptPart.fromMap(Map<String, dynamic>.from(part)),
      ],
      keptWays: MoneyWay.listFrom(map['keptWays']),
      keepFor: safeString(map['keepFor']),
      rounding: safeDouble(map['rounding']),
      owedBefore: safeDouble(map['owedBefore']),
      owedAfter: safeDouble(map['owedAfter']),
      state: ReceiptState.of(map['state']),
      stateAt: _day(map['stateAt']),
      stateByName: safeString(map['stateByName']),
      why: safeString(map['why']),
      takenBy: safeString(map['takenBy']),
      takenByName: safeString(map['takenByName']),
      sentBy: safeString(map['sentBy']),
      registerSessionId: safeString(map['registerSessionId']),
      note: safeString(map['note']),
      createdAt: safeTimestamp(map['createdAt'], date),
    );
  }

  Map<String, dynamic> toMap() => {
    'partyId': partyId,
    'side': side.name,
    'kind': kind.name,
    'partyName': partyName,
    'partyPhone': partyPhone,
    'date': Timestamp.fromDate(date),
    'amount': amount,
    'ways': [for (final way in ways) way.toMap()],
    'spread': [for (final part in spread) part.toMap()],
    'kept': kept,
    'keptWays': [for (final way in keptWays) way.toMap()],
    if (keepFor.isNotEmpty) 'keepFor': keepFor,
    'letGo': letGo,
    if (rounding != 0) 'rounding': rounding,
    'owedBefore': owedBefore,
    'owedAfter': owedAfter,
    'state': state.name,
    'takenBy': takenBy,
    'takenByName': takenByName,
    'sentBy': sentBy,
    if (registerSessionId.isNotEmpty) 'registerSessionId': registerSessionId,
    if (note.isNotEmpty) 'note': note,
    'createdAt': Timestamp.fromDate(createdAt),
  };
}
