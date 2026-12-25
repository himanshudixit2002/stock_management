import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/screens/billing/create_invoice_screen.dart';
import 'package:stock_management/screens/quotations/quotation_detail_screen.dart';

import '../../helpers/firebase_test_setup.dart';
import 'bill_shop.dart';

/// A quotation: sent, answered, and one tap away from its bill.
void main() {
  setUpAll(setupFirebaseForTests);

  late BillShop shop;
  final now = DateTime.now();

  Finder key(String name) => find.byKey(Key(name));

  /// Ten soaps at 118 with GST in the price, and two oils with 10% off.
  QuotationModel quote({
    QuotationStatus status = QuotationStatus.sent,
    DateTime? until,
    String order = '',
    String bill = '',
    String notes = '',
  }) => QuotationModel(
    id: 'q1',
    quoteNumber: 'QT-0007',
    customerId: 'asha',
    customerName: 'Asha Stores',
    customerPhone: '9811100001',
    status: status,
    lines: const [
      QuotationLine(
        productId: 'soap',
        productName: 'Soap',
        unit: 'pcs',
        quantity: 10,
        unitPrice: 118,
        taxRate: 18,
      ),
      QuotationLine(
        productId: 'oil',
        productName: 'Oil 1 L',
        unit: 'pcs',
        quantity: 2,
        unitPrice: 150,
        discountPercent: 10,
        taxRate: 5,
      ),
    ],
    notes: notes,
    validUntil: until ?? now.add(const Duration(days: 9)),
    sentAt: status == QuotationStatus.draft ? null : now,
    decidedAt: status == QuotationStatus.declined ? now : null,
    convertedSalesOrderId: order,
    convertedInvoiceId: bill,
    taxInclusive: true,
    roundsOff: true,
    createdByName: 'Ramesh',
    createdAt: now,
    updatedAt: now,
  );

  Future<void> open(
    WidgetTester tester,
    QuotationModel quotation, {
    InvoiceModel? bill,
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
  }) async {
    shop.quotations = [quotation];
    await tester.runAsync(() async {
      await shop.books.col('quotations').doc('q1').set(quotation.toMap());
      if (bill != null) {
        await shop.books.col('invoices').doc(bill.id).set(bill.toMap());
      }
    });
    await shop.show(
      tester,
      const QuotationDetailScreen(quotationId: 'q1'),
      size: size,
      text: text,
      dark: dark,
    );
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  InvoiceModel billOf(InvoiceStatus status) => InvoiceModel(
    id: 'b1',
    invoiceNumber: status == InvoiceStatus.draft ? '' : 'INV-0044',
    customerId: 'asha',
    customerName: 'Asha Stores',
    quotationId: 'q1',
    status: status,
    grandTotal: 1450,
    amountDue: 1450,
    invoiceDate: now,
    dueDate: now,
    createdAt: now,
    updatedAt: now,
  );

  setUp(
    () => shop = BillShop(
      settings: const BillingSettings(
        businessName: 'Gupta Kirana',
        businessState: '27',
        // The shop has changed its mind since: GST on top. A promise is kept.
        taxInclusive: false,
        autoCreateSalesOrderForStandaloneSales: false,
      ),
    ),
  );

  testWidgets('not sent yet: out it goes, or straight to the bill', (
    tester,
  ) async {
    await open(tester, quote(status: QuotationStatus.draft));
    expect(find.text('NOT SENT YET'), findsOneWidget);
    // 1,180 and 270, both with GST in them.
    expect(find.text('₹1,450.00'), findsWidgets);
    expect(find.text('Send it on WhatsApp'), findsOneWidget);
    for (final what in ['WhatsApp', 'PDF', 'Print']) {
      expect(find.text(what), findsOneWidget);
    }
    await tap(tester, find.text('They take it now, make the bill'));
    expect(shop.opened.single.$1, AppRoutes.createInvoice);
    expect((shop.opened.single.$2! as Map)['quotationId'], 'q1');
  });

  testWidgets('sent: its bill is one tap away', (tester) async {
    await open(tester, quote());
    expect(find.text('SENT'), findsOneWidget);
    await tap(tester, find.text('Make the bill'));
    expect((shop.opened.single.$2! as Map)['quotationId'], 'q1');
  });

  testWidgets(
    'the bill begins with the only question left, and keeps the word',
    (tester) async {
      final quotation = quote();
      shop.quotations = [quotation];
      await tester.runAsync(() async {
        await shop.product('soap', name: 'Soap', price: 125);
        await shop.product('oil', name: 'Oil 1 L', price: 160);
        await shop.books.col('quotations').doc('q1').set(quotation.toMap());
      });
      await shop.show(
        tester,
        CreateInvoiceScreen.from(const {'quotationId': 'q1'}),
      );
      expect(key('bill-paid-full').hitTestable(), findsOneWidget);
      await tap(tester, key('bill-paid-full'));
      await tap(tester, key('bill-save'));

      final bill = (await tester.runAsync(shop.bills))!.single;
      // Not today's prices, not GST on top, and to the full rupee as promised.
      expect((bill.grandTotal, bill.amountPaid), (1450, 1450));
      expect((bill.taxInclusive, bill.quotationId), (true, 'q1'));
      expect([for (final i in bill.items) i.unitPrice], [118, 150]);
      expect(await shop.books.shelf('soap'), {'Shop': 90});
      final stored = QuotationModel.fromMap(
        await shop.books.one('quotations', 'q1'),
        'q1',
      );
      expect(stored.status, QuotationStatus.converted);
      expect(stored.convertedInvoiceId, bill.id);
      expect(stored.statusLabel, 'Bill made');
    },
  );

  testWidgets('with too few on the shelf the goods come first', (tester) async {
    final quotation = quote();
    shop.quotations = [quotation];
    await tester.runAsync(() async {
      await shop.product('soap', name: 'Soap', price: 125, at: {'Shop': 4});
      await shop.product('oil', name: 'Oil 1 L', price: 160);
      await shop.books.col('quotations').doc('q1').set(quotation.toMap());
    });
    await shop.show(
      tester,
      CreateInvoiceScreen.from(const {'quotationId': 'q1'}),
    );
    expect(key('bill-paid-full'), findsNothing);
    expect(find.textContaining('Only 4'), findsWidgets);
  });

  testWidgets('its bill is found again, and a cancelled one leaves room', (
    tester,
  ) async {
    await open(
      tester,
      quote(status: QuotationStatus.converted, bill: 'b1'),
      bill: billOf(InvoiceStatus.sent),
    );
    expect(find.text('BILL MADE'), findsOneWidget);
    expect(key('quotation-menu'), findsNothing);
    await tap(tester, find.text('Open bill INV-0044'));
    expect(shop.opened.single, (AppRoutes.invoiceDetail, 'b1'));

    await open(
      tester,
      quote(status: QuotationStatus.converted, bill: 'b1'),
      bill: billOf(InvoiceStatus.cancelled),
    );
    expect(find.text('Make the bill'), findsOneWidget);

    // Somebody has begun it and was called away.
    await open(tester, quote(), bill: billOf(InvoiceStatus.draft));
    await tap(tester, find.text('Go on with its bill'));
    expect((shop.opened.last.$2! as Map)['draftId'], 'b1');
  });

  testWidgets('as an order it is not billed from here', (tester) async {
    await open(
      tester,
      quote(status: QuotationStatus.converted, order: 'order-1'),
    );
    expect(find.text('ORDERED'), findsOneWidget);
    expect(find.text('Make the bill'), findsNothing);
    await tap(tester, find.text('The order that was made of it'));
    expect(shop.opened.single, (AppRoutes.salesOrderDetail, 'order-1'));
  });

  testWidgets('who may not make bills only sends it', (tester) async {
    shop = BillShop(
      user: BillShop.helper({
        AppPermissions.viewQuotations: true,
        AppPermissions.manageQuotations: true,
        AppPermissions.createInvoices: false,
        AppPermissions.convertQuotations: false,
      }),
    );
    await open(tester, quote(status: QuotationStatus.draft));
    expect(find.text('Send it on WhatsApp'), findsOneWidget);
    expect(find.textContaining('make the bill'), findsNothing);
    await open(tester, quote());
    expect(find.text('Make the bill'), findsNothing);
    await tap(tester, key('quotation-menu'));
    expect(find.text('They said yes'), findsOneWidget);
    expect(find.text('Make an order of it'), findsNothing);
  });

  testWidgets('the look of it, small and large, by day and by night', (
    tester,
  ) async {
    for (final (size, text, dark) in const [
      (Size(320, 568), 1.4, false),
      (Size(360, 640), 2.0, true),
      (Size(820, 1100), 1.3, true),
      (Size(1028, 760), 1.0, false),
      (Size(1696, 1040), 1.0, false),
    ]) {
      for (final status in [
        QuotationStatus.draft,
        QuotationStatus.sent,
        QuotationStatus.declined,
      ]) {
        await open(
          tester,
          quote(status: status, notes: 'With delivery to the shop.'),
          size: size,
          text: text,
          dark: dark,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '$status, $size at $text',
        );
      }
    }
  });
}
