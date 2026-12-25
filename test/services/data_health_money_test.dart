import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/services/data_health_service.dart';
import 'package:stock_management/utils/khata.dart';

void main() {
  test('an overpaid bill is described in the shop currency', () {
    final day = DateTime(2026);
    String detail(String symbol) => const DataHealthService()
        .scan(
          products: const [],
          holds: const [],
          salesOrders: const [],
          symbol: symbol,
          invoices: [
            InvoiceModel(
              id: 'i1',
              invoiceNumber: 'INV-1',
              customerId: 'c1',
              status: InvoiceStatus.paid,
              grandTotal: 328381.2,
              amountPaid: 328381.2,
              creditedAmount: 100000,
              invoiceDate: day,
              dueDate: day,
              createdAt: day,
              updatedAt: day,
            ),
          ],
        )
        .expand((check) => check.findings)
        .single
        .detail;

    expect(
      detail('₹'),
      'INV-1: ₹3,28,381.20 paid plus ₹1,00,000.00 credited against a total '
      'of ₹3,28,381.20.',
    );
    expect(detail(r'$'), contains(r'$328,381.20 paid plus $100,000.00'));
  });

  test('a refund is no mistake, and taking money twice still is', () {
    final day = DateTime(2026);
    InvoiceModel doc(
      String id, {
      double paid = 0,
      double credited = 0,
      InvoiceType type = InvoiceType.sales,
      String credits = '',
    }) => InvoiceModel(
      id: id,
      invoiceNumber: id,
      invoiceType: type,
      customerId: 'c1',
      status: InvoiceStatus.paid,
      grandTotal: type == InvoiceType.creditNote ? paid : 100,
      amountPaid: paid,
      creditedAmount: credited,
      payments: [if (paid > 0) PaymentRecord(id: 'p', amount: paid, date: day)],
      linkedSalesOrderId: credits,
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    );
    List<String> wrong(List<InvoiceModel> invoices) => const DataHealthService()
        .scan(
          products: const [],
          holds: const [],
          salesOrders: const [],
          invoices: invoices,
        )
        .expand((check) => check.findings)
        .map((f) => f.entityId)
        .toList();

    // Paid 100, 30 of goods came back, and 30 was handed back.
    expect(
      wrong([
        doc('a', paid: 100, credited: 30),
        doc('cn', paid: 30, type: InvoiceType.creditNote, credits: 'a'),
      ]),
      isEmpty,
    );
    // The same, but the 30 was never handed back.
    expect(
      wrong([
        doc('a', paid: 100, credited: 30),
        doc('cn', type: InvoiceType.creditNote, credits: 'a'),
      ]),
      ['a'],
    );
  });

  group('money slips', () {
    final day = DateTime(2026, 12, 25, 16);
    InvoiceModel bill(String id, double total) => InvoiceModel(
      id: id,
      invoiceNumber: 'INV-$id',
      customerId: 'sharma',
      customerName: 'Sharma ji',
      status: InvoiceStatus.sent,
      grandTotal: total,
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    );

    /// 1,247 for the old balance of 100 and two bills, with 3 let go.
    late TakePlan taken;
    late List<InvoiceModel> paid;
    late KhataModel book;
    setUp(() {
      final open = [bill('1', 800), bill('2', 350)];
      taken = planTake(
        draft: ReceiptModel(
          id: 'slip',
          partyId: 'sharma',
          partyName: 'Sharma ji',
          date: day,
          createdAt: day,
          ways: const [MoneyWay('cash', 1000), MoneyWay('upi', 247)],
        ),
        bills: open,
        khata: const KhataModel(partyId: 'sharma', old: 100, oldLeft: 100),
        letGo: 3,
      );
      paid = [for (final (after, _) in taken.bills) after];
      book = KhataModel(
        partyId: 'sharma',
        partyName: 'Sharma ji',
        old: 100,
        oldLeft: fromPaise(taken.oldLeft),
        kept: fromPaise(taken.kept),
      );
    });

    List<(String, String, String)> scan({
      List<InvoiceModel>? bills,
      List<ReceiptModel>? slips,
      List<KhataModel>? khatas,
    }) => [
      for (final check in const DataHealthService().scan(
        products: const [],
        holds: const [],
        salesOrders: const [],
        invoices: bills ?? paid,
        slips: slips ?? [taken.receipt],
        khatas: khatas ?? [book],
      ))
        for (final f in check.findings) (f.title, f.entityType, f.detail),
    ];

    test('that are on their bills are fine', () {
      expect(scan(), isEmpty);
    });

    test('are looked at only when all of them have come', () {
      final ids = [
        for (final check in const DataHealthService().scan(
          products: const [],
          holds: const [],
          salesOrders: const [],
          invoices: paid,
        ))
          check.id,
      ];
      expect(ids, isNot(contains(DataHealthService.slipOnBills)));
      expect(ids, isNot(contains(DataHealthService.khataAddsUp)));
    });

    test('are missing on a bill that an old app wrote once more', () {
      // It knew the bill from before the slip.
      final (title, type, detail) = scan(
        bills: [paid.first, bill('2', 350)],
      ).first;
      expect((title, type), ('Money that is not on its bill', 'Customer'));
      expect(
        detail,
        'Sharma ji: ₹347 from the slip of ₹1,247 of 25 Dec is not on bill '
        'INV-2. The bill asks for it again.',
      );
    });

    test('are for a bill that is gone', () {
      expect(
        scan(bills: [paid.first]).first.$1,
        'Money for a bill that is gone',
      );
    });

    test('were struck through, and the bill still counts them', () {
      final struck = ReceiptModel.fromMap({
        ...taken.receipt.toMap(),
        'state': ReceiptState.takenBack.name,
      }, 'slip');
      final found = scan(
        slips: [struck],
        bills: [paid.first, bill('2', 350)],
        khatas: const [KhataModel(partyId: 'sharma', old: 100, oldLeft: 100)],
      );
      expect(found.first.$1, 'Money that was taken back still counts');
      expect(found.first.$3, contains('still counts ₹800 of it as paid'));
    });

    test('let some go that the bill does not know of', () {
      final asks = paid.last.copyWith(letGoAmount: 0, creditedAmount: 0);
      expect(asks.outstanding, 3);
      final found = scan(bills: [paid.first, asks]);
      expect(found.first.$1, 'Let go, but the bill still asks for it');
      expect(found.first.$3, startsWith('Bill INV-2 of Sharma ji: ₹3 was'));
    });

    test('let some go, and then the goods came back', () {
      // The counter takes it up again: the bill is settled without it.
      final settled = paid.last.copyWith(
        letGoAmount: 0,
        creditedAmount: paid.last.grandTotal,
      );
      expect(
        scan(bills: [paid.first, settled]).map((f) => f.$1),
        isNot(contains('Let go, but the bill still asks for it')),
      );
    });

    test('do not explain what the khata says', () {
      KhataModel book({double oldLeft = 0, double kept = 0}) => KhataModel(
        partyId: 'sharma',
        partyName: 'Sharma ji',
        old: 100,
        oldLeft: oldLeft,
        kept: kept,
      );
      expect(scan(khatas: [book(oldLeft: 40)]).single, (
        'A khata that does not add up',
        'Customer',
        'Sharma ji: ₹40 of what is left to pay has no bill and no slip behind '
            'it.',
      ));
      expect(
        scan(khatas: [book(kept: 25.5)]).single.$3,
        'Sharma ji: ₹25.50 less is left to pay than the bills and slips say.',
      );
    });
  });
}
