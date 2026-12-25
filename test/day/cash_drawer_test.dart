import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/services/cash_drawer.dart';
import 'package:stock_management/services/register_tally_service.dart';
import 'package:stock_management/services/shop_money.dart';
import 'package:stock_management/utils/shop_bills.dart';

import 'day_test_app.dart';

DateTime _at(int hour, [int minute = 0, int daysAgo = 0]) =>
    DayShop.at(hour, minute, daysAgo);

RegisterSessionModel _shift(
  String id, {
  double start = 2000,
  DateTime? opened,
  DateTime? closed,
  String by = 'owner',
  String name = 'Main',
  List<CashMovement> movements = const [],
}) => RegisterSessionModel(
  id: id,
  registerName: name,
  openingFloat: start,
  openedBy: by,
  openedAt: opened ?? _at(9),
  closedAt: closed,
  status: closed == null
      ? RegisterSessionStatus.open
      : RegisterSessionStatus.closed,
  movements: movements,
);

ExpenseModel _tea(double amount, {DateTime? on, String way = 'cash'}) =>
    ExpenseModel(
      id: 'tea-$amount',
      customCategory: 'Tea',
      amount: amount,
      status: ExpenseStatus.paid,
      paymentMethod: way,
      expenseDate: on ?? _at(16),
      paidAt: on ?? _at(16),
      createdAt: _at(16),
      updatedAt: _at(16),
    );

/// The evening of the study: the drawer said 450 too much, and nothing was wrong.
List<InvoiceModel> _evening({String shift = 's'}) => [
  DayShop.bill('INV-1', 4000, on: _at(11), shift: shift),
  // The helper's login knows nothing of the shift.
  DayShop.bill('INV-2', 300, on: _at(13), by: 'helper'),
  // From New invoice, which stamps no shift.
  DayShop.bill(
    'INV-3',
    500,
    on: _at(14),
    paidOn: _at(14, 30),
    customer: 'Sita',
  ),
  // Old credit of last week, paid today.
  DayShop.bill(
    'INV-0',
    1000,
    on: _at(12, 0, 6),
    ways: {'cash': 700},
    paidOn: _at(15),
    customer: 'Ramesh',
    shift: 'last-week',
  ),
  DayShop.bill(
    'PUR-1',
    5000,
    on: _at(10, 0, 3),
    ways: {'cash': 1000},
    paidOn: _at(17),
    customer: 'Gupta Traders',
    type: InvoiceType.purchase,
  ),
  DayShop.bill('CN-1', 100, on: _at(18), type: InvoiceType.creditNote),
];

RegisterTally _tally(
  RegisterSessionModel shift, {
  List<InvoiceModel>? bills,
  List<ExpenseModel>? expenses,
  List<DrawerMove> notes = const [],
  List<RegisterSessionModel>? all,
  List<ReceiptModel> slips = const [],
  Map<String, bool> told = const {},
}) => RegisterTallyService.tally(
  session: shift,
  invoices: bills ?? _evening(),
  expenses: expenses ?? [_tea(50)],
  notes: notes,
  all: all ?? [shift],
  slips: slips,
  told: told,
);

