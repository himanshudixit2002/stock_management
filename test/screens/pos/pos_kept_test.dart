import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/screens/stock/widgets/slip_tag.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/slip_service.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../khata/khata_shop.dart' show helper, person;
import 'pos_test_app.dart';

/// The counter, when somebody wants what is tied up for another.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  const cashier = {
    AppPermissions.useFastPos: true,
    AppPermissions.createInvoices: true,
    AppPermissions.viewInvoices: true,
    AppPermissions.recordPayments: true,
    AppPermissions.stockOut: true,
  };

  /// Two bottles of oil, both tied up for Sharma ji, who gave [given].
  Future<PosTestApp> shop(
    WidgetTester tester, {
    Map<String, bool>? rights,
    double given = 0,
    BillingSettings settings = const BillingSettings(),
    Size size = const Size(1280, 800),
    double text = 1,
    ThemeMode theme = ThemeMode.light,
    String who = 'Sharma ji',
  }) async {
    final app = PosTestApp(
      customers: [person('sharma', who), person('gupta', 'Gupta ji')],
      user: rights == null
          ? null
          : helper({...AppPermissions.allFalse(), ...rights}),
      settings: settings,
    );
    for (final p in app.products.items) {
      await app.company.collection('products').doc(p.id).set(p.toMap());
    }
    await app.slips.tie(
      SlipDraft(
        id: 'slip1',
        customerId: 'sharma',
        customerName: who,
        customerPhone: '9811000001',
        place: 'Main',
        until: DateTime.now().add(const Duration(days: 2)),
        goods: const [
          SlipGoods(productId: 'oil', name: 'Oil', quantity: 2, price: 170),
          SlipGoods(productId: 'tea', name: 'Tea', quantity: 1, price: 40),
        ],
      ),
      userId: 'u9',
      userName: 'Asha',
    );
    if (given > 0) {
      await KhataService(companyId: 'c1', firestore: app.db).takeMoney(
        TakeMoney(
          receiptId: 'r1',
          party: KhataParty(id: 'sharma', name: who),
          ways: [MoneyWay('cash', given)],
          openBillIds: const [],
          keepFor: 'slip1',
          takenBy: const KhataActor(userId: 'u9', userName: 'Asha'),
          at: DateTime.now(),
        ),
        actor: const KhataActor(userId: 'u9', userName: 'Asha'),
      );
    }
    for (final id in ['oil', 'tea']) {
      final now = (await app.company.collection('products').doc(id).get())
          .data()!;
      app.products.items = [
        for (final p in app.products.items)
          p.id == id
              ? p.copyWith(
                  heldQuantity: now['heldQuantity'] as int,
                  heldLocationQuantities: Map<String, int>.from(
                    now['heldLocationQuantities'] as Map,
                  ),
                )
              : p,
      ];
    }
    await app.pump(tester, size: size, textScale: text, theme: theme);
    return app;
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what.first);
    await tester.pumpAndSettle();
    await tester.tap(what.first);
    await tester.pumpAndSettle();
  }

  Future<Map<String, dynamic>> oil(PosTestApp app) async =>
      (await app.company.collection('products').doc('oil').get()).data()!;
  Future<List<StockHoldModel>> kept(PosTestApp app) async => [
    for (final doc in (await app.company.collection('stockHolds').get()).docs)
      StockHoldModel.fromMap(doc.data(), doc.id),
  ];
  Future<void> finish(WidgetTester tester) async {
    await tap(tester, find.byKey(const Key('pos-pay')));
    await tap(tester, find.byKey(const Key('pos-finish')));
  }

  testWidgets('says for whom, and it is that person: their bill, their money', (
    tester,
  ) async {
    final app = await shop(tester, given: 100);
    expect(find.text('2 pcs kept'), findsOneWidget);
    await tap(tester, find.text('Mustard Oil 1L'));
    expect(find.text('2 pcs are kept for Sharma ji'), findsOneWidget);
    await tap(tester, find.byKey(const Key('kept-bill')));
    expect(find.text('Tied up for Sharma ji, ₹100 given'), findsOneWidget);
    // What was given for the slip is not said a second time.
    expect(find.textContaining('of theirs is with you'), findsNothing);

    await tap(tester, find.byKey(const Key('pos-pay')));
    expect(
      find.textContaining('Sharma ji gave ₹100.00 before.'),
      findsOneWidget,
    );
    expect(find.text('₹280.00'), findsOneWidget);
    await tap(tester, find.byKey(const Key('pos-finish')));

    final bill = (await app.stored('invoices')).single;
    expect((bill['nameSlipId'], bill['customerId']), ('slip1', 'sharma'));
    expect(
      [for (final p in bill['payments'] as List) (p['method'], p['amount'])],
      [('cash', 280), ('advance', 100)],
    );
    expect((bill['grandTotal'], bill['amountDue']), (380, 0));
    expect((await oil(app))['quantity'], 0);
    expect((await oil(app))['heldQuantity'], 0);
    expect((await kept(app)).where((l) => l.isOpen), isEmpty);
    expect((await app.stored('khata')).single['kept'], 0);
    // All of it is gone, so there is nothing to ask.
    expect(find.text('This stays tied up'), findsNothing);
  });

  testWidgets('they take one: the rest stays tied, or goes back', (
    tester,
  ) async {
    final app = await shop(tester, given: 400);
    await tap(tester, find.text('Mustard Oil 1L'));
    await tap(tester, find.byKey(const Key('kept-bill')));
    await tap(tester, find.byTooltip('One less Mustard Oil 1L'));
    await tap(tester, find.byTooltip('Remove Assam Tea'));
    await finish(tester);
    expect((await app.stored('invoices')).single['grandTotal'], 170);
    expect(find.text('This stays tied up'), findsOneWidget);
    expect(find.textContaining('₹230 given'), findsOneWidget);
    expect((await app.stored('khata')).single['keptFor'], {'slip1': 230});

    await tap(tester, find.byKey(const Key('slip-rest-back')));
    expect(find.text('What about the ₹230?'), findsOneWidget);
    await tap(tester, find.text('Keep it for the next bill'));
    await tester.tap(find.text('Put the goods back'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect((await oil(app))['heldQuantity'], 0);
    expect((await oil(app))['quantity'], 1);
    final khata = (await app.stored('khata')).single;
    expect(khata['kept'], 230);
    expect(khata['keptFor'], isEmpty);
    expect(find.text('This stays tied up'), findsNothing);
  });

  testWidgets('with the right one sells it to somebody else, written down', (
    tester,
  ) async {
    final app = await shop(tester);
    await tap(tester, find.text('Mustard Oil 1L'));
    await tap(tester, find.byKey(const Key('kept-sell-slip1')));
    expect(find.text('It was kept for Sharma ji'), findsOneWidget);
    // Nothing is taken from anybody before the bill is saved.
    expect((await kept(app)).first.remainingQuantity, 2);
    await finish(tester);

    final line = (await kept(app)).first;
    expect(
      (line.remainingQuantity, line.soldQuantity, line.consumedQuantity),
      (1, 1, 0),
    );
    final log = (await app.stored(
      'auditLogs',
    )).singleWhere((l) => l['action'] == 'slip_sold_to_other');
    expect(log['entityName'], 'Sharma ji');
    final bill = (await app.stored('invoices')).single;
    expect(
      (bill['customerName'], bill['nameSlipId']),
      ('Walk-in Customer', null),
    );
  });

  testWidgets('a cashier is told whom to ask, and may still make their bill', (
    tester,
  ) async {
    final app = await shop(tester, rights: cashier);
    await tap(tester, find.text('Mustard Oil 1L'));
    expect(find.byKey(const Key('kept-sell-slip1')), findsNothing);
    expect(find.textContaining('may go to somebody else'), findsOneWidget);
    await tap(tester, find.byKey(const Key('kept-bill')));
    await finish(tester);
    expect((await app.stored('invoices')).single['nameSlipId'], 'slip1');
  });

  testWidgets('a shop that sells beyond its records asks first', (
    tester,
  ) async {
    final app = await shop(
      tester,
      settings: const BillingSettings(allowSaleBeyondStock: true),
    );
    await tap(tester, find.text('Mustard Oil 1L'));
    await tap(tester, find.byKey(const Key('kept-one-more')));
    await finish(tester);
    // There was one more. Those of Sharma ji are still there.
    expect((await oil(app))['quantity'], 2);
    expect((await oil(app))['heldQuantity'], 2);
  });

  testWidgets('their name is chosen: the bundle is offered', (tester) async {
    await shop(tester, given: 100);
    // One saree is taken from the shelf, and their own lies under the counter.
    await tap(tester, find.text('Assam Tea'));
    await tap(tester, find.byKey(const Key('pos-customer')));
    await tap(tester, find.text('Sharma ji'));
    expect(
      find.text('Tied up for them: Mustard Oil 1L and 1 more.'),
      findsOneWidget,
    );
    await tap(tester, find.byKey(const Key('pos-take-slip')));
    expect(find.text('Tied up for Sharma ji, ₹100 given'), findsOneWidget);
    // The tea they had in the hand is the one on the slip.
    expect(find.text('3 pieces'), findsOneWidget);
  });

  testWidgets('the tag is scanned: the bundle is on the bill', (tester) async {
    await shop(tester);
    // A scanner types fast and presses Enter, wherever the cursor is.
    await tester.enterText(find.byType(TextField).first, 'KEPT-slip1');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Tied up for Sharma ji'), findsOneWidget);
    expect(find.text('3 pieces'), findsOneWidget);
  });

  // On a paper tag stands the number, written by hand.
  testWidgets('the number on the paper does it too', (tester) async {
    await shop(tester);
    final number = NameSlip.codeOf('slip1');
    expect(number, hasLength(4));
    await tester.enterText(find.byType(TextField).first, number);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Tied up for Sharma ji'), findsOneWidget);
    expect(find.text('3 pieces'), findsOneWidget);
  });

  testWidgets('the name typed among the products shows the bundle', (
    tester,
  ) async {
    await shop(tester);
    for (final words in ['sharma', NameSlip.codeOf('slip1')]) {
      await tester.enterText(find.byType(TextField).first, words);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-bundle-slip1')), findsOneWidget);
      expect(find.textContaining('Nothing matches'), findsNothing);
    }
    await tester.enterText(find.byType(TextField).first, 'gupta');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches "gupta"'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'sharma');
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('pos-bundle-slip1')));
    expect(find.text('Tied up for Sharma ji'), findsOneWidget);
    expect(find.text('3 pieces'), findsOneWidget);
    expect(find.text('Neem Soap'), findsWidgets);
  });

  testWidgets('the bill of somebody else waits then', (tester) async {
    await shop(tester);
    await tap(tester, find.text('Neem Soap'));
    await tap(tester, find.byKey(const Key('pos-customer')));
    await tap(tester, find.text('Gupta ji'));
    await tester.enterText(find.byType(TextField).first, 'kept-SLIP1');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Tied up for Sharma ji'), findsOneWidget);
    expect(find.text('1 to finish'), findsOneWidget);
  });

  testWidgets('a tag of a slip that is done says so', (tester) async {
    await shop(tester);
    await tester.enterText(find.byType(TextField).first, 'KEPT-gone');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing is tied up on this slip'), findsOne);
  });

  testWidgets('somebody else made the bill meanwhile', (tester) async {
    final app = await shop(tester);
    await tap(tester, find.text('Mustard Oil 1L'));
    await tap(tester, find.byKey(const Key('kept-bill')));
    await tap(tester, find.byKey(const Key('pos-pay')));
    for (final line in await kept(app)) {
      await app.company.collection('stockHolds').doc(line.id).update({
        'status': 'consumed',
        'consumedQuantity': line.quantity,
      });
    }
    await tap(tester, find.byKey(const Key('pos-finish')));
    expect(find.textContaining('Nothing is tied up on this slip'), findsOne);
    expect(await app.stored('invoices'), isEmpty);
    await tap(tester, find.text('Take its goods off this bill'));
    expect(find.text('New bill'), findsOneWidget);
  });

  group('the answer to "Finish" gets lost, and the bill is saved', () {
    Future<PosTestApp> lost(WidgetTester tester) async {
      final app = await shop(tester, given: 100);
      await tap(tester, find.text('Mustard Oil 1L'));
      await tap(tester, find.byKey(const Key('kept-bill')));
      await tap(tester, find.byKey(const Key('pos-pay')));
      app.db.losesAnswer = true;
      await tap(tester, find.byKey(const Key('pos-finish')));
      expect(find.textContaining('not sure yet'), findsOneWidget);
      return app;
    }

    // The money was used up by then, and the sheet asked for it once more.
    testWidgets('it does not ask for more, and pressing again is safe', (
      tester,
    ) async {
      final app = await lost(tester);
      expect((await app.stored('khata')).single['kept'], 0);
      expect(find.textContaining('gave ₹100.00 before'), findsOneWidget);
      expect(find.text('₹280.00'), findsOneWidget);
      await tap(tester, find.byKey(const Key('pos-finish')));
      expect(find.textContaining('was already saved'), findsOneWidget);
      expect((await app.stored('invoices')).single['amountPaid'], 380);
    });

    testWidgets('it sees by itself that the bill is there', (tester) async {
      final app = await lost(tester);
      final data = (await app.stored('invoices')).single;
      final id =
          (await app.company.collection('invoices').get()).docs.single.id;
      app.billing.heardOf(InvoiceModel.fromMap(data, id));
      await tester.pumpAndSettle();
      expect(find.text('Sale saved'), findsOneWidget);
      expect(find.text('New bill'), findsOneWidget);
    });
  });

  testWidgets('finish later keeps the bill, and says that it keeps no goods', (
    tester,
  ) async {
    final app = await shop(tester);
    await tap(tester, find.text('Neem Soap'));
    await tap(tester, find.byKey(const Key('pos-hold')));
    expect(find.text('Finish later'), findsOneWidget);
    expect(find.textContaining('can still be sold to others'), findsOneWidget);
    await tap(tester, find.byKey(const Key('pos-hold-goods')));
    final (route, start) = app.opened.single;
    expect(route, AppRoutes.stockHold);
    final goods = (start! as TieStart).goods.single;
    expect((goods.productId, goods.quantity, goods.price), ('soap', 1, 25.5));
    // Tied up, it is off the counter.
    (start as TieStart).onTied!();
    Navigator.of(tester.element(find.text('another page'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('New bill'), findsOneWidget);
  });

  testWidgets('everything fits: small, large letters, night, and wide', (
    tester,
  ) async {
    const long = 'Shree Ganesh Wholesale Traders & Distributors Private Ltd';
    for (final (size, text, theme) in const [
      (Size(360, 640), 1.0, ThemeMode.light),
      (Size(360, 780), 1.3, ThemeMode.dark),
      (Size(390, 844), 2.0, ThemeMode.light),
      (Size(1028, 800), 1.0, ThemeMode.dark),
      (Size(1696, 1000), 1.3, ThemeMode.light),
    ]) {
      final look = '$size x$text';
      await shop(
        tester,
        given: 100,
        size: size,
        text: text,
        theme: theme,
        who: long,
      );
      await tap(tester, find.textContaining('Mustard Oil'));
      expect(tester.takeException(), isNull, reason: look);
      expect(find.byType(SlipTag), findsOneWidget, reason: look);
      await tap(tester, find.byKey(const Key('kept-bill')));
      final sheet = find.byKey(const Key('pos-open-bill'));
      if (sheet.evaluate().isNotEmpty) await tap(tester, sheet);
      expect(find.textContaining('Tied up for'), findsOneWidget, reason: look);
      expect(tester.takeException(), isNull, reason: look);
      await tap(tester, find.byKey(const Key('pos-pay')));
      expect(find.textContaining('gave ₹100.00'), findsOneWidget, reason: look);
      expect(tester.takeException(), isNull, reason: look);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });
}
