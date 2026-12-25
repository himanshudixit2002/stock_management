import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/widgets/khata/khata_slip.dart';

import '../../helpers/firebase_test_setup.dart';
import '../khata/khata_shop.dart' show helper, person, sale;
import 'pos_test_app.dart';

/// Somebody with a khata at the counter.
void main() {
  setUpAll(setupFirebaseForTests);

  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const Key('pos-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  PosTestApp counter({
    List<CustomerModel>? people,
    List<InvoiceModel>? bills,
    Map<String, bool>? rights,
  }) => PosTestApp(
    customers: people ?? [person('sharma', 'Sharma ji', creditLimit: 5000)],
    bills: bills ?? [sale('101', 3650, daysAgo: 9)],
    user: rights == null ? null : helper(rights),
  );

  testWidgets('an old debt is paid at the counter, without any goods', (
    tester,
  ) async {
    final app = counter();
    await app.pump(tester);
    await choose(tester, 'Sharma ji');
    expect(find.text('Owes ₹3,650'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos-take-dues')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('take-amount')), '2000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take ₹2,000'));
    await tester.pumpAndSettle();
    expect(find.byType(KhataSlip), findsOneWidget);
    final slip = (await app.stored('receipts')).single;
    expect((slip['amount'], slip['owedAfter']), (2000, 1650));
    await tester.ensureVisible(find.byKey(const Key('slip-done')));
    await tester.tap(find.byKey(const Key('slip-done')));
    await tester.pumpAndSettle();
    // The bill that is being made is still there for them.
    expect(find.text('Sharma ji'), findsOneWidget);
  });

  testWidgets('somebody hidden is found when they come again', (tester) async {
    final app = counter(
      people: [
        person('asha', 'Asha', phone: '9811100005'),
        person('sharma', 'Sharma ji').copyWith(isActive: false),
      ],
    );
    await app.pump(tester);
    await tester.tap(find.byKey(const Key('pos-customer')));
    await tester.pumpAndSettle();
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Sharma ji'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('pos-customer-search')),
      'shar',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(', Hidden'), findsOneWidget);
    await tester.tap(find.text('Sharma ji'));
    await tester.pumpAndSettle();
    expect(find.text('Owes ₹3,650'), findsOneWidget);
    final customers = tester
        .element(find.byKey(const Key('pos-customer')))
        .read<CustomerProvider>();
    expect((customers as FakeCustomers).hides, {'sharma': false});
  });

  testWidgets('the old balance counts for the limit', (tester) async {
    final app = counter(bills: []);
    await app.pump(tester);
    await app.company.collection('khata').doc('sharma').set({
      'old': 4990,
      'oldLeft': 4990,
    });
    await tester.pumpAndSettle();
    await choose(tester, 'Sharma ji');
    expect(find.text('Owes ₹4,990'), findsOneWidget);
    await tester.tap(find.text('Assam Tea'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay later'));
    await tester.pumpAndSettle();
    expect(find.textContaining('over the ₹5,000.00 limit'), findsOneWidget);
    expect(find.text('Who takes it?'), findsNothing);
  });

  group('money they gave before', () {
    /// To "Pay" with one Assam Tea of 40 for Sharma ji, who left [kept] here.
    Future<PosTestApp> pay(WidgetTester tester, double kept) async {
      final app = counter(bills: []);
      await app.pump(tester);
      await app.company.collection('khata').doc('sharma').set({
        'partyName': 'Sharma ji',
        'kept': kept,
      });
      await tester.pumpAndSettle();
      await choose(tester, 'Sharma ji');
      await tester.tap(find.text('Assam Tea'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-pay')));
      await tester.pumpAndSettle();
      return app;
    }

    Future<Map<String, dynamic>> finish(
      WidgetTester tester,
      PosTestApp app,
    ) async {
      await tester.tap(find.byKey(const Key('pos-finish')));
      await tester.pumpAndSettle();
      return (await app.stored('invoices')).single;
    }

    Future<Object?> kept(PosTestApp app) async =>
        (await app.stored('khata')).single['kept'];
    List<(Object?, Object?)> payments(Map<String, dynamic> bill) => [
      for (final p in bill['payments'] as List) (p['method'], p['amount']),
    ];

    testWidgets('pays the whole bill, and the rest of it stays', (
      tester,
    ) async {
      final app = await pay(tester, 100);
      expect(
        find.text('You hold ₹100.00 of theirs. It pays this bill.'),
        findsOneWidget,
      );
      expect(find.text('Cash'), findsNothing, reason: 'nothing to pay');
      final bill = await finish(tester, app);
      expect(payments(bill), [('advance', 40)]);
      expect((bill['status'], bill['amountDue']), ('paid', 0));
      expect(await kept(app), 60);
      expect(find.text('₹40.00, all of it given before'), findsOneWidget);
    });

    testWidgets('pays a part of it, and the rest is asked for', (tester) async {
      final app = await pay(tester, 30);
      expect(find.textContaining('It is used first'), findsOneWidget);
      expect(find.text('₹10.00'), findsOneWidget);
      final bill = await finish(tester, app);
      expect(payments(bill), [('cash', 10), ('advance', 30)]);
      expect((bill['status'], bill['amountPaid']), ('paid', 40));
      expect(await kept(app), 0);
    });

    testWidgets('stays for another time when they want that', (tester) async {
      final app = await pay(tester, 30);
      await tester.tap(find.text('Keep it for another time'));
      await tester.pumpAndSettle();
      expect(find.text('You hold ₹30.00 of theirs.'), findsOneWidget);
      final bill = await finish(tester, app);
      expect(payments(bill), [('cash', 40)]);
      expect(await kept(app), 30);
    });

    testWidgets('and the rest on credit is what they then owe', (tester) async {
      final app = await pay(tester, 30);
      await tester.tap(find.text('Pay later'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sharma ji will owe ₹10.00 for this bill.'),
        findsOneWidget,
      );
      final bill = await finish(tester, app);
      expect(payments(bill), [('advance', 30)]);
      expect((bill['status'], bill['amountDue']), ('partiallyPaid', 10));
      expect(await kept(app), 0);
    });
  });

  testWidgets('who took it is written on a bill that is paid later', (
    tester,
  ) async {
    final app = counter(
      bills: [
        sale('100', 100, daysAgo: 20).copyWith(collectedBy: 'Ramu'),
        sale('101', 100, daysAgo: 9),
      ],
    );
    await app.pump(tester);
    await choose(tester, 'Sharma ji');
    await tester.tap(find.text('Assam Tea'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    expect(find.text('Who takes it?'), findsNothing, reason: 'paid now');
    await tester.tap(find.text('Pay later'));
    await tester.pumpAndSettle();
    expect(find.text('Who takes it?'), findsOneWidget);
    expect(find.text('Ramu'), findsOneWidget, reason: 'they came before');
    await tester.tap(find.byKey(const Key('pos-somebody-else')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pos-took-name')), 'Driver');
    await tester.tap(find.text('Write it on the bill'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    final made = (await app.stored(
      'invoices',
    )).firstWhere((b) => b['collectedBy'] != 'Ramu' && b['grandTotal'] == 40);
    expect(made['collectedBy'], 'Driver');
  });

  testWidgets('whoever may not see bills is told to ask first', (tester) async {
    final app = counter(
      rights: {
        AppPermissions.useFastPos: true,
        AppPermissions.createInvoices: true,
        AppPermissions.viewCustomers: true,
        AppPermissions.viewProducts: true,
        AppPermissions.stockOut: true,
      },
    );
    await app.pump(tester);
    await choose(tester, 'Sharma ji');
    expect(find.byKey(const Key('pos-take-dues')), findsNothing);
    await tester.tap(find.text('Assam Tea'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay later'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('You cannot see what they owe. Ask before you give'),
      findsOneWidget,
    );
  });
}
