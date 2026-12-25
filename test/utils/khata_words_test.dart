import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/services/billing_pdf_service.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/utils/khata_words.dart';
import 'package:stock_management/utils/statement_days.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

void main() {
  final now = DateTime(2026, 12, 25, 18);
  const bs = BillingSettings(businessName: 'Verma Kirana', upiId: 'verma@upi');
  const words = KhataWords(KhataSide.customer, '₹');

  InvoiceModel bill(
    String id,
    double total,
    DateTime day, {
    double paid = 0,
    List<(String, int)> goods = const [('Rice', 10), ('Oil', 1), ('Atta', 2)],
    String took = '',
  }) => InvoiceModel(
    id: id,
    invoiceNumber: id,
    customerId: 'sharma',
    customerName: 'Sharma ji',
    status: paid > 0 ? InvoiceStatus.partiallyPaid : InvoiceStatus.sent,
    collectedBy: took,
    items: [
      for (final (name, many) in goods)
        InvoiceItem(productId: '', productName: name, quantity: many),
    ],
    grandTotal: total,
    amountPaid: paid,
    amountDue: total - paid,
    payments: [
      if (paid > 0)
        PaymentRecord(id: 'p', amount: paid, date: day, method: 'upi'),
    ],
    invoiceDate: day,
    dueDate: day,
    createdAt: day,
    updatedAt: day,
  );

  ReceiptModel slip({
    double before = 3650,
    double after = 1650,
    double amount = 2000,
    double letGo = 0,
    List<MoneyWay> ways = const [MoneyWay('cash', 2000)],
  }) => ReceiptModel(
    id: 'r1',
    partyId: 'sharma',
    partyName: 'Sharma ji',
    amount: amount,
    ways: ways,
    spread: [if (letGo > 0) ReceiptPart(billId: '1', letGo: letGo)],
    owedBefore: before,
    owedAfter: after,
    takenByName: 'Raju',
    date: now,
    createdAt: now,
  );

  test('goods that went back on no bill stand in words, and in no column', () {
    const theirs = KhataWords(KhataSide.supplier, '₹');
    final note = bill(
      'DN-1',
      315,
      DateTime(2026, 12, 18),
      goods: const [('Peanuts', 10)],
    ).copyWith(invoiceType: InvoiceType.debitNote);
    final lines = khataLines(
      papers: [
        bill(
          'PUR-8',
          3024,
          DateTime(2026, 12, 16),
        ).copyWith(invoiceType: InvoiceType.purchase),
        note,
      ],
    );
    expect(theirs.title(lines.last), 'Goods went back');
    expect(
      theirs.detail(lines.last, now: now),
      '18 Dec. Peanuts ×10. ₹315, on no bill, so not counted',
    );
    // A figure in the column would ask why "Left" stays the same.
    expect((lines.last.got, lines.last.gave), (0, 0));
    expect(lines.last.left, lines.first.left);

    // What was given for them does stand there, and is given back below it.
    final paid = khataLines(
      papers: [
        note.copyWith(
          payments: [
            PaymentRecord(
              id: 'p',
              amount: 315,
              date: DateTime(2026, 12, 18),
              method: 'cash',
            ),
          ],
        ),
      ],
    );
    expect(
      [for (final l in paid) (l.got, l.gave, l.loose)],
      [(31500, 0, 0), (0, 31500, 0)],
    );
    expect(paid.last.left, 0);
  });

  test('one visit is one line: what it was, how it was paid, who took it', () {
    final lines = khataLines(
      papers: [
        bill('101', 800, DateTime(2026, 11, 3), paid: 300, took: 'Ramu'),
        bill('102', 40, DateTime(2025, 12, 3), goods: const []),
      ],
    );
    expect(lines, hasLength(2));
    expect(words.title(lines.last), 'Bill 101');
    expect(
      words.detail(lines.last, now: now),
      '3 Nov, UPI. Ramu took it. Rice ×10, Oil +1',
    );
    // Last year has its year.
    expect(words.detail(lines.first, now: now), '3 Dec 2025');
    expect(
      words.spoken(lines.last),
      contains('You gave ₹800. You got ₹300. Left ₹540'),
    );
  });

  test('for a supplier the words turn round', () {
    const theirs = KhataWords(KhataSide.supplier, '₹');
    expect(
      (words.gave, words.got, words.take),
      ('You gave', 'You got', 'Take money'),
    );
    expect(
      (theirs.gave, theirs.got, theirs.take),
      ('You took', 'You paid', 'Pay'),
    );
    expect(theirs.balanceLabel(100), 'You have to pay');
    expect(words.balanceLabel(-100), 'You hold for them');
    expect(words.balanceLabel(0), 'All clear');
  });

  test('ways of paying in words', () {
    expect(waysOf(['cash', 'upi']), 'Cash and UPI');
    expect(waysOf(['cash', 'upi', 'cash', 'cheque']), 'Cash, UPI and Cheque');
    expect(waysOf([MoneyWay.advance]), 'Given before');
    expect(waysOf([]), '');
  });

  test('the slip in the chat: got, before, now', () {
    expect(slipMessage(slip(), bs), '''
Namaste Sharma ji, this is Verma Kirana.
We got ₹2,000 (Cash, 25 Dec).
It was ₹3,650, now ₹1,650 is left.
Thank you!''');
    expect(
      slipMessage(slip(), bs, language: WhatsAppShareLanguage.hinglish),
      contains('Pehle ₹3,650 the, ab ₹1,650 baaki hain.'),
    );
    expect(
      slipMessage(slip(before: 2000, after: 0), bs),
      contains('Your khata is clear.'),
    );
    expect(
      slipMessage(slip(before: 1800, after: -200), bs),
      contains('we hold ₹200 for you'),
    );
    expect(
      slipMessage(slip(before: 2018, after: 0, letGo: 18), bs),
      contains('We let ₹18 go.'),
    );
  });

  test(
    'the khata as text: the last lines, what was before them, how to pay',
    () {
      final lines = khataLines(
        papers: [
          for (var i = 1; i <= 15; i++) bill('$i', 100, DateTime(2026, 11, i)),
        ],
      );
      final text = khataMessage(name: 'Sharma ji', lines: lines, bs: bs);
      expect(text, contains('From before: ₹300'));
      expect(text, isNot(contains('Bill 3 ')));
      expect(text, contains('4 Nov  Bill 4  ₹100'));
      expect(text, contains('Left to pay: ₹1,500'));
      expect(text, contains('UPI: verma@upi'));
      final clear = khataMessage(name: 'Sharma ji', lines: const [], bs: bs);
      expect(clear, contains('All clear.'));
      expect(clear, isNot(contains('UPI')));
    },
  );

  test('an old book without a day has none in the chat and on paper', () {
    for (final day in [null, DateTime(2026, 11, 1)]) {
      final khata = KhataModel(
        partyId: 'sharma',
        old: 900,
        oldLeft: 900,
        oldDate: day,
      );
      final lines = khataLines(
        papers: [bill('7', 100, DateTime(2026, 12, 15))],
        khata: khata,
      );
      final text = khataMessage(
        name: 'Sharma ji',
        lines: lines,
        bs: bs,
        khata: khata,
      ).split('\n');
      expect(
        text,
        contains('${day == null ? '' : '1 Nov  '}Old balance  ₹900'),
      );
      expect(text, contains('15 Dec  Bill 7  ₹100'));
      final from = DateTime(2000);
      final rows = BillingPdfService.statementRows(
        StatementDays.of(lines, from: from, to: DateTime(2026, 12, 31)),
        from,
        words,
      );
      expect(rows.first.first, day == null ? '' : isNotEmpty);
      expect(rows.first[1], 'Old balance');
    }
  });

  test('nobody is he or she, and no advert stands under a request', () {
    final texts = [
      for (final language in WhatsAppShareLanguage.values) ...[
        slipMessage(slip(), bs, language: language),
        slipMessage(slip(after: -5), bs, language: language),
        khataMessage(
          name: 'Sharma ji',
          lines: khataLines(papers: [bill('1', 5, now)]),
          bs: bs,
          language: language,
        ),
        WhatsAppShare.buildCustomerReminderMessage(
          customerName: 'Sharma ji',
          totalDue: 1650,
          bs: bs,
          language: language,
        ),
      ],
    ];
    for (final text in texts) {
      expect(text, isNot(matches(RegExp(r'\b(he|she|him|her|his|sir)\b'))));
      expect(text, isNot(contains('http')));
      expect(text.toLowerCase(), isNot(contains('smartshelf')));
    }
  });
}
