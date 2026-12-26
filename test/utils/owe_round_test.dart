import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/utils/owe_round.dart';

/// Whom to ask for money this evening, and in which order.
void main() {
  final now = DateTime(2026, 12, 25, 20);
  DateTime day(int ago) => DateTime(2026, 12, 25 - ago, 11);

  InvoiceModel bill(String who, double total, int ago, {int? dueIn}) =>
      InvoiceModel(
        id: '$who$ago',
        invoiceNumber: '$who$ago',
        customerId: who,
        customerName: who,
        status: InvoiceStatus.sent,
        grandTotal: total,
        amountDue: total,
        invoiceDate: day(ago),
        dueDate: day(ago - (dueIn ?? 0)),
        createdAt: day(ago),
        updatedAt: day(ago),
      );

  KhataModel khata(
    String who, {
    DateTime? asked,
    DateTime? promised,
    double old = 0,
    double kept = 0,
    DateTime? oldDate,
  }) => KhataModel(
    partyId: who,
    partyName: who,
    old: old,
    oldLeft: old,
    oldDate: oldDate,
    kept: kept,
    askedAt: asked,
    promisedOn: promised,
  );

  List<(String, RoundTurn)> round(
    List<InvoiceModel> bills, [
    List<KhataModel> khatas = const [],
  ]) => [
    for (final row in roundOf(
      OweBook.of(bills: bills, khatas: khatas, now: now),
      now: now,
    ))
      (row.owed.partyId, row.turn),
  ];

  test('an old book without a day is older than any bill, and says so', () {
    final book = OweBook.of(
      bills: [
        bill('late', 50, 20, dueIn: 7),
        bill('ramesh', 100, 60),
        bill('sharma', 306.30, 0),
        bill('dated', 10, 1),
      ],
      khatas: [
        khata('sharma', old: 900),
        khata('dated', old: 5, oldDate: day(70)),
        // Paid in full: then the bill is the oldest.
        const KhataModel(partyId: 'ramesh', old: 400),
      ],
      now: now,
    );
    expect(
      [
        for (final row in roundOf(book, now: now))
          (row.owed.partyId, row.owed.ageWords(now: now)),
      ],
      [
        ('late', '13 days late'),
        ('sharma', 'From the paper book'),
        ('dated', '70 days old'),
        ('ramesh', '60 days old'),
      ],
    );
  });

  test('who named today comes first, who was asked comes last', () {
    expect(
      round(
        [
          bill('asked', 900, 80),
          bill('old', 100, 60),
          bill('young', 5000, 2),
          bill('late', 200, 30, dueIn: 7),
          bill('friday', 300, 90),
          bill('today', 50, 1),
          bill('paid', 10, 1),
        ],
        [
          khata('asked', asked: day(1)),
          khata('old', asked: day(9)),
          khata('friday', promised: day(-3)),
          khata('today', promised: day(0), asked: day(2)),
          khata('paid', kept: 10),
        ],
      ),
      [
        ('today', RoundTurn.promised),
        ('late', RoundTurn.ask),
        ('old', RoundTurn.ask),
        ('young', RoundTurn.ask),
        ('friday', RoundTurn.later),
        ('asked', RoundTurn.asked),
      ],
    );
  });

  test('a day that was named and passed is asked about once', () {
    final three = day(3);
    expect(
      turnOf(
        khata('a', promised: three, asked: day(8)),
        now: now,
      ),
      RoundTurn.promised,
    );
    expect(
      turnOf(
        khata('a', promised: three, asked: day(0)),
        now: now,
      ),
      RoundTurn.asked,
    );
  });

  test('three days of peace after a message, by days and not by hours', () {
    for (final (ago, turn) in [
      (0, RoundTurn.asked),
      (2, RoundTurn.asked),
      (3, RoundTurn.ask),
      (30, RoundTurn.ask),
    ]) {
      final late = DateTime(2026, 12, 25 - ago, 23, 59);
      expect(
        turnOf(khata('a', asked: late), now: now),
        turn,
        reason: '$ago',
      );
    }
  });

  test('how old the money is, kept money taken off the oldest', () {
    final book = OweBook.of(
      bills: [
        bill('a', 1000, 100),
        bill('a', 500, 40),
        bill('a', 70, 3),
        bill('b', 30, 31),
      ],
      khatas: [
        khata('a', kept: 1100),
        khata('b', old: 200),
        khata('c', old: 60, oldDate: day(70)),
      ],
      now: now,
    );
    final ages = agesOf(book.people, now: now);
    expect(ages, {
      DebtAge.month: 70,
      DebtAge.twoMonths: 400 + 30,
      DebtAge.threeMonths: 60,
      DebtAge.older: 200,
    });
    expect(ages.values.fold(0.0, (a, b) => a + b), book.total);
  });

  test('what came in today, and who is next', () {
    ReceiptModel slip(
      String id,
      double amount, {
      DateTime? at,
      KhataSide side = KhataSide.customer,
      ReceiptKind kind = ReceiptKind.taken,
      ReceiptState state = ReceiptState.ok,
    }) => ReceiptModel(
      id: id,
      side: side,
      kind: kind,
      state: state,
      partyId: 'ravi',
      partyName: 'Ravi',
      date: at ?? now,
      createdAt: at ?? now,
      amount: amount,
    );
    expect(
      cameInOn(now, [
        slip('a', 5000),
        slip('b', 33.5, at: day(0)),
        slip('yesterday', 700, at: day(1)),
        slip('to a supplier', 900, side: KhataSide.supplier),
        slip('given back', 50, kind: ReceiptKind.givenBack),
        slip('wrong', 80, state: ReceiptState.values.last),
      ]),
      5033.5,
    );
    expect(cameInWords('₹5,033', 6), '₹5,033 came in today. 6 more to ask.');
    expect(cameInWords('₹5,033', 1), '₹5,033 came in today. 1 more to ask.');
    expect(cameInWords('₹5,033', 0), endsWith('Nobody else is left to ask.'));
  });
}
