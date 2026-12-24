import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/screens/billing/billing_reports_screen.dart';
import 'package:stock_management/utils/report_range.dart';

import '../helpers/firebase_test_setup.dart';
import 'reports/report_test_app.dart';

InvoiceModel _bill({
  required bool taxInclusive,
  required double price18,
  required double price5,
}) => InvoiceModel(
  id: 'inv-1',
  invoiceNumber: 'INV-1001',
  customerId: 'c1',
  customerName: 'Walk-in',
  status: InvoiceStatus.sent,
  items: [
    InvoiceItem(productId: 'a', quantity: 1, unitPrice: price18, taxRate: 18),
    InvoiceItem(productId: 'b', quantity: 1, unitPrice: price5, taxRate: 5),
  ],
  subtotal: price18 + price5,
  totalTax: 23,
  grandTotal: 223,
  taxInclusive: taxInclusive,
  invoiceDate: DateTime(2026, 1, 2),
  dueDate: DateTime(2026, 1, 2),
  createdAt: DateTime(2026, 1, 2),
  updatedAt: DateTime(2026, 1, 2),
);

void main() {
  setUpAll(setupFirebaseForTests);

  Future<void> pumpReport(
    WidgetTester tester,
    InvoiceModel bill, {
    String symbol = '₹',
  }) async {
    final shop = ReportShop()
      ..empty()
      ..bills = [bill];
    await shop.pump(
      tester,
      const BillingReportsScreen(),
      size: const Size(900, 4000),
      days: ReportPreset.all,
      billing: BillingSettings(currencySymbol: symbol, costIncludesTax: false),
    );
  }

  /// The amount shown on the row that starts with [label].
  String amountBeside(WidgetTester tester, Pattern label) {
    final row = find
        .ancestor(of: find.textContaining(label), matching: find.byType(Row))
        .first;
    return tester
        .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
        .last
        .data!;
  }

  testWidgets('inclusive prices are split by rate the way the bill was', (
    tester,
  ) async {
    await pumpReport(
      tester,
      _bill(taxInclusive: true, price18: 118, price5: 105),
    );
    expect(amountBeside(tester, 'GST at 18%'), '₹18');
    expect(amountBeside(tester, 'GST at 5%'), '₹5');
    // Both rates together, and the line that adds them up.
    expect(find.text('₹23'), findsWidgets);
  });

  testWidgets('exclusive prices are reported as before', (tester) async {
    await pumpReport(
      tester,
      _bill(taxInclusive: false, price18: 100, price5: 100),
    );
    expect(amountBeside(tester, 'GST at 18%'), '₹18');
    expect(amountBeside(tester, 'GST at 5%'), '₹5');
    // Both rates together, and the line that adds them up.
    expect(find.text('₹23'), findsWidgets);
  });

  testWidgets('a lakh and above is grouped for the shop currency', (
    tester,
  ) async {
    final bill = _bill(
      taxInclusive: false,
      price18: 100,
      price5: 100,
    ).copyWith(grandTotal: 328381.2, amountDue: 328381.2);

    await pumpReport(tester, bill);
    expect(find.text('₹3,28,381'), findsWidgets);
    expect(find.textContaining('328,381'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpReport(tester, bill, symbol: r'$');
    expect(find.text(r'$328,381'), findsWidgets);
    expect(find.textContaining('3,28,381'), findsNothing);
  });
}
