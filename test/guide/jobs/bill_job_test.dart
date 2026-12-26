import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/billing/create_invoice_screen.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/billing/bill_shop.dart';
import 'newcomer.dart';

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  final page = JobApp(
    pages: (route) => route.name == AppRoutes.createInvoice
        ? const CreateInvoiceScreen()
        : null,
  );

  for (final size in const [phone, computer]) {
    final onPhone = size == phone;

    for (final known in const [true, false]) {
      testWidgets(
        'a bill for ${known ? 'a customer' : 'somebody who came in'}, '
        '${size.width.round()} wide',
        (tester) async {
          final shop = BillShop();
          await tester.runAsync(() async {
            await shop.product('tea', name: 'Masala Chai', price: 100);
            await shop.product('oil', name: 'Sunflower Oil', price: 150);
          });
          await shop.show(tester, page, app: page, size: size);
          final somebody = Newcomer(
            tester,
            'createInvoice',
            does: {
              'Who buys?': onPhone
                  ? Newcomer.onWords(
                      tester,
                      known ? 'Asha Stores' : 'Walk-in customer',
                    )
                  : Newcomer.types(tester, known ? 'Asha' : '', enter: true),
              'or type its name': Newcomer.types(tester, 'chai'),
              'Type its name': Newcomer.types(tester, 'chai', enter: !onPhone),
              'Tap the right one': Newcomer.onWords(tester, 'Masala Chai'),
              'How many?': onPhone
                  ? Newcomer.onPad(tester, '7')
                  : Newcomer.types(tester, '7', enter: true),
              'Is it paid?': Newcomer.onWords(tester, 'Paid'),
            },
            watch: ({required isDone}) async => expect(
              await tester.runAsync(shop.bills),
              isDone ? hasLength(1) : isEmpty,
            ),
          );
          await somebody.follow();
          final bill = (await tester.runAsync(shop.bills))!.single;
          expect((bill.grandTotal, bill.amountPaid), (700, 700));
          expect(bill.customerId, known ? 'asha' : '');
          await somebody.close();
        },
      );
    }

    testWidgets('sold now, and paid later, ${size.width.round()} wide', (
      tester,
    ) async {
      final shop = BillShop();
      await tester.runAsync(() async {
        await shop.product('tea', name: 'Masala Chai', price: 100);
        await shop.product('oil', name: 'Sunflower Oil', price: 150);
      });
      await shop.show(tester, page, app: page, size: size);
      final somebody = Newcomer(
        tester,
        'sellOnCredit',
        does: {
          'Who takes it?': onPhone
              ? Newcomer.onWords(tester, 'Asha Stores')
              : Newcomer.types(tester, 'Asha', enter: true),
          'or type its name': Newcomer.types(tester, 'chai'),
          'Type its name': Newcomer.types(tester, 'chai', enter: !onPhone),
          'Tap the right one': Newcomer.onWords(tester, 'Masala Chai'),
          'How many?': onPhone
              ? Newcomer.onPad(tester, '7')
              : Newcomer.types(tester, '7', enter: true),
        },
      );
      await somebody.follow();
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect(
        (bill.customerId, bill.grandTotal, bill.amountPaid, bill.amountDue),
        ('asha', 700, 0, 700),
      );
      expect(somebody.said, contains('The money comes later? Tap Later.'));
      await somebody.close();
    });

    testWidgets('without internet it is kept here, and that is done as well, '
        '${size.width.round()} wide', (tester) async {
      final shop = BillShop();
      await tester.runAsync(
        () => shop.product('tea', name: 'Masala Chai', price: 100),
      );
      await shop.show(tester, page, app: page, size: size);
      OfflineQueueService.debugNewLock();
      shop.sync.setOnline(false);
      final somebody = Newcomer(
        tester,
        'createInvoice',
        does: {
          'Who buys?': onPhone
              ? Newcomer.onWords(tester, 'Walk-in customer')
              : Newcomer.types(tester, '', enter: true),
          'or type its name': Newcomer.types(tester, 'chai'),
          'Type its name': Newcomer.types(tester, 'chai', enter: !onPhone),
          'Tap the right one': Newcomer.onWords(tester, 'Masala Chai'),
          'How many?': onPhone
              ? Newcomer.onPad(tester, '7')
              : Newcomer.types(tester, '7', enter: true),
          'Is it paid?': Newcomer.onWords(tester, 'Paid'),
        },
      );
      await somebody.follow();
      expect(find.text('Kept on this device'), findsOneWidget);
      expect(shop.sync.waiting, hasLength(1));
      await somebody.close();
    });

    testWidgets('the first bill of an empty shop, ${size.width.round()} wide', (
      tester,
    ) async {
      final shop = BillShop()..people = [];
      await tester.runAsync(
        () => shop.books.db.collection('companies').doc('c1').set({'n': 1}),
      );
      await shop.show(tester, page, app: page, size: size);
      final somebody = Newcomer(
        tester,
        'createInvoice',
        does: {
          'Who buys?': onPhone
              ? Newcomer.onWords(tester, 'Walk-in customer')
              : Newcomer.types(tester, '', enter: true),
          'Type its name': Newcomer.types(tester, 'Rin', enter: !onPhone),
          'What does one cost?': onPhone
              ? Newcomer.onPad(tester, '15')
              : Newcomer.types(tester, '15'),
          'How many?': Newcomer.types(tester, '1', enter: true),
        },
      );
      await somebody.follow();
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect(
        [for (final i in bill.items) (i.productName, i.quantity, i.unitPrice)],
        [('Rin', 1, 15)],
      );
      await somebody.close();
    });
  }
}
