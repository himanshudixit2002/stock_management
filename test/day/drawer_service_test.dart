import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/day_closing_model.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/money_move_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/drawer_service.dart';
import 'package:stock_management/services/unsent_changes.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

void main() {
  setUpAll(setupFirebaseForTests);
  final evening = DateTime(2026, 12, 25, 21, 40);
  late ExactFirestore db;
  late DrawerService service;
  setUp(() {
    db = ExactFirestore();
    service = DrawerService(firestore: db, companyId: 'c1');
  });
  CollectionReference<Map<String, dynamic>> shop(String name) =>
      db.collection('companies').doc('c1').collection(name);

  DrawerMove note(String id, double amount, {DateTime? at}) => DrawerMove(
    id: '${DrawerMove.idPrefix}$id',
    kind: amount > 0 ? DrawerMoveKind.change : DrawerMoveKind.home,
    amount: amount,
    at: at ?? evening,
    by: 'u',
    byName: 'Ravi',
  );

  test('shifts, notes, closed days and locks do not get into each other\'s '
      'lists', () async {
    await shop('registerSessions')
        .doc('shift')
        .set(
          RegisterSessionModel(
            id: 'shift',
            registerName: 'Main',
            openedAt: evening,
          ).toMap(),
        );
    await shop(
      'registerSessions',
    ).doc('lock_main').set({'docType': 'lock', 'openSessionId': 'shift'});
    await service.write(note('a', -4000));
    await service.write(note('old', -10, at: DateTime(2026, 11)));
    await service.closeDay(
      DayClosing(day: DateTime(2026, 12, 25), closedAt: evening, counted: 6340),
    );

    // The list an app from before today reads as well.
    final shifts = await DatabaseService.on(
      db,
      companyId: 'c1',
    ).getRegisterSessions().first;
    expect(shifts.map((s) => s.id), ['shift']);
    final notes = await service.notes(from: DateTime(2026, 12)).first;
    expect(notes.map((n) => n.id), ['cash_a']);
    final days = await service.closings().first;
    expect(days.map((d) => d.counted), [6340]);
  });

  test('a closed day is read as it was written', () async {
    final closing = DayClosing(
      day: DateTime(2026, 12, 25),
      closedAt: evening,
      closedBy: 'u',
      closedByName: 'Sunil',
      countedSince: evening.subtract(const Duration(days: 1)),
      start: 2000,
      counted: 6340,
      shouldBe: 6350,
      stays: 2000,
      lines: const [DrawerLine(MoneyFor.bill, 4350, 12)],
      pad: const {500: 12, 10: 34},
      notHere: const ['p1'],
      why: 'Nobody knows',
      sold: 18240,
      bills: 63,
      onCredit: 1250,
      ways: const {'cash': 9310, 'upi': 7680},
      bring: const [10, 20],
      note: 'Rain',
      earlier: [DrawerCount(counted: 6000, at: evening, by: 'Ravi')],
    );
    await service.closeDay(closing);
    final again = (await service.closingOf(DateTime(2026, 12, 25)))!;
    expect(again.toMap(), closing.toMap());
    expect(again.gap, -10);
    expect(again.pad, {500: 12, 10: 34});
    expect(again.earlier.single.by, 'Ravi');
    expect(await service.closingOf(DateTime(2026, 12, 24)), isNull);
  });

  test(
    'a line about a day does not close it, and closing keeps the line',
    () async {
      final day = DateTime(2026, 12, 25);
      await service.writeNote(day, 'Fair');
      final open = (await service.closingOf(day))!;
      expect((open.isClosed, open.note), (false, 'Fair'));
      await service.closeDay(
        DayClosing(day: day, closedAt: evening, note: open.note),
      );
      final closed = (await service.closingOf(day))!;
      expect(
        (closed.isClosed, closed.isCounted, closed.note),
        (true, false, 'Fair'),
      );
    },
  );

  test('a paper from an older or newer app is read as far as it goes', () {
    expect(DayClosing.fromMap(const {}), isNull);
    expect(DayClosing.fromMap(const {'day': 'tomorrow'}), isNull);
    final odd = DayClosing.fromMap(const {
      'day': '2026-12-25',
      'lines': [
        {'what': 'gift', 'amount': 5},
        'x',
      ],
      'pad': {'500': 2, 'x': 1},
      'bring': ['10', 20],
      'counted': 'many',
    })!;
    expect(odd.lines, isEmpty);
    expect(odd.pad, {500: 2});
    expect(odd.bring, [20]);
    expect(odd.counted, isNull);
    expect(DrawerMove.fromMap(const {'kind': 'gift'}, 'x'), isNull);
  });

  group('a payment under the wrong way', () {
    Future<void> bill() => shop('invoices').doc('b').set({
      'invoiceNumber': 'INV-213',
      'grandTotal': 500.0,
      'amountPaid': 500.0,
      'payments': [
        {'id': 'p1', 'amount': 340.0, 'method': 'upi', 'notes': 'x'},
        {'id': 'p2', 'amount': 160.0, 'method': 'cash'},
      ],
    });
    Future<void> change(String id) => service.changeWay(
      billId: 'b',
      paymentId: id,
      way: 'cash',
      by: 'u',
      byName: 'Sunil',
    );
    Future<List<Object?>> ways() async {
      final data = (await shop('invoices').doc('b').get()).data()!;
      return [for (final p in data['payments'] as List) p['method']];
    }

    test('is put right, and everything else stays', () async {
      await bill();
      await change('p1');
      expect(await ways(), ['cash', 'cash']);
      final data = (await shop('invoices').doc('b').get()).data()!;
      expect((data['payments'] as List).first['notes'], 'x');
      expect(data['amountPaid'], 500);
      final log = (await shop('auditLogs').get()).docs.single.data();
      expect(log['action'], 'payment_way_changed');
      expect(log['changes'], {
        'amount': 340.0,
        'before': 'upi',
        'after': 'cash',
      });
    });

    test('pressed twice changes nothing more', () async {
      await bill();
      await change('p1');
      await change('p1');
      expect((await shop('auditLogs').get()).docs, hasLength(1));
    });

    test('keeps a payment another phone adds in the same moment', () async {
      await bill();
      db.meanwhile = () => shop('invoices').doc('b').update({
        'payments': FieldValue.arrayUnion([
          {'id': 'p3', 'amount': 1.0, 'method': 'card'},
        ]),
      });
      await change('p1');
      expect(await ways(), ['cash', 'cash', 'card']);
    });

    test('says so when it is gone', () async {
      await bill();
      expect(() => change('p9'), throwsA(isA<DrawerException>()));
    });
  });

  group('the provider', () {
    late ShopDayProvider day;
    setUp(() {
      UnsentChanges.instance.reset();
      day = ShopDayProvider(
        serviceFor: (id) => DrawerService(firestore: db, companyId: id),
      );
    });

    test('shows a helper their own notes, and takes one back', () async {
      day.ensureLoaded(companyId: 'c1', mayRead: false);
      expect(day.hasLoaded, isTrue);
      final tea = note('tea', -50);
      expect(await day.write(tea), isTrue);
      expect(day.notes.map((n) => n.id), ['cash_tea']);
      expect((await shop('registerSessions').get()).docs, hasLength(1));
      expect(await day.takeBack(tea), isTrue);
      expect(day.notes, isEmpty);
      expect((await shop('registerSessions').get()).docs, isEmpty);
    });

    test('brings what suppliers got before the days it listens to', () async {
      DrawerMove paid(String id, int daysAgo) => DrawerMove(
        id: '${DrawerMove.idPrefix}$id',
        kind: DrawerMoveKind.supplier,
        amount: -500,
        at: DateTime.now().subtract(Duration(days: daysAgo)),
        supplierName: 'Amul',
      );
      await service.write(paid('new', 3));
      await service.write(paid('old', 90));
      await service.write(paid('older', 400));
      await service.write(
        note(
          'home',
          -900,
          at: DateTime.now().subtract(const Duration(days: 90)),
        ),
      );
      // Whoever may not read the shifts asks for nothing.
      day.ensureLoaded(companyId: 'c1', mayRead: false);
      await day.loadPaidBefore();
      expect(day.paidBefore, isEmpty);

      day.ensureLoaded(companyId: 'c1', mayRead: true);
      await pumpEventQueue();
      await day.loadPaidBefore();
      expect(day.notes.map((n) => n.id), ['cash_new']);
      expect(
        day.paidBefore.map((n) => n.id),
        unorderedEquals(['cash_old', 'cash_older']),
      );
      day.reset();
      expect(day.paidBefore, isEmpty);
    });

    test('an expense at the counter is one expense, from the drawer', () async {
      day.ensureLoaded(companyId: 'c1', mayRead: false);
      final tea = ExpenseModel(
        id: day.newExpenseId(),
        customCategory: 'Tea',
        amount: 50,
        status: ExpenseStatus.paid,
        paymentMethod: 'cash',
        expenseDate: evening,
        paidAt: evening,
        fromDrawer: true,
        createdBy: 'u',
        createdAt: evening,
        updatedAt: evening,
      );
      await day.writeExpense(tea);
      await day.writeExpense(tea);
      final saved = (await shop('expenses').get()).docs.single;
      expect(saved.id, tea.id);
      expect(saved.data()['fromDrawer'], isTrue);
      expect(ExpenseModel.fromMap(saved.data(), saved.id).total, 50);
      expect(day.knownExpenses, hasLength(1));
    });

    test(
      'knows what others paid out of the drawer, and nothing else',
      () async {
        ExpenseModel paid(String id, {bool? fromDrawer, int daysAgo = 0}) {
          final at = DateTime.now().subtract(Duration(days: daysAgo));
          return ExpenseModel(
            id: id,
            customCategory: id,
            amount: 50,
            status: ExpenseStatus.paid,
            paymentMethod: 'cash',
            expenseDate: at,
            paidAt: at,
            fromDrawer: fromDrawer,
            createdBy: 'other',
            createdAt: at,
            updatedAt: at,
          );
        }

        for (final e in [
          paid('tea', fromDrawer: true),
          paid('auto', fromDrawer: true, daysAgo: 3),
          paid('old', fromDrawer: true, daysAgo: 200),
          paid('pocket', fromDrawer: false),
          paid('rent'),
        ]) {
          await service.writeExpense(e);
        }
        // Nobody asked yet, and somebody without the drawer never does.
        day.ensureLoaded(companyId: 'c1', mayRead: false);
        day.askWhatWasPaidOut();
        await pumpEventQueue();
        expect(day.knownExpenses, isEmpty);
        expect(day.knowsWhatWasPaidOut, isFalse);

        day.ensureLoaded(companyId: 'c1', mayRead: true);
        day.askWhatWasPaidOut();
        day.askWhatWasPaidOut();
        expect(day.hasLoaded, isFalse);
        await pumpEventQueue();
        expect(day.hasLoaded, isTrue);
        expect(day.knowsWhatWasPaidOut, isTrue);
        expect(day.knownExpenses.map((e) => e.id), ['tea', 'auto']);
        // Written here, it is there once.
        await day.writeExpense(paid('bags', fromDrawer: true));
        await pumpEventQueue();
        expect(day.knownExpenses.map((e) => e.id), hasLength(3));
        expect(await day.takeBackExpense('bags'), isTrue);
        await pumpEventQueue();
        expect(day.knownExpenses, hasLength(2));
      },
    );

    test('knows the last evening that was counted', () async {
      await service.closeDay(
        DayClosing(
          day: DateTime(2026, 12, 23),
          closedAt: evening.subtract(const Duration(days: 2)),
          counted: 500,
          stays: 300,
        ),
      );
      await service.closeDay(
        DayClosing(day: DateTime(2026, 12, 24), closedAt: evening),
      );
      day.ensureLoaded(companyId: 'c1', mayRead: true);
      await pumpEventQueue();
      expect(day.hasLoaded, isTrue);
      expect(day.lastCount!.stays, 300);
      expect(day.closingOf(DateTime(2026, 12, 24))!.isCounted, isFalse);
      expect(day.closingOf(DateTime(2026, 12, 25)), isNull);
    });
  });

  group('closing a shift', () {
    Future<DatabaseService> open() async {
      final base = DatabaseService.on(db, companyId: 'c1');
      await base.openRegisterSession(
        registerName: 'दुकान',
        openingFloat: 2000,
        userId: 'u',
        userName: 'Asha',
      );
      return base;
    }

    Future<void> close(
      DatabaseService base,
      RegisterSessionModel shift, {
      bool offline = false,
    }) => base.closeRegisterSession(
      session: shift.copyWith(
        lines: const [DrawerLine(MoneyFor.bill, 300, 2)],
        pad: const {100: 23},
      ),
      countedCash: 2300,
      expectedCash: 2300,
      takingsByMethod: const {'cash': 300},
      invoiceCount: 2,
      salesTotal: 300,
      userId: 'u',
      userName: 'Asha',
      withoutInternet: offline,
    );

    test('keeps the lines and the notes with it', () async {
      final base = await open();
      await close(base, (await base.getRegisterSessions().first).single);
      final shift = (await base.getRegisterSessions().first).single;
      expect(shift.isOpen, isFalse);
      expect(shift.lines.single.amount, 300);
      expect(shift.pad, {100: 23});
    });

    test(
      'works without internet, and the counter opens again after it',
      () async {
        final base = await open();
        await close(
          base,
          (await base.getRegisterSessions().first).single,
          offline: true,
        );
        final shift = (await base.getRegisterSessions().first).single;
        expect(shift.isOpen, isFalse);
        // The lock still points to the closed shift, and stops nobody.
        await base.openRegisterSession(
          registerName: 'दुकान',
          openingFloat: 100,
          userId: 'u2',
          userName: 'Ravi',
        );
        expect(await base.getRegisterSessions().first, hasLength(2));
      },
    );

    test('two counters with names in Hindi open side by side', () async {
      final base = await open();
      await base.openRegisterSession(
        registerName: 'गोदाम',
        openingFloat: 100,
        userId: 'u2',
        userName: 'Ravi',
      );
      expect(await base.getRegisterSessions().first, hasLength(2));
      await expectLater(
        base.openRegisterSession(
          registerName: 'दुकान',
          openingFloat: 100,
          userId: 'u3',
          userName: 'Sita',
        ),
        throwsException,
      );
    });
  });
}
