import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/screens/billing/invoice_detail_screen.dart';
import 'package:stock_management/services/profit_loss_summary.dart';

import '../helpers/credit_note_checks.dart';
import '../helpers/firebase_test_setup.dart';
import 'billing/bill_shop.dart';

/// What is taken off a bill on its page takes its GST along, to the paisa and in
/// every report.
void main() {
  setUpAll(setupFirebaseForTests);

  /// Takes [amount] off [bill] without goods, or with [amount] null all its goods
  /// back, and gives the credit note as it is stored.
  Future<InvoiceModel> takeOff(
    WidgetTester tester,
    InvoiceModel bill, {
    double? amount,
  }) async {
    final shop = BillShop(settings: const BillingSettings());
    final sold = bill.copyWith(
      stockDeducted: true,
      items: [for (final item in bill.items) item.copyWith(location: 'Shop')],
    );
    await tester.runAsync(() async {
      for (final item in sold.items) {
        await shop.product(item.productId, name: item.productName);
      }
      await shop.books.col('invoices').doc(sold.id).set(sold.toMap());
    });
    await shop.show(tester, InvoiceDetailScreen(invoiceId: sold.id));
    Future<void> tap(String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    for (var i = 0; i < 6; i++) {
      if (find.byKey(const Key('bill-do-goodsBack')).evaluate().isNotEmpty) {
        break;
      }
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -260));
      await tester.pumpAndSettle();
    }
    await tap('bill-do-goodsBack');
    if (amount != null) {
      await tap('back-only-money');
      await tester.enterText(find.byKey(const Key('back-amount')), '$amount');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('back-reason')), 'Goodwill');
      await tester.pumpAndSettle();
    } else if (sold.items.length > 1) {
      await tap('back-all');
    } else {
      await tap('back-line-0');
      await tester.enterText(
        find.byKey(const Key('back-many-0')),
        '${sold.items.single.quantity}',
      );
      await tester.pumpAndSettle();
    }
    await tap('back-save');
    await tap('back-done');
    return (await tester.runAsync(
      shop.bills,
    ))!.singleWhere((paper) => paper.isCreditNote);
  }

  for (final MapEntry(key: kind, value: bill) in billsToCancel.entries) {
    testWidgets('crediting a whole $kind bill cancels its GST', (tester) async {
      final note = await takeOff(tester, bill, amount: bill.grandTotal);

      expect(note.grandTotal, bill.grandTotal);
      expectCancelsInGstReports(bill, note);
    });

    testWidgets('and so do all goods of a $kind bill', (tester) async {
      final note = await takeOff(tester, bill);

      expect(note.grandTotal, bill.grandTotal);
      expect(note.roundOff, bill.roundOff);
      expectCancelsInGstReports(bill, note);
    });
  }

  testWidgets('a part credit takes back the tax inside that part', (
    tester,
  ) async {
    final bill = unpaidBill([billLine('a', price: 1000)]);
    final note = await takeOff(tester, bill, amount: 118);

    expect(note.grandTotal, 118);
    expect(note.totalTax, 18);
    expect(note.notes, 'Goodwill');
  });

  testWidgets('a part credit is shared across the rates on the bill', (
    tester,
  ) async {
    final bill = unpaidBill([
      billLine('a', price: 100),
      billLine('b', price: 100, tax: 5),
    ]);
    final note = await takeOff(tester, bill, amount: 111.50);

    expect(note.items.map((i) => i.taxRate), [18, 5]);
    expect(note.items.map((i) => i.lineTaxable), [50, 50]);
    expect(note.totalTax, 11.5);
  });

  testWidgets('crediting money takes back the sale but not the goods', (
    tester,
  ) async {
    final bill = unpaidBill([billLine('a', price: 100)]);
    final note = await takeOff(tester, bill, amount: bill.grandTotal);
    final profit = computeProfitLossSummary(
      invoicesInRange: [bill],
      creditNotesInRange: [note],
      stockOutsInRange: const [],
      knownSalesInvoiceNumbers: const {},
      productsById: const {},
    );

    expect(note.items.map((i) => i.productId), ['']);
    expect(profit.revenue, 0);
    expect(profit.cost, 40);
    expect(profit.excludedLegacyLines, 0);
  });
}