void main() {
  group('the evening', () {
    test('there is 6,350 in the drawer', () {
      final tally = _tally(_shift('s'));
      expect(tally.expectedCash, 6350);
      expect(
        {for (final l in tally.drawer!.lines) l.label: l.amount},
        {
          'Paid in cash': 4800,
          'Old credit paid': 700,
          'Given back': -100,
          'To suppliers': -1000,
          'Shop expenses': -50,
        },
      );
      expect(tally.cashTakings, 5400);
      expect(tally.movementTotal, -1050);
      // Three sales. The old bill was sold last week.
      expect((tally.invoiceCount, tally.salesTotal), (3, 4800));
      expect(tally.refundTotal, 100);
    });

    test('the lines always add up to it', () {
      final drawer = _tally(_shift('s')).drawer!;
      expect(
        drawer.start! + drawer.lines.fold(0.0, (sum, l) => sum + l.amount),
        drawer.shouldBe,
      );
    });

    test('UPI is not in the drawer, and is told beside it', () {
      final tally = _tally(
        _shift('s'),
        bills: [
          ..._evening(),
          DayShop.bill(
            'INV-9',
            900,
            on: _at(19),
            ways: {'upi': 600, 'cash': 300},
          ),
          DayShop.bill('INV-8', 80, on: _at(19), ways: {'card': 80}),
        ],
        expenses: [
          _tea(50),
          _tea(70, way: 'PhonePe'),
        ],
      );
      expect(tally.expectedCash, 6650);
      expect(tally.takingsByMethod, {'cash': 5700, 'upi': 600, 'card': 80});
      expect(tally.otherTakings, 680);
    });

    test('what was paid before the last count is in the last count', () {
      final tally = _tally(
        _shift('s'),
        bills: [
          ..._evening(),
          DayShop.bill('INV-7', 999, on: _at(8, 59)),
        ],
        expenses: [
          _tea(50),
          _tea(33, on: _at(8)),
        ],
      );
      expect(tally.expectedCash, 6350);
    });

    test(
      'drafts, cancelled bills and papers that are no bills bring nothing',
      () {
        final tally = _tally(
          _shift('s'),
          bills: [
            ..._evening(),
            DayShop.bill('D', 111).copyWith(status: InvoiceStatus.draft),
            DayShop.bill('C', 222).copyWith(status: InvoiceStatus.cancelled),
            DayShop.bill('P', 333, type: InvoiceType.proforma),
            DayShop.bill('DC', 444, type: InvoiceType.deliveryChallan),
          ],
        );
        expect(tally.expectedCash, 6350);
        expect(tally.invoiceCount, 3);
      },
    );

    test('money kept from before pays a bill and is no new money', () {
      final tally = _tally(
        _shift('s'),
        bills: [
          ..._evening(),
          DayShop.bill('INV-6', 250, on: _at(19), ways: {'advance': 250}),
        ],
      );
      expect(tally.expectedCash, 6350);
      expect(tally.takingsByMethod, {'cash': 5400});
    });

    test('cash from another pocket was never in it', () {
      final rent = _tea(8000).copyWith(id: 'rent', fromDrawer: false);
      expect(
        _tally(_shift('s'), expenses: [_tea(50), rent]).expectedCash,
        6350,
      );
    });
  });

  test(
    'a bill made without internet counts once, before and after it is sent',
    () {
      final offline = DayShop.bill('INV-5', 120, on: _at(20), by: 'helper');
      final waiting = [
        WaitingSale(id: offline.id, invoice: offline, reference: '', error: ''),
      ];
      final sent = _evening();
      double drawer(List<InvoiceModel> bills) =>
          _tally(_shift('s'), bills: bills).expectedCash;
      expect(drawer(withWaiting(sent, waiting)), 6470);
      // For a moment it is in both lists.
      expect(drawer(withWaiting([...sent, offline], waiting)), 6470);
      expect(drawer([...sent, offline]), 6470);
    },
  );

  group('a money slip of the khata', () {
    ReceiptModel slip(
      String id, {
      List<MoneyWay> ways = const [MoneyWay('cash', 1000)],
      List<MoneyWay> kept = const [],
      ReceiptKind kind = ReceiptKind.taken,
      ReceiptState state = ReceiptState.ok,
      KhataSide side = KhataSide.customer,
    }) => ReceiptModel(
      id: id,
      partyId: 'imran',
      partyName: 'Imran',
      side: side,
      kind: kind,
      date: _at(18, 30),
      ways: ways,
      keptWays: kept,
      state: state,
      takenBy: 'helper',
      createdAt: _at(18, 30),
    );

    test('is one piece of money, though it paid two bills', () {
      final paid = [
        for (final (i, sum) in const [(1, 600.0), (2, 400.0)])
          DayShop.bill(
            'OLD-$i',
            sum,
            on: _at(12, 0, 9),
            ways: const {},
          ).copyWith(
            payments: [
              PaymentRecord(
                id: ReceiptModel.paymentId('r1', i),
                amount: sum,
                date: _at(18, 30),
              ),
            ],
          ),
      ];
      RegisterTally tally(List<ReceiptModel> slips) =>
          _tally(_shift('s'), bills: [..._evening(), ...paid], slips: slips);
      final now = tally([slip('r1')]);
      expect(now.expectedCash, 7350);
      final old = now.drawer!.lines.firstWhere(
        (l) => l.what == MoneyFor.oldBill,
      );
      expect((old.amount, old.count), (1700, 2));
      // A slip this device does not know of yet: the payments on the bills count
      // until it comes.
      expect(tally([]).expectedCash, 7350);
    });

    test('what is kept for later is told apart, and every way counted', () {
      final tally = _tally(
        _shift('s'),
        slips: [
          slip(
            'r1',
            ways: const [MoneyWay('cash', 500), MoneyWay('upi', 200)],
            kept: const [MoneyWay('cash', 150)],
          ),
        ],
      );
      expect(tally.expectedCash, 6850);
      expect(tally.takingsByMethod, {'cash': 5900, 'upi': 200});
      expect(
        {for (final l in tally.drawer!.lines) l.label: l.amount},
        allOf(
          containsPair('Old credit paid', 1050),
          containsPair('Kept for customers', 150),
        ),
      );
    });

    test('counts nothing when it was taken back, bounced, or only used kept '
        'money', () {
      final tally = _tally(
        _shift('s'),
        slips: [
          slip('a', state: ReceiptState.takenBack),
          slip('b', state: ReceiptState.bounced),
          slip('c', kind: ReceiptKind.used),
        ],
      );
      expect(tally.expectedCash, 6350);
    });

    test('money given back goes out, and so does what a supplier gets', () {
      final tally = _tally(
        _shift('s'),
        slips: [
          slip('a', kind: ReceiptKind.givenBack),
          slip('b', side: KhataSide.supplier),
        ],
      );
      expect(tally.expectedCash, 4350);
      expect(
        {for (final l in tally.drawer!.lines) l.label: l.amount},
        allOf(
          containsPair('Kept for customers', -1000),
          containsPair('To suppliers', -2000),
        ),
      );
    });
  });

  group('two counters', () {
    final one = _shift('one', by: 'owner', name: 'Counter 1');
    final two = _shift('two', by: 'cashier', name: 'Counter 2', start: 500);
    final bills = [
      DayShop.bill('A', 1000, on: _at(11), shift: 'one'),
      DayShop.bill('B', 200, on: _at(11), shift: 'two', by: 'cashier'),
      // No stamp, but the person who opened a counter made it.
      DayShop.bill('C', 30, on: _at(12), by: 'cashier'),
      DayShop.bill('D', 4, on: _at(12), by: 'helper'),
    ];
    RegisterTally count(
      RegisterSessionModel shift, {
      List<RegisterSessionModel>? all,
      Map<String, bool> told = const {},
    }) => _tally(
      shift,
      bills: bills,
      expenses: [],
      all: all ?? [one, two],
      told: told,
    );

    test('each has its own cash, and asks where nobody can tell', () {
      expect(count(one).expectedCash, 3000);
      expect(count(two).expectedCash, 730);
      for (final shift in [one, two]) {
        expect(count(shift).drawer!.unsure.map((m) => m.title), ['D']);
      }
    });

    test('an answer puts it into one of them', () {
      expect(count(one, told: {'D-0': true}).expectedCash, 3004);
      final not = count(two, told: {'D-0': false});
      expect(not.expectedCash, 730);
      expect(not.drawer!.unsure, isEmpty);
      expect(not.drawer!.leftOut.map((m) => m.title), ['D']);
    });

    test('the second one closed at noon: after that there is one drawer', () {
      final gone = two.copyWith(
        status: RegisterSessionStatus.closed,
        closedAt: _at(11, 30),
      );
      final tally = count(one, all: [one, gone]);
      expect(tally.drawer!.unsure, isEmpty);
      expect(tally.expectedCash, 3034);
    });

    test('yesterday\'s shifts are not beside today\'s', () {
      final before = _shift(
        'y',
        by: 'cashier',
        name: 'Counter 2',
        opened: _at(9, 0, 1),
        closed: _at(21, 0, 1),
      );
      expect(count(one, all: [one, before]).drawer!.unsure, isEmpty);
    });
  });

  group('a payment with a day and no hour', () {
    final midnight = DateTime(2026, 12, 25);
    final paid = DayShop.bill(
      'INV-0',
      1000,
      on: _at(12, 0, 6),
      ways: {'cash': 700},
      paidOn: midnight,
    );

    test('is in the shift of that day, though that began at nine', () {
      final tally = _tally(_shift('s'), bills: [paid], expenses: []);
      expect(tally.expectedCash, 2700);
    });

    test('is not counted again by the second shift of the day', () {
      final first = _shift('s1', closed: _at(14));
      final second = _shift('s2', opened: _at(15), start: 100);
      double cash(RegisterSessionModel shift) => _tally(
        shift,
        bills: [paid],
        expenses: [],
        all: [first, second],
      ).expectedCash;
      expect(cash(first), 2700);
      expect(cash(second), 100);
    });
  });

  group('without shifts, from one evening to the next', () {
    // Counted yesterday at 21:10, and 1,000 stayed.
    CashDrawer drawer({
      double? start = 1000,
      List<DrawerMove> notes = const [],
      Map<String, bool> told = const {},
    }) => CashDrawer.of(
      DrawerSpan(since: _at(21, 10, 1), told: told),
      start: start,
      money: shopMoney(
        bills: [
          // After closing: it is in the next count.
          DayShop.bill('LATE', 60, on: _at(21, 40, 1)),
          DayShop.bill('BEFORE', 999, on: _at(21, 0, 1)),
          ..._evening(shift: ''),
        ],
        expenses: [_tea(50)],
        notes: notes,
      ),
    );

    test('everything since the last count is in it', () {
      expect(drawer().shouldBe, 1000 + 60 + 4350);
    });

    test('nobody knows what there should be before the first count', () {
      expect(drawer(start: null).shouldBe, isNull);
      expect(drawer(start: null).change, 4410);
    });

    test('home, bank, supplier and change are lines of their own', () {
      DrawerMove note(DrawerMoveKind kind, double amount) => DrawerMove(
        id: 'cash_${kind.name}',
        kind: kind,
        amount: amount,
        at: _at(20),
        supplierName: kind == DrawerMoveKind.supplier ? 'Sharma Oil' : '',
      );
      final now = drawer(
        notes: [
          note(DrawerMoveKind.home, -3000),
          note(DrawerMoveKind.bank, -500),
          note(DrawerMoveKind.supplier, -200),
          note(DrawerMoveKind.change, 100),
        ],
      );
      expect(now.shouldBe, 5410 - 3600);
      expect({
        for (final l in now.lines) l.label: l.amount,
      }, containsPair('To suppliers', -1200));
      expect(now.byWay, {'cash': 5460});
    });

    test('what was paid from another pocket can be left out', () {
      final supplier = _evening()[4].payments.single.id;
      final now = drawer(told: {supplier: false});
      expect(now.shouldBe, 5410 + 1000);
      expect(now.leftOut.single.who, 'Gupta Traders');
    });
  });

  test('a line is kept with the closing and read again', () {
    final lines = _tally(_shift('s')).drawer!.lines;
    final again = [for (final l in lines) DrawerLine.fromMap(l.toMap())!];
    expect(
      [for (final l in again) (l.what, l.amount, l.count)],
      [for (final l in lines) (l.what, l.amount, l.count)],
    );
    expect(DrawerLine.fromMap({'what': 'gift', 'amount': 5}), isNull);
    expect(DrawerLine.fromMap('no'), isNull);
  });

  test('paise do not run away', () {
    final bills = [
      for (var i = 0; i < 300; i++)
        DayShop.bill('B$i', 0.1, on: _at(10, i % 60)),
    ];
    final tally = _tally(_shift('s', start: 0), bills: bills, expenses: []);
    expect(tally.expectedCash, 30);
    expect(tally.salesTotal, 30);
  });
}
