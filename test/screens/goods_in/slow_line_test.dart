import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/screens/goods_in/goods_in_screen.dart';
import 'package:stock_management/services/goods_from_photo.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'goods_app.dart';

/// A big shop on a slow line: this phone has only the first of its products. What
/// is not found may be in the shop all the same, and taken for new it would stand
/// in the list twice from then on, each with a half of the stock.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  const computer = Size(1440, 900);

  /// Vim is in the shop, and not on this phone.
  GoodsApp slowShop() => GoodsApp(late: [vim])..products_.lineIsSlow = true;

  Future<void> theRestComes(WidgetTester tester, GoodsApp app) async {
    app.products_.lineIsSlow = false;
    await press(tester, 'Load the rest');
    expect(find.textContaining('Not all of your products'), findsNothing);
  }

  testWidgets('a pasted list makes nothing twice', (tester) async {
    final app = slowShop();
    await app.pump(tester, size: computer);
    expect(find.textContaining('Not all of your products'), findsOneWidget);
    await press(tester, 'Sharma Traders');
    tester.testTextInput.enterText(
      'Vim bar 2 box 1440\nSalt 20 pcs @ 22\nblue soap 5 pcs',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('2 lines have a question'), findsOneWidget);

    await theRestComes(tester, app);
    // Vim is found under the words it was typed with. The soap is really new.
    expect(find.textContaining('a question'), findsNothing);
    await press(tester, 'Put 3 things in stock');
    expect((await app.saved('vim'))['quantity'], 120);
    expect((await app.saved('vim'))['costPrice'], 12);
    expect(
      {for (final p in await app.all('products')) p['name']},
      {'Lux', 'Vim bar', 'Oil 1L', 'Salt', 'Blue soap'},
    );
  });

  testWidgets('a bill on a photo: the server knows the whole shop', (
    tester,
  ) async {
    final app = slowShop();
    await app.pump(
      tester,
      page: GoodsInScreen(
        photo: BillOnPhoto(
          BillScanResult.fromJson({
            'supplier_name': 'Sharma Traders',
            'lines': [
              for (final (name, id, status) in [
                ('VIM BAR 200G', 'vim', 'matched'),
                ('BLUE SOAP', '', 'unmatched'),
              ])
                {
                  'raw_name': name,
                  'qty': 60,
                  'unit': 'pcs',
                  'buy_rate': 12,
                  'status': status,
                  if (id.isNotEmpty)
                    'matched_product': {'product_id': id, 'name': 'Vim bar'},
                },
            ],
          }),
        ),
      ),
    );
    expect(find.text('Vim bar'), findsOneWidget);
    expect(find.textContaining('One line has a question'), findsOneWidget);
    await press(tester, 'Put 2 things in stock');
    expect((await app.saved('vim'))['quantity'], 60);
    // Nothing was made of the other one before anybody could look for it.
    expect(await app.all('products'), hasLength(4));
    expect(
      find.textContaining('BLUE SOAP is not in your products yet'),
      findsOne,
    );
  });

  testWidgets('a code is looked for in the rest first', (tester) async {
    final app = slowShop();
    await app.pump(tester, size: computer);
    Future<void> scan() async {
      // Faster than anything is drawn.
      tester.testTextInput.enterText(vim.barcode);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await shortly(tester);
    }

    await scan();
    expect(find.textContaining('too slow to look through'), findsOneWidget);
    expect(find.text('Put 1 thing in stock'), findsNothing);
    app.products_.lineIsSlow = false;
    await scan();
    expect(find.text('Put 1 thing in stock'), findsOneWidget);
    await press(tester, 'Put 1 thing in stock');
    expect((await app.saved('vim'))['quantity'], 1);
  });

  testWidgets('a typed name is written down, and found later', (tester) async {
    final app = slowShop();
    await app.pump(tester);
    await look(tester, 'vim bar');
    expect(find.textContaining('The app looks for it again'), findsOneWidget);
    await press(tester, 'Write "vim bar" down');
    await pad(tester, '7');
    await press(tester, 'Next');
    await theRestComes(tester, app);
    expect(find.text('Vim bar'), findsOneWidget);
    await press(tester, 'Put 1 thing in stock');
    expect((await app.saved('vim'))['quantity'], 7);
    expect(await app.all('products'), hasLength(4));
  });

  testWidgets('something new is asked about once all of them are here', (
    tester,
  ) async {
    final app = slowShop();
    await app.pump(tester);
    await look(tester, 'blue soap');
    await press(tester, 'Write "blue soap" down');
    await pad(tester, '7');
    await press(tester, 'Next');
    await theRestComes(tester, app);
    await press(tester, 'Show me');
    expect(find.text('What is "Blue soap"?'), findsOneWidget);
    expect(find.text('It is new, add it to my list'), findsOneWidget);
  });
}
