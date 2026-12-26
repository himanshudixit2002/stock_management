import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/screens/shelves/shelf_board.dart';
import 'package:stock_management/screens/shelves/where_is_it_screen.dart';
import 'package:stock_management/services/rack_service.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/firebase_test_setup.dart';
import 'shelves_test_app.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  Future<ShelvesTestApp> open({
    Map<String, Map<String, int>> lies = const {
      'Parle-G 70g': {'Shop': 24, 'Godown': 40},
      'Oreo 120g': {'Godown': 12},
      'Lux Soap': {'Shop': 0},
    },
  }) => ShelvesTestApp.open(
    categories: ['Biscuits', 'Soap'],
    places: ['Shop', 'Godown'],
    goods: const [
      ('Parle-G 70g', 'Biscuits', 'Parle'),
      ('Oreo 120g', 'Biscuits', 'Cadbury'),
      ('Lux Soap', 'Soap', 'HUL'),
    ],
    lies: lies,
  );

  Future<void> show(
    WidgetTester tester,
    ShelvesTestApp app, {
    Set<String>? rights,
    Size size = const Size(390, 844),
    double text = 1,
    bool night = false,
  }) => app.show(
    tester,
    page: WhereIsItScreen(
      key: UniqueKey(),
      racks: RackService(companyId: ShelvesTestApp.company, firestore: app.db),
    ),
    rights: rights,
    size: size,
    text: text,
    night: night,
  );

  Future<void> look(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(const Key('where-field')), name);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  String answer(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('where-answer'))).data!;

  Future<Map<String, dynamic>> stored(ShelvesTestApp app, String path) async =>
      (await app.db.doc('companies/${ShelvesTestApp.company}/$path').get())
          .data()!;

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testWidgets('one field, one big answer', (tester) async {
    final app = await open();
    await show(tester, app);
    await look(tester, 'parle');
    expect(answer(tester), 'Shop');
    expect(find.textContaining('24 pcs there'), findsOneWidget);
    expect(find.textContaining('40 pcs in Godown'), findsOneWidget);
    // None here, so it says where there is some.
    await look(tester, 'oreo');
    expect(answer(tester), 'Godown');
    await look(tester, 'lux');
    expect(answer(tester), 'None left');
    await look(tester, 'something else');
    expect(find.text('Nothing found'), findsOneWidget);
  });

  testWidgets('the first one said for a shelf holds for all of it', (
    tester,
  ) async {
    final app = await open();
    await show(tester, app);
    await look(tester, 'parle');
    await tap(tester, find.byKey(const Key('not-here')));
    await tap(tester, find.byKey(const Key('rack-A3')));
    expect(answer(tester), 'Shop, rack A3');
    expect((await stored(app, 'categories/biscuits'))['racks'], {'Shop': 'A3'});
    expect(
      (await stored(app, 'products/Parle-G 70g')).containsKey('racks'),
      isFalse,
    );

    // This one stands elsewhere.
    await tap(tester, find.byKey(const Key('not-here')));
    await tap(tester, find.byKey(const Key('rack-B1')));
    expect(answer(tester), 'Shop, rack B1');
    expect((await stored(app, 'products/Parle-G 70g'))['racks'], {
      'Shop': 'B1',
    });
    await tester.tap(find.text('Put back'));
    await tester.pumpAndSettle();
    expect(answer(tester), 'Shop, rack A3');
  });

  testWidgets('who stands at a rack says what is on it, one after another', (
    tester,
  ) async {
    final app = await open();
    await show(tester, app);
    await tap(tester, find.byKey(const Key('put-on-rack')));
    await tap(tester, find.byKey(const Key('rack-C2')));
    expect(find.text('You stand at Shop, rack C2'), findsOneWidget);
    await look(tester, 'lux');
    await look(tester, 'parle');
    expect(find.text('2 products stand here now'), findsOneWidget);
    expect((await stored(app, 'products/Lux Soap'))['racks'], {'Shop': 'C2'});

    // Not that one.
    await tester.tap(find.byTooltip('Not here').first);
    await tester.pumpAndSettle();
    expect(find.text('1 product stands here now'), findsOneWidget);
    expect((await stored(app, 'products/Parle-G 70g'))['racks'] ?? {}, isEmpty);
    await tester.tap(find.byKey(const Key('where-done')));
    await tester.pumpAndSettle();
    expect(find.text('The racks in Shop'), findsOneWidget);
  });

  testWidgets('a helper who only sees products finds things too', (
    tester,
  ) async {
    final app = await open();
    await show(tester, app, rights: const {AppPermissions.viewProducts});
    expect(find.byKey(const Key('put-on-rack')), findsNothing);
    await look(tester, 'parle');
    expect(answer(tester), 'Shop');
    expect(find.byKey(const Key('not-here')), findsNothing);
  });

  testWidgets('a rack is said for a shelf on the wall, and stands on it', (
    tester,
  ) async {
    final app = await open();
    await app.show(tester);
    await tap(
      tester,
      find.byWidgetPredicate(
        (w) => w is ShelfBoard && w.shelf.name == 'Biscuits',
      ),
    );
    expect(find.text('On which rack?'), findsOneWidget);
  });

  for (final (size, text, night) in const [
    (Size(360, 640), 1.3, true),
    (Size(360, 640), 2.0, false),
    (Size(1216, 832), 1.0, false),
  ]) {
    testWidgets('fits in ${size.width.round()}, letters x$text', (
      tester,
    ) async {
      final app = await open();
      await app.db
          .doc('companies/${ShelvesTestApp.company}/categories/biscuits')
          .update({
            'racks': {'Shop': 'A3', 'Godown': 'In the cold room at the back'},
          });
      await tester.pump();
      await show(tester, app, size: size, text: text, night: night);
      expect(tester.takeException(), isNull);
      await look(tester, 'parle');
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(const Key('not-here')));
      expect(tester.takeException(), isNull);
    });
  }

  // On a computer the title stood in the middle and the page ran over the whole
  // window: 788 pixels apart on a big screen.
  for (final width in [1216.0, 1696.0, 2336.0]) {
    testWidgets('the page stands under its title at $width', (tester) async {
      final app = await open();
      await app.show(
        tester,
        page: DeskScope(
          menu: true,
          child: WhereIsItScreen(
            racks: RackService(
              companyId: ShelvesTestApp.company,
              firestore: app.db,
            ),
          ),
        ),
        size: Size(width, 900),
      );
      final title = tester.getTopLeft(find.text('Where is it?').first).dx;
      final field = tester.getRect(find.byKey(const Key('where-field')));
      expect(field.left, closeTo(title, 1));
      expect(field.width, lessThan(700));
    });
  }
}
