import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/services/data_health_service.dart';
import 'package:stock_management/services/day_book_service.dart';
import 'package:stock_management/services/payment_lines.dart';
import 'package:stock_management/services/shop_money.dart';
import 'package:stock_management/utils/khata.dart';

/// One customer's money in a made-up shop. Next to what the app would show it
/// keeps its own simple count of what is owed and what lies in the drawer, in
/// paise. The two must agree after every single thing that happens.
class _Shop {
  _Shop(this.luck);

  final Random luck;
  var bills = <InvoiceModel>[];
  final notes = <InvoiceModel>[];
  var receipts = <ReceiptModel>[];
  var khata = const KhataModel(partyId: 'c');
  var now = DateTime(2026, 1, 1, 9);
  var _next = 0;

  /// The simple count.
  var owed = 0;
  var drawer = 0;
  var forgiven = 0;

  /// How often a slip was taken back whose kept part had paid another bill.
  static var reopenedLater = 0;

  /// How often goods came back for which something had been let go.
  static var letGoAgain = 0;

  String id() => 'x${_next++}';

  /// A single paisa left on a bill counts as paid, everywhere in the app.
  int get crumbs => bills
      .where(
        (b) =>
            toPaise(b.grandTotal) -
                toPaise(b.amountPaid) -
                toPaise(b.creditedAmount) ==
            1,
      )
      .length;
  int upTo(int paise) => 1 + luck.nextInt(paise);

  void sell({bool useKept = true}) {
    final total = upTo(200000);
    final bill = InvoiceModel(
      id: id(),
      invoiceNumber: 'INV-${bills.length + 1}',
      customerId: 'c',
      status: InvoiceStatus.sent,
      grandTotal: fromPaise(total),
      amountDue: fromPaise(total),
      invoiceDate: now,
      dueDate: now.add(Duration(days: luck.nextInt(3) * 7)),
      createdAt: now,
      updatedAt: now,
    );
    owed += total;
    final free = toPaise(khata.freeKept);
    if (!useKept || free == 0) {
      bills.add(bill);
      return;
    }
    // The counter uses what was given before.
    final used = min(free, total);
    bills.add(
      billAfter(
        bill,
        add: [
          PaymentRecord(
            id: id(),
            amount: fromPaise(used),
            date: now,
            method: MoneyWay.advance,
          ),
        ],
        now: now,
      ),
    );
    khata = _khata(kept: toPaise(khata.kept) - used);
  }

  void take({
    required int given,
    bool twoWays = false,
    int letGo = 0,
    String first = '',
    String keepFor = '',
  }) {
    final half = given ~/ 2;
    final plan = planTake(
      draft: ReceiptModel(
        id: id(),
        partyId: 'c',
        date: now,
        createdAt: now,
        keepFor: keepFor,
        ways: twoWays
            ? [
                MoneyWay('cash', fromPaise(half)),
                MoneyWay('upi', fromPaise(given - half)),
              ]
            : [MoneyWay('cash', fromPaise(given))],
      ),
      bills: [
        for (final b in bills)
          if (b.outstanding > 0) b,
      ],
      khata: khata,
      letGo: fromPaise(letGo),
      first: first,
    );
    expect(
      plan.spread.before,
      owed - crumbs,
      reason: 'the slip says what was owed',
    );
    for (final (after, _) in plan.bills) {
      bills = [for (final b in bills) b.id == after.id ? after : b];
    }
    khata = _khata(
      oldLeft: plan.oldLeft,
      kept: plan.kept,
      keptFor: plan.keptFor,
    );
    receipts.add(plan.receipt);
    drawer += given;
    owed -= given - plan.spread.rounding + plan.spread.letGo;
    forgiven += plan.spread.letGo;
    expect(plan.spread.after, owed - crumbs, reason: 'and what is left');
    // Nothing of it got lost on the way.
    expect(
      toPaise(
        plan.receipt.spread.fold(0.0, (a, p) => a + p.paid) -
            plan.receipt.usedKept +
            plan.receipt.kept +
            plan.receipt.rounding,
      ),
      given,
    );
  }

  /// What was kept goes on the bills that are open, without new money.
  void useKept() {
    if (toPaise(khata.freeKept) == 0 || owes(bills: bills) <= 0) return;
    take(given: 0);
    expect(receipts.last.kind, ReceiptKind.used);
  }

