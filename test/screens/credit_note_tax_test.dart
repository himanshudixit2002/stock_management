import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/screens/billing/credit_note_screen.dart';
import 'package:stock_management/screens/reports/profit_loss_screen.dart';

import '../helpers/credit_note_checks.dart';
import '../helpers/firebase_test_setup.dart';

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

/// Keeps the note the screen would have saved.
class _FakeBillingProvider extends BillingProvider {
  InvoiceModel? issued;

  @override
  Future<String?> getNextInvoiceNumber(
    String prefix, {
    InvoiceType type = InvoiceType.sales,
  }) async => 'CN-0001';

  @override
  Future<String?> issueCreditNote({
    required String sourceInvoiceId,
    required InvoiceModel creditNote,
  }) async {
    issued = creditNote.copyWith(linkedSalesOrderId: sourceInvoiceId);
    return 'note-1';
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  /// Credits [bill] through the screen and returns the note it saved. The
  /// screen opens with everything still owed filled in.
  Future<InvoiceModel> creditThroughScreen(
    WidgetTester tester,
    InvoiceModel bill, {
    String? amount,
  }) async {
    final billing = _FakeBillingProvider();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider<BillingProvider>.value(value: billing),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: CreditNoteScreen(invoice: bill),
        ),
      ),
    );
    if (amount != null) {
      await tester.enterText(find.byType(TextFormField).first, amount);
    }
    await tester.enterText(find.byType(TextFormField).last, 'Goodwill');
    await tester.ensureVisible(find.text('Issue Credit Note'));
    await tester.tap(find.text('Issue Credit Note'));
    // Lets the success overlay play out and close the screen.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    return billing.issued!;
  }

  for (final MapEntry(key: kind, value: bill) in billsToCancel.entries) {
    testWidgets('crediting a whole $kind bill cancels its GST', (tester) async {
      final note = await creditThroughScreen(tester, bill);

      expect(note.grandTotal, bill.grandTotal);
      expectCancelsInGstReports(bill, note);
    });
  }

  testWidgets('a part credit takes back the tax inside that part', (
    tester,
  ) async {
    final bill = unpaidBill([billLine('a', price: 1000)]);
    final note = await creditThroughScreen(tester, bill, amount: '118');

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
    final note = await creditThroughScreen(tester, bill, amount: '111.50');

    expect(note.items.map((i) => i.taxRate), [18, 5]);
    expect(note.items.map((i) => i.lineTaxable), [50, 50]);
    expect(note.totalTax, 11.5);
  });

  testWidgets('crediting money takes back the sale but not the goods', (
    tester,
  ) async {
    final bill = unpaidBill([billLine('a', price: 100)]);
    final note = await creditThroughScreen(tester, bill);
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
