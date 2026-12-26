import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/price_list_model.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/services/price_list_resolver.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/pos/widgets/bill_panel.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/readable.dart';
import 'pos_test_app.dart';

const _phone = Size(390, 844);

Finder _tile(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell));

/// Types like a barcode scanner: into whatever has focus, or nothing.
Future<void> _scan(
  WidgetTester tester,
  String code, {
  bool enter = true,
}) async {
  for (final digit in code.split('')) {
    await tester.sendKeyEvent(
      LogicalKeyboardKey(digit.codeUnitAt(0)),
      character: digit,
    );
  }
  if (enter) await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

/// Price lists that come at the second try: 10% off for Gupta Stores.
class _LatePrices extends PriceListProvider {
  bool _come = false;

  @override
  bool get loadFailed => !_come;

  @override
  List<PriceListModel> get lists => [
    if (_come)
      PriceListModel(
        id: 'l',
        name: 'Regulars',
        defaultDiscountPercent: 10,
        customerIds: const ['gupta'],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
  ];

  @override
  PriceListResolver get resolver => PriceListResolver(lists);

  @override
  void initialize({required String companyId}) {
    _come = true;
    notifyListeners();
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('a cash sale from tile to the next customer', (tester) async {
    final app = PosTestApp();
    await app.pump(tester);
    expect(find.text('New bill'), findsOneWidget);
    expect(find.text('₹40'), findsOneWidget);

    await tester.tap(_tile('Assam Tea').first);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    expect(find.text('2 pieces'), findsOneWidget);
    expect(find.text('18 pcs left'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('₹100'));
    await tester.pumpAndSettle();
    expect(find.text('Give back'), findsOneWidget);
    expect(find.text('₹20.00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Sale saved'), findsOneWidget);
    expect(find.text('INV-0001'), findsOneWidget);
    expect(find.text('₹20.00'), findsOneWidget);

    final invoice = (await app.stored('invoices')).single;
    expect(invoice['status'], 'paid');
    expect((invoice['payments'] as List).single['tendered'], 100);
    await tester.tap(find.byKey(const Key('pos-next')));
    await tester.pumpAndSettle();
    expect(find.text('New bill'), findsOneWidget);
    expect(app.products.items.first.quantity, 18);
  });

  // "3 pcs left" was written in the pale letters of the night on a white tag.
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('price tags can be read, ${theme.name}', (tester) async {
      final app = PosTestApp();
      final first = app.products.items.first;
      app.products.items = [
        ...app.products.items,
        for (final (id, left) in [('few', 3), ('none', 0), ('many', 400)])
          first.copyWith(
            id: id,
            name: 'Tag $id',
            barcode: 'tag$id',
            quantity: left,
            locationQuantities: {first.locationQuantities.keys.first: left},
          ),
      ];
      await app.pump(tester, theme: theme);
      for (final name in ['Tag few', 'Tag none', 'Tag many']) {
        final tag = find
            .ancestor(
              of: find.text(name),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Container &&
                    w.decoration is BoxDecoration &&
                    (w.decoration! as BoxDecoration).color == Colors.white,
              ),
            )
            .first;
        expectReadable(tester, tag, Colors.white);
      }
    });
  }

  testWidgets('two taps on Finish make one sale', (tester) async {
    final app = PosTestApp();
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.tap(find.byKey(const Key('pos-finish')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(await app.stored('invoices'), hasLength(1));
    expect(await app.stored('transactions'), hasLength(1));
  });

  testWidgets('a scanner rings items up with nothing focused', (tester) async {
    final app = PosTestApp();
    await app.pump(tester, size: _phone);
    await _scan(tester, '8901000000011');
    await _scan(tester, '8901000000011');
    expect(find.text('2 pieces, see bill'), findsOneWidget);
    // One that is set up without an Enter at the end.
    await _scan(tester, '8901000000011', enter: false);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('3 pieces, see bill'), findsOneWidget);
  });

  testWidgets('an unknown code says so, and the next scan replaces it', (
    tester,
  ) async {
    final app = PosTestApp();
    await app.pump(tester, size: _phone);
    await _scan(tester, '8909999999999');
    expect(find.text('No product has the code 8909999999999'), findsOneWidget);
    expect(find.text('Add as a new product'), findsOneWidget);
    await _scan(tester, '8901000000011');
    expect(find.text('1 piece, see bill'), findsOneWidget);
  });

  testWidgets('the whole sale works from the keyboard', (tester) async {
    final app = PosTestApp();
    await app.pump(tester);
    await tester.enterText(find.byKey(const Key('pos-search')), '3*neem');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('3 pieces'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd, character: '+');
    await tester.pumpAndSettle();
    expect(find.text('4 pieces'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('New bill'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('4 pieces'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.text('Is it paid?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.text('Sale saved'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('New bill'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('stock that went meanwhile is explained and can be fixed', (
    tester,
  ) async {
    final app = PosTestApp();
    await app.pump(tester);
    await tester.tap(_tile('Mustard Oil 1L').first);
    await tester.tap(_tile('Mustard Oil 1L').first);
    await tester.pumpAndSettle();
    await app.company.collection('products').doc('oil').update({
      'quantity': 1,
      'locationQuantities': {'Main': 1},
    });
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.textContaining('only 1 left at Main'), findsOneWidget);
    expect(await app.stored('invoices'), isEmpty);

    await tester.tap(find.text('Change the bill to what is left'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Sale saved'), findsOneWidget);
    expect((await app.stored('invoices')).single['grandTotal'], 180);
  });

  testWidgets('an out-of-stock product says so instead of selling', (
    tester,
  ) async {
    final app = PosTestApp();
    await app.pump(tester);
    expect(find.text('Out of stock'), findsOneWidget);
    await tester.tap(_tile('Mango Drink').first);
    await tester.pump();
    expect(find.text('Mango Drink is out of stock at Main.'), findsOneWidget);
    expect(find.text('New bill'), findsOneWidget);
  });

  testWidgets('without a connection the bill is kept and the till goes on', (
    tester,
  ) async {
    final app = PosTestApp();
    await app.pump(tester);
    app.sync.setOnline(false);
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Saved on this device'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos-next')));
    await tester.pumpAndSettle();
    expect(find.text('1 to send'), findsOneWidget);
    expect(find.text('19 pcs left'), findsOneWidget);

    app.sync.setOnline(true);
    await tester.pumpAndSettle();
    expect(find.text('1 to send'), findsNothing);
    expect((await app.stored('invoices')).single['invoiceNumber'], 'INV-0001');
  });

  testWidgets('leaving money due needs a customer within their limit', (
    tester,
  ) async {
    final now = DateTime(2026);
    final app = PosTestApp(
      customers: [
        CustomerModel(
          id: 'asha',
          name: 'Asha Stores',
          phone: '9811100001',
          creditLimit: 30,
          createdAt: now,
          updatedAt: now,
        ),
      ],
    );
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Choose who is paying later.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pos-due-customer')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('pos-customer-search')),
      '98111',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha Stores'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.textContaining('over the ₹30.00 limit'), findsWidgets);
    expect(await app.stored('invoices'), isEmpty);
  });

  testWidgets('a part of the money now, and the rest is owed', (tester) async {
    final now = DateTime(2026);
    final app = PosTestApp(
      customers: [
        CustomerModel(
          id: 'asha',
          name: 'Asha Stores',
          phone: '9811100001',
          createdAt: now,
          updatedAt: now,
        ),
      ],
    );
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    // The same three answers as on "New bill".
    expect(find.text('Is it paid?'), findsOneWidget);
    for (final answer in ['Paid', 'Later', 'A part']) {
      expect(find.text(answer), findsOneWidget, reason: answer);
    }
    await tester.tap(find.text('A part'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Write how much they give now.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pos-part')), '20');
    await tester.tap(find.byKey(const Key('pos-mode-upi')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-due-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha Stores'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    final bill = (await app.stored('invoices')).single;
    final payments = bill['payments'] as List;
    expect(payments.single['method'], 'upi');
    expect(payments.single['amount'], 20);
    expect(bill['customerId'], 'asha');
  });

  testWidgets('special prices that did not come are not kept quiet', (
    tester,
  ) async {
    final now = DateTime(2026);
    final prices = _LatePrices();
    final app = PosTestApp(
      prices: prices,
      customers: [
        CustomerModel(
          id: 'gupta',
          name: 'Gupta Stores',
          phone: '9811100001',
          createdAt: now,
          updatedAt: now,
        ),
      ],
    );
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    // Nobody is promised anything yet.
    expect(find.textContaining('special prices did not load'), findsNothing);

    await tester.tap(find.byKey(const Key('pos-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gupta Stores'));
    await tester.pumpAndSettle();
    expect(find.textContaining('right for Gupta Stores'), findsOneWidget);

    // They come now: the bill that is open takes them.
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('special prices did not load'), findsNothing);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect((await app.stored('invoices')).single['grandTotal'], 36);
  });

  testWidgets('a held bill makes room for the next customer', (tester) async {
    final app = PosTestApp();
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-hold')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-hold-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('New bill'), findsOneWidget);
    await tester.tap(find.text('1 to finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Assam Tea'));
    await tester.pumpAndSettle();
    expect(find.text('1 piece'), findsOneWidget);
  });

  testWidgets('on a phone the next customer starts at the shelf', (
    tester,
  ) async {
    final app = PosTestApp();
    await app.pump(tester, size: _phone);
    await tester.tap(find.text('Assam Tea').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-open-bill')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-hold')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-hold-confirm')));
    await tester.pumpAndSettle();
    // The empty bill lay over the products.
    expect(find.byTooltip('Back to products'), findsNothing);
    expect(
      find.text('Assam Tea waits under "Bills to finish"').hitTestable(),
      findsOneWidget,
    );
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('something not in the list can be sold', (tester) async {
    final app = PosTestApp();
    await app.pump(tester, size: _phone);
    await tester.scrollUntilVisible(
      find.byKey(const Key('pos-other-item')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('pos-other-item')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('pos-other-name')),
      'Gift wrap',
    );
    await tester.enterText(find.byKey(const Key('pos-other-price')), '15');
    await tester.tap(find.byKey(const Key('pos-other-add')));
    await tester.pumpAndSettle();
    expect(find.text('₹15.00'), findsOneWidget);
  });

  testWidgets('a role that cannot sell is told before ringing anything up', (
    tester,
  ) async {
    final app = PosTestApp(
      user:
          UserModel(
              uid: 'u2',
              name: 'Trainee',
              email: 't@shop.com',
              role: 'staff',
              roleId: 'trainee',
              companyId: 'c1',
              createdAt: DateTime(2026),
            )
            ..resolvedPermissions = const {
              'canUseFastPos': true,
              'canCreateInvoices': true,
            },
    );
    await app.pump(tester);
    expect(
      find.textContaining('may not take goods out of stock'),
      findsOneWidget,
    );
  });

  testWidgets('goods of a recent bill come back the same way as everywhere', (
    tester,
  ) async {
    final now = DateTime.now();
    final paid = InvoiceModel(
      id: 's1',
      invoiceNumber: 'INV-0007',
      customerId: '',
      customerName: 'Walk-in Customer',
      status: InvoiceStatus.paid,
      items: [
        InvoiceItem(
          productId: 'tea',
          productName: 'Assam Tea',
          quantity: 3,
          unitPrice: 40,
        ),
      ],
      subtotal: 120,
      grandTotal: 120,
      amountPaid: 120,
      payments: [PaymentRecord(id: 'p', amount: 120, date: now, method: 'upi')],
      invoiceDate: now,
      dueDate: now,
      createdAt: now,
      updatedAt: now,
    );
    Future<void> menu(PosTestApp app) async {
      await app.pump(tester);
      await tester.tap(find.byKey(const Key('pos-recent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for INV-0007'));
      await tester.pumpAndSettle();
    }

    await menu(PosTestApp(bills: [paid]));
    await tester.tap(find.text('Goods came back'));
    await tester.pumpAndSettle();
    expect(find.text('What came back?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('back-line-0')));
    await tester.pumpAndSettle();
    // A till has room for both: the goods, and what becomes of the money.
    expect(find.text('Take back, give ₹40 by UPI'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('a product without a price asks for one', (tester) async {
    final app = PosTestApp(
      products: [
        posProduct('x', 'Loose Tea', price: 0),
        posProduct('y', 'Gold Coin', price: 12345678.5),
      ],
    );
    await app.pump(tester);
    expect(find.text('No price'), findsOneWidget);
    await tester.tap(_tile('Loose Tea').first);
    await tester.pumpAndSettle();
    final price = find.byKey(const Key('pos-line-price'));
    expect(tester.widget<TextField>(price).autofocus, isTrue);
    await tester.tap(find.byKey(const Key('pos-line-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a price.'), findsOneWidget);
    await tester.enterText(price, '12.5');
    await tester.tap(find.byKey(const Key('pos-line-apply')));
    await tester.pumpAndSettle();
    expect(find.text('₹12.50'), findsWidgets);
  });

  testWidgets('one bill finished in another window is not mixed up here', (
    tester,
  ) async {
    final app = PosTestApp();
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    final panel = tester.widget<PosBillPanel>(find.byType(PosBillPanel));
    final id = panel.pos.cart.id;
    // The other window sold it with something else on it.
    await app.company.collection('auditLogs').doc('sale_$id').set({
      'action': 'counter_sale',
      'changes': {'number': 'INV-0042'},
    });
    await app.company.collection('invoices').doc(id).set({
      'invoiceNumber': 'INV-0042',
      'status': 'paid',
      'grandTotal': 999,
    });
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('already saved as INV-0042 for ₹999.00'),
      findsOneWidget,
    );
    expect(panel.pos.cart.id, isNot(id));
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Sale saved'), findsOneWidget);
    expect(await app.stored('invoices'), hasLength(2));
  });

  testWidgets('a bill of a hundred lines stays usable', (tester) async {
    final app = PosTestApp(
      products: [
        for (var i = 0; i < 120; i++)
          posProduct('p$i', 'Item $i', price: 10.0 + i),
      ],
    );
    await app.pump(tester);
    final state = tester.state(find.byType(PosBillPanel)).widget;
    final pos = (state as PosBillPanel).pos;
    for (final product in app.products.items) {
      pos.add(product);
    }
    await tester.pumpAndSettle();
    // The newest line is on screen without being scrolled to.
    expect(
      find.descendant(
        of: find.byType(PosBillPanel),
        matching: find.text('Item 119'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('pos-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Sale saved'), findsOneWidget);
    expect(await app.stored('transactions'), hasLength(120));
  });

  testWidgets('screen readers hear the price, stock and what is on the bill', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final app = PosTestApp();
    await app.pump(tester);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Assam Tea, ₹40, 19 pcs left, 1 pcs on the bill'),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('every button on a phone is big enough to hit', (tester) async {
    final handle = tester.ensureSemantics();
    final app = PosTestApp();
    await app.pump(tester, size: _phone);
    await tester.tap(_tile('Assam Tea').first);
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await tester.tap(find.byKey(const Key('pos-open-bill')));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('goods and words are bigger on a big screen', (tester) async {
    Future<(Size, double)> at(Size size) async {
      await PosTestApp().pump(tester, size: size);
      final place = find.byKey(const Key('pos-other-item'));
      final name = tester.widget<Text>(find.text('Mustard Oil 1L').first);
      return (tester.getSize(place), name.style!.fontSize!);
    }

    final (small, letters) = await at(const Size(1440, 900));
    expect(small.width, inInclusiveRange(124, 150));
    expect(letters, 13);
    for (final size in const [Size(1920, 1080), Size(2560, 1440)]) {
      final (big, words) = await at(size);
      expect(big.width, inInclusiveRange(180, 220), reason: '$size');
      expect(words, 16);
    }
  });

  group('layout', () {
    const sizes = {
      'small phone': Size(320, 640),
      'phone': _phone,
      'phone on its side': Size(844, 390),
      'small tablet': Size(720, 1000),
      'tablet': Size(820, 1180),
      'tablet on its side': Size(1180, 820),
      'desktop': Size(1440, 900),
      'big screen': Size(2560, 1440),
    };
    for (final MapEntry(key: name, value: size) in sizes.entries) {
      for (final scale in const [1.0, 1.4]) {
        testWidgets('$name at ${scale}x fits, from bill to payment', (
          tester,
        ) async {
          final app = PosTestApp(
            places: const ['Main', 'Warehouse'],
            settings: const BillingSettings(
              defaultTaxRate: 18,
              upiId: 'shop@okaxis',
            ),
          );
          await app.pump(
            tester,
            size: size,
            textScale: scale,
            theme: scale > 1 ? ThemeMode.dark : ThemeMode.light,
          );
          expect(tester.takeException(), isNull);
          await tester.tap(_tile('Assam Tea').first);
          await tester.tap(_tile(posProducts.last.name).first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (size.width < 700) {
            await tester.tap(find.byKey(const Key('pos-open-bill')));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.tap(find.byKey(const Key('pos-pay')));
          await tester.pumpAndSettle();
          for (final answer in const [
            'pos-mode-upi',
            'pos-mode-split',
            'pos-mode-cheque',
            'pos-paid-part',
            'pos-mode-cash',
            'pos-mode-later',
            'pos-paid-full',
          ]) {
            await tester.ensureVisible(find.byKey(Key(answer)));
            await tester.tap(find.byKey(Key(answer)));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: answer);
          }
        });
      }
    }
  });
}
