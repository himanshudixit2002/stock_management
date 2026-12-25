import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/services/billing_pdf_service.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/utils/khata_words.dart';
import 'package:stock_management/utils/statement_days.dart';

void main() {
  InvoiceModel paper(
    String number,
    DateTime day,
    double total, {
    double paid = 0,
    DateTime? paidOn,
    double credited = 0,
    String of = '',
    InvoiceType type = InvoiceType.sales,
    InvoiceStatus status = InvoiceStatus.sent,
  }) => InvoiceModel(
    id: number,
    invoiceNumber: number,
    customerId: 'asha',
    invoiceType: type,
    status: status,
    items: [InvoiceItem(productId: '', productName: 'Rice', quantity: 2)],
    linkedSalesOrderId: of,
    grandTotal: total,
    amountPaid: paid,
    payments: [
      if (paid > 0)
        PaymentRecord(
          id: 'p$number',
          amount: paid,
          date: paidOn ?? day,
          method: 'cash',
        ),
    ],
    creditedAmount: credited,
    // As the app saves them: a draft too carries what it would ask for.
    amountDue: total - paid - credited,
    invoiceDate: day,
    dueDate: day,
    createdAt: day,
    updatedAt: day,
  );

  final from = DateTime(2026, 11, 25, 14, 30);
  final to = DateTime(2026, 12, 25);

  StatementDays days(
    List<InvoiceModel> papers, {
    KhataModel? khata,
    List<ReceiptModel> receipts = const [],
  }) {
    final all = khataLines(papers: papers, khata: khata, receipts: receipts);
    final made = StatementDays.of(all, from: from, to: to);
    expect(made.before + made.gave - made.got, made.left, reason: 'adds up');
    return made;
  }

  test('goods that came back are taken off once', () {
    // The screen said 1,000: 600 left on the bill, and the 400 of the credit
    // note once more.
    final made = days([
      paper('INV-1', DateTime(2026, 12, 1), 1000, credited: 400),
      paper(
        'CN-1',
        DateTime(2026, 12, 3),
        400,
        type: InvoiceType.creditNote,
        of: 'INV-1',
      ),
    ]);
    expect((made.gave, made.got, made.left), (100000, 40000, 60000));
  });

  test('older bills are still owed, and the old balance too', () {
    final made = days(
      [
        paper('INV-9', DateTime(2026, 12, 20), 200),
        paper('INV-1', DateTime(2026, 8, 2), 3500, paid: 500),
      ],
      khata: KhataModel(
        partyId: 'asha',
        old: 900,
        oldLeft: 900,
        oldDate: DateTime(2026, 7, 1),
      ),
    );
    expect(made.before, 390000);
    expect(made.left, 410000, reason: 'it said 200');
    expect(made.lines.single.bill!.invoiceNumber, 'INV-9');
  });

  test('money of these days for a bill from before them', () {
    final made = days([
      paper(
        'INV-1',
        DateTime(2026, 8, 2),
        3500,
        paid: 500,
        paidOn: DateTime(2026, 12, 2),
      ),
    ]);
    // It said 3,000 before and nothing in these days.
    expect((made.before, made.gave, made.got), (350000, 0, 50000));
    expect(made.left, 300000);
  });

  test('drafts and cancelled bills ask for nothing', () {
    final made = days([
      paper('D', DateTime(2026, 12, 1), 700, status: InvoiceStatus.draft),
      paper('X', DateTime(2026, 12, 1), 90, status: InvoiceStatus.cancelled),
      paper('INV-1', DateTime(2026, 12, 2), 50),
    ]);
    expect(made.left, 5000);
    // The cancelled one stands there, struck through. On paper it does not.
    expect(made.lines, hasLength(2));
    final rows = BillingPdfService.statementRows(
      made,
      from,
      const KhataWords(KhataSide.customer, '₹'),
    );
    expect(rows.single[1], 'Bill INV-1: Rice ×2');
  });

  test('a day is the whole day, the first and the last too', () {
    final made = days([
      // The page opens at half past two, 30 days back.
      paper('first morning', DateTime(2026, 11, 25, 8), 1),
      paper('last evening', DateTime(2026, 12, 25, 23, 59), 2),
      // A bill dated in the calendar has the midnight of its day.
      paper('day after', DateTime(2026, 12, 26), 4),
      paper('day before', DateTime(2026, 11, 24, 23, 59), 8),
    ]);
    expect(made.lines.map((l) => l.bill!.invoiceNumber), [
      'first morning',
      'last evening',
    ]);
    expect(made.before, 800);
    expect(made.left, 1100);
  });

  test('the paper says the same as the screen', () {
    final made = days([
      paper('INV-1', DateTime(2026, 8, 2), 3000),
      paper('INV-7', DateTime(2026, 12, 1), 1000, credited: 400, paid: 100),
      paper(
        'CN-1',
        DateTime(2026, 12, 3),
        400,
        type: InvoiceType.creditNote,
        of: 'INV-7',
      ),
      paper('D', DateTime(2026, 12, 4), 700, status: InvoiceStatus.draft),
    ]);
    final rows = BillingPdfService.statementRows(
      made,
      from,
      const KhataWords(KhataSide.customer, '₹'),
    );
    expect(rows, [
      ['Before 25 Nov 2026', 'From before', '', '', '₹3,000.00'],
      [
        '01 Dec 2026',
        'Bill INV-7: Rice ×2',
        '₹1,000.00',
        '₹100.00',
        '₹3,900.00',
      ],
      ['03 Dec 2026', 'Goods came back', '', '₹400.00', '₹3,500.00'],
    ]);
    expect(made.left, 350000);
  });
}