  /// True when it could be taken back.
  bool takeBack(ReceiptModel receipt) {
    final plan = planUndo(
      receipt: receipt,
      bills: bills,
      used: [
        for (final r in receipts)
          if (r.stands && r.kind == ReceiptKind.used) r,
      ],
      khata: khata,
      now: now,
    );
    if (plan.problem != null) return false;
    // Not what goods that came back have taken up already.
    var letGo = 0;
    for (final part in receipt.spread) {
      letGo += part.isOld
          ? toPaise(part.letGo)
          : toPaise(bills.firstWhere((b) => b.id == part.billId).letGoAmount) -
                toPaise(
                  plan.bills
                      .firstWhere((b) => b.bill.id == part.billId)
                      .bill
                      .letGoAmount,
                );
    }
    for (final after in plan.bills) {
      bills = [for (final b in bills) b.id == after.bill.id ? after.bill : b];
    }
    if (plan.bills.any(
      (b) => receipt.spread.every((p) => p.billId != b.bill.id),
    )) {
      reopenedLater++;
    }
    khata = _khata(
      oldLeft: plan.oldLeft,
      kept: plan.kept,
      keptFor: plan.keptFor,
    );
    receipts = [
      for (final r in receipts)
        if (r.id != receipt.id && plan.slips.every((s) => s.id != r.id))
          r
        else
          ReceiptModel.fromMap({
            ...r.toMap(),
            'state': ReceiptState.takenBack.name,
          }, r.id),
    ];
    final out = receipt.kind == ReceiptKind.givenBack;
    final amount = toPaise(receipt.amount);
    drawer += out ? amount : -amount;
    owed += out ? -amount : amount - toPaise(receipt.rounding) + letGo;
    if (!out) forgiven -= toPaise(receipt.letGo);
    return true;
  }

