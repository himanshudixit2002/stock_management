import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/screens/goods_in/goods_in_screen.dart';
import 'package:stock_management/services/goods_from_photo.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'goods_app.dart';
import 'goods_in_page_test.dart' show order;

/// What went wrong on the old pages for goods, one after the other, with the
/// numbers they have in the study of 25 December 2026. The scanner on a computer
/// (7) is in goods_in_page_test.dart.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  // 5. "Your changes are not saved", it said, and saved all forty. Typed again,
  // all of it was counted twice.
  group('left while it is being saved', () {
    Future<(GoodsApp, Completer<void>)> saving(WidgetTester tester) async {
      final app = GoodsApp();
      await app.pump(tester);
      await press(tester, 'Sharma Traders');
      await asLastTime(tester, 'lux');
      final answer = Completer<void>();
      app.db.meanwhile = () => answer.future;
      await tester.tap(find.text('Put 1 thing in stock'));
      await shortly(tester);
      expect(find.text('One moment'), findsOneWidget);
      return (app, answer);
    }

    Future<void> leave(WidgetTester tester) async {
      await tester.tap(find.byType(BackButton).hitTestable());
      await shortly(tester);
      expect(find.text('the page before'), findsOneWidget);
    }

    testWidgets('it goes in once, and no list is left to put in again', (
      tester,
    ) async {
      final (app, answer) = await saving(tester);
      await leave(tester);
      answer.complete();
      await shortly(tester);
      expect((await app.saved('lux'))['quantity'], 77);
      expect(app.products_.productById('lux')!.quantity, 77);
      expect(app.goods.drafts, isEmpty);

      await app.pump(tester, fresh: false);
      expect(find.textContaining('in stock'), findsNothing);
      expect(find.text('Who came?'), findsOneWidget);
    });

    testWidgets('it could not go in: they are told, and the list is there', (
      tester,
    ) async {
      final (app, answer) = await saving(tester);
      // Another phone deletes it in this very moment.
      unawaited(
        answer.future.then(
          (_) => app.company.collection('products').doc('lux').delete(),
        ),
      );
      await leave(tester);
      answer.complete();
      await shortly(tester);
      expect(
        find.textContaining('The goods from Sharma Traders are not in.'),
        findsOneWidget,
      );
      expect(app.goods.drafts.single.vendorName, 'Sharma Traders');
      expect(await app.all('transactions'), isEmpty);
    });

    testWidgets('a line that is typed meanwhile is not lost', (tester) async {
      final (app, answer) = await saving(tester);
      // On its way already. This would be on no list.
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('usual-vim'))),
      );
      await shortly(tester);
      answer.complete();
      await shortly(tester);
      expect(find.text('1 thing is in.'), findsOneWidget);
      await press(tester, 'Another delivery');
      expect(find.text('Who came?'), findsOneWidget);
      expect((await app.saved('vim'))['quantity'], 0);
    });
  });

  // 9. Forty things were in, and there was no way back.
  group('taken back', () {
    testWidgets('right away, with its price and its bill', (tester) async {
      final app = GoodsApp();
      await app.pump(tester);
      await press(tester, 'Sharma Traders');
      await asLastTime(tester, 'lux');
      await press(tester, 'Their bill');
      await pad(tester, '2304');
      await press(tester, 'Yes, ₹32 each');
      await press(tester, 'Done');
      await press(tester, 'Put 1 thing in stock');
      final after = await app.saved('lux');
      expect((after['quantity'], after['costPrice']), (77, 32));

      await press(tester, 'Take it all back');
      final back = await app.saved('lux');
      expect((back['quantity'], back['costPrice']), (5, 30));
      expect(back['locationQuantities'], {'Shop': 5});
      expect((await app.all('invoices')).single['status'], 'cancelled');
      expect(app.products_.productById('lux')!.quantity, 5);

      // It was taken back because one number was wrong, so the list is there again.
      expect(find.text('Put 1 thing in stock'), findsOneWidget);
      await press(tester, 'Lux');
      await pad(tester, '2');
      await press(tester, 'Next');
      await press(tester, '₹2,304');
      await pad(tester, '4608');
      await press(tester, 'Done');
      await press(tester, 'Put 1 thing in stock');
      expect((await app.saved('lux'))['quantity'], 5 + 144);
      expect([
        for (final bill in await app.all('invoices')) bill['status'],
      ], containsAll(['cancelled', 'sent']));
    });

    testWidgets('an order opens again with everything on it', (tester) async {
      final app = GoodsApp(orders: [order()]);
      await app.pump(
        tester,
        page: const GoodsInScreen(start: GoodsInStart(orderId: 'po1')),
      );
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await press(tester, 'Put 1 thing in stock');
      await press(tester, 'Take it all back');
      expect(find.text('What you asked for'), findsOneWidget);
      expect(find.text('did not come'), findsOneWidget);
      // It had come after all.
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await press(tester, 'Put 2 things in stock');
      final saved = (await app.all('purchaseOrders')).single;
      expect(saved['status'], 'received');
      expect((await app.saved('lux'))['quantity'], 77);
      expect((await app.saved('salt'))['quantity'], 25);
    });
  });

  // 12. Without internet it could not be saved at all.
  testWidgets('without internet it is on the phone, and goes in by itself', (
    tester,
  ) async {
    final app = GoodsApp();
    await app.pump(tester);
    app.sync.setOnline(false);
    await press(tester, 'Sharma Traders');
    await asLastTime(tester, 'lux');
    await press(tester, 'Put 1 thing in stock');
    expect(find.text('1 thing is on this phone.'), findsOneWidget);
    expect(find.textContaining('goes in by itself'), findsOneWidget);
    expect((await app.saved('lux'))['quantity'], 5);
    // The shop can sell it right away.
    expect(app.products_.productById('lux')!.quantity, 77);

    app.sync.setOnline(true);
    await tester.pumpAndSettle();
    expect((await app.saved('lux'))['quantity'], 77);
    expect(app.goods.waiting, isEmpty);
    expect(await app.all('transactions'), hasLength(1));
  });

  testWidgets('a computer is no phone', (tester) async {
    final app = GoodsApp();
    await app.pump(tester, size: const Size(1440, 900));
    app.sync.setOnline(false);
    await press(tester, 'Sharma Traders');
    await asLastTime(tester, 'lux');
    await press(tester, 'Put 1 thing in stock');
    expect(find.text('1 thing is on this computer.'), findsOneWidget);
    expect(find.textContaining('phone'), findsNothing);
    app.sync.setOnline(true);
    await tester.pumpAndSettle();
  });

  testWidgets('without internet, and taken back before it is there again', (
    tester,
  ) async {
    final app = GoodsApp();
    await app.pump(tester);
    app.sync.setOnline(false);
    await press(tester, 'Sharma Traders');
    await asLastTime(tester, 'lux');
    await press(tester, 'Put 1 thing in stock');
    await press(tester, 'Take it all back');
    expect(app.products_.productById('lux')!.quantity, 5);
    app.sync.setOnline(true);
    await tester.pumpAndSettle();
    expect((await app.saved('lux'))['quantity'], 5);
    expect(await app.all('transactions'), isEmpty);
  });

  // 17. The place had to be chosen for every one of forty lines.
  testWidgets('the place is chosen once, for all of it', (tester) async {
    final app = GoodsApp();
    await app.pump(tester);
    await press(tester, 'Shop');
    await press(tester, 'Godown');
    await press(tester, 'Sharma Traders');
    await asLastTime(tester, 'lux');
    await asLastTime(tester, 'vim');
    await press(tester, 'Put 2 things in stock');
    expect((await app.saved('lux'))['locationQuantities'], {
      'Shop': 5,
      'Godown': 72,
    });
    expect(
      {for (final row in await app.all('transactions')) row['location']},
      {'Godown'},
    );
  });

  // 18. "Choose the product for item 41", because of an empty line at the end.
  testWidgets('a line without a number stops nothing', (tester) async {
    final app = GoodsApp();
    await app.pump(tester, size: const Size(1440, 900));
    Future<void> line(String name, String count) async {
      for (final text in [name, count, '']) {
        if (text.isNotEmpty) tester.testTextInput.enterText(text);
        await tester.pumpAndSettle();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }
    }

    await press(tester, 'Sharma Traders');
    await line('salt', '10');
    await line('oil', '');
    await line('vim', '3');
    await press(tester, 'Put 2 things in stock');
    expect(find.text('2 things are in.'), findsOneWidget);
    expect((await app.saved('salt'))['quantity'], 15);
    // Vim comes in boxes of 60, so that is what the 3 are.
    expect((await app.saved('vim'))['quantity'], 180);
    expect(await app.all('transactions'), hasLength(2));
  });

  // 24. "2 box" stayed 24 pieces when the product was changed for one with other
  // boxes.
  testWidgets('two boxes are two boxes of what it really was', (tester) async {
    final app = GoodsApp();
    await app.pump(
      tester,
      size: const Size(1440, 900),
      page: GoodsInScreen(
        photo: BillOnPhoto(
          BillScanResult.fromJson({
            'supplier_name': 'Sharma Traders',
            'lines': [
              {
                'raw_name': 'SOAP 200G',
                'qty': 120,
                'unit': 'pcs',
                'status': 'matched',
                'matched_product': {'product_id': 'vim', 'name': 'Vim bar'},
                'said_qty': 2,
                'said_unit': 'BOX',
              },
            ],
          }),
        ),
      ),
    );
    await tester.tap(find.text('Vim bar').first);
    await tester.pumpAndSettle();
    // What stands on the paper, and not what it was taken for.
    expect(find.text('What is "SOAP 200G"?'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'lux');
    await tester.pumpAndSettle();
    await press(tester, 'Lux');
    await press(tester, 'Put 1 thing in stock');
    expect((await app.saved('lux'))['quantity'], 5 + 2 * 72);
    expect((await app.saved('vim'))['quantity'], 0);
  });
}