  /// As the counter takes goods back (sale_refund.dart): first off what is open,
  /// then what was let go is not let go any more, and the rest is handed out or
  /// stays for the next bill.
  void goodsComeBack() {
    int withThem(InvoiceModel b) =>
        toPaise(b.grandTotal) -
        toPaise(b.creditedAmount) +
        toPaise(b.letGoAmount);
    final open = [
      for (final b in bills)
        if (withThem(b) > 0) b,
    ];
    if (open.isEmpty) return;
    final bill = open[luck.nextInt(open.length)];
    final worth = luck.nextInt(3) == 0 ? withThem(bill) : upTo(withThem(bill));
    final letGoBack = max(
      0,
      toPaise(bill.letGoAmount) - (withThem(bill) - worth),
    );
    if (letGoBack > 0) letGoAgain++;
    final off = min(worth, toPaise(bill.outstanding));
    final back = worth - off - letGoBack;
    final keep = luck.nextBool();
    notes.add(
      InvoiceModel(
        id: id(),
        invoiceType: InvoiceType.creditNote,
        invoiceNumber: 'CN',
        customerId: 'c',
        status: InvoiceStatus.sent,
        grandTotal: fromPaise(worth),
        amountPaid: fromPaise(back),
        payments: [
          if (back > 0)
            PaymentRecord(
              id: id(),
              amount: fromPaise(back),
              date: now,
              method: keep ? MoneyWay.advance : 'cash',
            ),
        ],
        linkedSalesOrderId: bill.id,
        invoiceDate: now,
        dueDate: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final after = bill.copyWith(
      creditedAmount: fromPaise(
        toPaise(bill.creditedAmount) + worth - letGoBack,
      ),
      letGoAmount: fromPaise(toPaise(bill.letGoAmount) - letGoBack),
    );
    bills = [for (final b in bills) b.id == bill.id ? after : b];
    owed -= worth - letGoBack;
    if (keep) {
      khata = _khata(kept: toPaise(khata.kept) + back);
    } else {
      owed += back;
      drawer -= back;
    }
  }

  void setOld(int amount) {
    final next = planOldBalance(khata, fromPaise(amount));
    if (next == null) return;
    owed += amount - toPaise(khata.old);
    khata = KhataModel(
      partyId: 'c',
      old: fromPaise(amount),
      oldLeft: fromPaise(next.oldLeft),
      oldDate: khata.oldDate ?? DateTime(2025, 12, 31),
      kept: fromPaise(next.kept),
      keptFor: khata.keptFor,
    );
  }

  void giveBackKept() {
    final free = toPaise(khata.freeKept);
    if (free == 0) return;
    final amount = upTo(free);
    receipts.add(
      ReceiptModel(
        id: id(),
        partyId: 'c',
        kind: ReceiptKind.givenBack,
        amount: fromPaise(amount),
        ways: [MoneyWay('cash', fromPaise(amount))],
        date: now,
        createdAt: now,
      ),
    );
    khata = _khata(kept: toPaise(khata.kept) - amount);
    owed += amount;
    drawer -= amount;
  }

  /// A payment on one bill, as the app wrote it before there was a khata.
  void payOneBill() {
    final open = bills.where((b) => b.outstanding > 0).toList();
    if (open.isEmpty) return;
    final bill = open[luck.nextInt(open.length)];
    final amount = upTo(toPaise(bill.outstanding));
    final after = billAfter(
      bill,
      add: [
        PaymentRecord(
          id: 'old-${id()}',
          amount: fromPaise(amount),
          date: now,
          method: 'upi',
        ),
      ],
      now: now,
    );
    bills = [for (final b in bills) b.id == bill.id ? after : b];
    owed -= amount;
    drawer += amount;
  }

  /// Nothing that is right is called wrong.
  void checkHealth(String after) {
    final found = [
      for (final check in const DataHealthService().scan(
        products: const [],
        holds: const [],
        salesOrders: const [],
        invoices: [...bills, ...notes],
        khatas: [khata],
        slips: receipts,
      ))
        for (final f in check.findings) f.detail,
    ];
    expect(found, isEmpty, reason: after);
  }

  /// The list of payments, once more in the end: the same money as in the drawer,
  /// one line for each slip, and every day as the Day book has it.
  void checkPayments() {
    final papers = [...bills, ...notes];
    final lines = paymentLines(
      shopMoney(bills: papers, slips: receipts),
      slips: receipts,
    );
    final (came, went) = inAndOut(lines);
    expect(came - went, drawer);
    expect(
      lines.where((l) => l.slip != null).length,
      receipts
          .where((r) => r.stands && r.kind != ReceiptKind.used && r.amount > 0)
          .length,
    );
    final byDay = <DateTime, List<PaymentLine>>{};
    for (final line in lines) {
      (byDay[line.day] ??= []).add(line);
    }
    for (final MapEntry(key: day, value: lines) in byDay.entries) {
      final book = DayBookService.build(
        date: day,
        invoices: papers,
        expenses: const [],
        slips: receipts,
      );
      final (came, went) = inAndOut(lines);
      expect(
        (toPaise(book.totalInflow), toPaise(book.totalOutflow)),
        (came, went),
        reason: '$day',
      );
    }
  }

  KhataModel _khata({int? oldLeft, int? kept, Map<String, double>? keptFor}) =>
      KhataModel(
        partyId: 'c',
        old: khata.old,
        oldLeft: oldLeft == null ? khata.oldLeft : fromPaise(oldLeft),
        oldDate: khata.oldDate,
        kept: kept == null ? khata.kept : fromPaise(kept),
        keptFor: keptFor ?? khata.keptFor,
      );

  void check(String after) {
    final owed = this.owed - crumbs;
    expect(
      toPaise(owes(bills: bills, khata: khata)),
      owed,
      reason: after,
    );
    expect(khata.oldLeft, greaterThanOrEqualTo(0), reason: after);
    expect(
      khata.kept,
      greaterThanOrEqualTo(khata.keptForSlips - 0.001),
      reason: after,
    );

    final lines = khataLines(
      papers: [...bills, ...notes],
      receipts: receipts,
      khata: khata,
    );
    expect(lines.lastOrNull?.left ?? 0, owed, reason: 'the page, $after');
    expect(
      lines.where((l) => l.kind == KhataLineKind.forward),
      isEmpty,
      reason: 'every rupee has its line, $after',
    );
    expect(
      [
        for (final l in lines)
          if (l.kind == KhataLineKind.letGo && !l.struck) l.got,
      ].fold(0, (a, b) => a + b),
      forgiven,
      reason: after,
    );
    // Nobody reads of money that was never handed out.
    expect(
      [
        for (final l in lines)
          if (l.kind == KhataLineKind.moneyBack && !l.struck) l.gave,
      ].fold(0, (a, b) => a + b),
      [
        for (final n in notes)
          for (final p in n.payments)
            if (isNewMoney(p)) toPaise(p.amount),
        for (final r in receipts)
          if (r.stands && r.kind == ReceiptKind.givenBack) toPaise(r.amount),
      ].fold(0, (a, b) => a + b),
      reason: after,
    );
    // One "Take money" is one line, however many bills it paid.
    expect(
      lines.where((l) => l.kind == KhataLineKind.money && l.receipt != null),
      hasLength(
        receipts
            .where((r) => r.kind == ReceiptKind.taken && r.amount > 0)
            .length,
      ),
      reason: after,
    );

    var cash = 0;
    for (final b in bills) {
      for (final p in b.payments) {
        if (isNewMoney(p)) cash += toPaise(p.amount);
      }
    }
    for (final n in notes) {
      for (final p in n.payments) {
        if (isNewMoney(p)) cash -= toPaise(p.amount);
      }
    }
    for (final m in moneyOffBills(receipts)) {
      cash += toPaise(m.amount);
    }
    expect(cash, drawer, reason: 'the day book, $after');

    final book = OweBook.of(bills: bills, khatas: [khata], now: now);
    expect(toPaise(book.of('c')), owed, reason: after);
    expect(toPaise(book.total), max(0, owed), reason: after);
    expect(toPaise(book.held), max(0, -owed), reason: after);

    for (final perPage in [1, 4, 16]) {
      final pages = khataPages(lines, perPage: perPage);
      expect(pages.expand((p) => p.lines).length, lines.length);
      for (final (i, page) in pages.indexed) {
        expect(page.forward, i == 0 ? null : pages[i - 1].lines.last.left);
      }
    }
  }
}

void main() {
  test('where both agreed, a new page begins', () {
    KhataLine at(int day, int left) => KhataLine(
      at: DateTime(2026, 3, day),
      kind: KhataLineKind.bill,
      left: left,
    );
    final lines = [for (var d = 1; d <= 6; d++) at(d, d * 100)];
    List<String> cut(DateTime? matched, {int perPage = 4}) => [
      for (final page in khataPages(lines, perPage: perPage, matched: matched))
        '${page.lines.map((l) => l.at.day).join(' ')}'
            '|${page.forward ?? '-'}${page.isAgreed ? ' agreed' : ''}',
    ];
    expect(cut(null), ['1 2 3 4|-', '5 6|400']);
    // In the middle of a page, at the end of one, and in a long khata.
    expect(cut(DateTime(2026, 3, 2, 12)), ['1 2|-', '3 4 5 6|200 agreed']);
    expect(cut(DateTime(2026, 3, 4, 12)), ['1 2 3 4|-', '5 6|400 agreed']);
    expect(cut(DateTime(2026, 3, 3, 12), perPage: 2), [
      '1 2|-',
      '3|200',
      '4 5|300 agreed',
      '6|500',
    ]);
    // Just now: nothing stands on it yet.
    expect(cut(DateTime(2026, 3, 7)), ['1 2 3 4|-', '5 6|400', '|600 agreed']);
    // Before the first line there was nothing to agree on.
    expect(cut(DateTime(2026, 2)), ['1 2 3 4|-', '5 6|400']);
    expect(
      khataPages(const [], matched: DateTime(2026)).single.isAgreed,
      isFalse,
    );
  });

  test('20,000 made-up shops: the page, the debt and the drawer agree', () {
    final luck = Random(7);
    var steps = 0, takenBack = 0, refused = 0;
    for (var i = 0; i < 20000; i++) {
      final shop = _Shop(luck);
      if (luck.nextBool()) shop.setOld(shop.upTo(300000));
      for (var n = 1 + luck.nextInt(14); n > 0; n--) {
        shop.now = shop.now.add(Duration(hours: luck.nextInt(60)));
        steps++;
        final what = luck.nextInt(100);
        final String did;
        if (what < 38) {
          did = 'a sale';
          shop.sell(useKept: luck.nextInt(5) > 0);
        } else if (what < 66) {
          did = 'money taken';
          shop.take(
            given: shop.upTo(250000) + 1,
            twoWays: luck.nextInt(3) == 0,
            letGo: luck.nextInt(4) == 0 ? shop.upTo(9000) : 0,
            first: luck.nextInt(3) == 0 && shop.bills.isNotEmpty
                ? shop.bills[luck.nextInt(shop.bills.length)].id
                : '',
          );
        } else if (what < 70) {
          did = 'a deposit for a name slip';
          shop.take(given: shop.upTo(50000), keepFor: 'slip${luck.nextInt(2)}');
        } else if (what < 82) {
          did = 'a slip taken back';
          final standing = shop.receipts.where((r) => r.stands).toList();
          if (standing.isEmpty) continue;
          shop.takeBack(standing[luck.nextInt(standing.length)])
              ? takenBack++
              : refused++;
        } else if (what < 90) {
          did = 'goods back';
          shop.goodsComeBack();
        } else if (what < 93) {
          did = 'the old balance set again';
          shop.setOld(luck.nextInt(400000) - 100000);
        } else if (what < 96) {
          did = 'kept money given back';
          shop.giveBackKept();
        } else if (what < 98) {
          did = 'kept money used for open bills';
          shop.useKept();
        } else {
          did = 'a payment on one bill';
          shop.payOneBill();
        }
        shop.check('shop $i, after $did');
      }
      if (i % 4 == 0) shop.checkPayments();
      if (i % 4 == 1) shop.checkHealth('shop $i');
    }
    // Enough of each, or the test has gone blind.
    expect(steps, greaterThan(100000));
    expect(takenBack, greaterThan(3000));
    expect(refused, greaterThan(100));
    expect(_Shop.reopenedLater, greaterThan(300));
    expect(_Shop.letGoAgain, greaterThan(50));
  });
}
